import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class VoiceCaptureController {
    static let shared = VoiceCaptureController()

    enum Phase: Equatable {
        case recording
        case transcribing
        case organizing
        case review
        case editNotes
    }

    private(set) var isVisible = false
    var phase: Phase = .recording
    var notes = ""
    var drafts: [Draft] = []
    var localError: String?
    var isSending = false

    let recorder = SpeechRecorder()

    private var panel: NSPanel?

    private init() {}

    func handleGlobalHotKey() {
        if !isVisible {
            openAndRecord()
        } else {
            switch phase {
            case .recording:
                stopToEdit()
            case .transcribing, .organizing, .review, .editNotes:
                panel?.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    func openAndRecord() {
        let store = AppStore.shared
        localError = nil
        drafts = []
        notes = ""
        phase = .recording

        ensurePanel()
        positionPanel()
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        isVisible = true

        guard !store.needsSession else {
            phase = .editNotes
            localError = store.requiresCredential
                ? "Sign in to Daily Log from the menu bar first."
                : "Daily Log isn't set up. Finish setup from the menu bar first."
            return
        }

        startRecordingFlow()
    }

    func startRecordingFlow() {
        localError = nil
        phase = .recording
        Task {
            let started = await recorder.start()
            if !started {
                phase = .editNotes
                localError = recorder.errorMessage ?? "Couldn't start recording."
            }
        }
    }

    func stopToEdit() {
        guard phase == .recording else { return }
        localError = nil
        Task {
            phase = .transcribing
            if let transcript = await recorder.stopAndTranscribe() {
                let prefix = notes.trimmingCharacters(in: .whitespacesAndNewlines)
                notes = prefix.isEmpty ? transcript : "\(prefix)\n\(transcript)"
            } else {
                localError = recorder.errorMessage
            }
            phase = .editNotes
        }
    }

    func organizeEditedNotes() {
        let finalNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !finalNotes.isEmpty else {
            localError = "Speak or type some notes first."
            return
        }
        Task { await runOrganize(with: finalNotes) }
    }

    private func runOrganize(with text: String) async {
        guard Organizer.isAvailable else {
            phase = .editNotes
            localError = "Apple Intelligence is off. Enable it in System Settings."
            return
        }
        phase = .organizing
        localError = nil
        do {
            let store = AppStore.shared
            let result = try await Organizer.organize(text, projects: store.projects, defaultStatus: store.defaultStatus, customFields: store.customFields)
            if result.isEmpty {
                phase = .editNotes
                localError = "No tasks found in what you said. Edit or add more detail."
            } else {
                drafts = result
                phase = .review
            }
        } catch {
            phase = .editNotes
            localError = error.localizedDescription
        }
    }

    func sendDrafts() {
        let store = AppStore.shared
        guard !isSending else { return }
        guard DraftSendGate(drafts: drafts, canCreateProjects: store.canCreateProjects).canSend else { return }
        isSending = true
        Task {
            defer { isSending = false }
            if await store.send(drafts) {
                dismiss()
            } else {
                localError = store.errorMessage ?? "Couldn't log tasks"
            }
        }
    }

    func dismiss() {
        recorder.cancel()
        panel?.orderOut(nil)
        isVisible = false
        localError = nil
    }

    private func ensurePanel() {
        if panel != nil { return }
        let p = VoiceFloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 300),
            styleMask: [.titled, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.titlebarSeparatorStyle = .none
        p.isMovableByWindowBackground = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.standardWindowButton(.closeButton)?.isHidden = true
        p.standardWindowButton(.miniaturizeButton)?.isHidden = true
        p.standardWindowButton(.zoomButton)?.isHidden = true

        let hosting = NSHostingView(rootView: VoiceCaptureView(controller: self).environment(AppStore.shared))
        hosting.sizingOptions = [.intrinsicContentSize]
        p.contentView = hosting
        self.panel = p
    }

    private func positionPanel() {
        guard let panel else { return }
        let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return }
        let width: CGFloat = 440
        let x = frame.midX - width / 2
        let y = frame.maxY - 300
        panel.setFrameOrigin(NSPoint(x: x, y: max(frame.minY + 40, y)))
    }
}

private final class VoiceFloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        Task { @MainActor in
            VoiceCaptureController.shared.dismiss()
        }
    }
}

struct VoiceCaptureView: View {
    @Environment(AppStore.self) private var store
    @Bindable var controller: VoiceCaptureController
    @State private var reviewHeight: CGFloat = 0
    @State private var levels: [Float] = Array(repeating: 0, count: 28)

    private let waveformBarCount = 28
    private let cornerRadius: CGFloat = 12

    var body: some View {
        VStack(spacing: 0) {
            header
            HairlineDivider()

            switch controller.phase {
            case .recording:
                recordingBody
            case .transcribing:
                busyBody("Transcribing speech…")
            case .organizing:
                busyBody("Turning speech into tasks…")
            case .editNotes:
                editNotesBody
            case .review:
                reviewBody
            }

            if let err = controller.localError {
                errorBanner(err)
            }
        }
        .frame(width: 440)
        .background(GalleryTheme.canvas)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(GalleryTheme.hairline, lineWidth: 1)
        )
        .onChange(of: controller.recorder.audioLevel) { _, newLevel in
            guard controller.phase == .recording else { return }
            var updated = levels
            updated.removeFirst()
            updated.append(max(0, min(1, newLevel)))
            levels = updated
        }
        .onChange(of: controller.phase) { _, newPhase in
            if newPhase == .recording {
                levels = Array(repeating: 0, count: waveformBarCount)
            }
        }
        .onChange(of: controller.isVisible) { _, visible in
            if visible {
                levels = Array(repeating: 0, count: waveformBarCount)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "mic")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(GalleryTheme.mutedInk)
            Text("Voice Capture")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(GalleryTheme.ink)
            Text(phaseTitle)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(controller.phase == .recording ? GalleryTheme.accentText : GalleryTheme.mutedInk)
            Spacer(minLength: 8)
            Text(HotKeyCenter.shared.shortcut.displayString)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(GalleryTheme.mutedInk)
                .lineLimit(1)
                .help(controller.phase == .recording
                      ? "Press \(HotKeyCenter.shared.shortcut.displayString) to stop"
                      : "Global shortcut")
            Button {
                controller.dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(GalleryTheme.mutedInk)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .help("Close (Esc)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var phaseTitle: String {
        switch controller.phase {
        case .recording: "Recording"
        case .transcribing: "Transcribing"
        case .organizing: "Organizing"
        case .editNotes: "Edit Notes"
        case .review: "Review"
        }
    }

    // MARK: - Recording

    private var recordingBody: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                Text(formatDuration(controller.recorder.elapsedSeconds))
                    .font(.system(size: 22, weight: .regular, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(GalleryTheme.ink)

                RollingWaveform(levels: levels)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 18)

            HairlineDivider()
            HStack(spacing: 12) {
                secondaryButton("Cancel") {
                    controller.dismiss()
                }

                Spacer(minLength: 4)

                Button {
                    controller.stopToEdit()
                } label: {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(GalleryTheme.accentText)
                        .frame(width: 28, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                .help("Stop recording and transcribe")
                .accessibilityLabel("Stop recording")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    // MARK: - Busy

    private func busyBody(_ title: String) -> some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            ProgressView()
                .controlSize(.small)
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(GalleryTheme.mutedInk)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 26)
    }

    // MARK: - Edit notes

    private var editNotesBody: some View {
        let trimmed = controller.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let canOrganize = !store.needsSession && !trimmed.isEmpty && Organizer.isAvailable

        return VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                if controller.notes.isEmpty {
                    Text("Transcribed text or notes…")
                        .font(.system(size: 13))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .padding(.horizontal, 9)
                        .padding(.top, 8)
                }
                TextEditor(text: $controller.notes)
                    .scrollContentBackground(.hidden)
                    .font(.system(size: 13))
                    .foregroundStyle(GalleryTheme.ink)
                    .padding(4)
            }
            .frame(height: 168)
            .background(GalleryTheme.elevated)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(GalleryTheme.hairline, lineWidth: 1)
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            HairlineDivider()
            HStack(spacing: 10) {
                secondaryButton("Cancel") {
                    controller.dismiss()
                }

                Spacer(minLength: 4)

                Button {
                    controller.startRecordingFlow()
                } label: {
                    Image(systemName: "mic")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(store.needsSession ? GalleryTheme.mutedInk : GalleryTheme.ink)
                        .frame(width: 26, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(store.needsSession)
                .help("Record more")
                .accessibilityLabel("Record more")

                Button {
                    controller.organizeEditedNotes()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(canOrganize ? GalleryTheme.accent : GalleryTheme.mutedInk)
                        .frame(width: 26, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                .disabled(!canOrganize)
                .help(Organizer.isAvailable ? "Organize into tasks (↩)" : "Apple Intelligence is off")
                .accessibilityLabel("Organize into tasks")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    // MARK: - Review

    private var reviewBody: some View {
        let included = controller.drafts.filter(\.include)
        let gate = DraftSendGate(drafts: controller.drafts, canCreateProjects: store.canCreateProjects)
        let allIncluded = !controller.drafts.isEmpty && controller.drafts.allSatisfy(\.include)
        let canSend = gate.canSend && !controller.isSending

        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("\(controller.drafts.count) \(controller.drafts.count == 1 ? "draft" : "drafts")")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(GalleryTheme.mutedInk)
                Spacer(minLength: 4)
                Button(allIncluded ? "Deselect All" : "Select All") {
                    let target = !allIncluded
                    for i in controller.drafts.indices {
                        controller.drafts[i].include = target
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(GalleryTheme.mutedInk)
                .disabled(controller.drafts.isEmpty)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)

            if gate.missingProjectCount > 0 {
                Text(gate.missingProjectCount == 1
                     ? "1 selected task needs a project before logging."
                     : "\(gate.missingProjectCount) selected tasks need a project before logging.")
                    .font(.system(size: 11))
                    .foregroundStyle(GalleryTheme.accentText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
                    .help("Assign a project to every included task before logging")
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
                    ForEach($controller.drafts) { $draft in
                        DraftRow(draft: $draft, projects: store.projects, customFields: store.customFields)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 2)
                .padding(.bottom, 10)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { reviewHeight = $0 }
            }
            .frame(height: min(max(reviewHeight, 50), 300))

            HairlineDivider()
            HStack(spacing: 10) {
                Button {
                    controller.phase = .editNotes
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 9, weight: .bold))
                        Text("Back")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(GalleryTheme.ink)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Edit notes before organizing")

                Spacer(minLength: 4)

                secondaryButton("Cancel") {
                    controller.dismiss()
                }

                Button {
                    controller.sendDrafts()
                } label: {
                    if controller.isSending {
                        ProgressView().controlSize(.small)
                    } else {
                        HStack(spacing: 5) {
                            Text(logButtonTitle(included.count))
                                .font(.system(size: 12, weight: .semibold))
                            shortcutHint("⌘↩")
                        }
                        .foregroundStyle(canSend ? GalleryTheme.accentText : GalleryTheme.mutedInk)
                        .contentShape(Rectangle())
                    }
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canSend)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
    }

    private func logButtonTitle(_ count: Int) -> String {
        count == 1 ? "Log 1 Task" : "Log \(count) Tasks"
    }

    // MARK: - Error

    private func errorBanner(_ message: String) -> some View {
        VStack(spacing: 0) {
            HairlineDivider()
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(GalleryTheme.blockedInk)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
    }

    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(GalleryTheme.mutedInk)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func shortcutHint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(GalleryTheme.mutedInk)
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Private components

private struct RollingWaveform: View {
    let levels: [Float]

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(levels.indices, id: \.self) { index in
                let level = CGFloat(max(0, min(1, levels[index])))
                let recency = levels.count > 1
                    ? Double(index) / Double(levels.count - 1)
                    : 1.0
                Rectangle()
                    .fill(recency > 0.35 && level > 0.03
                          ? GalleryTheme.accent
                          : GalleryTheme.mutedInk.opacity(0.45))
                    .frame(width: 2, height: max(2, level * 44))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 44)
        .animation(.easeOut(duration: 0.08), value: levels)
        .accessibilityLabel("Audio waveform")
    }
}
