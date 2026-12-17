import SwiftUI

struct OrganizeView: View {
    @Environment(AppStore.self) private var store
    let close: () -> Void

    @State private var notes = ""
    @State private var importedLines: [String] = []
    @State private var drafts: [Draft] = []
    @State private var reviewing = false
    @State private var working = false
    @State private var height: CGFloat = 0
    @State private var recorder = SpeechRecorder()

    var body: some View {
        VStack(spacing: 0) {
            if reviewing {
                review
            } else if working {
                organizingState
            } else {
                input
            }
        }
        .background(GalleryTheme.canvas)
        .onDisappear {
            recorder.cancel()
        }
    }

    // MARK: Input

    private var input: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                ZStack(alignment: .topLeading) {
                    if notes.isEmpty {
                        Text(recorder.isRecording ? "Listening…" : "Notes or record voice…")
                            .font(.system(size: 13))
                            .foregroundStyle(GalleryTheme.mutedInk)
                            .padding(.horizontal, 9)
                            .padding(.top, 8)
                    }
                    TextEditor(text: $notes)
                        .scrollContentBackground(.hidden)
                        .font(.system(size: 13))
                        .foregroundStyle(GalleryTheme.ink)
                        .padding(4)
                }
                .frame(height: 170)
                .background(GalleryTheme.elevated)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(GalleryTheme.hairline, lineWidth: 1)
                )

                if recorder.isRecording {
                    recordingStrip
                } else if recorder.isTranscribing {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Transcribing…")
                            .font(.system(size: 11))
                            .foregroundStyle(GalleryTheme.mutedInk)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 2)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)

            HairlineDivider()
            inputActions
        }
    }

    private var recordingStrip: some View {
        HStack(spacing: 8) {
            AudioMeterBar(level: recorder.audioLevel)
            Text(formatDuration(recorder.elapsedSeconds))
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(GalleryTheme.mutedInk)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 2)
        .help("Recording audio — click the mic to stop")
    }

    private var inputActions: some View {
        let canImport = !(recorder.isRecording || recorder.isTranscribing)
        let canToggleMic = !(recorder.isTranscribing || working)
        let canOrganize = !(
            (!recorder.isRecording && notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) ||
            recorder.isTranscribing ||
            working ||
            !Organizer.isAvailable
        )

        return HStack(spacing: 10) {
            Button {
                recorder.cancel()
                close()
            } label: {
                Text("Cancel")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(GalleryTheme.mutedInk)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            Button(action: importNote) {
                Text("Import Notes")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(canImport ? GalleryTheme.mutedInk : GalleryTheme.mutedInk.opacity(0.45))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canImport)
            .help("Import unsent lines from Apple Notes")

            Button(action: toggleRecording) {
                if recorder.isTranscribing {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: recorder.isRecording ? "mic.fill" : "mic")
                        .font(.system(size: 13, weight: recorder.isRecording ? .semibold : .medium))
                        .foregroundStyle(
                            recorder.isRecording
                            ? GalleryTheme.accent
                            : (canToggleMic ? GalleryTheme.ink : GalleryTheme.mutedInk)
                        )
                        .frame(width: 26, height: 24)
                        .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            .disabled(!canToggleMic)
            .help(recorder.isRecording ? "Stop and transcribe" : "Record voice note")
            .accessibilityLabel(recorder.isRecording ? "Stop recording" : "Record voice note")

            Button(action: organize) {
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

    private var organizingState: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                ProgressView().controlSize(.small)
                Text("Extracting tasks…")
                    .font(.system(size: 12))
                    .foregroundStyle(GalleryTheme.mutedInk)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 26)
            .padding(.horizontal, 16)

            HairlineDivider()
            HStack {
                Spacer()
                Button {
                    recorder.cancel()
                    close()
                } label: {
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

    // MARK: Review

    private var review: some View {
        let gate = DraftSendGate(drafts: drafts, canCreateProjects: store.canCreateProjects)
        let allIncluded = !drafts.isEmpty && drafts.allSatisfy(\.include)
        let canSend = gate.canSend && !working

        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("\(drafts.count) \(drafts.count == 1 ? "draft" : "drafts")")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(GalleryTheme.mutedInk)
                Spacer(minLength: 4)
                Button(allIncluded ? "Deselect All" : "Select All") {
                    let target = !allIncluded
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
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .frame(height: min(max(height, 40), 400))

            HairlineDivider()
            HStack(spacing: 10) {
                Button {
                    reviewing = false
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
                .help("Back to notes")

                Spacer(minLength: 4)

                Button(action: send) {
                    if working {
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

    private var included: [Draft] { drafts.filter(\.include) }

    // MARK: Actions

    private func importNote() {
        do {
            let result = try NotesImporter.unsentLines(noteNamed: store.noteName)
            importedLines = result.lines
            notes = notes.isEmpty ? result.text : notes + "\n" + result.text
            store.errorMessage = result.lines.isEmpty ? "Nothing new in the note" : nil
        } catch {
            store.errorMessage = error.localizedDescription
        }
    }

    private func toggleRecording() {
        if recorder.isRecording {
            Task { await finishRecording() }
        } else {
            store.errorMessage = nil
            Task {
                if !(await recorder.start()), let err = recorder.errorMessage {
                    store.errorMessage = err
                }
            }
        }
    }

    @discardableResult
    private func finishRecording() async -> Bool {
        guard let transcript = await recorder.stopAndTranscribe() else {
            if let err = recorder.errorMessage { store.errorMessage = err }
            return false
        }
        notes = notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? transcript
            : "\(notes.trimmingCharacters(in: .whitespacesAndNewlines))\n\(transcript)"
        store.errorMessage = nil
        return true
    }

    private func organize() {
        working = true
        Task {
            defer { working = false }
            if recorder.isRecording {
                _ = await finishRecording()
            }
            guard !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                if store.errorMessage == nil { store.errorMessage = "Nothing to organize" }
                return
            }
            do {
                drafts = try await Organizer.organize(notes, projects: store.projects, defaultStatus: store.defaultStatus, customFields: store.customFields)
                reviewing = !drafts.isEmpty
                store.errorMessage = drafts.isEmpty ? "No tasks found" : nil
            } catch {
                store.errorMessage = error.localizedDescription
            }
        }
    }

    private func send() {
        guard DraftSendGate(drafts: drafts, canCreateProjects: store.canCreateProjects).canSend else { return }
        working = true
        // Only lines still present in the text count as sent.
        let lines = importedLines.filter { notes.contains($0) }
        Task {
            defer { working = false }
            if await store.send(drafts) {
                NotesImporter.markSent(lines)
                close()
            }
        }
    }

    private func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
