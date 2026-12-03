import AppTrackingTransparency
import Foundation
import os
import StoreKit
import UIKit
#if canImport(GoogleMobileAds)
import GoogleMobileAds
#endif
#if canImport(UserMessagingPlatform)
import UserMessagingPlatform
#endif

/// Google AdMob 広告の初期化と UMP（EEA/UK同意）・ATT（トラッキング許可）を管理するサービス
@MainActor
final class AdService: ObservableObject {
    /// バナー広告ユニット ID（DEBUG 時はテスト広告、Release 本番ビルドでは本番 ID を使用）
    #if DEBUG
    static let bannerAdUnitID = "ca-app-pub-3940256099942544/2435281174"
    #else
    static let bannerAdUnitID = "ca-app-pub-4261439423960578/2440707258"
    #endif

    @Published private(set) var isInitialized = false
    /// UMP 同意状態に基づき広告リクエスト可能か（UMP 非導入環境では true）
    @Published private(set) var canRequestAds = false
    /// EEA/UK 等でプライバシーオプション（同意変更）の入口表示が必要か
    @Published private(set) var isPrivacyOptionsRequired = false
    private let logger = Logger(subsystem: "com.naritamasayuki.sleepapneacheck", category: "AdService")

    /// UMP 同意確認 → ATT 許可確認 → AdMob SDK 初期化の順で安全に実行する
    func configureIfNeeded() async {
        guard !isInitialized else { return }

        // 1. EEA/UK 向け UMP 同意情報の確認（Google CMP 要件対応）
        #if canImport(UserMessagingPlatform)
        let umpSucceeded = await requestUMPConsentIfNeeded()
        let info = ConsentInformation.shared
        if umpSucceeded || info.consentStatus != .unknown {
            // 取得に成功したとき、または前回までの同意状態が残っているときは UMP の判定に従う
            canRequestAds = info.canRequestAds
        } else {
            // 初回失敗（.unknown）のときは、ストアフロントと端末の地域の両方が分かっていて、
            // どちらも GDPR 対象外の場合に限ってフォールバックする（分からなければ広告を出さない）
            let storefront = await Storefront.current?.countryCode
            canRequestAds = Self.isConfirmedNonGDPRRegion(
                localeRegion: Locale.current.region?.identifier,
                storefrontAlpha3: storefront
            )
        }
        isPrivacyOptionsRequired = info.privacyOptionsRequirementStatus == .required
        #else
        canRequestAds = true
        #endif

        // 2. ATT（トラッキング許可）の確認
        if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
            // 画面描画が安定してから ATT ダイアログを表示
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            _ = await ATTrackingManager.requestTrackingAuthorization()
        }

        // 3. AdMob SDK の初期化（同意が得られない場合は SDK を開始せず広告も出さない）
        guard canRequestAds else { return }
        #if canImport(GoogleMobileAds)
        await withCheckedContinuation { continuation in
            MobileAds.shared.start { status in
                let adapters = status.adapterStatusesByClassName.keys.joined(separator: ", ")
                self.logger.info("AdMob SDK 初期化完了: \(adapters)")
                continuation.resume()
            }
        }
        #endif

        isInitialized = true
    }

    #if canImport(UserMessagingPlatform)
    /// UMP プライバシーオプション（広告同意の変更フォーム）を表示する
    func presentPrivacyOptions() async {
        guard let rootVC = Self.activeRootViewController else { return }
        do {
            try await ConsentForm.presentPrivacyOptionsForm(from: rootVC)
            canRequestAds = ConsentInformation.shared.canRequestAds
            isPrivacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
            // 後から同意された場合は、ここで SDK を開始してバナーを表示できるようにする
            if canRequestAds && !isInitialized {
                await configureIfNeeded()
            }
        } catch {
            logger.warning("UMP プライバシーオプション表示失敗: \(error.localizedDescription)")
        }
    }

    private func requestUMPConsentIfNeeded() async -> Bool {
        let parameters = RequestParameters()
        parameters.isTaggedForUnderAgeOfConsent = false

        do {
            try await ConsentInformation.shared.requestConsentInfoUpdate(with: parameters)
            if let rootVC = Self.activeRootViewController {
                try await ConsentForm.loadAndPresentIfRequired(from: rootVC)
            }
            return true
        } catch {
            logger.warning("UMP 同意処理スキップ: \(error.localizedDescription)")
            return false
        }
    }

    private static var activeRootViewController: UIViewController? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        return (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController
    }
    #else
    /// UMP 非導入ビルド用のダミー（SettingsView から無条件に呼べるようにする）
    func presentPrivacyOptions() async {}
    #endif

    /// 端末の地域とストアフロントの両方が分かっていて、どちらも GDPR 対象外のときだけ true（分からなければ false）
    nonisolated static func isConfirmedNonGDPRRegion(localeRegion: String?, storefrontAlpha3: String?) -> Bool {
        guard let region = localeRegion?.uppercased(), region.count == 2,
              let store = storefrontAlpha3?.uppercased(), store.count == 3 else { return false }
        return !gdprRegionCodes.contains(region) && !gdprStorefrontCodes.contains(store)
    }

    /// EU/EEA・英国・スイス（ISO 3166-1 alpha-2。EU 域内の海外県を含む）
    private nonisolated static let gdprRegionCodes: Set<String> = [
        "AT", "BE", "BG", "HR", "CY", "CZ", "DK", "EE", "FI", "FR", "DE", "GR", "HU", "IS", "IE", "IT",
        "LV", "LI", "LT", "LU", "MT", "NL", "NO", "PL", "PT", "RO", "SK", "SI", "ES", "SE", "GB", "CH",
        "RE", "GP", "MQ", "GF", "YT", "MF", "AX"
    ]

    /// 同じ地域のストアフロントコード（ISO 3166-1 alpha-3。EU 域内の海外県を含む）
    private nonisolated static let gdprStorefrontCodes: Set<String> = [
        "AUT", "BEL", "BGR", "HRV", "CYP", "CZE", "DNK", "EST", "FIN", "FRA", "DEU", "GRC", "HUN", "ISL",
        "IRL", "ITA", "LVA", "LIE", "LTU", "LUX", "MLT", "NLD", "NOR", "POL", "PRT", "ROU", "SVK", "SVN",
        "ESP", "SWE", "GBR", "CHE", "REU", "GLP", "MTQ", "GUF", "MYT", "MAF", "ALA"
    ]
}
