import os
import SwiftUI
#if canImport(GoogleMobileAds)
import GoogleMobileAds
#endif

/// 画面下部へ表示するアンカー型アダプティブバナー広告ビュー（UMP同意およびSDK初期化完了後にのみリクエスト）
struct AdBannerView: View {
    @EnvironmentObject private var adService: AdService
    @EnvironmentObject private var plusService: PlusEntitlementService
    #if canImport(GoogleMobileAds)
    @State private var adSize: AdSize?
    #endif

    var body: some View {
        #if canImport(GoogleMobileAds)
        if !plusService.isPlus && adService.isInitialized && adService.canRequestAds {
            GeometryReader { proxy in
                VStack(spacing: 0) {
                    Divider()
                        .padding(.top, 8)
                    if let adSize {
                        AdMobBannerRepresentable(adUnitID: AdService.bannerAdUnitID, adSize: adSize)
                            .frame(width: adSize.size.width, height: adSize.size.height)
                            .frame(maxWidth: .infinity)
                    }
                }
                .onAppear {
                    if proxy.size.width > 0 {
                        adSize = largeAnchoredAdaptiveBanner(width: proxy.size.width)
                    }
                }
                .onChange(of: proxy.size.width) { _, width in
                    if width > 0 {
                        adSize = largeAnchoredAdaptiveBanner(width: width)
                    }
                }
            }
            .frame(height: (adSize?.size.height ?? 50) + 9)
            .background(Color(.secondarySystemBackground))
        }
        #else
        EmptyView()
        #endif
    }
}

#if canImport(GoogleMobileAds)
private struct AdMobBannerRepresentable: UIViewRepresentable {
    let adUnitID: String
    let adSize: AdSize

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: adSize)
        banner.adUnitID = adUnitID
        banner.delegate = context.coordinator
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        banner.rootViewController = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController
        banner.load(Request())
        return banner
    }

    func updateUIView(_ uiView: BannerView, context: Context) {
        if !isAdSizeEqualToSize(size1: uiView.adSize, size2: adSize) {
            uiView.adSize = adSize
            uiView.load(Request())
        }
    }

    final class Coordinator: NSObject, BannerViewDelegate {
        private let logger = Logger(subsystem: "com.naritamasayuki.sleepapneacheck", category: "AdBanner")

        func bannerViewDidReceiveAd(_ bannerView: BannerView) {
            logger.info("AdMob banner loaded successfully")
        }

        func bannerView(_ bannerView: BannerView, didFailToReceiveAdWithError error: Error) {
            // ネットワーク切断や広告在庫なし時もアプリをクラッシュさせない
            logger.warning("AdMob banner load failed: \(error.localizedDescription)")
        }
    }
}
#endif
