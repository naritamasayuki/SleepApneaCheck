import Foundation

/// 受診準備のための「7晩プログラム」進捗計算ヘルパー（非医療・記録継続の目安）
enum ScreeningProgram {
    static let targetNights = 7
    /// 有効な1晩としてカウントする最低録音時間（2時間）
    static let minimumNightDuration: TimeInterval = 2 * 3600

    /// デモを除外し、2時間以上の有効な録音セッションのみを新しい順に返す
    static func validNights(_ sessions: [SleepAudioSession]) -> [SleepAudioSession] {
        sessions
            .filter { !$0.isSimulated && $0.durationSeconds >= minimumNightDuration }
            .sorted { $0.recordedAt > $1.recordedAt }
    }

    /// 現在の進捗（0〜7）
    static func progress(_ sessions: [SleepAudioSession]) -> Int {
        min(validNights(sessions).count, targetNights)
    }

    /// 達成まであと何晩必要か
    static func remainingNights(_ sessions: [SleepAudioSession]) -> Int {
        max(0, targetNights - progress(sessions))
    }

    /// 7晩プログラムを達成済みか
    static func isComplete(_ sessions: [SleepAudioSession]) -> Bool {
        progress(sessions) >= targetNights
    }
}
