import XCTest

/// 実機（や Simulator）で動かす確認用の UI テスト (#228)。`LeafTimerDeviceChecks` scheme からだけ回す。
final class DeviceCheckUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = [
            "-hasSeenOnboarding", "YES", "-HideAds",
            "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"
        ]
        // ATT などのシステム許可ダイアログは「許可しない」側を押す
        addUIInterruptionMonitor(withDescription: "System permission") { alert in
            for label in ["トラッキングしないように要求", "Ask App Not to Track", "許可しない", "Don’t Allow", "Don't Allow"] {
                let button = alert.buttons[label]
                if button.exists {
                    button.tap()
                    return true
                }
            }
            return false
        }
    }

    /// 画面上端（ボタンの無い所）を押す。app.tap() は中央を押してタイマーを開始してしまう
    private func tapSafeSpot() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).tap()
    }

    private func attach(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func remainingTimeValue() -> String {
        let element = app.descendants(matching: .any)["timer.remainingTime"].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 15), "timer.remainingTime が見つからない")
        return (element.value as? String) ?? ""
    }

    /// #223: 停止中に作業時間を変えると、残り時間がすぐ変わる
    func testChangingWorkTimeWhileStoppedUpdatesRemaining() {
        app.launch()
        tapSafeSpot() // 起動直後に出るダイアログを interruption monitor に処理させる
        attach("1-launched")
        // 表示は 25:00。XCUITest の .value は読み上げ用の文字列（停止中は秒を省いた "25分"）
        XCTAssertEqual(remainingTimeValue(), "25分")

        let settings = app.descendants(matching: .any)["timer.settingsButton"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        attach("2-settings")

        let picker = app.descendants(matching: .any)["settings.workingTimePicker"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        picker.tap()
        attach("3-picker-open")

        let option = app.buttons["30分"].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 10), "メニューに 30分 が出ない")
        option.tap()
        attach("4-picked-30")

        let done = app.descendants(matching: .any)["settings.doneButton"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        done.tap()
        attach("5-back-to-timer")

        XCTAssertEqual(remainingTimeValue(), "30分")
    }

    /// #216: 評価ボタンで App Store が開く（実機のみ）
    func testReviewButtonOpensAppStore() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("Simulator には App Store が無い")
        #else
        app.launch()
        tapSafeSpot()
        let settings = app.descendants(matching: .any)["timer.settingsButton"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()

        let review = app.descendants(matching: .any)["settings.reviewAppButton"].firstMatch
        if !review.waitForExistence(timeout: 5) {
            app.swipeUp()
        }
        XCTAssertTrue(review.waitForExistence(timeout: 10), "settings.reviewAppButton が見つからない")
        review.tap()

        let store = XCUIApplication(bundleIdentifier: "com.apple.AppStore")
        let opened = store.wait(for: .runningForeground, timeout: 15)
        attach("review-after-tap")
        XCTAssertTrue(opened, "App Store が前面に来なかった（何が開いたかはスクショを見る）")
        #endif
    }
}
