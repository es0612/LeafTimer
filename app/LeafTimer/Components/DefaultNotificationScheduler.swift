import Foundation
import UserNotifications

// Issue #235: テストで通知センターを差し替えるための口。UNUserNotificationCenter はそのまま満たす
protocol NotificationCenterProtocol: AnyObject {
    func requestAuthorization(options: UNAuthorizationOptions, completionHandler: @escaping (Bool, Error?) -> Void)
    func add(_ request: UNNotificationRequest, withCompletionHandler completionHandler: ((Error?) -> Void)?)
    func removePendingNotificationRequests(withIdentifiers identifiers: [String])
    func removeDeliveredNotifications(withIdentifiers identifiers: [String])
}

extension UNUserNotificationCenter: NotificationCenterProtocol {}

// Issue #54: UNUserNotificationCenter の thin wrapper。通知が実際に出るかは Simulator で確かめ、
// 何を予約し何を消すように頼むかは差し替えた center でテストする (Issue #235)。identifier は固定 prefix + index
// (「止めました」だけ autoStopIdentifier) で、cancelAll は自分の予約分だけを削除する。
class DefaultNotificationScheduler: NotificationScheduler {
    private let center: NotificationCenterProtocol
    private static let identifierPrefix = "jp.ema.LeafTimer.phase."
    // 古い版が予約した 0〜5 も含む最長チェーン分の ID。予約の取り消しには autoStopIdentifier も足す
    static var allIdentifiers: [String] {
        (0..<NotificationChainBuilder.maxEntries).map { identifierPrefix + String($0) }
    }
    // Issue #235: 「止めました」の通知だけ ID を分ける。止める処理 (cancelAll) で届いたものを消さず、
    // 自動停止の後にアプリを開いても通知センターに止まった理由が残るようにする
    static let autoStopIdentifier = "jp.ema.LeafTimer.autoStop"

    static func identifier(for entry: NotificationEntry, at index: Int) -> String {
        entry.titleKey == "notification.autoStop.title" ? autoStopIdentifier : identifierPrefix + String(index)
    }

    static var pendingIdentifiersToCancel: [String] {
        allIdentifiers + [autoStopIdentifier]
    }

    static func deliveredIdentifiersToRemove(includingAutoStop: Bool) -> [String] {
        includingAutoStop ? allIdentifiers + [autoStopIdentifier] : allIdentifiers
    }
    private var didRequestAuthorization = false

    init(center: NotificationCenterProtocol = UNUserNotificationCenter.current()) {
        self.center = center
    }
    // Issue #54 I-2: 許可応答前に scheduleChain された entries を保持し、
    // granted 後に自己完結で再予約する (add() の .notDetermined 未検証セマンティクスに依存しない)
    private var lastEntries: [NotificationEntry] = []

    func requestAuthorizationIfNeeded() {
        guard !didRequestAuthorization else { return }
        didRequestAuthorization = true
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            guard granted, let self else { return }
            DispatchQueue.main.async {
                self.addRequests(for: self.lastEntries)
            }
        }
    }

    func scheduleChain(entries: [NotificationEntry]) {
        // 稼働中だけ呼ばれる。前の回の「止めました」も古い知らせなので消す (Issue #235)
        removeAll(includingDeliveredAutoStop: true)
        lastEntries = entries
        addRequests(for: entries)
    }

    private func addRequests(for entries: [NotificationEntry]) {
        for (index, entry) in entries.enumerated() {
            let interval = entry.fireDate.timeIntervalSinceNow
            guard interval > 0 else { continue }

            let content = UNMutableNotificationContent()
            content.title = NSLocalizedString(entry.titleKey, comment: "")
            content.body = NSLocalizedString(entry.bodyKey, comment: "")
            content.sound = .default

            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: interval, repeats: false
            )
            let request = UNNotificationRequest(
                identifier: Self.identifier(for: entry, at: index),
                content: content,
                trigger: trigger
            )
            // Issue #54 M-2: 予約失敗はログのみ (spec: 致命ではない)
            center.add(request) { error in
                if let error {
                    AppLogger.notification.error("notification add failed - \(String(describing: error), privacy: .public)")
                }
            }
        }
    }

    // 手動 STOP・自動停止・起動時の掃除。届いた「止めました」は残す (Issue #235)
    func cancelAll() {
        removeAll(includingDeliveredAutoStop: false)
    }

    private func removeAll(includingDeliveredAutoStop: Bool) {
        // Issue #120: 許可ダイアログ応答と Stop の交錯レースで completion が
        // 停止済みチェーンを復活させないよう、保持中 entries も同時に破棄する
        lastEntries = []
        center.removePendingNotificationRequests(withIdentifiers: Self.pendingIdentifiersToCancel)
        // Issue #120 (M-1): 配送済みバナーも通知センターから掃除する
        center.removeDeliveredNotifications(
            withIdentifiers: Self.deliveredIdentifiersToRemove(includingAutoStop: includingDeliveredAutoStop)
        )
    }
}
