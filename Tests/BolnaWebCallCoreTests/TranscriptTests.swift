import XCTest
@testable import BolnaWebCallCore

final class TranscriptTests: XCTestCase {
    func change(_ seq: Int, _ id: Int, _ role: TranscriptRole, _ text: String? = nil,
                interrupted: Bool = false, removed: Bool = false, interim: Bool = false) -> TranscriptEvent {
        TranscriptEvent(seq: seq, id: id, role: role, text: text, interrupted: interrupted, removed: removed,
                        interim: interim, ts: 1_796_799_000_123)
    }

    func testReadsATranscriptEventFromAnInfoBody() throws {
        let body = #"{"type":"transcript","seq":3,"id":2,"role":"assistant","text":"Sure.","interrupted":true,"ts":1796799000123}"#
        let event = try XCTUnwrap(TranscriptEvent(contentType: "application/json", body: body))
        XCTAssertEqual(event, change(3, 2, .assistant, "Sure.", interrupted: true))
    }

    func testIgnoresAnInfoThatIsNotATranscriptEvent() {
        let line = #"{"type":"transcript","seq":1,"id":1,"role":"user","text":"Hi"}"#
        XCTAssertNil(TranscriptEvent(contentType: "text/plain", body: line))
        XCTAssertNil(TranscriptEvent(contentType: "application/json", body: "{not json"))
        XCTAssertNil(TranscriptEvent(contentType: "application/json", body: #"{"type":"agent_speaking","seq":1,"id":1}"#))
        XCTAssertNil(TranscriptEvent(contentType: "application/json", body: #"{"type":"transcript","seq":1,"role":"user"}"#))
        XCTAssertNil(TranscriptEvent(contentType: "application/json", body: #"{"type":"transcript","seq":1,"id":1,"role":"system"}"#))
    }

    func testAnEventForAKnownLineReplacesItAndARemovedOneDropsIt() {
        var transcript = Transcript()
        transcript.apply(change(1, 1, .user, "I want to"))
        transcript.apply(change(2, 2, .assistant, "Sure. Can you tell me the order number? It's in the email."))

        transcript.apply(change(3, 2, .assistant, "Sure. Can you tell me the order number?", interrupted: true))
        transcript.apply(change(4, 1, .user, removed: true))

        XCTAssertEqual(transcript.lines, [
            TranscriptLine(id: 2, role: .assistant, text: "Sure. Can you tell me the order number?", interrupted: true, interim: false),
        ])
    }

    func testAnUpdateOlderThanTheOneHeldForThatLineIsIgnored() {
        var transcript = Transcript()
        XCTAssertTrue(transcript.apply(change(5, 2, .assistant, "Sure. Can you tell me the order number?")))

        XCTAssertFalse(transcript.apply(change(4, 2, .assistant, "Sure. Can you tell me the order number? It's in")))

        XCTAssertEqual(transcript.lines.map(\.text), ["Sure. Can you tell me the order number?"])
    }

    func testALineStaysInterimUntilItsFinalTextArrives() {
        var transcript = Transcript()
        transcript.apply(change(1, 1, .user, "I want to", interim: true))
        XCTAssertEqual(transcript.lines.map(\.interim), [true])

        transcript.apply(change(2, 1, .user, "I want to move my booking"))

        XCTAssertEqual(transcript.lines, [
            TranscriptLine(id: 1, role: .user, text: "I want to move my booking", interrupted: false, interim: false),
        ])
    }

    func testARemovedLineStaysRemovedWhenAnOlderUpdateArrivesLate() {
        var transcript = Transcript()
        transcript.apply(change(1, 1, .assistant, "Sure.", interim: true))
        transcript.apply(change(3, 1, .assistant, removed: true))

        let applied = transcript.apply(change(2, 1, .assistant, "Sure. Your", interim: true))

        XCTAssertFalse(applied)
        XCTAssertEqual(transcript.lines, [])
    }

    func testLinesComeOutOldestFirstEvenWhenTwoNewOnesArriveSwapped() {
        var transcript = Transcript()
        transcript.apply(change(2, 2, .assistant, "Sure."))
        transcript.apply(change(1, 1, .user, "I want to check my order"))

        XCTAssertEqual(transcript.lines.map(\.id), [1, 2])
    }
}
