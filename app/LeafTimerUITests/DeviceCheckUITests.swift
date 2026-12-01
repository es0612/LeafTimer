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
        // 保険（2 本目）。ATT などの許可ダイアログが操作中に出たら拒否側を押す
        addUIInterruptionMonitor(withDescription: "System permission") { alert in
            let button = alert.buttons.matching(Self.denyButtonPredicate).firstMatch
            if button.exists {
                button.tap()
                return true
            }
            return false
        }
    }

    /// 押すのは「拒否」側だけ。位置での fallback はしない（許可側が先頭のダイアログがあるため）。
    /// ATT の実ボタン名は ja `アプリにトラッキングしないように要求` / en `Ask App Not to Track`
    private static let denyButtonPredicate = NSPredicate(
        format: "label CONTAINS %@ OR label CONTAINS %@ OR label IN %@",
        "トラッキングしないように要求", "Not to Track",
        ["許可しない", "Don\u{2019}t Allow", "Don't Allow"]
    )

    /// 起動して、出ているシステムダイアログ（ATT）を SpringBoard 経由で拒否側に閉じる。
    /// 実機では interruption monitor だけだと発火しなかった（#228 の実機実行）。
    /// 10 秒待って出なければそのまま進む（Simulator では出ない）
    private func launchAndDismissSystemAlert() {
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let button = springboard.buttons.matching(Self.denyButtonPredicate).firstMatch
        if button.waitForExistence(timeout: 10) {
            button.tap()
            let gone = NSPredicate(format: "exists == false")
            let expectation = XCTNSPredicateExpectation(predicate: gone, object: button)
            _ = XCTWaiter().wait(for: [expectation], timeout: 5)
        }
        attach("0-att-dismissed")
    }

    /// SpringBoard で閉じきれなかったダイアログを interruption monitor に処理させる 2 本目として、残り時間の数字を押す。
    /// 数字には操作が無く、START ボタンの外にある（app.tap() は中央の START を押してしまう）
    private func tapRemainingTime() {
        app.descendants(matching: .any)["timer.remainingTime"].firstMatch.tap()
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
        launchAndDismissSystemAlert()
        tapRemainingTime()
        attach("1-launched")
        // 表示は 25:00。XCUITest の .value は読み上げ用の文字列（停止中は秒を省いた "25分"）
        XCTAssertEqual(
            remainingTimeValue(), "25分",
            "新品インストールが前提。前回の .dev アプリが残っていると設定が残って 25分 にならない"
        )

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
        launchAndDismissSystemAlert()
        tapRemainingTime()
        let settings = app.descendants(matching: .any)["timer.settingsButton"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()

        let review = app.descendants(matching: .any)["settings.reviewAppButton"].firstMatch
        var found = review.waitForExistence(timeout: 5) && review.isHittable
        var swipes = 0
        while !found && swipes < 4 {
            app.swipeUp()
            swipes += 1
            found = review.exists && review.isHittable
        }
        if !found {
            attach("review-button-not-found")
            XCTFail("settings.reviewAppButton が押せる位置に出ない（スワイプ \(swipes) 回）")
            return
        }
        review.tap()

        let store = XCUIApplication(bundleIdentifier: "com.apple.AppStore")
        let opened = store.wait(for: .runningForeground, timeout: 15)
        attach("review-after-tap")
        XCTAssertTrue(opened, "App Store が前面に来なかった（何が開いたかはスクショを見る）")
        #endif
    }
}
