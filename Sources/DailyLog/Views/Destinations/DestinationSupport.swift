import AppKit
import SwiftUI

/// Segmented picker for the three destination kinds.
struct DestinationKindPicker: View {
    @Binding var selection: DestinationKind

    var body: some View {
        Picker("Destination", selection: $selection) {
            ForEach(DestinationKind.allCases) { kind in
                Text(kind.displayName).tag(kind)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
    }
}

/// Small kind marker for profile rows; standard API profiles stay visually unchanged.
struct DestinationKindBadge: View {
    let kind: DestinationKind

    @ViewBuilder
    var body: some View {
        if kind != .standardAPI {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 9, weight: .semibold))
                Text(label)
                    .font(.system(size: 9, weight: .semibold))
                    .tracking(0.7)
            }
            .foregroundStyle(GalleryTheme.mutedInk)
            .lineLimit(1)
            .fixedSize()
            .help(kind.displayName)
        }
    }

    private var icon: String {
        kind == .webhook ? "arrow.up.right.square" : "folder"
    }

    private var label: String {
        kind == .webhook ? "WEBHOOK" : "LOCAL"
    }
}

struct DestinationFieldLabel: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(GalleryTheme.mutedInk)
    }
}

struct DestinationCaption: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 10.5))
            .foregroundStyle(GalleryTheme.mutedInk)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct DestinationInlineMenu<Option: Hashable>: View {
    let options: [Option]
    let title: (Option) -> String
    @Binding var selection: Option

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { option in
                Button {
                    selection = option
                } label: {
                    if option == selection {
                        Label(title(option), systemImage: "checkmark")
                    } else {
                        Text(title(option))
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(title(selection))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GalleryTheme.ink)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(GalleryTheme.mutedInk)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

struct DestinationFieldModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(.system(size: 12.5))
            .foregroundStyle(GalleryTheme.ink)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) {
                HairlineDivider(color: GalleryTheme.hairline)
            }
    }
}

extension View {
    func destinationField() -> some View {
        modifier(DestinationFieldModifier())
    }
}

/// Native folder chooser shared by the local-file editor.
enum DestinationFolderPicker {
    @MainActor
    static func chooseFolder(currentPath: String, suggestedPath: String) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = "Choose a folder for Daily Log task files."

        let current = DestinationFormLogic.resolvedFolderPath(currentPath)
        let preferred = current.isEmpty ? suggestedPath : current
        let url = URL(fileURLWithPath: preferred, isDirectory: true)
        if FileManager.default.fileExists(atPath: url.path) {
            panel.directoryURL = url
        } else {
            let parent = url.deletingLastPathComponent()
            if FileManager.default.fileExists(atPath: parent.path) {
                panel.directoryURL = parent
            }
            panel.nameFieldStringValue = url.lastPathComponent
        }
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}
