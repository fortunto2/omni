@testable import OmniCore
import XCTest

final class OmiPacketizerTests: XCTestCase {
    func testFramesCompleteWhenTheNextStarts() {
        var p = OmiPacketizer()
        XCTAssertNil(p.push([0, 0, 0, 1, 2]))
        XCTAssertNil(p.push([1, 0, 1, 3]))                       // fragment of the same frame
        XCTAssertEqual(p.push([2, 0, 0, 9]), [1, 2, 3])
        XCTAssertEqual(p.flush(), [9])
        XCTAssertEqual(p.lost, 0)
    }

    func testCountsLostPacketsAcrossTheWrap() {
        var p = OmiPacketizer()
        _ = p.push([0xFE, 0xFF, 0, 1])
        _ = p.push([0x01, 0x00, 0, 2])                          // 65534 -> 1: 65535 and 0 lost
        XCTAssertEqual(p.lost, 2)
    }
}

final class NoiseFloorTests: XCTestCase {
    func testSpeechDoesNotLiftTheFloor() {
        var f = NoiseFloor()
        for _ in 0..<20 { f.feed(-55) }
        XCTAssertEqual(f.db, -55, accuracy: 0.5)
        for _ in 0..<30 { f.feed(-30) }                          // 3 s of speech
        XCTAssertLessThan(f.db, -51)
        for _ in 0..<5 { f.feed(-60) }                           // a quieter room is followed fast
        XCTAssertLessThan(f.db, -58)
    }
}

final class NoteSearchTests: XCTestCase {
    func testEveryWordMustOccurIgnoringCase() {
        var n = Note(stem: "a", start: Date(), durationS: 1, peakDb: -6, device: "Friend", peaks: [])
        XCTAssertTrue(n.matches(""))
        XCTAssertFalse(n.matches("milk"))                      // no transcript yet
        n.text = "Купить молоко и хлеб"
        XCTAssertTrue(n.matches("молоко купить"))
        XCTAssertFalse(n.matches("молоко сыр"))
    }
}
