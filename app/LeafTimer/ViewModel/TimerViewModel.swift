import Foundation
import UIKit

class TimerViewModel: ObservableObject {
    // MARK: - Dependency Injection

    var timerManager: TimerManager
    var audioManager: AudioManager
    var userDefaultWrapper: UserDefaultsWrapper
    private var sessionStatsRepository: SessionStatsRepository
    var reviewPolicy: ReviewRequestPolicy
    var reviewRequester: ReviewRequesting
    var notificationScheduler: NotificationScheduler
    private let analytics: AnalyticsLogging

    // MARK: - Observed Parameter

    @Published
    var fullTimeSecond: Int
    @Published
    var fullBreakTimeSecond: Int

    @Published
    var currentTimeSecond: Int
    @Published
    var executeState: Bool

    @Published
    var breakState: Bool
    @Published
    var vibration: Bool
    @Published
    var todaysCount: Int
    @Published
    var currentStreak: Int
    @Published
    var longestStreak: Int

    // Issue #224: スタートしてから数えた作業の回数 (手動の reset では戻さない)
    private(set) var completedWorkInRun = 0
    // Issue #224: 作業 4 回の後の休憩の終わりで自動で止まったとき true (スタートで false)
    @Published
    private(set) var autoStopped = false

    private var isFirstOpen = true

    // Issue #56: 壁時計基準の残り時間補正。
    // tick 発火回数に頼らず、終了予定時刻との差分で残り時間を再計算する。
    private let now: () -> Date
    private var endDate: Date?

    // MARK: - Initialization

    init(
        timerManager: TimerManager,
        audioManager: AudioManager,
        userDefaultWrapper: UserDefaultsWrapper,
        sessionStatsRepository: SessionStatsRepository,
        reviewPolicy: ReviewRequestPolicy = ThresholdReviewRequestPolicy(),
        reviewRequester: ReviewRequesting = StoreKitReviewRequester(),
        notificationScheduler: NotificationScheduler = DefaultNotificationScheduler(),
        analytics: AnalyticsLogging = DisabledAnalyticsLogger(),
        now: @escaping () -> Date = { Date() }
    ) {
        self.timerManager = timerManager
        self.audioManager = audioManager
        self.userDefaultWrapper = userDefaultWrapper
        self.sessionStatsRepository = sessionStatsRepository
        self.reviewPolicy = reviewPolicy
        self.reviewRequester = reviewRequester
        self.notificationScheduler = notificationScheduler
        self.analytics = analytics
        self.now = now

        fullTimeSecond = 25 * 60
        currentTimeSecond = 25 * 60
        executeState = false

        fullBreakTimeSecond = 5 * 60
        breakState = false

        vibration = true

        todaysCount = 0
        currentStreak = 0
        longestStreak = 0

        loadCount()

        // Set default settings on first launch only
        if userDefaultWrapper.loadData(key: UserDefaultItem.hasLaunchedBefore.rawValue) == 0 {
            // Issue #223: hasLaunchedBefore は v1.4 で入ったため、v1.3 以前から上げた人もここを通る。
            // その人が選んだ値を上書きしないよう、未保存のキーにだけ既定値を書く。
            saveDefaultIfAbsent(UserDefaultItem.workingSound, value: 0)
            saveDefaultIfAbsent(UserDefaultItem.breakSound, value: 0)
            saveDefaultIfAbsent(UserDefaultItem.workingTime, value: ItemValue.defaultWorkingTimeIndex)
            saveDefaultIfAbsent(UserDefaultItem.breakTime, value: ItemValue.defaultBreakTimeIndex)
            if !userDefaultWrapper.hasValue(key: UserDefaultItem.vibration.rawValue) {
                userDefaultWrapper.saveData(key: UserDefaultItem.vibration.rawValue, value: true)
            }
            userDefaultWrapper.saveData(key: UserDefaultItem.hasLaunchedBefore.rawValue, value: 1)
        }

        // Issue #120: 稼働状態は復元しない (spec スコープ外) ため、cold start 時点で
        // 旧プロセスが予約した通知チェーンは常に stale。起動時に掃除する。
        notificationScheduler.cancelAll()

        // Issue #54: suspend 中に跨いだフェーズを復帰時にリコンサイルする
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(willEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )

        // Issue #212: 前面のまま 0 時をまたいだら「今日 N」「連続 N」を読み直す
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(significantTimeChange),
            name: UIApplication.significantTimeChangeNotification,
            object: nil
        )
    }

    // MARK: - Methods

    func onPressedTimerButton() {
        switch executeState {
        case false:
            completedWorkInRun = 0
            autoStopped = false
            executeState = true
            endDate = now().addingTimeInterval(TimeInterval(currentTimeSecond))
            timerManager.start(target: self)
            notificationScheduler.requestAuthorizationIfNeeded()
            rescheduleNotifications()
            UIApplication.shared.isIdleTimerDisabled = true

            if !breakState {
                audioManager.start()
            }
            analytics.log(breakState ? .breakStart : .focusStart)

        case true:
            analytics.log(manualStopEvent)
            stopRunning()
            audioManager.stop()
        }
    }

    // Issue #268: 手で止めたときのイベント (自動停止では送らない)
    private var manualStopEvent: AnalyticsEvent {
        // 途中で作業時間の設定を短くすると差が負になりうるので 0 で止める
        breakState ? .breakSkip : .focusCancel(elapsedSeconds: max(0, fullTimeSecond - currentTimeSecond))
    }

    private func logPhaseChanges(fromBreak: Bool, completedWorkCount: Int, stopped: Bool = false) {
        AnalyticsEvent.phaseChanges(
            fromBreak: fromBreak,
            completedWorkCount: completedWorkCount,
            toBreak: breakState,
            stopped: stopped
        ).forEach(analytics.log)
    }

    // 手で止める処理と自動停止で共通の部分。音の扱いは呼び出し側に残す
    private func stopRunning() {
        executeState = false
        endDate = nil
        timerManager.stop()
        notificationScheduler.cancelAll()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    // Issue #224: 自動停止後の状態 (次のスタートは新しい作業から)
    private func autoStop() {
        stopRunning()
        breakState = false
        currentTimeSecond = fullTimeSecond
        autoStopped = true
    }

    func reset() {
        if breakState {
            currentTimeSecond = fullBreakTimeSecond
        } else {
            currentTimeSecond = fullTimeSecond
        }

        // 稼働中のリセット (phase 切替 / 手動リセット) では
        // 新しい残り時間で endDate を張り直す (Issue #56)。
        // 予約済みの通知チェーンも新しい endDate で引き直す (Issue #205)
        if executeState {
            endDate = now().addingTimeInterval(TimeInterval(currentTimeSecond))
            rescheduleNotifications()
        }
    }

    func openScreen() {
        if isFirstOpen {
            if breakState {
                currentTimeSecond = fullBreakTimeSecond
            } else {
                currentTimeSecond = fullTimeSecond
            }

            isFirstOpen = false
        }
    }

    @objc func updateTime() {
        if currentTimeSecond == 0 {
            if vibration {
                audioManager.vibration()
            }

            // 作業 4 回の後の休憩の終わり: 5 回目は始めず止める。
            // audioManager.stop() は終わりの音も止めるので呼ばない (finishBreak が作業の音を止める)
            if breakState && completedWorkInRun >= AutoStopPolicy.workLimit {
                audioManager.finishBreak()
                autoStop()
                return
            }

            switchBreakState()
            reset() // endDate と通知チェーンの張り直しを含む

            return
        }

        if let endDate {
            // 発火抜けがあっても endDate との差分で自己補正する (Issue #56)
            currentTimeSecond = max(0, Int(endDate.timeIntervalSince(now()).rounded()))
        } else {
            // endDate 未設定 (タイマー非稼働で直接呼ばれた場合) は従来挙動
            currentTimeSecond -= 1
        }
    }

    func switchBreakState() {
        if breakState {
            breakState = false
            audioManager.finishBreak()
            audioManager.startAfterBreak() // #240: start() だと鳴ったばかりのアラームを止める
            logPhaseChanges(fromBreak: true, completedWorkCount: 0)
        } else {
            breakState = true
            audioManager.finish()
            countWork()
            logPhaseChanges(fromBreak: false, completedWorkCount: 1)
        }
    }

    // Issue #54: 現在の endDate / フェーズから自動で止まる時点までの通知チェーンを予約し直す
    private func rescheduleNotifications() {
        guard executeState, let endDate else { return }
        let entries = NotificationChainBuilder.build(
            endDate: endDate,
            breakState: breakState,
            workDuration: fullTimeSecond,
            breakDuration: fullBreakTimeSecond,
            completedWorkSoFar: completedWorkInRun
        )
        notificationScheduler.scheduleChain(entries: entries)
    }

    @objc private func willEnterForeground() {
        handleWillEnterForeground()
    }

    @objc private func significantTimeChange() {
        handleSignificantTimeChange()
    }

    // Issue #212: 前面のまま 0 時をまたいだら「今日 N」「連続 N」を読み直す (記録はしない)。
    // 読み直すだけなので、稼働中かどうかで分けない。
    func handleSignificantTimeChange() {
        loadCount()
    }

    // Issue #54: suspend 中に跨いだフェーズを壁時計から一括反映する。
    // audio 生存でバックグラウンド稼働し続けた場合は updateTime が進行済みのため
    // 跨ぎゼロ (no-op) になり二重カウントしない。
    func handleWillEnterForeground() {
        // Issue #206: 停止中に日付をまたいで戻った場合も「今日 N」「連続 N」を今日の値に読み直す
        loadCount()

        guard executeState, let endDate else { return }

        let result = PhaseReconciler.reconcile(
            endDate: endDate,
            breakState: breakState,
            workDuration: fullTimeSecond,
            breakDuration: fullBreakTimeSecond,
            now: now(),
            completedWorkSoFar: completedWorkInRun
        )

        let crossed = result.completedWorkCount > 0 || result.breakState != breakState || result.stopped
        guard crossed else {
            currentTimeSecond = result.remainingSeconds
            // #258: 割り込みで止まった作業の音を鳴らし直す。休憩中は AudioManager 側のフラグで鳴らない
            audioManager.resumeWorkingSoundIfNeeded()
            return
        }

        // 0 時をまたぐ場合に備え、各回を実際に終わった日で数える
        for endedAt in result.completedWorkEndDates {
            countWork(at: endedAt)
        }

        // 背面で最後の通知が届いているので、音・バイブは鳴らさず止める
        if result.stopped {
            // #258: 鳴らすものは無いが、AudioManager の「作業の音を鳴らしているはず」を下ろす
            audioManager.stop()
            let wasBreak = breakState
            autoStop()
            logPhaseChanges(fromBreak: wasBreak, completedWorkCount: result.completedWorkCount, stopped: true)
            return
        }

        let wasBreak = breakState
        breakState = result.breakState
        logPhaseChanges(fromBreak: wasBreak, completedWorkCount: result.completedWorkCount)
        currentTimeSecond = result.remainingSeconds
        self.endDate = result.newEndDate

        // suspend 中に audio は止まっているので新フェーズに合わせて張り直す
        if breakState {
            audioManager.stop()
        } else {
            audioManager.start()
        }

        rescheduleNotifications()
    }

    private func saveDefaultIfAbsent(_ item: UserDefaultItem, value: Int) {
        guard !userDefaultWrapper.hasValue(key: item.rawValue) else { return }
        userDefaultWrapper.saveData(key: item.rawValue, value: value)
    }

    func read(item: String) -> Int {
        userDefaultWrapper.loadData(key: item)
    }

    func readData() {
        // Issue #223: 変更前の今のフェーズの長さ。止まっていて残り時間がこれと同じなら未開始とみなす
        let previousPhaseSecond = breakState ? fullBreakTimeSecond : fullTimeSecond

        fullTimeSecond = ItemValue
            .workingTimeList[read(item: UserDefaultItem.workingTime.rawValue)]
        fullBreakTimeSecond = ItemValue
            .breakTimeList[read(item: UserDefaultItem.breakTime.rawValue)]

        // 未開始なら新しい長さを残り時間にすぐ反映する。一時停止中・稼働中は残り時間を保つ
        if !executeState && currentTimeSecond == previousPhaseSecond {
            currentTimeSecond = breakState ? fullBreakTimeSecond : fullTimeSecond
        }

        vibration = userDefaultWrapper.loadData(key: UserDefaultItem.vibration.rawValue)

        let selectedSound = read(item: UserDefaultItem.workingSound.rawValue)
        audioManager.setUp(workingSound: ItemValue.soundListFileName[selectedSound])

        if executeState {
            if !breakState {
                audioManager.start()
            }
        }

        // 稼働中に設定画面から戻った場合、旧 duration で予約済みの
        // チェーン 2 件目以降を新 duration で引き直す (Issue #54 I-1)
        rescheduleNotifications()
    }

    func countWork() {
        countWork(at: now())
    }

    func countWork(at date: Date) {
        completedWorkInRun += 1
        let stats = sessionStatsRepository.recordSession(today: DateManager.convertTimeToString(time: date))

        // 画面の「今日 N」は今日のキーで読む (前日の回を一括で記録しても今日の値を出す)
        let today = DateManager.convertTimeToString(time: now())
        todaysCount = stats.dailyCount[today] ?? 0
        currentStreak = stats.streak(asOf: today)
        longestStreak = stats.longestStreak

        // Legacy: requestReviewIfNeeded が `totalPomodoroCount` 単独 key に依存しているため
        // dual write を維持。Migration で初期同期済み、ここでも +1 を反映。
        let totalCount = userDefaultWrapper.loadData(
            key: UserDefaultItem.totalPomodoroCount.rawValue
        ) + 1
        userDefaultWrapper.saveData(
            key: UserDefaultItem.totalPomodoroCount.rawValue,
            value: totalCount
        )

        requestReviewIfNeeded(totalCount: totalCount)
    }

    private func requestReviewIfNeeded(totalCount: Int) {
        let lastRequested: Int = userDefaultWrapper.loadData(
            key: UserDefaultItem.lastReviewRequestedCount.rawValue
        )
        guard reviewPolicy.shouldRequest(
            totalCount: totalCount, lastRequestedCount: lastRequested
        ) else { return }

        // Issue #128: 到達経路は (A) Timer コールバック (DefaultTimerManager が
        // DispatchQueue.main.async で発火) と (B) willEnterForegroundNotification
        // (UIKit が main thread で post) の 2 経路のみで、常に main thread。
        // TimerViewModel 全体の actor 隔離は #69 (@Observable 移行) で行うため、
        // ここでは境界 1 箇所の assumeIsolated に留める。
        let requested = MainActor.assumeIsolated {
            reviewRequester.requestReview()
        }
        // #246: 前面で操作できる scene が無く依頼できなかった回は記録しない。次に前面で数えた回で依頼する
        guard requested else { return }
        userDefaultWrapper.saveData(
            key: UserDefaultItem.lastReviewRequestedCount.rawValue,
            value: totalCount
        )
    }

    func loadCount(today: String = DateManager.getToday()) {
        let stats = sessionStatsRepository.load()
        todaysCount = stats.dailyCount[today] ?? 0
        // Issue #206: 最後の記録が今日・昨日でなければ途切れているので 0 を表示する
        currentStreak = stats.streak(asOf: today)
        longestStreak = stats.longestStreak
    }

    // MARK: - Navigation

    // HistoryView の ViewModel は単一インスタンスを保持する。
    // タイマー稼働中は currentTimeSecond の @Published 更新で TimerView.body が毎秒
    // 再評価され、eager NavigationLink の destination が作り直される。その都度
    // HistoryViewModel を新規生成すると load() 済みの内容が空 VM に差し替わり、
    // 履歴が 0 表示に戻る (Issue #40)。lazy var で同一インスタンスを渡し続けることで
    // 再描画に耐え、再ナビゲーション時は HistoryView.onAppear の load() が最新化する。
    lazy var historyViewModel = HistoryViewModel(repository: sessionStatsRepository)
}
