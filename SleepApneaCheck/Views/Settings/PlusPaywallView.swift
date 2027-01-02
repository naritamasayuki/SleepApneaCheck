import StoreKit
import SwiftUI

/// 「睡眠ケア Plus」（広告非表示・対策効果の詳細比較）アップグレード画面
struct PlusPaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var plusService: PlusEntitlementService
    @EnvironmentObject private var adService: AdService
    @EnvironmentObject private var rewardedService: RewardedTrialService
    @EnvironmentObject private var recorderService: AudioRecorderService

    @State private var selectedProductID: String = PlusProducts.yearly
    @State private var showTerms = false
    @State private var showManageSubscriptions = false
    @State private var showRedeemCode = false

    private static let privacyPolicyURL = URL(string: "https://naritamasayuki.github.io/SleepApneaCheck/privacy-policy.html")!
    private static let eulaURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // ヘッダー
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Image(systemName: "sparkles")
                                .font(.title2)
                                .foregroundStyle(.orange)
                            Text(String(localized: "plus.title"))
                                .font(.title2.bold())
                        }
                        Text(String(localized: "plus.subtitle"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    // 特典一覧（実装済みの非医療・便利機能のみ）
                    VStack(alignment: .leading, spacing: 12) {
                        featureRow(symbol: "doc.text.magnifyingglass", color: .indigo, key: "plus.feature.trend_pdf")
                        featureRow(symbol: "applewatch.radiowaves.left.and.right", color: .teal, key: "plus.feature.watch_overlay")
                        featureRow(symbol: "chart.bar.xaxis", color: .green, key: "plus.feature.remedy_compare")
                        featureRow(symbol: "rectangle.slash", color: .blue, key: "plus.feature.no_ads")
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    if plusService.isPlus {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.seal.fill")
                                    .foregroundStyle(.green)
                                Text(String(localized: "plus.status.active"))
                                    .font(.headline)
                            }

                            if plusService.activeProductIDs.contains(PlusProducts.lifetime) && plusService.willAutoRenew {
                                Text(String(localized: "plus.lifetime.cancel_sub_hint"))
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            }

                            let hasSubscription = plusService.activeProductIDs.contains(where: { $0 != PlusProducts.lifetime })
                            if hasSubscription {
                                Button {
                                    showManageSubscriptions = true
                                } label: {
                                    Label(String(localized: "plus.manage_subscription"), systemImage: "gearshape")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                            }

                            if !plusService.activeProductIDs.contains(PlusProducts.lifetime),
                               let lifetime = plusService.products.first(where: { $0.id == PlusProducts.lifetime }) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Button {
                                        Task { _ = await plusService.purchase(lifetime) }
                                    } label: {
                                        Text(String(localized: "plus.upgrade_lifetime \(lifetime.displayPrice)"))
                                            .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .disabled(plusService.isPurchasing)
                                    if plusService.willAutoRenew {
                                        Text(String(localized: "plus.upgrade_lifetime.note"))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.green.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    } else {
                        // プラン選択
                        planSelectionSection

                        // 任意のリワード広告24時間お試し
                        if rewardedService.isReady && plusService.canClaimRewardedTrialToday && !recorderService.isRecording {
                            VStack(spacing: 6) {
                                Button {
                                    rewardedService.present(adService: adService, plusService: plusService) {
                                        dismiss()
                                    }
                                } label: {
                                    Label(String(localized: "plus.rewarded.button"), systemImage: "play.rectangle.fill")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                Text(String(localized: "plus.rewarded.note"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                        }

                        // 購入復元・オファーコードボタン
                        VStack(spacing: 8) {
                            Button(String(localized: "plus.restore")) {
                                Task {
                                    await plusService.restorePurchases()
                                    if plusService.isPlus {
                                        dismiss()
                                    }
                                }
                            }
                            .font(.footnote)
                            .disabled(plusService.isPurchasing)

                            Button(String(localized: "plus.redeem_code")) {
                                showRedeemCode = true
                            }
                            .font(.footnote)
                        }
                        .frame(maxWidth: .infinity)
                    }

                    // 無料機能維持・非医療の注記 & 規約リンク（Apple 3.1.2 / 1.4.1 対応）
                    VStack(alignment: .leading, spacing: 8) {
                        Text(String(localized: "plus.free_core_note"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(String(localized: "plus.not_medical_note"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(String(localized: "plus.subscription.disclaimer"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)

                        HStack(spacing: 16) {
                            Button(String(localized: "legal.eula.title")) {
                                openURL(Self.eulaURL)
                            }
                            .font(.caption)
                            Button(String(localized: "legal.terms.title")) {
                                showTerms = true
                            }
                            .font(.caption)
                            Button(String(localized: "legal.privacy_policy.title")) {
                                openURL(Self.privacyPolicyURL)
                            }
                            .font(.caption)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "common.close")) {
                        dismiss()
                    }
                }
            }
            .task {
                if plusService.products.isEmpty {
                    await plusService.loadProducts()
                }
                await rewardedService.preload(
                    adService: adService,
                    plusService: plusService,
                    isRecording: recorderService.isRecording
                )
            }
            .sheet(isPresented: $showTerms) {
                LegalDocumentView(documentType: .termsOfUse)
            }
            .manageSubscriptionsSheet(isPresented: $showManageSubscriptions)
            .offerCodeRedemption(isPresented: $showRedeemCode) { _ in
                Task { await plusService.refreshEntitlements() }
            }
            .alert(
                String(localized: "common.error"),
                isPresented: Binding(
                    get: { plusService.purchaseErrorMessage != nil },
                    set: { if !$0 { plusService.clearError() } }
                )
            ) {
                Button(String(localized: "common.ok"), role: .cancel) {}
            } message: {
                Text(plusService.purchaseErrorMessage ?? "")
            }
            .alert(
                String(localized: "plus.title"),
                isPresented: Binding(
                    get: { plusService.infoMessage != nil },
                    set: { if !$0 { plusService.clearInfo() } }
                )
            ) {
                Button(String(localized: "common.ok"), role: .cancel) {}
            } message: {
                Text(plusService.infoMessage ?? "")
            }
        }
    }

    @ViewBuilder
    private var planSelectionSection: some View {
        if plusService.isLoadingProducts {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding()
        } else if plusService.products.isEmpty {
            VStack(spacing: 10) {
                Text(String(localized: "plus.products.unavailable"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button(String(localized: "plus.products.reload")) {
                    Task { await plusService.loadProducts() }
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity)
            .padding()
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        } else {
            VStack(spacing: 10) {
                ForEach(plusService.products, id: \.id) { product in
                    let isSelected = selectedProductID == product.id
                    Button {
                        selectedProductID = product.id
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(product.displayName)
                                        .font(.subheadline.bold())
                                        .foregroundStyle(.primary)
                                    if product.id == PlusProducts.yearly {
                                        Text(String(localized: "plus.badge.best_value"))
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.orange.opacity(0.18))
                                            .foregroundStyle(.orange)
                                            .clipShape(Capsule())
                                    }
                                }
                                Text(product.description)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(product.displayPrice)
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(.primary)
                                Text(periodText(for: product))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding()
                        .background(Color(.secondarySystemGroupedBackground))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(isSelected ? Color.blue : Color.clear, lineWidth: 2)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }

                if let selected = plusService.products.first(where: { $0.id == selectedProductID }) ?? plusService.products.first {
                    Button {
                        Task {
                            let purchased = await plusService.purchase(selected)
                            if purchased {
                                dismiss()
                            }
                        }
                    } label: {
                        if plusService.isPurchasing {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                        } else {
                            Text(String(localized: "plus.button.purchase_with_period \(selected.displayPrice) \(periodText(for: selected))"))
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(plusService.isPurchasing)
                    .padding(.top, 4)
                }
            }
        }
    }

    private func periodText(for product: Product) -> String {
        guard let period = product.subscription?.subscriptionPeriod else {
            return String(localized: "plus.period.lifetime")
        }
        switch period.unit {
        case .year:
            return String(localized: "plus.period.per_year")
        case .month:
            return String(localized: "plus.period.per_month")
        default:
            return period.debugDescription
        }
    }

    private func featureRow(symbol: String, color: Color, key: String.LocalizationValue) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(color)
                .frame(width: 28)
            Text(String(localized: key))
                .font(.subheadline)
            Spacer()
        }
    }
}
