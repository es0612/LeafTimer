import FirebaseAnalytics

/// Issue #268: イベントの送り先。テストでは記録用の偽物に差し替える。
protocol AnalyticsLogging {
    func log(_ event: AnalyticsEvent)
}

/// 本物の送り先。`SceneDelegate` だけが渡す
struct FirebaseAnalyticsLogger: AnalyticsLogging {
    func log(_ event: AnalyticsEvent) {
        Analytics.logEvent(event.name, parameters: event.parameters)
    }
}

/// 何も送らない。ViewModel の既定値にして、テストや Preview から Firebase に送らないようにする
struct DisabledAnalyticsLogger: AnalyticsLogging {
    func log(_: AnalyticsEvent) {}
}
