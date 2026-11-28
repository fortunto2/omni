import FluidAudio
import Foundation

/// Local speech-to-text for finished notes: Parakeet TDT v3 (FluidAudio, Apple Neural Engine), loaded once from
/// the shared model shelf (`~/Library/Application Support/FluidAudio/Models`, the one Voxlog and SuperVox use).
/// Nothing downloads unless `Config.allowModelDownload` is on. Writes `<stem>.txt` and `text` into `<stem>.json`.
public actor Transcriber {
    private let dir: URL
    private let language: Language?
    private let allowDownload: Bool
    private var manager: AsrManager?
    private var queue: [String] = []
    private var running = false
    private var onDone: (@Sendable (String, String?, String?) -> Void)?
    private var onQueue: (@Sendable (Int) -> Void)?

    public init(dir: URL, language: String?, allowDownload: Bool) {
        self.dir = dir
        self.language = language.flatMap { Language(rawValue: $0) }
        self.allowDownload = allowDownload
    }

    /// `done(stem, text, error)` after each note; `queue(n)` whenever the number waiting changes.
    public func setHandlers(done: @escaping @Sendable (String, String?, String?) -> Void,
                            queue: @escaping @Sendable (Int) -> Void) {
        onDone = done
        onQueue = queue
    }

    public static var modelDirectory: URL { AsrModels.defaultCacheDirectory(for: .v3) }

    public func enqueue(_ stems: [String]) {
        for s in stems where !queue.contains(s) { queue.append(s) }
        onQueue?(queue.count)
        guard !running, !queue.isEmpty else { return }
        running = true
        Task { await drain() }
    }

    /// Notes recorded while the transcriber was off (no `text`, no `.txt`), oldest first.
    public static func backlog(in dir: URL) -> [String] {
        Note.list(in: dir).filter { $0.text == nil }.reversed().map(\.stem)
            .filter { !FileManager.default.fileExists(atPath: dir.appendingPathComponent($0 + ".txt").path) }
    }

    private func drain() async {
        while !queue.isEmpty {
            let stem = queue.removeFirst()
            do {
                let text = try await transcribe(stem)
                onDone?(stem, text, nil)
            } catch {
                onDone?(stem, nil, "transcribe: \(error.localizedDescription)")
            }
            onQueue?(queue.count)
        }
        running = false
    }

    /// Any audio file -> text, without touching the notes folder.
    public func text(of url: URL) async throws -> String {
        let m = try await loaded()
        var state = TdtDecoderState.make(decoderLayers: AsrModelVersion.v3.decoderLayers)
        return try await m.transcribe(url, decoderState: &state, language: language).text
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func transcribe(_ stem: String) async throws -> String? {
        let wav = dir.appendingPathComponent(stem + ".wav")
        let json = dir.appendingPathComponent(stem + ".json")
        guard FileManager.default.fileExists(atPath: wav.path) else { return nil }   // deleted meanwhile
        let m = try await loaded()
        var state = TdtDecoderState.make(decoderLayers: AsrModelVersion.v3.decoderLayers)
        let r = try await m.transcribe(wav, decoderState: &state, language: language)
        let text = r.text.trimmingCharacters(in: .whitespacesAndNewlines)
        try text.write(to: dir.appendingPathComponent(stem + ".txt"), atomically: true, encoding: .utf8)
        if var note = try? Note.decoder.decode(Note.self, from: Data(contentsOf: json)) {
            note.text = text
            try Note.encoder.encode(note).write(to: json, options: .atomic)
        }
        return text
    }

    private func loaded() async throws -> AsrManager {
        if let manager { return manager }
        ModelHub.offlineMode = !allowDownload
        let models = allowDownload
            ? try await AsrModels.downloadAndLoad(to: Self.modelDirectory, version: .v3)
            : try await AsrModels.load(from: Self.modelDirectory, version: .v3)
        let m = AsrManager(config: .default)
        try await m.loadModels(models)
        manager = m
        return m
    }
}
