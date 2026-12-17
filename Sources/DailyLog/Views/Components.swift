import AppKit
import SwiftUI

// MARK: - Gallery Theme

/// Adaptive palette and hairline tokens for the Gallery Checklist visual system.
enum GalleryTheme {
    static let canvas = adaptive(light: 0xF6F5F0, dark: 0x17181A)
    static let elevated = adaptive(light: 0xEFECE4, dark: 0x202225)
    static let ink = adaptive(light: 0x18181B, dark: 0xECEBE6)
    static let mutedInk = adaptive(light: 0x646469, dark: 0x949499)
    static let hairline = adaptive(light: 0x18181B, lightAlpha: 0.09, dark: 0xECEBE6, darkAlpha: 0.10)
    static let rowHairline = adaptive(light: 0x18181B, lightAlpha: 0.065, dark: 0xECEBE6, darkAlpha: 0.07)
    static let accent = adaptive(light: 0xC84B31, dark: 0xE06246)
    static let accentText = adaptive(light: 0xB33F27, dark: 0xE06246)
    static let doneInk = adaptive(light: 0x1F7A4C, dark: 0x4CA676)
    static let tomorrowInk = adaptive(light: 0x2563EB, dark: 0x60A5FA)
    static let blockedInk = adaptive(light: 0xB91C1C, dark: 0xF87171)

    private static func adaptive(
        light: UInt32,
        lightAlpha: CGFloat = 1,
        dark: UInt32,
        darkAlpha: CGFloat = 1
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: isDark ? darkAlpha : lightAlpha
            )
        })
    }
}

/// Flat 1 px rule used to separate surfaces, sections, and rows.
struct HairlineDivider: View {
    var color: Color = GalleryTheme.hairline

    init(color: Color = GalleryTheme.hairline) {
        self.color = color
    }

    var body: some View {
        Rectangle()
            .fill(color)
            .frame(maxWidth: .infinity)
            .frame(height: 1)
    }
}

/// Experimental environment marker, rendered only for `.experiment`.
struct EnvironmentLabel: View {
    let kind: EnvironmentKind

    @ViewBuilder
    var body: some View {
        if kind == .experiment {
            Text("EXPERIMENT")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.9)
                .foregroundStyle(GalleryTheme.accentText)
                .lineLimit(1)
                .fixedSize()
                .help("Experiment API environment")
        }
    }
}

// MARK: - Task status

extension TaskStatus {
    var textColor: Color {
        switch self {
        case .completed: GalleryTheme.doneInk
        case .inProgress: GalleryTheme.accentText
        case .notStarted: GalleryTheme.mutedInk
        case .tomorrow: GalleryTheme.tomorrowInk
        case .blocked: GalleryTheme.blockedInk
        }
    }
}

/// Borderless menu that shows the plain colored status label and lets the user pick another status.
struct StatusMenu: View {
    let status: TaskStatus
    let onSelect: (TaskStatus) -> Void

    var body: some View {
        Menu {
            ForEach(TaskStatus.allCases) { s in
                Button {
                    onSelect(s)
                } label: {
                    if s == status {
                        Label(s.rawValue, systemImage: "checkmark")
                    } else {
                        Text(s.rawValue)
                    }
                }
            }
        } label: {
            StatusChip(status: status)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Status: \(status.rawValue)")
    }
}

/// Plain colored status text with no dot, background, or capsule.
struct StatusChip: View {
    let status: TaskStatus

    var body: some View {
        Text(status.rawValue)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(status.textColor)
            .lineLimit(1)
            .fixedSize()
    }
}

// MARK: - Project picker

/// Borderless inline project menu with a free-form "New Project…" action.
struct ProjectMenu: View {
    let projects: [Project]
    let selectedID: String?
    var suggestedName: String? = nil
    let onSelect: (String) -> Void
    var onSuggested: (() -> Void)? = nil
    var onNew: (() -> Void)? = nil

    var body: some View {
        Menu {
            ForEach(projects) { p in
                Button {
                    onSelect(p.id)
                } label: {
                    if p.id == selectedID {
                        Label(p.name, systemImage: "checkmark")
                    } else {
                        Text(p.name)
                    }
                }
            }
            if let suggestedName, let onSuggested {
                Divider()
                Button(action: onSuggested) {
                    Label("New: \(suggestedName)", systemImage: "plus.circle")
                }
            }
            if let onNew {
                Divider()
                Button("New Project…", action: onNew)
            }
        } label: {
            HStack(spacing: 3) {
                Text(label)
                    .font(.system(size: 11, weight: isUnassigned ? .semibold : .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(GalleryTheme.mutedInk)
            }
            .foregroundStyle(tint)
            .padding(.vertical, 2)
            .frame(maxWidth: 120, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help(isUnassigned ? "Choose a project before sending" : label)
    }

    private var isUnassigned: Bool { selectedID == nil && suggestedName == nil }
    private var isSuggested: Bool { selectedID == nil && suggestedName != nil }

    private var tint: Color {
        if isUnassigned { return GalleryTheme.accentText }
        if isSuggested { return GalleryTheme.mutedInk }
        return GalleryTheme.ink
    }

    private var label: String {
        if let p = projects.first(where: { $0.id == selectedID }) { return p.name }
        if let suggestedName { return "New: \(suggestedName)" }
        return "Project"
    }
}

// MARK: - Draft review

/// Flat, hairline-separated editable row in a draft review list.
struct DraftRow: View {
    @Binding var draft: Draft
    let projects: [Project]
    var customFields: [CustomFieldDef] = []

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                Toggle("", isOn: $draft.include)
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                TextField("Task description", text: $draft.task)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(draft.include ? GalleryTheme.ink : GalleryTheme.mutedInk)
                    .strikethrough(!draft.include, color: GalleryTheme.mutedInk)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ProjectMenu(
                    projects: projects,
                    selectedID: draft.projectID,
                    suggestedName: draft.newProjectName,
                    onSelect: {
                        draft.projectID = $0
                        draft.newProjectName = nil
                    },
                    onSuggested: { draft.projectID = nil }
                )
                StatusMenu(status: draft.status) { draft.status = $0 }
            }
            .padding(.top, 8)
            .padding(.bottom, customFields.isEmpty ? 8 : 4)
            .opacity(draft.include ? 1 : 0.55)

            if !customFields.isEmpty {
                HStack(spacing: 12) {
                    ForEach(customFields) { field in
                        CustomFieldControl(field: field, value: extraBinding(field.normalizedKey))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 24)
                .padding(.bottom, 8)
                .opacity(draft.include ? 1 : 0.55)
            }

            HairlineDivider(color: GalleryTheme.rowHairline)
        }
    }
}

extension DraftRow {
    fileprivate func extraBinding(_ key: String) -> Binding<String> {
        Binding(
            get: { draft.extras[key] ?? "" },
            set: { draft.extras[key] = $0 }
        )
    }
}

/// Compact single-line editor for one custom field: a menu for choices, a small text field for free text.
struct CustomFieldControl: View {
    let field: CustomFieldDef
    @Binding var value: String

    var body: some View {
        if field.isChoice {
            Menu {
                Button("None") { value = "" }
                Divider()
                ForEach(field.cleanOptions, id: \.self) { option in
                    Button {
                        value = option
                    } label: {
                        if option.caseInsensitiveCompare(value) == .orderedSame {
                            Label(option, systemImage: "checkmark")
                        } else {
                            Text(option)
                        }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(field.label).foregroundStyle(GalleryTheme.mutedInk)
                    Text(value.isEmpty ? "—" : value).foregroundStyle(GalleryTheme.ink)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(GalleryTheme.mutedInk)
                }
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 150, alignment: .leading)
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("\(field.label): \(value.isEmpty ? "none" : value)")
        } else {
            HStack(spacing: 4) {
                Text(field.label)
                    .foregroundStyle(GalleryTheme.mutedInk)
                    .lineLimit(1)
                    .fixedSize()
                TextField("", text: $value)
                    .textFieldStyle(.plain)
                    .foregroundStyle(GalleryTheme.ink)
                    .lineLimit(1)
                    .frame(minWidth: 50, maxWidth: 110)
            }
            .font(.system(size: 11, weight: .medium))
            .help(field.label)
        }
    }
}

// MARK: - Audio

/// Minimal 2 px audio level bar with a hairline track and accent fill.
struct AudioMeterBar: View {
    let level: Float

    var body: some View {
        GeometryReader { geo in
            let progress = CGFloat(min(max(level, 0), 1))
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(GalleryTheme.hairline)
                Rectangle()
                    .fill(GalleryTheme.accent)
                    .frame(width: max(0, geo.size.width * progress))
            }
        }
        .frame(height: 2)
        .animation(.easeOut(duration: 0.07), value: level)
        .accessibilityLabel("Audio level")
    }
}
