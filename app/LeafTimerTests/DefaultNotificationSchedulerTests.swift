@testable import LeafTimer
import UserNotifications
import XCTest

// Issue #235: 止める処理と次の START で、通知センターに何を消すように頼むかを確かめる
// (最終レビュー I-1: ID の一覧だけでなく、cancelAll / scheduleChain / 予約の ID のつながりを押さえる)
final class DefaultNotificationSchedulerTests: XCTestCase {
    private let autoStopID = "jp.ema.LeafTimer.autoStop"

    private func chain() -> [NotificationEntry] {
        NotificationChainBuilder.build(
            endDate: Date().addingTimeInterval(60),
            breakState: false,
            workDuration: 300,
            breakDuration: 60
        )
    }

    func testCancelAllKeepsDeliveredAutoStop() {
        let center = SpyNotificationCenter()
        DefaultNotificationScheduler(center: center).cancelAll()

        XCTAssertFalse(center.removedDelivered.last?.contains(autoStopID) ?? true)
        XCTAssertTrue(center.removedPending.last?.contains(autoStopID) ?? false)
    }

    func testScheduleChainRemovesPreviousDeliveredAutoStop() {
        let center = SpyNotificationCenter()
        DefaultNotificationScheduler(center: center).scheduleChain(entries: chain())

        XCTAssertTrue(center.removedDelivered.last?.contains(autoStopID) ?? false)
    }

    func testLastRequestOfChainUsesAutoStopIdentifier() {
        let center = SpyNotificationCenter()
        DefaultNotificationScheduler(center: center).scheduleChain(entries: chain())

        XCTAssertEqual(center.addedIdentifiers.count, 8)
        XCTAssertEqual(center.addedIdentifiers.last, autoStopID)
        XCTAssertEqual(center.addedIdentifiers.filter { $0 == autoStopID }.count, 1)
    }
}

private final class SpyNotificationCenter: NotificationCenterProtocol {
    private(set) var addedIdentifiers: [String] = []
    private(set) var removedPending: [[String]] = []
    private(set) var removedDelivered: [[String]] = []

    func requestAuthorization(
        options: UNAuthorizationOptions,
        completionHandler: @escaping (Bool, Error?) -> Void
    ) {}

    func add(_ request: UNNotificationRequest, withCompletionHandler completionHandler: ((Error?) -> Void)?) {
        addedIdentifiers.append(request.identifier)
    }

    func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        removedPending.append(identifiers)
    }

    func removeDeliveredNotifications(withIdentifiers identifiers: [String]) {
        removedDelivered.append(identifiers)
    }
}
