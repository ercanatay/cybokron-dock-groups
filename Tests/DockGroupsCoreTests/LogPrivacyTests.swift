import Foundation
import Testing

/// Source scan that keeps personal data out of the public part of the unified log: group and app
/// names, links, file paths and the home folder, bundle identifiers, hosts and titles are logged
/// `.private`. It reads this checkout's `Sources/` only; there is no allow list.
struct LogPrivacyTests {
    static let sourcesDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources", isDirectory: true)

    /// Words of an interpolated expression (split at camel case, lowercased) that name personal data.
    static let forbiddenWords: Set<String> = ["url", "path", "home", "name", "host", "title", "identity"]
    /// Lowercased identifier pieces that name personal data across a camel case boundary.
    static let forbiddenPieces = ["groupname", "bundleidentifier", "logidentity"]

    static var publicSuffix: Regex<AnyRegexOutput> { try! Regex(#",\s*privacy:\s*\.public\s*$"#) }
    static var stringLiteral: Regex<AnyRegexOutput> { try! Regex(#""(?:[^"\\]|\\.)*""#) }
    static var identifier: Regex<AnyRegexOutput> { try! Regex(#"[A-Za-z_][A-Za-z0-9_]*"#) }
    static var camelCaseWord: Regex<AnyRegexOutput> { try! Regex(#"[A-Z]+(?![a-z])|[A-Z]?[a-z0-9]+"#) }

    struct Interpolation: Equatable {
        let line: Int
        let expression: String
        let isPublic: Bool
    }

    /// Every `\( … )` interpolation of `text` (string literals inside it are skipped when the
    /// closing parenthesis is looked for), with its line and whether it ends in `privacy: .public`.
    static func interpolations(in text: String) -> [Interpolation] {
        let characters = Array(text)
        var result: [Interpolation] = []
        var line = 1
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if character == "\n" { line += 1 }
            guard character == "\\", index + 1 < characters.count, characters[index + 1] == "(" else {
                index += 1
                continue
            }
            let start = index + 2
            var depth = 1
            var inString = false
            var cursor = start
            while cursor < characters.count, depth > 0 {
                let current = characters[cursor]
                if inString {
                    if current == "\\" { cursor += 1 } else if current == "\"" { inString = false }
                } else if current == "\"" {
                    inString = true
                } else if current == "(" {
                    depth += 1
                } else if current == ")" {
                    depth -= 1
                }
                cursor += 1
            }
            guard depth == 0 else { break }
            let content = String(characters[start..<(cursor - 1)])
            if let match = content.firstMatch(of: publicSuffix) {
                result.append(Interpolation(line: line, expression: String(content[..<match.range.lowerBound]), isPublic: true))
            } else {
                result.append(Interpolation(line: line, expression: content, isPublic: false))
            }
            // Only the opening is consumed: interpolations nested in the expression are found too.
            index = start
        }
        return result
    }

    /// The camel case words of the identifiers in `expression`, string literals left out.
    static func words(of expression: String) -> (words: Set<String>, identifiers: [String]) {
        let code = expression.replacing(stringLiteral, with: "\"\"")
        let identifiers = code.matches(of: identifier).map { String(code[$0.range]) }
        var words: Set<String> = []
        for name in identifiers {
            for word in name.matches(of: camelCaseWord) {
                words.insert(name[word.range].lowercased())
            }
        }
        return (words, identifiers.map { $0.lowercased() })
    }

    static func isPersonal(_ expression: String) -> Bool {
        let (words, identifiers) = words(of: expression)
        if !words.isDisjoint(with: forbiddenWords) { return true }
        return identifiers.contains { identifier in forbiddenPieces.contains { identifier.contains($0) } }
    }

    static func violations(in text: String) -> [Interpolation] {
        interpolations(in: text).filter { $0.isPublic && isPersonal($0.expression) }
    }

    static func swiftSources() throws -> [(path: String, text: String)] {
        let root = sourcesDirectory.standardizedFileURL.path
        guard let enumerator = FileManager.default.enumerator(atPath: root) else { return [] }
        return try enumerator.compactMap { $0 as? String }
            .filter { $0.hasSuffix(".swift") }
            .sorted()
            .map { relative in
                ("Sources/\(relative)", try String(contentsOfFile: "\(root)/\(relative)", encoding: .utf8))
            }
    }

    @Test func personalDataIsNeverLoggedPublic() throws {
        let sources = try Self.swiftSources()
        #expect(sources.count > 100, "Sources/ wasn't found next to the tests")
        var found: [String] = []
        for source in sources {
            for violation in Self.violations(in: source.text) {
                found.append("\(source.path):\(violation.line): \\(\(violation.expression), privacy: .public)")
            }
        }
        #expect(
            found.isEmpty,
            "Log group or app names, links, paths, bundle identifiers, hosts and titles with privacy: .private:\n\(found.joined(separator: "\n"))"
        )
    }

    @Test func scannerFindsPersonalInterpolations() {
        let text = #"""
        logger.notice("Handling \(url.absoluteString, privacy: .public)")
        logger.notice("Kept at \(backupURL.path, privacy: .public)")
        logger.error("No group matches “\(name, privacy: .public)”")
        logger.error("Not started: \(app.logIdentity, privacy: .public)")
        logger.error("Hide: \(entry.snapshot.identity, privacy: .public) refused")
        logger.notice("Quitting agent \(bundleIdentifier, privacy: .public)")
        logger.notice("Overridden: \(feed.listURL.absoluteString, privacy: .public)")
        logger.notice("\(count) of \(home.groupName, privacy: .public)")
        logger.notice("Window \(window.title, privacy: .public) at \(site.host ?? "?", privacy: .public)")
        """#
        let found = Self.violations(in: text)
        #expect(found.map(\.line) == [1, 2, 3, 4, 5, 6, 7, 8, 9, 9])
        #expect(found.first?.expression == "url.absoluteString")
    }

    @Test func scannerLeavesPrivateAndNonPersonalAlone() {
        let text = #"""
        logger.notice("Handling \(url.absoluteString, privacy: .private)")
        logger.notice("Group \(group.id, privacy: .public) (\(trigger.rawValue, privacy: .public))")
        logger.notice("\(batch.count - unchanged.count) items of group \(command.groupID, privacy: .public)")
        logger.notice("Downloading\(asset.apiURL == nil ? "" : " (API (fallback))", privacy: .private)")
        logger.error("Saving failed: \(String(describing: error), privacy: .public)")
        logger.notice("Up to date: \(current, privacy: .public) (\(seconds, privacy: .public) s)")
        logger.notice("\(starting ? "Start (name)" : "Finish", privacy: .public) of \(id, privacy: .public)")
        """#
        #expect(Self.violations(in: text).isEmpty)
        #expect(Self.interpolations(in: text).count == 11)
    }
}
