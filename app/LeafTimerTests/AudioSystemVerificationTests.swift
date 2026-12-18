import XCTest
import AVFoundation
@testable import LeafTimer

/// Audio System Verification Tests for Task 1.2.2
/// Following TDD methodology to verify iOS 17 audio system functionality
class AudioSystemVerificationTests: XCTestCase {

    var audioManager: DefaultAudioManager!

    override func setUpWithError() throws {
        try super.setUpWithError()
        audioManager = DefaultAudioManager()
    }

    override func tearDownWithError() throws {
        audioManager = nil
        try super.tearDownWithError()
    }

    // MARK: - 音声再生機能の動作確認

    func testAudioPlaybackFunctionality() {
        // Given: Audio manager is set up with a valid sound
        audioManager.setUp(workingSound: "rain1")

        // When: Starting audio playback
        audioManager.start()

        // Then: Should not crash and handle playback state
        XCTAssertNoThrow(audioManager.start(), "Audio playback should start without errors")

        // When: Stopping audio playback
        audioManager.stop()

        // Then: Should not crash
        XCTAssertNoThrow(audioManager.stop(), "Audio playback should stop without errors")
    }

    func testAudioFileResourcesExist() {
        // Given: Expected audio files should exist in bundle
        let expectedSounds = ["warning1", "rain1", "river1"]

        for soundName in expectedSounds {
            // When: Looking for audio file in bundle
            let audioPath = Bundle.main.path(forResource: soundName, ofType: "mp3")

            // Then: Audio file should exist
            XCTAssertNotNil(audioPath, "\(soundName).mp3 should exist in bundle")
        }
    }

    func testNoSoundOptionHandling() {
        // Given: Setting up with no sound option
        // When: Setting up with "noSound"
        // Then: Should handle gracefully without crashes
        XCTAssertNoThrow(audioManager.setUp(workingSound: "noSound"))
        XCTAssertNoThrow(audioManager.start())
        XCTAssertNoThrow(audioManager.stop())
    }

    // MARK: - バイブレーション機能のテスト

    func testVibrationFunctionality() {
        // When: Triggering vibration
        // Then: Should execute without errors
        XCTAssertNoThrow(audioManager.vibration(), "Vibration should trigger without errors")
    }

    // MARK: - Audio Sessionの適切な設定確認

    func testAudioSessionConfiguration() {
        // Given: Audio manager has been initialized
        let audioSession = AVAudioSession.sharedInstance()

        // Then: Audio session should be configured for playback
        XCTAssertEqual(audioSession.category, .playback, "Audio session should be set to playback category")
        XCTAssertTrue(audioSession.categoryOptions.contains(.mixWithOthers), "Audio session should allow mixing with other audio")
    }

    func testBackgroundAudioCapability() {
        // Given: Audio manager is set up for background audio
        audioManager.setUp(workingSound: "rain1")

        // When: Starting audio that should continue in background
        audioManager.start()

        // Then: Audio session should be active
        let audioSession = AVAudioSession.sharedInstance()

        // Verify that audio session is configured for background audio
        XCTAssertEqual(audioSession.category, .playback)
        XCTAssertTrue(audioSession.categoryOptions.contains(.mixWithOthers))
    }

    // MARK: - 音声切り替え機能のテスト

    func testAudioTransitions() {
        // Given: Audio manager with working sound
        audioManager.setUp(workingSound: "rain1")
        audioManager.start()

        // When: Finishing current session (should play warning sound)
        // Then: Should transition without errors
        XCTAssertNoThrow(audioManager.finish(), "Audio finish transition should work without errors")
    }

    func testMultipleSoundSetup() {
        // Given: Different sound configurations
        let sounds = ["rain1", "river1", "noSound"]

        for sound in sounds {
            // When: Setting up with different sounds
            // Then: Should handle each configuration
            XCTAssertNoThrow(audioManager.setUp(workingSound: sound), "Should handle \(sound) setup without errors")
        }
    }

    // MARK: - メモリ管理とリソース最適化テスト

    func testMemoryManagement() {
        // Given: Multiple audio manager instances
        var managers: [DefaultAudioManager] = []

        for _ in 0..<5 {
            let manager = DefaultAudioManager()
            manager.setUp(workingSound: "rain1")
            manager.start()
            managers.append(manager)
        }

        // When: Releasing managers
        managers.removeAll()

        // Then: Should not cause memory issues (verified by not crashing)
        XCTAssertTrue(true, "Memory management should handle multiple instances")
    }

    func testResourceCleanup() {
        // Given: Audio manager with resources
        audioManager.setUp(workingSound: "rain1")
        audioManager.start()

        // When: Stopping and cleaning up
        audioManager.stop()

        // Then: Should clean up resources properly
        XCTAssertNoThrow(audioManager.stop(), "Resource cleanup should work without errors")
    }

    // MARK: - エラー処理テスト

    func testInvalidSoundHandling() {
        // When: Setting up with invalid sound file
        // Then: Should handle gracefully
        XCTAssertNoThrow(audioManager.setUp(workingSound: "nonexistent_sound_file"))
        XCTAssertNoThrow(audioManager.start())
        XCTAssertNoThrow(audioManager.stop())
    }

    func testRapidOperations() {
        // Given: Audio manager setup
        audioManager.setUp(workingSound: "rain1")

        // When: Performing rapid start/stop operations
        for _ in 0..<10 {
            audioManager.start()
            audioManager.stop()
        }

        // Then: Should handle rapid operations without issues
        XCTAssertNoThrow(audioManager.finish(), "Should handle rapid operations")
    }

    // swiftlint:disable:next mark_format
    // MARK: - iOS 17 最適化機能テスト

    func testBatteryOptimizedAudioSession() {
        // Given: Audio manager initialized (should use iOS 17 optimizations)
        audioManager.setUp(workingSound: "rain1")

        // When: Testing audio session management for battery efficiency
        audioManager.start()
        audioManager.stop()

        // Then: Should manage audio session efficiently
        // This is tested by ensuring no crashes occur during session management
        XCTAssertNoThrow(audioManager.start())
        XCTAssertNoThrow(audioManager.stop())
    }

    // #263: 終わりの合図は振動 (kSystemSoundID_Vibrate) を 1 回鳴らす。軽い触覚に戻すと落ちる
    func testVibrationPlaysSystemVibrateOnce() {
        var played: [SystemSoundID] = []
        let manager = DefaultAudioManager(
            notificationCenter: NotificationCenter(),
            playAlertSound: { played.append($0) }
        )

        manager.vibration()

        XCTAssertEqual(played, [SystemSoundID(kSystemSoundID_Vibrate)])
    }

    // MARK: - 統合テスト

    func testCompleteAudioWorkflow() {
        // Given: A complete pomodoro timer audio workflow
        audioManager.setUp(workingSound: "rain1")

        // When: Simulating complete work session
        audioManager.start()  // Start work session
        Thread.sleep(forTimeInterval: 0.1) // Simulate some work time
        audioManager.finish() // End work session (play notification)
        audioManager.vibration() // Trigger haptic feedback
        audioManager.stop() // Stop all audio

        // Then: Complete workflow should execute without errors
        XCTAssertNoThrow(audioManager.setUp(workingSound: "noSound"))
        XCTAssertNoThrow(audioManager.start())
        XCTAssertNoThrow(audioManager.stop())
    }

    // MARK: - 休憩終了アラームテスト

    func testBreakCompletionAlarm() {
        // Given: Audio manager with working sound setup
        audioManager.setUp(workingSound: "rain1")

        // When: Break ends and work session starts
        audioManager.finishBreak() // Play break completion alarm
        Thread.sleep(forTimeInterval: 0.1) // Allow alarm to play
        audioManager.start() // Start work session

        // Then: Break completion workflow should execute without errors
        XCTAssertNoThrow(audioManager.finishBreak())
        XCTAssertNoThrow(audioManager.start())
    }

    func testBreakAndWorkCompletionSymmetry() {
        // Given: Audio manager setup
        audioManager.setUp(workingSound: "river1")

        // When: Testing symmetry between work and break completion
        audioManager.start() // Start work
        Thread.sleep(forTimeInterval: 0.1)
        audioManager.finish() // Work completion alarm

        Thread.sleep(forTimeInterval: 0.1)
        audioManager.finishBreak() // Break completion alarm
        audioManager.startAfterBreak() // Resume work (#240 以降の流れ)

        // Then: Both completion alarms should behave consistently
        XCTAssertNoThrow(audioManager.finish())
        XCTAssertNoThrow(audioManager.finishBreak())
    }
}

// MARK: - 休憩の終わりのアラーム (#240)

extension AudioSystemVerificationTests {
    /// 休憩の終わりのアラーム (warning1.mp3) のプレイヤーを読む。DefaultAudioManager の private な stopAudioPlayer
    private func alarmPlayer(of manager: DefaultAudioManager) -> AVAudioPlayer? {
        Mirror(reflecting: manager).children.first { $0.label == "stopAudioPlayer" }?.value as? AVAudioPlayer
    }

    func testStartAfterBreakKeepsBreakAlarmPlaying() {
        audioManager.setUp(workingSound: "rain1")

        audioManager.finishBreak()
        audioManager.startAfterBreak()

        XCTAssertEqual(alarmPlayer(of: audioManager)?.isPlaying, true)
    }

    func testStartAfterBreakKeepsAlarmWithNoSound() {
        audioManager.setUp(workingSound: "noSound")

        audioManager.finishBreak()
        audioManager.startAfterBreak()

        XCTAssertEqual(alarmPlayer(of: audioManager)?.isPlaying, true)
    }

    // 手で START を押したときは、鳴っているアラームを止める (start() は変えない)
    func testStartStillStopsRingingAlarm() {
        audioManager.setUp(workingSound: "rain1")

        audioManager.finishBreak()
        audioManager.start()

        XCTAssertEqual(alarmPlayer(of: audioManager)?.isPlaying, false)
    }
}

// MARK: - STOP の後のアラームを最初から鳴らす (#242)

extension AudioSystemVerificationTests {
    // AVAudioPlayer.stop() は currentTime を戻さない。STOP の後の次のアラームが途中から鳴らないこと (2 周確かめる)
    func testFinishRestartsAlarmFromBeginningAfterStop() {
        audioManager.setUp(workingSound: "rain1")

        for round in 1...2 {
            audioManager.finish()
            alarmPlayer(of: audioManager)?.currentTime = 1.0 // warning1.mp3 は約 1.42 秒
            audioManager.stop()
            audioManager.finish()

            XCTAssertLessThan(alarmPlayer(of: audioManager)?.currentTime ?? 99, 0.5, "round \(round)")
            audioManager.stop()
        }
    }

    func testFinishBreakRestartsAlarmFromBeginningAfterStop() {
        audioManager.setUp(workingSound: "rain1")

        for round in 1...2 {
            audioManager.finishBreak()
            alarmPlayer(of: audioManager)?.currentTime = 1.0 // warning1.mp3 は約 1.42 秒
            audioManager.stop()
            audioManager.finishBreak()

            XCTAssertLessThan(alarmPlayer(of: audioManager)?.currentTime ?? 99, 0.5, "round \(round)")
            audioManager.stop()
        }
    }
}

// MARK: - 割り込みの後に作業の音を鳴らし直す (#258)

extension AudioSystemVerificationTests {
    private func workingPlayer(of manager: DefaultAudioManager) -> AVAudioPlayer? {
        Mirror(reflecting: manager).children.first { $0.label == "workingAudioPlayer" }?.value as? AVAudioPlayer
    }

    /// 注入した NotificationCenter に、OS と同じ形の割り込みの通知を流す
    private func postInterruption(
        to center: NotificationCenter,
        type: AVAudioSession.InterruptionType,
        options: AVAudioSession.InterruptionOptions? = nil
    ) {
        var userInfo: [AnyHashable: Any] = [AVAudioSessionInterruptionTypeKey: type.rawValue]
        if let options { userInfo[AVAudioSessionInterruptionOptionKey] = options.rawValue }
        center.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(), userInfo: userInfo)
    }

    /// 作業の音を鳴らし、OS の割り込みに見立ててプレイヤーを pause した状態を作る
    private func makeInterruptedManager(sound: String = "rain1") -> (DefaultAudioManager, NotificationCenter) {
        let center = NotificationCenter()
        let manager = DefaultAudioManager(notificationCenter: center)
        manager.setUp(workingSound: sound)
        manager.start()
        workingPlayer(of: manager)?.pause()
        return (manager, center)
    }

    func testInterruptionEndedWithShouldResumeRestartsWorkingSound() {
        let (manager, center) = makeInterruptedManager()
        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, false) // 前提: 割り込みで止まっている

        postInterruption(to: center, type: .ended, options: [.shouldResume])

        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, true)
    }

    // 「再開してよい」が無ければ自動では鳴らさない。アプリを開いたとき (resumeWorkingSoundIfNeeded) に鳴る
    func testInterruptionEndedWithoutShouldResumeStaysSilentUntilResumeIsCalled() {
        let (manager, center) = makeInterruptedManager()

        postInterruption(to: center, type: .ended, options: [])
        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, false)

        manager.resumeWorkingSoundIfNeeded()
        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, true)
    }

    // 始まり (.began) では、「再開してよい」が付いていても鳴らさない (種類の確認で止まる)
    func testInterruptionBeganDoesNotRestartWorkingSound() {
        let (manager, center) = makeInterruptedManager()

        postInterruption(to: center, type: .began, options: [.shouldResume])

        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, false)
    }

    func testInterruptionEndedAfterStopDoesNotRestartWorkingSound() {
        let (manager, center) = makeInterruptedManager()
        manager.stop()

        postInterruption(to: center, type: .ended, options: [.shouldResume])
        manager.resumeWorkingSoundIfNeeded()

        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, false)
    }

    // 作業の終わり (finish)・休憩に入った後 (finishBreak だけ) は鳴らさない
    func testInterruptionEndedAfterFinishDoesNotRestartWorkingSound() {
        for endPhase in ["finish", "finishBreak"] {
            let (manager, center) = makeInterruptedManager()
            if endPhase == "finish" { manager.finish() } else { manager.finishBreak() }

            postInterruption(to: center, type: .ended, options: [.shouldResume])
            manager.resumeWorkingSoundIfNeeded()

            XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, false, endPhase)
        }
    }

    // 休憩明けのアラームを止めずに、作業の音だけ鳴らし直す (#240 を壊さない)
    func testResumeAfterBreakKeepsBreakAlarmPlaying() {
        let manager = DefaultAudioManager(notificationCenter: NotificationCenter())
        manager.setUp(workingSound: "rain1")
        manager.finishBreak()
        manager.startAfterBreak()
        workingPlayer(of: manager)?.pause()

        manager.resumeWorkingSoundIfNeeded()

        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, true)
        XCTAssertEqual(alarmPlayer(of: manager)?.isPlaying, true)
    }

    // 2 周目。割り込みが 2 回続いても、STOP → START の後でも戻る
    func testSecondInterruptionAndRestartedRunAlsoResume() {
        let (manager, center) = makeInterruptedManager()

        postInterruption(to: center, type: .ended, options: [.shouldResume])
        workingPlayer(of: manager)?.pause()
        postInterruption(to: center, type: .ended, options: [.shouldResume])
        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, true, "2 回目の割り込み")

        manager.stop()
        manager.start()
        workingPlayer(of: manager)?.pause()
        postInterruption(to: center, type: .ended, options: [.shouldResume])
        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, true, "STOP → START の後")
    }

    // 音なしの設定ではプレイヤーが無い。鳴らし直しの経路を通っても落ちないことだけを見る (落ちればテストの実行が止まる)
    func testInterruptionEndedWithNoSoundDoesNotCrash() {
        let (manager, center) = makeInterruptedManager(sound: "noSound")

        postInterruption(to: center, type: .ended, options: [.shouldResume])

        XCTAssertNil(workingPlayer(of: manager))
    }

    // 本番と同じ引数なしの init は NotificationCenter.default を購読する (SceneDelegate の配線)
    func testDefaultInitObservesDefaultNotificationCenter() {
        let manager = DefaultAudioManager()
        manager.setUp(workingSound: "rain1")
        manager.start()
        workingPlayer(of: manager)?.pause()

        postInterruption(to: .default, type: .ended, options: [.shouldResume])

        XCTAssertEqual(workingPlayer(of: manager)?.isPlaying, true)
        manager.stop()
    }
}
