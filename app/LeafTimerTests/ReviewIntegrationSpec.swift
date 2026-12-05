import Quick
import Nimble

@testable import LeafTimer

class ReviewIntegrationSpec: QuickSpec {
    // swiftlint:disable:next function_body_length
    override class func spec() {
        describe("TimerViewModel review request integration") {
            it("does not request review when totalPomodoroCount stays under the first threshold") {
                let spyTimerManager = SpyTimerManager()
                let spyAudioManager = SpyAudioManager()
                let mockUserDefaultWrapper = MockUserDefaultWrapper()
                let mockReviewRequester = MockReviewRequester()
                mockUserDefaultWrapper.setValue(
                    for: UserDefaultItem.totalPomodoroCount.rawValue, value: 3
                )
                let timerViewModel = TimerViewModel(
                    timerManager: spyTimerManager,
                    audioManager: spyAudioManager,
                    userDefaultWrapper: mockUserDefaultWrapper,
                    sessionStatsRepository: SpySessionStatsRepository(),
                    reviewPolicy: ThresholdReviewRequestPolicy(),
                    reviewRequester: mockReviewRequester
                )

                // When: ワーク完了 (3 → 4)
                timerViewModel.breakState = false
                timerViewModel.switchBreakState()

                // Then
                expect(mockReviewRequester.requestReviewCallCount) == 0
            }

            it("requests review when totalPomodoroCount crosses the first threshold (4 -> 5)") {
                let spyTimerManager = SpyTimerManager()
                let spyAudioManager = SpyAudioManager()
                let mockUserDefaultWrapper = MockUserDefaultWrapper()
                let mockReviewRequester = MockReviewRequester()
                mockUserDefaultWrapper.setValue(
                    for: UserDefaultItem.totalPomodoroCount.rawValue, value: 4
                )
                mockUserDefaultWrapper.setValue(
                    for: UserDefaultItem.lastReviewRequestedCount.rawValue, value: 0
                )
                let timerViewModel = TimerViewModel(
                    timerManager: spyTimerManager,
                    audioManager: spyAudioManager,
                    userDefaultWrapper: mockUserDefaultWrapper,
                    sessionStatsRepository: SpySessionStatsRepository(),
                    reviewPolicy: ThresholdReviewRequestPolicy(),
                    reviewRequester: mockReviewRequester
                )

                // When: ワーク完了 (4 → 5)
                timerViewModel.breakState = false
                timerViewModel.switchBreakState()

                // Then
                expect(mockReviewRequester.requestReviewCallCount) == 1
            }

            it("does not request review again on subsequent pomodoros within the same threshold range (5 -> 6)") {
                let spyTimerManager = SpyTimerManager()
                let spyAudioManager = SpyAudioManager()
                let mockUserDefaultWrapper = MockUserDefaultWrapper()
                let mockReviewRequester = MockReviewRequester()
                mockUserDefaultWrapper.setValue(
                    for: UserDefaultItem.totalPomodoroCount.rawValue, value: 5
                )
                mockUserDefaultWrapper.setValue(
                    for: UserDefaultItem.lastReviewRequestedCount.rawValue, value: 5
                )
                let timerViewModel = TimerViewModel(
                    timerManager: spyTimerManager,
                    audioManager: spyAudioManager,
                    userDefaultWrapper: mockUserDefaultWrapper,
                    sessionStatsRepository: SpySessionStatsRepository(),
                    reviewPolicy: ThresholdReviewRequestPolicy(),
                    reviewRequester: mockReviewRequester
                )

                // When: ワーク完了 (5 → 6)
                timerViewModel.breakState = false
                timerViewModel.switchBreakState()

                // Then
                expect(mockReviewRequester.requestReviewCallCount) == 0
            }

            it("updates lastReviewRequestedCount after requesting a review") {
                let spyTimerManager = SpyTimerManager()
                let spyAudioManager = SpyAudioManager()
                let mockUserDefaultWrapper = MockUserDefaultWrapper()
                let mockReviewRequester = MockReviewRequester()
                mockUserDefaultWrapper.setValue(
                    for: UserDefaultItem.totalPomodoroCount.rawValue, value: 4
                )
                mockUserDefaultWrapper.setValue(
                    for: UserDefaultItem.lastReviewRequestedCount.rawValue, value: 0
                )
                let timerViewModel = TimerViewModel(
                    timerManager: spyTimerManager,
                    audioManager: spyAudioManager,
                    userDefaultWrapper: mockUserDefaultWrapper,
                    sessionStatsRepository: SpySessionStatsRepository(),
                    reviewPolicy: ThresholdReviewRequestPolicy(),
                    reviewRequester: mockReviewRequester
                )

                // When: ワーク完了 (4 → 5)
                timerViewModel.breakState = false
                timerViewModel.switchBreakState()

                // Then: lastReviewRequestedCount が 5 に更新されている
                let saved: Int = mockUserDefaultWrapper.loadData(
                    key: UserDefaultItem.lastReviewRequestedCount.rawValue
                )
                expect(saved) == 5
            }

            // #246: 前面で操作できる scene が無く依頼できなかった回は「依頼済み」にしない
            it("does not update lastReviewRequestedCount when the review could not be requested") {
                let spyTimerManager = SpyTimerManager()
                let spyAudioManager = SpyAudioManager()
                let mockUserDefaultWrapper = MockUserDefaultWrapper()
                let mockReviewRequester = MockReviewRequester()
                mockUserDefaultWrapper.setValue(
                    for: UserDefaultItem.totalPomodoroCount.rawValue, value: 4
                )
                mockUserDefaultWrapper.setValue(
                    for: UserDefaultItem.lastReviewRequestedCount.rawValue, value: 0
                )
                let timerViewModel = TimerViewModel(
                    timerManager: spyTimerManager,
                    audioManager: spyAudioManager,
                    userDefaultWrapper: mockUserDefaultWrapper,
                    sessionStatsRepository: SpySessionStatsRepository(),
                    reviewPolicy: ThresholdReviewRequestPolicy(),
                    reviewRequester: mockReviewRequester
                )
                mockReviewRequester.requestReviewResult = false

                // When: ワーク完了 (4 → 5) だが依頼は出せなかった
                timerViewModel.breakState = false
                timerViewModel.switchBreakState()

                // Then: 依頼は試したが、lastReviewRequestedCount は 0 のまま
                let saved: Int = mockUserDefaultWrapper.loadData(
                    key: UserDefaultItem.lastReviewRequestedCount.rawValue
                )
                expect(mockReviewRequester.requestReviewCallCount) == 1
                expect(saved) == 0
            }

            it("requests again on the next count after a review could not be requested (5 -> 6)") {
                let spyTimerManager = SpyTimerManager()
                let spyAudioManager = SpyAudioManager()
                let mockUserDefaultWrapper = MockUserDefaultWrapper()
                let mockReviewRequester = MockReviewRequester()
                mockUserDefaultWrapper.setValue(
                    for: UserDefaultItem.totalPomodoroCount.rawValue, value: 4
                )
                mockUserDefaultWrapper.setValue(
                    for: UserDefaultItem.lastReviewRequestedCount.rawValue, value: 0
                )
                let timerViewModel = TimerViewModel(
                    timerManager: spyTimerManager,
                    audioManager: spyAudioManager,
                    userDefaultWrapper: mockUserDefaultWrapper,
                    sessionStatsRepository: SpySessionStatsRepository(),
                    reviewPolicy: ThresholdReviewRequestPolicy(),
                    reviewRequester: mockReviewRequester
                )
                mockReviewRequester.requestReviewResult = false

                // When: 5 回目は依頼を出せず、6 回目は出せた
                timerViewModel.breakState = false
                timerViewModel.switchBreakState()
                mockReviewRequester.requestReviewResult = true
                timerViewModel.breakState = false
                timerViewModel.switchBreakState()

                // Then: 6 回目で依頼し、6 を保存する
                let saved: Int = mockUserDefaultWrapper.loadData(
                    key: UserDefaultItem.lastReviewRequestedCount.rawValue
                )
                expect(mockReviewRequester.requestReviewCallCount) == 2
                expect(saved) == 6
            }
        }
    }
}
