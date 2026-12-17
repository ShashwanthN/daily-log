import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Native panels and file checks for `.dailylog` profile files.
enum ProfileFilePanels {
    static let allowedExtensions = [ProfileBundle.fileExtension, "json"]

    static var allowedContentTypes: [UTType] {
        var types: [UTType] = []
        if let dailylog = UTType(filenameExtension: ProfileBundle.fileExtension, conformingTo: .json) {
            types.append(dailylog)
        }
        types.append(.json)
        return types
    }

    static func isAllowedFileExtension(_ url: URL) -> Bool {
        allowedExtensions.contains(url.pathExtension.lowercased())
    }

    /// Reads a profile file after checking its extension and size against `ProfileExchange.maxFileBytes`.
    static func readProfileData(from url: URL) throws -> Data {
        guard url.isFileURL, isAllowedFileExtension(url) else {
            throw ProfileExchangeError.notAProfileFile
        }
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        if values?.isRegularFile == false {
            throw ProfileExchangeError.unreadable("it isn't a regular file.")
        }
        if let size = values?.fileSize, size > ProfileExchange.maxFileBytes {
            throw ProfileExchangeError.tooLarge
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw ProfileExchangeError.unreadable(error.localizedDescription)
        }
        guard data.count <= ProfileExchange.maxFileBytes else { throw ProfileExchangeError.tooLarge }
        return data
    }

    @MainActor
    static func chooseProfileFile() -> Data? {
        let panel = NSOpenPanel()
        panel.title = "Import Profiles"
        panel.prompt = "Choose"
        panel.message = "Choose a Daily Log profile file."
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = allowedContentTypes
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            return try readProfileData(from: url)
        } catch {
            showAlert(title: "Couldn't Import Profiles", message: error.localizedDescription)
            return nil
        }
    }

    @MainActor
    static func exportProfiles(_ profiles: [ServerProfile]) {
        guard !profiles.isEmpty else { return }
        let panel = NSSavePanel()
        panel.title = "Export Profiles"
        panel.prompt = "Export"
        panel.message = "This file contains no credentials, but check it before sharing it publicly."
        panel.nameFieldStringValue = ProfileExchange.suggestedFileName(for: profiles)
        panel.allowedContentTypes = allowedContentTypes
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try ProfileExchange.encode(ProfileExchange.export(profiles))
            try data.write(to: url, options: .atomic)
        } catch {
            showAlert(title: "Couldn't Export Profiles", message: error.localizedDescription)
        }
    }

    @MainActor
    private static func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
