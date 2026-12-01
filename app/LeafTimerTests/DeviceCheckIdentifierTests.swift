import XCTest
import ViewInspector
import SwiftUI
@testable import LeafTimer

/// Issue #228: 実機の UI テストが言語に依らず操作できるよう、識別子を足した。
final class DeviceCheckIdentifierTests: XCTestCase {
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

    private func makeSettingViewModel() -> SettingViewModel {
        SettingViewModel(userDefaultWrapper: LocalUserDefaultsWrapper())
    }

    func testTimerViewHasSettingsButtonAndRemainingTimeIdentifiers() throws {
        let view = TimerView(timerViewModel: makeViewModel(), settingViewModel: makeSettingViewModel())
        let inspected = try view.body.inspect()

        XCTAssertNoThrow(try inspected.find(viewWithAccessibilityIdentifier: "timer.settingsButton"))
        XCTAssertNoThrow(try inspected.find(viewWithAccessibilityIdentifier: "timer.remainingTime"))
    }

    func testSettingsHasWorkingTimePickerReviewAndDoneIdentifiers() throws {
        let vm = makeSettingViewModel()
        let timerSection = try TimerSettingsSection(viewModel: vm).inspect()
        XCTAssertNoThrow(try timerSection.find(viewWithAccessibilityIdentifier: "settings.workingTimePicker"))

        let aboutSection = try AboutSettingsSection(viewModel: vm).inspect()
        XCTAssertNoThrow(try aboutSection.find(viewWithAccessibilityIdentifier: "settings.reviewAppButton"))

        let settings = try EnhancedSettingView(settingViewModel: vm).inspect()
        XCTAssertNoThrow(try settings.find(viewWithAccessibilityIdentifier: "settings.doneButton"))
    }
}
