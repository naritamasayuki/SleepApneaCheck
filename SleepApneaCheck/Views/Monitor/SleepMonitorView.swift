import SwiftUI
import UIKit
import UserNotifications

/// 睡眠音声の録音・簡易解析画面
struct SleepMonitorView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var recorderService: AudioRecorderService
    @EnvironmentObject private var notificationService: NotificationService
    @EnvironmentObject private var plusService: PlusEntitlementService
    @EnvironmentObject private var adService: AdService

    @AppStorage("auto_stop_enabled") private var autoStopEnabled = false
    @AppStorage("auto_stop_hour") private var autoStopHour = 7
    @AppStorage("auto_stop_minute") private var autoStopMinute = 0

    @State private var isAnalyzing = false
    @State private var selectedSession: SleepAudioSession?
    @State private var showPlusPaywall = false
    @State private var lastShownSessionWasHighRisk = false
    @State private var lastShownSessionWasSimulated = false
    @State private var childWillRequestReview = false
    @State private var selectedTags: [SleepCareTag] = []
    @State private var delayMinutes: Int = 0
    @State private var wakeUpTime: Date = Calendar.current.date(bySettingHour: 7, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var recorderErrorMessage: String?
    @State private var showPermissionSettingsAlert = false
    @State private var showStopConfirm = false
    @State private var showLowBatteryWarning = false
    @State private var acknowledgedLowBattery = false
    @State private var orphanedAudioURLs: [URL] = []

    private let delayOptions = [0, 10, 20, 30]

    private var isCountingDownDelay: Bool {
        recorderService.remainingDelaySeconds > 0
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    CompactDisclaimer()

                    if !recorderService.isRecording && !isAnalyzing {
                        let progress = ScreeningProgram.progress(appState.audioSessions)
                        let remaining = ScreeningProgram.remainingNights(appState.audioSessions)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label(
                                    String(localized: "program.card.title \(progress) \(ScreeningProgram.targetNights)"),
                                    systemImage: progress >= ScreeningProgram.targetNights ? "checkmark.seal.fill" : "calendar.badge.clock"
                                )
                                .font(.subheadline.bold())
                                .foregroundStyle(progress >= ScreeningProgram.targetNights ? .green : .blue)
                                Spacer()
                                Text("\(progress)/\(ScreeningProgram.targetNights)")
                                    .font(.caption.bold().monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            ProgressView(value: Double(progress), total: Double(ScreeningProgram.targetNights))
                                .tint(progress >= ScreeningProgram.targetNights ? .green : .blue)
                            Text(
                                progress >= ScreeningProgram.targetNights
                                    ? String(localized: "program.card.complete")
                                    : String(localized: "program.card.remaining \(remaining)")
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }

                    if let firstOrphan = orphanedAudioURLs.first, !recorderService.isRecording, !isAnalyzing {
                        VStack(alignment: .leading, spacing: 10) {
                            Label(String(localized: "monitor.orphan.title"), systemImage: "waveform.badge.exclamationmark")
                                .font(.subheadline.bold())
                                .foregroundStyle(.orange)
                            Text(String(localized: "monitor.orphan.description"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 10) {
                                Button(role: .destructive) {
                                    discardOrphanedAudio(at: firstOrphan)
                                } label: {
                                    Text(String(localized: "monitor.orphan.discard"))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)

                                Button {
                                    Task {
                                        await recoverOrphanedAudio(at: firstOrphan)
                                    }
                                } label: {
                                    Text(String(localized: "monitor.orphan.analyze"))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                        .padding()
                        .background(Color.orange.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }

                    // 録音ステータスカード
                    VStack(spacing: 16) {
                        ZStack {
                            Circle()
                                .fill(recorderService.isRecording ? Color.red.opacity(0.15) : Color.blue.opacity(0.12))
                                .frame(width: 140, height: 140)
                                .scaleEffect(recorderService.isRecording ? 1.0 + recorderService.currentMeterLevel * 0.2 : 1.0)
                                .animation(.easeOut(duration: 0.15), value: recorderService.currentMeterLevel)

                            Image(systemName: recorderService.isRecording ? "waveform" : "mic.fill")
                                .font(.system(size: 48))
                                .foregroundStyle(recorderService.isRecording ? .red : .blue)
                        }

                        if isCountingDownDelay {
                            VStack(spacing: 8) {
                                Text(String(localized: "monitor.delay.counting_down"))
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.orange)
                                Text(formattedDuration(TimeInterval(recorderService.remainingDelaySeconds)))
                                    .font(.largeTitle.weight(.bold))
                                    .foregroundStyle(.orange)
                                    .monospacedDigit()
                            }
                        } else {
                            let effectiveElapsed = max(0, recorderService.elapsedSeconds - recorderService.configuredDelaySeconds)
                            Text(formattedDuration(effectiveElapsed))
                                .font(.largeTitle.weight(.bold))
                                .monospacedDigit()
                        }

                        // 音量レベルメーター
                        ProgressView(value: recorderService.currentMeterLevel)
                            .tint(recorderService.isRecording ? .red : (recorderService.isTestingMic ? .green : .blue))
                            .padding(.horizontal, 32)

                        if !recorderService.isRecording && !isCountingDownDelay && !isAnalyzing {
                            Button {
                                if recorderService.isTestingMic {
                                    recorderService.stopMicLevelTest()
                                } else {
                                    Task {
                                        do {
                                            try await recorderService.runMicLevelTest(seconds: 10)
                                        } catch AudioRecorderError.permissionDenied {
                                            showPermissionSettingsAlert = true
                                        } catch {
                                            recorderErrorMessage = error.localizedDescription
                                        }
                                    }
                                }
                            } label: {
                                Label(
                                    recorderService.isTestingMic
                                        ? String(localized: "monitor.mic_test.stop")
                                        : String(localized: "monitor.mic_test"),
                                    systemImage: recorderService.isTestingMic ? "stop.circle" : "mic.badge.plus"
                                )
                                .font(.subheadline)
                            }
                            .buttonStyle(.bordered)
                        }

                        if recorderService.isRecording {
                            Text(String(localized: "monitor.night_hint"))
                                .font(.callout)
                                .foregroundStyle(.white.opacity(0.6))
                                .multilineTextAlignment(.center)
                        }

                        // 録音開始ディレイ設定（入眠待ちタイマー）
                        if !recorderService.isRecording && !isCountingDownDelay && !isAnalyzing {
                            VStack(spacing: 6) {
                                Text(String(localized: "monitor.delay.title"))
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)
                                Picker("", selection: $delayMinutes) {
                                    ForEach(delayOptions, id: \.self) { mins in
                                        Text(
                                            mins == 0
                                                ? String(localized: "monitor.delay.none")
                                                : String(localized: "monitor.delay.minutes \(mins)")
                                        ).tag(mins)
                                    }
                                }
                                .pickerStyle(.segmented)
                            }
                            .padding(.horizontal, 8)

                            // 起床予定時刻での自動停止設定
                            VStack(spacing: 8) {
                                Toggle(String(localized: "monitor.autostop.toggle"), isOn: $autoStopEnabled)
                                    .font(.body)
                                    .onChange(of: autoStopEnabled) { _, newValue in
                                        guard newValue else { return }
                                        Task {
                                            let center = UNUserNotificationCenter.current()
                                            let settings = await center.notificationSettings()
                                            if settings.authorizationStatus == .notDetermined {
                                                _ = try? await center.requestAuthorization(options: [.alert, .sound])
                                            }
                                        }
                                    }
                                if autoStopEnabled {
                                    DatePicker(
                                        String(localized: "monitor.autostop.time"),
                                        selection: $wakeUpTime,
                                        displayedComponents: .hourAndMinute
                                    )
                                    .font(.caption)
                                    .onChange(of: wakeUpTime) { _, newValue in
                                        let comps = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                                        autoStopHour = comps.hour ?? 7
                                        autoStopMinute = comps.minute ?? 0
                                    }
                                    Text(String(localized: "monitor.autostop.notify_hint"))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .padding(.horizontal, 8)
                        } else if recorderService.isRecording && autoStopEnabled {
                            let formattedTime = Calendar.current
                                .date(bySettingHour: autoStopHour, minute: autoStopMinute, second: 0, of: Date())?
                                .formatted(date: .omitted, time: .shortened)
                                ?? String(format: "%02d:%02d", autoStopHour, autoStopMinute)
                            Label(
                                String(localized: "monitor.autostop.scheduled \(formattedTime)"),
                                systemImage: "alarm"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }

                        Label(String(localized: "monitor.bedside_tip"), systemImage: "battery.100.bolt")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        Label(String(localized: "monitor.privacy.on_device"), systemImage: "lock.shield")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        if isAnalyzing {
                            ProgressView(String(localized: "monitor.analyzing"))
                                .padding(.top, 4)
                        } else if isCountingDownDelay {
                            HStack(spacing: 12) {
                                Button(role: .destructive) {
                                    recorderService.cancelRecordingAndDiscard()
                                } label: {
                                    Text(String(localized: "common.cancel"))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)

                                Button {
                                    recorderService.skipRemainingDelay()
                                } label: {
                                    Text(String(localized: "monitor.delay.start_now"))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        } else {
                            Button {
                                if recorderService.isRecording {
                                    showStopConfirm = true
                                } else {
                                    Task {
                                        await handleStartOrStopTap()
                                    }
                                }
                            } label: {
                                Label(
                                    recorderService.isRecording
                                        ? String(localized: "monitor.button.stop")
                                        : String(localized: "monitor.button.start"),
                                    systemImage: recorderService.isRecording ? "stop.fill" : "record.circle"
                                )
                                .font(.title3.bold())
                                .frame(maxWidth: .infinity, minHeight: 56)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(recorderService.isRecording ? .red : .blue)
                            .confirmationDialog(
                                String(localized: "monitor.stop_confirm.title"),
                                isPresented: $showStopConfirm,
                                titleVisibility: .visible
                            ) {
                                Button(String(localized: "monitor.button.stop"), role: .destructive) {
                                    guard recorderService.isRecording else { return }
                                    Task {
                                        await handleStartOrStopTap()
                                    }
                                }
                                Button(String(localized: "common.cancel"), role: .cancel) {}
                            } message: {
                                if recorderService.elapsedSeconds - recorderService.configuredDelaySeconds < 3600 {
                                    Text(String(localized: "monitor.stop_confirm.short_notice"))
                                }
                            }
                        }
                    }
                    .padding(20)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 20))

                    // 就寝時の対策・状況タグ選択
                    SleepCareTagPicker(selectedTags: $selectedTags)
                        .padding()
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 16))

                    // デモ・シミュレーション解析（実録音が1件もない間のみ表示）
                    if !recorderService.isRecording && !isAnalyzing && !appState.audioSessions.contains(where: { !$0.isSimulated }) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(String(localized: "monitor.demo.title"))
                                .font(.headline)
                            Text(String(localized: "monitor.demo.description"))
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            Button {
                                runSimulatedAnalysis()
                            } label: {
                                Label(String(localized: "monitor.demo.button"), systemImage: "waveform.path.ecg")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                }
                .padding()
            }
            .background(recorderService.isRecording ? Color.black : Color(.systemGroupedBackground))
            .preferredColorScheme(recorderService.isRecording ? .dark : nil)
            .navigationTitle(String(localized: "monitor.title"))
            .safeAreaInset(edge: .bottom) {
                if !recorderService.isRecording {
                    AdBannerView()
                }
            }
            .sheet(item: $selectedSession, onDismiss: {
                defer { childWillRequestReview = false }
                guard !childWillRequestReview else { return }

                let realCount = appState.audioSessions.filter { !$0.isSimulated }.count
                if !lastShownSessionWasHighRisk,
                   !lastShownSessionWasSimulated,
                   plusService.shouldShowPostThirdNightPrompt(realSessionCount: realCount) {
                    showPlusPaywall = true
                } else if !lastShownSessionWasSimulated {
                    let highRisk = lastShownSessionWasHighRisk
                    let adSvc = adService
                    let plus = plusService
                    let recorder = recorderService
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        adSvc.presentMorningInterstitialIfEligible(
                            isFeatureUnlocked: plus.isFeatureUnlocked,
                            isRecording: recorder.isRecording || recorder.isTestingMic,
                            isHighRisk: highRisk
                        )
                    }
                }
            }) { session in
                SessionDetailView(
                    session: session,
                    recorderService: recorderService,
                    willRequestReview: $childWillRequestReview
                )
                .onAppear {
                    lastShownSessionWasHighRisk = (session.audioRiskCategory == .high)
                    lastShownSessionWasSimulated = session.isSimulated
                }
            }
            .sheet(isPresented: $showPlusPaywall) {
                PlusPaywallView()
            }
            .onAppear {
                if let savedWake = Calendar.current.date(bySettingHour: autoStopHour, minute: autoStopMinute, second: 0, of: Date()) {
                    wakeUpTime = savedWake
                }
                refreshOrphanedAudioURLs()
            }
            .alert(
                String(localized: "common.error"),
                isPresented: Binding(
                    get: { recorderErrorMessage != nil },
                    set: { if !$0 { recorderErrorMessage = nil } }
                )
            ) {
                Button(String(localized: "common.ok"), role: .cancel) {}
            } message: {
                Text(recorderErrorMessage ?? "")
            }
            .alert(String(localized: "monitor.permission.alert_title"), isPresented: $showPermissionSettingsAlert) {
                Button(String(localized: "monitor.permission.open_settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button(String(localized: "common.cancel"), role: .cancel) {}
            } message: {
                Text(String(localized: "error.mic.permission_denied"))
            }
            .alert(String(localized: "monitor.low_battery.title"), isPresented: $showLowBatteryWarning) {
                Button(String(localized: "monitor.low_battery.start_anyway")) {
                    acknowledgedLowBattery = true
                    Task {
                        await startRecordingNow(delaySeconds: TimeInterval(delayMinutes * 60))
                    }
                }
                Button(String(localized: "common.cancel"), role: .cancel) {}
            } message: {
                Text(String(localized: "monitor.low_battery.message"))
            }
        }
    }

    private func handleStartOrStopTap() async {
        if recorderService.isRecording {
            let startedAt = recorderService.recordingStartedAt ?? Date()
            let ignoreDelay = recorderService.configuredDelaySeconds
            let interruptions = recorderService.interruptionCount
            if let fileURL = recorderService.stopRecording() {
                await analyzeRecording(
                    at: fileURL,
                    startedAt: startedAt,
                    ignoreInitialSeconds: ignoreDelay,
                    interruptionCount: interruptions,
                    recordingGaps: recorderService.recordingGaps
                )
            }
            return
        }

        // 入眠待ちディレイ選択時も即座に録音セッションを開始してロック中バックグラウンドを維持し、
        // 解析時に先頭のディレイ分を除外する
        await startRecordingNow(delaySeconds: TimeInterval(delayMinutes * 60))
    }

    private func startRecordingNow(delaySeconds: TimeInterval) async {
        // 非充電かつ残量 50% 未満の場合は一晩中の電池切れ防止のため事前警告する
        UIDevice.current.isBatteryMonitoringEnabled = true
        let device = UIDevice.current
        if device.batteryState == .unplugged, device.batteryLevel >= 0, device.batteryLevel < 0.5, !acknowledgedLowBattery {
            showLowBatteryWarning = true
            return
        }
        acknowledgedLowBattery = false

        do {
            let dirURL = try appState.repository.ensureAudioDirectoryURL()
            // 空き容量が 300MB 未満なら一晩録音を開始しない
            if let capacity = try? dirURL.resourceValues(
                forKeys: [.volumeAvailableCapacityForImportantUsageKey]
            ).volumeAvailableCapacityForImportantUsage, capacity < 300_000_000 {
                recorderErrorMessage = String(localized: "error.storage.insufficient")
                return
            }
            let maxDuration = NotificationService.calculateAutoStopDuration(
                enabled: autoStopEnabled,
                hour: autoStopHour,
                minute: autoStopMinute
            )
            try await recorderService.startRecording(
                in: dirURL,
                delaySeconds: delaySeconds,
                maxDurationSeconds: maxDuration
            ) { autoStoppedURL in
                let startedAt = recorderService.recordingStartedAt ?? Date()
                let delay = recorderService.configuredDelaySeconds
                Task { @MainActor in
                    var bgTaskID: UIBackgroundTaskIdentifier = .invalid
                    bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "autoStopAnalysis") {
                        if bgTaskID != .invalid {
                            UIApplication.shared.endBackgroundTask(bgTaskID)
                            bgTaskID = .invalid
                        }
                    }
                    let saved = await analyzeRecording(
                        at: autoStoppedURL,
                        startedAt: startedAt,
                        ignoreInitialSeconds: delay,
                        interruptionCount: recorderService.interruptionCount,
                        recordingGaps: recorderService.recordingGaps
                    )
                    if saved {
                        let latest = appState.audioSessions.first(where: { !$0.isSimulated })
                        let progress = ScreeningProgram.progress(appState.audioSessions)
                        let snoringMinutes = latest.map { Int($0.snoringDurationSeconds / 60) }
                        await notificationService.postAnalysisReady(progress: progress, snoringMinutes: snoringMinutes)
                    }
                    if bgTaskID != .invalid {
                        UIApplication.shared.endBackgroundTask(bgTaskID)
                        bgTaskID = .invalid
                    }
                }
            }
            if let currentURL = recorderService.currentRecordingURL {
                savePendingDelay(delaySeconds, for: currentURL)
            }
        } catch AudioRecorderError.permissionDenied {
            showPermissionSettingsAlert = true
        } catch {
            recorderErrorMessage = error.localizedDescription
        }
    }

    @discardableResult
    private func analyzeRecording(
        at url: URL,
        startedAt: Date,
        ignoreInitialSeconds: TimeInterval,
        interruptionCount: Int,
        recordingGaps: [RecordingGap]
    ) async -> Bool {
        isAnalyzing = true
        let sensitivity = appState.sensitivity
        let tagsToAttach = selectedTags
        defer { isAnalyzing = false }

        do {
            var session = try await Task.detached(priority: .userInitiated) {
                try AudioAnalyzer.analyzeFile(
                    at: url,
                    sensitivity: sensitivity,
                    recordedAt: startedAt,
                    ignoreInitialSeconds: ignoreInitialSeconds,
                    interruptionCount: interruptionCount
                )
            }.value
            session.tags = tagsToAttach
            // ファイル上の位置 → 解析開始からの位置へ変換（ディレイ中の区間は 0 に丸めて全イベントに加算する）
            session.recordingGaps = recordingGaps.map {
                RecordingGap(
                    fileOffsetSeconds: max(0, $0.fileOffsetSeconds - ignoreInitialSeconds),
                    durationSeconds: $0.durationSeconds
                )
            }
            appState.addAudioSession(session)
            clearPendingDelay(for: url)
            selectedTags = []
            selectedSession = session
            return true
        } catch AudioAnalyzerError.emptyAudioData {
            // 解析対象が0秒（ディレイ直後の停止など）の録音は履歴に紐づかないため破棄
            try? FileManager.default.removeItem(at: url)
            clearPendingDelay(for: url)
            recorderErrorMessage = AudioAnalyzerError.emptyAudioData.localizedDescription
            return false
        } catch {
            recorderErrorMessage = error.localizedDescription
            return false
        }
    }

    private func refreshOrphanedAudioURLs() {
        guard !recorderService.isRecording else { return }
        let referenced = Set(appState.audioSessions.compactMap(\.audioFileName))
        orphanedAudioURLs = appState.repository.orphanedAudioFileURLs(referencedFileNames: referenced)
    }

    private func recoverOrphanedAudio(at url: URL) async {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let startedAt = (attrs?[.creationDate] as? Date) ?? Date()
        let savedDelay = pendingDelay(for: url)
        let beforeCount = appState.audioSessions.count
        await analyzeRecording(at: url, startedAt: startedAt, ignoreInitialSeconds: savedDelay, interruptionCount: 0, recordingGaps: [])
        if appState.audioSessions.count == beforeCount, FileManager.default.fileExists(atPath: url.path) {
            recorderErrorMessage = String(localized: "monitor.orphan.corrupted")
        }
        refreshOrphanedAudioURLs()
    }

    private func discardOrphanedAudio(at url: URL) {
        try? FileManager.default.removeItem(at: url)
        clearPendingDelay(for: url)
        refreshOrphanedAudioURLs()
    }

    private static let pendingDelaysDefaultsKey = "pending_recording_delays"

    private func savePendingDelay(_ delaySeconds: TimeInterval, for url: URL) {
        guard delaySeconds > 0 else { return }
        var dict = UserDefaults.standard.dictionary(forKey: Self.pendingDelaysDefaultsKey) as? [String: TimeInterval] ?? [:]
        dict[url.lastPathComponent] = delaySeconds
        UserDefaults.standard.set(dict, forKey: Self.pendingDelaysDefaultsKey)
    }

    private func pendingDelay(for url: URL) -> TimeInterval {
        let dict = UserDefaults.standard.dictionary(forKey: Self.pendingDelaysDefaultsKey) as? [String: TimeInterval] ?? [:]
        return dict[url.lastPathComponent] ?? 0
    }

    private func clearPendingDelay(for url: URL) {
        var dict = UserDefaults.standard.dictionary(forKey: Self.pendingDelaysDefaultsKey) as? [String: TimeInterval] ?? [:]
        guard dict.removeValue(forKey: url.lastPathComponent) != nil else { return }
        UserDefaults.standard.set(dict, forKey: Self.pendingDelaysDefaultsKey)
    }

    private func runSimulatedAnalysis() {
        // デモ結果は本物の履歴・PDF・効果分析に混ぜずプレビューのみ表示する
        var session = AudioAnalyzer.generateSimulatedSession(sensitivity: appState.sensitivity)
        session.tags = selectedTags
        selectedSession = session
    }

    private func formattedDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let hrs = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hrs > 0 {
            return String(format: "%02d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }
}
