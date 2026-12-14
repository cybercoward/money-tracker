import SwiftUI
import UIKit

/// Shields financial screens whenever:
/// 1. The scene is not `.active` (hiding balances before iOS captures the app-switcher snapshot).
/// 2. iOS Screen Recording or AirPlay / QuickTime screen mirroring is active while
///    `blockScreenCapture` is enabled.
///
/// Battery & security design:
/// - Instead of keeping a permanent `.blur(radius:)` GPU filter node attached to the root
///   `TabView` during normal 120Hz scrolling, we render an opaque full-screen shield only when
///   hidden. That consumes zero extra GPU power while active AND cannot be mathematically
///   deconvolved (unblurred) from a screenshot.
@MainActor
struct PrivacyBlurModifier: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    let blockScreenCapture: Bool

    @State private var isScreenCaptured: Bool = false

    init(blockScreenCapture: Bool = true) {
        self.blockScreenCapture = blockScreenCapture
    }

    private var isCaptureBlocked: Bool {
        blockScreenCapture && isScreenCaptured
    }

    private var isHidden: Bool {
        scenePhase != .active || isCaptureBlocked
    }

    private static func anyScreenCaptured() -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if scenes.isEmpty { return false }
        return scenes.contains { $0.screen.isCaptured }
    }

    func body(content: Content) -> some View {
        content
            .overlay {
                if isHidden {
                    ZStack {
                        Color(.systemBackground)
                        Rectangle().fill(.ultraThinMaterial)
                        VStack(spacing: 12) {
                            Image(systemName: isCaptureBlocked ? "video.slash.fill" : "lock.shield.fill")
                                .font(.system(size: 52))
                                .foregroundStyle(Color.secondary)
                                .accessibilityHidden(true)

                            if isCaptureBlocked {
                                Text("security.screencapture.blocked.title")
                                    .font(.headline)
                                    .multilineTextAlignment(.center)
                                Text("security.screencapture.blocked.message")
                                    .font(.subheadline)
                                    .foregroundStyle(Color.secondary)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 32)
                            }
                        }
                    }
                    .ignoresSafeArea()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
                isScreenCaptured = Self.anyScreenCaptured()
            }
            .onAppear {
                isScreenCaptured = Self.anyScreenCaptured()
            }
    }
}

extension View {
    @MainActor
    func privacyBlur(blockScreenCapture: Bool = true) -> some View {
        modifier(PrivacyBlurModifier(blockScreenCapture: blockScreenCapture))
    }
}
