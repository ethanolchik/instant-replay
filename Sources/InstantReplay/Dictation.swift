import AVFoundation
import Observation
import Speech

/// Turns speech into text on this Mac. Nothing is recorded to disk or sent anywhere.
@MainActor @Observable
final class Dictation {
    struct Failure: LocalizedError {
        var errorDescription: String?
    }

    private final class Session {
        var microphone: Microphone?
        var analyzer: SpeechAnalyzer?
        var task: Task<Void, Never>?
    }

    private var session: Session?
    private(set) var isListening = false
    /// True from the click until the last words are in.
    var isOn: Bool { session != nil }

    /// Calls `onText` with `existing` plus everything heard so far, each time that changes.
    func start(after existing: String, onText: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
        guard session == nil else { return }
        let session = Session()
        self.session = session
        let prefix = existing.isEmpty || existing.last?.isWhitespace == true ? existing : existing + " "
        session.task = Task {
            do {
                try await listen(session) { onText(prefix + $0) }
            } catch {
                if !Task.isCancelled { onError(error.localizedDescription) }
            }
            session.microphone?.stop()
            if self.session === session { end() }
        }
    }

    /// Stops listening, but keeps the words still being worked out.
    func stop() {
        guard let session else { return }
        guard isListening, let analyzer = session.analyzer else { return cancel() }
        isListening = false
        session.microphone?.stop()
        Task { try? await analyzer.finalizeAndFinishThroughEndOfInput() }
    }

    /// Stops at once, so nothing more is written.
    func cancel() {
        guard let session else { return }
        session.microphone?.stop()
        session.task?.cancel()
        if let analyzer = session.analyzer { Task { await analyzer.cancelAndFinishNow() } }
        end()
    }

    private func end() {
        session = nil
        isListening = false
    }

    private func listen(_ session: Session, onText: (String) -> Void) async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            throw Failure(errorDescription: "To dictate, allow Instant Replay in System Settings > Privacy & Security > Microphone.")
        }
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: .current) else {
            throw Failure(errorDescription: "Dictation isn't available in your Mac's language yet.")
        }
        let transcriber = DictationTranscriber(locale: locale, preset: .progressiveShortDictation)
        // The first use of a language may need a download from Apple.
        if let download = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await download.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw Failure(errorDescription: "Dictation isn't available on this Mac.")
        }
        try Task.checkCancellation()

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let microphone = try Microphone(format: format)
        session.analyzer = analyzer
        session.microphone = microphone
        try await analyzer.start(inputSequence: microphone.input)
        try Task.checkCancellation()
        isListening = true

        var settled = ""
        for try await result in transcriber.results {
            try Task.checkCancellation()
            let text = String(result.text.characters)
            if result.isFinal { settled += text }
            onText((result.isFinal ? settled : settled + text).trimmingCharacters(in: .whitespaces))
        }
    }
}

/// The default microphone's audio, converted to the format the recogniser wants.
private final class Microphone: @unchecked Sendable {
    let input: AsyncStream<AnalyzerInput>
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private let engine = AVAudioEngine()

    init(format: AVAudioFormat) throws {
        (input, continuation) = AsyncStream.makeStream()
        let natural = engine.inputNode.outputFormat(forBus: 0)
        guard natural.sampleRate > 0, natural.channelCount > 0, let converter = AVAudioConverter(from: natural, to: format) else {
            throw Dictation.Failure(errorDescription: "No microphone was found.")
        }
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: natural) { [continuation] buffer, _ in
            if let converted = Self.convert(buffer, with: converter) { continuation.yield(AnalyzerInput(buffer: converted)) }
        }
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        continuation.finish()
    }

    static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter) -> AVAudioPCMBuffer? {
        let ratio = converter.outputFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
        guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity) else { return nil }
        var isUsed = false
        let status = converter.convert(to: output, error: nil) { _, status in
            status.pointee = isUsed ? .noDataNow : .haveData
            defer { isUsed = true }
            return isUsed ? nil : buffer
        }
        return status == .error || output.frameLength == 0 ? nil : output
    }
}
