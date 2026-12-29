import SwiftUI

/// メインの4タブ構成ビュー
struct ContentView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var notificationService: NotificationService
    @EnvironmentObject private var adService: AdService
    @AppStorage("has_seen_onboarding") private var hasSeenOnboarding = false
    @State private var selectedTab = 0
    @State private var showOnboarding = false
    @State private var hasAppliedInitialTab = false

    var body: some View {
        TabView(selection: $selectedTab) {
            ScreeningView(onStartSleepMonitor: {
                selectedTab = 1
            })
            .tabItem {
                Label(String(localized: "tab.screening"), systemImage: "checklist")
            }
            .tag(0)

            SleepMonitorView()
                .tabItem {
                    Label(String(localized: "tab.monitor"), systemImage: "waveform.and.mic")
                }
                .tag(1)

            HistoryView()
                .tabItem {
                    Label(String(localized: "tab.history"), systemImage: "chart.xyaxis.line")
                }
                .tag(2)

            SettingsView()
                .tabItem {
                    Label(String(localized: "tab.settings"), systemImage: "gearshape")
                }
                .tag(3)
        }
        .onAppear {
            if !hasSeenOnboarding {
                showOnboarding = true
            } else if !hasAppliedInitialTab {
                hasAppliedInitialTab = true
                // 録音経験者は毎朝すぐに見返せる「睡眠録音」タブで起動する
                if appState.audioSessions.contains(where: { !$0.isSimulated }) {
                    selectedTab = 1
                }
            }
        }
        .onChange(of: notificationService.shouldOpenMonitorTab) { _, shouldOpen in
            if shouldOpen {
                selectedTab = 1
                notificationService.shouldOpenMonitorTab = false
            }
        }
        .onOpenURL { url in
            guard url.scheme?.lowercased() == "sleepapneacheck" else { return }
            switch url.host?.lowercased() {
            case "monitor":
                selectedTab = 1
            case "history":
                selectedTab = 2
            case "settings":
                selectedTab = 3
            default:
                break
            }
        }
        .sheet(isPresented: $showOnboarding, onDismiss: {
            hasSeenOnboarding = true
            Task {
                await adService.configureIfNeeded()
            }
        }) {
            OnboardingView {
                selectedTab = 1
            }
        }
        .alert(
            String(localized: "common.error"),
            isPresented: Binding(
                get: { appState.alertErrorMessage != nil },
                set: { if !$0 { appState.alertErrorMessage = nil } }
            )
        ) {
            Button(String(localized: "common.ok"), role: .cancel) {}
        } message: {
            Text(appState.alertErrorMessage ?? "")
        }
    }
}
