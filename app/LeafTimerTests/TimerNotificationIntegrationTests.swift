import UIKit
import XCTest

@testable import LeafTimer

// Issue #54: TimerViewModel と NotificationScheduler / PhaseReconciler の結線検証。
final class TimerNotificationIntegrationTests: XCTestCase {
    // swiftlint:disable:next large_tuple
    private func makeViewModel(clock: FakeClock) -> (
        vm: TimerViewModel,
        spyNotification: SpyNotificationScheduler,
        spyStats: SpySessionStatsRepository,
        spyAudio: SpyAudioManager
    ) {
        let spyNotification = SpyNotificationScheduler()
        let spyStats = SpySessionStatsRepository()
        let spyAudio = SpyAudioManager()
        let vm = TimerViewModel(
            timerManager: SpyTimerManager(),
            audioManager: spyAudio,
            userDefaultWrapper: MockUserDefaultWrapper(),
            sessionStatsRepository: spyStats,
            reviewRequester: MockReviewRequester(),
            notificationScheduler: spyNotification,
            now: { clock.now() }
        )
        return (vm, spyNotification, spyStats, spyAudio)
    }

    // 開始 → 許可リクエスト 1 回 + 8 件チェーン予約
    func testStartRequestsAuthorizationAndSchedulesChain() {
        let clock = FakeClock()
        let (vm, spy, _, _) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()

        XCTAssertEqual(spy.requestAuthorizationCallCount, 1)
        XCTAssertEqual(spy.scheduledChains.count, 1)
        XCTAssertEqual(spy.scheduledChains[0].count, 8)
        XCTAssertEqual(spy.scheduledChains[0][0].titleKey, "notification.workEnd.title")
        XCTAssertEqual(
            spy.scheduledChains[0][0].fireDate,
            clock.now().addingTimeInterval(TimeInterval(vm.fullTimeSecond))
        )
    }

    // Issue #120: cold start では旧プロセスの予約チェーンが残りうるため、
    // init (稼働状態を復元しない) 時点で cancelAll して stale 通知を掃除する
    func testInitCancelsStaleNotificationChain() {
        let clock = FakeClock()
        let (_, spy, _, _) = makeViewModel(clock: clock)

        XCTAssertEqual(spy.cancelAllCallCount, 1)
    }

    // 停止 → cancelAll (init 時の cold start 掃除分とは別に +1)
    func testStopCancelsChain() {
        let clock = FakeClock()
        let (vm, spy, _, _) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        let countAfterStart = spy.cancelAllCallCount

        vm.onPressedTimerButton()

        XCTAssertEqual(spy.cancelAllCallCount, countAfterStart + 1)
    }

    // 跨ぎゼロの foreground 復帰 → 統計は増えない (冪等)
    func testForegroundWithoutCrossingDoesNotRecordSession() {
        let clock = FakeClock()
        let (vm, _, spyStats, _) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        clock.advance(by: 60)
        vm.handleWillEnterForeground()

        XCTAssertEqual(spyStats.recordSessionCallCount, 0)
        XCTAssertEqual(vm.currentTimeSecond, vm.fullTimeSecond - 60)
    }

    // work 終了を跨いで復帰 → break へ進み、work 1 回分の統計を記録し、チェーン再予約
    func testForegroundAfterWorkEndAdvancesToBreakAndRecords() {
        let clock = FakeClock()
        let (vm, spy, spyStats, _) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        clock.advance(by: TimeInterval(vm.fullTimeSecond + 10))
        vm.handleWillEnterForeground()

        XCTAssertEqual(vm.breakState, true)
        XCTAssertEqual(spyStats.recordSessionCallCount, 1)
        XCTAssertEqual(vm.currentTimeSecond, vm.fullBreakTimeSecond - 10)
        XCTAssertEqual(spy.scheduledChains.count, 2)
    }

    // 複数往復を跨いで復帰 → work 2 回分の統計
    func testForegroundAfterMultipleCyclesRecordsEachWork() {
        let clock = FakeClock()
        let (vm, _, spyStats, _) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        let crossed = vm.fullTimeSecond + vm.fullBreakTimeSecond + vm.fullTimeSecond + 30
        clock.advance(by: TimeInterval(crossed))
        vm.handleWillEnterForeground()

        XCTAssertEqual(vm.breakState, true)
        XCTAssertEqual(spyStats.recordSessionCallCount, 2)
    }

    // 停止中の foreground 復帰は no-op
    func testForegroundWhileStoppedIsNoOp() {
        let clock = FakeClock()
        let (vm, spy, spyStats, _) = makeViewModel(clock: clock)

        clock.advance(by: 3600)
        vm.handleWillEnterForeground()

        XCTAssertEqual(spyStats.recordSessionCallCount, 0)
        XCTAssertTrue(spy.scheduledChains.isEmpty)
    }

    // Issue #206: 停止中のまま日付をまたいで foreground に戻ったら、
    // 前日の「今日 N」「連続 N」を今日の値に読み直す (統計は記録しない)
    func testForegroundWhileStoppedReloadsTodayCountAndStreak() throws {
        let clock = FakeClock()
        let (vm, _, spyStats, _) = makeViewModel(clock: clock)
        let todayDate = DateManager.convertStringToTime(string: DateManager.getToday())
        let twoDaysAgoDate = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -2, to: todayDate))
        let twoDaysAgo = DateManager.convertTimeToString(time: twoDaysAgoDate)
        spyStats.stubLoadResult = SessionStats(
            dailyCount: [twoDaysAgo: 8],
            totalCount: 40,
            currentStreak: 5,
            longestStreak: 7,
            lastSessionDate: twoDaysAgo
        )
        // kill されずに残っていたプロセスが表示していた前日の値
        vm.todaysCount = 8
        vm.currentStreak = 5

        vm.handleWillEnterForeground()

        XCTAssertEqual(vm.todaysCount, 0)
        XCTAssertEqual(vm.currentStreak, 0, "最後の記録が 2 日前なので連続は途切れている")
        XCTAssertEqual(vm.longestStreak, 7)
        XCTAssertEqual(spyStats.recordSessionCallCount, 0)
    }

    // Issue #212: 前面のまま停止中に 0 時をまたいだら (significantTimeChange)、
    // 前日の「今日 N」「連続 N」を今日の値に読み直す (統計は記録しない)
    func testSignificantTimeChangeWhileStoppedReloadsTodayCountAndStreak() {
        let clock = FakeClock()
        let (vm, _, spyStats, _) = makeViewModel(clock: clock)
        let today = DateManager.getToday()
        spyStats.stubLoadResult = SessionStats(
            dailyCount: [today: 2],
            totalCount: 40,
            currentStreak: 3,
            longestStreak: 7,
            lastSessionDate: today
        )
        // 0 時前から表示していた前日の値
        vm.todaysCount = 8
        vm.currentStreak = 5

        NotificationCenter.default.post(name: UIApplication.significantTimeChangeNotification, object: nil)

        XCTAssertEqual(vm.todaysCount, 2)
        XCTAssertEqual(vm.currentStreak, 3)
        XCTAssertEqual(vm.longestStreak, 7)
        XCTAssertEqual(spyStats.recordSessionCallCount, 0)
    }

    // Issue #212: 稼働中に日付が変わっても読み直す。読み直すだけで記録はしない
    func testSignificantTimeChangeWhileRunningReloadsWithoutRecordingSession() {
        let clock = FakeClock()
        let (vm, _, spyStats, _) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        clock.advance(by: 60)
        let today = DateManager.getToday()
        spyStats.stubLoadResult = SessionStats(
            dailyCount: [today: 2],
            totalCount: 40,
            currentStreak: 3,
            longestStreak: 7,
            lastSessionDate: today
        )
        NotificationCenter.default.post(name: UIApplication.significantTimeChangeNotification, object: nil)

        XCTAssertEqual(vm.todaysCount, 2)
        XCTAssertEqual(vm.currentStreak, 3)
        XCTAssertEqual(spyStats.recordSessionCallCount, 0)
        XCTAssertEqual(vm.executeState, true)
    }

    // 稼働中に設定画面から戻る (readData) → チェーン再予約され、2 件目は新 duration を反映
    func testReadDataWhileRunningReschedulesChainWithNewDuration() {
        let clock = FakeClock()
        let (vm, spy, _, _) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        XCTAssertEqual(spy.scheduledChains.count, 1)
        let originalWorkEndFireDate = spy.scheduledChains[0][0].fireDate

        // 休憩時間を index 9 (10分) に変更して設定画面から戻ったことを模倣
        vm.userDefaultWrapper.saveData(key: UserDefaultItem.breakTime.rawValue, value: 9)
        vm.readData()

        XCTAssertEqual(spy.scheduledChains.count, 2)
        XCTAssertEqual(vm.fullBreakTimeSecond, ItemValue.breakTimeList[9])

        let newChain = spy.scheduledChains[1]
        // 1 件目 (workEnd) は endDate 据え置きのまま変わらない
        XCTAssertEqual(newChain[0].fireDate, originalWorkEndFireDate)
        // 2 件目 (breakEnd) は新 breakDuration で引き直される
        XCTAssertEqual(
            newChain[1].fireDate,
            newChain[0].fireDate.addingTimeInterval(TimeInterval(ItemValue.breakTimeList[9]))
        )
    }

    // フォアグラウンド稼働中の自然なフェーズ切替 (updateTime が 0 到達) でも再予約
    func testNaturalPhaseSwitchReschedulesChain() {
        let clock = FakeClock()
        let (vm, spy, _, _) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        vm.currentTimeSecond = 0
        vm.updateTime()

        XCTAssertEqual(vm.breakState, true)
        XCTAssertEqual(spy.scheduledChains.count, 2)
    }

    // Issue #205: 稼働中の手動リセット (TimerView の reset ボタン相当) でも
    // 新しい endDate でチェーンを引き直す。張り直さないと開始時の時刻で通知が届く
    func testManualResetWhileRunningReschedulesChainFromNewEndDate() {
        let clock = FakeClock()
        let (vm, spy, _, _) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        XCTAssertEqual(spy.scheduledChains.count, 1)
        let originalWorkEndFireDate = spy.scheduledChains[0][0].fireDate

        clock.advance(by: 20 * 60)
        vm.updateTime()
        vm.reset()

        XCTAssertEqual(spy.scheduledChains.count, 2)
        let newChain = spy.scheduledChains[1]
        XCTAssertEqual(newChain.count, 8)
        XCTAssertEqual(newChain[0].titleKey, "notification.workEnd.title")
        XCTAssertEqual(
            newChain[0].fireDate,
            clock.now().addingTimeInterval(TimeInterval(vm.fullTimeSecond))
        )
        XCTAssertNotEqual(newChain[0].fireDate, originalWorkEndFireDate)
    }

    // 停止中のリセットは通知を予約しない (予約は開始時に行う)
    func testManualResetWhileStoppedDoesNotScheduleChain() {
        let clock = FakeClock()
        let (vm, spy, _, _) = makeViewModel(clock: clock)

        vm.reset()

        XCTAssertTrue(spy.scheduledChains.isEmpty)
    }

    // MARK: - Issue #224: 作業 4 回の後の休憩の終わりで止める

    // 前面のフェーズ切り替えを n 回進める (updateTime が 0 到達で切り替える)
    private func switchPhase(_ vm: TimerViewModel, times: Int) {
        for _ in 0..<times {
            vm.currentTimeSecond = 0
            vm.updateTime()
        }
    }

    func testForegroundStopsAfterFourCycles() {
        let clock = FakeClock()
        let (vm, spy, spyStats, spyAudio) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        switchPhase(vm, times: 7)
        let finishBreakBefore = spyAudio.finishBreakCallCount
        let stopBefore = spyAudio.stopCallCount
        let startBefore = spyAudio.startCallCount
        let startAfterBreakBefore = spyAudio.startAfterBreakCallCount
        let cancelBefore = spy.cancelAllCallCount
        let vibrationBefore = spyAudio.vibrationCallCount

        switchPhase(vm, times: 1)

        XCTAssertFalse(vm.executeState)
        XCTAssertTrue(vm.autoStopped)
        XCTAssertFalse(vm.breakState)
        XCTAssertEqual(vm.currentTimeSecond, vm.fullTimeSecond)
        XCTAssertEqual(spyStats.recordSessionCallCount, 4)
        XCTAssertEqual(spyAudio.finishBreakCallCount, finishBreakBefore + 1)
        XCTAssertEqual(spyAudio.vibrationCallCount, vibrationBefore + 1)
        XCTAssertEqual(spyAudio.stopCallCount, stopBefore)
        XCTAssertEqual(spyAudio.startCallCount, startBefore)
        XCTAssertEqual(spyAudio.startAfterBreakCallCount, startAfterBreakBefore)
        XCTAssertEqual(spy.cancelAllCallCount, cancelBefore + 1)
    }

    func testReconcileStopStartsNoAudioAndNoChain() {
        let clock = FakeClock()
        let (vm, spy, _, spyAudio) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        let startBefore = spyAudio.startCallCount
        let startAfterBreakBefore = spyAudio.startAfterBreakCallCount
        let chainsBefore = spy.scheduledChains.count

        clock.advance(by: 10 * 3600)
        vm.handleWillEnterForeground()

        XCTAssertFalse(vm.executeState)
        XCTAssertTrue(vm.autoStopped)
        XCTAssertEqual(spyAudio.startCallCount, startBefore)
        XCTAssertEqual(spyAudio.startAfterBreakCallCount, startAfterBreakBefore)
        XCTAssertEqual(spy.scheduledChains.count, chainsBefore)
    }

    func testForegroundDoesNotStopBeforeLimit() {
        let clock = FakeClock()
        let (vm, _, _, _) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        switchPhase(vm, times: 7)

        XCTAssertTrue(vm.executeState)
        XCTAssertFalse(vm.autoStopped)
    }

    // 2 周目: 止まった後にスタートすると、また 4 回まで続く
    func testRestartAfterAutoStopRunsFourMoreCycles() {
        let clock = FakeClock()
        let (vm, _, spyStats, _) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        switchPhase(vm, times: 8)
        XCTAssertTrue(vm.autoStopped)

        vm.onPressedTimerButton()
        XCTAssertFalse(vm.autoStopped)
        XCTAssertEqual(vm.completedWorkInRun, 0)
        XCTAssertTrue(vm.executeState)

        switchPhase(vm, times: 8)
        XCTAssertFalse(vm.executeState)
        XCTAssertTrue(vm.autoStopped)
        XCTAssertEqual(spyStats.recordSessionCallCount, 8)
    }

    func testManualResetKeepsRunCount() {
        let clock = FakeClock()
        let (vm, _, _, _) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        switchPhase(vm, times: 3)
        XCTAssertEqual(vm.completedWorkInRun, 2)

        vm.reset()

        XCTAssertEqual(vm.completedWorkInRun, 2)
    }

    // 前面で 2 回数えた後に背面へ回り、戻ったら残り 2 回で止まる
    func testForegroundCountCarriesIntoReconcile() {
        let clock = FakeClock()
        let (vm, _, spyStats, _) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        switchPhase(vm, times: 3)
        XCTAssertEqual(spyStats.recordSessionCallCount, 2)

        clock.advance(by: 10 * 3600)
        vm.handleWillEnterForeground()

        XCTAssertEqual(spyStats.recordSessionCallCount, 4)
        XCTAssertFalse(vm.executeState)
        XCTAssertTrue(vm.autoStopped)
    }

    // 0 時をまたいで戻ったら、各回を実際に終わった日のキーで記録する
    func testReconcileRecordsEachWorkOnItsOwnDate() {
        let midnight = Calendar.current.startOfDay(for: Date())
        // 最初の作業が 0 時の 10 分前に終わるよう、開始を (作業時間 + 10 分) 前に置く
        let clock = FakeClock(start: midnight.addingTimeInterval(-TimeInterval(25 * 60 + 10 * 60)))
        let (vm, _, spyStats, _) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        clock.advance(by: 10 * 3600)
        vm.handleWillEnterForeground()

        let yesterdayKey = DateManager.convertTimeToString(time: midnight.addingTimeInterval(-600))
        let todayKey = DateManager.convertTimeToString(time: midnight.addingTimeInterval(1))
        XCTAssertEqual(spyStats.recordedTodays.count, 4)
        XCTAssertEqual(spyStats.recordedTodays.first, yesterdayKey)
        XCTAssertEqual(Array(spyStats.recordedTodays.dropFirst()), [String](repeating: todayKey, count: 3))
    }

    // 最後の休憩の途中で画面を消し、休憩の終わりの後に戻る: 5 回目の作業は数えず、音もバイブも増やさない
    func testForegroundAfterFourthWorkDuringBreakStopsWithoutExtraRecord() {
        let clock = FakeClock()
        let (vm, _, spyStats, spyAudio) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        switchPhase(vm, times: 7)
        let finishBreakBefore = spyAudio.finishBreakCallCount
        let vibrationBefore = spyAudio.vibrationCallCount

        clock.advance(by: TimeInterval(vm.fullBreakTimeSecond + 3600))
        vm.handleWillEnterForeground()

        XCTAssertFalse(vm.executeState)
        XCTAssertTrue(vm.autoStopped)
        XCTAssertEqual(spyStats.recordSessionCallCount, 4)
        XCTAssertEqual(spyAudio.finishBreakCallCount, finishBreakBefore)
        XCTAssertEqual(spyAudio.vibrationCallCount, vibrationBefore)
    }

    // 金曜 20:00 にスタートして止め忘れ、2 日半後に戻る: 4 回とも金曜の記録だが、画面は今日の値 (連続 0・今日 0)
    func testForegroundDaysLaterShowsTodaysValuesNotStoredStreak() throws {
        let friday = try XCTUnwrap(Calendar.current.date(
            byAdding: .day, value: -4, to: Calendar.current.startOfDay(for: Date())))
        let fridayKey = DateManager.convertTimeToString(time: friday)
        let clock = FakeClock(start: friday.addingTimeInterval(20 * 3600))
        let (vm, _, spyStats, _) = makeViewModel(clock: clock)
        spyStats.stubLoadResult = SessionStats(
            dailyCount: [fridayKey: 4],
            totalCount: 20,
            currentStreak: 5,
            longestStreak: 5,
            lastSessionDate: fridayKey
        )

        vm.onPressedTimerButton()
        clock.advance(by: 60 * 3600)
        vm.handleWillEnterForeground()

        XCTAssertEqual(spyStats.recordSessionCallCount, 4)
        XCTAssertEqual(vm.currentStreak, 0, "最後の記録は 2 日以上前なので連続は途切れている")
        XCTAssertEqual(vm.todaysCount, 0, "今日の回はまだ無い")
    }

    func testRescheduleAfterTwoWorksSchedulesRemainingOnly() {
        let clock = FakeClock()
        let (vm, spy, _, _) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        switchPhase(vm, times: 3)

        let chain = spy.scheduledChains.last
        XCTAssertEqual(chain?.count, 5)
        XCTAssertEqual(chain?.last?.titleKey, "notification.autoStop.title")
    }

    func testRescheduleAfterFourWorksSchedulesOnlyAutoStop() {
        let clock = FakeClock()
        let (vm, spy, _, _) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        switchPhase(vm, times: 7)

        let chain = spy.scheduledChains.last
        XCTAssertEqual(chain?.count, 1)
        XCTAssertEqual(chain?.first?.titleKey, "notification.autoStop.title")
    }
}

// MARK: - 前面に戻ったときに作業の音を鳴らし直す (#258)

extension TimerNotificationIntegrationTests {
    // 同じフェーズのまま戻る → 鳴らし直す入口だけを呼ぶ (start() はアラームを止めるので呼ばない)。2 回戻れば 2 回呼ぶ
    func testForegroundWithoutCrossingResumesWorkingSound() {
        let clock = FakeClock()
        let (vm, _, _, spyAudio) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        spyAudio.resetCalls()
        clock.advance(by: 60)
        vm.handleWillEnterForeground()
        XCTAssertEqual(spyAudio.calls, ["resumeWorkingSoundIfNeeded"])

        clock.advance(by: 60)
        vm.handleWillEnterForeground()
        XCTAssertEqual(spyAudio.calls, ["resumeWorkingSoundIfNeeded", "resumeWorkingSoundIfNeeded"])
    }

    // 止まっているときは呼ばない
    func testForegroundWhileStoppedDoesNotResumeWorkingSound() {
        let clock = FakeClock()
        let (vm, _, _, spyAudio) = makeViewModel(clock: clock)

        clock.advance(by: 3600)
        vm.handleWillEnterForeground()

        XCTAssertEqual(spyAudio.resumeWorkingSoundCallCount, 0)
    }

    // フェーズをまたいで戻ったときは、今までどおり stop / start の張り直しだけ
    func testForegroundAfterWorkEndDoesNotCallResume() {
        let clock = FakeClock()
        let (vm, _, _, spyAudio) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        spyAudio.resetCalls()
        clock.advance(by: TimeInterval(vm.fullTimeSecond + 10))
        vm.handleWillEnterForeground()

        XCTAssertEqual(spyAudio.calls, ["stop"])
    }

    // 作業中に離れ、戻ったら自動停止していた → 音の管理にも止めたことを伝える
    // (伝えないと「鳴らしているはず」が残り、止まっているのに割り込みの終わりで作業の音が鳴る)
    func testForegroundAutoStopTellsAudioManagerToStop() {
        let clock = FakeClock()
        let (vm, _, _, spyAudio) = makeViewModel(clock: clock)

        vm.onPressedTimerButton()
        spyAudio.resetCalls()
        clock.advance(by: 10 * 3600)
        vm.handleWillEnterForeground()

        XCTAssertTrue(vm.autoStopped)
        XCTAssertEqual(spyAudio.calls, ["stop"])
    }
}
