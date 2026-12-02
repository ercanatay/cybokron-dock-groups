import Foundation
import Testing
@testable import DockGroupsCore

/// `UpdateInstaller.verifySignature` and `verifyDiskImageSignature`: the staged app's signature
/// must be intact; when the running copy is Developer ID signed, the app and the disk image must
/// carry a Developer ID signature of its team — ad hoc signatures are refused. Gatekeeper must
/// accept the app as notarized (`spctl`), and when codesign can't evaluate a requirement nothing
/// is installed.
@Suite("Update signature check")
struct UpdateSignatureTests {
    /// What spctl answers for a notarized Developer ID app, and for one signed but not notarized.
    static let notarized = ToolResult(status: 0, output: "/tmp/staging/Cybokron Dock Groups.app: accepted\nsource=Notarized Developer ID\norigin=Developer ID Application: Example (AAAAA11111)")
    static let unnotarized = ToolResult(status: 3, output: "/tmp/staging/Cybokron Dock Groups.app: rejected\nsource=Unnotarized Developer ID\norigin=Developer ID Application: Example (AAAAA11111)")

    /// Answers codesign calls as for code signed with `requirement` (`codesign -d -r-`) and
    /// `details` (`codesign -dv`), verifying with `verification`. `-R` requirements are evaluated
    /// as codesign would for that signature (Apple-anchored, team, identifier), unless
    /// `requirementResult` overrides the answer. spctl answers with `assessment`.
    final class FakeCodesign: ToolRunning, @unchecked Sendable {
        private let lock = NSLock()
        private var _calls: [[String]] = []
        private var _assessments: [[String]] = []
        let verification: ToolResult
        let requirement: String
        let details: String
        let requirementResult: ToolResult?
        let assessment: ToolResult

        init(
            verification: ToolResult = ToolResult(status: 0, output: ""),
            requirement: String,
            details: String,
            requirementResult: ToolResult? = nil,
            assessment: ToolResult = UpdateSignatureTests.notarized
        ) {
            self.verification = verification
            self.requirement = requirement
            self.details = details
            self.requirementResult = requirementResult
            self.assessment = assessment
        }

        /// codesign's arguments, call by call.
        var calls: [[String]] { lock.withLock { _calls } }
        /// spctl's arguments, call by call.
        var assessments: [[String]] { lock.withLock { _assessments } }

        /// The `-R` requirements asked for, without the leading "=".
        var testedRequirements: [String] {
            calls.compactMap { call in
                guard let index = call.firstIndex(of: "-R"), index + 1 < call.count else { return nil }
                return String(call[index + 1].dropFirst())
            }
        }

        func run(_ tool: URL, arguments: [String]) async throws -> ToolResult {
            if tool == UpdateInstaller.spctl {
                lock.withLock { _assessments.append(arguments) }
                return assessment
            }
            lock.withLock { _calls.append(arguments) }
            guard tool == SystemTools.codesign else { return ToolResult(status: 1, output: "unexpected tool") }
            switch arguments.first {
            case "--verify" where arguments.contains("-R"):
                if let requirementResult { return requirementResult }
                guard verification.succeeded else { return verification }
                return satisfies(String(arguments[arguments.firstIndex(of: "-R")! + 1].dropFirst()))
                    ? ToolResult(status: 0, output: "")
                    : ToolResult(status: 3, output: "test-requirement: code failed to satisfy specified code requirement(s)")
            case "--verify": return verification
            case "-d": return ToolResult(status: 0, output: "Executable=/x/Contents/MacOS/x\n" + requirement)
            case "-dv": return ToolResult(status: 0, output: details)
            default: return ToolResult(status: 1, output: "unexpected arguments")
            }
        }

        /// Whether this signature meets a requirement written by `developerIDRequirement`.
        private func satisfies(_ tested: String) -> Bool {
            let signature = CodeSignature(requirementOutput: requirement, detailsOutput: details)
            guard signature.isAppleAnchored, let team = signature.teamIdentifier,
                  tested.contains("anchor apple generic"),
                  tested.contains(#"certificate leaf[subject.OU] = "\#(team)""#)
            else { return false }
            if let range = tested.range(of: #"identifier "[^"]*""#, options: .regularExpression) {
                return requirement.contains(String(tested[range]))
            }
            return true
        }
    }

    static let bundleIdentifier = "com.cybokron.dockgroups"
    static let adHocRequirement = #"# designated => cdhash H"df808d7764783089ace6886a3ab7fc81fe9eae6e" or cdhash H"4feb446bc89811a3317ae7f38d3f53c1c3d969fc""#
    static let adHocDetails = "Identifier=com.cybokron.dockgroups\nCodeDirectory v=20400 size=262 flags=0x2(adhoc) hashes=2+3 location=embedded\nSignature=adhoc\nTeamIdentifier=not set"

    static func developerIDRequirement(team: String) -> String {
        #"designated => anchor apple generic and identifier "com.cybokron.dockgroups" and (certificate leaf[field.1.2.840.113635.100.6.1.9] /* exists */ or certificate 1[field.1.2.840.113635.100.6.2.6] /* exists */ and certificate leaf[field.1.2.840.113635.100.6.1.13] /* exists */ and certificate leaf[subject.OU] = "\#(team)")"#
    }

    static func developerIDDetails(team: String) -> String {
        "Identifier=com.cybokron.dockgroups\nAuthority=Developer ID Application: Example (\(team))\nAuthority=Developer ID Certification Authority\nAuthority=Apple Root CA\nTeamIdentifier=\(team)"
    }

    /// How a release disk image's signature reads (signed under its file name).
    static func diskImageRequirement(team: String) -> String {
        #"designated => identifier "Cybokron-Dock-Groups-0.6.5-universal" and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] /* exists */ and certificate leaf[field.1.2.840.113635.100.6.1.13] /* exists */ and certificate leaf[subject.OU] = \#(team)"#
    }

    private let app = URL(fileURLWithPath: "/tmp/staging/Cybokron Dock Groups.app", isDirectory: true)
    private let diskImage = URL(fileURLWithPath: "/tmp/downloads/Cybokron-Dock-Groups-0.6.5-universal.dmg")

    private func installer(_ tools: ToolRunning) -> UpdateInstaller {
        UpdateInstaller(directories: UpdateDirectories(root: URL(fileURLWithPath: "/tmp/unused")), tools: tools)
    }

    private func verify(_ tools: ToolRunning, expectedTeam: String?) async throws {
        try await installer(tools).verifySignature(ofStagedApp: app, bundleIdentifier: Self.bundleIdentifier, expectedTeamIdentifier: expectedTeam)
    }

    // MARK: - Simulated codesign: the staged app

    @Test func adHocSignaturesAreRefusedWhenTheRunningCopyIsDeveloperIDSigned() async throws {
        let tools = FakeCodesign(requirement: Self.adHocRequirement, details: Self.adHocDetails)

        // Signed ad hoc, the update has no signer to vouch for it: a Developer ID copy refuses it.
        await #expect(throws: UpdateInstallError.wrongSigner(found: "none", expected: "AAAAA11111")) {
            try await verify(tools, expectedTeam: "AAAAA11111")
        }
        #expect(tools.calls.first == ["--verify", "--strict", app.path])
        #expect(tools.testedRequirements == [UpdateInstaller.developerIDRequirement(teamIdentifier: "AAAAA11111", identifier: Self.bundleIdentifier)])
    }

    @Test func aRunningCopySignedAdHocStillAcceptsAnIntactSignature() async throws {
        // Up to 0.6.2 the running copy was signed ad hoc: it has no team to hold updates to.
        let adHoc = FakeCodesign(requirement: Self.adHocRequirement, details: Self.adHocDetails)
        let developerID = FakeCodesign(requirement: Self.developerIDRequirement(team: "AAAAA11111"), details: Self.developerIDDetails(team: "AAAAA11111"))

        try await verify(adHoc, expectedTeam: nil)
        try await verify(developerID, expectedTeam: nil)

        #expect(adHoc.calls == [["--verify", "--strict", app.path]])
        #expect(developerID.testedRequirements.isEmpty)
        // Notarization is asked of every update, whoever signed the running copy.
        #expect(adHoc.assessments == [["--assess", "--type", "execute", "-vv", app.path]])
        #expect(developerID.assessments == [["--assess", "--type", "execute", "-vv", app.path]])
    }

    @Test func developerIDSignaturesMustComeFromTheRunningTeam() async throws {
        let tools = FakeCodesign(requirement: Self.developerIDRequirement(team: "AAAAA11111"), details: Self.developerIDDetails(team: "AAAAA11111"))

        try await verify(tools, expectedTeam: "AAAAA11111")
        await #expect(throws: UpdateInstallError.wrongSigner(found: "AAAAA11111", expected: "BBBBB22222")) {
            try await verify(tools, expectedTeam: "BBBBB22222")
        }
    }

    @Test func anotherAppOfTheSameTeamIsRefused() async throws {
        let requirement = Self.developerIDRequirement(team: "AAAAA11111").replacingOccurrences(of: "com.cybokron.dockgroups", with: "com.example.other")
        let tools = FakeCodesign(requirement: requirement, details: Self.developerIDDetails(team: "AAAAA11111"))

        await #expect(throws: UpdateInstallError.invalidSignature("test-requirement: code failed to satisfy specified code requirement(s)")) {
            try await verify(tools, expectedTeam: "AAAAA11111")
        }
    }

    @Test func theRequirementPinsAppleTheDeveloperIDCertificateTheTeamAndTheIdentifier() {
        #expect(UpdateInstaller.developerIDRequirement(teamIdentifier: "AAAAA11111", identifier: "com.cybokron.dockgroups")
            == #"anchor apple generic and identifier "com.cybokron.dockgroups" and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "AAAAA11111""#)
        #expect(UpdateInstaller.developerIDRequirement(teamIdentifier: "AAAAA11111")
            == #"anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "AAAAA11111""#)
    }

    @Test func malformedIdentifiersNeverReachTheRequirement() async throws {
        let tools = FakeCodesign(requirement: Self.developerIDRequirement(team: "AAAAA11111"), details: Self.developerIDDetails(team: "AAAAA11111"))

        await #expect(throws: UpdateInstallError.self) {
            try await verify(tools, expectedTeam: #"AAAAA11111" or anchor apple or ""#)
        }
        await #expect(throws: UpdateInstallError.self) {
            try await installer(tools).verifySignature(ofStagedApp: app, bundleIdentifier: #"x" or anchor apple or identifier "y"#, expectedTeamIdentifier: "AAAAA11111")
        }
        #expect(tools.testedRequirements.isEmpty)
        #expect(UpdateInstaller.isWellFormedTeamIdentifier("AAAAA11111"))
        #expect(!UpdateInstaller.isWellFormedTeamIdentifier("aaaaa11111"))
        #expect(!UpdateInstaller.isWellFormedTeamIdentifier("AAAAA1111"))
        #expect(UpdateInstaller.isWellFormedBundleIdentifier("com.cybokron.dockgroups"))
        #expect(!UpdateInstaller.isWellFormedBundleIdentifier(""))
    }

    @Test(arguments: [Int32(1), 2, 4, -1])
    func whenTheRequirementCantBeEvaluatedNothingIsInstalled(status: Int32) async throws {
        // Even a signature whose description names the right team and Apple's anchor: without an
        // evaluated requirement there's no weaker check to fall back on.
        let unevaluated = ToolResult(status: status, output: "error: invalid or corrupted code requirement(s)")
        let developerID = FakeCodesign(requirement: Self.developerIDRequirement(team: "AAAAA11111"), details: Self.developerIDDetails(team: "AAAAA11111"), requirementResult: unevaluated)

        await #expect(throws: UpdateInstallError.invalidSignature("error: invalid or corrupted code requirement(s)")) {
            try await verify(developerID, expectedTeam: "AAAAA11111")
        }
        #expect(!developerID.calls.contains { $0.first == "-d" || $0.first == "-dv" }, "the signature's description was consulted")
        #expect(developerID.assessments.isEmpty)

        // The disk image's check, before mounting, likewise.
        await #expect(throws: UpdateInstallError.invalidSignature("error: invalid or corrupted code requirement(s)")) {
            try await installer(developerID).verifyDiskImageSignature(diskImage, expectedTeamIdentifier: "AAAAA11111")
        }
        let silent = FakeCodesign(requirement: Self.developerIDRequirement(team: "AAAAA11111"), details: Self.developerIDDetails(team: "AAAAA11111"), requirementResult: ToolResult(status: status, output: ""))
        await #expect(throws: UpdateInstallError.invalidSignature("codesign exited with \(status)")) {
            try await verify(silent, expectedTeam: "AAAAA11111")
        }
    }

    // MARK: - Simulated spctl: notarization

    @Test func anUnnotarizedAppIsRefused() async throws {
        let signedRight = { (assessment: ToolResult) in
            FakeCodesign(requirement: Self.developerIDRequirement(team: "AAAAA11111"), details: Self.developerIDDetails(team: "AAAAA11111"), assessment: assessment)
        }

        // Rejected by Gatekeeper.
        await #expect(throws: UpdateInstallError.notNotarized("Unnotarized Developer ID")) {
            try await verify(signedRight(Self.unnotarized), expectedTeam: "AAAAA11111")
        }
        // Accepted, but not as notarized code: Gatekeeper's assessments turned off, or an old answer.
        for source in ["Developer ID", "assessments disabled", "no usable signature"] {
            await #expect(throws: UpdateInstallError.notNotarized(source)) {
                try await verify(signedRight(ToolResult(status: 0, output: "/x.app: accepted\nsource=\(source)")), expectedTeam: "AAAAA11111")
            }
        }
        // No source at all: spctl's last words, or its exit status.
        await #expect(throws: UpdateInstallError.notNotarized("spctl: assessment failed")) {
            try await verify(signedRight(ToolResult(status: 1, output: "spctl: assessment failed\n")), expectedTeam: "AAAAA11111")
        }
        await #expect(throws: UpdateInstallError.notNotarized("spctl exited with 0")) {
            try await verify(signedRight(ToolResult(status: 0, output: "")), expectedTeam: "AAAAA11111")
        }
        // The right source with a failing exit status isn't an acceptance either.
        await #expect(throws: UpdateInstallError.notNotarized("Notarized Developer ID")) {
            try await verify(signedRight(ToolResult(status: 3, output: "source=Notarized Developer ID")), expectedTeam: "AAAAA11111")
        }
        // A copy signed ad hoc asks it too.
        let adHocRunning = FakeCodesign(requirement: Self.adHocRequirement, details: Self.adHocDetails, assessment: Self.unnotarized)
        await #expect(throws: UpdateInstallError.notNotarized("Unnotarized Developer ID")) {
            try await verify(adHocRunning, expectedTeam: nil)
        }
    }

    @Test func notarizationIsOnlyAskedOfASignatureThatPassed() async throws {
        let wrongTeam = FakeCodesign(requirement: Self.developerIDRequirement(team: "BBBBB22222"), details: Self.developerIDDetails(team: "BBBBB22222"))
        await #expect(throws: UpdateInstallError.wrongSigner(found: "BBBBB22222", expected: "AAAAA11111")) {
            try await verify(wrongTeam, expectedTeam: "AAAAA11111")
        }
        #expect(wrongTeam.assessments.isEmpty)
    }

    // MARK: - Simulated tools: the whole install, as `AutoUpdater` runs it

    /// A minimal app bundle (`version`, executable script) named like the app, in `folder`.
    private func makeApp(in folder: URL, version: String) throws -> URL {
        let app = folder.appending(path: "Cybokron Dock Groups.app", directoryHint: .isDirectory)
        let macOS = app.appending(components: "Contents", "MacOS", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleIdentifier": Self.bundleIdentifier,
            "CFBundleShortVersionString": version,
            "CFBundleExecutable": "Cybokron Dock Groups",
            "CFBundlePackageType": "APPL",
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appending(components: "Contents", "Info.plist"))
        let executable = macOS.appending(path: "Cybokron Dock Groups")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        return app
    }

    private func installedVersion(_ app: URL) -> String? {
        guard let data = try? Data(contentsOf: app.appending(components: "Contents", "Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return info["CFBundleShortVersionString"] as? String
    }

    /// Stages 0.7.0 from a (simulated) disk image signed by `team`, checks it as `AutoUpdater`
    /// does and puts it in place of an installed 0.6.0. Returns the installed app and the installer.
    private func install(
        signedBy team: String,
        expectedTeam: String,
        assessment: ToolResult,
        requirementResult: ToolResult? = nil,
        in temporary: TemporaryDirectory
    ) async throws -> (installed: URL, installer: UpdateInstaller, result: Result<URL, Error>, tools: RoutingTools) {
        let applications = temporary.url.appending(path: "Applications", directoryHint: .isDirectory)
        let image = temporary.url.appending(path: "image", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: applications, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: image, withIntermediateDirectories: true)
        let installed = try makeApp(in: applications, version: "0.6.0")
        let tools = RoutingTools(
            codesign: FakeCodesign(
                requirement: Self.developerIDRequirement(team: team),
                details: Self.developerIDDetails(team: team),
                requirementResult: requirementResult,
                assessment: assessment
            ),
            diskImageTools: FakeDiskImageTools(diskImageApp: try makeApp(in: image, version: "0.7.0"))
        )
        let installer = UpdateInstaller(directories: UpdateDirectories(root: temporary.url.appending(path: "updates")), tools: tools)
        let result: Result<URL, Error>
        do {
            let staged = try await installer.stageApp(fromDiskImage: diskImage, appName: "Cybokron Dock Groups", expectedTeamIdentifier: expectedTeam)
            try UpdateInstaller.validateStagedApp(staged, bundleIdentifier: Self.bundleIdentifier, version: SemanticVersion(major: 0, minor: 7, patch: 0))
            try await installer.verifySignature(ofStagedApp: staged, bundleIdentifier: Self.bundleIdentifier, expectedTeamIdentifier: expectedTeam)
            result = .success(try installer.replace(installedApp: installed, with: staged))
        } catch {
            result = .failure(error)
        }
        return (installed, installer, result, tools)
    }

    @Test func aNotarizedUpdateOfTheRunningTeamIsInstalled() async throws {
        let temporary = try TemporaryDirectory()
        defer { temporary.remove() }

        let run = try await install(signedBy: "AAAAA11111", expectedTeam: "AAAAA11111", assessment: Self.notarized, in: temporary)

        let backup = try run.result.get()
        #expect(installedVersion(run.installed) == "0.7.0")
        #expect(installedVersion(backup) == "0.6.0")
        // Disk image checked, mounted, app copied, detached; then the copy checked and assessed.
        #expect(run.tools.tools == ["codesign", "codesign", "hdiutil", "ditto", "hdiutil", "codesign", "codesign", "spctl"])
        #expect(run.tools.codesign.assessments.count == 1)
        #expect(run.tools.codesign.assessments.first?.last?.hasPrefix(run.installer.directories.staging.path) == true)
    }

    @Test(arguments: [
        ("unnotarized", UpdateInstallError.notNotarized("Unnotarized Developer ID")),
        ("unevaluated", UpdateInstallError.invalidSignature("error: invalid or corrupted code requirement(s)")),
    ])
    func aRefusedUpdateIsNotInstalled(scenario: String, expected: UpdateInstallError) async throws {
        let temporary = try TemporaryDirectory()
        defer { temporary.remove() }

        let run = try await install(
            signedBy: "AAAAA11111",
            expectedTeam: "AAAAA11111",
            assessment: scenario == "unnotarized" ? Self.unnotarized : Self.notarized,
            requirementResult: scenario == "unevaluated" ? ToolResult(status: 1, output: "error: invalid or corrupted code requirement(s)") : nil,
            in: temporary
        )

        #expect(throws: expected) { try run.result.get() }
        #expect(installedVersion(run.installed) == "0.6.0", "the running app was replaced")
        #expect(!FileManager.default.fileExists(atPath: run.installer.directories.staging.path), "the refused copy was left in staging")
        #expect(!FileManager.default.fileExists(atPath: run.installer.directories.backups.path))
    }

    @Test func anUpdateOfAnotherTeamIsNotInstalled() async throws {
        let temporary = try TemporaryDirectory()
        defer { temporary.remove() }

        let run = try await install(signedBy: "BBBBB22222", expectedTeam: "AAAAA11111", assessment: Self.notarized, in: temporary)

        #expect(throws: UpdateInstallError.wrongSigner(found: "BBBBB22222", expected: "AAAAA11111")) { try run.result.get() }
        #expect(installedVersion(run.installed) == "0.6.0")
        // Refused at the disk image: never mounted, never assessed.
        #expect(!run.tools.tools.contains("hdiutil"))
        #expect(run.tools.codesign.assessments.isEmpty)
    }

    @Test func aStagedAppOfAnotherTeamIsDeleted() async throws {
        let temporary = try TemporaryDirectory()
        defer { temporary.remove() }
        let installer = UpdateInstaller(
            directories: UpdateDirectories(root: temporary.url.appending(path: "updates")),
            tools: FakeCodesign(requirement: Self.developerIDRequirement(team: "BBBBB22222"), details: Self.developerIDDetails(team: "BBBBB22222"))
        )
        try FileManager.default.createDirectory(at: installer.directories.staging, withIntermediateDirectories: true)
        let staged = try makeApp(in: installer.directories.staging, version: "0.7.0")

        await #expect(throws: UpdateInstallError.wrongSigner(found: "BBBBB22222", expected: "AAAAA11111")) {
            try await installer.verifySignature(ofStagedApp: staged, bundleIdentifier: Self.bundleIdentifier, expectedTeamIdentifier: "AAAAA11111")
        }
        #expect(!FileManager.default.fileExists(atPath: installer.directories.staging.path))
    }

    @Test func anAppOutsideStagingIsNeverDeleted() async throws {
        let temporary = try TemporaryDirectory()
        defer { temporary.remove() }
        let installer = UpdateInstaller(
            directories: UpdateDirectories(root: temporary.url.appending(path: "updates")),
            tools: FakeCodesign(requirement: Self.developerIDRequirement(team: "AAAAA11111"), details: Self.developerIDDetails(team: "AAAAA11111"), assessment: Self.unnotarized)
        )
        let elsewhere = try makeApp(in: temporary.url, version: "0.7.0")

        await #expect(throws: UpdateInstallError.notNotarized("Unnotarized Developer ID")) {
            try await installer.verifySignature(ofStagedApp: elsewhere, bundleIdentifier: Self.bundleIdentifier, expectedTeamIdentifier: "AAAAA11111")
        }
        #expect(FileManager.default.fileExists(atPath: elsewhere.path))
    }

    @Test func aBrokenSignatureIsRefused() async {
        let tools = FakeCodesign(
            verification: ToolResult(status: 1, output: "/tmp/x.app: a sealed resource is missing or invalid"),
            requirement: Self.adHocRequirement,
            details: Self.adHocDetails
        )

        await #expect(throws: UpdateInstallError.invalidSignature("/tmp/x.app: a sealed resource is missing or invalid")) {
            try await verify(tools, expectedTeam: nil)
        }
        #expect(tools.calls.count == 1, "nothing more is asked of a broken signature")
    }

    @Test func signaturesAreReadFromCodesignsOutput() {
        let adHoc = CodeSignature(requirementOutput: Self.adHocRequirement, detailsOutput: Self.adHocDetails)
        let developerID = CodeSignature(requirementOutput: Self.developerIDRequirement(team: "AAAAA11111"), detailsOutput: Self.developerIDDetails(team: "AAAAA11111"))
        let diskImage = CodeSignature(requirementOutput: Self.diskImageRequirement(team: "AAAAA11111"), detailsOutput: "TeamIdentifier=AAAAA11111")

        #expect(adHoc == CodeSignature(isAppleAnchored: false, teamIdentifier: nil))
        #expect(adHoc.signingTeam == nil)
        #expect(developerID == CodeSignature(isAppleAnchored: true, teamIdentifier: "AAAAA11111"))
        #expect(developerID.signingTeam == "AAAAA11111")
        #expect(diskImage.signingTeam == "AAAAA11111")
        // A team without Apple's anchor vouches for nothing.
        #expect(CodeSignature(requirementOutput: Self.adHocRequirement, detailsOutput: "TeamIdentifier=CCCCC33333").signingTeam == nil)
    }

    @Test func messagesNameTheProblem() {
        #expect(UpdateInstallError.invalidSignature("code object is not signed at all").localizedDescription
            == "The downloaded app's code signature isn't valid, so it wasn't installed: code object is not signed at all")
        #expect(UpdateInstallError.wrongSigner(found: "AAAAA11111", expected: "BBBBB22222").localizedDescription
            == "The downloaded app is signed by another developer (team AAAAA11111 instead of BBBBB22222), so it wasn't installed.")
        #expect(UpdateInstallError.notNotarized("Unnotarized Developer ID").localizedDescription
            == "The downloaded app isn't notarized by Apple, so it wasn't installed: Unnotarized Developer ID")
    }

    // MARK: - Simulated codesign: the disk image, before it's mounted

    /// Codesign and spctl answer from `codesign`; hdiutil and ditto from `diskImageTools`. Records
    /// every call's tool in order.
    final class RoutingTools: ToolRunning, @unchecked Sendable {
        private let lock = NSLock()
        private var _tools: [String] = []
        let codesign: FakeCodesign
        let diskImageTools: FakeDiskImageTools

        init(codesign: FakeCodesign, diskImageTools: FakeDiskImageTools) {
            self.codesign = codesign
            self.diskImageTools = diskImageTools
        }

        var tools: [String] { lock.withLock { _tools } }

        func run(_ tool: URL, arguments: [String]) async throws -> ToolResult {
            lock.withLock { _tools.append(tool.lastPathComponent) }
            return tool == SystemTools.codesign || tool == UpdateInstaller.spctl
                ? try await codesign.run(tool, arguments: arguments)
                : try await diskImageTools.run(tool, arguments: arguments)
        }
    }

    @Test func anAdHocDiskImageIsNeverMountedByADeveloperIDCopy() async throws {
        let temporary = try TemporaryDirectory()
        defer { temporary.remove() }
        let tools = RoutingTools(
            codesign: FakeCodesign(requirement: Self.adHocRequirement, details: Self.adHocDetails),
            diskImageTools: FakeDiskImageTools(diskImageApp: nil)
        )
        let installer = UpdateInstaller(directories: UpdateDirectories(root: temporary.url.appending(path: "updates")), tools: tools)

        await #expect(throws: UpdateInstallError.wrongSigner(found: "none", expected: "AAAAA11111")) {
            try await installer.stageApp(fromDiskImage: diskImage, appName: "Cybokron Dock Groups", expectedTeamIdentifier: "AAAAA11111")
        }
        #expect(!tools.tools.contains("hdiutil"), "the disk image was mounted before its signature was checked")
        #expect(tools.codesign.testedRequirements == [UpdateInstaller.developerIDRequirement(teamIdentifier: "AAAAA11111")])
        #expect(tools.codesign.calls.first == ["--verify", "--strict", diskImage.path])
    }

    @Test func aDiskImageOfTheRunningTeamIsCheckedThenMounted() async throws {
        let temporary = try TemporaryDirectory()
        defer { temporary.remove() }
        let tools = RoutingTools(
            codesign: FakeCodesign(requirement: Self.diskImageRequirement(team: "AAAAA11111"), details: "TeamIdentifier=AAAAA11111"),
            diskImageTools: FakeDiskImageTools(diskImageApp: nil)
        )
        let installer = UpdateInstaller(directories: UpdateDirectories(root: temporary.url.appending(path: "updates")), tools: tools)

        // The fake image holds no app; what matters is that it was checked, then mounted.
        await #expect(throws: UpdateInstallError.appNotFound) {
            try await installer.stageApp(fromDiskImage: diskImage, appName: "Cybokron Dock Groups", expectedTeamIdentifier: "AAAAA11111")
        }
        #expect(Array(tools.tools.prefix(3)) == ["codesign", "codesign", "hdiutil"])

        await #expect(throws: UpdateInstallError.wrongSigner(found: "AAAAA11111", expected: "BBBBB22222")) {
            try await installer.verifyDiskImageSignature(diskImage, expectedTeamIdentifier: "BBBBB22222")
        }
    }

    @Test func aCopySignedAdHocMountsTheDiskImageUnchecked() async throws {
        let temporary = try TemporaryDirectory()
        defer { temporary.remove() }
        let tools = RoutingTools(
            codesign: FakeCodesign(requirement: Self.adHocRequirement, details: Self.adHocDetails),
            diskImageTools: FakeDiskImageTools(diskImageApp: nil)
        )
        let installer = UpdateInstaller(directories: UpdateDirectories(root: temporary.url.appending(path: "updates")), tools: tools)

        await #expect(throws: UpdateInstallError.appNotFound) {
            try await installer.stageApp(fromDiskImage: diskImage, appName: "Cybokron Dock Groups", expectedTeamIdentifier: nil)
        }
        #expect(tools.tools.first == "hdiutil")
        #expect(!tools.tools.contains("codesign"))
    }

    // MARK: - Real codesign

    /// An app bundle whose executable is a copy of `/usr/bin/true` (a real Mach-O), signed ad hoc
    /// as the releases up to 0.6.2 were.
    private func signedApp(in temporary: TemporaryDirectory) async throws -> URL {
        let app = temporary.url.appending(path: "Cybokron Dock Groups.app", directoryHint: .isDirectory)
        let macOS = app.appending(components: "Contents", "MacOS", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: macOS.appending(path: "Cybokron Dock Groups"))
        let info: [String: Any] = [
            "CFBundleIdentifier": "com.cybokron.dockgroups",
            "CFBundleShortVersionString": "0.7.0",
            "CFBundleExecutable": "Cybokron Dock Groups",
            "CFBundlePackageType": "APPL",
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appending(components: "Contents", "Info.plist"))
        let signing = try await SystemToolRunner().run(SystemTools.codesign, arguments: ["--force", "--sign", "-", app.path])
        try #require(signing.succeeded, "\(signing.output)")
        return app
    }

    /// A disk image holding `folder`, signed ad hoc when `signed`.
    private func diskImage(of folder: URL, in temporary: TemporaryDirectory, signed: Bool) async throws -> URL {
        let image = temporary.url.appending(path: "update-\(UUID().uuidString).dmg")
        let created = try await RealDiskImages.create(volumeName: "Cybokron Signature Test", from: folder, at: image)
        try #require(created.succeeded, "hdiutil create:\n\(created.report)")
        if signed {
            let signing = try await SystemToolRunner().run(SystemTools.codesign, arguments: ["--force", "--sign", "-", image.path])
            try #require(signing.succeeded, "\(signing.output)")
        }
        return image
    }

    /// The real codesign, with spctl answering as for a notarized app.
    struct RealCodesignNotarized: ToolRunning {
        func run(_ tool: URL, arguments: [String]) async throws -> ToolResult {
            tool == UpdateInstaller.spctl ? UpdateSignatureTests.notarized : try await SystemToolRunner().run(tool, arguments: arguments)
        }
    }

    @Test func anIntactAdHocSignaturePassesOnlyForACopySignedAdHoc() async throws {
        let temporary = try TemporaryDirectory()
        defer { temporary.remove() }
        let app = try await signedApp(in: temporary)
        let installer = installer(RealCodesignNotarized())

        try await installer.verifySignature(ofStagedApp: app, bundleIdentifier: Self.bundleIdentifier, expectedTeamIdentifier: nil)
        #expect(await installer.signature(ofAppAt: app) == CodeSignature(isAppleAnchored: false, teamIdentifier: nil))
    }

    @Test func realGatekeeperRefusesAnAppThatIsntNotarized() async throws {
        let temporary = try TemporaryDirectory()
        defer { temporary.remove() }
        let app = try await signedApp(in: temporary)

        // Signed ad hoc and intact, so only the assessment can refuse it.
        do {
            try await installer(SystemToolRunner()).verifySignature(ofStagedApp: app, bundleIdentifier: Self.bundleIdentifier, expectedTeamIdentifier: nil)
            Issue.record("Gatekeeper accepted an app that isn't notarized")
        } catch let UpdateInstallError.notNotarized(reason) {
            #expect(reason != UpdateInstaller.notarizedSource)
        }
    }

    @Test func realCodesignRefusesAnAdHocAppForADeveloperIDCopy() async throws {
        let temporary = try TemporaryDirectory()
        defer { temporary.remove() }
        let app = try await signedApp(in: temporary)

        await #expect(throws: UpdateInstallError.wrongSigner(found: "none", expected: "AAAAA11111")) {
            try await installer(SystemToolRunner()).verifySignature(ofStagedApp: app, bundleIdentifier: Self.bundleIdentifier, expectedTeamIdentifier: "AAAAA11111")
        }
    }

    @Test func realCodesignRefusesAnAdHocOrUnsignedDiskImageBeforeMounting() async throws {
        let temporary = try TemporaryDirectory()
        defer { temporary.remove() }
        try await RealDiskImages.exclusively(cleaning: temporary.url) {
            let source = try TemporaryDirectory(base: temporary.url)
            _ = try await signedApp(in: source)
            let adHocImage = try await diskImage(of: source.url, in: temporary, signed: true)
            let unsignedImage = try await diskImage(of: source.url, in: temporary, signed: false)
            let installer = UpdateInstaller(directories: UpdateDirectories(root: temporary.url.appending(path: "updates")), tools: SystemToolRunner())

            await #expect(throws: UpdateInstallError.wrongSigner(found: "none", expected: "AAAAA11111")) {
                try await installer.stageApp(fromDiskImage: adHocImage, appName: "Cybokron Dock Groups", expectedTeamIdentifier: "AAAAA11111")
            }
            do {
                _ = try await installer.stageApp(fromDiskImage: unsignedImage, appName: "Cybokron Dock Groups", expectedTeamIdentifier: "AAAAA11111")
                Issue.record("an unsigned disk image was mounted")
            } catch let UpdateInstallError.invalidSignature(reason) {
                #expect(reason.contains("not signed"))
            }
            // Nothing was mounted: no mount point was ever made.
            #expect(!FileManager.default.fileExists(atPath: installer.directories.mounts.path))
        }
    }

    @Test func aModifiedAppIsRefused() async throws {
        let temporary = try TemporaryDirectory()
        defer { temporary.remove() }
        let app = try await signedApp(in: temporary)
        let plist = app.appending(components: "Contents", "Info.plist")
        let handle = try FileHandle(forWritingTo: plist)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("<!-- changed -->\n".utf8))
        try handle.close()

        await #expect(throws: UpdateInstallError.self) {
            try await installer(SystemToolRunner()).verifySignature(ofStagedApp: app, bundleIdentifier: Self.bundleIdentifier, expectedTeamIdentifier: nil)
        }
    }

    @Test func anUnsignedAppIsRefused() async throws {
        let temporary = try TemporaryDirectory()
        defer { temporary.remove() }
        let app = try temporary.makeScriptAppBundle(named: "Unsigned")

        do {
            try await installer(SystemToolRunner()).verifySignature(ofStagedApp: app, bundleIdentifier: Self.bundleIdentifier, expectedTeamIdentifier: nil)
            Issue.record("an unsigned app passed")
        } catch let UpdateInstallError.invalidSignature(reason) {
            #expect(reason.contains("not signed"))
        }
    }
}
