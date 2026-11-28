import Foundation

/// One caught phrase: `<stem>.wav` (16 kHz mono, 16-bit) and `<stem>.json` (this). A transcript, when one is made,
/// goes to `<stem>.txt` and into `text`.
public struct Note: Codable, Identifiable, Equatable, Sendable {
    public var id: String { stem }
    public var stem: String
    public var start: Date
    public var durationS: Double
    public var peakDb: Float
    public var device: String
    public var peaks: [Float]               // 0..1, a waveform thumbnail (~120 points)
    public var text: String?

    public init(stem: String, start: Date, durationS: Double, peakDb: Float, device: String, peaks: [Float],
                text: String? = nil) {
        self.stem = stem
        self.start = start
        self.durationS = durationS
        self.peakDb = peakDb
        self.device = device
        self.peaks = peaks
        self.text = text
    }

    public func wav(in dir: URL) -> URL { dir.appendingPathComponent(stem + ".wav") }
    public func json(in dir: URL) -> URL { dir.appendingPathComponent(stem + ".json") }

    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.keyEncodingStrategy = .convertToSnakeCase
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    /// Every note in the folder, newest first.
    public static func list(in dir: URL) -> [Note] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(Note.self, from: Data(contentsOf: $0)) }
            .sorted { $0.start > $1.start }
    }

    /// Every word of `query` occurs in the transcript (case- and diacritic-insensitive). An empty query matches all.
    public func matches(_ query: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        guard let text else { return false }
        return words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// `n` peak values from blocks of samples (or of block peaks), normalised to the loudest.
    public static func thumbnail(_ samples: [Float], points n: Int = 120) -> [Float] {
        guard !samples.isEmpty, n > 0 else { return [] }
        let per = max(1, samples.count / n)
        var out: [Float] = []
        var i = 0
        while i < samples.count && out.count < n {
            let end = min(samples.count, i + per)
            var m: Float = 0
            for j in i..<end { m = max(m, abs(samples[j])) }
            out.append(m)
            i = end
        }
        let top = max(out.max() ?? 1, 1e-6)
        return out.map { ($0 / top * 1000).rounded() / 1000 }
    }
}
