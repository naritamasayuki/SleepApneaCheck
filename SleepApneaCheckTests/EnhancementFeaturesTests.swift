import XCTest
@testable import SleepApneaCheck

final class EnhancementFeaturesTests: XCTestCase {

    func testDoctorReportPDFGenerationCreatesValidPDF() throws {
        let screening = ScreeningCalculator.evaluate(
            stopBangInput: StopBangInput(snoring: true, tired: true, isMale: true),
            essAnswers: [1, 2, 1, 1, 2, 0, 1, 0]
        )
        var session = AudioAnalyzer.generateSimulatedSession()
        session.tags = [.sidePillow, .mouthTape]

        let url = ReportExportService.generateDoctorReportPDF(
            screenings: [screening],
            audioSessions: [session]
        )
        XCTAssertNotNil(url)
        let data = try Data(contentsOf: url!)
        // PDF ヘッダ "%PDF" が含まれることを検証
        let header = String(data: data.prefix(4), encoding: .ascii)
        XCTAssertEqual(header, "%PDF")
        try? FileManager.default.removeItem(at: url!)
    }

    func testReviewPromptMilestonesAndCooldown() {
        let suiteName = "ReviewPromptTests_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

        // 1回目・2回目は表示しない、3回目で表示
        XCTAssertFalse(ReviewPromptService.recordActionAndShouldPrompt(defaults: defaults, now: baseDate))
        XCTAssertFalse(ReviewPromptService.recordActionAndShouldPrompt(defaults: defaults, now: baseDate))
        XCTAssertTrue(ReviewPromptService.recordActionAndShouldPrompt(defaults: defaults, now: baseDate))

        // 4〜9回目は表示しない
        for _ in 4...9 {
            XCTAssertFalse(ReviewPromptService.recordActionAndShouldPrompt(defaults: defaults, now: baseDate))
        }

        // 10回目でも30日以内ならクールダウンで表示しない
        let withinCooldown = baseDate.addingTimeInterval(5 * 24 * 3600)
        XCTAssertFalse(ReviewPromptService.recordActionAndShouldPrompt(defaults: defaults, now: withinCooldown))
    }

    func testSleepAudioSessionBackwardCompatibleDecodeWithoutTags() throws {
        // 旧バージョン JSON（tags キーなし）でもクラッシュせず空配列として復号できること
        let legacyJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "recordedAt": "2026-11-22T00:00:00Z",
          "durationSeconds": 60,
          "events": [],
          "normalizedLevels": [0.1, 0.2],
          "snoringDurationSeconds": 5,
          "apneaPauseCount": 1,
          "longestPauseSeconds": 12,
          "isSimulated": true
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(SleepAudioSession.self, from: Data(legacyJSON.utf8))
        XCTAssertTrue(decoded.tags.isEmpty)
        XCTAssertEqual(decoded.apneaPauseCount, 1)
    }

    @MainActor
    func testAdBannerUnitIDIsConfigured() {
        XCTAssertTrue(AdService.bannerAdUnitID.hasPrefix("ca-app-pub-"))
        XCTAssertTrue(AdService.bannerAdUnitID.contains("/"))
        XCTAssertNotNil(AdService.rewardedAdUnitID)
        XCTAssertNotNil(AdService.interstitialAdUnitID)
    }

    @MainActor
    func testMorningInterstitialDailyCapAndPlusSuppression() {
        let suiteName = "MorningInterstitialTests_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
        let day1 = Date(timeIntervalSince1970: 1_700_000_000)

        // Plus 解禁中・録音中・高リスクは表示しない
        XCTAssertFalse(AdService.canPresentMorningInterstitialToday(isFeatureUnlocked: true, isRecording: false, defaults: defaults, now: day1, calendar: calendar))
        XCTAssertFalse(AdService.canPresentMorningInterstitialToday(isFeatureUnlocked: false, isRecording: true, defaults: defaults, now: day1, calendar: calendar))
        XCTAssertFalse(AdService.canPresentMorningInterstitialToday(isFeatureUnlocked: false, isRecording: false, isHighRisk: true, defaults: defaults, now: day1, calendar: calendar))

        // 夜間（22:00 JST）は表示しない
        let night = calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 22, minute: 0))!
        XCTAssertFalse(AdService.isMorningWindow(now: night, calendar: calendar))
        XCTAssertFalse(AdService.canPresentMorningInterstitialToday(isFeatureUnlocked: false, isRecording: false, defaults: defaults, now: night, calendar: calendar))

        // 朝（07:13 JST）の初回は表示可能 → 表示記録後は同日2回目を抑制
        XCTAssertTrue(AdService.isMorningWindow(now: day1, calendar: calendar))
        XCTAssertTrue(AdService.canPresentMorningInterstitialToday(isFeatureUnlocked: false, isRecording: false, defaults: defaults, now: day1, calendar: calendar))
        AdService.recordMorningInterstitialPresented(defaults: defaults, now: day1, calendar: calendar)
        XCTAssertFalse(AdService.canPresentMorningInterstitialToday(isFeatureUnlocked: false, isRecording: false, defaults: defaults, now: day1, calendar: calendar))

        // 翌日になれば再び 1 回表示可能
        let day2 = day1.addingTimeInterval(24 * 3600)
        XCTAssertTrue(AdService.canPresentMorningInterstitialToday(isFeatureUnlocked: false, isRecording: false, defaults: defaults, now: day2, calendar: calendar))
    }

    func testLegacyMonthlyProductIDIsStillEntitled() {
        XCTAssertTrue(PlusProducts.isEntitledProductID("com.sleepapneacheck.pro.monthly"))
        XCTAssertTrue(PlusProducts.isEntitledProductID(PlusProducts.monthly))
        XCTAssertTrue(PlusProducts.isEntitledProductID(PlusProducts.yearly))
        XCTAssertTrue(PlusProducts.isEntitledProductID(PlusProducts.lifetime))
        XCTAssertFalse(PlusProducts.isEntitledProductID("com.example.unknown"))
    }

    func testReviewPromptMarkFirstViewDeduplicatesSession() {
        let suiteName = "ReviewFirstViewTests_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let id1 = UUID()
        let id2 = UUID()
        XCTAssertTrue(ReviewPromptService.markFirstView(of: id1, defaults: defaults))
        XCTAssertFalse(ReviewPromptService.markFirstView(of: id1, defaults: defaults))
        XCTAssertTrue(ReviewPromptService.markFirstView(of: id2, defaults: defaults))
    }

    func testReviewPromptDeferMilestoneDoesNotConsumeCooldown() {
        let suiteName = "ReviewDeferTests_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let base = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertFalse(ReviewPromptService.isMilestoneReached(defaults: defaults, now: base))
        XCTAssertFalse(ReviewPromptService.isMilestoneReached(defaults: defaults, now: base))
        // 3回目で節目に到達するが、見送り（★1〜2）時はカウントを戻し、次回に再到達する
        XCTAssertTrue(ReviewPromptService.isMilestoneReached(defaults: defaults, now: base))
        ReviewPromptService.deferMilestone(defaults: defaults)
        XCTAssertTrue(ReviewPromptService.isMilestoneReached(defaults: defaults, now: base))
        ReviewPromptService.markPrompted(defaults: defaults, now: base)
        // 表示記録後は再表示しない
        XCTAssertFalse(ReviewPromptService.isMilestoneReached(defaults: defaults, now: base))
    }

    func testPurgeOldAudioRemovesOnlyExpiredFiles() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("PurgeTest_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let repo = HistoryRepository(baseDirectoryURL: tempDir)
        let audioDir = try repo.ensureAudioDirectoryURL()
        let oldURL = audioDir.appendingPathComponent("old.m4a")
        let recentURL = audioDir.appendingPathComponent("recent.m4a")
        try Data("old".utf8).write(to: oldURL)
        try Data("new".utf8).write(to: recentURL)

        let now = Date()
        let oldSession = SleepAudioSession(
            recordedAt: now.addingTimeInterval(-40 * 24 * 3600),
            durationSeconds: 3600,
            audioFileName: "old.m4a",
            events: [],
            normalizedLevels: [],
            snoringDurationSeconds: 0,
            apneaPauseCount: 0,
            longestPauseSeconds: 0
        )
        let recentSession = SleepAudioSession(
            recordedAt: now.addingTimeInterval(-5 * 24 * 3600),
            durationSeconds: 3600,
            audioFileName: "recent.m4a",
            events: [],
            normalizedLevels: [],
            snoringDurationSeconds: 0,
            apneaPauseCount: 0,
            longestPauseSeconds: 0
        )

        let removed = repo.purgeOldAudio(sessions: [oldSession, recentSession], keepDays: 30, now: now)
        XCTAssertEqual(removed, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: recentURL.path))

        // keepDays == 0 (無期限) は削除しない
        XCTAssertEqual(repo.purgeOldAudio(sessions: [recentSession], keepDays: 0, now: now), 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: recentURL.path))
    }

    @MainActor
    func testRetentionDefaultProtectsExistingUsersAndCountsExpiredFiles() throws {
        let suiteName = "RetentionDefaultTests_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // 新規インストール（履歴なし）→ 初期値 30 日
        let newTemp = FileManager.default.temporaryDirectory.appendingPathComponent("NewUser_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: newTemp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: newTemp) }
        let newState = AppState(repository: HistoryRepository(baseDirectoryURL: newTemp), userDefaults: defaults)
        XCTAssertEqual(newState.audioRetentionDays, 30)

        // 既存ユーザー（history.json あり・キー未設定）→ 初期値 0（無期限）で古い録音を消さない
        let existingSuite = "RetentionExistingTests_\(UUID().uuidString)"
        let existingDefaults = UserDefaults(suiteName: existingSuite)!
        defer { existingDefaults.removePersistentDomain(forName: existingSuite) }

        let oldTemp = FileManager.default.temporaryDirectory.appendingPathComponent("OldUser_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: oldTemp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: oldTemp) }
        let repo = HistoryRepository(baseDirectoryURL: oldTemp)
        let audioDir = try repo.ensureAudioDirectoryURL()
        let oldURL = audioDir.appendingPathComponent("keep_me.m4a")
        try Data("audio".utf8).write(to: oldURL)

        let oldSession = SleepAudioSession(
            recordedAt: Date().addingTimeInterval(-60 * 24 * 3600),
            durationSeconds: 3600,
            audioFileName: "keep_me.m4a",
            events: [],
            normalizedLevels: [],
            snoringDurationSeconds: 0,
            apneaPauseCount: 0,
            longestPauseSeconds: 0
        )
        try repo.save(HistoryStoreData(screenings: [], audioSessions: [oldSession]))

        let existingState = AppState(repository: repo, userDefaults: existingDefaults)
        XCTAssertEqual(existingState.audioRetentionDays, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: oldURL.path))
        XCTAssertEqual(existingState.expiredAudioCount(forKeepDays: 30), 1)
        XCTAssertEqual(existingState.expiredAudioCount(forKeepDays: 0), 0)
    }

    func testScreeningProgramProgressFiltersSimulatedAndShortNights() {
        let shortReal = SleepAudioSession(durationSeconds: 3600, events: [], normalizedLevels: [], snoringDurationSeconds: 0, apneaPauseCount: 0, longestPauseSeconds: 0)
        let simulatedLong = SleepAudioSession(durationSeconds: 4 * 3600, events: [], normalizedLevels: [], snoringDurationSeconds: 0, apneaPauseCount: 0, longestPauseSeconds: 0, isSimulated: true)
        let validNights = (0..<3).map { i in
            SleepAudioSession(
                recordedAt: Date().addingTimeInterval(Double(-i) * 86400),
                durationSeconds: 3 * 3600,
                events: [],
                normalizedLevels: [],
                snoringDurationSeconds: 600,
                apneaPauseCount: 0,
                longestPauseSeconds: 0,
                tags: [.cpap]
            )
        }

        let all = [shortReal, simulatedLong] + validNights
        XCTAssertEqual(ScreeningProgram.progress(all), 3)
        XCTAssertEqual(ScreeningProgram.remainingNights(all), 4)
        XCTAssertFalse(ScreeningProgram.isComplete(all))

        let sevenValid = (0..<8).map { _ in
            SleepAudioSession(durationSeconds: 2 * 3600, events: [], normalizedLevels: [], snoringDurationSeconds: 0, apneaPauseCount: 0, longestPauseSeconds: 0)
        }
        XCTAssertEqual(ScreeningProgram.progress(sevenValid), 7)
        XCTAssertEqual(ScreeningProgram.remainingNights(sevenValid), 0)
        XCTAssertTrue(ScreeningProgram.isComplete(sevenValid))
    }

    func testAnalysisStartOffsetInFileRestoresDelayFromFilename() {
        let recordingStartEpoch = 1_700_000_000.0
        let delaySeconds = 1800.0
        let session = SleepAudioSession(
            recordedAt: Date(timeIntervalSince1970: recordingStartEpoch + delaySeconds),
            durationSeconds: 7200,
            audioFileName: "sleep_\(Int(recordingStartEpoch)).m4a",
            events: [],
            normalizedLevels: [],
            snoringDurationSeconds: 100,
            apneaPauseCount: 0,
            longestPauseSeconds: 0,
            isSimulated: false
        )
        XCTAssertEqual(session.analysisStartOffsetInFile, delaySeconds, accuracy: 1.0)

        let simulated = SleepAudioSession(
            recordedAt: Date(),
            durationSeconds: 60,
            audioFileName: nil,
            events: [],
            normalizedLevels: [],
            snoringDurationSeconds: 10,
            apneaPauseCount: 1,
            longestPauseSeconds: 12,
            isSimulated: true
        )
        XCTAssertEqual(simulated.analysisStartOffsetInFile, 0.0)
    }

    func testAutoStopDurationCalculation() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!

        // 無効時は12時間上限
        let disabledDuration = NotificationService.calculateAutoStopDuration(enabled: false, hour: 7, minute: 0)
        XCTAssertEqual(disabledDuration, 12 * 3600, accuracy: 0.1)

        // 23:00開始 -> 翌07:00設定 = 8時間
        let night = calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 23, minute: 0))!
        let eightHours = NotificationService.calculateAutoStopDuration(enabled: true, hour: 7, minute: 0, now: night, calendar: calendar)
        XCTAssertEqual(eightHours, 8 * 3600, accuracy: 1.0)

        // 02:00開始 -> 同日07:00設定 = 5時間
        let lateNight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 2, minute: 0))!
        let fiveHours = NotificationService.calculateAutoStopDuration(enabled: true, hour: 7, minute: 0, now: lateNight, calendar: calendar)
        XCTAssertEqual(fiveHours, 5 * 3600, accuracy: 1.0)

        // 10分先の設定 -> 下限30分にクランプ
        let tenMinBefore = calendar.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 6, minute: 50))!
        let clampedMin = NotificationService.calculateAutoStopDuration(enabled: true, hour: 7, minute: 0, now: tenMinBefore, calendar: calendar)
        XCTAssertEqual(clampedMin, 1800, accuracy: 1.0)

        // 15時間先の設定 -> 上限12時間にクランプ
        let afternoon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 16, minute: 0))!
        let clampedMax = NotificationService.calculateAutoStopDuration(enabled: true, hour: 7, minute: 0, now: afternoon, calendar: calendar)
        XCTAssertEqual(clampedMax, 12 * 3600, accuracy: 1.0)
    }

    @MainActor
    func testPlusEntitlementRewardedTrialAndPromptLimit() {
        let suiteName = "com.naritamasayuki.sleepapneacheck.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let service = PlusEntitlementService(userDefaults: defaults)
        XCTAssertFalse(service.isPlus)
        XCTAssertFalse(service.isFeatureUnlocked)
        XCTAssertTrue(service.canClaimRewardedTrialToday)

        let now = Date()
        XCTAssertTrue(service.grantRewardedTrial(now: now))
        XCTAssertTrue(service.isTrialActive)
        XCTAssertTrue(service.isFeatureUnlocked)
        XCTAssertTrue(service.grantRewardedTrial(now: now))
        // 1日2回制限
        XCTAssertFalse(service.canClaimRewardedTrialToday)
        XCTAssertFalse(service.grantRewardedTrial(now: now))

        // 3夜未満では表示しない。3夜以上で1回だけ true、2回目は false
        XCTAssertFalse(service.shouldShowPostThirdNightPrompt(realSessionCount: 2))
        XCTAssertTrue(service.shouldShowPostThirdNightPrompt(realSessionCount: 3))
        XCTAssertFalse(service.shouldShowPostThirdNightPrompt(realSessionCount: 4))

        // お試し期限終了後の案内は1回だけ true
        let after25Hours = now.addingTimeInterval(25 * 3600)
        XCTAssertTrue(service.shouldShowTrialEndedPrompt(now: after25Hours))
        XCTAssertFalse(service.shouldShowTrialEndedPrompt(now: after25Hours))
    }

    func testRemedyComparisonMinimumNightsGuard() {
        let withTag = (0..<2).map { _ in
            SleepAudioSession(durationSeconds: 3600, events: [], normalizedLevels: [], snoringDurationSeconds: 100, apneaPauseCount: 1, longestPauseSeconds: 10, tags: [.sidePillow])
        }
        let withoutTag = (0..<3).map { _ in
            SleepAudioSession(durationSeconds: 3600, events: [], normalizedLevels: [], snoringDurationSeconds: 300, apneaPauseCount: 3, longestPauseSeconds: 12)
        }
        let insufficient = RemedyAnalyticsService.analyze(sessions: withTag + withoutTag)
        XCTAssertEqual(insufficient.first?.hasSufficientDataForComparison, false)
        XCTAssertEqual(insufficient.first?.additionalNightsNeeded, 1)

        let extraWithTag = SleepAudioSession(durationSeconds: 3600, events: [], normalizedLevels: [], snoringDurationSeconds: 100, apneaPauseCount: 1, longestPauseSeconds: 10, tags: [.sidePillow])
        let sufficient = RemedyAnalyticsService.analyze(sessions: withTag + [extraWithTag] + withoutTag)
        XCTAssertEqual(sufficient.first?.hasSufficientDataForComparison, true)
        XCTAssertEqual(sufficient.first?.additionalNightsNeeded, 0)
    }

    func testUserStageOrdersTagsAndPlusGate() {
        let diagnosedOrder = SleepCareTag.ordered(for: .diagnosedOnTherapy)
        XCTAssertEqual(diagnosedOrder.prefix(2), [.cpap, .mouthpiece])
        XCTAssertEqual(Set(diagnosedOrder), Set(SleepCareTag.allCases))

        let undiagnosedOrder = SleepCareTag.ordered(for: .undiagnosed)
        XCTAssertEqual(undiagnosedOrder.first, .sidePillow)
        XCTAssertEqual(Set(undiagnosedOrder), Set(SleepCareTag.allCases))

        XCTAssertFalse(PlusGate.canExportMultiNight(isPlus: false))
        XCTAssertTrue(PlusGate.canExportMultiNight(isPlus: true))
        XCTAssertFalse(PlusGate.canOverlayWatchInPDF(isPlus: false))
        XCTAssertTrue(PlusGate.canOverlayWatchInPDF(isPlus: true))
    }
}
