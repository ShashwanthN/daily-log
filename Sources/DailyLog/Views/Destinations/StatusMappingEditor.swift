import SwiftUI

struct StatusMappingEditor: View {
    @Binding var mapping: StatusMapping

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                DestinationCaption("Destination label for each Daily Log status. Leave a row blank to use the same label.")
                Spacer(minLength: 8)
                Button {
                    mapping = .identity
                } label: {
                    Text("Reset")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(mapping.isIdentity ? GalleryTheme.mutedInk : GalleryTheme.ink)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(mapping.isIdentity)
                .help("Use the canonical status label for every row")
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(TaskStatus.allCases) { status in
                    HStack(spacing: 8) {
                        Text(status.rawValue)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(GalleryTheme.ink)
                            .frame(width: 92, alignment: .leading)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(GalleryTheme.mutedInk)
                        TextField(status.rawValue, text: labelBinding(for: status))
                            .destinationField()
                    }
                }
            }
        }
    }

    private func labelBinding(for status: TaskStatus) -> Binding<String> {
        Binding(
            get: { mapping.labels[status.rawValue] ?? "" },
            set: { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    mapping.labels.removeValue(forKey: status.rawValue)
                } else {
                    mapping.labels[status.rawValue] = newValue
                }
            }
        )
    }
}
