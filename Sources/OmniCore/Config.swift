import Foundation

/// ~/Library/Application Support/Omni/config.json, written with the defaults on first run.
/// Keys added later fall back to their defaults, so an older file still loads.
public struct Config: Codable, Sendable {
    public var notesDir: String = NSString(string: "~/Documents/Omni").expandingTildeInPath
    public var marginDb: Float = 10          // a phrase = this much over the room's noise floor
    public var releaseS: Double = 6          // quiet this long ends a phrase
    public var minPhraseS: Double = 1
    public var port: UInt16 = 9030

    enum CodingKeys: String, CodingKey { case notesDir, marginDb, releaseS, minPhraseS, port }

    public init() {}

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        let def = Config()
        notesDir = try c.decodeIfPresent(String.self, forKey: .notesDir) ?? def.notesDir
        marginDb = try c.decodeIfPresent(Float.self, forKey: .marginDb) ?? def.marginDb
        releaseS = try c.decodeIfPresent(Double.self, forKey: .releaseS) ?? def.releaseS
        minPhraseS = try c.decodeIfPresent(Double.self, forKey: .minPhraseS) ?? def.minPhraseS
        port = try c.decodeIfPresent(UInt16.self, forKey: .port) ?? def.port
    }

    public static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Omni/config.json")
    }

    public static func load() -> Config {
        if let d = try? Data(contentsOf: url), let c = try? JSONDecoder().decode(Config.self, from: d) { return c }
        let c = Config()
        c.save()
        return c
    }

    public func save() {
        try? FileManager.default.createDirectory(at: Self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? e.encode(self).write(to: Self.url)
    }
}
