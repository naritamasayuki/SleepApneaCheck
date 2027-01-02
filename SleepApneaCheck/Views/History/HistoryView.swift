import Charts
import SwiftUI

/// 過去の問診・睡眠録音履歴と推移グラフ画面
struct HistoryView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var healthKitService: HealthKitService
    @EnvironmentObject private var recorderService: AudioRecorderService
    @EnvironmentObject private var plusService: PlusEntitlementService
    @EnvironmentObject private var adService: AdService

    @State private var selectedSegment = 0
    @State private var hasAppliedInitialSegment = false
    @State private var selectedScreening: ScreeningResult?
    @State private var selectedSession: SleepAudioSession?
    @State private var showPlusPaywall = false
    @State private var lastDismissedSessionWasHighRisk = false
    @State private var lastDismissedSessionWasSimulated = false
    @State private var childWillRequestReview = false
    @State private var pdfReportURL: URL?
    @State private var pdfGeneration = 0

    private var visibleScreenings: [ScreeningResult] {
        appState.screenings
    }

    private var visibleSessions: [SleepAudioSession] {
        appState.audioSessions
    }

    private var realSessionsForChart: [SleepAudioSession] {
        appState.audioSessions.filter { !$0.isSimulated }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $selectedSegment) {
                    Text(String(localized: "history.segment.screening")).tag(0)
                    Text(String(localized: "history.segment.audio")).tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.top, 12)
                .padding(.bottom, 8)

                healthKitSummaryBanner
                    .padding(.horizontal)
                    .padding(.bottom, 8)

                if selectedSegment == 0 {
                    screeningHistoryContent
                } else {
                    audioHistoryContent
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(String(localized: "history.title"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if let url = pdfReportURL {
                        ShareLink(item: url) {
                            Label(String(localized: "pdf.report.short_button"), systemImage: "doc.richtext")
                        }
                    }
                }
            }
            .onAppear {
                if !hasAppliedInitialSegment {
                    hasAppliedInitialSegment = true
                    if !realSessionsForChart.isEmpty {
                        selectedSegment = 1
                    }
                }
                refreshPDFReport()
                if !recorderService.isRecording, plusService.shouldShowTrialEndedPrompt() {
                    showPlusPaywall = true
                }
            }
            .onChange(of: appState.screenings) { _, _ in
                refreshPDFReport()
            }
            .onChange(of: appState.audioSessions) { _, _ in
                refreshPDFReport()
            }
            .onChange(of: plusService.isFeatureUnlocked) { _, _ in
                refreshPDFReport()
            }
            .safeAreaInset(edge: .bottom) {
                AdBannerView()
            }
            .sheet(item: $selectedScreening) { result in
                ScreeningResultView(result: result)
            }
            .sheet(item: $selectedSession, onDismiss: {
                defer { childWillRequestReview = false }
                guard !childWillRequestReview else { return }

                if !lastDismissedSessionWasHighRisk,
                   !lastDismissedSessionWasSimulated,
                   plusService.shouldShowPostThirdNightPrompt(realSessionCount: realSessionsForChart.count) {
                    showPlusPaywall = true
                } else if !lastDismissedSessionWasSimulated {
                    let highRisk = lastDismissedSessionWasHighRisk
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
                    lastDismissedSessionWasHighRisk = (session.audioRiskCategory == .high)
                    lastDismissedSessionWasSimulated = session.isSimulated
                }
            }
            .sheet(isPresented: $showPlusPaywall) {
                PlusPaywallView()
            }
        }
    }

    @ViewBuilder
    private var screeningHistoryContent: some View {
        if appState.screenings.isEmpty {
            ContentUnavailableView(
                String(localized: "history.empty.screening.title"),
                systemImage: "checklist",
                description: Text(String(localized: "history.empty.screening.desc"))
            )
        } else {
            List {
                if appState.screenings.count >= 2 {
                    Section(String(localized: "history.chart.screening_trend")) {
                        Chart(visibleScreenings.reversed()) { item in
                            LineMark(
                                x: .value("Date", item.date),
                                y: .value("Score", item.stopBangScore)
                            )
                            PointMark(
                                x: .value("Date", item.date),
                                y: .value("Score", item.stopBangScore)
                            )
                            .foregroundStyle(item.riskLevel.themeColor)
                        }
                        .chartYScale(domain: 0...8)
                        .frame(height: 150)
                        .padding(.vertical, 8)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(String(localized: "history.chart.screening_trend"))
                        .accessibilityValue(
                            appState.screenings.first.map {
                                "\(String(localized: "screening.result.stopbang")) \($0.stopBangScore)/8, \($0.riskLevel.localizedTitle)"
                            } ?? ""
                        )
                    }
                }

                Section {
                    ForEach(visibleScreenings) { item in
                        Button {
                            selectedScreening = item
                        } label: {
                            HStack {
                                Image(systemName: item.riskLevel.symbolName)
                                    .foregroundStyle(item.riskLevel.themeColor)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.riskLevel.localizedTitle)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text(item.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(verbatim: "\(String(localized: "screening.result.stopbang")): \(item.stopBangScore)/8")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.primary)
                                    Text(verbatim: "\(String(localized: "screening.result.ess")): \(item.essScore)/24")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        appState.deleteScreening(at: offsets)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var audioHistoryContent: some View {
        if appState.audioSessions.isEmpty {
            ContentUnavailableView(
                String(localized: "history.empty.audio.title"),
                systemImage: "waveform.and.mic",
                description: Text(String(localized: "history.empty.audio.desc"))
            )
        } else {
            List {
                if realSessionsForChart.count >= 2 {
                    Section(String(localized: "history.chart.snore_score_trend")) {
                        Chart(realSessionsForChart.reversed()) { session in
                            BarMark(
                                x: .value("Date", session.recordedAt),
                                y: .value("Score", session.snoreScore)
                            )
                            .foregroundStyle(session.audioRiskCategory.themeColor)
                        }
                        .chartYScale(domain: 0...100)
                        .frame(height: 150)
                        .padding(.vertical, 8)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(String(localized: "history.chart.snore_score_trend"))
                        .accessibilityValue(
                            realSessionsForChart.first.map {
                                String(localized: "history.audio.score \($0.snoreScore)")
                            } ?? ""
                        )
                    }
                }

                let tagStats = RemedyAnalyticsService.analyze(sessions: appState.audioSessions)
                if !tagStats.isEmpty {
                    let displayedStats = plusService.isFeatureUnlocked ? tagStats : Array(tagStats.prefix(1))
                    Section(String(localized: "history.analytics.remedies_title")) {
                        if plusService.isTrialActive && !plusService.isPlus {
                            if let until = plusService.rewardedTrialUntil {
                                Label(
                                    String(localized: "plus.trial.until \(until.formatted(date: .omitted, time: .shortened))"),
                                    systemImage: "clock.fill"
                                )
                                .font(.caption)
                                .foregroundStyle(.orange)
                            } else {
                                Label(String(localized: "plus.trial.active_badge"), systemImage: "clock.fill")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }
                        }
                        ForEach(displayedStats) { stat in
                            HStack {
                                Image(systemName: stat.tag.symbolName)
                                    .foregroundStyle(.blue)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(stat.tag.localizedTitle)
                                        .font(.subheadline.bold())
                                    if stat.hasSufficientDataForComparison {
                                        Text(String(localized: "history.analytics.avg_score \(Int(stat.averageScoreWithTag.rounded())) \(stat.sessionCount)"))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text(String(localized: "history.analytics.need_more \(stat.additionalNightsNeeded)"))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if stat.hasSufficientDataForComparison, let delta = stat.scoreDelta {
                                    let rounded = Int(delta.rounded())
                                    let sign = rounded > 0 ? "+" : ""
                                    Text("\(sign)\(rounded)")
                                        .font(.subheadline.bold().monospacedDigit())
                                        .foregroundStyle(rounded < 0 ? .green : (rounded > 0 ? .red : .secondary))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(
                                            (rounded < 0 ? Color.green : (rounded > 0 ? Color.red : Color.gray))
                                                .opacity(0.14)
                                        )
                                        .clipShape(Capsule())
                                }
                            }
                        }
                        if !plusService.isFeatureUnlocked && tagStats.count > 1 {
                            Button {
                                showPlusPaywall = true
                            } label: {
                                HStack {
                                    Image(systemName: "lock.fill")
                                        .foregroundStyle(.orange)
                                    Text(String(localized: "plus.remedy.unlock_all \(tagStats.count)"))
                                        .font(.subheadline.bold())
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                Section {
                    ForEach(visibleSessions) { session in
                        Button {
                            selectedSession = session
                        } label: {
                            HStack {
                                Image(systemName: session.audioRiskCategory.symbolName)
                                    .foregroundStyle(session.audioRiskCategory.themeColor)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(session.recordedAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text(
                                        String(
                                            localized: "history.audio.summary \(session.apneaPauseCount) \(Int(session.snoringPercentage))"
                                        )
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                    if !session.tags.isEmpty {
                                        Text(session.tags.map(\.localizedTitle).joined(separator: " / "))
                                            .font(.caption2)
                                            .foregroundStyle(.blue)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(String(localized: "history.audio.score \(session.snoreScore)"))
                                        .font(.subheadline.bold().monospacedDigit())
                                        .foregroundStyle(session.audioRiskCategory.themeColor)
                                    if let rating = session.morningRating {
                                        Text(String(repeating: "★", count: rating))
                                            .font(.caption2)
                                            .foregroundStyle(.yellow)
                                    }
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        appState.deleteAudioSession(at: offsets)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var healthKitSummaryBanner: some View {
        if healthKitService.isAvailable {
            HStack(spacing: 12) {
                Image(systemName: "heart.fill")
                    .foregroundStyle(.pink)
                    .font(.title3)

                VStack(alignment: .leading, spacing: 2) {
                    Text(String(localized: "healthkit.card.title"))
                        .font(.caption.bold())
                    if healthKitService.isAuthorized {
                        HStack(spacing: 10) {
                            if let hours = healthKitService.lastSleepDurationHours {
                                Text(String(localized: "healthkit.last_sleep_hours \(String(format: "%.1f", hours))"))
                                    .font(.caption.monospacedDigit())
                            }
                            if let spo2 = healthKitService.latestOxygenSaturationPercent {
                                let dateText = healthKitService.latestOxygenSaturationDate?
                                    .formatted(date: .abbreviated, time: .shortened) ?? ""
                                Text(dateText.isEmpty ? String(format: "SpO2 %.0f%%", spo2) : String(format: "SpO2 %.0f%% (%@)", spo2, dateText))
                                    .font(.caption.monospacedDigit())
                            }
                            if healthKitService.lastSleepDurationHours == nil && healthKitService.latestOxygenSaturationPercent == nil {
                                Text(String(localized: "healthkit.no_recent_data"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Text(String(localized: "healthkit.card.subtitle"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Button {
                    Task {
                        await healthKitService.requestAuthorizationAndRefresh()
                    }
                } label: {
                    Text(
                        healthKitService.isAuthorized
                            ? String(localized: "healthkit.button.refresh")
                            : String(localized: "healthkit.button.connect")
                    )
                    .font(.caption.bold())
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(10)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private func refreshPDFReport() {
        pdfGeneration += 1
        let generation = pdfGeneration
        guard !appState.screenings.isEmpty || !appState.audioSessions.isEmpty else {
            pdfReportURL = nil
            return
        }
        let screenings = appState.screenings
        let sessions = appState.audioSessions
        let includeExtended = PlusGate.canExportMultiNight(isPlus: plusService.isFeatureUnlocked)
        let includeWatch = PlusGate.canOverlayWatchInPDF(isPlus: plusService.isFeatureUnlocked) && healthKitService.isAuthorized
        let hkService = healthKitService
        Task {
            var watchMap: [UUID: Bool] = [:]
            if includeWatch {
                for session in sessions.filter({ !$0.isSimulated }).prefix(15) {
                    let end = session.recordedAt.addingTimeInterval(session.durationSeconds)
                    if let elevated = await hkService.fetchBreathingDisturbanceStatus(from: session.recordedAt, to: end) {
                        watchMap[session.id] = elevated
                    }
                }
            }
            let capturedWatchMap = watchMap
            let url = await Task.detached(priority: .utility) {
                ReportExportService.generateDoctorReportPDF(
                    screenings: screenings,
                    audioSessions: sessions,
                    includeExtendedTrend: includeExtended,
                    breathingDisturbancesBySessionID: capturedWatchMap
                )
            }.value
            // 生成中に新しい要求（全削除など）があった場合は古い結果を捨てる
            guard generation == pdfGeneration else { return }
            pdfReportURL = url
        }
    }
}
