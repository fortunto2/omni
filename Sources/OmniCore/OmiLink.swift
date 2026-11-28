import AVFoundation
import CoreBluetooth
import Foundation

/// Reassembles Omi audio notifications into codec frames. Pure: no Bluetooth, testable.
/// Each notification = uint16 LE packet counter, sub-index (0 = a new frame starts), then the frame's bytes.
/// A frame is complete when the next one starts (a big frame arrives in fragments with sub-index 1, 2, ...).
public struct OmiPacketizer: Sendable {
    private var pending: [UInt8] = []
    private var lastIndex = -1
    public private(set) var lost = 0

    public init() {}

    /// Returns the frame the packet completed, if it completed one.
    public mutating func push(_ b: [UInt8]) -> [UInt8]? {
        guard b.count > 3 else { return nil }
        let index = Int(b[0]) | Int(b[1]) << 8
        if lastIndex >= 0 {
            let gap = (index - lastIndex + 65536) % 65536
            if gap > 1 { lost += gap - 1 }
        }
        lastIndex = index
        if b[2] == 0 {
            let done = pending.isEmpty ? nil : pending
            pending = Array(b[3...])
            return done
        }
        pending += b[3...]
        return nil
    }

    /// The frame still being assembled (on disconnect).
    public mutating func flush() -> [UInt8]? {
        defer { pending = []; lastIndex = -1 }
        return pending.isEmpty ? nil : pending
    }
}

/// An Omi-firmware wearable (Seeed XIAO nRF52840 Sense; advertises as `Friend` or `Omi`) over BLE: its microphone
/// as Opus 16 kHz, 10 ms frames, decoded to Float32. Found by its audio service, reconnected whenever it is back in range.
final class OmiLink: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let service = CBUUID(string: "19B10000-E8F2-537E-4F6C-D104768A1214")
    static let audio = CBUUID(string: "19B10001-E8F2-537E-4F6C-D104768A1214")
    static let codec = CBUUID(string: "19B10002-E8F2-537E-4F6C-D104768A1214")
    static let batteryService = CBUUID(string: "180F")
    static let battery = CBUUID(string: "2A19")
    static let opus16k = 20

    private let q: DispatchQueue
    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var packets = OmiPacketizer()
    private let decoder = OpusDecoder()

    var onPCM: (([Float]) -> Void)?           // 160 samples at 16 kHz per call
    var onState: ((String?, Bool) -> Void)?
    var onBattery: ((Int) -> Void)?
    var onCodec: ((Int) -> Void)?
    var onLost: ((Int) -> Void)?

    init(queue: DispatchQueue) {
        q = queue
        super.init()
        central = CBCentralManager(delegate: self, queue: queue)
    }

    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        if c.state == .poweredOn { scan() }
    }

    private func scan() {
        if let known = central.retrieveConnectedPeripherals(withServices: [Self.service]).first {
            connect(known)
        } else {
            central.scanForPeripherals(withServices: [Self.service])
        }
    }

    private func connect(_ p: CBPeripheral) {
        central.stopScan()
        peripheral = p
        p.delegate = self
        central.connect(p)
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        connect(p)
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        _ = packets.flush()
        onState?(p.name, true)
        p.discoverServices([Self.service, Self.batteryService])
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        if let f = packets.flush(), let pcm = decoder.decode(f) { onPCM?(pcm) }
        onState?(p.name, false)
        c.connect(p)                  // a pending connect completes whenever it is back in range, no timeout
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        onState?(p.name, false)
        q.asyncAfter(deadline: .now() + 2) { self.scan() }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        for s in p.services ?? [] { p.discoverCharacteristics(nil, for: s) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for ch in s.characteristics ?? [] {
            switch ch.uuid {
            case Self.codec: p.readValue(for: ch)
            case Self.audio: p.setNotifyValue(true, for: ch)
            case Self.battery:
                p.readValue(for: ch)
                p.setNotifyValue(true, for: ch)
            default: break
            }
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard let v = ch.value, !v.isEmpty else { return }
        switch ch.uuid {
        case Self.codec: onCodec?(Int(v[v.startIndex]))
        case Self.battery: onBattery?(Int(v[v.startIndex]))
        case Self.audio:
            let before = packets.lost
            if let f = packets.push([UInt8](v)), let pcm = decoder.decode(f) { onPCM?(pcm) }
            if packets.lost > before { onLost?(packets.lost - before) }
        default: break
        }
    }
}

/// Opus 16 kHz mono -> Float32, with macOS's own decoder (AudioToolbox has Opus).
final class OpusDecoder {
    private let input: AVAudioFormat
    private let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    private let converter: AVAudioConverter

    init() {
        var asbd = AudioStreamBasicDescription(mSampleRate: 16000, mFormatID: kAudioFormatOpus, mFormatFlags: 0,
                                               mBytesPerPacket: 0, mFramesPerPacket: 160, mBytesPerFrame: 0,
                                               mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
        input = AVAudioFormat(streamDescription: &asbd)!
        converter = AVAudioConverter(from: input, to: output)!
    }

    func decode(_ frame: [UInt8]) -> [Float]? {
        guard !frame.isEmpty else { return nil }
        let cb = AVAudioCompressedBuffer(format: input, packetCapacity: 1, maximumPacketSize: frame.count)
        frame.withUnsafeBytes { cb.data.copyMemory(from: $0.baseAddress!, byteCount: frame.count) }
        cb.byteLength = UInt32(frame.count)
        cb.packetCount = 1
        cb.packetDescriptions?.pointee = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0,
                                                                      mDataByteSize: UInt32(frame.count))
        guard let out = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: 960) else { return nil }
        var given = false
        var err: NSError?
        let st = converter.convert(to: out, error: &err) { _, s in
            if given { s.pointee = .noDataNow; return nil }
            given = true
            s.pointee = .haveData
            return cb
        }
        guard st != .error, let ch = out.floatChannelData else { return nil }
        return Array(UnsafeBufferPointer(start: ch[0], count: Int(out.frameLength)))
    }
}
