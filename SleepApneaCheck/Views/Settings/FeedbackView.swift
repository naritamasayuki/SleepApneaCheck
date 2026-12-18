import SwiftUI
import UIKit

/// ユーザーからの要望・バグレポートを受け付けるフォーム画面
struct FeedbackView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var category: FeedbackCategory = .featureRequest
    @State private var subject: String = ""
    @State private var message: String = ""
    @State private var includeDeviceInfo: Bool = true
    @State private var copiedNotice: Bool = false
    @State private var mailUnavailableAlert: Bool = false
    @AppStorage("feedback_last_sent") private var lastSentTimestamp: Double = 0
    @State private var isSubmittingAnonymous: Bool = false
    @State private var showAnonymousSuccessAlert: Bool = false
    @State private var lastSentCategory: FeedbackCategory = .featureRequest
    @State private var anonymousErrorMessage: String?
    @FocusState private var isInputFocused: Bool

    private let anonymousService = AnonymousFeedbackService()
    private static let maxMessageLength = 2000
    private static let minSendIntervalSeconds: TimeInterval = 60

    private var canSubmit: Bool {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= Self.maxMessageLength
    }

    private var canSubmitAnonymously: Bool {
        canSubmit && Date().timeIntervalSince1970 - lastSentTimestamp > Self.minSendIntervalSeconds
    }

    private var builtSubject: String {
        FeedbackBuilder.makeSubject(category: category, customSubject: subject)
    }

    private var builtBody: String {
        FeedbackBuilder.makeCurrentBody(
            category: category,
            message: message,
            includeDeviceInfo: includeDeviceInfo
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(String(localized: "feedback.intro"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Section(String(localized: "feedback.section.details")) {
                    Picker(String(localized: "feedback.category.label"), selection: $category) {
                        ForEach(FeedbackCategory.allCases) { item in
                            Text(item.localizedTitle).tag(item)
                        }
                    }

                    TextField(String(localized: "feedback.subject.placeholder"), text: $subject)
                        .focused($isInputFocused)

                    ZStack(alignment: .topLeading) {
                        if message.isEmpty {
                            Text(String(localized: "feedback.message.placeholder"))
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .padding(.leading, 4)
                        }
                        TextEditor(text: $message)
                            .frame(minHeight: 130)
                            .focused($isInputFocused)
                    }
                }

                Section {
                    Toggle(String(localized: "feedback.include_device_info"), isOn: $includeDeviceInfo)
                } footer: {
                    Text(String(localized: "feedback.device_info.footer"))
                }

                Section {
                    Button {
                        Task {
                            await sendAnonymously()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if isSubmittingAnonymous {
                                ProgressView()
                                    .tint(.white)
                            }
                            Label(
                                isSubmittingAnonymous
                                    ? String(localized: "feedback.sending")
                                    : String(localized: "feedback.button.send_anonymous"),
                                systemImage: "paperplane.fill"
                            )
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSubmitAnonymously || isSubmittingAnonymous)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)

                    Text(String(localized: "feedback.anonymous.privacy_note"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    Button {
                        sendViaMail()
                    } label: {
                        Label(String(localized: "feedback.button.send_email"), systemImage: "envelope.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!canSubmit || isSubmittingAnonymous)

                    Button {
                        sendViaGitHub()
                    } label: {
                        Label(String(localized: "feedback.button.send_github"), systemImage: "ladybug.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!canSubmit)

                    Text(String(localized: "feedback.github.public_notice"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    Button {
                        UIPasteboard.general.string = "\(builtSubject)\n\n\(builtBody)"
                        copiedNotice = true
                    } label: {
                        Label(
                            copiedNotice
                                ? String(localized: "feedback.button.copied")
                                : String(localized: "feedback.button.copy"),
                            systemImage: copiedNotice ? "checkmark.circle.fill" : "doc.on.doc"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .disabled(!canSubmit)
                } header: {
                    Text(String(localized: "feedback.section.send"))
                }
            }
            .navigationTitle(String(localized: "feedback.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "common.close")) {
                        dismiss()
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(String(localized: "common.done")) {
                        isInputFocused = false
                    }
                }
            }
            .alert(String(localized: "feedback.anonymous.success_title"), isPresented: $showAnonymousSuccessAlert) {
                if lastSentCategory != .bugReport,
                   let reviewURL = URL(string: "https://apps.apple.com/app/id6837932006?action=write-review") {
                    Button(String(localized: "feedback.button.write_review")) {
                        openURL(reviewURL)
                        dismiss()
                    }
                }
                Button(String(localized: "common.ok")) {
                    dismiss()
                }
            } message: {
                Text(String(localized: "feedback.anonymous.success_message"))
            }
            .alert(
                String(localized: "common.error"),
                isPresented: Binding(
                    get: { anonymousErrorMessage != nil },
                    set: { if !$0 { anonymousErrorMessage = nil } }
                )
            ) {
                Button(String(localized: "common.ok"), role: .cancel) {}
            } message: {
                Text(anonymousErrorMessage ?? "")
            }
            .alert(String(localized: "common.error"), isPresented: $mailUnavailableAlert) {
                Button(String(localized: "common.ok"), role: .cancel) {}
            } message: {
                Text(String(localized: "feedback.mail_unavailable"))
            }
        }
    }

    private func sendAnonymously() async {
        isInputFocused = false
        isSubmittingAnonymous = true
        defer { isSubmittingAnonymous = false }

        do {
            try await anonymousService.submit(
                category: category,
                customSubject: subject,
                message: message,
                includeDeviceInfo: includeDeviceInfo
            )
            lastSentTimestamp = Date().timeIntervalSince1970
            lastSentCategory = category
            subject = ""
            message = ""
            showAnonymousSuccessAlert = true
        } catch {
            anonymousErrorMessage = error.localizedDescription
        }
    }

    private func sendViaMail() {
        guard let url = FeedbackBuilder.makeMailtoURL(subject: builtSubject, body: builtBody) else {
            mailUnavailableAlert = true
            return
        }
        openURL(url) { accepted in
            if !accepted {
                mailUnavailableAlert = true
            }
        }
    }

    private func sendViaGitHub() {
        guard let url = FeedbackBuilder.makeGitHubIssueURL(
            category: category,
            subject: builtSubject,
            body: builtBody
        ) else { return }
        openURL(url)
    }
}
