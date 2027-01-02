import StoreKit
import SwiftUI

/// アプリ設定・リマインダー・サポート画面
struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var notificationService: NotificationService
    @EnvironmentObject private var adService: AdService
    @EnvironmentObject private var plusService: PlusEntitlementService
    @EnvironmentObject private var recorderService: AudioRecorderService
    @Environment(\.openURL) private var openURL

    @State private var showClearConfirm = false
    @State private var notificationDeniedAlert = false
    @State private var reminderTime: Date = Date()
    @State private var hasLoadedInitialTime = false
    @State private var legalDocument: LegalDocumentType?
    @State private var showFeedbackForm = false
    @State private var showAdditiveOverlay = false
    @State private var showSabakiOverlay = false
    @State private var showYomichiOverlay = false
    @State private var showPlusPaywall = false
    @State private var pendingRetention: Int?

    var body: some View {
        NavigationStack {
            Form {
                // 睡眠ケア Plus（任意のアップグレード）
                Section {
                    Button {
                        showPlusPaywall = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: plusService.isPlus ? "checkmark.seal.fill" : "sparkles")
                                .font(.title3)
                                .foregroundStyle(plusService.isPlus ? .green : .orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(String(localized: "plus.title"))
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text(
                                    plusService.isPlus
                                        ? String(localized: "plus.status.active")
                                        : String(localized: "plus.settings.subtitle")
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text(String(localized: "settings.section.plus"))
                }

                // 音声解析感度・録音保存期間
                Section {
                    Picker(String(localized: "settings.sensitivity.title"), selection: $appState.sensitivity) {
                        ForEach(AudioSensitivity.allCases) { level in
                            Text(level.localizedTitle).tag(level)
                        }
                    }
                    Picker(
                        String(localized: "settings.retention.title"),
                        selection: Binding(
                            get: { appState.audioRetentionDays },
                            set: { newValue in
                                let isShorter = newValue != 0 && (appState.audioRetentionDays == 0 || newValue < appState.audioRetentionDays)
                                if isShorter, appState.expiredAudioCount(forKeepDays: newValue) > 0 {
                                    pendingRetention = newValue
                                } else {
                                    appState.audioRetentionDays = newValue
                                }
                            }
                        )
                    ) {
                        Text(String(localized: "settings.retention.7days")).tag(7)
                        Text(String(localized: "settings.retention.30days")).tag(30)
                        Text(String(localized: "settings.retention.unlimited")).tag(0)
                    }
                    .confirmationDialog(
                        String(localized: "settings.retention.confirm.title"),
                        isPresented: Binding(
                            get: { pendingRetention != nil },
                            set: { if !$0 { pendingRetention = nil } }
                        ),
                        titleVisibility: .visible
                    ) {
                        Button(String(localized: "settings.retention.confirm.delete"), role: .destructive) {
                            if let value = pendingRetention {
                                appState.audioRetentionDays = value
                            }
                            pendingRetention = nil
                        }
                        Button(String(localized: "common.cancel"), role: .cancel) {
                            pendingRetention = nil
                        }
                    } message: {
                        Text(
                            String(
                                localized: "settings.retention.confirm.message \(appState.expiredAudioCount(forKeepDays: pendingRetention ?? 0))"
                            )
                        )
                    }
                } header: {
                    Text(String(localized: "settings.section.audio"))
                } footer: {
                    Text(String(localized: "settings.sensitivity.footer") + "\n" + String(localized: "settings.retention.footer"))
                }

                // 就寝前リマインダー通知
                Section {
                    Toggle(
                        String(localized: "settings.reminder.toggle"),
                        isOn: Binding(
                            get: { notificationService.isReminderEnabled },
                            set: { newValue in
                                Task {
                                    await applyReminder(enabled: newValue)
                                }
                            }
                        )
                    )

                    if notificationService.isReminderEnabled {
                        DatePicker(
                            String(localized: "settings.reminder.time"),
                            selection: $reminderTime,
                            displayedComponents: .hourAndMinute
                        )
                        .onChange(of: reminderTime) { _, _ in
                            guard hasLoadedInitialTime else { return }
                            Task {
                                await applyReminder(enabled: true)
                            }
                        }
                    }
                } header: {
                    Text(String(localized: "settings.section.notification"))
                }

                // ユーザーフィードバック・バグ報告
                Section {
                    Button {
                        showFeedbackForm = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "bubble.left.and.exclamationmark.bubble.right.fill")
                                .font(.title3)
                                .foregroundStyle(.blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(String(localized: "settings.feedback.title"))
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text(String(localized: "settings.feedback.subtitle"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text(String(localized: "settings.section.support"))
                }

                // データ管理
                Section {
                    Button(role: .destructive) {
                        showClearConfirm = true
                    } label: {
                        Text(String(localized: "settings.data.clear_all"))
                    }
                    .disabled(recorderService.isRecording)
                } header: {
                    Text(String(localized: "settings.section.data"))
                } footer: {
                    if recorderService.isRecording {
                        Text(String(localized: "settings.data.clear_disabled_recording"))
                    }
                }

                // 受診先を探す（非収益・公的情報リンク）
                Section(String(localized: "consult.section.title")) {
                    if let url = URL(string: AmazonAffiliateService.isJapanLocale() ? "https://jssr.jp/list" : "https://sleepeducation.org/sleep-center/") {
                        Button {
                            openURL(url)
                        } label: {
                            Label(String(localized: "consult.find_specialist"), systemImage: "cross.case.fill")
                        }
                    }
                }

                // 姉妹アプリ（SKOverlay による相互送客）
                Section(String(localized: "settings.section.other_apps")) {
                    Button {
                        showAdditiveOverlay = true
                    } label: {
                        Label(String(localized: "settings.other_apps.additive_checker"), systemImage: "barcode.viewfinder")
                    }
                    .appStoreOverlay(isPresented: $showAdditiveOverlay) {
                        SKOverlay.AppConfiguration(appIdentifier: "6840566899", position: .bottom)
                    }

                    Button {
                        showSabakiOverlay = true
                    } label: {
                        Label(String(localized: "settings.other_apps.sabaki_navi"), systemImage: "fish.fill")
                    }
                    .appStoreOverlay(isPresented: $showSabakiOverlay) {
                        SKOverlay.AppConfiguration(appIdentifier: "6846595268", position: .bottom)
                    }

                    Button {
                        showYomichiOverlay = true
                    } label: {
                        Label(String(localized: "settings.other_apps.yomichi"), systemImage: "figure.walk.motion")
                    }
                    .appStoreOverlay(isPresented: $showYomichiOverlay) {
                        SKOverlay.AppConfiguration(appIdentifier: "6840279783", position: .bottom)
                    }
                }

                // 免責事項・アプリ情報
                Section(String(localized: "settings.section.about")) {
                    DisclaimerBanner()
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)

                    Button(String(localized: "legal.privacy_policy.title")) {
                        legalDocument = .privacyPolicy
                    }

                    Button(String(localized: "legal.terms.title")) {
                        legalDocument = .termsOfUse
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(localized: "settings.references.title"))
                            .font(.subheadline.bold())
                        Text(String(localized: "settings.references.body"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)

                    if adService.isPrivacyOptionsRequired {
                        Button(String(localized: "settings.privacy_options")) {
                            Task { await adService.presentPrivacyOptions() }
                        }
                    }

                    HStack {
                        Text(String(localized: "settings.version"))
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(String(localized: "settings.title"))
            .onAppear {
                var components = DateComponents()
                components.hour = notificationService.reminderHour
                components.minute = notificationService.reminderMinute
                if let date = Calendar.current.date(from: components) {
                    reminderTime = date
                }
                DispatchQueue.main.async {
                    hasLoadedInitialTime = true
                }
            }
            .sheet(item: $legalDocument) { doc in
                LegalDocumentView(documentType: doc)
            }
            .sheet(isPresented: $showFeedbackForm) {
                FeedbackView()
            }
            .sheet(isPresented: $showPlusPaywall) {
                PlusPaywallView()
            }
            .confirmationDialog(
                String(localized: "settings.data.clear_confirm_title"),
                isPresented: $showClearConfirm,
                titleVisibility: .visible
            ) {
                Button(String(localized: "settings.data.clear_confirm_button"), role: .destructive) {
                    appState.clearAllHistory()
                }
                Button(String(localized: "common.cancel"), role: .cancel) {}
            }
            .alert(String(localized: "common.error"), isPresented: $notificationDeniedAlert) {
                Button(String(localized: "monitor.permission.open_settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                Button(String(localized: "common.ok"), role: .cancel) {}
            } message: {
                Text(String(localized: "settings.reminder.permission_denied"))
            }
        }
    }

    private func applyReminder(enabled: Bool) async {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: reminderTime)
        let hour = comps.hour ?? 22
        let minute = comps.minute ?? 30
        let success = await notificationService.updateSchedule(enabled: enabled, hour: hour, minute: minute)
        if enabled && !success {
            notificationDeniedAlert = true
        }
    }
}
