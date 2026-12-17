import SwiftUI

struct LocalFileEditor: View {
    @Binding var config: LocalFileConfig

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            folderField

            VStack(alignment: .leading, spacing: 4) {
                DestinationFieldLabel("Format")
                DestinationInlineMenu(
                    options: LocalFileFormat.allCases,
                    title: { $0.displayName },
                    selection: $config.format
                )
            }

            VStack(alignment: .leading, spacing: 4) {
                DestinationFieldLabel("File Name Template")
                TextField("{{date}}", text: $config.fileNameTemplate)
                    .destinationField()
                DestinationCaption("{{date}} expands to yyyy-MM-dd.")
            }

            VStack(alignment: .leading, spacing: 4) {
                Toggle(isOn: $config.groupByProject) {
                    Text("Group by project")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(GalleryTheme.ink)
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(config.format != .markdown)
                DestinationCaption(
                    config.format == .markdown
                        ? "Adds a project heading for each group of tasks."
                        : "Grouping applies to Markdown files only."
                )
            }

            previewRow
        }
    }

    private var trimmedFolder: String {
        config.folderPath.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var suggestedFolder: String {
        DestinationFormLogic.suggestedLocalFolder()
    }

    private var folderField: some View {
        VStack(alignment: .leading, spacing: 4) {
            DestinationFieldLabel("Folder")
            HStack(alignment: .center, spacing: 10) {
                TextField(suggestedFolder, text: $config.folderPath)
                    .destinationField()
                Button {
                    if let picked = DestinationFolderPicker.chooseFolder(
                        currentPath: config.folderPath,
                        suggestedPath: suggestedFolder
                    ) {
                        config.folderPath = picked
                    }
                } label: {
                    Text("Choose…")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(GalleryTheme.ink)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Choose a folder for the daily task files")
            }
            if trimmedFolder.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    DestinationCaption("Suggested: \(suggestedFolder)")
                    Spacer(minLength: 8)
                    Button {
                        config.folderPath = suggestedFolder
                    } label: {
                        Text("Use Suggested Folder")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(GalleryTheme.ink)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Use \(suggestedFolder)")
                }
            } else {
                DestinationCaption("Files are created on first write. The folder is created if it doesn't exist.")
            }
        }
    }

    private var previewRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            DestinationFieldLabel("Preview")
            Text(DestinationFormLogic.fileNamePreview(template: config.fileNameTemplate, format: config.format))
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundStyle(GalleryTheme.ink)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
}
