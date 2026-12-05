import Foundation
import StoreKit
import UIKit

protocol ReviewRequesting {
    /// 依頼できたら true。前面で操作できる scene が無く何もしなかったら false (#246)。
    /// true でも、ダイアログを実際に出すかはシステムが決める
    @MainActor @discardableResult func requestReview() -> Bool
    func openAppStoreReviewPage()
}

final class StoreKitReviewRequester: ReviewRequesting {
    @MainActor
    @discardableResult
    func requestReview() -> Bool {
        guard let scene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene else {
            return false
        }
        // Issue #70: SKStoreReviewController.requestReview(in:) は iOS 18 で deprecated。
        // deployment target が iOS 17 のため #available ガードなしで移行できる。
        // Issue #128: main thread 契約は protocol の @MainActor でコンパイル時検査される。
        AppStore.requestReview(in: scene)
        return true
    }

    func openAppStoreReviewPage() {
        let appID = Bundle.main.object(forInfoDictionaryKey: "LeafTimerAppStoreID") as? String
        guard let url = Self.reviewPageURL(appID: appID) else {
            return
        }
        UIApplication.shared.open(url)
    }

    static func reviewPageURL(appID: String?) -> URL? {
        guard let appID, !appID.isEmpty else {
            return nil
        }
        return URL(string: "https://apps.apple.com/app/id\(appID)?action=write-review")
    }
}
