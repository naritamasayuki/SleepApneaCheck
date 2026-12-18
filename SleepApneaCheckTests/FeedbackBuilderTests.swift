import XCTest
@testable import SleepApneaCheck

final class FeedbackBuilderTests: XCTestCase {

    func testMakeSubjectUsesPrefixAndFallback() {
        let withCustom = FeedbackBuilder.makeSubject(category: .bugReport, customSubject: "録音ボタンが反応しない")
        XCTAssertEqual(withCustom, "[Bug] 録音ボタンが反応しない")

        let emptyCustom = FeedbackBuilder.makeSubject(category: .featureRequest, customSubject: "   ")
        XCTAssertTrue(emptyCustom.hasPrefix("[Feature] SleepApnea Check"))
    }

    func testMakeBodyIncludesAndExcludesDeviceInfo() {
        let withInfo = FeedbackBuilder.makeBody(
            category: .bugReport,
            message: "グラフ表示がずれる",
            includeDeviceInfo: true,
            appVersion: "1.1.0",
            buildNumber: "2",
            osVersion: "18.0",
            localeIdentifier: "ja_JP"
        )
        XCTAssertTrue(withInfo.contains("グラフ表示がずれる"))
        XCTAssertTrue(withInfo.contains("App Version: 1.1.0 (2)"))
        XCTAssertTrue(withInfo.contains("OS: iOS 18.0"))
        XCTAssertTrue(withInfo.contains("Locale: ja_JP"))

        let withoutInfo = FeedbackBuilder.makeBody(
            category: .general,
            message: "使いやすいです",
            includeDeviceInfo: false,
            appVersion: "1.1.0",
            buildNumber: "2",
            osVersion: "18.0",
            localeIdentifier: "ja_JP"
        )
        XCTAssertTrue(withoutInfo.contains("使いやすいです"))
        XCTAssertFalse(withoutInfo.contains("App Version:"))
    }

    func testURLGeneration() {
        let ghURL = FeedbackBuilder.makeGitHubIssueURL(
            category: .featureRequest,
            subject: "[Feature] Dark mode",
            body: "Please add dark mode"
        )
        XCTAssertNotNil(ghURL)
        XCTAssertTrue(ghURL?.absoluteString.contains("github.com/naritamasayuki/SleepApneaCheck/issues/new") == true)
        XCTAssertTrue(ghURL?.absoluteString.contains("labels=enhancement") == true)

        let mailURL = FeedbackBuilder.makeMailtoURL(subject: "[Bug] Test", body: "Detail")
        XCTAssertNotNil(mailURL)
        XCTAssertEqual(mailURL?.scheme, "mailto")
    }

    func testAnonymousFeedbackBuildRequestAndValidation() throws {
        let service = AnonymousFeedbackService()

        XCTAssertThrowsError(
            try service.buildRequest(
                category: .featureRequest,
                customSubject: "",
                message: "   \n  ",
                includeDeviceInfo: true,
                appVersion: "1.6.2",
                buildNumber: "19",
                osVersion: "18.0",
                localeIdentifier: "ja_JP"
            )
        )

        let request = try service.buildRequest(
            category: .featureRequest,
            customSubject: "ウィジェット希望",
            message: "ロック画面ウィジェットが欲しいです",
            includeDeviceInfo: false,
            appVersion: "1.6.2",
            buildNumber: "19",
            osVersion: "18.0",
            localeIdentifier: "ja_JP"
        )
        XCTAssertEqual(request.url?.absoluteString, "https://formsubmit.co/ajax/1c4b408efd91d99ee06dc7dce2764b4a")
        XCTAssertEqual(request.httpMethod, "POST")
        let bodyData = try XCTUnwrap(request.httpBody)
        let payload = try JSONDecoder().decode(AnonymousFeedbackPayload.self, from: bodyData)
        XCTAssertEqual(payload.appVersion, "-")
        XCTAssertEqual(payload._honey, "")
        XCTAssertEqual(payload._captcha, "false")
        XCTAssertTrue(payload._subject.contains("睡眠時無呼吸チェック"))
        XCTAssertTrue(payload.message.contains("ロック画面ウィジェットが欲しいです"))

        let requestWithDevice = try service.buildRequest(
            category: .featureRequest,
            customSubject: "ウィジェット希望",
            message: "ロック画面ウィジェットが欲しいです",
            includeDeviceInfo: true,
            appVersion: "1.6.2",
            buildNumber: "19",
            osVersion: "18.0",
            localeIdentifier: "ja_JP"
        )
        let bodyWithDevice = try XCTUnwrap(requestWithDevice.httpBody)
        let payloadWithDevice = try JSONDecoder().decode(AnonymousFeedbackPayload.self, from: bodyWithDevice)
        XCTAssertEqual(payloadWithDevice.appVersion, "1.6.2 (19)")

        let okResponse = HTTPURLResponse(
            url: AnonymousFeedbackService.endpointURL,
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        )!
        XCTAssertNoThrow(
            try AnonymousFeedbackService.validateResponse(
                data: Data(#"{"success":"true","message":"The form was submitted successfully."}"#.utf8),
                response: okResponse
            )
        )
        XCTAssertThrowsError(
            try AnonymousFeedbackService.validateResponse(
                data: Data(#"{"success":"false","message":"Needs Activation"}"#.utf8),
                response: okResponse
            )
        )
    }
}
