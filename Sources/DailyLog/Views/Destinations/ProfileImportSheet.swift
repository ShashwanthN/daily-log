import SwiftUI

/// Confirmation sheet shown before any profile from a `.dailylog` file is saved.
struct ProfileImportSheet: View {
    let preview: ImportPreview
    let onCancel: () -> Void
    let onImport: ([ImportedProfile]) -> Void

    @State private var selectedIDs: Set<UUID>
    @State private var showSkipped = false

    init(
        preview: ImportPreview,
        onCancel: @escaping () -> Void,
        onImport: @escaping ([ImportedProfile]) -> Void
    ) {
        self.preview = preview
        self.onCancel = onCancel
        self.onImport = onImport
        _selectedIDs = State(initialValue: Set(preview.profiles.map(\.id)))
    }

    private var selectedProfiles: [ImportedProfile] {
        preview.profiles.filter { selectedIDs.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            HairlineDivider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(preview.profiles) { imported in
                        profileRow(imported)
                        HairlineDivider(color: GalleryTheme.rowHairline)
                    }
                    if !preview.rejected.isEmpty {
                        skippedSection
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 400)
            HairlineDivider()
            footer
        }
        .frame(width: 480)
        .background(GalleryTheme.canvas)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Import Profiles")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(GalleryTheme.ink)
            Text("Only import files from people you trust. These profiles will send your tasks to the addresses shown.")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(GalleryTheme.accentText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private func profileRow(_ imported: ImportedProfile) -> some View {
        let summary = ProfileImportSummary(imported)
        let isSelected = selectedIDs.contains(imported.id)
        return HStack(alignment: .top, spacing: 10) {
            Toggle("Include profile", isOn: binding(for: imported.id))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .padding(.top, 1)
                .help(isSelected ? "Import this profile" : "Skip this profile")

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(summary.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(GalleryTheme.ink)
                        .lineLimit(1)
                    DestinationKindBadge(kind: summary.destinationKind)
                    if summary.destinationKind == .standardAPI {
                        Text("DAILY LOG API")
                            .font(.system(size: 9, weight: .semibold))
                            .tracking(0.7)
                            .foregroundStyle(GalleryTheme.mutedInk)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    if summary.destinationKind != .localFile {
                        EnvironmentLabel(kind: summary.environmentKind)
                    }
                }

                detail("Destination", summary.destination)
                detail("Auth", summary.auth)
                detail("Headers", summary.headerNames.isEmpty ? "None" : summary.headerNames.joined(separator: ", "))
                detail("Custom fields", summary.customFieldLabels.isEmpty ? "None" : summary.customFieldLabels.joined(separator: ", "))
                detail("Status mapping", summary.statusMapping)

                if summary.needsCredential {
                    Text("You'll add your own credential after importing")
                        .font(.system(size: 10.5))
                        .foregroundStyle(GalleryTheme.mutedInk)
                }
                if !summary.blankedHeaders.isEmpty {
                    Text("Needs a value: \(summary.blankedHeaders.joined(separator: ", "))")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(GalleryTheme.accentText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(summary.warnings.enumerated()), id: \.offset) { _, warning in
                    Text(warning)
                        .font(.system(size: 10.5))
                        .foregroundStyle(GalleryTheme.accentText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(isSelected ? 1 : 0.55)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func detail(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(GalleryTheme.mutedInk)
                .frame(width: 88, alignment: .leading)
            Text(value)
                .font(.system(size: 11))
                .foregroundStyle(GalleryTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }

    private var skippedSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    showSkipped.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .rotationEffect(.degrees(showSkipped ? 90 : 0))
                    Text("Skipped (\(preview.rejected.count))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(GalleryTheme.ink)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(showSkipped ? "Hide skipped profiles" : "Show skipped profiles")
            .padding(.horizontal, 20)
            .padding(.vertical, 10)

            if showSkipped {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(preview.rejected.enumerated()), id: \.offset) { _, reason in
                        Text(reason)
                            .font(.system(size: 10.5))
                            .foregroundStyle(GalleryTheme.mutedInk)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 16) {
            Spacer(minLength: 0)
            Button {
                onCancel()
            } label: {
                Text("Cancel")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(GalleryTheme.ink)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)

            Button {
                onImport(selectedProfiles)
            } label: {
                Text(importTitle)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(selectedProfiles.isEmpty ? GalleryTheme.mutedInk : GalleryTheme.accentText)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(selectedProfiles.isEmpty)
            .keyboardShortcut(.defaultAction)
            .help("Save the selected profiles without activating them")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var importTitle: String {
        let count = selectedProfiles.count
        return count == 1 ? "Import 1 Profile" : "Import \(count) Profiles"
    }

    private func binding(for id: UUID) -> Binding<Bool> {
        Binding(
            get: { selectedIDs.contains(id) },
            set: { include in
                if include {
                    selectedIDs.insert(id)
                } else {
                    selectedIDs.remove(id)
                }
            }
        )
    }
}
