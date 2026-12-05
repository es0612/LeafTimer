@testable import LeafTimer

class MockReviewRequester: ReviewRequesting {
    private(set) var requestReviewCallCount = 0
    private(set) var openAppStoreReviewPageCallCount = 0
    /// requestReview() が返す値。false で「前面の scene が無く依頼できなかった」を再現する (#246)
    var requestReviewResult = true

    func requestReview() -> Bool {
        requestReviewCallCount += 1
        return requestReviewResult
    }

    func openAppStoreReviewPage() {
        openAppStoreReviewPageCallCount += 1
    }

    func reset() {
        requestReviewCallCount = 0
        openAppStoreReviewPageCallCount = 0
        requestReviewResult = true
    }
}
