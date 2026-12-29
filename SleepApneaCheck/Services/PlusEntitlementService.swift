import Foundation
import os
import StoreKit

/// 「睡眠ケア Plus」のアプリ内課金プロダクト定義
enum PlusProducts {
    static let groupID = "22607103"
    static let yearly = "com.sleepapneacheck.pro.yearly"
    static let monthly = "com.naritamasayuki.sleepapneacheck.pro.monthly"
    static let lifetime = "com.sleepapneacheck.pro.lifetime"

    static let allProductIDs: [String] = [yearly, monthly, lifetime]
    /// 権利の確認だけに使う旧ID（販売はしない）
    static let legacyProductIDs: Set<String> = ["com.sleepapneacheck.pro.monthly"]

    /// 与えられた製品IDが有効な Plus 対象ID（旧ID含む）かどうかを判定する
    static func isEntitledProductID(_ productID: String) -> Bool {
        allProductIDs.contains(productID) || legacyProductIDs.contains(productID)
    }
}

/// StoreKit 2 を用いた「睡眠ケア Plus」購入状態・リワード24時間お試しの管理サービス
@MainActor
final class PlusEntitlementService: ObservableObject {
    @Published private(set) var isPlus = false
    @Published private(set) var activeProductIDs: Set<String> = []
    @Published private(set) var willAutoRenew = false
    @Published private(set) var products: [Product] = []
    @Published private(set) var isLoadingProducts = false
    @Published private(set) var isPurchasing = false
    @Published private(set) var purchaseErrorMessage: String?
    @Published private(set) var infoMessage: String?
    @Published private(set) var rewardedTrialUntil: Date?
    @Published private(set) var dailyRewardCount = 0

    static let maxDailyRewardedTrials = 2
    private static let trialUntilKey = "rewarded_plus_trial_until"
    private static let trialDayKey = "rewarded_plus_trial_day"
    private static let trialCountKey = "rewarded_plus_trial_count"
    private static let trialEndedPromptKey = "rewarded_trial_end_prompt_shown_for"
    private static let paywallPromptShownKey = "plus_post_3_nights_prompt_shown"

    private let userDefaults: UserDefaults
    private let logger = Logger(subsystem: "com.naritamasayuki.sleepapneacheck", category: "PlusEntitlement")
    private var updatesTask: Task<Void, Never>?

    /// 24時間お試しが現在有効かどうか
    var isTrialActive: Bool {
        (rewardedTrialUntil ?? .distantPast) > Date()
    }

    /// Plus 詳細機能（対策効果の詳しい比較など）が解放されているか
    var isFeatureUnlocked: Bool {
        isPlus || isTrialActive
    }

    /// 本日さらにリワード広告で24時間お試しを受け取れるか
    var canClaimRewardedTrialToday: Bool {
        !isPlus && normalizedDailyRewardCount(now: Date()) < Self.maxDailyRewardedTrials
    }

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        self.rewardedTrialUntil = userDefaults.object(forKey: Self.trialUntilKey) as? Date
        self.dailyRewardCount = normalizedDailyRewardCount(now: Date())

        // XCTest 環境では StoreKit トランザクション監視を起動せず単体テストを安定させる
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
            return
        }

        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
                await self?.refreshEntitlements()
            }
        }
        Task { [weak self] in
            await self?.refreshEntitlements()
            await self?.loadProducts()
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    /// App Store から商品一覧を読み込む
    func loadProducts() async {
        guard !isLoadingProducts else { return }
        isLoadingProducts = true
        defer { isLoadingProducts = false }

        do {
            let loaded = try await Product.products(for: PlusProducts.allProductIDs)
            let order: [String: Int] = [
                PlusProducts.yearly: 0,
                PlusProducts.monthly: 1,
                PlusProducts.lifetime: 2
            ]
            products = loaded.sorted { (order[$0.id] ?? 99) < (order[$1.id] ?? 99) }
        } catch {
            logger.warning("StoreKit 商品取得失敗: \(error.localizedDescription)")
        }
    }

    /// 現在の購入権利（エンタイトルメント）と自動更新状態を再確認する
    func refreshEntitlements() async {
        var ids: Set<String> = []
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  transaction.revocationDate == nil else { continue }
            if PlusProducts.isEntitledProductID(transaction.productID) {
                ids.insert(transaction.productID)
            }
        }
        activeProductIDs = ids
        isPlus = !ids.isEmpty

        var renewing = false
        if let statuses = try? await Product.SubscriptionInfo.status(for: PlusProducts.groupID) {
            renewing = statuses.contains { status in
                if case .verified(let renewalInfo) = status.renewalInfo {
                    return renewalInfo.willAutoRenew
                }
                return false
            }
        }
        willAutoRenew = renewing
    }

    /// 指定された商品を購入する
    @discardableResult
    func purchase(_ product: Product) async -> Bool {
        isPurchasing = true
        purchaseErrorMessage = nil
        infoMessage = nil
        defer { isPurchasing = false }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    await refreshEntitlements()
                    return true
                case .unverified(_, let error):
                    logger.warning("トランザクション検証失敗: \(error.localizedDescription)")
                    purchaseErrorMessage = String(localized: "plus.error.unverified")
                    return false
                }
            case .pending:
                infoMessage = String(localized: "plus.purchase.pending")
                return false
            case .userCancelled:
                return false
            @unknown default:
                return false
            }
        } catch {
            logger.error("購入処理失敗: \(error.localizedDescription)")
            purchaseErrorMessage = error.localizedDescription
            return false
        }
    }

    /// 購入を復元する
    func restorePurchases() async {
        isPurchasing = true
        purchaseErrorMessage = nil
        infoMessage = nil
        defer { isPurchasing = false }

        do {
            try await AppStore.sync()
            await refreshEntitlements()
            if !isPlus {
                infoMessage = String(localized: "plus.restore.nothing_found")
            }
        } catch StoreKitError.userCancelled {
            // ユーザーキャンセル時はアラートを出さない
        } catch {
            logger.warning("購入復元失敗: \(error.localizedDescription)")
            purchaseErrorMessage = String(localized: "plus.restore.failed")
        }
    }

    /// リワード広告視聴完了後に24時間のお試し利用権を付与する（1日2回まで）
    @discardableResult
    func grantRewardedTrial(now: Date = Date()) -> Bool {
        let count = normalizedDailyRewardCount(now: now)
        guard !isPlus, count < Self.maxDailyRewardedTrials else { return false }

        let dayKey = Self.dayIdentifier(for: now)
        let until = now.addingTimeInterval(24 * 60 * 60)
        userDefaults.set(dayKey, forKey: Self.trialDayKey)
        userDefaults.set(count + 1, forKey: Self.trialCountKey)
        userDefaults.set(until, forKey: Self.trialUntilKey)

        dailyRewardCount = count + 1
        rewardedTrialUntil = until
        return true
    }

    /// 録音3夜分たまった際の初回 Paywall 案内を表示すべきか判定し、表示フラグを更新する
    func shouldShowPostThirdNightPrompt(realSessionCount: Int) -> Bool {
        guard !isPlus, realSessionCount >= 3 else { return false }
        guard !userDefaults.bool(forKey: Self.paywallPromptShownKey) else { return false }
        userDefaults.set(true, forKey: Self.paywallPromptShownKey)
        return true
    }

    /// リワード24時間お試しの終了後に1回だけ Paywall 案内を表示すべきか判定する
    func shouldShowTrialEndedPrompt(now: Date = Date()) -> Bool {
        guard !isPlus, let until = rewardedTrialUntil, until <= now else { return false }
        let token = String(Int(until.timeIntervalSince1970))
        guard userDefaults.string(forKey: Self.trialEndedPromptKey) != token else { return false }
        userDefaults.set(token, forKey: Self.trialEndedPromptKey)
        return true
    }

    /// エラーアラートメッセージをクリアする
    func clearError() {
        purchaseErrorMessage = nil
    }

    /// 案内アラートメッセージをクリアする
    func clearInfo() {
        infoMessage = nil
    }

    private func normalizedDailyRewardCount(now: Date) -> Int {
        let today = Self.dayIdentifier(for: now)
        let storedDay = userDefaults.string(forKey: Self.trialDayKey)
        if storedDay == today {
            return userDefaults.integer(forKey: Self.trialCountKey)
        }
        return 0
    }

    private static func dayIdentifier(for date: Date) -> String {
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(comps.year ?? 0)-\(comps.month ?? 0)-\(comps.day ?? 0)"
    }
}
