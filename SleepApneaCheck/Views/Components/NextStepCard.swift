import SwiftUI

/// 高リスク判定時に受診案内・PDF出力・専門施設リンクをまとめて提示するカード（診断は行わない）
struct NextStepCard: View {
    let pdfURL: URL?

    private var specialistURL: URL {
        let isJapan = AmazonAffiliateService.isJapanLocale()
        let urlString = isJapan ? "https://jssr.jp/list" : "https://sleepeducation.org/sleep-center/"
        return URL(string: urlString)!
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(String(localized: "nextstep.title"), systemImage: "stethoscope")
                .font(.headline)
                .foregroundStyle(.red)

            Text(String(localized: "nextstep.body"))
                .font(.subheadline)
                .foregroundStyle(.primary)

            VStack(alignment: .leading, spacing: 4) {
                Text(String(localized: "nextstep.checklist.title"))
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Text(String(localized: "nextstep.checklist.items"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 10))

            if let pdfURL {
                ShareLink(item: pdfURL) {
                    Label(String(localized: "pdf.report.export_button"), systemImage: "doc.richtext")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }

            Link(destination: specialistURL) {
                Label(String(localized: "consult.find_specialist"), systemImage: "cross.case.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}
