import AppKit
import SwiftUI

struct MenuContent: View {
    private enum Mode { case list, organize, digest }

    @Environment(AppStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @State private var mode: Mode = .list
    @State private var reauthCredential = ""
    @State private var showReauthCredential = false
    @State private var isSavingReauth = false

    var body: some View {
        VStack(spacing: 0) {
            header
            HairlineDivider()

            content

            if let message = store.errorMessage {
                HairlineDivider()
                errorBanner(message)
            }

            HairlineDivider()
            footer
        }
        .frame(width: 400)
        .background(GalleryTheme.canvas)
        .onChange(of: store.activeProfileID) { _, _ in
            reauthCredential = ""
            showReauthCredential = false
            isSavingReauth = false
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.needsSetup {
            setupPrompt
        } else if store.sessionExpired && store.hasValidServerConfig, let profile = store.activeProfile {
            reauthBlock(profile)
        } else {
            switch mode {
            case .list:
                listContent
            case .organize:
                subHeader(title: "Organize Notes") { mode = .list }
                HairlineDivider()
                OrganizeView { mode = .list }
            case .digest:
                subHeader(title: "Session Digest") { mode = .list }
                HairlineDivider()
                DigestView { mode = .list }
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 2) {
            DayStepperButton(icon: "chevron.left", help: "Previous day", disabled: store.needsSession) {
                store.shiftDay(-1)
            }

            Button {
                store.goToToday()
            } label: {
                Text(store.isToday ? "Today" : DayFormat.title.string(from: store.date))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(GalleryTheme.ink)
                    .lineLimit(1)
                    .padding(.horizontal, 3)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(store.needsSession)
            .opacity(store.needsSession ? 0.45 : 1)
            .help(store.isToday ? "Today" : "Jump to today")

            DayStepperButton(icon: "chevron.right", help: "Next day", disabled: store.needsSession) {
                store.shiftDay(1)
            }

            if store.activeProfile?.environmentKind == .experiment {
                EnvironmentLabel(kind: .experiment)
                    .padding(.leading, 5)
            }

            Spacer(minLength: 6)

            if store.isLoading {
                ProgressView()
                    .controlSize(.small)
                    .padding(.trailing, 4)
            }

            HStack(spacing: 0) {
                ToolbarIconButton(
                    icon: "mic",
                    help: "Voice to tasks (\(HotKeyCenter.shared.shortcut.displayString))",
                    disabled: store.needsSession
                ) {
                    VoiceCaptureController.shared.openAndRecord()
                }
                ToolbarIconButton(
                    icon: "terminal",
                    active: mode == .digest,
                    help: "Digest coding sessions",
                    disabled: store.needsSession
                ) {
                    mode = (mode == .digest ? .list : .digest)
                }
                ToolbarIconButton(
                    icon: "sparkles",
                    active: mode == .organize,
                    help: "Organize notes",
                    disabled: store.needsSession
                ) {
                    mode = (mode == .organize ? .list : .organize)
                }
                ToolbarIconButton(icon: "gearshape", help: "Settings") {
                    openSettings()
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Setup & re-auth

    private var setupPrompt: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Daily Log isn't set up")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(GalleryTheme.ink)
            Text("Finish setup in Connection Setup to start logging tasks.")
                .font(.system(size: 11))
                .foregroundStyle(GalleryTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                Button {
                    openSetup()
                } label: {
                    Text("Open Connection Setup…")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(GalleryTheme.accentText)
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    openSettings()
                } label: {
                    Text("Open Settings…")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 20)
    }

    private func reauthBlock(_ profile: ServerProfile) -> some View {
        let requiresCredential = profile.authMode.requiresCredential
        let trimmed = reauthCredential.trimmingCharacters(in: .whitespacesAndNewlines)
        let canSave = requiresCredential && !trimmed.isEmpty && !isSavingReauth
        let endpoint = endpointText(for: profile)

        return VStack(alignment: .leading, spacing: 10) {
            Text(requiresCredential ? "Session expired" : "Connection issue")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(GalleryTheme.ink)

            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GalleryTheme.ink)
                    .lineLimit(1)
                if !endpoint.isEmpty {
                    Text(endpoint)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }

            if requiresCredential {
                HStack(spacing: 8) {
                    Group {
                        if showReauthCredential {
                            TextField(profile.authMode.credentialPlaceholder, text: $reauthCredential)
                        } else {
                            SecureField(profile.authMode.credentialPlaceholder, text: $reauthCredential)
                        }
                    }
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(GalleryTheme.ink)
                    .onSubmit(saveReauth)

                    Button {
                        showReauthCredential.toggle()
                    } label: {
                        Image(systemName: showReauthCredential ? "eye.slash" : "eye")
                            .font(.system(size: 11))
                            .foregroundStyle(GalleryTheme.mutedInk)
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(showReauthCredential ? "Hide credential" : "Show credential")
                }
                .padding(.vertical, 5)
                .overlay(alignment: .bottom) {
                    HairlineDivider()
                }
            } else {
                Text("This profile doesn't use a credential. Check its destination settings in Settings.")
                    .font(.system(size: 11))
                    .foregroundStyle(GalleryTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 12) {
                if requiresCredential {
                    Button(action: saveReauth) {
                        HStack(spacing: 5) {
                            if isSavingReauth {
                                ProgressView().controlSize(.small)
                            }
                            Text(isSavingReauth ? "Reconnecting…" : "Save & Reconnect")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(canSave ? GalleryTheme.accentText : GalleryTheme.mutedInk)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSave)
                    .keyboardShortcut(.defaultAction)
                }

                Spacer(minLength: 4)

                Button {
                    openSettings()
                } label: {
                    Text("Open Settings…")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Edit connection in Settings")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
    }

    private func endpointText(for profile: ServerProfile) -> String {
        let base = profile.normalizedBaseURL
        if !base.isEmpty { return base }
        switch profile.destinationKind {
        case .webhook:
            return profile.webhook.url.trimmingCharacters(in: .whitespacesAndNewlines)
        case .localFile:
            return profile.localFile.folderPath.trimmingCharacters(in: .whitespacesAndNewlines)
        case .standardAPI:
            return base
        }
    }

    // MARK: - List

    private var listContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            AddBar()
            HairlineDivider()

            if store.pendingDigestDay == store.dayString, !store.pendingDigestDrafts.isEmpty {
                digestNotice
                HairlineDivider()
            }

            TaskList()
        }
    }

    private var digestNotice: some View {
        Button {
            mode = .digest
        } label: {
            HStack(spacing: 8) {
                Text(pendingNoticeText)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(GalleryTheme.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("Review")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(GalleryTheme.accentText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Review digest drafts")
    }

    private var pendingNoticeText: String {
        let drafts = store.pendingDigestDrafts.count
        let sessions = store.pendingDigestSessions.count
        let draftLabel = drafts == 1 ? "1 draft" : "\(drafts) drafts"
        let sessionLabel = sessions == 1 ? "1 coding session" : "\(sessions) coding sessions"
        return "\(draftLabel) from \(sessionLabel)"
    }

    private func subHeader(title: String, onBack: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Button(action: onBack) {
                HStack(spacing: 3) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 9, weight: .bold))
                    Text("Back")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(GalleryTheme.mutedInk)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Back to today's log")

            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(GalleryTheme.ink)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    // MARK: - Banners & footer

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(GalleryTheme.blockedInk)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            Button {
                store.errorMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(GalleryTheme.mutedInk)
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Dismiss error")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture { store.errorMessage = nil }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            profileArea

            Spacer(minLength: 6)

            Text("\(completedCount)/\(store.tasks.count) done")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(GalleryTheme.mutedInk)
                .help("\(completedCount) of \(store.tasks.count) tasks completed")

            if let webURL = store.activeProfile?.resolvedWebURL {
                Link(destination: webURL) {
                    Text("Open Web")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open \(webURL.absoluteString)")
            }

            Button {
                NSApp.terminate(nil)
            } label: {
                Text("Quit")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(GalleryTheme.mutedInk)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Quit Daily Log")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var profileArea: some View {
        if store.profiles.count > 1 {
            Menu {
                ForEach(store.profiles) { profile in
                    Button {
                        Task { await store.selectProfile(profile.id) }
                    } label: {
                        if profile.id == store.activeProfileID {
                            Label("\(profile.name) · \(profile.environmentKind.rawValue)", systemImage: "checkmark")
                        } else {
                            Text("\(profile.name) · \(profile.environmentKind.rawValue)")
                        }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(store.activeProfile?.name ?? "Profile")
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 7, weight: .semibold))
                }
                .foregroundStyle(GalleryTheme.mutedInk)
                .frame(maxWidth: 135, alignment: .leading)
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .help("Switch profile")
        } else {
            Text(footerIdentityLabel)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(GalleryTheme.mutedInk)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 135, alignment: .leading)
        }
    }

    private var completedCount: Int {
        store.tasks.filter { TaskStatus(raw: $0.status) == .completed }.count
    }

    private var footerIdentityLabel: String {
        IdentityLabel.title(
            user: store.user,
            profileName: store.activeProfile?.name,
            capabilities: store.capabilities
        )
    }

    // MARK: - Actions

    private func saveReauth() {
        let raw = reauthCredential.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !isSavingReauth else { return }
        isSavingReauth = true
        Task {
            await store.updateCredential(raw)
            isSavingReauth = false
            if store.sessionExpired {
                store.errorMessage = "Server rejected this credential. Check it and try again."
            } else if store.errorMessage == nil {
                reauthCredential = ""
                showReauthCredential = false
            }
        }
    }

    private func openSettings() {
        openWindow(id: "settings")
        NSApp.activate()
    }

    private func openSetup() {
        openWindow(id: "setup")
        NSApp.activate()
    }
}

// MARK: - Toolbar buttons

private struct ToolbarIconButton: View {
    let icon: String
    var active: Bool = false
    let help: String
    var disabled: Bool = false
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? GalleryTheme.ink : GalleryTheme.mutedInk)
                .frame(width: 26, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(hovering && !disabled ? GalleryTheme.ink.opacity(0.07) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .help(help)
    }
}

private struct DayStepperButton: View {
    let icon: String
    let help: String
    let disabled: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(GalleryTheme.mutedInk)
                .frame(width: 22, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(hovering && !disabled ? GalleryTheme.ink.opacity(0.06) : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .help(help)
    }
}

// MARK: - Add bar

struct AddBar: View {
    @Environment(AppStore.self) private var store
    @State private var text = ""
    @State private var projectID: String?
    @State private var creatingProject = false
    @State private var projectName = ""
    @FocusState private var focused: Field?

    private enum Field { case task, project }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                TextField("Add task…", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(GalleryTheme.ink)
                    .focused($focused, equals: .task)
                    .onSubmit(add)
                    .frame(maxWidth: .infinity, alignment: .leading)

                ProjectMenu(
                    projects: store.projects,
                    selectedID: selected?.id,
                    onSelect: { projectID = $0 },
                    onNew: store.canCreateProjects ? { beginNewProject() } : nil
                )

                if store.canCreateProjects && !creatingProject {
                    Button("New Project…", action: beginNewProject)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .fixedSize()
                        .help("Create a project")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            if creatingProject && store.canCreateProjects {
                HStack(spacing: 8) {
                    TextField("New project name", text: $projectName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(GalleryTheme.ink)
                        .focused($focused, equals: .project)
                        .onSubmit(createProject)
                        .onExitCommand { cancelNewProject() }
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button("Cancel", action: cancelNewProject)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GalleryTheme.mutedInk)

                    Button("Create", action: createProject)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(canCreateProject ? GalleryTheme.accentText : GalleryTheme.mutedInk)
                        .disabled(!canCreateProject)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 9)
            }
        }
        .onAppear { focused = .task }
    }

    private var selected: Project? {
        store.projects.first { $0.id == projectID } ?? store.lastProject
    }

    private var canCreateProject: Bool {
        !projectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func add() {
        guard let id = selected?.id, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let t = text
        text = ""
        Task { await store.addTask(t, projectID: id) }
    }

    private func beginNewProject() {
        guard store.canCreateProjects else { return }
        projectName = ""
        creatingProject = true
        focused = .project
    }

    private func cancelNewProject() {
        projectName = ""
        creatingProject = false
        focused = .task
    }

    private func createProject() {
        let name = projectName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard store.canCreateProjects, !name.isEmpty else { return }
        Task {
            if let p = await store.createProject(name) {
                projectID = p.id
                store.lastProjectID = p.id
            }
            projectName = ""
            creatingProject = false
            focused = .task
        }
    }
}

// MARK: - Task list

struct TaskList: View {
    @Environment(AppStore.self) private var store
    @State private var height: CGFloat = 0

    private struct Group: Identifiable {
        var id: String
        var name: String
        var project: Project?
        var tasks: [LogTask]
    }

    private var groups: [Group] {
        let sortedProjectIDs = store.projects.enumerated()
            .sorted { lhs, rhs in
                if lhs.element.isPinned != rhs.element.isPinned {
                    return lhs.element.isPinned
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element.id)
        var order = sortedProjectIDs
        for t in store.tasks where !order.contains(t.projectId) {
            order.append(t.projectId)
        }
        return order.compactMap { id in
            let items = store.tasks.filter { $0.projectId == id }
            guard !items.isEmpty else { return nil }
            let project = store.projects.first { $0.id == id }
            return Group(
                id: id,
                name: project?.name ?? items.first?.projectName ?? "Other",
                project: project,
                tasks: items
            )
        }
    }

    var body: some View {
        if store.tasks.isEmpty {
            emptyState
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(groups) { group in
                        groupSection(group)
                    }
                }
                .padding(.bottom, 8)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .frame(height: min(max(height, 40), 360))
        }
    }

    private func groupSection(_ group: Group) -> some View {
        let pinned = group.project?.isPinned ?? false
        let done = group.tasks.filter { TaskStatus(raw: $0.status) == .completed }.count

        let header = HStack(spacing: 6) {
            Text(group.name.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(GalleryTheme.mutedInk)
                .lineLimit(1)

            if pinned {
                Text("PINNED")
                    .font(.system(size: 9, weight: .medium))
                    .tracking(0.6)
                    .foregroundStyle(GalleryTheme.mutedInk)
            }

            Spacer(minLength: 6)

            Text("\(done) / \(group.tasks.count)")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(GalleryTheme.mutedInk)
                .help("\(done) of \(group.tasks.count) done")
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 4)
        .contentShape(Rectangle())

        return VStack(alignment: .leading, spacing: 0) {
            if store.canPinProjects, let p = group.project {
                header.contextMenu {
                    Button {
                        Task { await store.togglePin(p) }
                    } label: {
                        Label(p.isPinned ? "Unpin" : "Pin", systemImage: p.isPinned ? "pin.slash" : "pin")
                    }
                }
            } else {
                header
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(group.tasks) { task in
                    TaskRow(task: task)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(store.isToday ? "Nothing logged for today" : "No tasks on this day")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(GalleryTheme.ink)
            Text(store.isToday
                 ? "Press \(HotKeyCenter.shared.shortcut.displayString) for voice capture"
                 : "Pick another day or add a task above")
                .font(.system(size: 11))
                .foregroundStyle(GalleryTheme.mutedInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 22)
    }
}

struct TaskRow: View {
    @Environment(AppStore.self) private var store
    let task: LogTask
    @State private var editing = false
    @State private var draft = ""
    @State private var hovering = false
    @FocusState private var focused: Bool

    private var status: TaskStatus { TaskStatus(raw: task.status) }
    private var isCompleted: Bool { status == .completed }
    private var canEdit: Bool { store.canEditTasks }
    private var canDelete: Bool { store.canDeleteTasks }
    private var hasRowActions: Bool { canEdit || canDelete }
    private var showActions: Bool { hovering && !editing && hasRowActions }

    var body: some View {
        Group {
            if hasRowActions {
                rowBody.contextMenu { taskContextMenu }
            } else {
                rowBody
            }
        }
    }

    private var rowBody: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                if canEdit {
                    Button(action: toggleCompleted) {
                        completionIndicator
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(isCompleted ? "Mark as Not Started" : "Mark as Completed")
                } else {
                    completionIndicator
                        .accessibilityLabel(isCompleted ? "Completed" : "Not completed")
                }

                if editing && canEdit {
                    TextField("", text: $draft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(GalleryTheme.ink)
                        .focused($focused)
                        .onSubmit(save)
                        .onExitCommand { editing = false }
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(task.task)
                        .font(.system(size: 13))
                        .strikethrough(isCompleted, color: GalleryTheme.mutedInk)
                        .foregroundStyle(isCompleted ? GalleryTheme.mutedInk : GalleryTheme.ink)
                        .lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2, perform: edit)
                }

                if hasRowActions {
                    HStack(spacing: 2) {
                        if canEdit {
                            microButton("pencil", help: "Edit task") { edit() }
                        }
                        if canDelete {
                            microButton("trash", help: "Delete task") {
                                Task { await store.delete(task) }
                            }
                        }
                    }
                    .opacity(showActions ? 1 : 0)
                    .allowsHitTesting(showActions)
                    .accessibilityHidden(!showActions)
                }

                if canEdit {
                    StatusMenu(status: status) { newStatus in
                        Task { await store.setStatus(task, newStatus) }
                    }
                } else {
                    StatusChip(status: status)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(hovering ? GalleryTheme.ink.opacity(0.035) : Color.clear)
            .contentShape(Rectangle())

            HairlineDivider(color: GalleryTheme.rowHairline)
        }
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private var completionIndicator: some View {
        Image(systemName: isCompleted ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 14, weight: isCompleted ? .semibold : .regular))
            .foregroundStyle(isCompleted ? GalleryTheme.doneInk : GalleryTheme.mutedInk)
            .frame(width: 20, height: 22)
    }

    @ViewBuilder
    private var taskContextMenu: some View {
        if canEdit {
            Button("Edit", action: edit)
            Button {
                toggleCompleted()
            } label: {
                Text(isCompleted ? "Mark as Not Started" : "Mark as Completed")
            }
        }
        if canEdit && canDelete {
            Divider()
        }
        if canDelete {
            Button("Delete", role: .destructive) {
                Task { await store.delete(task) }
            }
        }
    }

    private func microButton(
        _ systemName: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(GalleryTheme.mutedInk)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func toggleCompleted() {
        let next: TaskStatus = isCompleted ? .notStarted : .completed
        Task { await store.setStatus(task, next) }
    }

    private func edit() {
        guard canEdit else { return }
        draft = task.task
        editing = true
        focused = true
    }

    private func save() {
        editing = false
        guard canEdit else { return }
        let text = draft
        Task { await store.rename(task, to: text) }
    }
}
