@preconcurrency import AVFAudio
import AVFoundation
import Foundation
import Observation
import Speech

/// Records spoken rambling to a clean 16kHz PCM audio file and transcribes it on-device once stopped.
@MainActor
@Observable
final class SpeechRecorder {
    enum Failure: LocalizedError {
        case micDenied
        case speechUnavailable
        case recorderFailed
        case emptyRecording

        var errorDescription: String? {
            switch self {
            case .micDenied: "Allow Microphone access in System Settings"
            case .speechUnavailable: "On-device speech recognition isn't available"
            case .recorderFailed: "Couldn't start microphone recording"
            case .emptyRecording: "No audio was recorded"
            }
        }
    }

    private(set) var isRecording = false
    private(set) var isTranscribing = false
    private(set) var elapsedSeconds: TimeInterval = 0
    private(set) var audioLevel: Float = 0
    var errorMessage: String?

    private var recorder: AVAudioRecorder?
    private var recordingURL: URL?
    private var meterTimer: Timer?
    private var startedAt: Date?

    private static let localeDefaultsKey = "speechLocaleID"

    static var preferredLocaleID: String {
        get { UserDefaults.standard.string(forKey: localeDefaultsKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: localeDefaultsKey) }
    }

    static func resolveLocale() async -> Locale {
        if !preferredLocaleID.isEmpty {
            let chosen = Locale(identifier: preferredLocaleID)
            if let supported = await SpeechTranscriber.supportedLocale(equivalentTo: chosen) {
                return supported
            }
        }
        // Respect region override (e.g. en_US@rg=inzzzz -> en_IN) before falling back to Locale.current.
        if let lang = Locale.current.language.languageCode?.identifier,
           let region = Locale.current.region?.identifier {
            let regional = Locale(identifier: "\(lang)_\(region)")
            if let supported = await SpeechTranscriber.supportedLocale(equivalentTo: regional) {
                return supported
            }
        }
        return await SpeechTranscriber.supportedLocale(equivalentTo: .current) ?? Locale(identifier: "en_US")
    }

    func start() async -> Bool {
        guard !isRecording, !isTranscribing else { return false }
        errorMessage = nil
        elapsedSeconds = 0
        audioLevel = 0

        guard await ensureMicrophonePermission() else {
            errorMessage = Failure.micDenied.localizedDescription
            return false
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dailylog-voice-\(UUID().uuidString)")
            .appendingPathExtension("wav")

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]

        do {
            let rec = try AVAudioRecorder(url: url, settings: settings)
            rec.isMeteringEnabled = true
            guard rec.prepareToRecord(), rec.record() else {
                throw Failure.recorderFailed
            }
            recorder = rec
            recordingURL = url
            startedAt = .now
            isRecording = true

            meterTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.sampleMeter()
                }
            }
            return true
        } catch {
            try? FileManager.default.removeItem(at: url)
            errorMessage = error.localizedDescription
            return false
        }
    }

    func stopAndTranscribe() async -> String? {
        guard isRecording else { return nil }
        stopRecorder()

        guard let url = recordingURL else {
            errorMessage = Failure.emptyRecording.localizedDescription
            return nil
        }
        defer {
            try? FileManager.default.removeItem(at: url)
            recordingURL = nil
        }

        isTranscribing = true
        defer { isTranscribing = false }

        do {
            guard SpeechTranscriber.isAvailable else { throw Failure.speechUnavailable }
            let locale = await Self.resolveLocale()
            let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
            try await ensureAssetsInstalled(for: transcriber)

            let audioFile = try AVAudioFile(forReading: url)
            guard audioFile.length > 0 else { throw Failure.emptyRecording }

            let analyzer = try await SpeechAnalyzer(
                inputAudioFile: audioFile,
                modules: [transcriber],
                finishAfterFile: true
            )

            var parts: [String] = []
            for try await result in transcriber.results where result.isFinal {
                let piece = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                if !piece.isEmpty { parts.append(piece) }
            }
            withExtendedLifetime(analyzer) {}

            let text = parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {
                errorMessage = "Didn't catch any speech. Try speaking a bit closer to the mic."
                return nil
            }
            return text
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func cancel() {
        stopRecorder()
        if let url = recordingURL {
            try? FileManager.default.removeItem(at: url)
            recordingURL = nil
        }
        isTranscribing = false
        errorMessage = nil
    }

    private func stopRecorder() {
        meterTimer?.invalidate()
        meterTimer = nil
        recorder?.stop()
        recorder = nil
        startedAt = nil
        isRecording = false
        audioLevel = 0
    }

    private func sampleMeter() {
        guard let recorder, recorder.isRecording else { return }
        recorder.updateMeters()
        let db = recorder.averagePower(forChannel: 0) // -160...0
        let normalized = max(0, min(1, (db + 52) / 46))
        audioLevel = normalized
        if let startedAt {
            elapsedSeconds = Date.now.timeIntervalSince(startedAt)
        }
    }

    private func ensureMicrophonePermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    private func ensureAssetsInstalled(for transcriber: SpeechTranscriber) async throws {
        let status = await AssetInventory.status(forModules: [transcriber])
        switch status {
        case .installed:
            return
        case .supported, .downloading:
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try await request.downloadAndInstall()
            }
        case .unsupported:
            throw Failure.speechUnavailable
        @unknown default:
            throw Failure.speechUnavailable
        }
    }
}
