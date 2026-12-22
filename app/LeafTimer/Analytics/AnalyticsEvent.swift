import Foundation

/// Issue #268: 分析に送るイベント。個人を特定する値と自由入力の文字は入れない
/// (入れると App Store のプライバシーの申告が変わる)。
enum AnalyticsEvent: Equatable {
    /// 作業が始まる・再開するたび
    case focusStart
    /// 作業を最後まで終えた
    case focusComplete
    /// 作業中に手で止めた。`elapsedSeconds` はその作業で進んだ秒数
    case focusCancel(elapsedSeconds: Int)
    /// 休憩が始まる・再開するたび
    case breakStart
    /// 休憩中に手で止めた
    case breakSkip
    case settingChange(AnalyticsSetting, value: Int)

    var name: String {
        switch self {
        case .focusStart: "focus_start"
        case .focusComplete: "focus_complete"
        case .focusCancel: "focus_cancel"
        case .breakStart: "break_start"
        case .breakSkip: "break_skip"
        case .settingChange: "setting_change"
        }
    }

    var parameters: [String: Any] {
        switch self {
        case .focusStart, .focusComplete, .breakStart, .breakSkip:
            [:]
        case let .focusCancel(elapsedSeconds):
            ["elapsed_seconds": elapsedSeconds]
        case let .settingChange(setting, value):
            ["setting": setting.rawValue, "value": value]
        }
    }

    /// フェーズの切り替えで送るイベントを、起きた順に並べる。
    /// 前面の 1 回の切り替えと、背面でまたいだ複数回の切り替えの両方で使う。
    static func phaseChanges(
        fromBreak: Bool,
        completedWorkCount: Int,
        toBreak: Bool,
        stopped: Bool = false
    ) -> [AnalyticsEvent] {
        var events: [AnalyticsEvent] = []
        var isBreak = fromBreak
        for _ in 0 ..< completedWorkCount {
            if isBreak {
                events.append(.focusStart)
            }
            events.append(.focusComplete)
            events.append(.breakStart)
            isBreak = true
        }
        // 自動停止 (#224) では次の作業を始めていない
        if isBreak, !toBreak, !stopped {
            events.append(.focusStart)
        }
        return events
    }
}

/// `setting_change` で送る設定の種類
enum AnalyticsSetting: String {
    case workingTime = "working_time"
    case breakTime = "break_time"
    case workingSound = "working_sound"
    case vibration

    /// 設定画面から変えられる項目だけを対象にする (それ以外のキーは nil)
    init?(userDefaultKey: String) {
        switch UserDefaultItem(rawValue: userDefaultKey) {
        case .workingTime: self = .workingTime
        case .breakTime: self = .breakTime
        case .workingSound: self = .workingSound
        case .vibration: self = .vibration
        default: return nil
        }
    }

    /// 選択肢の番号を、送る値に直す。時間は分、音は番号のまま
    func analyticsValue(selected index: Int) -> Int {
        switch self {
        case .workingTime where ItemValue.workingTimeList.indices.contains(index):
            ItemValue.workingTimeList[index] / 60
        case .breakTime where ItemValue.breakTimeList.indices.contains(index):
            ItemValue.breakTimeList[index] / 60
        default:
            index
        }
    }
}
