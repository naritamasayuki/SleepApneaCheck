import Foundation
import os
import SwiftUI

/// アプリ全体の状態管理と履歴永続化を担うストア
@MainActor
final class AppState: ObservableObject {
    @Published var screenings: [ScreeningResult] = []
    @Published var audioSessions: [SleepAudioSession] = []
    @Published var sensitivity: AudioSensitivity {
        didSet {
            UserDefaults.standard.set(sensitivity.rawValue, forKey: Self.sensitivityKey)
        }
    }
    @Published var audioRetentionDays: Int {
        didSet {
            UserDefaults.standard.set(audioRetentionDays, forKey: Self.retentionDaysKey)
            purgeExpiredAudio()
        }
    }
    @Published var alertErrorMessage: String?

    let repository: HistoryRepository
    private static let sensitivityKey = "audio_analysis_sensitivity"
    private static let retentionDaysKey = "audio_retention_days"
    private let logger = Logger(subsystem: "com.sleepapneacheck.app", category: "AppState")

    init(repository: HistoryRepository = HistoryRepository(), userDefaults: UserDefaults = .standard) {
        self.repository = repository
        let savedSensitivity = userDefaults.string(forKey: Self.sensitivityKey)
        self.sensitivity = savedSensitivity.flatMap(AudioSensitivity.init(rawValue:)) ?? .standard
        if let storedRetention = userDefaults.object(forKey: Self.retentionDaysKey) as? Int {
            self.audioRetentionDays = storedRetention
        } else {
            // 既存ユーザー（履歴ファイルあり）は従来どおり無期限、新規インストールのみ 30 日
            let defaultDays = repository.hasStoredHistory ? 0 : 30
            self.audioRetentionDays = defaultDays
            userDefaults.set(defaultDays, forKey: Self.retentionDaysKey)
        }
        loadHistory()
        purgeExpiredAudio()
    }

    /// 指定した保存日数で削除対象となる録音ファイル件数を返す
    func expiredAudioCount(forKeepDays days: Int, now: Date = Date()) -> Int {
        guard days > 0,
              let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: now) else {
            return 0
        }
        return audioSessions
            .filter { $0.recordedAt < cutoff }
            .compactMap(\.audioFileName)
            .filter { FileManager.default.fileExists(atPath: repository.audioFileURL(for: $0).path) }
            .count
    }

    /// 保存期間を超過した古い録音ファイルのみを整理する（解析結果の履歴は保持）
    func purgeExpiredAudio() {
        let removed = repository.purgeOldAudio(sessions: audioSessions, keepDays: audioRetentionDays)
        if removed > 0 {
            logger.info("保存期間超過の録音ファイルを削除しました: \(removed)件")
        }
    }

    /// 履歴を読み込む
    func loadHistory() {
        do {
            let store = try repository.load()
            screenings = store.screenings.sorted { $0.date > $1.date }
            audioSessions = store.audioSessions.sorted { $0.recordedAt > $1.recordedAt }
        } catch {
            logger.error("履歴読み込みエラー: \(error.localizedDescription)")
            alertErrorMessage = error.localizedDescription
        }
    }

    /// 問診結果を保存する
    func addScreeningResult(_ result: ScreeningResult) {
        screenings.insert(result, at: 0)
        persistHistory()
    }

    /// 睡眠録音解析結果を保存する（回収ファイル等でも日付降順を維持）
    func addAudioSession(_ session: SleepAudioSession) {
        audioSessions.append(session)
        audioSessions.sort { $0.recordedAt > $1.recordedAt }
        persistHistory()
    }

    /// 既存セッションの対策タグを更新する
    func updateAudioSessionTags(sessionID: UUID, tags: [SleepCareTag]) {
        guard let idx = audioSessions.firstIndex(where: { $0.id == sessionID }) else { return }
        audioSessions[idx].tags = tags
        persistHistory()
    }

    /// 既存セッションの起床時熟睡感・メモを更新する
    func updateAudioSessionJournal(sessionID: UUID, morningRating: Int?, note: String) {
        guard let idx = audioSessions.firstIndex(where: { $0.id == sessionID }) else { return }
        audioSessions[idx].morningRating = morningRating
        audioSessions[idx].note = note
        persistHistory()
    }

    /// 問診結果を削除する
    func deleteScreening(at offsets: IndexSet) {
        screenings.remove(atOffsets: offsets)
        persistHistory()
    }

    /// 睡眠録音セッションを削除する（関連音声ファイルも削除）
    func deleteAudioSession(at offsets: IndexSet) {
        for index in offsets {
            let session = audioSessions[index]
            repository.deleteAudioFile(named: session.audioFileName)
        }
        audioSessions.remove(atOffsets: offsets)
        persistHistory()
    }

    /// 全履歴を削除する
    func clearAllHistory() {
        do {
            try repository.clearAll()
            screenings = []
            audioSessions = []
        } catch {
            logger.error("履歴削除エラー: \(error.localizedDescription)")
            alertErrorMessage = error.localizedDescription
        }
    }

    private func persistHistory() {
        do {
            let store = HistoryStoreData(screenings: screenings, audioSessions: audioSessions)
            try repository.save(store)
        } catch {
            logger.error("履歴保存エラー: \(error.localizedDescription)")
            alertErrorMessage = error.localizedDescription
        }
    }
}

@main
struct SleepApneaCheckApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var notificationService = NotificationService()
    @StateObject private var adService = AdService()
    @StateObject private var plusService = PlusEntitlementService()
    @StateObject private var rewardedService = RewardedTrialService()
    @StateObject private var healthKitService = HealthKitService()
    @StateObject private var recorderService = AudioRecorderService()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
                .environmentObject(notificationService)
                .environmentObject(adService)
                .environmentObject(plusService)
                .environmentObject(rewardedService)
                .environmentObject(healthKitService)
                .environmentObject(recorderService)
                .task {
                    // XCTest 実行時は外部 SDK 初期化をスキップし、テストランナーの起動を安定させる
                    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
                        return
                    }
                    async let health: Void = healthKitService.refreshIfPreviouslyAuthorized()
                    // 初回起動はオンボーディングを閉じた後（ContentView の onDismiss）に開始する
                    if UserDefaults.standard.bool(forKey: "has_seen_onboarding") {
                        await adService.configureIfNeeded()
                    }
                    await health
                }
        }
    }
}
