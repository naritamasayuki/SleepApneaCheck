import AppTrackingTransparency
import Foundation
import os
import UIKit
#if canImport(GoogleMobileAds)
import GoogleMobileAds
#endif
#if canImport(UserMessagingPlatform)
import UserMessagingPlatform
#endif

/// Google AdMob 広告の初期化と UMP（EEA/UK同意）・ATT（トラッキング許可）・1日1回インタースティシャルを管理するサービス
@MainActor
final class AdService: ObservableObject {
    /// 広告ユニット ID（DEBUG 時はテスト広告、Release 本番ビルドでは本番 ID を使用）
    #if DEBUG
    static let bannerAdUnitID = "ca-app-pub-3940256099942544/2435281174"
    static let rewardedAdUnitID: String? = "ca-app-pub-3940256099942544/1712485313"
    static let interstitialAdUnitID: String? = "ca-app-pub-3940256099942544/4411468910"
    #else
    static let bannerAdUnitID = "ca-app-pub-4261439423960578/2440707258"
    static let rewardedAdUnitID: String? = "ca-app-pub-4261439423960578/7369436972"
    static let interstitialAdUnitID: String? = "ca-app-pub-4261439423960578/2117110298"
    #endif

    private static let lastMorningInterstitialDayKey = "last_morning_interstitial_day"

    @Published private(set) var isInitialized = false
    /// UMP 同意状態に基づき広告リクエスト可能か（UMP 非導入環境では true）
    @Published private(set) var canRequestAds = false
    /// EEA/UK 等でプライバシーオプション（同意変更）の入口表示が必要か
    @Published private(set) var isPrivacyOptionsRequired = false

    #if canImport(GoogleMobileAds)
    private var morningInterstitialAd: InterstitialAd?
    #endif
    private var isLoadingInterstitial = false
    private let logger = Logger(subsystem: "com.naritamasayuki.sleepapneacheck", category: "AdService")

    // MARK: - 1日1回インタースティシャル判定ロジック（単体テスト可能）

    static func dayToken(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    /// 朝のレポート確認時間帯（4:00〜11:59）かどうかを判定する（就寝前の履歴閲覧で全画面広告を出さないため）
    static func isMorningWindow(now: Date, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: now)
        return (4..<12).contains(hour)
    }

    static func canPresentMorningInterstitialToday(
        isFeatureUnlocked: Bool,
        isRecording: Bool,
        isHighRisk: Bool = false,
        requireMorningWindow: Bool = true,
        defaults: UserDefaults = .standard,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        guard !isFeatureUnlocked, !isRecording, !isHighRisk else { return false }
        if requireMorningWindow && !isMorningWindow(now: now, calendar: calendar) {
            return false
        }
        let today = dayToken(for: now, calendar: calendar)
        return defaults.string(forKey: lastMorningInterstitialDayKey) != today
    }

    static func recordMorningInterstitialPresented(
        defaults: UserDefaults = .standard,
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        defaults.set(dayToken(for: now, calendar: calendar), forKey: lastMorningInterstitialDayKey)
    }

    // MARK: - 初期化 & UMP / ATT

    /// UMP 同意確認 → ATT 許可確認 → AdMob SDK 初期化の順で安全に実行する
    func configureIfNeeded() async {
        guard !isInitialized else { return }

        // 1. EEA/UK 向け UMP 同意情報の確認（Google CMP 要件対応）
        #if canImport(UserMessagingPlatform)
        await requestUMPConsentIfNeeded()
        let info = ConsentInformation.shared
        canRequestAds = info.canRequestAds
        isPrivacyOptionsRequired = info.privacyOptionsRequirementStatus == .required
        logger.info("UMP 同意確認完了: status=\(info.consentStatus.rawValue), canRequestAds=\(info.canRequestAds)")
        #else
        canRequestAds = true
        #endif

        // 2. ATT（トラッキング許可）の確認
        if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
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

    // MARK: - 朝のレポート閲覧後 1日1回インタースティシャル広告

    /// レポート詳細閲覧中にインタースティシャル広告を事前ロードする（Plus 加入・録音中・高リスク・夜間・本日表示済みの場合は何もしない）
    func preloadMorningInterstitialIfNeeded(
        isFeatureUnlocked: Bool,
        isRecording: Bool,
        isHighRisk: Bool = false
    ) async {
        #if canImport(GoogleMobileAds)
        guard let unitID = Self.interstitialAdUnitID,
              isInitialized,
              canRequestAds,
              Self.canPresentMorningInterstitialToday(
                  isFeatureUnlocked: isFeatureUnlocked,
                  isRecording: isRecording,
                  isHighRisk: isHighRisk
              ),
              morningInterstitialAd == nil,
              !isLoadingInterstitial else {
            return
        }

        isLoadingInterstitial = true
        defer { isLoadingInterstitial = false }

        do {
            morningInterstitialAd = try await InterstitialAd.load(with: unitID, request: Request())
        } catch {
            logger.warning("インタースティシャル広告ロード失敗: \(error.localizedDescription)")
            morningInterstitialAd = nil
        }
        #endif
    }

    /// レポート詳細を閉じた後に 1日1回だけインタースティシャル広告を表示する（録音中・Plus加入・高リスク・夜間は表示しない）
    func presentMorningInterstitialIfEligible(
        isFeatureUnlocked: Bool,
        isRecording: Bool,
        isHighRisk: Bool = false
    ) {
        #if canImport(GoogleMobileAds)
        guard canRequestAds,
              Self.canPresentMorningInterstitialToday(
                  isFeatureUnlocked: isFeatureUnlocked,
                  isRecording: isRecording,
                  isHighRisk: isHighRisk
              ),
              let ad = morningInterstitialAd,
              let rootVC = Self.activeRootViewController else {
            return
        }

        morningInterstitialAd = nil
        Self.recordMorningInterstitialPresented()
        ad.present(from: rootVC)
        #endif
    }

    #if canImport(UserMessagingPlatform)
    /// UMP プライバシーオプション（広告同意の変更フォーム）を表示する
    func presentPrivacyOptions() async {
        guard let rootVC = Self.activeRootViewController else { return }
        do {
            try await ConsentForm.presentPrivacyOptionsForm(from: rootVC)
            canRequestAds = ConsentInformation.shared.canRequestAds
            isPrivacyOptionsRequired = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
            if canRequestAds && !isInitialized {
                await configureIfNeeded()
            }
        } catch {
            logger.warning("UMP プライバシーオプション表示失敗: \(error.localizedDescription)")
        }
    }

    private func requestUMPConsentIfNeeded() async {
        let parameters = RequestParameters()
        parameters.isTaggedForUnderAgeOfConsent = false

        do {
            try await ConsentInformation.shared.requestConsentInfoUpdate(with: parameters)
            if let rootVC = Self.activeRootViewController {
                try await ConsentForm.loadAndPresentIfRequired(from: rootVC)
            }
        } catch {
            logger.warning("UMP 同意処理スキップ: \(error.localizedDescription)")
        }
    }
    #else
    /// UMP 非導入ビルド用のダミー（SettingsView から無条件に呼べるようにする）
    func presentPrivacyOptions() async {}
    #endif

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
