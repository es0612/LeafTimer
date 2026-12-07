import XCTest

@testable import LeafTimer

final class NotificationChainBuilderTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_000_000)
    private let work = 25 * 60
    private let brk = 5 * 60

    // work 中に開始 → workEnd, breakEnd, ... が交互に 8 件（最後は autoStop）
    func testBuildsAlternatingChainFromWork() {
        let entries = NotificationChainBuilder.build(
            endDate: base, breakState: false,
            workDuration: work, breakDuration: brk
        )
        XCTAssertEqual(entries.count, 8)
        XCTAssertEqual(entries[0], NotificationEntry(
            fireDate: base,
            titleKey: "notification.workEnd.title",
            bodyKey: "notification.workEnd.body"
        ))
        XCTAssertEqual(entries[1], NotificationEntry(
            fireDate: base.addingTimeInterval(TimeInterval(brk)),
            titleKey: "notification.breakEnd.title",
            bodyKey: "notification.breakEnd.body"
        ))
        XCTAssertEqual(entries[2].titleKey, "notification.workEnd.title")
        XCTAssertEqual(
            entries[2].fireDate,
            base.addingTimeInterval(TimeInterval(brk + work))
        )
    }

    // break 中に開始 → 先頭は breakEnd
    func testBuildsChainFromBreak() {
        let entries = NotificationChainBuilder.build(
            endDate: base, breakState: true,
            workDuration: work, breakDuration: brk
        )
        XCTAssertEqual(entries[0].titleKey, "notification.breakEnd.title")
        XCTAssertEqual(entries[1].titleKey, "notification.workEnd.title")
        XCTAssertEqual(
            entries[1].fireDate,
            base.addingTimeInterval(TimeInterval(work))
        )
    }

    // duration 両方 0 は空チェーン
    func testZeroDurationsReturnEmpty() {
        let entries = NotificationChainBuilder.build(
            endDate: base, breakState: false,
            workDuration: 0, breakDuration: 0
        )
        XCTAssertTrue(entries.isEmpty)
    }

    func testChainFromWorkStopsAfterFourthBreak() {
        let entries = NotificationChainBuilder.build(
            endDate: base, breakState: false,
            workDuration: work, breakDuration: brk
        )
        XCTAssertEqual(entries.count, 8)
        XCTAssertEqual(entries[7].titleKey, "notification.autoStop.title")
        XCTAssertEqual(entries[7].bodyKey, "notification.autoStop.body")
        XCTAssertEqual(entries[7].fireDate, base.addingTimeInterval(TimeInterval(4 * brk + 3 * work)))
        XCTAssertEqual(entries[5].titleKey, "notification.breakEnd.title")
    }

    func testChainFromBreakHasNineEntries() {
        let entries = NotificationChainBuilder.build(
            endDate: base, breakState: true,
            workDuration: work, breakDuration: brk
        )
        XCTAssertEqual(entries.count, 9)
        XCTAssertEqual(entries[0].titleKey, "notification.breakEnd.title")
        XCTAssertEqual(entries[8].titleKey, "notification.autoStop.title")
    }

    func testChainShrinksWithCompletedWorkSoFar() {
        let entries = NotificationChainBuilder.build(
            endDate: base, breakState: false,
            workDuration: work, breakDuration: brk,
            completedWorkSoFar: 2
        )
        XCTAssertEqual(entries.count, 4)
        XCTAssertEqual(entries.map(\.titleKey), [
            "notification.workEnd.title", "notification.breakEnd.title",
            "notification.workEnd.title", "notification.autoStop.title"
        ])
    }

    func testCancelIdentifiersCoverLongestChain() {
        XCTAssertEqual(NotificationChainBuilder.maxEntries, 9)
        XCTAssertEqual(
            DefaultNotificationScheduler.allIdentifiers,
            (0..<9).map { "jp.ema.LeafTimer.phase." + String($0) }
        )
    }

    // Issue #235: 「止めました」の通知だけ ID を分け、止める処理では届いたものを消さない
    func testAutoStopEntryUsesItsOwnIdentifier() {
        let date = Date(timeIntervalSince1970: 0)
        let autoStop = NotificationEntry(
            fireDate: date, titleKey: "notification.autoStop.title", bodyKey: "notification.autoStop.body")
        let workEnd = NotificationEntry(
            fireDate: date, titleKey: "notification.workEnd.title", bodyKey: "notification.workEnd.body")
        XCTAssertEqual(DefaultNotificationScheduler.identifier(for: autoStop, at: 8), "jp.ema.LeafTimer.autoStop")
        XCTAssertEqual(DefaultNotificationScheduler.identifier(for: workEnd, at: 0), "jp.ema.LeafTimer.phase.0")
    }

    func testPendingCancelIncludesAutoStop() {
        XCTAssertEqual(
            DefaultNotificationScheduler.pendingIdentifiersToCancel,
            DefaultNotificationScheduler.allIdentifiers + ["jp.ema.LeafTimer.autoStop"]
        )
    }

    func testStoppingKeepsDeliveredAutoStop() {
        let ids = DefaultNotificationScheduler.deliveredIdentifiersToRemove(includingAutoStop: false)
        XCTAssertEqual(ids, DefaultNotificationScheduler.allIdentifiers)
        XCTAssertFalse(ids.contains("jp.ema.LeafTimer.autoStop"))
    }

    func testNextStartRemovesDeliveredAutoStop() {
        XCTAssertTrue(
            DefaultNotificationScheduler.deliveredIdentifiersToRemove(includingAutoStop: true)
                .contains("jp.ema.LeafTimer.autoStop")
        )
    }

    func testAutoStopKeysExistInBothLanguages() {
        for locale in ["ja", "en"] {
            for key in ["notification.autoStop.title", "notification.autoStop.body", "timer.autoStop.message"] {
                XCTAssertNotEqual(localized(key, locale: locale), "<<missing>>", "\(locale): \(key)")
            }
            for key in ["notification.autoStop.body", "timer.autoStop.message"] {
                XCTAssertTrue(
                    localized(key, locale: locale).contains(String(AutoStopPolicy.workLimit)),
                    "\(locale): \(key) は上限の数を含む")
            }
        }
    }
}
