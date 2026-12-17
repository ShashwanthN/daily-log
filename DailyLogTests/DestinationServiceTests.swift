import Foundation
import Testing
@testable import DailyLog

@Suite("Destination services")
struct DestinationServiceTests {
    private func tempDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DestinationServiceTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    // MARK: Shared ledger registry

    @Test("LocalLedger.shared returns one actor per profile and directory")
    func sharedLedgerIdentity() {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let profileID = UUID()

        let first = LocalLedger.shared(profileID: profileID, directory: directory)
        let second = LocalLedger.shared(profileID: profileID, directory: directory)
        let otherProfile = LocalLedger.shared(profileID: UUID(), directory: directory)
        let otherDirectory = LocalLedger.shared(profileID: profileID, directory: tempDirectory())

        #expect(first === second)
        #expect(first !== otherProfile)
        #expect(first !== otherDirectory)
    }

    @Test("deleteLedger evicts the shared instance so a later ledger starts empty")
    func deleteLedgerEvictsSharedInstance() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let profileID = UUID()

        let first = LocalLedger.shared(profileID: profileID, directory: directory)
        _ = try await first.addProject(name: "Alpha")
        #expect(await first.projects().map(\.name) == ["Alpha"])

        LocalLedger.deleteLedger(profileID: profileID, directory: directory)
        let second = LocalLedger.shared(profileID: profileID, directory: directory)
        #expect(first !== second)
        #expect(await second.projects().isEmpty)

        _ = try await second.addProject(name: "Beta")
        let onDisk = LocalLedger(profileID: profileID, directory: directory)
        #expect(await onDisk.projects().map(\.name) == ["Beta"])
    }

    @Test("concurrent Local files creates through shared ledgers lose no tasks or projects")
    func concurrentLocalFileCreatesLoseNothing() async throws {
        let root = tempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let ledgerDirectory = root.appendingPathComponent("ledger", isDirectory: true)
        let outputDirectory = root.appendingPathComponent("out", isDirectory: true)

        var profile = ServerProfile(name: "Concurrent Local", baseURL: "", authMode: .none)
        profile.destinationKind = .localFile
        profile.localFile = LocalFileConfig(
            folderPath: outputDirectory.path,
            format: .markdown,
            fileNameTemplate: "{{date}}",
            groupByProject: true
        )
        let destinations = (0..<10).map { _ in
            LocalFileDestination(profile: profile, ledgerDirectory: ledgerDirectory)
        }

        try await withThrowingTaskGroup(of: Void.self) { group in
            for (index, destination) in destinations.enumerated() {
                let day = String(format: "2026-12-%02d", index + 1)
                let projectName = "Project \(index)"
                let taskText = "Task \(index)"
                group.addTask {
                    _ = try await destination.createProject(name: projectName)
                    _ = try await destination.createTask(
                        NewTask(
                            projectId: "p\(index)",
                            date: day,
                            task: taskText,
                            status: TaskStatus.notStarted.rawValue,
                            projectName: projectName
                        )
                    )
                }
            }
            try await group.waitForAll()
        }

        let verifier = LocalLedger(profileID: profile.id, directory: ledgerDirectory)
        let projects = await verifier.projects()
        #expect(projects.count == 10)
        #expect(Set(projects.map(\.name)) == Set((0..<10).map { "Project \($0)" }))
        for index in 0..<10 {
            let day = String(format: "2026-12-%02d", index + 1)
            let tasks = await verifier.tasks(date: day)
            #expect(tasks.map(\.task) == ["Task \(index)"])
            #expect(projects.contains { $0.name == tasks.first?.projectName })
        }
    }

    // MARK: Corrupt ledger

    @Test("LocalLedger moves an undecodable file aside and starts empty without deleting it")
    func corruptLedgerMovesAside() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let profileID = UUID()
        let ledgerURL = directory.appendingPathComponent("\(profileID.uuidString).json")
        let corrupt = Data("{ not valid json".utf8)
        try corrupt.write(to: ledgerURL)

        let ledger = LocalLedger(profileID: profileID, directory: directory)
        #expect(await ledger.projects().isEmpty)
        #expect(await ledger.tasks(date: "2026-12-17").isEmpty)
        #expect(!FileManager.default.fileExists(atPath: ledgerURL.path))

        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let backups = names.filter {
            $0.hasPrefix("\(profileID.uuidString).corrupt-") && $0.hasSuffix(".json")
        }
        #expect(backups.count == 1)
        let backupURL = try #require(backups.first.map { directory.appendingPathComponent($0) })
        #expect(try Data(contentsOf: backupURL) == corrupt)

        _ = try await ledger.addProject(name: "Alpha")
        #expect(FileManager.default.fileExists(atPath: ledgerURL.path))
        #expect(try Data(contentsOf: backupURL) == corrupt)
        let reloaded = LocalLedger(profileID: profileID, directory: directory)
        #expect(await reloaded.projects().map(\.name) == ["Alpha"])
    }

    @Test("LocalLedger backs up valid JSON that has the wrong shape")
    func wrongShapeLedgerMovesAside() async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let profileID = UUID()
        let ledgerURL = directory.appendingPathComponent("\(profileID.uuidString).json")
        let original = Data("{\"tasks\":\"not an array\"}".utf8)
        try original.write(to: ledgerURL)

        let ledger = LocalLedger(profileID: profileID, directory: directory)
        #expect(await ledger.projects().isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let backups = names.filter {
            $0.hasPrefix("\(profileID.uuidString).corrupt-") && $0.hasSuffix(".json")
        }
        #expect(backups.count == 1)
        let backupURL = try #require(backups.first.map { directory.appendingPathComponent($0) })
        #expect(try Data(contentsOf: backupURL) == original)
    }

    // MARK: Capabilities

    @Test("DestinationFactory.capabilities matches each destination for every kind and webhook read config")
    func factoryCapabilitiesMatchDestinations() {
        let root = tempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let apiProfile = ServerProfile(name: "API", baseURL: "https://api.example.com")
        let apiDestination = DestinationFactory.make(profile: apiProfile, credential: "tok")
        #expect(DestinationFactory.capabilities(for: apiProfile) == apiDestination.capabilities)
        #expect(apiDestination.capabilities == .full)

        let session = URLSession(configuration: .ephemeral)
        for hasRead in [false, true] {
            var profile = ServerProfile(name: "Webhook", baseURL: "", authMode: .none)
            profile.destinationKind = .webhook
            profile.webhook.url = "https://hooks.example.com/log"
            if hasRead {
                profile.webhook.read = WebhookReadConfig(
                    url: "https://read.example.com/tasks",
                    method: "GET",
                    itemsPath: "data.tasks"
                )
            }
            let ledgerDirectory = root.appendingPathComponent("webhook-ledger-\(hasRead)", isDirectory: true)
            let destination = WebhookDestination(
                profile: profile,
                credential: "",
                session: session,
                ledgerDirectory: ledgerDirectory
            )
            #expect(DestinationFactory.capabilities(for: profile) == destination.capabilities)
            #expect(destination.capabilities == [.listTasks, .listProjects, .createProjects, .pinProjects])
        }

        var localProfile = ServerProfile(name: "Local", baseURL: "", authMode: .none)
        localProfile.destinationKind = .localFile
        localProfile.localFile.folderPath = root.appendingPathComponent("files").path
        let localDestination = LocalFileDestination(
            profile: localProfile,
            ledgerDirectory: root.appendingPathComponent("local-ledger", isDirectory: true)
        )
        #expect(DestinationFactory.capabilities(for: localProfile) == localDestination.capabilities)
        #expect(localDestination.capabilities == [
            .listTasks, .editTasks, .deleteTasks, .listProjects, .createProjects, .pinProjects,
        ])
    }

    // MARK: Error presentation

    @Test("401 for a non-credential profile shows a message and does not stick sessionExpired")
    func unauthorizedWithoutCredential() {
        let nonCredential = AppStoreErrorPolicy.presentation(for: APIError.unauthorized, requiresCredential: false)
        #expect(nonCredential.sessionExpired == false)
        #expect(nonCredential.message == "The server rejected the request (401). Check the server configuration in Settings.")

        let credential = AppStoreErrorPolicy.presentation(for: APIError.unauthorized, requiresCredential: true)
        #expect(credential.sessionExpired == true)
        #expect(credential.message == nil)

        let noSession = AppStoreErrorPolicy.presentation(for: APIError.noSession, requiresCredential: true)
        #expect(noSession.sessionExpired == nil)
        #expect(noSession.message == nil)

        let server = AppStoreErrorPolicy.presentation(for: APIError.server(500, "boom"), requiresCredential: false)
        #expect(server.sessionExpired == nil)
        #expect(server.message == "boom")

        let destination = AppStoreErrorPolicy.presentation(
            for: DestinationError.io("Couldn't write file"),
            requiresCredential: true
        )
        #expect(destination.sessionExpired == nil)
        #expect(destination.message == "Couldn't write file")
    }
}
