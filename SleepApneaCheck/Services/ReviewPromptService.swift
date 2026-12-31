import Foundation

/// App Store レビュー依頼（SKStoreReviewController / requestReview）の適切な表示タイミングを判定するサービス
enum ReviewPromptService {
    private static let completedCountKey = "review_completed_action_count"
    private static let lastPromptDateKey = "review_last_prompt_date"
    private static let seenSessionIDsKey = "review_seen_session_ids"

    /// レビュー依頼を行う節目回数
    static let triggerMilestones: Set<Int> = [3, 10, 25]
    /// 連続表示を避けるための最小クールダウン期間（30日）
    static let minimumCooldownSeconds: TimeInterval = 30 * 24 * 3600

    /// 指定セッションの初回表示かどうかを判定して記録する（同じ録音の再表示で回数を水増ししない）
    static func markFirstView(of id: UUID, defaults: UserDefaults = .standard) -> Bool {
        var seen = defaults.stringArray(forKey: seenSessionIDsKey) ?? []
        let idString = id.uuidString
        guard !seen.contains(idString) else { return false }
        seen.append(idString)
        defaults.set(Array(seen.suffix(200)), forKey: seenSessionIDsKey)
        return true
    }

    /// 完了アクションを記録し、レビュー依頼の節目に到達しているか判定する（表示記録は markPrompted で行う）
    @discardableResult
    static func isMilestoneReached(
        defaults: UserDefaults = .standard,
        now: Date = Date()
    ) -> Bool {
        let newCount = defaults.integer(forKey: completedCountKey) + 1
        defaults.set(newCount, forKey: completedCountKey)

        guard triggerMilestones.contains(newCount) else {
            return false
        }

        if let lastDate = defaults.object(forKey: lastPromptDateKey) as? Date,
           now.timeIntervalSince(lastDate) < minimumCooldownSeconds {
            return false
        }

        return true
    }

    /// 実際にレビュー依頼を表示した日時を記録する
    static func markPrompted(
        defaults: UserDefaults = .standard,
        now: Date = Date()
    ) {
        defaults.set(now, forKey: lastPromptDateKey)
    }

    /// 節目到達時に依頼を見送った場合、次回の前向きな夜に再判定できるようカウントを1戻す
    static func deferMilestone(defaults: UserDefaults = .standard) {
        let current = defaults.integer(forKey: completedCountKey)
        if current > 0 {
            defaults.set(current - 1, forKey: completedCountKey)
        }
    }

    /// 完了アクションを記録し、レビュー依頼を表示すべきかどうかを返す（互換ヘルパー）
    @discardableResult
    static func recordActionAndShouldPrompt(
        defaults: UserDefaults = .standard,
        now: Date = Date()
    ) -> Bool {
        guard isMilestoneReached(defaults: defaults, now: now) else {
            return false
        }
        markPrompted(defaults: defaults, now: now)
        return true
    }
}
