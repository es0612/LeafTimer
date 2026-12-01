import SwiftUI

struct TimerView: View {
    // MARK: - State

    @ObservedObject
    var timerViewModel: TimerViewModel
    @ObservedObject
    var settingViewModel: SettingViewModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showOnboarding = false
    @State private var timerButtonTapCount = 0

    /// タイマー数字は 78pt と大きく、本文と同率 (AX5 で約 3.1 倍) に拡大すると
    /// 画面幅に収まらない。largeTitle 基準 (約 1.76 倍) に緩めた上で上限を張る。
    @ScaledMetric(relativeTo: .largeTitle) private var timerFontSize: CGFloat = 78

    // MARK: - View

    var body: some View {
#if DEBUG
        if let screen = DebugInitialScreen.requested {
            debugScreen(screen)
        } else {
            timerContent
        }
#else
        timerContent
#endif
    }

#if DEBUG
    /// 検証用に単一画面を直接表示する。`simctl` には tap が無いため、
    /// 設定・履歴・プレビューは通常の導線 (歯車 → NavigationLink) では
    /// スクリーンショットを撮れない。
    ///
    /// EnhancedSettingView / HistoryView は通常 NavigationStack の内側で
    /// 描画されるので、ここでも NavigationStack で包む。裸で返すと
    /// ツールバーと navigationTitle が出ず、baseline が不正確になる。
    /// TimerPreviewSheet は自前で NavigationView を持つため包まない。
    @ViewBuilder
    private func debugScreen(_ screen: String) -> some View {
        switch screen {
        case "settings":
            NavigationStack {
                EnhancedSettingView(settingViewModel: settingViewModel)
            }
        case "history":
            NavigationStack {
                HistoryView(viewModel: timerViewModel.historyViewModel)
            }
        case "onboarding":
            OnboardingView {}
        case "timePreview":
            TimerPreviewSheet(
                workingTime: ItemValue.workingTimeList[settingViewModel.workingTime],
                breakTime: ItemValue.breakTimeList[settingViewModel.breakTime]
            )
        default:
            timerContent
        }
    }
#endif

    /// Issue #113: 標準サイズは横並び、accessibility サイズは縦積み。
    private var statChipLayout: AnyLayout {
        StatChip.usesVerticalLayout(for: dynamicTypeSize)
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))
    }

    /// Issue #224: 自動停止の 1 行は、アクセシビリティサイズでは SE の枠に収まらないため出さない。
    static func showsAutoStopNotice(autoStopped: Bool, dynamicTypeSize: DynamicTypeSize) -> Bool {
        autoStopped && !dynamicTypeSize.isAccessibilitySize
    }

    private var timerContent: some View {
        NavigationStack {
            GeometryReader { geometry in
                let metrics = TimerLayoutMetrics(contentSize: geometry.size)
                ZStack {
                    timerViewModel.getBackgroundColor()
                        .ignoresSafeArea(.all)

                    VStack {
                        Text(timerViewModel.getDisplayedTime())
                            .font(.system(size: min(timerFontSize, 110), weight: .bold, design: .monospaced))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .foregroundColor(.primary.opacity(0.9))
                            .shadow(color: .gray, radius: 1, x: 1, y: 2)
                            .accessibilityIdentifier("timer.remainingTime")
                            .padding(.bottom, 50)
                            .accessibilityLabel(NSLocalizedString("timer.a11y.remaining_time", comment: "Remaining time label"))
                            .accessibilityValue(timerViewModel.getAccessibilityTimeValue())
                            .accessibilityAddTraits(.updatesFrequently)
                            // Issue #188: 葉は後ろの Button の background にあり、そのままだと
                            // 木が数字の手前に描かれる。従来どおり数字を木より手前に出す
                            .zIndex(1)

                        Button(action: didTapTimerButton) {
                            CircleButton(viewModel: timerViewModel)
                                .shadow(color: .gray, radius: 1, x: 1, y: 2)
                        }
                        .buttonStyle(.plain)
                        // Issue #188: 葉を画面中央基準でなくボタンの上端に固定する。Dynamic Type で
                        // ボタンだけが大きくなって動き、葉が埋もれていたため
                        .background(alignment: .top) {
                            GeometryReader { proxy in
                                leafLayer(metrics: metrics, buttonDiameter: proxy.size.height)
                                    .frame(width: proxy.size.width)
                            }
                        }
                        // Issue #61: 最頻操作の開始/停止に押下手応えを付ける。
                        // Issue #224: executeState は 4 回続けた自動停止でも変わるため、
                        // trigger はタップの回数にする (自動停止で手応えを鳴らさない)。
                        // vibration 設定 (フェーズ終了バイブ用) とは意図的に非連動
                        .sensoryFeedback(.impact(weight: .medium), trigger: timerButtonTapCount)
                        .accessibilityLabel(timerViewModel.getAccessibilityLabel())

                        // Issue #224: 自動で止めたときだけ、止めた理由を 1 行で出す (START で消える)。
                        // アクセシビリティサイズでは出さない (showsAutoStopNotice)
                        if Self.showsAutoStopNotice(autoStopped: timerViewModel.autoStopped, dynamicTypeSize: dynamicTypeSize) {
                            Text(NSLocalizedString("timer.autoStop.message", comment: "Shown after the timer stopped by itself"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal)
                                .accessibilityIdentifier("timer.autoStopNotice")
                        }

                        // Issue #113: accessibility サイズでは横並びが SE 幅に収まらないため縦積みへ
                        statChipLayout {
                            StatChip(
                                systemImage: "leaf.fill",
                                tint: .green,
                                text: String(
                                    format: NSLocalizedString("timer.stat.today", comment: "Today's pomodoro count"),
                                    timerViewModel.todaysCount
                                )
                            )
                            StatChip(
                                systemImage: "flame.fill",
                                tint: .orange,
                                text: String(
                                    format: NSLocalizedString("timer.stat.streak", comment: "Current streak"),
                                    timerViewModel.currentStreak
                                )
                            )
                        }
                        .padding()
                        .padding(.top, 20)
                    }
                    .navigationTitle(NSLocalizedString("timer.title", comment: "Timer navigation title"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button(action: didTapResetButton) {
                                Image(systemName: "arrow.counterclockwise")
                                    .foregroundColor(.primary)
                            }
                            .accessibilityLabel(NSLocalizedString("timer.a11y.reset", comment: "Reset timer button"))
                        }
                        ToolbarItem(placement: .navigationBarTrailing) {
                            NavigationLink(
                                destination: HistoryView(
                                    viewModel: timerViewModel.historyViewModel
                                )
                            ) {
                                Image(systemName: "chart.bar.fill")
                                    .foregroundColor(.primary)
                            }
                            .accessibilityLabel(NSLocalizedString("timer.a11y.history", comment: "History button"))
                        }
                        ToolbarItem(placement: .navigationBarTrailing) {
                            NavigationLink(destination: EnhancedSettingView(settingViewModel: settingViewModel)) {
                                Image(systemName: "gearshape.fill")
                                    .foregroundColor(.primary)
                            }
                            .accessibilityLabel(NSLocalizedString("timer.a11y.settings", comment: "Settings button"))
                            .accessibilityIdentifier("timer.settingsButton")
                        }
                    }
                    .onAppear {
                        timerViewModel.readData()
                        timerViewModel.openScreen()
                        if settingViewModel.shouldShowOnboarding() {
                            showOnboarding = true
                        }
#if DEBUG
                        // Issue #63: 背景色の前後比較用に break 状態で開く (readData/openScreen の後に置いて上書きを避ける)
                        if DebugStoreScreenshot.isBreakStateRequested() {
                            timerViewModel.breakState = true
                        }
                        // Issue #161: ストア用スクショの実行中画面 (simctl に tap が無いため)
                        if DebugStoreScreenshot.isAutoStartRequested(), !timerViewModel.executeState {
                            timerViewModel.onPressedTimerButton()
                        }
#endif
                    }
                    .fullScreenCover(isPresented: $showOnboarding) {
                        OnboardingView {
                            settingViewModel.markOnboardingSeen()
                            showOnboarding = false
                        }
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
        }
    }

    /// Issue #64: 葉の固定 frame/padding を TimerLayoutMetrics の比率値に置き換えた層。
    /// Issue #188: START ボタンの background に置き、葉の下端をボタン上端に重ねる。
    private func leafLayer(metrics: TimerLayoutMetrics, buttonDiameter: CGFloat) -> some View {
        // Issue #70: 3 分岐すべてが非 nil を返すため Optional は実質デッドだった。
        // 誤読を招くので非 Optional に落とす (振る舞い不変)。
        let pattern: LeafPattern = {
            if timerViewModel.breakState { return .big }
#if DEBUG
            if let forced = DebugLeafPattern.requested { return forced }
#endif
            return timerViewModel.getLeafPattern()
        }()

        let gifName = switch pattern {
        case .small: "leaf1"
        case .mid: "leaf2"
        case .big: "leaf3"
        }
        // Issue #190: GIFView は作成後に gifName が変わっても GIF を読み直さない。
        // 名前を id にして、パターンが変わるたびに作り直させる
        return GIFView(gifName: gifName)
            .id(gifName)
            .frame(
                width: metrics.leafSize(for: pattern),
                height: metrics.leafSize(for: pattern),
                alignment: .center
            )
            .padding(.leading, metrics.leafLeadingPadding(for: pattern))
            .padding(.trailing, metrics.leafTrailingPadding(for: pattern))
            .offset(y: metrics.leafOffsetY(for: pattern, buttonDiameter: buttonDiameter))
            // 葉の frame はボタンより大きく上端で重なるので、タップをボタンに通し、
            // 飾りとして VoiceOver の対象からも外す
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: - Private methods

    private func didTapTimerButton() {
        timerButtonTapCount += 1
        timerViewModel.onPressedTimerButton()
    }

    private func didTapResetButton() {
        timerViewModel.reset()
    }
}

#if DEBUG
/// 起動引数 `-InitialScreen=<name>` を読む。既存の `-UMPDebugGeographyEEA`
/// (Components/AdsConsentServices.swift:20) と同じ発想。
enum DebugInitialScreen {
    static let requested: String? = {
        ProcessInfo.processInfo.arguments
            .first { $0.hasPrefix("-InitialScreen=") }?
            .replacingOccurrences(of: "-InitialScreen=", with: "")
    }()
}

/// Issue #64: 葉パターンは進捗依存で simctl から tap 操作できないため、
/// レイアウト検証用に起動引数で強制する。DebugInitialScreen と同じ発想。
enum DebugLeafPattern {
    static let requested: LeafPattern? = {
        let value = ProcessInfo.processInfo.arguments
            .first { $0.hasPrefix("-LeafPattern=") }?
            .replacingOccurrences(of: "-LeafPattern=", with: "")
        switch value {
        case "small": return .small
        case "mid": return .mid
        case "big": return .big
        default: return nil
        }
    }()
}
#endif

struct TimerView_Previews: PreviewProvider {
    static var previews: some View {
        ForEach(["iPhone 16"], id: \.self) { deviceName in
            TimerView(
                timerViewModel: TimerViewModel(
                    timerManager: DefaultTimerManager(),
                    audioManager: DefaultAudioManager(),
                    userDefaultWrapper: LocalUserDefaultsWrapper(),
                    sessionStatsRepository: LocalSessionStatsRepository()
                ),
                settingViewModel: SettingViewModel(userDefaultWrapper: LocalUserDefaultsWrapper())
            )
            .previewDevice(PreviewDevice(rawValue: deviceName))
            .previewDisplayName(deviceName)
        }
    }
}
