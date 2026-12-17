import AppKit
import Carbon
import Speech
import SwiftUI

struct SettingsView: View {
    private enum Tab: String, CaseIterable, Identifiable {
        case general = "General"
        case connections = "Connections"
        case voice = "Voice & AI"
        case digest = "Digest"

        var id: String { rawValue }
    }

    @State private var tab: Tab = .general

    var body: some View {
        VStack(spacing: 0) {
            tabStrip
            HairlineDivider()
            ZStack(alignment: .topLeading) {
                tabContent(GeneralSettingsTab(), id: .general)
                tabContent(ConnectionsSettingsTab(), id: .connections)
                tabContent(VoiceSettingsTab(), id: .voice)
                tabContent(DigestSettingsTab(), id: .digest)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 520, height: 580)
        .background(GalleryTheme.canvas)
    }

    private var tabStrip: some View {
        HStack(alignment: .bottom, spacing: 24) {
            ForEach(Tab.allCases) { item in
                Button {
                    tab = item
                } label: {
                    VStack(spacing: 8) {
                        Text(item.rawValue)
                            .font(.system(size: 12, weight: item == tab ? .semibold : .medium))
                            .foregroundStyle(item == tab ? GalleryTheme.ink : GalleryTheme.mutedInk)
                        Rectangle()
                            .fill(item == tab ? GalleryTheme.accent : Color.clear)
                            .frame(height: 1.5)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(item.rawValue)
                .accessibilityAddTraits(item == tab ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 13)
    }

    private func tabContent<Content: View>(_ content: Content, id: Tab) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .opacity(tab == id ? 1 : 0)
            .allowsHitTesting(tab == id)
            .disabled(tab != id)
            .accessibilityHidden(tab != id)
    }
}

// MARK: - Gallery settings primitives

private let settingsLabelWidth: CGFloat = 124

private struct SettingsSectionHeader: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 9.5, weight: .semibold))
            .tracking(0.9)
            .foregroundStyle(GalleryTheme.mutedInk)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 5)
    }
}

private struct SettingsRowLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(GalleryTheme.mutedInk)
            .frame(width: settingsLabelWidth, alignment: .leading)
    }
}

private struct GalleryRow<Content: View>: View {
    let title: String
    let caption: String?
    let captionColor: Color
    let showsDivider: Bool
    let content: Content

    init(
        _ title: String,
        caption: String? = nil,
        captionColor: Color = GalleryTheme.mutedInk,
        showsDivider: Bool = true,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.caption = caption
        self.captionColor = captionColor
        self.showsDivider = showsDivider
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                SettingsRowLabel(title: title)
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)

            if let caption {
                Text(caption)
                    .font(.system(size: 10.5))
                    .foregroundStyle(captionColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 20 + settingsLabelWidth + 14)
                    .padding(.trailing, 20)
                    .padding(.bottom, 8)
            }

            if showsDivider {
                HairlineDivider(color: GalleryTheme.rowHairline)
                    .padding(.horizontal, 20)
            }
        }
    }
}

private struct SettingsPicker<Option: Hashable>: View {
    let options: [Option]
    let title: (Option) -> String
    @Binding var selection: Option

    init(options: [Option], title: @escaping (Option) -> String, selection: Binding<Option>) {
        self.options = options
        self.title = title
        self._selection = selection
    }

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
            HStack(spacing: 5) {
                Text(title(selection))
                    .font(.system(size: 13))
                    .foregroundStyle(GalleryTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(GalleryTheme.mutedInk)
            }
            .frame(maxWidth: 260, alignment: .leading)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
    }
}

private struct SettingsFieldModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(GalleryTheme.ink)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) {
                HairlineDivider(color: GalleryTheme.hairline)
            }
    }
}

private extension View {
    func settingsField() -> some View {
        modifier(SettingsFieldModifier())
    }
}

// MARK: - General

private struct GeneralSettingsTab: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SettingsSectionHeader("Task Defaults")

                GalleryRow("Default Status") {
                    SettingsPicker(options: TaskStatus.allCases, title: { $0.rawValue }, selection: $store.defaultStatus)
                }

                GalleryRow(
                    "Apple Notes Note",
                    caption: "Name of the Apple Notes note used when importing unsent lines."
                ) {
                    TextField("Apple Notes Note", text: $store.noteName, prompt: Text("Daily Log"))
                        .settingsField()
                }

                SettingsSectionHeader("Schedule")

                GalleryRow("Daily Reminder") {
                    Toggle("Daily Reminder", isOn: $store.reminderEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .accessibilityLabel("Daily Reminder")
                }

                if store.reminderEnabled {
                    GalleryRow("Reminder Time") {
                        DatePicker(
                            "Reminder Time",
                            selection: $store.reminderTime,
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                        .datePickerStyle(.field)
                        .fixedSize()
                        .accessibilityLabel("Reminder Time")
                    }
                }

                SettingsSectionHeader("System")

                GalleryRow(
                    "Open at Login",
                    caption: "Launch Daily Log automatically when you sign in to your Mac."
                ) {
                    Toggle("Open at Login", isOn: $store.launchAtLogin)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .accessibilityLabel("Open at Login")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Connections

private struct ConnectionsSettingsTab: View {
    @Environment(AppStore.self) private var store

    private enum AuthKind: String, CaseIterable, Identifiable, Hashable {
        case bearer = "Bearer Token"
        case apiKey = "API Key Header"
        case cookie = "Session Cookie"
        case noAuth = "No Auth"

        var id: String { rawValue }
    }

    private enum TestOutcome: Equatable {
        case success(String)
        case failure(String)
    }

    @State private var draft = ServerProfile(
        name: "",
        baseURL: "",
        apiPrefix: "/api",
        webURL: nil,
        authMode: .bearer,
        customHeaders: [],
        environmentKind: .standard
    )
    @State private var isNew = false
    @State private var didLoad = false
    @State private var credential = ""
    @State private var showCredential = false
    @State private var savedCredentialExists = false
    @State private var isTesting = false
    @State private var testOutcome: TestOutcome?
    @State private var isSaving = false
    @State private var testToken = 0
    @State private var showingDeleteConfirmation = false
    @State private var previousAuthMode: AuthMode?
    @State private var importPreview: ImportPreview?
    @State private var showingImportSheet = false
    @State private var importError: String?
    @State private var importHint: String?
    @State private var isDropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            profileBar
            HairlineDivider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    profileSection
                    switch draft.destinationKind {
                    case .standardAPI:
                        authenticationSection
                        customHeadersSection
                    case .webhook:
                        webhookEditorSection
                        authenticationSection
                        customHeadersSection
                    case .localFile:
                        localFileEditorSection
                    }
                    statusMappingSection
                    customFieldsSection
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .disabled(isSaving)
            HairlineDivider()
            footer
        }
        .onAppear { loadInitialSelectionIfNeeded() }
        .onChange(of: draft) { _, _ in
            testToken += 1
            isTesting = false
            testOutcome = nil
        }
        .onChange(of: credential) { _, _ in
            testToken += 1
            isTesting = false
            testOutcome = nil
        }
        .onChange(of: store.activeCredential) { _, newValue in
            if draft.id == store.activeProfileID {
                savedCredentialExists = !(newValue ?? "").isEmpty
            }
        }
        .onChange(of: store.activeProfileID) { _, newID in
            if draft.id == newID {
                refreshSavedCredential(for: draft)
            }
        }
        .confirmationDialog(
            "Delete “\(displayName)”?",
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Profile", role: .destructive) { deleteSelectedProfile() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(deleteConfirmationMessage)
        }
        .sheet(isPresented: $showingImportSheet) {
            if let preview = importPreview {
                ProfileImportSheet(
                    preview: preview,
                    onCancel: { showingImportSheet = false },
                    onImport: { imported in
                        showingImportSheet = false
                        importProfiles(imported)
                    }
                )
                .background(GalleryTheme.canvas)
                .presentationBackground(GalleryTheme.canvas)
            }
        }
        .alert("Couldn't Import Profiles", isPresented: importErrorPresented) {
            Button("OK", role: .cancel) { importError = nil }
        } message: {
            Text(importError ?? "")
        }
        .overlay {
            if isDropTargeted {
                Rectangle()
                    .strokeBorder(GalleryTheme.accent, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            return handleDrop(url)
        } isTargeted: { isDropTargeted = $0 }
    }

    private var importErrorPresented: Binding<Bool> {
        Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )
    }

    private var deleteConfirmationMessage: String {
        switch draft.destinationKind {
        case .standardAPI:
            return "This removes the profile and its saved Keychain credential."
        case .webhook:
            return "This removes the profile and its saved Keychain credential. Its local task history will also be deleted."
        case .localFile:
            return "This removes the profile and its saved Keychain credential. Its local task history will also be deleted; exported files in the folder are left in place."
        }
    }

    // MARK: Profile bar

    private var profileBar: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: 18) {
                    ForEach(store.profiles) { profile in
                        profileTab(
                            title: profileTitle(profile),
                            kind: profile.environmentKind,
                            destinationKind: profile.destinationKind,
                            isSelected: !isNew && draft.id == profile.id,
                            isActive: store.activeProfileID == profile.id
                        ) {
                            loadDraft(profile)
                        }
                    }
                    if isNew {
                        profileTab(
                            title: draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "New Profile" : draft.name,
                            kind: draft.environmentKind,
                            destinationKind: draft.destinationKind,
                            isSelected: true,
                            isActive: false
                        ) {}
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 7)
            }

            HStack(spacing: 14) {
                profileAction("+ New") { startNewProfile() }
                    .help("Add a Standard profile")
                profileAction("+ Experiment") { startExperimentPreset() }
                    .help("Add an Experiment profile")
                Spacer(minLength: 8)
                profileAction("Import…") { importFile() }
                    .help("Import profiles from a .dailylog or .json file")
                profileAction("Export…", disabled: selectedSavedProfile == nil) { exportSelectedProfile() }
                    .help("Export the selected profile without credentials")
                profileAction("Export All…", disabled: store.profiles.isEmpty) { exportAllProfiles() }
                    .help("Export all profiles without credentials")
                Button {
                    showingDeleteConfirmation = true
                } label: {
                    Text("Delete")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(canDelete ? GalleryTheme.ink : GalleryTheme.mutedInk)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canDelete)
                .help("Delete the selected profile")
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
        }
        .disabled(isSaving)
        .opacity(isSaving ? 0.5 : 1)
    }

    private func profileTab(
        title: String,
        kind: EnvironmentKind,
        destinationKind: DestinationKind,
        isSelected: Bool,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(titleColor(isSelected: isSelected, isActive: isActive))
                        .lineLimit(1)
                    DestinationKindBadge(kind: destinationKind)
                    if destinationKind != .localFile {
                        EnvironmentLabel(kind: kind)
                    }
                }
                Rectangle()
                    .fill(isSelected ? GalleryTheme.accent : Color.clear)
                    .frame(height: 1.5)
            }
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: true)
        .help(isActive ? "\(title) · Active profile" : title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func titleColor(isSelected: Bool, isActive: Bool) -> Color {
        if isActive { return GalleryTheme.doneInk }
        return isSelected ? GalleryTheme.ink : GalleryTheme.mutedInk
    }

    private func profileAction(_ title: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(disabled ? GalleryTheme.mutedInk : GalleryTheme.ink)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private func profileTitle(_ profile: ServerProfile) -> String {
        let trimmed = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled" : trimmed
    }

    // MARK: Form sections

    private var profileSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionHeader("Profile")

            GalleryRow("Name") {
                TextField("Name", text: $draft.name, prompt: Text("e.g. Production"))
                    .settingsField()
            }

            GalleryRow("Destination", caption: draft.destinationKind.summary) {
                DestinationKindPicker(selection: destinationBinding)
                    .frame(maxWidth: 320, alignment: .leading)
            }

            if draft.destinationKind != .localFile {
                GalleryRow("Environment") {
                    SettingsPicker(options: EnvironmentKind.allCases, title: { $0.rawValue }, selection: $draft.environmentKind)
                }
            }

            switch draft.destinationKind {
            case .standardAPI:
                GalleryRow(
                    "Base URL",
                    caption: baseURLHelper,
                    captionColor: baseURLHelperIsError ? GalleryTheme.blockedInk : GalleryTheme.mutedInk
                ) {
                    TextField(
                        "Base URL",
                        text: $draft.baseURL,
                        prompt: Text("https://log.example.com or http://localhost:3000")
                    )
                    .settingsField()
                }

                GalleryRow(
                    "API Prefix",
                    caption: "Paths are appended to Base URL, e.g. /api/auth-me or /api/v2/auth-me."
                ) {
                    TextField("API Prefix", text: $draft.apiPrefix, prompt: Text("/api"))
                        .settingsField()
                }

                GalleryRow("Web URL (Optional)") {
                    TextField("Web URL (Optional)", text: webURLBinding, prompt: Text("https://log.example.com"))
                        .settingsField()
                }
            case .webhook, .localFile:
                EmptyView()
            }
        }
    }

    private var webhookEditorSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionHeader("Webhook")
            WebhookEditor(
                config: $draft.webhook,
                customFields: draft.customFields,
                fingerprint: webhookFingerprint,
                canSendTest: canSendTestPayload,
                sendTest: {
                    let profile = normalizedDraft()
                    let credentialValue = profile.authMode.requiresCredential
                        ? effectiveCredential(for: profile)
                        : ""
                    return await store.sendTestPayload(profile: profile, credential: credentialValue)
                }
            )
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
            HairlineDivider(color: GalleryTheme.rowHairline)
                .padding(.horizontal, 20)
        }
    }

    private var localFileEditorSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionHeader("Local File")
            LocalFileEditor(config: $draft.localFile)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            HairlineDivider(color: GalleryTheme.rowHairline)
                .padding(.horizontal, 20)
        }
    }

    private var statusMappingSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionHeader("Status Mapping")
            StatusMappingEditor(mapping: $draft.statusMapping)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            HairlineDivider(color: GalleryTheme.rowHairline)
                .padding(.horizontal, 20)
        }
    }

    private var customFieldsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionHeader("Custom Fields")
            CustomFieldsEditor(fields: $draft.customFields)
                .id(draft.id)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
        }
    }

    private var destinationBinding: Binding<DestinationKind> {
        Binding(
            get: { draft.destinationKind },
            set: { newValue in
                let previous = draft.destinationKind
                guard newValue != previous else { return }
                let currentAuth = draft.authMode
                let remembered: AuthMode?
                if newValue == .localFile {
                    previousAuthMode = currentAuth
                    remembered = currentAuth
                } else {
                    remembered = previousAuthMode
                }
                draft.destinationKind = newValue
                draft.authMode = DestinationFormLogic.authMode(
                    afterSwitchingFrom: previous,
                    to: newValue,
                    previous: remembered,
                    current: currentAuth
                )
                if newValue != .localFile {
                    previousAuthMode = nil
                }
                if !DestinationFormLogic.usesEnvironmentKind(newValue) {
                    draft.environmentKind = .standard
                }
                if !DestinationFormLogic.usesWebURL(newValue) {
                    draft.webURL = nil
                }
                if newValue == .localFile,
                   draft.localFile.folderPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    draft.localFile.folderPath = DestinationFormLogic.suggestedLocalFolder()
                }
            }
        )
    }

    private var authenticationSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSectionHeader("Authentication")

            GalleryRow("Auth Mode") {
                SettingsPicker(options: AuthKind.allCases, title: { $0.rawValue }, selection: authKindBinding)
            }

            switch authKind {
            case .apiKey:
                GalleryRow("Header Name") {
                    TextField("Header Name", text: apiKeyHeaderBinding, prompt: Text("X-API-Key"))
                        .settingsField()
                }
                GalleryRow("Value Prefix") {
                    TextField("Value Prefix", text: apiKeyPrefixBinding, prompt: Text("Optional, e.g. ApiKey"))
                        .settingsField()
                }
            case .cookie:
                GalleryRow("Cookie Name") {
                    TextField("Cookie Name", text: cookieNameBinding, prompt: Text("session"))
                        .settingsField()
                }
                GalleryRow(
                    "Send Origin Header",
                    caption: "Adds the server scheme, host, and port as the Origin header."
                ) {
                    Toggle("Send Origin Header", isOn: cookieSendOriginBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .accessibilityLabel("Send Origin Header")
                }
            case .bearer, .noAuth:
                EmptyView()
            }

            if draft.authMode.requiresCredential {
                credentialRow
            }
        }
    }

    private var credentialRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 14) {
                SettingsRowLabel(title: "Credential")
                HStack(spacing: 8) {
                    Group {
                        if showCredential {
                            TextField(
                                "Credential",
                                text: $credential,
                                prompt: Text(draft.authMode.credentialPlaceholder)
                            )
                        } else {
                            SecureField(
                                "Credential",
                                text: $credential,
                                prompt: Text(draft.authMode.credentialPlaceholder)
                            )
                        }
                    }
                    .labelsHidden()
                    .settingsField()

                    Button {
                        showCredential.toggle()
                    } label: {
                        Image(systemName: showCredential ? "eye.slash" : "eye")
                            .font(.system(size: 11))
                            .foregroundStyle(GalleryTheme.mutedInk)
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(showCredential ? "Hide credential" : "Reveal credential")
                    .accessibilityLabel(showCredential ? "Hide credential" : "Reveal credential")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)

            HStack(spacing: 6) {
                if savedCredentialExists {
                    Text("Saved in Keychain")
                        .font(.system(size: 10.5))
                        .foregroundStyle(GalleryTheme.mutedInk)
                    Text(credential.isEmpty ? "Leave blank to keep it." : "Saving will replace it.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(GalleryTheme.mutedInk)
                    Spacer(minLength: 8)
                    Button {
                        clearSavedCredential()
                    } label: {
                        Text("Clear")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(GalleryTheme.ink)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Remove the saved credential from Keychain")
                } else {
                    Text("Stored securely in the macOS Keychain when saved.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(GalleryTheme.mutedInk)
                    Spacer(minLength: 0)
                }
            }
            .padding(.leading, 20 + settingsLabelWidth + 14)
            .padding(.trailing, 20)
            .padding(.bottom, 8)

            HairlineDivider(color: GalleryTheme.rowHairline)
                .padding(.horizontal, 20)
        }
    }

    private var customHeadersSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("CUSTOM HEADERS")
                    .font(.system(size: 9.5, weight: .semibold))
                    .tracking(0.9)
                    .foregroundStyle(GalleryTheme.mutedInk)
                Spacer(minLength: 8)
                Button {
                    draft.customHeaders.append(CustomHeader(name: "", value: ""))
                } label: {
                    Text("Add Header")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GalleryTheme.ink)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Add a custom request header")
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 6)

            if draft.customHeaders.isEmpty {
                Text("No custom headers. Add headers for experiment flags or tokens.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(GalleryTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
            } else {
                ForEach($draft.customHeaders) { $header in
                    VStack(spacing: 0) {
                        HStack(spacing: 8) {
                            Toggle("Enabled", isOn: $header.enabled)
                                .labelsHidden()
                                .toggleStyle(.checkbox)
                                .help(header.enabled ? "Header enabled" : "Header disabled")
                                .accessibilityLabel(header.enabled ? "Disable header" : "Enable header")
                            TextField("Header Name", text: $header.name, prompt: Text("X-Header"))
                                .labelsHidden()
                                .settingsField()
                            TextField("Value", text: $header.value, prompt: Text("Value"))
                                .labelsHidden()
                                .settingsField()
                            Button {
                                removeHeader(header.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(GalleryTheme.mutedInk)
                                    .frame(width: 20, height: 20)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Remove header")
                            .accessibilityLabel("Remove header")
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 7)
                        .opacity(header.enabled ? 1 : 0.55)

                        HairlineDivider(color: GalleryTheme.rowHairline)
                            .padding(.horizontal, 20)
                    }
                }
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isTesting || testOutcome != nil {
                testBanner
            }

            if let importHint {
                Text(importHint)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(GalleryTheme.accentText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(importHint)
            }

            if let reason = blockingIssues.first {
                Text(reason)
                    .font(.system(size: 10.5))
                    .foregroundStyle(GalleryTheme.mutedInk)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(blockingIssues.joined(separator: " "))
            }

            HStack(alignment: .center, spacing: 16) {
                Button {
                    runTestConnection()
                } label: {
                    HStack(spacing: 6) {
                        if isTesting {
                            ProgressView().controlSize(.small)
                        }
                        Text("Test Connection")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(canTest ? GalleryTheme.ink : GalleryTheme.mutedInk)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canTest)
                .help(canTest ? "Test the current profile and credential" : "Enter a credential to test the connection")

                Spacer(minLength: 8)

                if activeHasStoredCredential {
                    Button {
                        signOutActiveProfile()
                    } label: {
                        Text("Sign Out")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(isSaving ? GalleryTheme.mutedInk : GalleryTheme.ink)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isSaving)
                    .help("Remove the active profile's saved credential and clear the session")
                }

                if draftIsActive {
                    saveButton("Save Profile", makeActive: true, isPrimary: true)
                } else {
                    saveButton("Save Profile", makeActive: false, isPrimary: false)
                    saveButton("Save & Activate", makeActive: true, isPrimary: true)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func saveButton(_ title: String, makeActive: Bool, isPrimary: Bool) -> some View {
        let color: Color = !canSave ? GalleryTheme.mutedInk : (isPrimary ? GalleryTheme.accentText : GalleryTheme.ink)
        return Button {
            saveProfile(makeActive: makeActive)
        } label: {
            HStack(spacing: 6) {
                if isSaving {
                    ProgressView().controlSize(.small)
                }
                Text(title)
                    .font(.system(size: 11.5, weight: isPrimary ? .semibold : .medium))
            }
            .foregroundStyle(color)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canSave)
        .help(makeActive ? "Save and activate this profile" : "Save this profile without activating it")
    }

    @ViewBuilder
    private var testBanner: some View {
        if isTesting {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Testing connection…")
                    .font(.system(size: 11))
                    .foregroundStyle(GalleryTheme.mutedInk)
                Spacer(minLength: 0)
            }
        } else if let testOutcome {
            switch testOutcome {
            case .success(let summary):
                testResultRow(summary, color: GalleryTheme.doneInk)
            case .failure(let message):
                testResultRow(message, color: GalleryTheme.blockedInk)
            }
        }
    }

    private func testResultRow(_ text: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(color)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }

    // MARK: Computed

    private var trimmedBaseURL: String {
        draft.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var baseURLHelperIsError: Bool {
        !trimmedBaseURL.isEmpty && !draft.isValidURL
    }

    private var baseURLHelper: String {
        if trimmedBaseURL.isEmpty || draft.isValidURL {
            return "Remote servers use https://; local experiment servers may use http://localhost."
        }
        return "Enter a valid http(s) URL with a host."
    }

    private var displayName: String {
        let trimmed = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "this profile" : trimmed
    }

    private var draftIsActive: Bool {
        !isNew && draft.id == store.activeProfileID
    }

    private var canDelete: Bool {
        store.profiles.contains { $0.id == draft.id }
    }

    private var selectedSavedProfile: ServerProfile? {
        guard !isNew else { return nil }
        return store.profiles.first { $0.id == draft.id }
    }

    private var canSave: Bool {
        !isSaving && !isTesting
            && !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && normalizedDraft().isConfigured
            && blockingIssues.isEmpty
    }

    private var canTest: Bool {
        guard !isTesting, !isSaving, blockingIssues.isEmpty else { return false }
        let profile = normalizedDraft()
        return DestinationFormLogic.canConnect(
            profile: profile,
            credential: credential,
            hasSavedCredential: savedCredentialExists
        )
    }

    private var canSendTestPayload: Bool {
        guard !isSaving, blockingIssues.isEmpty else { return false }
        let profile = normalizedDraft()
        return DestinationFormLogic.canConnect(
            profile: profile,
            credential: credential,
            hasSavedCredential: savedCredentialExists
        )
    }

    private var webhookFingerprint: String {
        DestinationFormLogic.fingerprint(
            profile: normalizedDraft(),
            credential: credential,
            hasSavedCredential: savedCredentialExists
        )
    }

    private var activeHasStoredCredential: Bool {
        store.activeProfile != nil && !(store.activeCredential ?? "").isEmpty
    }

    private var authKind: AuthKind {
        switch draft.authMode {
        case .bearer: return .bearer
        case .apiKey: return .apiKey
        case .cookie: return .cookie
        case .none: return .noAuth
        }
    }

    private var authKindBinding: Binding<AuthKind> {
        Binding(
            get: { authKind },
            set: { newKind in
                switch newKind {
                case .bearer:
                    draft.authMode = .bearer
                case .apiKey:
                    if case .apiKey = draft.authMode { return }
                    draft.authMode = .apiKey(header: "X-API-Key", prefix: "")
                case .cookie:
                    if case .cookie = draft.authMode { return }
                    draft.authMode = .cookie(name: "session", sendOrigin: true)
                case .noAuth:
                    draft.authMode = .none
                }
            }
        )
    }

    private var webURLBinding: Binding<String> {
        Binding(
            get: { draft.webURL ?? "" },
            set: { draft.webURL = $0.isEmpty ? nil : $0 }
        )
    }

    private var apiKeyHeaderBinding: Binding<String> {
        Binding(
            get: {
                if case .apiKey(let header, _) = draft.authMode { return header }
                return "X-API-Key"
            },
            set: { newValue in
                let prefix: String
                if case .apiKey(_, let existingPrefix) = draft.authMode { prefix = existingPrefix }
                else { prefix = "" }
                draft.authMode = .apiKey(header: newValue, prefix: prefix)
            }
        )
    }

    private var apiKeyPrefixBinding: Binding<String> {
        Binding(
            get: {
                if case .apiKey(_, let prefix) = draft.authMode { return prefix }
                return ""
            },
            set: { newValue in
                let header: String
                if case .apiKey(let existingHeader, _) = draft.authMode { header = existingHeader }
                else { header = "X-API-Key" }
                draft.authMode = .apiKey(header: header, prefix: newValue)
            }
        )
    }

    private var cookieNameBinding: Binding<String> {
        Binding(
            get: {
                if case .cookie(let name, _) = draft.authMode { return name }
                return "session"
            },
            set: { newValue in
                let sendOrigin: Bool
                if case .cookie(_, let existingSendOrigin) = draft.authMode { sendOrigin = existingSendOrigin }
                else { sendOrigin = true }
                draft.authMode = .cookie(name: newValue, sendOrigin: sendOrigin)
            }
        )
    }

    private var cookieSendOriginBinding: Binding<Bool> {
        Binding(
            get: {
                if case .cookie(_, let sendOrigin) = draft.authMode { return sendOrigin }
                return true
            },
            set: { newValue in
                let name: String
                if case .cookie(let existingName, _) = draft.authMode { name = existingName }
                else { name = "session" }
                draft.authMode = .cookie(name: name, sendOrigin: newValue)
            }
        )
    }

    private func removeHeader(_ id: UUID) {
        draft.customHeaders.removeAll { $0.id == id }
    }

    // MARK: Draft lifecycle

    private func loadInitialSelectionIfNeeded() {
        guard !didLoad else { return }
        didLoad = true
        if let active = store.activeProfile {
            loadDraft(active)
        } else if let first = store.profiles.first {
            loadDraft(first)
        } else {
            startNewProfile()
        }
    }

    private func loadDraft(_ profile: ServerProfile) {
        resetTransientState()
        isNew = false
        draft = profile
        refreshSavedCredential(for: profile)
    }

    private func startNewProfile() {
        let profile = ServerProfile(
            name: "",
            baseURL: "",
            apiPrefix: "/api",
            webURL: nil,
            authMode: .bearer,
            customHeaders: [],
            environmentKind: .standard
        )
        startDraft(profile)
    }

    private func startExperimentPreset() {
        let profile = ServerProfile(
            name: "Experiment",
            baseURL: "",
            apiPrefix: "/api",
            webURL: nil,
            authMode: .bearer,
            customHeaders: [],
            environmentKind: .experiment
        )
        startDraft(profile)
    }

    private func startDraft(_ profile: ServerProfile) {
        resetTransientState()
        isNew = true
        draft = profile
        savedCredentialExists = false
    }

    private func resetTransientState() {
        testToken += 1
        isTesting = false
        testOutcome = nil
        credential = ""
        showCredential = false
        previousAuthMode = nil
        importHint = nil
    }

    private func refreshSavedCredential(for profile: ServerProfile) {
        if profile.id == store.activeProfileID {
            savedCredentialExists = !(store.activeCredential ?? "").isEmpty
        } else if store.profiles.contains(where: { $0.id == profile.id }) {
            let stored = Keychain.read(account: Keychain.accountKey(for: profile.id))
            savedCredentialExists = !(stored?.isEmpty ?? true)
        } else {
            savedCredentialExists = false
        }
    }

    private func trimmedDraft() -> ServerProfile {
        var profile = draft
        profile.name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        profile.baseURL = profile.normalizedBaseURL
        profile.apiPrefix = profile.normalizedAPIPrefix
        let web = profile.webURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        profile.webURL = web.isEmpty ? nil : web
        profile.customHeaders = profile.customHeaders.map { header in
            var copy = header
            copy.name = header.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return copy
        }
        return profile
    }

    private func normalizedDraft() -> ServerProfile {
        DestinationFormLogic.normalizedDestination(trimmedDraft())
    }

    private var blockingIssues: [String] {
        DestinationFormLogic.blockingIssues(profile: trimmedDraft())
    }

    private func effectiveCredential(for profile: ServerProfile) -> String {
        let entered = credential.trimmingCharacters(in: .whitespacesAndNewlines)
        if !entered.isEmpty { return entered }
        guard store.profiles.contains(where: { $0.id == profile.id }) else { return "" }
        if profile.id == store.activeProfileID, let active = store.activeCredential, !active.isEmpty {
            return active
        }
        return Keychain.read(account: Keychain.accountKey(for: profile.id)) ?? ""
    }

    // MARK: Actions

    private func runTestConnection() {
        guard !isTesting, !isSaving else { return }
        let profile = normalizedDraft()
        let credentialValue = effectiveCredential(for: profile)
        if profile.authMode.requiresCredential && credentialValue.isEmpty {
            testOutcome = .failure("Enter a credential before testing the connection.")
            return
        }
        importHint = nil

        testToken += 1
        let token = testToken
        testOutcome = nil
        isTesting = true

        Task {
            let result = await store.verifyConnection(profile: profile, credential: credentialValue)
            guard token == testToken else { return }
            isTesting = false
            switch result {
            case .success(let info):
                testOutcome = .success(info.summary)
            case .failure(let error):
                testOutcome = .failure(error.localizedDescription)
            }
        }
    }

    private func saveProfile(makeActive: Bool) {
        guard canSave else { return }
        let profile = normalizedDraft()
        let entered = credential.trimmingCharacters(in: .whitespacesAndNewlines)
        let credentialToStore: String? = (profile.authMode.requiresCredential && !entered.isEmpty) ? entered : nil

        testToken += 1
        testOutcome = nil
        isSaving = true
        let shouldActivate = makeActive || store.activeProfileID == nil

        Task {
            await store.saveProfile(profile, credential: credentialToStore, makeActive: shouldActivate)
            isSaving = false
            credential = ""
            showCredential = false
            isNew = false
            importHint = nil
            if let saved = store.profiles.first(where: { $0.id == profile.id }) {
                draft = saved
                refreshSavedCredential(for: saved)
            } else {
                draft = profile
                refreshSavedCredential(for: profile)
            }
        }
    }

    private func clearSavedCredential() {
        guard savedCredentialExists else { return }
        credential = ""
        showCredential = false
        testToken += 1
        isTesting = false
        testOutcome = nil

        if draft.id == store.activeProfileID {
            store.signOut()
            savedCredentialExists = false
        } else if let saved = store.profiles.first(where: { $0.id == draft.id }) {
            savedCredentialExists = false
            Task {
                await store.saveProfile(saved, credential: "", makeActive: false)
                if draft.id == saved.id {
                    refreshSavedCredential(for: draft)
                }
            }
        }
    }

    private func signOutActiveProfile() {
        store.signOut()
        testToken += 1
        isTesting = false
        testOutcome = nil
        credential = ""
        showCredential = false
        if draft.id == store.activeProfileID {
            savedCredentialExists = false
        } else {
            refreshSavedCredential(for: draft)
        }
    }

    private func deleteSelectedProfile() {
        guard canDelete else { return }
        let id = draft.id
        store.deleteProfile(id)
        if let next = store.activeProfile ?? store.profiles.first {
            loadDraft(next)
        } else {
            startNewProfile()
        }
    }

    private func exportSelectedProfile() {
        guard let profile = selectedSavedProfile else { return }
        ProfileFilePanels.exportProfiles([profile])
    }

    private func exportAllProfiles() {
        ProfileFilePanels.exportProfiles(store.profiles)
    }

    private func importFile() {
        guard let data = ProfileFilePanels.chooseProfileFile() else { return }
        beginImport(data: data)
    }

    private func handleDrop(_ url: URL) -> Bool {
        do {
            let data = try ProfileFilePanels.readProfileData(from: url)
            beginImport(data: data)
            return true
        } catch {
            importError = error.localizedDescription
            return false
        }
    }

    private func beginImport(data: Data) {
        do {
            importPreview = try ProfileExchange.preview(data: data, existingNames: store.profiles.map(\.name))
            showingImportSheet = true
        } catch {
            importError = error.localizedDescription
        }
    }

    private func importProfiles(_ imported: [ImportedProfile]) {
        guard let first = imported.first else { return }
        let hadProfiles = !store.profiles.isEmpty
        importHint = nil
        Task {
            for (index, item) in imported.enumerated() {
                await store.saveProfile(item.profile, credential: nil, makeActive: !hadProfiles && index == 0)
            }
            let savedFirst = store.profiles.first { $0.id == first.profile.id } ?? first.profile
            loadDraft(savedFirst)
            importHint = ProfileImportSummary.followUpHint(for: first)
        }
    }
}

// MARK: - Voice & AI

private struct VoiceSettingsTab: View {
    @State private var hotKey = HotKeyCenter.shared
    @State private var speechLocaleID = SpeechRecorder.preferredLocaleID
    @State private var speechLocales: [Locale] = []

    var body: some View {
        @Bindable var hotKey = hotKey

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SettingsSectionHeader("On-Device AI")

                GalleryRow(
                    "Apple Intelligence",
                    caption: "On-device Apple Intelligence powers voice task extraction and session digests."
                ) {
                    Text(Organizer.isAvailable ? "Ready" : "Off — enable in System Settings")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Organizer.isAvailable ? GalleryTheme.doneInk : GalleryTheme.accentText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                SettingsSectionHeader("Speech")

                GalleryRow(
                    "Speech Language",
                    caption: "Used for on-device transcription. Auto matches your Mac's language."
                ) {
                    SettingsPicker(
                        options: localeOptions,
                        title: { localeTitle($0) },
                        selection: $speechLocaleID
                    )
                    .onChange(of: speechLocaleID) { _, newValue in
                        SpeechRecorder.preferredLocaleID = newValue
                    }
                }

                SettingsSectionHeader("Global Shortcut")

                GalleryRow(
                    "Global Voice Shortcut",
                    caption: "Start voice capture from any app, even when Daily Log is in the background."
                ) {
                    Toggle("Global Voice Shortcut", isOn: $hotKey.isEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .accessibilityLabel("Global Voice Shortcut")
                }

                if hotKey.isEnabled {
                    GalleryRow("Shortcut") {
                        HStack(spacing: 12) {
                            ShortcutRecorderButton(shortcut: $hotKey.shortcut)
                            Button {
                                hotKey.shortcut = .defaultShortcut
                            } label: {
                                Text("Reset to ⌥⇧Space")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(hotKey.shortcut == .defaultShortcut ? GalleryTheme.mutedInk : GalleryTheme.ink)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(hotKey.shortcut == .defaultShortcut)
                            .help("Restore the default shortcut")
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task {
            let installed = await SpeechTranscriber.installedLocales
            speechLocales = installed.sorted {
                let a = Locale.current.localizedString(forIdentifier: $0.identifier) ?? $0.identifier
                let b = Locale.current.localizedString(forIdentifier: $1.identifier) ?? $1.identifier
                return a < b
            }
        }
    }

    private var localeOptions: [String] {
        [""] + speechLocales.map(\.identifier)
    }

    private func localeTitle(_ identifier: String) -> String {
        if identifier.isEmpty { return "Auto" }
        if let locale = speechLocales.first(where: { $0.identifier == identifier }) {
            return displayName(for: locale)
        }
        return displayName(for: Locale(identifier: identifier))
    }

    private func displayName(for locale: Locale) -> String {
        Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
    }
}

struct ShortcutRecorderButton: View {
    @Binding var shortcut: HotKeyShortcut
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            if isRecording { stopRecording() } else { startRecording() }
        } label: {
            Text(isRecording ? "Press shortcut…" : shortcut.displayString)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(isRecording ? GalleryTheme.accentText : GalleryTheme.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .frame(minWidth: 88)
                .background(GalleryTheme.elevated, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(
                            isRecording ? GalleryTheme.accent : GalleryTheme.hairline,
                            lineWidth: 1
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(isRecording ? "Press a shortcut with ⌃, ⌥, or ⌘ — Escape cancels" : "Click to record a new global shortcut")
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        isRecording = true
        HotKeyCenter.shared.setSuspended(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == UInt16(kVK_Escape) {
                stopRecording()
                return nil
            }
            let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
            let hasPrimaryModifier = !flags.intersection([.control, .option, .command]).isEmpty
            guard hasPrimaryModifier else { return nil }

            shortcut = HotKeyShortcut(
                keyCode: UInt32(event.keyCode),
                modifiers: HotKeyShortcut.carbonModifiers(from: flags)
            )
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        isRecording = false
        HotKeyCenter.shared.setSuspended(false)
    }
}

// MARK: - Digest

private struct DigestSettingsTab: View {
    @Environment(AppStore.self) private var store
    @State private var showingDigestSheet = false

    var body: some View {
        @Bindable var store = store

        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SettingsSectionHeader("Schedule")

                    GalleryRow(
                        "Auto-digest",
                        caption: "Collects new sessions from local coding tools and drafts tasks with Apple Intelligence for review."
                    ) {
                        Toggle("Auto-digest", isOn: $store.eodDigestEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .accessibilityLabel("Auto-digest")
                    }

                    if store.eodDigestEnabled {
                        GalleryRow("Digest Time") {
                            DatePicker(
                                "Digest Time",
                                selection: $store.eodDigestTime,
                                displayedComponents: .hourAndMinute
                            )
                            .labelsHidden()
                            .datePickerStyle(.field)
                            .fixedSize()
                            .accessibilityLabel("Digest Time")
                        }
                    }

                    SettingsSectionHeader("Coding Sessions")

                    GalleryRow("Sessions") {
                        HStack(spacing: 16) {
                            Button {
                                pullSessionsNow()
                            } label: {
                                HStack(spacing: 6) {
                                    if store.isPullingDigest {
                                        ProgressView().controlSize(.small)
                                        Text("Pulling…")
                                    } else {
                                        Text("Pull Sessions Now")
                                    }
                                }
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(
                                    store.isPullingDigest || store.needsSession
                                        ? GalleryTheme.mutedInk
                                        : GalleryTheme.ink
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(store.isPullingDigest || store.needsSession)
                            .help("Collect coding sessions and draft tasks for review")

                            if hasPendingReview {
                                Button {
                                    showingDigestSheet = true
                                } label: {
                                    Text("Review…")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(GalleryTheme.ink)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("Review today's pending digest drafts")
                            }

                            Spacer(minLength: 0)
                        }
                    }

                    GalleryRow("Last Digest") {
                        Text(store.lastDigestStatus ?? "No digest activity yet today.")
                            .font(.system(size: 11))
                            .foregroundStyle(GalleryTheme.mutedInk)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }

                    GalleryRow("Watermarks") {
                        Button {
                            store.resetDigestWatermarks()
                        } label: {
                            Text("Reset Today's Watermarks")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(store.isPullingDigest ? GalleryTheme.mutedInk : GalleryTheme.ink)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isPullingDigest)
                        .help("Clear today's digest history so sessions can be re-digested")
                    }

                    SettingsSectionHeader("Read-Only Local Sources")

                    ForEach(SessionSource.allCases) { source in
                        sourceRow(source)
                    }

                    Text("Daily Log only reads these local histories; nothing is written back to another app's data.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 12)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HairlineDivider()
            HStack(spacing: 8) {
                Text("Daily Log")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(GalleryTheme.mutedInk)
                Spacer(minLength: 0)
                Text("Version \(appVersion)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(GalleryTheme.mutedInk)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 9)
        }
        .sheet(isPresented: $showingDigestSheet) {
            DigestView { showingDigestSheet = false }
                .environment(store)
                .frame(width: 440)
                .background(GalleryTheme.canvas)
                .presentationBackground(GalleryTheme.canvas)
        }
    }

    private func sourceRow(_ source: SessionSource) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: sourceIcon(source))
                    .font(.system(size: 11))
                    .foregroundStyle(GalleryTheme.mutedInk)
                    .frame(width: 16, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.rawValue)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(GalleryTheme.ink)
                    Text(sourceDetail(source))
                        .font(.system(size: 10.5))
                        .foregroundStyle(GalleryTheme.mutedInk)
                }
                Spacer(minLength: 8)
                Text("Read-only")
                    .font(.system(size: 10))
                    .foregroundStyle(GalleryTheme.mutedInk)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 7)
            HairlineDivider(color: GalleryTheme.rowHairline)
                .padding(.horizontal, 20)
        }
    }

    private var hasPendingReview: Bool {
        store.pendingDigestDay == store.dayString && !store.pendingDigestDrafts.isEmpty
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    private func pullSessionsNow() {
        Task {
            store.goToToday()
            if await store.pullDigest(for: .now), !store.pendingDigestDrafts.isEmpty {
                showingDigestSheet = true
            }
        }
    }

    private func sourceDetail(_ source: SessionSource) -> String {
        switch source {
        case .t3Code: return "Threads, prompts, and outcomes"
        case .claudeCode: return "History and project transcripts"
        case .openCode: return "Session summaries and file changes"
        case .antigravity: return "Conversation summaries"
        }
    }

    private func sourceIcon(_ source: SessionSource) -> String {
        switch source {
        case .t3Code: return "terminal"
        case .claudeCode: return "chevron.left.forwardslash.chevron.right"
        case .openCode: return "curlybraces"
        case .antigravity: return "sparkles"
        }
    }
}
