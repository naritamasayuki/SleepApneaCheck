import Foundation
import os
import UIKit
#if canImport(GoogleMobileAds)
import GoogleMobileAds
#endif

/// リワード広告視聴で「睡眠ケア Plus」の比較機能を24時間試せるようにするサービス
@MainActor
final class RewardedTrialService: ObservableObject {
    @Published private(set) var isReady = false
    @Published private(set) var isLoading = false

    #if canImport(GoogleMobileAds)
    private var rewardedAd: RewardedAd?
    #endif
    private let logger = Logger(subsystem: "com.naritamasayuki.sleepapneacheck", category: "RewardedTrial")

    /// リワード広告を事前ロードする（Ad Unit ID 未設定の Release ビルドでは何もしない）
    func preload(adService: AdService, plusService: PlusEntitlementService, isRecording: Bool) async {
        #if canImport(GoogleMobileAds)
        guard let unitID = AdService.rewardedAdUnitID,
              adService.isInitialized,
              adService.canRequestAds,
              !plusService.isPlus,
              !isRecording,
              plusService.canClaimRewardedTrialToday,
              rewardedAd == nil,
              !isLoading else {
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            rewardedAd = try await RewardedAd.load(with: unitID, request: Request())
            isReady = rewardedAd != nil
        } catch {
            logger.warning("リワード広告ロード失敗: \(error.localizedDescription)")
            rewardedAd = nil
            isReady = false
        }
        #else
        isReady = false
        #endif
    }

    /// リワード広告を表示し、視聴完了時に24時間お試しを付与する
    func present(adService: AdService, plusService: PlusEntitlementService) {
        #if canImport(GoogleMobileAds)
        guard adService.canRequestAds,
              let ad = rewardedAd,
              let rootVC = Self.activeRootViewController else {
            return
        }

        rewardedAd = nil
        isReady = false

        ad.present(from: rootVC) { [weak plusService] in
            Task { @MainActor in
                _ = plusService?.grantRewardedTrial()
            }
        }
        #endif
    }

    private static var activeRootViewController: UIViewController? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        var top = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
