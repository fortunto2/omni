import Foundation

/// Decides when an idea starts and ends, from the audio level and the MIDI played. Pure: no clocks, no I/O.
/// A take starts on sound over the threshold or on a note, and ends after `releaseS` of silence with no note held.
public struct Gate: Sendable {
    public enum Event: Equatable, Sendable { case start, stop(keep: Bool) }

    public var thresholdDb: Float = -50
    public var releaseS: Double = 4
    public var minTakeS: Double = 1.5     // shorter than this (after release is cut) = a bump, not an idea
    public private(set) var recording = false
    public private(set) var takeS: Double = 0
    private var silentS: Double = 0
    private var soundS: Double = 0       // sound actually heard in the take, release excluded
    private var hush = false             // after a manual stop: wait for silence before catching again
    private var hushS: Double = 0

    public init(thresholdDb: Float = -50, releaseS: Double = 4, minTakeS: Double = 1.5) {
        self.thresholdDb = thresholdDb
        self.releaseS = releaseS
        self.minTakeS = minTakeS
    }

    /// One block: its peak in dBFS, whether a note-on came in it, whether any note is still held, its length.
    public mutating func feed(peakDb: Float, noteOn: Bool, held: Bool, dt: Double) -> Event? {
        let active = peakDb >= thresholdDb || noteOn
        if !recording {
            if hush {
                hushS = active || held ? 0 : hushS + dt
                if hushS < 0.5 { return nil }
                hush = false
            }
            guard active else { return nil }
            recording = true
            takeS = dt
            silentS = 0
            soundS = dt
            return .start
        }
        takeS += dt
        if active || held {
            silentS = 0
            soundS = takeS
            return nil
        }
        silentS += dt
        guard silentS >= releaseS else { return nil }
        recording = false
        return .stop(keep: soundS >= minTakeS)
    }

    /// Ends a take now (manual stop, device gone).
    public mutating func force() -> Event? {
        guard recording else { return nil }
        recording = false
        hush = true
        hushS = 0
        return .stop(keep: true)
    }

    /// Starts a take now (manual record).
    public mutating func begin() -> Event? {
        guard !recording else { return nil }
        hush = false
        recording = true
        takeS = 0
        silentS = 0
        soundS = minTakeS
        return .start
    }
}
