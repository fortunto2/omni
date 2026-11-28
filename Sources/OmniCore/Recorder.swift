import AVFoundation
import Foundation

/// What the recorder is doing, as the app, the HTTP server and the MCP tools see it.
public struct Status: Codable, Equatable, Sendable {
    public var device: String?
    public var connected = false
    public var battery: Int?
    public var codec: Int?
    public var armed = true
    public var recording = false
    public var phraseS: Double = 0
    public var levelDb: Float = -120
    public var floorDb: Float = -60
    public var lostPackets = 0
    public var history: [Float] = []        // the last ~10 s of 100 ms peaks, 0..1, oldest first
    public var lastNote: String?
    public var lastText: String?            // the newest transcript, and which note it belongs to
    public var lastTextNote: String?
    public var transcribing = 0             // notes waiting for text
    public var notesDir = ""
    public var error: String?
    public init() {}
}

/// The room's noise floor, followed in RMS dB per 100 ms block. Pure, testable.
/// The first second only measures; then the floor falls fast to a quieter room and rises ~1 dB/s, so speech
/// (seconds long, 10+ dB over) does not lift it while a fridge switching on does, within a few seconds.
public struct NoiseFloor: Sendable {
    public private(set) var db: Float = -60
    public private(set) var blocks = 0
    public var ready: Bool { blocks > 10 }

    public init() {}

    public mutating func feed(_ rmsDb: Float) {
        blocks += 1
        if blocks <= 10 {
            db = blocks == 1 ? rmsDb : min(db, rmsDb)
        } else if rmsDb < db {
            db += (rmsDb - db) * 0.3
        } else {
            db += min(0.1, rmsDb - db)
        }
    }

    public mutating func reset() { self = NoiseFloor() }
}

/// Always on: the wearable's audio comes in, phrases over the room floor become notes. Everything mutable lives on `q`
/// (CoreBluetooth calls back there too).
public final class Recorder: @unchecked Sendable {
    public private(set) var config: Config
    private let q = DispatchQueue(label: "omni.recorder")
    private var status = Status()
    private let lock = NSLock()
    private var shared = Status()
    private var link: OmiLink?
    private var gate: Gate
    private var floor = NoiseFloor()
    private let blockLen = 1600                       // 100 ms at 16 kHz
    private var acc: [Float] = []
    private var preroll: [[Float]] = []
    private var file: AVAudioFile?
    private var stem = ""
    private var startDate = Date()
    private var peaks: [Float] = []
    private var peak: Float = 0
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    private var blocks = 0
    private var transcriber: Transcriber?

    public var onChange: (@Sendable (Status) -> Void)?

    public init(config: Config = .load()) {
        self.config = config
        gate = Gate(thresholdDb: 0, releaseS: config.releaseS, minTakeS: config.minPhraseS)
        status.notesDir = config.notesDir
        shared = status
    }

    public var notesURL: URL { URL(fileURLWithPath: config.notesDir) }

    public func start() {
        try? FileManager.default.createDirectory(at: notesURL, withIntermediateDirectories: true)
        q.async {
            let l = OmiLink(queue: self.q)
            l.onPCM = { [weak self] pcm in self?.feed(pcm) }
            l.onState = { [weak self] name, on in
                guard let self else { return }
                self.status.device = name
                self.status.connected = on
                if !on { self.end(self.gate.force()) }
                self.floor.reset()
                self.publish()
            }
            l.onBattery = { [weak self] b in self?.status.battery = b; self?.publish() }
            l.onCodec = { [weak self] c in
                self?.status.codec = c
                self?.status.error = c == OmiLink.opus16k ? nil : "codec \(c): only Opus 16 kHz (20) is decoded"
                self?.publish()
            }
            l.onLost = { [weak self] n in self?.status.lostPackets += n }
            self.link = l
        }
        if config.transcribe { startTranscriber() }
    }

    private func startTranscriber() {
        let t = Transcriber(dir: notesURL, language: config.language, allowDownload: config.allowModelDownload)
        transcriber = t
        let dir = notesURL
        Task {
            await t.setHandlers(done: { [weak self] stem, text, err in
                self?.q.async {
                    guard let self else { return }
                    if let text {
                        self.status.lastText = text
                        self.status.lastTextNote = stem
                    }
                    if let err { self.status.error = err }
                    self.publish()
                }
            }, queue: { [weak self] n in
                self?.q.async { self?.status.transcribing = n; self?.publish() }
            })
            await t.enqueue(Transcriber.backlog(in: dir))
        }
    }

    /// Never waits on the recorder: the HTTP server answers while it is busy or a system dialog is up.
    public func snapshot() -> Status {
        lock.lock()
        defer { lock.unlock() }
        return shared
    }

    public func notes() -> [Note] { Note.list(in: notesURL) }

    public func setArmed(_ on: Bool) {
        q.async {
            self.status.armed = on
            if !on { self.end(self.gate.force()) }
            self.publish()
        }
    }

    public func record() { q.async { self.begin(self.gate.begin()); self.publish() } }
    public func stop() { q.async { self.end(self.gate.force()); self.publish() } }

    public func setMargin(_ db: Float) {
        q.async {
            self.config.marginDb = db
            self.config.save()
            self.publish()
        }
    }

    public func delete(_ stem: String) {
        for ext in ["wav", "json", "txt"] {
            try? FileManager.default.removeItem(at: notesURL.appendingPathComponent(stem).appendingPathExtension(ext))
        }
    }

    // MARK: - on q

    private func feed(_ pcm: [Float]) {
        acc += pcm
        while acc.count >= blockLen {
            process(Array(acc.prefix(blockLen)))
            acc.removeFirst(blockLen)
        }
    }

    private func process(_ b: [Float]) {
        var sum: Float = 0
        var pk: Float = 0
        for x in b {
            sum += x * x
            pk = max(pk, abs(x))
        }
        let rmsDb = 10 * log10(max(sum / Float(b.count), 1e-12))
        floor.feed(rmsDb)
        status.levelDb = rmsDb
        status.floorDb = floor.db
        status.history.append(min(1, pk))
        if status.history.count > 100 { status.history.removeFirst(status.history.count - 100) }
        preroll.append(b)
        if preroll.count > 15 { preroll.removeFirst() }

        if floor.ready, status.armed || gate.recording {
            let over = status.armed ? rmsDb - (floor.db + config.marginDb) : -200
            let ev = gate.feed(peakDb: over, noteOn: false, held: false, dt: 0.1)
            if ev == .start { begin(ev) } else if file != nil { write(b) }
            end(ev)
        } else if file != nil {
            write(b)
        }
        status.recording = gate.recording
        status.phraseS = gate.recording ? gate.takeS : 0
        blocks += 1
        if blocks % 2 == 0 || status.recording != shared.recording { publish() }
    }

    private func begin(_ ev: Gate.Event?) {
        guard ev == .start else { return }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        startDate = Date().addingTimeInterval(-Double(preroll.count) * 0.1)
        stem = f.string(from: startDate)
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000,
                                       AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
                                       AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
        do {
            file = try AVAudioFile(forWriting: notesURL.appendingPathComponent(stem + ".wav"), settings: settings,
                                   commonFormat: .pcmFormatFloat32, interleaved: false)
        } catch {
            status.error = "write: \(error.localizedDescription)"
            return
        }
        peaks = []
        peak = 0
        for b in preroll { write(b) }
    }

    private func write(_ b: [Float]) {
        guard let file, let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(b.count)) else { return }
        buf.frameLength = AVAudioFrameCount(b.count)
        b.withUnsafeBufferPointer { buf.floatChannelData![0].update(from: $0.baseAddress!, count: b.count) }
        do { try file.write(from: buf) } catch { status.error = "write: \(error.localizedDescription)" }
        let pk = b.reduce(Float(0)) { max($0, abs($1)) }
        peak = max(peak, pk)
        peaks.append(pk)
    }

    private func end(_ ev: Gate.Event?) {
        guard case let .stop(keep)? = ev, let f = file else { return }
        let dur = Double(f.length) / 16000
        file = nil
        guard keep else {
            try? FileManager.default.removeItem(at: notesURL.appendingPathComponent(stem + ".wav"))
            return
        }
        let note = Note(stem: stem, start: startDate, durationS: (dur * 100).rounded() / 100,
                        peakDb: (20 * log10(max(peak, 1e-6)) * 10).rounded() / 10,
                        device: status.device ?? "Omi", peaks: Note.thumbnail(peaks))
        try? Note.encoder.encode(note).write(to: notesURL.appendingPathComponent(stem + ".json"))
        status.lastNote = stem
        if let t = transcriber { let s = stem; Task { await t.enqueue([s]) } }
    }

    private func publish() {
        lock.lock()
        shared = status
        lock.unlock()
        onChange?(status)
    }
}
