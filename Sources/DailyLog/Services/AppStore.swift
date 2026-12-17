import Foundation
import Observation
import ServiceManagement
import UserNotifications

@MainActor
@Observable
final class AppStore {
    static let shared = AppStore()

    // Server configuration
    private(set) var profiles: [ServerProfile] = []
    private(set) var activeProfileID: UUID?
    private(set) var activeCredential: String?

    // Session
    private(set) var user: User?
    var sessionExpired = false

    // Data
    private(set) var projects: [Project] = []
    private(set) var tasks: [LogTask] = []
    var date = Calendar.current.startOfDay(for: .now)
    private(set) var todayLogged = true
    private(set) var isLoading = false
    var errorMessage: String?
    private(set) var pendingDigestDay: String?
    private(set) var pendingDigestSessions: [WorkSession] = []
    private(set) var pendingDigestDrafts: [Draft] = []
    private(set) var isPullingDigest = false
    private(set) var lastDigestStatus: String?

    // Settings
    var lastProjectID: String? { didSet { defaults.set(lastProjectID, forKey: "lastProjectID") } }
    var defaultStatus: TaskStatus { didSet { defaults.set(defaultStatus.rawValue, forKey: "defaultStatus") } }
    var noteName: String { didSet { defaults.set(noteName, forKey: "noteName") } }
    var reminderEnabled: Bool { didSet { defaults.set(reminderEnabled, forKey: "reminderEnabled"); if reminderEnabled { requestNotifications() } } }
    var reminderTime: Date { didSet { defaults.set(reminderTime.timeIntervalSinceReferenceDate, forKey: "reminderTime") } }
    var eodDigestEnabled: Bool { didSet { defaults.set(eodDigestEnabled, forKey: "eodDigestEnabled"); if eodDigestEnabled { requestNotifications() } } }
    var eodDigestTime: Date { didSet { defaults.set(eodDigestTime.timeIntervalSinceReferenceDate, forKey: "eodDigestTime") } }

    private let defaults = UserDefaults.standard
    private var timer: Timer?

    private init() {
        let storage = UserDefaults.standard

        var loadedProfiles: [ServerProfile] = []
        if let data = storage.data(forKey: "serverProfiles"),
           let decoded = try? JSONDecoder().decode([ServerProfile].self, from: data) {
            loadedProfiles = decoded
        }
        if loadedProfiles.isEmpty, let seeded = ServerConfigDefaults.defaultProfile() {
            loadedProfiles = [seeded]
            if let data = try? JSONEncoder().encode(loadedProfiles) {
                storage.set(data, forKey: "serverProfiles")
            }
        }
        let storedActiveID = storage.string(forKey: "activeProfileID").flatMap { UUID(uuidString: $0) }
        let resolvedActiveID: UUID?
        if let storedActiveID, loadedProfiles.contains(where: { $0.id == storedActiveID }) {
            resolvedActiveID = storedActiveID
        } else if let first = loadedProfiles.first {
            resolvedActiveID = first.id
            storage.set(first.id.uuidString, forKey: "activeProfileID")
        } else {
            resolvedActiveID = nil
            storage.removeObject(forKey: "activeProfileID")
        }

        let resolvedCredential: String?
        if let id = resolvedActiveID {
            let stored = Keychain.read(account: Keychain.accountKey(for: id))
            resolvedCredential = (stored?.isEmpty ?? true) ? nil : stored
        } else {
            resolvedCredential = nil
        }

        profiles = loadedProfiles
        activeProfileID = resolvedActiveID
        activeCredential = resolvedCredential

        lastProjectID = storage.string(forKey: "lastProjectID")
        defaultStatus = TaskStatus(raw: storage.string(forKey: "defaultStatus") ?? TaskStatus.notStarted.rawValue)
        noteName = storage.string(forKey: "noteName") ?? ""
        reminderEnabled = storage.bool(forKey: "reminderEnabled")
        let t = storage.double(forKey: "reminderTime")
        reminderTime = t > 0 ? Date(timeIntervalSinceReferenceDate: t)
            : Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: .now)!
        eodDigestEnabled = storage.object(forKey: "eodDigestEnabled") == nil ? true : storage.bool(forKey: "eodDigestEnabled")
        let dt = storage.double(forKey: "eodDigestTime")
        eodDigestTime = dt > 0 ? Date(timeIntervalSinceReferenceDate: dt)
            : Calendar.current.date(bySettingHour: 18, minute: 30, second: 0, of: .now)!

        Task { await refresh() }
        HotKeyCenter.shared.onTrigger = {
            VoiceCaptureController.shared.handleGlobalHotKey()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.tick() }
        }
    }

    var activeProfile: ServerProfile? {
        guard let id = activeProfileID else { return nil }
        return profiles.first { $0.id == id }
    }

    var hasValidServerConfig: Bool {
        activeProfile?.isConfigured ?? false
    }

    var needsSetup: Bool {
        !hasValidServerConfig || (activeProfile?.authMode.requiresCredential == true && (activeCredential ?? "").isEmpty)
    }

    var needsSession: Bool { needsSetup || sessionExpired }

    var destination: any TaskDestination {
        DestinationFactory.make(profile: activeProfile ?? ServerProfile(name: "", baseURL: ""), credential: activeCredential ?? "")
    }

    var capabilities: DestinationCapabilities {
        guard hasValidServerConfig, let profile = activeProfile else { return [] }
        return DestinationFactory.capabilities(for: profile)
    }

    var customFields: [CustomFieldDef] { activeProfile?.customFields ?? [] }

    var taskActions: TaskActionAvailability { TaskActionAvailability(capabilities: capabilities) }
    var canEditTasks: Bool { taskActions.canEdit }
    var canDeleteTasks: Bool { taskActions.canDelete }
    var canPinProjects: Bool { taskActions.canPin }
    var canCreateProjects: Bool { taskActions.canCreateProject }
    var requiresCredential: Bool { activeProfile?.authMode.requiresCredential ?? false }
    var destinationDisplayName: String { activeProfile?.destinationKind.displayName ?? "Destination" }

    var dayString: String { DayFormat.api.string(from: date) }
    var isToday: Bool { Calendar.current.isDateInToday(date) }

    var lastProject: Project? {
        projects.first { $0.id == lastProjectID } ?? projects.first
    }

    // MARK: Server Profiles

    private func persistProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: "serverProfiles")
        }
    }

    private func loadActiveCredential() {
        guard let id = activeProfileID else {
            activeCredential = nil
            return
        }
        let stored = Keychain.read(account: Keychain.accountKey(for: id))
        activeCredential = (stored?.isEmpty ?? true) ? nil : stored
    }

    private func resetAccountState() {
        user = nil
        projects = []
        tasks = []
        pendingDigestDay = nil
        pendingDigestSessions = []
        pendingDigestDrafts = []
        sessionExpired = false
        errorMessage = nil
    }

    func selectProfile(_ id: UUID) async {
        guard profiles.contains(where: { $0.id == id }) else { return }
        activeProfileID = id
        defaults.set(id.uuidString, forKey: "activeProfileID")
        loadActiveCredential()
        resetAccountState()
        await refresh()
    }

    func saveProfile(_ profile: ServerProfile, credential: String? = nil, makeActive: Bool = true) async {
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
        } else {
            profiles.append(profile)
        }
        persistProfiles()

        if let credential {
            let normalized = profile.authMode.extractCredential(from: credential)
            let account = Keychain.accountKey(for: profile.id)
            if normalized.isEmpty {
                Keychain.delete(account: account)
            } else {
                Keychain.save(normalized, account: account)
            }
        }

        if makeActive {
            activeProfileID = profile.id
            defaults.set(profile.id.uuidString, forKey: "activeProfileID")
            loadActiveCredential()
            resetAccountState()
            await refresh()
        } else if profile.id == activeProfileID {
            loadActiveCredential()
        }
    }

    func deleteProfile(_ id: UUID) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles.remove(at: index)
        persistProfiles()
        Keychain.delete(account: Keychain.accountKey(for: id))
        LocalLedger.deleteLedger(profileID: id)

        guard activeProfileID == id else { return }
        if let next = profiles.first {
            activeProfileID = next.id
            defaults.set(next.id.uuidString, forKey: "activeProfileID")
            loadActiveCredential()
            resetAccountState()
            Task { await refresh() }
        } else {
            activeProfileID = nil
            activeCredential = nil
            defaults.removeObject(forKey: "activeProfileID")
            resetAccountState()
        }
    }

    func updateCredential(_ raw: String, for profileID: UUID? = nil) async {
        let target: ServerProfile?
        if let profileID {
            target = profiles.first { $0.id == profileID }
        } else {
            target = activeProfile
        }
        guard let profile = target else { return }
        let normalized = profile.authMode.extractCredential(from: raw)
        guard !normalized.isEmpty else { return }
        Keychain.save(normalized, account: Keychain.accountKey(for: profile.id))
        guard profile.id == activeProfileID else { return }
        activeCredential = normalized
        sessionExpired = false
        user = nil
        errorMessage = nil
        await refresh()
    }

    func testConnection(profile: ServerProfile, credential: String) async -> Result<User, Error> {
        switch await verifyConnection(profile: profile, credential: credential) {
        case .success(let info):
            return .success(info.user ?? User(id: "", name: info.summary))
        case .failure(let error):
            return .failure(error)
        }
    }

    func verifyConnection(profile: ServerProfile, credential: String) async -> Result<ConnectionInfo, Error> {
        let normalized = profile.authMode.extractCredential(from: credential)
        do {
            return .success(try await DestinationFactory.make(profile: profile, credential: normalized).verify())
        } catch {
            return .failure(error)
        }
    }

    /// Sends a clearly marked sample through the destination (webhooks). Never called implicitly.
    func sendTestPayload(profile: ServerProfile, credential: String) async -> Result<String, Error> {
        let normalized = profile.authMode.extractCredential(from: credential)
        do {
            return .success(try await DestinationFactory.make(profile: profile, credential: normalized).sendTestPayload())
        } catch {
            return .failure(error)
        }
    }

    func signOut() {
        if let id = activeProfileID {
            Keychain.delete(account: Keychain.accountKey(for: id))
        }
        activeCredential = nil
        resetAccountState()
    }

    func resetDigestWatermarks() {
        let day = dayString
        DigestWatermarkStore.clear(for: day)
        lastDigestStatus = "Cleared digest history for \(day)"
    }

    // MARK: Loading

    func refresh() async {
        guard !needsSetup else { return }
        await run {
            let destination = self.destination
            if self.user == nil, destination.capabilities.contains(.identity) { self.user = try await destination.identify() }
            async let p = destination.projects()
            async let t = destination.tasks(date: self.dayString)
            self.projects = try await p
            self.setTasks(try await t)
        }
        DailyLogShortcuts.updateAppShortcutParameters()
    }

    func loadTasks() async {
        await run { self.setTasks(try await self.destination.tasks(date: self.dayString)) }
    }

    func shiftDay(_ days: Int) {
        date = Calendar.current.date(byAdding: .day, value: days, to: date)!
        Task { await loadTasks() }
    }

    func goToToday() {
        date = Calendar.current.startOfDay(for: .now)
        Task { await loadTasks() }
    }

    private func setTasks(_ list: [LogTask]) {
        tasks = list
        if isToday { todayLogged = !list.isEmpty }
    }

    // MARK: Tasks

    /// Adds a task to the shown day, or to `day` when given. Returns true on success.
    @discardableResult
    func addTask(_ text: String, projectID: String, on day: Date? = nil) async -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        lastProjectID = projectID
        let target = day.map { DayFormat.api.string(from: $0) } ?? dayString
        let status = defaultStatus
        let now = DayFormat.time.string(from: .now)
        let new = NewTask(projectId: projectID, date: target, task: text, status: status.rawValue,
                          startTime: now, endTime: status == .completed ? now : "",
                          extras: defaultExtras, projectName: projects.first { $0.id == projectID }?.name ?? "")
        var ok = false
        var warning: String?
        await run {
            var created = try await self.destination.createTask(new)
            created.projectName = self.projects.first { $0.id == projectID }?.name
            warning = created.deliveryWarning
            if target == self.dayString { self.tasks.append(created) }
            if target == DayFormat.api.string(from: .now) { self.todayLogged = true }
            ok = true
        }
        if ok, let warning { errorMessage = warning }
        return ok
    }

    func setStatus(_ task: LogTask, _ status: TaskStatus) async {
        var fields = ["status": status.rawValue]
        if status == .completed, (task.endTime ?? "").isEmpty {
            fields["end_time"] = DayFormat.time.string(from: .now)
        }
        update(task.id) { $0.status = status.rawValue; if let e = fields["end_time"] { $0.endTime = e } }
        await run { try await self.destination.updateTask(id: task.id, fields: fields) }
    }

    func rename(_ task: LogTask, to text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text != task.task else { return }
        update(task.id) { $0.task = text }
        await run { try await self.destination.updateTask(id: task.id, fields: ["task": text]) }
    }

    func delete(_ task: LogTask) async {
        tasks.removeAll { $0.id == task.id }
        if isToday { todayLogged = !tasks.isEmpty }
        await run { try await self.destination.deleteTask(id: task.id) }
    }

    private func update(_ id: String, _ change: (inout LogTask) -> Void) {
        if let i = tasks.firstIndex(where: { $0.id == id }) { change(&tasks[i]) }
    }

    /// Custom-field values for a task created without a review step (menu bar quick add, Shortcuts).
    private var defaultExtras: [String: String] {
        var values: [String: String] = [:]
        for field in customFields where !field.defaultValue.isEmpty { values[field.normalizedKey] = field.defaultValue }
        return values
    }

    /// Drops values for fields the profile no longer defines and blank entries.
    private func normalizedExtras(_ extras: [String: String]) -> [String: String] {
        let keys = Set(customFields.map(\.normalizedKey))
        return extras.filter { keys.contains($0.key) && !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    // MARK: Projects

    /// Creates a project and returns it once the server lists it.
    @discardableResult
    func createProject(_ name: String) async -> Project? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let existing = projects.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return existing }
        var made: Project?
        await run {
            try await self.destination.createProject(name: name)
            self.projects = try await self.destination.projects()
            made = self.projects.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        }
        return made
    }

    func togglePin(_ project: Project) async {
        await run {
            try await self.destination.setPinned(projectID: project.id, pinned: !project.isPinned)
            self.projects = try await self.destination.projects()
        }
    }

    // MARK: Batch send (organize flow)

    /// Sends reviewed drafts. Returns true when every draft was saved.
    func send(_ drafts: [Draft]) async -> Bool {
        var createdProjects: [String: String] = [:]
        var ok = true
        for draft in drafts where draft.include {
            var projectID = draft.projectID
            if projectID == nil, let name = draft.newProjectName {
                if let id = createdProjects[name] { projectID = id }
                else if let p = await createProject(name) { projectID = p.id; createdProjects[name] = p.id }
            }
            guard let projectID else { ok = false; continue }
            let projectName = projects.first { $0.id == projectID }?.name ?? draft.newProjectName ?? ""
            let new = NewTask(projectId: projectID, date: dayString, task: draft.task, status: draft.status.rawValue,
                              extras: normalizedExtras(draft.extras), projectName: projectName)
            do {
                var created = try await destination.createTask(new)
                created.projectName = projects.first { $0.id == projectID }?.name
                tasks.append(created)
                if let warning = created.deliveryWarning { errorMessage = warning }
            } catch {
                handle(error)
                ok = false
            }
        }
        if isToday, !tasks.isEmpty { todayLogged = true }
        return ok
    }

    // MARK: Reminder & End-of-Day Digest

    private var remindedDay: String? {
        get { defaults.string(forKey: "remindedDay") }
        set { defaults.set(newValue, forKey: "remindedDay") }
    }

    private var digestedDay: String? {
        get { defaults.string(forKey: "digestedDay") }
        set { defaults.set(newValue, forKey: "digestedDay") }
    }

    func clearPendingDigest(for day: String) {
        guard pendingDigestDay == day else { return }
        pendingDigestDay = nil
        pendingDigestSessions = []
        pendingDigestDrafts = []
    }

    func setPendingDigestDrafts(_ drafts: [Draft], for day: String) {
        guard pendingDigestDay == day else { return }
        pendingDigestDrafts = drafts
        if drafts.isEmpty, !pendingDigestSessions.isEmpty {
            let newCount = pendingDigestSessions.filter(\.include).count
            lastDigestStatus = newCount == 0
                ? "Up to date — all \(pendingDigestSessions.count) sessions already digested"
                : "Checked \(newCount) sessions — nothing new beyond existing tasks"
        }
    }

    func markDigestSent(sessions: [WorkSession], for dayKey: String) {
        DigestWatermarkStore.markSent(sessions, for: dayKey)
        clearPendingDigest(for: dayKey)
        lastDigestStatus = "Logged tasks from \(sessions.filter(\.include).count) sessions"
    }

    /// Collects sessions for `targetDay` (defaults to today), avoiding duplicates against already-sent sessions and existing tasks.
    @discardableResult
    func pullDigest(for targetDay: Date? = nil, forceAll: Bool = false) async -> Bool {
        guard !isPullingDigest else { return false }
        let day = targetDay ?? .now
        let dayKey = DayFormat.api.string(from: day)

        isPullingDigest = true
        defer { isPullingDigest = false }

        let watermarks = forceAll ? [:] : DigestWatermarkStore.watermarks(for: dayKey)
        let found = await SessionCollector.collect(for: day, watermarks: watermarks)

        guard !found.isEmpty else {
            clearPendingDigest(for: dayKey)
            lastDigestStatus = "No coding sessions found for \(dayKey == DayFormat.api.string(from: .now) ? "today" : dayKey)"
            return false
        }

        let newSessions = found.filter(\.include)
        guard !newSessions.isEmpty else {
            pendingDigestDay = dayKey
            pendingDigestSessions = found
            pendingDigestDrafts = []
            lastDigestStatus = "Up to date — all \(found.count) sessions already digested"
            return true
        }

        var existingTasks = (dayKey == dayString) ? tasks : []
        var recentTasks: [LogTask] = []
        if !needsSetup {
            if let fresh = try? await destination.tasks(date: dayKey) {
                existingTasks = fresh
                if dayKey == dayString { setTasks(fresh) }
            }
            if projects.isEmpty, let freshProjects = try? await destination.projects() {
                projects = freshProjects
            }
            recentTasks = await fetchRecentTasks(before: day)
        }

        var drafts: [Draft] = []
        if Organizer.isAvailable {
            do {
                drafts = try await Organizer.digest(
                    found,
                    projects: projects,
                    existingTasks: existingTasks,
                    recentTasks: recentTasks,
                    defaultStatus: defaultStatus,
                    customFields: customFields,
                    onProgress: { [weak self] msg in self?.lastDigestStatus = msg }
                )
            } catch {
                errorMessage = error.localizedDescription
                lastDigestStatus = error.localizedDescription
                return false
            }
        } else {
            lastDigestStatus = "Apple Intelligence is off"
        }

        pendingDigestDay = dayKey
        pendingDigestSessions = found
        pendingDigestDrafts = drafts
        if drafts.isEmpty {
            lastDigestStatus = "Checked \(newSessions.count) sessions — nothing new beyond existing tasks"
        } else {
            lastDigestStatus = "Drafted \(drafts.count) tasks from \(newSessions.count) sessions"
        }
        return true
    }

    func fetchRecentTasks(before day: Date, daysBack: Int = 3) async -> [LogTask] {
        guard !needsSetup else { return [] }
        let apiClient = destination
        let cal = Calendar.current
        let keys = (1...daysBack).compactMap { offset in
            cal.date(byAdding: .day, value: -offset, to: day).map { DayFormat.api.string(from: $0) }
        }
        return await withTaskGroup(of: [LogTask].self) { group in
            for k in keys {
                group.addTask { (try? await apiClient.tasks(date: k)) ?? [] }
            }
            var collected: [LogTask] = []
            for await list in group { collected.append(contentsOf: list) }
            return collected
        }
    }

    private func tick() async {
        guard !needsSetup else { return }
        let now = Date.now
        await tickReminder(now: now)
        await tickEODDigest(now: now)
    }

    private func tickReminder(now: Date) async {
        guard reminderEnabled else { return }
        let cal = Calendar.current
        let parts = cal.dateComponents([.hour, .minute], from: reminderTime)
        guard let due = cal.date(bySettingHour: parts.hour ?? 18, minute: parts.minute ?? 0, second: 0, of: now),
              now >= due else { return }
        let today = DayFormat.api.string(from: now)
        guard remindedDay != today else { return }
        let count = (try? await destination.tasks(date: today).count) ?? 1
        remindedDay = today
        todayLogged = count > 0
        guard count == 0 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Daily Log"
        content.body = "Nothing logged today"
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "reminder-\(today)", content: content, trigger: nil))
    }

    private func tickEODDigest(now: Date) async {
        guard eodDigestEnabled else { return }
        let cal = Calendar.current
        let parts = cal.dateComponents([.hour, .minute], from: eodDigestTime)
        guard let due = cal.date(bySettingHour: parts.hour ?? 18, minute: parts.minute ?? 30, second: 0, of: now),
              now >= due else { return }
        let today = DayFormat.api.string(from: now)
        guard digestedDay != today else { return }

        digestedDay = today
        await pullDigest(for: now)
        guard !pendingDigestSessions.isEmpty, !pendingDigestDrafts.isEmpty else { return }

        let content = UNMutableNotificationContent()
        content.title = "Daily Log — End-of-Day Digest"
        content.body = "Drafted \(pendingDigestDrafts.count) tasks from \(pendingDigestSessions.filter(\.include).count) sessions — open Daily Log to review."
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "eod-digest-\(today)", content: content, trigger: nil))
    }

    private func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // MARK: Login item

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do { newValue ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
            catch { errorMessage = error.localizedDescription }
        }
    }

    // MARK: Errors

    private func run(_ work: @escaping () async throws -> Void) async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await work()
            errorMessage = nil
        } catch {
            handle(error)
        }
    }

    private func handle(_ error: Error) {
        let presentation = AppStoreErrorPolicy.presentation(for: error, requiresCredential: requiresCredential)
        if let expired = presentation.sessionExpired { sessionExpired = expired }
        if let message = presentation.message { errorMessage = message }
    }
}

/// How an error should change `AppStore` state. Nil fields leave the current value unchanged.
struct AppStoreErrorPresentation: Equatable {
    var sessionExpired: Bool?
    var message: String?
}

enum AppStoreErrorPolicy {
    static let unauthorizedMessage = "The server rejected the request (401). Check the server configuration in Settings."

    static func presentation(for error: Error, requiresCredential: Bool) -> AppStoreErrorPresentation {
        if case APIError.unauthorized = error {
            if requiresCredential {
                return AppStoreErrorPresentation(sessionExpired: true, message: nil)
            }
            return AppStoreErrorPresentation(sessionExpired: false, message: unauthorizedMessage)
        }
        if case APIError.noSession = error {
            return AppStoreErrorPresentation(sessionExpired: nil, message: nil)
        }
        return AppStoreErrorPresentation(sessionExpired: nil, message: error.localizedDescription)
    }
}
