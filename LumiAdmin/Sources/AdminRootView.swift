import SwiftUI

struct AdminRootView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loadState: AdminWebLoadState = .loading
    @State private var reloadToken = 0
    @State private var intro = false

    private var pageColor: Color {
        colorScheme == .dark
            ? Color(red: 23 / 255, green: 19 / 255, blue: 18 / 255)
            : Color(red: 245 / 255, green: 238 / 255, blue: 230 / 255)
    }

    var body: some View {
        ZStack {
            pageColor.ignoresSafeArea()

            AdminWebView(loadState: $loadState, reloadToken: reloadToken)
                .ignoresSafeArea()

            if loadState == .loading {
                AdminSplashView(intro: intro)
                    .transition(.opacity)
            } else if case let .failed(message) = loadState {
                AdminLoadFailureView(message: message, reduceMotion: reduceMotion) {
                    loadState = .loading
                    reloadToken += 1
                }
                .transition(.opacity)
            }
        }
        .background(pageColor.ignoresSafeArea())
        .animation(
            reduceMotion ? .easeOut(duration: 0.2) : .easeOut(duration: 0.32),
            value: loadState
        )
        .onAppear {
            guard !intro else { return }
            if reduceMotion {
                intro = true
            } else {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.94)) {
                    intro = true
                }
            }
        }
    }
}

private struct AdminSplashView: View {
    let intro: Bool

    var body: some View {
        ZStack {
            Color.clear

            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(red: 0.96, green: 0.61, blue: 0.68).opacity(0.34), .clear],
                        center: .center,
                        startRadius: 8,
                        endRadius: 158
                    )
                )
                .frame(width: 320, height: 320)
                .blur(radius: 8)
                .scaleEffect(intro ? 1 : 0.85)
                .opacity(intro ? 1 : 0)
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                Image("LaunchLogo")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 88, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
                    .shadow(color: Color.black.opacity(0.17), radius: 24, x: 0, y: 15)
                    .scaleEffect(intro ? 1 : 0.9)
                    .opacity(intro ? 1 : 0)

                Text("拾光管理台")
                    .font(.system(size: 25, weight: .semibold, design: .serif))
                    .tracking(0.3)
                    .padding(.top, 22)
                    .opacity(intro ? 1 : 0)

                Text("正在打开管理台…")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
                    .opacity(intro ? 1 : 0)

                ProgressView()
                    .controlSize(.small)
                    .tint(Color(red: 0.72, green: 0.33, blue: 0.42))
                    .padding(.top, 22)
                    .opacity(intro ? 1 : 0)
            }
            .padding(.horizontal, 28)
            .offset(y: intro ? 0 : 8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("正在打开拾光管理台")
    }
}

private struct AdminLoadFailureView: View {
    let message: String
    let reduceMotion: Bool
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(Color(red: 0.70, green: 0.31, blue: 0.39))
                .frame(width: 76, height: 76)
                .background(.ultraThinMaterial, in: Circle())
                .accessibilityHidden(true)

            Text("管理台没能打开")
                .font(.system(size: 24, weight: .semibold, design: .serif))
                .padding(.top, 20)

            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.top, 8)
                .padding(.horizontal, 32)

            Button(action: retry) {
                Label("重新打开", systemImage: "arrow.clockwise")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(minWidth: 156, minHeight: 50)
                    .padding(.horizontal, 16)
                    .foregroundStyle(.white)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color(red: 0.29, green: 0.21, blue: 0.19))
                    )
            }
            .buttonStyle(AdminPressButtonStyle(reduceMotion: reduceMotion))
            .padding(.top, 24)
            .accessibilityHint("重新加载管理台页面")
        }
        .padding(.horizontal, 20)
        .accessibilityElement(children: .contain)
    }
}

private struct AdminPressButtonStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.13), value: configuration.isPressed)
    }
}
