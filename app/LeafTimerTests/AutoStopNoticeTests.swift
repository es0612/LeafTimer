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

    private func makeAutoStoppedViewModel() -> TimerViewModel {
        let vm = makeViewModel()
        vm.onPressedTimerButton()
        for _ in 0..<8 {
            vm.currentTimeSecond = 0
            vm.updateTime()
        }
        XCTAssertTrue(vm.autoStopped)
        return vm
    }

    // 文字がアクセシビリティサイズのときは出さない (SE x AX5 で枠に収まらないため)。
    // ViewInspector 0.10.3 では dynamicTypeSize を TimerView の @Environment に注入できなかった
    // (.environment(\.dynamicTypeSize, .accessibility5) を付けても body は既定サイズで評価される)
    // ため、#113 の StatChip.usesVerticalLayout と同じく条件を static 関数に出して検証する
    func testNoticeHiddenOnAccessibilitySizeAfterAutoStop() {
        XCTAssertFalse(TimerView.showsAutoStopNotice(autoStopped: true, dynamicTypeSize: .accessibility1))
        XCTAssertFalse(TimerView.showsAutoStopNotice(autoStopped: true, dynamicTypeSize: .accessibility5))
    }

    func testNoticeShownOnXXXLargeAfterAutoStop() {
        XCTAssertTrue(TimerView.showsAutoStopNotice(autoStopped: true, dynamicTypeSize: .xxxLarge))
        XCTAssertTrue(TimerView.showsAutoStopNotice(autoStopped: true, dynamicTypeSize: .large))
    }

    func testNoticeHiddenWhileNotAutoStoppedAtAnySize() {
        XCTAssertFalse(TimerView.showsAutoStopNotice(autoStopped: false, dynamicTypeSize: .large))
        XCTAssertFalse(TimerView.showsAutoStopNotice(autoStopped: false, dynamicTypeSize: .accessibility5))
    }

    func testNoticeHiddenAfterRestart() {
        let vm = makeAutoStoppedViewModel()

        vm.onPressedTimerButton()

        XCTAssertFalse(vm.autoStopped)
        XCTAssertThrowsError(try makeTimerView(vm).body.inspect().find(viewWithAccessibilityIdentifier: noticeID))
    }
}
