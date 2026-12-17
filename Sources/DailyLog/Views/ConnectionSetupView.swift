import AppKit
import SwiftUI

/// Dedicated setup window content for configuring a Daily Log server profile.
struct ConnectionSetupView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private enum AuthChoice: String, CaseIterable, Identifiable {
        case bearer = "Bearer Token"
        case apiKey = "API Key Header"
        case cookie = "Session Cookie"
        case none = "No Auth"

        var id: String { rawValue }
    }

    private enum TestState: Equatable {
        case idle
        case testing
        case connected(String)
        case failed(String)
    }

    // Setup form state
    @State private var draftProfileID = UUID()
    @State private var profileName = "Primary"
    @State private var environmentKind: EnvironmentKind = .standard
    @State private var baseURL = ""
    @State private var authChoice: AuthChoice = .bearer
    @State private var headerName = "X-API-Key"
    @State private var apiKeyPrefix = ""
    @State private var cookieName = "session"
    @State private var sendOrigin = true
    @State private var credential = ""
    @State private var showCredential = false
    @State private var apiPrefix = "/api"
    @State private var webURL = ""
    @State private var customHeaders: [CustomHeader] = []
    @State private var destinationKind: DestinationKind = .standardAPI
    @State private var previousAuthMode: AuthMode?
    @State private var webhookConfig = WebhookConfig()
    @State private var localFileConfig = LocalFileConfig()
    @State private var statusMapping = StatusMapping.identity
    @State private var customFields: [CustomFieldDef] = []
    @State private var showAdvanced = false
    @State private var isTesting = false
    @State private var testState: TestState = .idle
    @State private var isConnecting = false
    @State private var contentHeight: CGFloat = 0
    @State private var importPreview: ImportPreview?
    @State private var showingImportSheet = false
    @State private var importError: String?
    @State private var importHint: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    HairlineDivider()
                    destinationSection
                    switch destinationKind {
                    case .standardAPI:
                        HairlineDivider()
                        serverSection
                        HairlineDivider()
                        authSection
                        HairlineDivider()
                        advancedSection
                    case .webhook:
                        HairlineDivider()
                        webhookProfileSection
                        HairlineDivider()
                        webhookSection
                        HairlineDivider()
                        authSection
                        HairlineDivider()
                        standaloneCustomHeadersSection
                    case .localFile:
                        HairlineDivider()
                        localFileProfileSection
                        HairlineDivider()
                        localFileSection
                    }
                    HairlineDivider()
                    statusMappingSection
                    HairlineDivider()
                    customFieldsSection
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .frame(height: min(max(contentHeight, 260), 560))

            HairlineDivider()
            footer
        }
        .frame(width: 480)
        .background(GalleryTheme.canvas)
        .onAppear {
            seedFromActiveProfile()
        }
        .onChange(of: testFingerprint) { _, _ in
            if testState != .idle && testState != .testing {
                testState = .idle
            }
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
    }

    private var importErrorPresented: Binding<Bool> {
        Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Connect Daily Log")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(GalleryTheme.ink)
                Text("Configure a server profile for daily task logging.")
                    .font(.system(size: 11))
                    .foregroundStyle(GalleryTheme.mutedInk)
            }
            Spacer(minLength: 8)
            if destinationKind != .localFile {
                EnvironmentLabel(kind: environmentKind)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    // MARK: - Sections

    private var destinationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("Destination")
            DestinationKindPicker(selection: destinationBinding)
            Text(destinationKind.summary)
                .font(.system(size: 11))
                .foregroundStyle(GalleryTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                importProfileFile()
            } label: {
                Text("Import profile file…")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(GalleryTheme.ink)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Import profiles from a .dailylog or .json file")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionLabel("Server")

            profileNameField

            environmentRow

            VStack(alignment: .leading, spacing: 4) {
                fieldLabel("Base URL")
                TextField("https://your-server.example.com", text: $baseURL)
                    .galleryField()
                if !trimmedBaseURL.isEmpty && !builtProfile.isValidURL {
                    Text("Enter a valid http(s) URL, for example https://your-server.example.com")
                        .font(.system(size: 10))
                        .foregroundStyle(GalleryTheme.blockedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var profileNameField: some View {
        VStack(alignment: .leading, spacing: 4) {
            fieldLabel("Profile Name")
            TextField("Primary", text: $profileName)
                .galleryField()
        }
    }

    private var environmentRow: some View {
        HStack(alignment: .center, spacing: 12) {
            fieldLabel("Environment")
            Spacer(minLength: 8)
            Picker("Environment", selection: environmentBinding) {
                ForEach(EnvironmentKind.allCases) { kind in
                    Text(kind.rawValue).tag(kind)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 186)
        }
    }

    private var webhookProfileSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionLabel("Profile")
            profileNameField
            environmentRow
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var localFileProfileSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionLabel("Profile")
            profileNameField
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var webhookSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("Webhook")
            WebhookEditor(
                config: $webhookConfig,
                customFields: customFields,
                fingerprint: testFingerprint,
                canSendTest: canTest,
                sendTest: {
                    let credentialValue = builtAuthMode.requiresCredential ? credential : ""
                    return await store.sendTestPayload(profile: builtProfile, credential: credentialValue)
                }
            )
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var localFileSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("Local Files")
            LocalFileEditor(config: $localFileConfig)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var standaloneCustomHeadersSection: some View {
        customHeadersSection
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
    }

    private var statusMappingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("Status Mapping")
            StatusMappingEditor(mapping: $statusMapping)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var customFieldsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("Custom Fields")
            CustomFieldsEditor(fields: $customFields)
                .id(draftProfileID)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var authSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionLabel("Authentication")

            HStack(alignment: .center, spacing: 12) {
                fieldLabel("Auth Mode")
                Spacer(minLength: 8)
                Menu {
                    ForEach(AuthChoice.allCases) { choice in
                        Button {
                            authChoice = choice
                        } label: {
                            if choice == authChoice {
                                Label(choice.rawValue, systemImage: "checkmark")
                            } else {
                                Text(choice.rawValue)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(authChoice.rawValue)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(GalleryTheme.ink)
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
                .help("Choose authentication mode")
            }

            if authChoice == .apiKey {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        fieldLabel("Header")
                        TextField("X-API-Key", text: $headerName)
                            .galleryField()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        fieldLabel("Prefix")
                        TextField("Optional", text: $apiKeyPrefix)
                            .galleryField()
                    }
                }
            } else if authChoice == .cookie {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        fieldLabel("Cookie name")
                        TextField("session", text: $cookieName)
                            .galleryField()
                    }
                    Toggle(isOn: $sendOrigin) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Send Origin header")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(GalleryTheme.ink)
                            Text("Required by some session-protected APIs.")
                                .font(.system(size: 10))
                                .foregroundStyle(GalleryTheme.mutedInk)
                        }
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
            }

            if authChoice != .none {
                VStack(alignment: .leading, spacing: 4) {
                    fieldLabel("Credential")
                    CredentialField(
                        placeholder: builtAuthMode.credentialPlaceholder,
                        text: $credential,
                        reveal: $showCredential
                    )
                    Text(credentialHelper(for: builtAuthMode))
                        .font(.system(size: 10))
                        .foregroundStyle(GalleryTheme.mutedInk)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    showAdvanced.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .rotationEffect(.degrees(showAdvanced ? 90 : 0))
                    Text("Advanced & Experiment Options")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(GalleryTheme.ink)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(showAdvanced ? "Hide advanced options" : "Show advanced options")

            if showAdvanced {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        fieldLabel("API Prefix")
                        TextField("/api", text: $apiPrefix)
                            .galleryField()
                        Text("Path appended to the server URL for API requests.")
                            .font(.system(size: 10))
                            .foregroundStyle(GalleryTheme.mutedInk)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        fieldLabel("Web URL (optional)")
                        TextField("https://your-server.example.com", text: $webURL)
                            .galleryField()
                        Text("Used for the Open Web link in the footer.")
                            .font(.system(size: 10))
                            .foregroundStyle(GalleryTheme.mutedInk)
                    }

                    customHeadersSection
                }
                .padding(.top, 12)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private var customHeadersSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                fieldLabel("Custom headers")
                Spacer(minLength: 8)
                Button {
                    customHeaders.append(CustomHeader(name: "", value: ""))
                } label: {
                    Text("Add Header")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Add a custom request header")
            }

            if customHeaders.isEmpty {
                Text("No custom headers added.")
                    .font(.system(size: 10))
                    .foregroundStyle(GalleryTheme.mutedInk)
            } else {
                VStack(spacing: 10) {
                    ForEach($customHeaders) { $header in
                        HStack(spacing: 8) {
                            Toggle("", isOn: $header.enabled)
                                .labelsHidden()
                                .toggleStyle(.checkbox)
                                .help(header.enabled ? "Header is sent" : "Header is disabled")
                            TextField("Name", text: $header.name)
                                .galleryField()
                            TextField("Value", text: $header.value)
                                .galleryField()
                            Button {
                                customHeaders.removeAll { $0.id == header.id }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(GalleryTheme.mutedInk)
                                    .frame(width: 20, height: 20)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Remove header")
                        }
                        .opacity(header.enabled ? 1 : 0.55)
                    }
                }
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if testState != .idle {
                testResult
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

            HStack(spacing: 12) {
                Button(action: testConnection) {
                    HStack(spacing: 6) {
                        if isTesting {
                            ProgressView().controlSize(.small)
                        }
                        Text(isTesting ? "Testing…" : "Test Connection")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(canTest ? GalleryTheme.ink : GalleryTheme.mutedInk)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canTest)
                .help("Test the current profile and credential")

                Spacer(minLength: 8)

                Button(action: connect) {
                    HStack(spacing: 6) {
                        if isConnecting {
                            ProgressView().controlSize(.small)
                        }
                        Text(isConnecting ? "Connecting…" : "Save & Connect")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(canSubmit ? GalleryTheme.accentText : GalleryTheme.mutedInk)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                .disabled(!canSubmit)
                .help("Save this profile and connect")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var testResult: some View {
        switch testState {
        case .idle:
            EmptyView()
        case .testing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Testing connection…")
                    .font(.system(size: 11))
                    .foregroundStyle(GalleryTheme.mutedInk)
                Spacer(minLength: 0)
            }
        case .connected(let message):
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(GalleryTheme.doneInk)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        case .failed(let message):
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(GalleryTheme.blockedInk)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }

    // MARK: - Derived state

    private var trimmedBaseURL: String {
        baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedCredential: String {
        credential.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var builtAuthMode: AuthMode {
        switch authChoice {
        case .bearer:
            return .bearer
        case .apiKey:
            let name = headerName.trimmingCharacters(in: .whitespacesAndNewlines)
            let prefix = apiKeyPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
            return .apiKey(header: name.isEmpty ? "X-API-Key" : name, prefix: prefix)
        case .cookie:
            let name = cookieName.trimmingCharacters(in: .whitespacesAndNewlines)
            return .cookie(name: name.isEmpty ? "session" : name, sendOrigin: sendOrigin)
        case .none:
            return .none
        }
    }

    private var resolvedCustomHeaders: [CustomHeader] {
        customHeaders.compactMap { header in
            let name = header.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }
            var copy = header
            copy.name = name
            copy.value = header.value.trimmingCharacters(in: .whitespacesAndNewlines)
            return copy
        }
    }

    private var rawProfile: ServerProfile {
        let trimmedName = profileName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAPI = apiPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedWeb = webURL.trimmingCharacters(in: .whitespacesAndNewlines)
        var profile = ServerProfile(
            id: draftProfileID,
            name: trimmedName.isEmpty ? (environmentKind == .experiment ? "Experiment" : "Primary") : trimmedName,
            baseURL: trimmedBaseURL,
            apiPrefix: trimmedAPI,
            webURL: trimmedWeb.isEmpty ? nil : trimmedWeb,
            authMode: builtAuthMode,
            customHeaders: resolvedCustomHeaders,
            environmentKind: environmentKind
        )
        profile.destinationKind = destinationKind
        profile.webhook = webhookConfig
        profile.localFile = localFileConfig
        profile.statusMapping = statusMapping
        profile.customFields = customFields
        return profile
    }

    private var builtProfile: ServerProfile {
        DestinationFormLogic.normalizedDestination(rawProfile)
    }

    private var blockingIssues: [String] {
        DestinationFormLogic.blockingIssues(profile: rawProfile)
    }

    private var canTest: Bool {
        canSubmit
            && !isConnecting
            && !isTesting
    }

    private var canSubmit: Bool {
        DestinationFormLogic.canConnect(profile: builtProfile, credential: credential)
            && blockingIssues.isEmpty
            && !isConnecting
            && !isTesting
    }

    private var testFingerprint: String {
        DestinationFormLogic.fingerprint(profile: builtProfile, credential: credential)
    }

    private var destinationBinding: Binding<DestinationKind> {
        Binding(
            get: { destinationKind },
            set: { newValue in
                let previous = destinationKind
                guard newValue != previous else { return }
                let currentAuth = builtAuthMode
                let remembered = newValue == .localFile ? currentAuth : previousAuthMode
                if newValue == .localFile {
                    previousAuthMode = currentAuth
                }
                destinationKind = newValue
                applyAuthMode(DestinationFormLogic.authMode(
                    afterSwitchingFrom: previous,
                    to: newValue,
                    previous: remembered,
                    current: currentAuth
                ))
                if newValue != .localFile {
                    previousAuthMode = nil
                }
                if !DestinationFormLogic.usesEnvironmentKind(newValue) {
                    environmentKind = .standard
                }
                if !DestinationFormLogic.usesWebURL(newValue) {
                    webURL = ""
                }
                if newValue == .localFile,
                   localFileConfig.folderPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    localFileConfig.folderPath = DestinationFormLogic.suggestedLocalFolder()
                }
            }
        )
    }

    private func applyAuthMode(_ mode: AuthMode) {
        switch mode {
        case .bearer:
            authChoice = .bearer
        case .apiKey(let header, let prefix):
            authChoice = .apiKey
            headerName = header.isEmpty ? "X-API-Key" : header
            apiKeyPrefix = prefix
        case .cookie(let name, let origin):
            authChoice = .cookie
            cookieName = name.isEmpty ? "session" : name
            sendOrigin = origin
        case .none:
            authChoice = .none
        }
    }

    private var environmentBinding: Binding<EnvironmentKind> {
        Binding(
            get: { environmentKind },
            set: { newValue in
                let currentAuto = environmentKind == .experiment ? "Experiment" : "Primary"
                let trimmedName = profileName.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmedName.isEmpty || trimmedName == currentAuto {
                    profileName = newValue == .experiment ? "Experiment" : "Primary"
                }
                environmentKind = newValue
            }
        )
    }

    // MARK: - Actions

    private func seedFromActiveProfile() {
        if let profile = store.activeProfile {
            applyProfileToForm(profile)
        } else {
            draftProfileID = UUID()
            profileName = "Primary"
            environmentKind = .standard
            baseURL = ""
            apiPrefix = "/api"
            webURL = ""
            customHeaders = []
            authChoice = .bearer
            headerName = "X-API-Key"
            apiKeyPrefix = ""
            cookieName = "session"
            sendOrigin = true
            destinationKind = .standardAPI
            webhookConfig = WebhookConfig()
            localFileConfig = LocalFileConfig()
            statusMapping = .identity
            customFields = []
        }
        resetFormTransient()
    }

    private func applyProfileToForm(_ profile: ServerProfile) {
        draftProfileID = profile.id
        let trimmedName = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        profileName = trimmedName.isEmpty ? "Primary" : profile.name
        environmentKind = profile.environmentKind
        baseURL = profile.baseURL
        apiPrefix = profile.apiPrefix
        webURL = profile.webURL ?? ""
        customHeaders = profile.customHeaders
        applyAuthMode(profile.authMode)
        destinationKind = profile.destinationKind
        webhookConfig = profile.webhook
        localFileConfig = profile.localFile
        statusMapping = profile.statusMapping
        customFields = profile.customFields
        if destinationKind == .localFile {
            authChoice = .none
        }
    }

    private func resetFormTransient() {
        credential = ""
        showCredential = false
        previousAuthMode = nil
        testState = .idle
        isTesting = false
        isConnecting = false
        importHint = nil
    }

    private func importProfileFile() {
        guard let data = ProfileFilePanels.chooseProfileFile() else { return }
        beginImport(data: data)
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
        importHint = nil
        Task {
            for item in imported {
                await store.saveProfile(item.profile, credential: nil, makeActive: false)
            }
            let loaded = store.profiles.first { $0.id == first.profile.id } ?? first.profile
            applyProfileToForm(loaded)
            resetFormTransient()
            importHint = ProfileImportSummary.followUpHint(for: first)
        }
    }

    private func testConnection() {
        guard canTest else { return }
        importHint = nil
        let profile = builtProfile
        let credentialValue = builtAuthMode.requiresCredential ? credential : ""
        let fingerprint = testFingerprint
        isTesting = true
        testState = .testing
        Task {
            let result = await store.verifyConnection(profile: profile, credential: credentialValue)
            isTesting = false
            guard fingerprint == testFingerprint else {
                if testState == .testing {
                    testState = .idle
                }
                return
            }
            switch result {
            case .success(let info):
                testState = .connected(info.summary)
            case .failure(let error):
                testState = .failed(error.localizedDescription)
            }
        }
    }

    private func connect() {
        guard canSubmit else { return }
        importHint = nil
        let profile = builtProfile
        let credentialValue = builtAuthMode.requiresCredential ? credential : ""
        isConnecting = true
        testState = .idle
        Task {
            await store.saveProfile(profile, credential: credentialValue, makeActive: true)
            isConnecting = false
            if !store.needsSetup && !store.sessionExpired && store.errorMessage == nil {
                dismiss()
            } else {
                let message = store.errorMessage
                    ?? (store.sessionExpired
                        ? "Server rejected this credential. Check it and try again."
                        : "Couldn't connect. Check the server URL and try again.")
                testState = .failed(message)
            }
        }
    }

    private func credentialHelper(for mode: AuthMode) -> String {
        switch mode {
        case .bearer:
            return "Sent as Authorization: Bearer <token>."
        case .apiKey(let header, _):
            let name = header.trimmingCharacters(in: .whitespacesAndNewlines)
            return "Sent in the \(name.isEmpty ? "X-API-Key" : name) header."
        case .cookie(let name, _):
            let cookie = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return "Sent as Cookie: \(cookie.isEmpty ? "session" : cookie)=<value>."
        case .none:
            return ""
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(GalleryTheme.mutedInk)
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(GalleryTheme.mutedInk)
    }
}

// MARK: - Supporting views

private struct CredentialField: View {
    let placeholder: String
    @Binding var text: String
    @Binding var reveal: Bool
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if reveal {
                    TextField(placeholder, text: $text)
                } else {
                    SecureField(placeholder, text: $text)
                }
            }
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(GalleryTheme.ink)
            .onSubmit { onSubmit?() }

            Button {
                reveal.toggle()
            } label: {
                Image(systemName: reveal ? "eye.slash" : "eye")
                    .font(.system(size: 11))
                    .foregroundStyle(GalleryTheme.mutedInk)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(reveal ? "Hide credential" : "Show credential")
        }
        .padding(.vertical, 6)
        .overlay(alignment: .bottom) {
            HairlineDivider(color: GalleryTheme.hairline)
        }
    }
}

private struct GalleryFieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(GalleryTheme.ink)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) {
                HairlineDivider(color: GalleryTheme.hairline)
            }
    }
}

private extension View {
    func galleryField() -> some View {
        modifier(GalleryFieldStyle())
    }
}
