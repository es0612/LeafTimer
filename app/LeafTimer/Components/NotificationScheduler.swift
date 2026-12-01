import Foundation

// Issue #54: フェーズ境界のローカル通知予約の抽象。
// TimerManager / AudioManager と同じ protocol DI パターン。
struct NotificationEntry: Equatable {
    let fireDate: Date
    let titleKey: String
    let bodyKey: String
}

protocol NotificationScheduler {
    func requestAuthorizationIfNeeded()
    func scheduleChain(entries: [NotificationEntry])
    func cancelAll()
}

// タイマー開始時点の状態から、自動で止まる時点（作業 AutoStopPolicy.workLimit 回の後の休憩の終わり）までの
// フェーズ境界通知を組み立てる純粋ロジック。最後の 1 件は「止めた」ことを知らせる文にする。
enum NotificationChainBuilder {
    // 休憩の途中から始めたときの最長（休憩 + (作業 + 休憩) × workLimit）
    static let maxEntries = AutoStopPolicy.workLimit * 2 + 1

    static func build(
        endDate: Date,
        breakState: Bool,
        workDuration: Int,
        breakDuration: Int,
        completedWorkSoFar: Int = 0
    ) -> [NotificationEntry] {
        guard workDuration + breakDuration > 0 else { return [] }

        var entries: [NotificationEntry] = []
        var fireDate = endDate
        var isBreak = breakState
        var completedWork = completedWorkSoFar

        while entries.count < maxEntries {
            if isBreak {
                let shouldStop = completedWork >= AutoStopPolicy.workLimit
                entries.append(NotificationEntry(
                    fireDate: fireDate,
                    titleKey: shouldStop ? "notification.autoStop.title" : "notification.breakEnd.title",
                    bodyKey: shouldStop ? "notification.autoStop.body" : "notification.breakEnd.body"
                ))
                if shouldStop { break }
            } else {
                entries.append(NotificationEntry(
                    fireDate: fireDate,
                    titleKey: "notification.workEnd.title",
                    bodyKey: "notification.workEnd.body"
                ))
                completedWork += 1
            }

            isBreak.toggle()
            let nextDuration = isBreak ? breakDuration : workDuration
            fireDate = fireDate.addingTimeInterval(TimeInterval(nextDuration))
        }

        return entries
    }
}
