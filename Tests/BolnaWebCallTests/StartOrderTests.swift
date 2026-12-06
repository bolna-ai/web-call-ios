import XCTest
@testable import BolnaWebCall

/// start() must not mint a session until the microphone prompt is answered with a grant: a session
/// is single-use, short-lived and holds a concurrency slot. The mint throws in every test, so none
/// of them reaches WebRTC or the network.
final class StartOrderTests: XCTestCase {
    final class Recorder: @unchecked Sendable {
        var mints = 0
        var answerPrompt: ((Bool) -> Void)?
    }

    func makeCall(_ recorder: Recorder) -> BolnaWebCall {
        BolnaWebCall(source: .provider {
            recorder.mints += 1
            throw CallError(.mintFailed, "minting is scripted to fail in tests")
        })
    }

    @MainActor
    func testADeniedMicrophoneNeverMintsASession() async {
        let recorder = Recorder()
        let call = makeCall(recorder)
        call.requestRecordPermission = { false }

        do {
            try await call.start()
            XCTFail("start() succeeded with the microphone denied")
        } catch {
            XCTAssertEqual((error as? CallError)?.code, .microphoneDenied)
        }
        XCTAssertEqual(recorder.mints, 0)
    }

    @MainActor
    func testNothingIsMintedWhileThePermissionPromptIsOpen() async {
        let recorder = Recorder()
        let call = makeCall(recorder)
        let promptShown = expectation(description: "permission prompt shown")
        call.requestRecordPermission = {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                recorder.answerPrompt = { granted in continuation.resume(returning: granted) }
                promptShown.fulfill()
            }
        }

        let attempt = Task { try await call.start() }
        await fulfillment(of: [promptShown], timeout: 5)
        XCTAssertEqual(recorder.mints, 0, "minted while the permission prompt was still open")

        recorder.answerPrompt?(true)
        let result = await attempt.result
        XCTAssertEqual(recorder.mints, 1)
        if case .failure(let error) = result {
            XCTAssertEqual((error as? CallError)?.code, .mintFailed)
        } else {
            XCTFail("start() succeeded although the mint failed")
        }
    }
}
