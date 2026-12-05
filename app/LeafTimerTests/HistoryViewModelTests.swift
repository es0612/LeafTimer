import XCTest
import ViewInspector
@testable import LeafTimer

final class HistoryViewModelTests: XCTestCase {

    func testLoadPopulatesPublishedProperties() {
        let spy = SpySessionStatsRepository()
        spy.stubLoadResult = SessionStats(
            dailyCount: ["2026/05/28": 3],
            totalCount: 50,
            currentStreak: 4,
            longestStreak: 10,
            lastSessionDate: "2026/05/28"
        )
        spy.stubRecentResult = [
            (date: "2026/05/22", count: 0),
            (date: "2026/05/23", count: 1),
            (date: "2026/05/24", count: 2),
            (date: "2026/05/25", count: 0),
            (date: "2026/05/26", count: 3),
            (date: "2026/05/27", count: 0),
            (date: "2026/05/28", count: 3),
        ]
        let vm = HistoryViewModel(repository: spy)

        vm.load(today: "2026/05/28")

        XCTAssertEqual(vm.currentStreak, 4)
        XCTAssertEqual(vm.longestStreak, 10)
        XCTAssertEqual(vm.totalCount, 50)
        XCTAssertEqual(vm.last7Days.count, 7)
        XCTAssertEqual(vm.last7Days.last?.count, 3)
    }

    // Issue #206: 最後の記録が今日・昨日でなければ「現在 0 日連続」
    func testLoadAfterGapShowsZeroCurrentStreak() {
        let spy = SpySessionStatsRepository()
        spy.stubLoadResult = SessionStats(
            dailyCount: ["2026/05/25": 2],
            totalCount: 50,
            currentStreak: 4,
            longestStreak: 10,
            lastSessionDate: "2026/05/25"
        )
        let vm = HistoryViewModel(repository: spy)

        vm.load(today: "2026/05/28")

        XCTAssertEqual(vm.currentStreak, 0)
        XCTAssertEqual(vm.longestStreak, 10)
        XCTAssertEqual(vm.totalCount, 50)
    }

    func testLoadEmptyShowsSevenZeros() {
        let spy = SpySessionStatsRepository()
        spy.stubLoadResult = .empty
        spy.stubRecentResult = (0..<7).map { (date: "2026/05/2\($0)", count: 0) }
        let vm = HistoryViewModel(repository: spy)

        vm.load(today: "2026/05/28")

        XCTAssertEqual(vm.totalCount, 0)
        XCTAssertEqual(vm.currentStreak, 0)
        XCTAssertEqual(vm.last7Days.count, 7)
        // swiftlint:disable:next empty_count
        XCTAssertTrue(vm.last7Days.allSatisfy { $0.count == 0 })
    }

    // MARK: - Issue #217: 過去 7 日グラフの列ごとの読み上げ

    private let ja = Locale(identifier: "ja_JP")
    private let en = Locale(identifier: "en_US")

    func testDayAccessibilityLabelJapaneseShowsDateAndCount() {
        let label = HistoryViewModel.dayAccessibilityLabel(
            date: "2026/05/22", count: 3, today: "2026/05/28", locale: ja)
        XCTAssertEqual(label, "5月22日 金曜日、3 回")
    }

    func testDayAccessibilityLabelJapaneseTodayAndZero() {
        let label = HistoryViewModel.dayAccessibilityLabel(
            date: "2026/05/28", count: 0, today: "2026/05/28", locale: ja)
        XCTAssertEqual(label, "今日、0 回")
    }

    func testDayAccessibilityLabelEnglishPluralizesSessions() {
        XCTAssertEqual(
            HistoryViewModel.dayAccessibilityLabel(date: "2026/05/22", count: 3, today: "2026/05/28", locale: en),
            "Friday, May 22, 3 sessions")
        XCTAssertEqual(
            HistoryViewModel.dayAccessibilityLabel(date: "2026/05/22", count: 0, today: "2026/05/28", locale: en),
            "Friday, May 22, 0 sessions")
    }

    func testDayAccessibilityLabelEnglishTodayAndSingular() {
        let label = HistoryViewModel.dayAccessibilityLabel(
            date: "2026/05/28", count: 1, today: "2026/05/28", locale: en)
        XCTAssertEqual(label, "Today, 1 session")
    }

    // 日付キーが壊れていても落ちず、キーをそのまま読む
    func testDayAccessibilityLabelFallsBackToRawKey() {
        let label = HistoryViewModel.dayAccessibilityLabel(
            date: "broken", count: 2, today: "2026/05/28", locale: ja)
        XCTAssertEqual(label, "broken、2 回")
    }

    func testLoadKeepsTodayForAccessibilityLabels() {
        let spy = SpySessionStatsRepository()
        spy.stubRecentResult = [(date: "2026/05/28", count: 1)]
        let vm = HistoryViewModel(repository: spy)

        vm.load(today: "2026/05/28")

        XCTAssertEqual(vm.today, "2026/05/28")
    }

    // 画面の列 (ここでは stub の 2 日ぶん) それぞれに、日付と回数の 1 つのラベルが付いている。
    // `.accessibilityElement(children: .ignore)` は ViewInspector 0.10.5 に読む API が無く、ここでは見張れない
    func testHistoryViewColumnsCarryDayAccessibilityLabels() throws {
        let spy = SpySessionStatsRepository()
        spy.stubRecentResult = [
            (date: "2026/05/27", count: 2),
            (date: "2026/05/28", count: 1),
        ]
        let vm = HistoryViewModel(repository: spy)
        vm.load(today: "2026/05/28")

        let view = try HistoryView(viewModel: vm).inspect()
        let expected = vm.last7Days.map {
            HistoryViewModel.dayAccessibilityLabel(date: $0.date, count: $0.count, today: "2026/05/28")
        }
        for label in expected {
            XCTAssertNoThrow(
                try view.find(ViewType.VStack.self) { try $0.accessibilityLabel().string() == label },
                "ラベル \(label) の列が見つからない")
        }
    }
}
