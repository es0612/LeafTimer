import Foundation

// Issue #54: suspend 中に跨いだフェーズ境界を壁時計から一括計算する。
// 副作用なしの純粋ロジック。now < endDate なら跨ぎゼロで冪等。
// Issue #224: 作業 4 回の後の休憩が終わったら自動で止める。上限はここだけに置く。
enum AutoStopPolicy {
    static let workLimit = 4
}

struct PhaseReconcileResult: Equatable {
    let breakState: Bool
    /// 跨いだ各作業が実際に終わった時刻 (now ではない)。0 時をまたぐ日付の振り分けに使う。
    let completedWorkEndDates: [Date]
    let remainingSeconds: Int
    let newEndDate: Date
    /// 上限に達した休憩の終わりで止まったとき true。
    let stopped: Bool

    var completedWorkCount: Int { completedWorkEndDates.count }
}

enum PhaseReconciler {
    static func reconcile(
        endDate: Date,
        breakState: Bool,
        workDuration: Int,
        breakDuration: Int,
        now: Date,
        completedWorkSoFar: Int = 0
    ) -> PhaseReconcileResult {
        guard workDuration + breakDuration > 0 else {
            return PhaseReconcileResult(
                breakState: breakState, completedWorkEndDates: [],
                remainingSeconds: 0, newEndDate: endDate, stopped: false
            )
        }

        var end = endDate
        var isBreak = breakState
        var completedWorkEndDates: [Date] = []

        while now >= end {
            if !isBreak {
                completedWorkEndDates.append(end)
            } else if completedWorkSoFar + completedWorkEndDates.count >= AutoStopPolicy.workLimit {
                return PhaseReconcileResult(
                    breakState: false, completedWorkEndDates: completedWorkEndDates,
                    remainingSeconds: workDuration, newEndDate: end, stopped: true
                )
            }
            isBreak.toggle()
            let nextDuration = isBreak ? breakDuration : workDuration
            end = end.addingTimeInterval(TimeInterval(nextDuration))
        }

        let remaining = max(0, Int(end.timeIntervalSince(now).rounded()))
        return PhaseReconcileResult(
            breakState: isBreak, completedWorkEndDates: completedWorkEndDates,
            remainingSeconds: remaining, newEndDate: end, stopped: false
        )
    }
}
