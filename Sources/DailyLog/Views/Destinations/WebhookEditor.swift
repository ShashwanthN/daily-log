import SwiftUI

struct WebhookEditor: View {
    @Binding var config: WebhookConfig
    var customFields: [CustomFieldDef] = []
    let fingerprint: String
    let canSendTest: Bool
    let sendTest: () async -> Result<String, Error>

    private enum PayloadState: Equatable {
        case idle
        case sending
        case success(String)
        case failure(String)
    }

    @State private var payloadState: PayloadState = .idle
    @State private var attempt = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            urlField
            methodAndContentType
            templateField
            validationMessages
            tokenReference
            projectNames
            readDisclosure
            testPayloadSection
        }
        .onChange(of: fingerprint) { _, _ in
            attempt += 1
            payloadState = .idle
        }
    }

    // MARK: - Fields

    private var trimmedURL: String {
        config.url.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var urlField: some View {
        VStack(alignment: .leading, spacing: 4) {
            DestinationFieldLabel("Webhook URL")
            TextField("https://example.com/hooks/tasks", text: $config.url)
                .destinationField()
            if !trimmedURL.isEmpty && !ServerProfile.isHTTPURL(trimmedURL) {
                Text("Enter a valid http(s) URL.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(GalleryTheme.blockedInk)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                DestinationCaption("Each task is sent here. Supports {{date}}.")
            }
        }
    }

    private var methodOptions: [String] {
        let current = config.method
        if current.isEmpty || DestinationFormLogic.webhookMethods.contains(current) {
            return DestinationFormLogic.webhookMethods
        }
        return DestinationFormLogic.webhookMethods + [current]
    }

    private var contentTypeOptions: [String] {
        let current = config.contentType
        if current.isEmpty || DestinationFormLogic.webhookContentTypes.contains(current) {
            return DestinationFormLogic.webhookContentTypes
        }
        return DestinationFormLogic.webhookContentTypes + [current]
    }

    private var methodAndContentType: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                DestinationFieldLabel("Method")
                DestinationInlineMenu(options: methodOptions, title: { $0 }, selection: $config.method)
            }
            VStack(alignment: .leading, spacing: 4) {
                DestinationFieldLabel("Content Type")
                DestinationInlineMenu(options: contentTypeOptions, title: { $0 }, selection: $config.contentType)
            }
            Spacer(minLength: 0)
        }
    }

    private var templateField: some View {
        VStack(alignment: .leading, spacing: 4) {
            DestinationFieldLabel("Body Template")
            TextEditor(text: $config.bodyTemplate)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(GalleryTheme.ink)
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(minHeight: 120, maxHeight: 160)
                .background(GalleryTheme.elevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(GalleryTheme.hairline, lineWidth: 1)
                )
        }
    }

    private var validationMessages: some View {
        let issues = TemplateRenderer.validate(
            template: config.bodyTemplate,
            contentType: config.contentType,
            knownFieldKeys: DestinationFormLogic.knownFieldKeys(customFields)
        )
        return Group {
            if !issues.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(issues, id: \.self) { issue in
                        Text(issue)
                            .font(.system(size: 10.5))
                            .foregroundStyle(GalleryTheme.blockedInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private var tokens: [String] {
        DestinationFormLogic.webhookTokens(customFields: customFields)
    }

    private var tokenReference: some View {
        VStack(alignment: .leading, spacing: 5) {
            DestinationFieldLabel("Tokens")
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 84), spacing: 6, alignment: .leading)],
                alignment: .leading,
                spacing: 6
            ) {
                ForEach(tokens, id: \.self) { token in
                    Button {
                        insertToken(token)
                    } label: {
                        Text("{{\(token)}}")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(GalleryTheme.ink)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(GalleryTheme.elevated, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Insert {{\(token)}}")
                }
            }
            DestinationCaption("Click a token to append it to the template. Custom field keys become {{key}} tokens.")
        }
    }

    private var projectNames: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                DestinationFieldLabel("Projects")
                Spacer(minLength: 8)
                Button {
                    config.projectNames.append("")
                } label: {
                    Text("Add Project")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(GalleryTheme.ink)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Add a project name offered in the review screen")
            }
            if config.projectNames.isEmpty {
                DestinationCaption("No projects yet. A webhook has no project list of its own.")
            } else {
                ForEach(config.projectNames.indices, id: \.self) { index in
                    HStack(spacing: 8) {
                        TextField("Project name", text: projectNameBinding(index))
                            .destinationField()
                        Button {
                            guard index < config.projectNames.count else { return }
                            config.projectNames.remove(at: index)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(GalleryTheme.mutedInk)
                                .frame(width: 20, height: 20)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Remove project")
                    }
                }
            }
        }
    }

    private func projectNameBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: {
                index < config.projectNames.count ? config.projectNames[index] : ""
            },
            set: { newValue in
                guard index < config.projectNames.count else { return }
                config.projectNames[index] = newValue
            }
        )
    }

    private var readOptions: [String] {
        guard let read = config.read else { return DestinationFormLogic.webhookReadMethods }
        if read.method.isEmpty || DestinationFormLogic.webhookReadMethods.contains(read.method) {
            return DestinationFormLogic.webhookReadMethods
        }
        return DestinationFormLogic.webhookReadMethods + [read.method]
    }

    private var readDisclosure: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    if config.read == nil {
                        config.read = WebhookReadConfig()
                    } else {
                        config.read = nil
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .rotationEffect(.degrees(config.read != nil ? 90 : 0))
                    Text("Read existing tasks")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(GalleryTheme.ink)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(config.read != nil ? "Hide read settings" : "Show read settings")

            if config.read != nil {
                DestinationCaption("Optional. Lets Digest deduplicate and shows existing tasks when the endpoint can list them.")
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        DestinationFieldLabel("Read URL")
                        TextField("https://example.com/api/tasks", text: readBinding(\.url))
                            .destinationField()
                        DestinationCaption("Supports {{date}}.")
                    }
                    HStack(alignment: .top, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            DestinationFieldLabel("Method")
                            DestinationInlineMenu(
                                options: readOptions,
                                title: { $0 },
                                selection: readBinding(\.method)
                            )
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            DestinationFieldLabel("Items Path")
                            TextField("data.tasks", text: readBinding(\.itemsPath))
                                .destinationField()
                        }
                    }
                    DestinationCaption("Dot path to the item array. Leave empty when the response root is the array.")
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 10) {
                        readKeyField("ID Key", keyPath: \.idKey, placeholder: "id")
                        readKeyField("Title Key", keyPath: \.titleKey, placeholder: "title")
                        readKeyField("Status Key", keyPath: \.statusKey, placeholder: "status")
                        readKeyField("Project Key", keyPath: \.projectKey, placeholder: "project")
                    }
                }
            }
        }
    }

    private func readKeyField(
        _ title: String,
        keyPath: WritableKeyPath<WebhookReadConfig, String>,
        placeholder: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            DestinationFieldLabel(title)
            TextField(placeholder, text: readBinding(keyPath))
                .destinationField()
        }
    }

    private func readBinding(_ keyPath: WritableKeyPath<WebhookReadConfig, String>) -> Binding<String> {
        Binding(
            get: {
                config.read?[keyPath: keyPath] ?? ""
            },
            set: { newValue in
                var read = config.read ?? WebhookReadConfig()
                read[keyPath: keyPath] = newValue
                config.read = read
            }
        )
    }

    private var testPayloadSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                runSendTest()
            } label: {
                HStack(spacing: 6) {
                    if payloadState == .sending {
                        ProgressView().controlSize(.small)
                    }
                    Text(payloadState == .sending ? "Sending…" : "Send test payload")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(canSendTest && payloadState != .sending ? GalleryTheme.ink : GalleryTheme.mutedInk)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canSendTest || payloadState == .sending)
            .help("Send one clearly marked sample task to this webhook")

            DestinationCaption("Sends one clearly marked sample task to the webhook URL. It is not saved to your task list.")

            switch payloadState {
            case .success(let message):
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(GalleryTheme.doneInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            case .failure(let message):
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(GalleryTheme.blockedInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            case .idle, .sending:
                EmptyView()
            }
        }
    }

    // MARK: - Actions

    private func insertToken(_ token: String) {
        let insertion = "{{\(token)}}"
        if config.bodyTemplate.isEmpty {
            config.bodyTemplate = insertion
        } else {
            config.bodyTemplate += insertion
        }
    }

    private func runSendTest() {
        guard canSendTest, payloadState != .sending else { return }
        attempt += 1
        let current = attempt
        payloadState = .sending
        Task {
            let result = await sendTest()
            guard current == attempt else { return }
            switch result {
            case .success(let message):
                let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
                payloadState = .success(trimmed.isEmpty ? "Test payload sent." : trimmed)
            case .failure(let error):
                payloadState = .failure(error.localizedDescription)
            }
        }
    }
}
