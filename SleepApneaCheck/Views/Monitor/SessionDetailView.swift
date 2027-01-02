import Charts
import StoreKit
import SwiftUI

/// 睡眠録音解析セッションの詳細画面
struct SessionDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.requestReview) private var requestReview
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var adService: AdService
    @EnvironmentObject private var plusService: PlusEntitlementService
    @EnvironmentObject private var healthKitService: HealthKitService
    let session: SleepAudioSession
    @ObservedObject var recorderService: AudioRecorderService
    @Binding var willRequestReview: Bool

    private var reviewIntent: Bool {
        shouldAskReviewOnDismiss && (morningRating ?? 3) >= 3
    }

    @State private var playbackError: String?
    @State private var editableTags: [SleepCareTag] = []
    @State private var morningRating: Int?
    @State private var noteText: String = ""
    @State private var nightLowestSpO2: Double?
    @State private var watchBreathingElevated: Bool?
    @State private var renderedShareCard: Image?
    @State private var shouldAskReviewOnDismiss = false
    @State private var hasCountedReviewTrigger = false
    @State private var showAdditiveOverlay = false
    @State private var pdfReportURL: URL?
    @State private var explainedMetric: MetricExplanation?
    @FocusState private var isNoteFocused: Bool

    private var audioURL: URL? {
        guard let fileName = session.audioFileName else { return nil }
        return appState.repository.audioFileURL(for: fileName)
    }

    private var shareSummaryText: String {
        let dateStr = session.recordedAt.formatted(date: .abbreviated, time: .shortened)
        return String(
            localized: "session.share.template \(dateStr) \(session.audioRiskCategory.localizedTitle) \(session.apneaPauseCount) \(Int(session.snoringPercentage))"
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if session.isSimulated {
                        Label(String(localized: "session.simulated_badge"), systemImage: "sparkles")
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.purple.opacity(0.15))
                            .foregroundStyle(.purple)
                            .clipShape(Capsule())
                    }

                    // サマリーカード（いびきスコアゲージ＋主要指標）
                    VStack(spacing: 14) {
                        HStack(spacing: 16) {
                            ScoreGaugeView(
                                title: String(localized: "session.metric.snore_score"),
                                score: session.snoreScore,
                                maxScore: 100,
                                color: session.audioRiskCategory.themeColor
                            )

                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Image(systemName: session.audioRiskCategory.symbolName)
                                        .foregroundStyle(session.audioRiskCategory.themeColor)
                                    Text(session.audioRiskCategory.localizedTitle)
                                        .font(.headline)
                                        .foregroundStyle(session.audioRiskCategory.themeColor)
                                }
                                Text(session.recordedAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if !session.isSimulated, !session.isShortRecording,
                                   let prev = appState.audioSessions
                                       .filter({ !$0.isSimulated && !$0.isShortRecording && $0.recordedAt < session.recordedAt })
                                       .max(by: { $0.recordedAt < $1.recordedAt }) {
                                    let diff = session.snoreScore - prev.snoreScore
                                    if diff == 0 {
                                        Label(String(localized: "session.delta.same"), systemImage: "equal")
                                            .font(.caption.bold())
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Label(
                                            diff < 0
                                                ? String(localized: "session.delta.better \(abs(diff))")
                                                : String(localized: "session.delta.worse \(diff)"),
                                            systemImage: diff < 0 ? "arrow.down.right" : "arrow.up.right"
                                        )
                                        .font(.caption.bold())
                                        .foregroundStyle(diff < 0 ? .green : .orange)
                                    }
                                }
                            }
                            Spacer()
                        }

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                            metricBox(
                                title: String(localized: "session.metric.events_per_hour"),
                                value: session.isShortRecording ? "—" : String(format: "%.1f", session.estimatedEventsPerHour),
                                metric: .eventsPerHour
                            )
                            metricBox(
                                title: String(localized: "session.metric.apnea_pauses"),
                                value: "\(session.apneaPauseCount)",
                                metric: .apneaPauses
                            )
                            metricBox(
                                title: String(localized: "session.metric.snoring_ratio"),
                                value: String(format: "%.0f%%", session.snoringPercentage),
                                metric: .snoringRatio
                            )
                            metricBox(
                                title: String(localized: "session.metric.longest_pause"),
                                value: Duration.seconds(Int(session.longestPauseSeconds))
                                    .formatted(.units(allowed: [.seconds], width: .narrow)),
                                metric: .longestPause
                            )
                        }
                        if session.isShortRecording {
                            Label(String(localized: "session.short_recording_notice"), systemImage: "info.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if session.interruptionCount > 0 {
                            Label(
                                String(localized: "session.interruption_notice \(session.interruptionCount)"),
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if let spo2 = nightLowestSpO2 {
                            Label(
                                String(localized: "session.night_lowest_spo2 \(Int(spo2.rounded()))"),
                                systemImage: "heart.fill"
                            )
                            .font(.caption.bold())
                            .foregroundStyle(.pink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if let elevated = watchBreathingElevated {
                            Label(
                                elevated
                                    ? String(localized: "session.watch.breathing_elevated")
                                    : String(localized: "session.watch.breathing_normal"),
                                systemImage: elevated ? "applewatch.radiowaves.left.and.right" : "applewatch"
                            )
                            .font(.caption.bold())
                            .foregroundStyle(elevated ? .orange : .secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    if session.audioRiskCategory == .high {
                        NextStepCard(pdfURL: pdfReportURL)
                    }

                    // 音量タイムライングラフ（実時刻軸付き）
                    if !session.normalizedLevels.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(String(localized: "session.timeline.title"))
                                .font(.headline)

                            let count = max(1, session.normalizedLevels.count)
                            let stepSeconds = session.durationSeconds > 0
                                ? session.durationSeconds / Double(count)
                                : 60.0
                            let axisStrideHours = max(1, Int(ceil(session.durationSeconds / 3600.0 / 4.0)))
                            Chart(Array(session.normalizedLevels.enumerated()), id: \.offset) { index, level in
                                let timestamp = session.recordedAt.addingTimeInterval(Double(index) * stepSeconds)
                                BarMark(
                                    x: .value("Time", timestamp),
                                    y: .value("Level", level)
                                )
                                .foregroundStyle(level > 0.55 ? Color.orange : Color.blue.opacity(0.7))
                            }
                            .chartYScale(domain: 0...1)
                            .chartXAxis {
                                if session.durationSeconds >= 3600 {
                                    AxisMarks(values: .stride(by: .hour, count: axisStrideHours)) { _ in
                                        AxisGridLine()
                                        AxisValueLabel(format: .dateTime.hour())
                                    }
                                } else {
                                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                                        AxisValueLabel(format: .dateTime.hour().minute())
                                    }
                                }
                            }
                            .frame(height: 140)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(String(localized: "session.timeline.title"))
                            .accessibilityValue(
                                String(localized: "history.audio.summary \(session.apneaPauseCount) \(Int(session.snoringPercentage))")
                            )
                        }
                        .padding()
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }

                    // 録音再生ボタン（進行中の録音がある場合は誤停止防止のため無効化）
                    if let url = audioURL, FileManager.default.fileExists(atPath: url.path) {
                        Button {
                            do {
                                try recorderService.togglePlayback(url: url)
                            } catch {
                                playbackError = error.localizedDescription
                            }
                        } label: {
                            Label(
                                recorderService.isPlaying
                                    ? String(localized: "session.button.stop_playback")
                                    : String(localized: "session.button.play"),
                                systemImage: recorderService.isPlaying ? "stop.circle.fill" : "play.circle.fill"
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(recorderService.isRecording)
                    } else if session.audioFileName != nil, !session.isSimulated {
                        Label(String(localized: "session.audio.expired"), systemImage: "waveform.slash")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    // 対策・状況タグ（後から編集可能）
                    SleepCareTagPicker(selectedTags: $editableTags)
                        .padding()
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .onChange(of: editableTags) { _, newValue in
                            appState.updateAudioSessionTags(sessionID: session.id, tags: newValue)
                        }

                    // 起床時の熟睡感（★1〜5）＆ひとことメモ
                    VStack(alignment: .leading, spacing: 10) {
                        Text(String(localized: "session.journal.title"))
                            .font(.subheadline.bold())

                        HStack(spacing: 10) {
                            Text(String(localized: "session.journal.rating_label"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            ForEach(1...5, id: \.self) { star in
                                Button {
                                    morningRating = (morningRating == star) ? nil : star
                                    saveJournalIfNeeded()
                                } label: {
                                    Image(systemName: (morningRating ?? 0) >= star ? "star.fill" : "star")
                                        .font(.title3)
                                        .foregroundStyle((morningRating ?? 0) >= star ? .yellow : .gray.opacity(0.4))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(star) / 5")
                            }
                        }

                        TextField(String(localized: "session.journal.note_placeholder"), text: $noteText)
                            .textFieldStyle(.roundedBorder)
                            .focused($isNoteFocused)
                            .onChange(of: isNoteFocused) { _, focused in
                                if !focused {
                                    saveJournalIfNeeded()
                                }
                            }
                    }
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    // 検出イベントリスト（録音ファイルがある場合はタップで5秒前からピンポイント再生）
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(String(localized: "session.events.title"))
                                .font(.headline)
                            Spacer()
                            if let url = audioURL, FileManager.default.fileExists(atPath: url.path) {
                                Text(String(localized: "session.events.tap_to_play"))
                                    .font(.caption2)
                                    .foregroundStyle(.blue)
                            }
                        }

                        if session.events.isEmpty {
                            Text(String(localized: "session.events.empty"))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else {
                            let hasAudioFile = audioURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
                            let highlights = Array(
                                session.events
                                    .sorted { $0.durationSeconds > $1.durationSeconds }
                                    .prefix(3)
                            )

                            VStack(alignment: .leading, spacing: 6) {
                                Text(String(localized: "session.highlights.title"))
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.secondary)
                                ForEach(highlights) { event in
                                    eventRow(event, hasAudioFile: hasAudioFile)
                                    if event.id != highlights.last?.id {
                                        Divider()
                                    }
                                }
                            }

                            if session.events.count > highlights.count {
                                DisclosureGroup(String(localized: "session.events.show_all \(session.events.count)")) {
                                    LazyVStack(spacing: 4) {
                                        ForEach(session.events) { event in
                                            eventRow(event, hasAudioFile: hasAudioFile)
                                            Divider()
                                        }
                                    }
                                    .padding(.top, 4)
                                }
                                .font(.subheadline.bold())
                                .padding(.top, 6)
                            }
                        }
                    }
                    .padding()
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    if !session.isSimulated {
                        if let cardImage = renderedShareCard {
                            ShareLink(
                                item: cardImage,
                                preview: SharePreview(
                                    String(localized: "share.card.title"),
                                    image: cardImage
                                )
                            ) {
                                Label(String(localized: "share.card.button"), systemImage: "photo.on.rectangle.angled")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        }

                        ShareLink(item: shareSummaryText) {
                            Label(String(localized: "screening.result.share"), systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }

                    if session.audioRiskCategory != .high {
                        SleepCareGoodsSection(riskLevel: session.audioRiskCategory)
                    }

                    // 低リスクかつ実録音の夜のみ sisters app を紹介（高リスクの朝や健康レポートの信頼性を損なわないため）
                    if session.audioRiskCategory == .low && !session.isSimulated {
                        Button {
                            showAdditiveOverlay = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "checkmark.shield.fill")
                                    .font(.title2)
                                    .foregroundStyle(.green)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(String(localized: "session.cross_promo.additive_title"))
                                        .font(.subheadline.bold())
                                        .foregroundStyle(.primary)
                                    Text(String(localized: "session.cross_promo.additive_subtitle"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(14)
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .appStoreOverlay(isPresented: $showAdditiveOverlay) {
                            SKOverlay.AppConfiguration(appIdentifier: "6840566899", position: .bottom)
                        }
                    }

                    DisclaimerBanner()

                    AdBannerView()
                        .padding(.top, 8)
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(String(localized: "session.detail.title"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                editableTags = session.tags
                morningRating = session.morningRating
                noteText = session.note
                renderedShareCard = ShareableResultCard.renderAudioSessionImage(for: session)
                if !session.isSimulated,
                   session.audioRiskCategory != .high,
                   !hasCountedReviewTrigger,
                   ReviewPromptService.markFirstView(of: session.id) {
                    hasCountedReviewTrigger = true
                    if ReviewPromptService.isMilestoneReached() {
                        shouldAskReviewOnDismiss = true
                    }
                }
                willRequestReview = reviewIntent
            }
            .onChange(of: shouldAskReviewOnDismiss) { _, _ in
                willRequestReview = reviewIntent
            }
            .onChange(of: morningRating) { _, _ in
                willRequestReview = reviewIntent
            }
            .task {
                if !session.isSimulated && session.audioRiskCategory == .high {
                    let screenings = appState.screenings
                    let sessions = appState.audioSessions
                    pdfReportURL = await Task.detached(priority: .utility) {
                        ReportExportService.generateDoctorReportPDF(
                            screenings: screenings,
                            audioSessions: sessions
                        )
                    }.value
                }
                guard !session.isSimulated else { return }
                await adService.preloadMorningInterstitialIfNeeded(
                    isFeatureUnlocked: plusService.isFeatureUnlocked,
                    isRecording: recorderService.isRecording,
                    isHighRisk: session.audioRiskCategory == .high
                )
                guard session.durationSeconds > 0 else { return }
                let end = session.recordedAt.addingTimeInterval(session.durationSeconds)
                nightLowestSpO2 = await healthKitService.fetchLowestOxygenSaturation(from: session.recordedAt, to: end)
                watchBreathingElevated = await healthKitService.fetchBreathingDisturbanceStatus(from: session.recordedAt, to: end)
            }
            .onDisappear {
                saveJournalIfNeeded()
                // 熟睡感★1〜2の朝はレビュー依頼を出さず、節目と30日待ち期間も消費しない。
                // 全画面広告と3夜目 Plus 案内は Binding（willRequestReview）で順序非依存に排他制御する。
                if reviewIntent {
                    ReviewPromptService.markPrompted()
                    requestReview()
                } else if shouldAskReviewOnDismiss {
                    ReviewPromptService.deferMilestone()
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "common.done")) {
                        recorderService.stopPlayback()
                        dismiss()
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(String(localized: "common.done")) {
                        isNoteFocused = false
                    }
                }
            }
            .alert(
                String(localized: "common.error"),
                isPresented: Binding(
                    get: { playbackError != nil },
                    set: { if !$0 { playbackError = nil } }
                )
            ) {
                Button(String(localized: "common.ok"), role: .cancel) {}
            } message: {
                Text(playbackError ?? "")
            }
            .sheet(item: $explainedMetric) { metric in
                NavigationStack {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(metric.title)
                            .font(.title3.bold())
                        Text(metric.description)
                            .font(.body)
                        Text(String(localized: "metric.explain.disclaimer"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding()
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(String(localized: "common.close")) {
                                explainedMetric = nil
                            }
                        }
                    }
                }
                .presentationDetents([.medium])
            }
        }
    }

    private enum MetricExplanation: String, Identifiable {
        case eventsPerHour
        case apneaPauses
        case snoringRatio
        case longestPause

        var id: String { rawValue }

        var title: String {
            switch self {
            case .eventsPerHour: return String(localized: "session.metric.events_per_hour")
            case .apneaPauses: return String(localized: "session.metric.apnea_pauses")
            case .snoringRatio: return String(localized: "session.metric.snoring_ratio")
            case .longestPause: return String(localized: "session.metric.longest_pause")
            }
        }

        var description: String {
            switch self {
            case .eventsPerHour: return String(localized: "metric.explain.events_per_hour")
            case .apneaPauses: return String(localized: "metric.explain.apnea_pauses")
            case .snoringRatio: return String(localized: "metric.explain.snoring_ratio")
            case .longestPause: return String(localized: "metric.explain.longest_pause")
            }
        }
    }

    private func eventRow(_ event: SleepAudioEvent, hasAudioFile: Bool) -> some View {
        let isThisEventPlaying = recorderService.isPlaying && recorderService.activeEventID == event.id
        return Button {
            guard hasAudioFile, let url = audioURL else { return }
            do {
                let seekStart = max(0, session.analysisStartOffsetInFile + event.startOffsetSeconds - 5.0)
                try recorderService.play(url: url, startingAt: seekStart, eventID: event.id)
            } catch {
                playbackError = error.localizedDescription
            }
        } label: {
            HStack {
                Image(systemName: event.type == .apneaPause ? "pause.circle.fill" : "waveform")
                    .foregroundStyle(event.type == .apneaPause ? .red : .orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.type.localizedTitle)
                        .font(.subheadline.bold())
                        .foregroundStyle(.primary)
                    Text(formatEventTime(event.startOffsetSeconds))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(Duration.seconds(Int(event.durationSeconds))
                    .formatted(.units(allowed: [.seconds], width: .narrow)))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                if hasAudioFile {
                    Image(systemName: isThisEventPlaying ? "stop.circle.fill" : "play.circle")
                        .foregroundStyle(isThisEventPlaying ? .red : .blue)
                        .font(.title3)
                }
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .disabled(!hasAudioFile || recorderService.isRecording)
    }

    private func metricBox(title: String, value: String, metric: MetricExplanation) -> some View {
        Button {
            explainedMetric = metric
        } label: {
            VStack(spacing: 4) {
                Text(value)
                    .font(.title3.bold())
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                HStack(spacing: 3) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Image(systemName: "questionmark.circle")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(Color(.tertiarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityHint(String(localized: "metric.tap_for_explanation"))
    }

    private func saveJournalIfNeeded() {
        guard !session.isSimulated else { return }
        appState.updateAudioSessionJournal(
            sessionID: session.id,
            morningRating: morningRating,
            note: noteText
        )
        // 前向きな瞬間（朝の熟睡感★4以上・高リスク以外）にシート閉じ後のレビュー依頼を予約する
        if !shouldAskReviewOnDismiss, !hasCountedReviewTrigger, (morningRating ?? 0) >= 4, session.audioRiskCategory != .high {
            hasCountedReviewTrigger = true
            shouldAskReviewOnDismiss = ReviewPromptService.isMilestoneReached()
        }
    }

    private func formatEventTime(_ seconds: TimeInterval) -> String {
        // それ以前の割り込みで録音できなかった時間を加算して実時刻へ補正
        let missing = session.recordingGaps
            .filter { $0.fileOffsetSeconds <= seconds }
            .reduce(0) { $0 + $1.durationSeconds }
        let actualTime = session.recordedAt.addingTimeInterval(seconds + missing)
        return actualTime.formatted(date: .omitted, time: .shortened)
    }
}
