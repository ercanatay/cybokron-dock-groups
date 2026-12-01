import Foundation

/// Loads and saves the session clock's time per group.
public protocol SessionTimesPersisting: Sendable {
    /// The saved times; empty when none are saved.
    func loadTimes() throws -> SessionTimes
    func saveTimes(_ times: SessionTimes) throws
    /// Deletes the saved times (Clear History); nothing happens when there are none.
    func deleteTimes() throws
    /// Move a file that couldn't be loaded out of the way. Return the new location, or `nil` when
    /// there was nothing to move.
    func preserveUnreadableTimes() throws -> URL?
}

public enum SessionTimesPersistenceError: Error, Equatable, Sendable {
    /// The file was written by a newer version: it's neither used nor overwritten.
    case unsupportedFormatVersion(Int)
}

/// Stores the `SessionTimes` as JSON, by default in
/// `~/Library/Application Support/Cybokron/DockGroups/session-times.json`. Nothing leaves this Mac;
/// the file isn't part of a backup, and standalone groups' agents and the CLI don't read it.
public struct JSONFileSessionTimesPersistence: SessionTimesPersisting {
    public static let fileName = "session-times.json"

    public static var defaultFileURL: URL {
        JSONFileSupport.directoryURL.appending(path: fileName, directoryHint: .notDirectory)
    }

    public let fileURL: URL

    public init(fileURL: URL = JSONFileSessionTimesPersistence.defaultFileURL) {
        self.fileURL = fileURL
    }

    /// The file in `directory`, under its standard name.
    public init(directory: URL) {
        self.init(fileURL: directory.appending(path: Self.fileName, directoryHint: .notDirectory))
    }

    /// Throws for a file that isn't a JSON object or was written in a newer format.
    public func loadTimes() throws -> SessionTimes {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return SessionTimes() }
        let data = try Data(contentsOf: fileURL)
        struct Header: Decodable {
            var formatVersion: Int?

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                formatVersion = container.decodeLeniently(Int.self, forKey: .formatVersion)
            }

            private enum CodingKeys: String, CodingKey { case formatVersion }
        }
        let version = try JSONDecoder().decode(Header.self, from: data).formatVersion ?? SessionTimes.currentFormatVersion
        guard version <= SessionTimes.currentFormatVersion else {
            throw SessionTimesPersistenceError.unsupportedFormatVersion(version)
        }
        return try JSONDecoder().decode(SessionTimes.self, from: data)
    }

    public func saveTimes(_ times: SessionTimes) throws {
        try JSONFileSupport.write(times, to: fileURL)
    }

    public func deleteTimes() throws {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        try FileManager.default.removeItem(at: fileURL)
    }

    public func preserveUnreadableTimes() throws -> URL? {
        try JSONFileSupport.moveAside(fileURL)
    }
}
