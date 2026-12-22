import XCTest

@testable import LeafTimer

/// 送ったイベントを順番どおりに記録する偽物
private final class SpyAnalyticsLogger: AnalyticsLogging {
    private(set) var events: [AnalyticsEvent] = []

    func log(_ event: AnalyticsEvent) {
        events.append(event)
    }

    func resetEvents() {
        events = []
    }
}

/// Issue #268: どの操作で何を送るかを守る。
final class AnalyticsEventTests: XCTestCase {
    private func makeTimer(clock: FakeClock) -> (vm: TimerViewModel, spy: SpyAnalyticsLogger) {
        let spy = SpyAnalyticsLogger()
        let vm = TimerViewModel(
            timerManager: SpyTimerManager(),
            audioManager: SpyAudioManager(),
            userDefaultWrapper: MockUserDefaultWrapper(),
            sessionStatsRepository: SpySessionStatsRepository(),
            reviewRequester: MockReviewRequester(),
            notificationScheduler: SpyNotificationScheduler(),
            analytics: spy,
            now: { clock.now() }
        )
        return (vm, spy)
    }

    private func finishPhase(_ vm: TimerViewModel, times: Int = 1) {
        for _ in 0 ..< times {
            vm.currentTimeSecond = 0
            vm.updateTime()
        }
    }

    // MARK: - 名前と値

    func testEventNamesAndParameters() {
        XCTAssertEqual(AnalyticsEvent.focusStart.name, "focus_start")
        XCTAssertEqual(AnalyticsEvent.focusComplete.name, "focus_complete")
        XCTAssertEqual(AnalyticsEvent.breakStart.name, "break_start")
        XCTAssertEqual(AnalyticsEvent.breakSkip.name, "break_skip")
        XCTAssertTrue(AnalyticsEvent.focusStart.parameters.isEmpty)

        let cancel = AnalyticsEvent.focusCancel(elapsedSeconds: 90)
        XCTAssertEqual(cancel.name, "focus_cancel")
        XCTAssertEqual(cancel.parameters as? [String: Int], ["elapsed_seconds": 90])

        let change = AnalyticsEvent.settingChange(.workingTime, value: 30)
        XCTAssertEqual(change.name, "setting_change")
        XCTAssertEqual(change.parameters["setting"] as? String, "working_time")
        XCTAssertEqual(change.parameters["value"] as? Int, 30)
    }

    // MARK: - タイマーの操作

    func testStartAndStopDuringWorkSendsCancelWithElapsedSeconds() {
        let clock = FakeClock()
        let (vm, spy) = makeTimer(clock: clock)

        vm.onPressedTimerButton()
        clock.advance(by: 90)
        vm.updateTime()
        vm.onPressedTimerButton()

        XCTAssertEqual(spy.events, [.focusStart, .focusCancel(elapsedSeconds: 90)])
    }

    // 止めてから再開したら、もう 1 回 focus_start を送る
    func testResumeSendsFocusStartAgain() {
        let clock = FakeClock()
        let (vm, spy) = makeTimer(clock: clock)

        vm.onPressedTimerButton()
        clock.advance(by: 60)
        vm.updateTime()
        vm.onPressedTimerButton()
        spy.resetEvents()

        vm.onPressedTimerButton()
        clock.advance(by: 30)
        vm.updateTime()
        vm.onPressedTimerButton()

        XCTAssertEqual(spy.events, [.focusStart, .focusCancel(elapsedSeconds: 90)])
    }

    func testStopAndResumeDuringBreak() {
        let (vm, spy) = makeTimer(clock: FakeClock())

        vm.onPressedTimerButton()
        finishPhase(vm)
        spy.resetEvents()

        vm.onPressedTimerButton()
        vm.onPressedTimerButton()

        XCTAssertEqual(spy.events, [.breakSkip, .breakStart])
    }

    func testForegroundPhaseSwitchesSendCompleteAndStarts() {
        let (vm, spy) = makeTimer(clock: FakeClock())

        vm.onPressedTimerButton()
        finishPhase(vm, times: 2)

        XCTAssertEqual(spy.events, [.focusStart, .focusComplete, .breakStart, .focusStart])
    }

    // 4 回目の後の自動停止は、手で止めた扱いにせず、5 回目の開始も送らない
    func testAutoStopSendsNeitherSkipNorNextStart() {
        let (vm, spy) = makeTimer(clock: FakeClock())

        vm.onPressedTimerButton()
        finishPhase(vm, times: 8)

        XCTAssertTrue(vm.autoStopped)
        let cycle: [AnalyticsEvent] = [.focusStart, .focusComplete, .breakStart]
        XCTAssertEqual(spy.events, cycle + cycle + cycle + cycle)
    }

    // 作業を 2 回終えて 2 回目の休憩の途中に戻る: 前面で進めたときと同じ並びになる
    func testReturnFromBackgroundSendsCrossedPhasesInOrder() {
        let clock = FakeClock()
        let (vm, spy) = makeTimer(clock: clock)

        vm.onPressedTimerButton()
        clock.advance(by: TimeInterval(vm.fullTimeSecond * 2 + vm.fullBreakTimeSecond + 30))
        vm.handleWillEnterForeground()

        XCTAssertTrue(vm.breakState)
        XCTAssertEqual(
            spy.events,
            [.focusStart, .focusComplete, .breakStart, .focusStart, .focusComplete, .breakStart]
        )
    }

    // 休憩中に離れ、次の作業の途中に戻る
    func testReturnFromBackgroundAfterBreakSendsFocusStart() {
        let clock = FakeClock()
        let (vm, spy) = makeTimer(clock: clock)

        vm.onPressedTimerButton()
        finishPhase(vm)
        spy.resetEvents()
        clock.advance(by: TimeInterval(vm.fullBreakTimeSecond + 30))
        vm.handleWillEnterForeground()

        XCTAssertFalse(vm.breakState)
        XCTAssertEqual(spy.events, [.focusStart])
    }

    func testReturnFromBackgroundAfterAutoStop() {
        let clock = FakeClock()
        let (vm, spy) = makeTimer(clock: clock)

        vm.onPressedTimerButton()
        clock.advance(by: 10 * 3600)
        vm.handleWillEnterForeground()

        XCTAssertTrue(vm.autoStopped)
        let cycle: [AnalyticsEvent] = [.focusStart, .focusComplete, .breakStart]
        XCTAssertEqual(spy.events, cycle + cycle + cycle + cycle)
    }

    func testReturnFromBackgroundWithoutCrossingSendsNothing() {
        let clock = FakeClock()
        let (vm, spy) = makeTimer(clock: clock)

        vm.onPressedTimerButton()
        spy.resetEvents()
        clock.advance(by: 60)
        vm.handleWillEnterForeground()

        XCTAssertTrue(spy.events.isEmpty)
    }

    // MARK: - 設定の変更

    private func makeSetting() -> (vm: SettingViewModel, spy: SpyAnalyticsLogger) {
        let spy = SpyAnalyticsLogger()
        let vm = SettingViewModel(
            userDefaultWrapper: MockUserDefaultWrapper(),
            reviewRequester: MockReviewRequester(),
            analytics: spy
        )
        return (vm, spy)
    }

    // 時間は選択肢の番号でなく分で送る (index 5 = 30 分、index 9 = 10 分)
    func testSettingChangesSendMinutesAndIndexes() {
        let (vm, spy) = makeSetting()

        vm.write(selected: 5, item: UserDefaultItem.workingTime.rawValue)
        vm.write(selected: 9, item: UserDefaultItem.breakTime.rawValue)
        vm.write(selected: 2, item: UserDefaultItem.workingSound.rawValue)
        vm.write(isOn: true, item: UserDefaultItem.vibration.rawValue)

        XCTAssertEqual(spy.events, [
            .settingChange(.workingTime, value: 30),
            .settingChange(.breakTime, value: 10),
            .settingChange(.workingSound, value: 2),
            .settingChange(.vibration, value: 1),
        ])
    }

    func testSelectingSameValueSendsNothing() {
        let (vm, spy) = makeSetting()
        vm.write(selected: 5, item: UserDefaultItem.workingTime.rawValue)
        vm.write(isOn: true, item: UserDefaultItem.vibration.rawValue)
        spy.resetEvents()

        vm.write(selected: 5, item: UserDefaultItem.workingTime.rawValue)
        vm.write(isOn: true, item: UserDefaultItem.vibration.rawValue)

        XCTAssertTrue(spy.events.isEmpty)
    }

    func testOnboardingFlagIsNotSettingChange() {
        let (vm, spy) = makeSetting()

        vm.markOnboardingSeen()

        XCTAssertTrue(spy.events.isEmpty)
    }
}
