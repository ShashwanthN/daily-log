import SwiftUI

struct DigestView: View {
    @Environment(AppStore.self) private var store
    let close: () -> Void

    @State private var sessions: [WorkSession] = []
    @State private var drafts: [Draft] = []
    @State private var showSessions = false
    @State private var loading = false
    @State private var statusText = "Scanning coding sessions…"
    @State private var sending = false
    @State private var reviewHeight: CGFloat = 0
    @State private var sessionsHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            if loading {
                loadingState
            } else if sessions.isEmpty {
                emptyState
            } else {
                sourceSummaryBar
                HairlineDivider()

                if showSessions {
                    sessionPickerList
                } else {
                    draftReviewList
                }
            }
        }
        .background(GalleryTheme.canvas)
        .task(id: store.dayString) {
            await loadAndDigest(forceRescan: false, forceAll: false)
        }
    }

    // MARK: - States

    private var loadingState: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Digesting coding sessions")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GalleryTheme.ink)
                Text(statusText)
                    .font(.system(size: 11))
                    .foregroundStyle(GalleryTheme.mutedInk)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 26)
            .padding(.horizontal, 18)

            HairlineDivider()
            HStack {
                Spacer()
                Button(action: close) {
                    Text("Cancel")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Text("No coding sessions found")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(GalleryTheme.ink)
                Text("Looked in T3 Code, Claude Code, OpenCode, and Antigravity for \(store.isToday ? "today" : DayFormat.title.string(from: store.date)).")
                    .font(.system(size: 11))
                    .foregroundStyle(GalleryTheme.mutedInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 26)
            .padding(.horizontal, 18)

            HairlineDivider()
            HStack(spacing: 10) {
                Button("Rescan") {
                    Task { await loadAndDigest(forceRescan: true, forceAll: false) }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(GalleryTheme.ink)
                .help("Rescan local coding sessions")

                Spacer(minLength: 4)

                Button(action: close) {
                    Text("Close")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
    }

    // MARK: - Summary bar

    private var sourceSummaryBar: some View {
        let counts = sourceCounts
        let summary = SessionSource.allCases.compactMap { source -> String? in
            guard let count = counts[source], count > 0 else { return nil }
            return "\(source.rawValue) \(count)"
        }.joined(separator: " · ")

        return HStack(spacing: 8) {
            Text(summary)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(GalleryTheme.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(summary)
            Spacer(minLength: 4)
            modeToggle
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var sourceCounts: [SessionSource: Int] {
        Dictionary(grouping: sessions, by: \.source).mapValues { $0.count }
    }

    private var modeToggle: some View {
        HStack(spacing: 10) {
            modeToggleButton("Drafts (\(drafts.count))", selected: !showSessions) {
                showSessions = false
            }
            modeToggleButton("Sessions (\(sessions.count))", selected: showSessions) {
                showSessions = true
            }
        }
    }

    private func modeToggleButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.16)) { action() }
        } label: {
            Text(title)
                .font(.system(size: 11, weight: selected ? .semibold : .medium).monospacedDigit())
                .foregroundStyle(selected ? GalleryTheme.ink : GalleryTheme.mutedInk)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : AccessibilityTraits())
    }

    // MARK: - Sessions list

    private var folderGroups: [(key: String, label: String, indices: [Int])] {
        let grouped = Dictionary(grouping: sessions.indices, by: { sessions[$0].folderKey })
        let keys = grouped.keys.sorted { a, b in
            if a == "__NO_PROJECT__" { return false }
            if b == "__NO_PROJECT__" { return true }
            let aMax = grouped[a]?.map { sessions[$0].lastActivity }.max() ?? .distantPast
            let bMax = grouped[b]?.map { sessions[$0].lastActivity }.max() ?? .distantPast
            return aMax > bMax
        }
        return keys.map { key in
            let idxs = grouped[key] ?? []
            let label = key == "__NO_PROJECT__" ? "No Project" : (idxs.first.map { sessions[$0].projectName } ?? "Project")
            return (key: key, label: label, indices: idxs)
        }
    }

    private var sessionPickerList: some View {
        let canRegenerate = !sessions.filter(\.include).isEmpty && Organizer.isAvailable

        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(folderGroups, id: \.key) { group in
                        folderHeader(for: group)
                            .padding(.top, 10)
                            .padding(.bottom, 4)
                        ForEach(group.indices, id: \.self) { index in
                            sessionRow(at: index)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sessionsHeight = $0 }
            }
            .frame(height: min(max(sessionsHeight, 60), 340))

            HairlineDivider()
            HStack(spacing: 10) {
                Button("Rescan") {
                    Task { await loadAndDigest(forceRescan: true, forceAll: false) }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(GalleryTheme.ink)
                .help("Rescan local coding sessions")

                Spacer(minLength: 4)

                Button(action: close) {
                    Text("Cancel")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    showSessions = false
                    Task { await generateDrafts() }
                } label: {
                    Text("Regenerate")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(canRegenerate ? GalleryTheme.accentText : GalleryTheme.mutedInk)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                .disabled(!canRegenerate)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
    }

    private func folderHeader(for group: (key: String, label: String, indices: [Int])) -> some View {
        let allIncluded = !group.indices.isEmpty && group.indices.allSatisfy { sessions[$0].include }
        let path = group.indices.compactMap { sessions[$0].workspacePath }.first

        return HStack(spacing: 6) {
            HStack(spacing: 6) {
                Text(group.label.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(GalleryTheme.mutedInk)
                    .lineLimit(1)
                Text("\(group.indices.count)")
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(GalleryTheme.mutedInk)
            }
            .help(path.map { "Workspace: \(abbreviatedPath($0))" } ?? "No workspace path")

            Spacer(minLength: 4)

            Button(allIncluded ? "None" : "All") {
                let target = !allIncluded
                for index in group.indices {
                    sessions[index].include = target
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(GalleryTheme.mutedInk)
            .help(allIncluded ? "Deselect all sessions in this folder" : "Select all sessions in this folder")
        }
    }

    private func sessionRow(at index: Int) -> some View {
        let session = sessions[index]
        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                Toggle("", isOn: $sessions[index].include)
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.title)
                        .font(.system(size: 13))
                        .lineLimit(2)
                        .foregroundStyle(session.include ? GalleryTheme.ink : GalleryTheme.mutedInk)
                    HStack(spacing: 6) {
                        Text(session.source.rawValue)
                            .font(.system(size: 11))
                            .foregroundStyle(GalleryTheme.mutedInk)
                        if session.alreadyDigested {
                            Text("Digested")
                                .font(.system(size: 11))
                                .foregroundStyle(GalleryTheme.mutedInk)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            HairlineDivider(color: GalleryTheme.rowHairline)
        }
        .opacity(session.include ? 1 : 0.55)
    }

    private func abbreviatedPath(_ path: String) -> String {
        let home = NSHomeDirectory()
        if path == home { return "~" }
        if path.hasPrefix(home + "/") {
            return "~/" + String(path.dropFirst(home.count + 1))
        }
        return path
    }

    // MARK: - Drafts review list

    private var included: [Draft] { drafts.filter(\.include) }
    private var allAlreadyDigested: Bool { !sessions.isEmpty && sessions.allSatisfy(\.alreadyDigested) }
    private var allDraftsIncluded: Bool { !drafts.isEmpty && drafts.allSatisfy(\.include) }

    private var draftReviewList: some View {
        let gate = DraftSendGate(drafts: drafts, canCreateProjects: store.canCreateProjects)
        let canRegenerate = Organizer.isAvailable
        let canSend = gate.canSend && !sending

        return VStack(spacing: 0) {
            if drafts.isEmpty {
                VStack(spacing: 6) {
                    Text(allAlreadyDigested ? "Already up to date" : "No new task drafts")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(GalleryTheme.ink)
                    Text(allAlreadyDigested
                         ? "All \(sessions.count) sessions for this day were already digested with no new activity since."
                         : "Checked sessions didn't add new work beyond what's already logged.")
                        .font(.system(size: 11))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
                .padding(.horizontal, 20)
            } else {
                HStack(spacing: 8) {
                    Text("\(drafts.count) \(drafts.count == 1 ? "draft" : "drafts")")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(GalleryTheme.mutedInk)
                    Spacer(minLength: 4)
                    Button(allDraftsIncluded ? "Deselect All" : "Select All") {
                        let target = !allDraftsIncluded
                        for i in drafts.indices {
                            drafts[i].include = target
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(GalleryTheme.mutedInk)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)

                if gate.missingProjectCount > 0 {
                    Text(gate.missingProjectCount == 1
                         ? "1 selected task needs a project before sending."
                         : "\(gate.missingProjectCount) selected tasks need a project before sending.")
                        .font(.system(size: 11))
                        .foregroundStyle(GalleryTheme.accentText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 8)
                        .help("Assign a project to every included task before sending")
                }

                if let message = gate.newProjectBlockMessage {
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundStyle(GalleryTheme.accentText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 8)
                        .help("Choose an existing project for tasks planned as a new project")
                }

                ScrollView {
                    VStack(spacing: 0) {
                        ForEach($drafts) { $draft in
                            DraftRow(draft: $draft, projects: store.projects, customFields: store.customFields)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 2)
                    .padding(.bottom, 10)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { reviewHeight = $0 }
                }
                .frame(height: min(max(reviewHeight, 50), 340))
            }

            HairlineDivider()
            HStack(spacing: 10) {
                if drafts.isEmpty && !sessions.isEmpty {
                    Button("Re-digest All") {
                        Task { await loadAndDigest(forceRescan: true, forceAll: true) }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Organizer.isAvailable ? GalleryTheme.ink : GalleryTheme.mutedInk)
                    .disabled(!Organizer.isAvailable)
                    .help("Ignore watermarks and re-digest all sessions for this day")
                } else {
                    Button("Regenerate") {
                        Task { await generateDrafts() }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(canRegenerate ? GalleryTheme.ink : GalleryTheme.mutedInk)
                    .disabled(!canRegenerate)
                    .help("Draft tasks from the currently included sessions")
                }

                Spacer(minLength: 4)

                Button(action: close) {
                    Text("Cancel")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button(action: send) {
                    if sending {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Send \(included.count)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(canSend ? GalleryTheme.accentText : GalleryTheme.mutedInk)
                            .contentShape(Rectangle())
                    }
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSend)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
    }

    // MARK: - Actions

    private func loadAndDigest(forceRescan: Bool, forceAll: Bool) async {
        if !forceRescan,
           !forceAll,
           store.pendingDigestDay == store.dayString,
           !store.pendingDigestSessions.isEmpty {
            if !store.needsSetup {
                loading = true
                statusText = "Checking today's logged tasks…"
                await store.loadTasks()
                loading = false
            }
            let pruned = Organizer.filterDuplicates(
                store.pendingDigestDrafts,
                existingTasks: store.tasks,
                projects: store.projects
            )
            store.setPendingDigestDrafts(pruned, for: store.dayString)
            sessions = store.pendingDigestSessions
            drafts = pruned
            return
        }

        loading = true
        statusText = "Scanning T3 Code, Claude Code, OpenCode, Antigravity…"
        store.errorMessage = nil

        _ = await store.pullDigest(for: store.date, forceAll: forceAll)
        if store.pendingDigestDay == store.dayString {
            sessions = store.pendingDigestSessions
            drafts = store.pendingDigestDrafts
        } else {
            sessions = []
            drafts = []
        }
        loading = false
    }

    private func generateDrafts() async {
        guard Organizer.isAvailable else {
            store.errorMessage = "Apple Intelligence is off"
            return
        }
        loading = true
        statusText = "Drafting tasks from \(sessions.filter(\.include).count) sessions…"
        defer { loading = false }

        do {
            if !store.needsSetup {
                await store.loadTasks()
            }
            let recent = await store.fetchRecentTasks(before: store.date)
            drafts = try await Organizer.digest(
                sessions,
                projects: store.projects,
                existingTasks: store.tasks,
                recentTasks: recent,
                defaultStatus: store.defaultStatus,
                customFields: store.customFields,
                onProgress: { statusText = $0 }
            )
            if store.pendingDigestDay == store.dayString {
                store.setPendingDigestDrafts(drafts, for: store.dayString)
            }
            store.errorMessage = drafts.isEmpty ? "No new tasks found in selected sessions" : nil
        } catch {
            store.errorMessage = error.localizedDescription
        }
    }

    private func send() {
        guard DraftSendGate(drafts: drafts, canCreateProjects: store.canCreateProjects).canSend else { return }
        sending = true
        Task {
            defer { sending = false }
            if await store.send(drafts) {
                store.markDigestSent(sessions: sessions, for: store.dayString)
                close()
            }
        }
    }
}
