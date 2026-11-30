import XCTest
import ViewInspector
import SwiftUI
@testable import LeafTimer

/// Issue #224: 自動で止めたとき、タイマー画面に 1 行だけ理由を出す。
final class AutoStopNoticeTests: XCTestCase {
    private let noticeID = "timer.autoStopNotice"

    private func makeViewModel() -> TimerViewModel {
        TimerViewModel(
            timerManager: SpyTimerManager(),
            audioManager: SpyAudioManager(),
            userDefaultWrapper: MockUserDefaultWrapper(),
            sessionStatsRepository: SpySessionStatsRepository(),
            reviewRequester: MockReviewRequester(),
            notificationScheduler: SpyNotificationScheduler()
        )
    }

    private func makeTimerView(_ viewModel: TimerViewModel) -> TimerView {
        TimerView(
            timerViewModel: viewModel,
            settingViewModel: SettingViewModel(userDefaultWrapper: LocalUserDefaultsWrapper())
        )
    }

    func testNoticeHiddenWhileNotAutoStopped() throws {
        let view = makeTimerView(makeViewModel())

        XCTAssertThrowsError(try view.body.inspect().find(viewWithAccessibilityIdentifier: noticeID))
    }

    func testNoticeShownAfterAutoStop() throws {
        let vm = makeViewModel()
        vm.onPressedTimerButton()
        for _ in 0..<8 {
            vm.currentTimeSecond = 0
            vm.updateTime()
        }
        XCTAssertTrue(vm.autoStopped)

        let notice = try makeTimerView(vm).body.inspect().find(viewWithAccessibilityIdentifier: noticeID)

        XCTAssertEqual(
            try notice.text().string(),
            NSLocalizedString("timer.autoStop.message", comment: "")
        )
    }
}
