import Foundation
import os
import UIKit

/// ユーザーフィードバックの種別
enum FeedbackCategory: String, CaseIterable, Identifiable, Sendable {
    case featureRequest
    case bugReport
    case general

    var id: String { rawValue }

    /// ローカライズされたカテゴリ表示名
    var localizedTitle: String {
        switch self {
        case .featureRequest:
            return String(localized: "feedback.category.feature")
        case .bugReport:
            return String(localized: "feedback.category.bug")
        case .general:
            return String(localized: "feedback.category.general")
        }
    }

    /// GitHub Issue 用のラベル名
    var githubLabel: String {
        switch self {
        case .featureRequest: return "enhancement"
        case .bugReport: return "bug"
        case .general: return "feedback"
        }
    }

    /// 件名プレフィックス
    var subjectPrefix: String {
        switch self {
        case .featureRequest: return "[Feature]"
        case .bugReport: return "[Bug]"
        case .general: return "[Feedback]"
        }
    }
}

/// フィードバック送信用の本文・URLを組み立てる純粋ロジック
enum FeedbackBuilder {
    static let githubIssuesBaseURL = "https://github.com/naritamasayuki/SleepApneaCheck/issues/new"
    static let supportEmail = "doronko.narunaru@gmail.com"

    /// 送信用の件名を生成する
    static func makeSubject(category: FeedbackCategory, customSubject: String) -> String {
        let trimmed = customSubject.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "\(category.subjectPrefix) SleepApnea Check \(category.localizedTitle)"
        }
        return "\(category.subjectPrefix) \(trimmed)"
    }

    /// 送信用本文を生成する（必要に応じて端末・アプリ環境情報を添付）
    static func makeBody(
        category: FeedbackCategory,
        message: String,
        includeDeviceInfo: Bool,
        appVersion: String,
        buildNumber: String,
        osVersion: String,
        localeIdentifier: String
    ) -> String {
        var lines: [String] = []
        lines.append("Category: \(category.localizedTitle)")
        lines.append("")
        lines.append(message.trimmingCharacters(in: .whitespacesAndNewlines))

        if includeDeviceInfo {
            lines.append("")
            lines.append("---")
            lines.append("App Version: \(appVersion) (\(buildNumber))")
            lines.append("OS: iOS \(osVersion)")
            lines.append("Locale: \(localeIdentifier)")
        }

        return lines.joined(separator: "\n")
    }

    /// GitHub Issue 新規作成用のプリフィル済み URL を生成する
    static func makeGitHubIssueURL(
        category: FeedbackCategory,
        subject: String,
        body: String
    ) -> URL? {
        var components = URLComponents(string: githubIssuesBaseURL)
        components?.queryItems = [
            URLQueryItem(name: "title", value: subject),
            URLQueryItem(name: "body", value: body),
            URLQueryItem(name: "labels", value: category.githubLabel)
        ]
        return components?.url
    }

    /// メールアプリ起動用の mailto URL を生成する
    static func makeMailtoURL(subject: String, body: String) -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = supportEmail
        components.queryItems = [
            URLQueryItem(name: "subject", value: subject),
            URLQueryItem(name: "body", value: body)
        ]
        return components.url
    }

    /// 現在の端末・アプリ情報から本文を生成する便利メソッド
    @MainActor
    static func makeCurrentBody(
        category: FeedbackCategory,
        message: String,
        includeDeviceInfo: Bool
    ) -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
        let osVersion = UIDevice.current.systemVersion
        let localeID = Locale.current.identifier

        return makeBody(
            category: category,
            message: message,
            includeDeviceInfo: includeDeviceInfo,
            appVersion: version,
            buildNumber: build,
            osVersion: osVersion,
            localeIdentifier: localeID
        )
    }
}

/// 匿名フィードバック送信時のエラー定義
enum AnonymousFeedbackError: LocalizedError {
    case emptyMessage
    case serverError(statusCode: Int)
    case networkError(Error)

    var errorDescription: String? {
        switch self {
        case .emptyMessage:
            return String(localized: "feedback.error.empty")
        case .serverError:
            return String(localized: "feedback.error.server")
        case .networkError:
            return String(localized: "feedback.error.network")
        }
    }
}

/// FormSubmit 宛ての匿名送信ペイロード（氏名・メールアドレス・健康データは含めない）
struct AnonymousFeedbackPayload: Codable, Equatable {
    let category: String
    let message: String
    let appVersion: String
    let _subject: String
    let _captcha: String
    let _template: String
}

/// FormSubmit（https://formsubmit.co）を利用して完全匿名で要望・不具合報告を送信するサービス
final class AnonymousFeedbackService {
    static let endpointURL = URL(string: "https://formsubmit.co/ajax/doronko.narunaru@gmail.com")!
    private static let logger = Logger(subsystem: "com.naritamasayuki.sleepapneacheck", category: "AnonymousFeedback")

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// 個人情報を含まない FormSubmit 用リクエストを構築する
    func buildRequest(
        category: FeedbackCategory,
        customSubject: String,
        message: String,
        includeDeviceInfo: Bool,
        appVersion: String,
        buildNumber: String,
        osVersion: String,
        localeIdentifier: String
    ) throws -> URLRequest {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AnonymousFeedbackError.emptyMessage
        }

        let bodyText = FeedbackBuilder.makeBody(
            category: category,
            message: trimmed,
            includeDeviceInfo: includeDeviceInfo,
            appVersion: appVersion,
            buildNumber: buildNumber,
            osVersion: osVersion,
            localeIdentifier: localeIdentifier
        )
        let subjectText = FeedbackBuilder.makeSubject(category: category, customSubject: customSubject)

        let payload = AnonymousFeedbackPayload(
            category: category.localizedTitle,
            message: bodyText,
            appVersion: "\(appVersion) (\(buildNumber))",
            _subject: "【睡眠時無呼吸チェック】\(subjectText)",
            _captcha: "false",
            _template: "table"
        )

        var request = URLRequest(url: Self.endpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("https://naritamasayuki.github.io/SleepApneaCheck/", forHTTPHeaderField: "Referer")
        request.setValue("https://naritamasayuki.github.io", forHTTPHeaderField: "Origin")
        request.httpBody = try JSONEncoder().encode(payload)
        return request
    }

    /// FormSubmit のレスポンス（HTTP 200 でも {"success":"false"} を返す仕様に対応）を検証する
    static func validateResponse(data: Data, response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw AnonymousFeedbackError.serverError(statusCode: -1)
        }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            logger.error("匿名フィードバックサーバーエラー status=\(http.statusCode) body=\(body)")
            throw AnonymousFeedbackError.serverError(statusCode: http.statusCode)
        }
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let rawSuccess = json["success"] {
            let isSuccessString = (rawSuccess as? String)?.lowercased() == "true"
            let isSuccessBool = (rawSuccess as? Bool) == true
            if !isSuccessString && !isSuccessBool {
                let reason = json["message"] as? String ?? "unknown"
                logger.error("匿名フィードバック送信拒否: \(reason)")
                throw AnonymousFeedbackError.serverError(statusCode: http.statusCode)
            }
        }
    }

    /// アプリ内から匿名で要望・不具合報告を送信する
    @MainActor
    func submit(
        category: FeedbackCategory,
        customSubject: String,
        message: String,
        includeDeviceInfo: Bool
    ) async throws {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
        let osVersion = UIDevice.current.systemVersion
        let localeID = Locale.current.identifier

        let request = try buildRequest(
            category: category,
            customSubject: customSubject,
            message: message,
            includeDeviceInfo: includeDeviceInfo,
            appVersion: version,
            buildNumber: build,
            osVersion: osVersion,
            localeIdentifier: localeID
        )

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            Self.logger.error("匿名フィードバック通信エラー: \(error.localizedDescription)")
            throw AnonymousFeedbackError.networkError(error)
        }

        try Self.validateResponse(data: data, response: response)
        Self.logger.info("匿名フィードバックを送信しました（個人情報非送信）")
    }
}
