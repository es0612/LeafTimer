@testable import LeafTimer

class SpyAudioManager: AudioManager {
    // MARK: - Call Tracking

    private(set) var setUpCallCount = 0
    private(set) var startCallCount = 0
    private(set) var stopCallCount = 0
    private(set) var finishCallCount = 0
    private(set) var finishBreakCallCount = 0
    private(set) var startAfterBreakCallCount = 0
    private(set) var vibrationCallCount = 0
    private(set) var resumeWorkingSoundCallCount = 0

    private(set) var lastWorkingSound: String?

    /// 呼ばれたメソッドの名前を順番どおりに記録する (#240: 呼ぶ順番の検証用)
    private(set) var calls: [String] = []

    // MARK: - AudioManager Implementation

    func setUp(workingSound: String) {
        calls.append("setUp")
        setUpCallCount += 1
        lastWorkingSound = workingSound
    }

    func start() {
        calls.append("start")
        startCallCount += 1
    }

    func startAfterBreak() {
        calls.append("startAfterBreak")
        startAfterBreakCallCount += 1
    }

    func stop() {
        calls.append("stop")
        stopCallCount += 1
    }

    func finish() {
        calls.append("finish")
        finishCallCount += 1
    }

    func finishBreak() {
        calls.append("finishBreak")
        finishBreakCallCount += 1
    }

    func vibration() {
        calls.append("vibration")
        vibrationCallCount += 1
    }

    func resumeWorkingSoundIfNeeded() {
        calls.append("resumeWorkingSoundIfNeeded")
        resumeWorkingSoundCallCount += 1
    }

    // MARK: - Helper Methods for Testing

    func reset() {
        setUpCallCount = 0
        startCallCount = 0
        stopCallCount = 0
        finishCallCount = 0
        finishBreakCallCount = 0
        vibrationCallCount = 0
        startAfterBreakCallCount = 0
        resumeWorkingSoundCallCount = 0
        lastWorkingSound = nil
        resetCalls()
    }

    func resetCalls() {
        calls = []
    }
}
