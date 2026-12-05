import Foundation
import Combine

class HistoryViewModel: ObservableObject {
    private let repository: SessionStatsRepository

    @Published var last7Days: [(date: String, count: Int)] = []
    @Published var currentStreak: Int = 0
    @Published var longestStreak: Int = 0
    @Published var totalCount: Int = 0
    /// Issue #217: 過去 7 日グラフの「今日」の列を読み上げで区別するため、load() の基準日を残す
    private(set) var today: String = ""

    init(repository: SessionStatsRepository) {
        self.repository = repository
    }

    func load(today: String = DateManager.getToday()) {
        let stats = repository.load()
        currentStreak = stats.streak(asOf: today)
        longestStreak = stats.longestStreak
        totalCount = stats.totalCount
        self.today = today
        last7Days = repository.recentDailyCounts(days: 7, endingAt: today)
    }

    /// Issue #217: 過去 7 日グラフの 1 列ぶんの VoiceOver ラベル (「5月22日 金曜日、3 回」「Today, 1 session」)。
    /// 日付キーは DateManager の formatter (グレゴリオ暦・en_US_POSIX、#211) で読み、表示は locale に従う。
    /// 文言は locale の言語の lproj から引く (テストで ja / en を注入できるように)。
    static func dayAccessibilityLabel(date: String, count: Int, today: String, locale: Locale = .current) -> String {
        let dayText: String
        if date == today {
            dayText = localized("history.a11y.today", locale: locale)
        } else if let parsed = DateManager.makeKeyFormatter().date(from: date) {
            let formatter = DateFormatter()
            var calendar = Calendar(identifier: .gregorian)
            calendar.locale = locale
            formatter.calendar = calendar
            formatter.locale = locale
            formatter.setLocalizedDateFormatFromTemplate("MMMdEEEE")
            dayText = formatter.string(from: parsed)
        } else {
            dayText = date
        }
        let countKey = count == 1 ? "history.a11y.count_one" : "history.a11y.count_other"
        let countText = String(format: localized(countKey, locale: locale), locale: locale, count)
        return String(format: localized("history.a11y.day", locale: locale), locale: locale, dayText, countText)
    }

    private static func localized(_ key: String, locale: Locale) -> String {
        let language = locale.language.languageCode?.identifier ?? "en"
        if let path = Bundle.main.path(forResource: language, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle.localizedString(forKey: key, value: nil, table: nil)
        }
        return NSLocalizedString(key, comment: "")
    }
}
