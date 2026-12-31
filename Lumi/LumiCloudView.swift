import SwiftUI
import UIKit

// MARK: - Shared small pieces

private struct LumiCloudBanner: View {
    let text: String
    var isError: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: isError ? "exclamationmark.circle.fill" : "info.circle.fill")
                .font(LumiTheme.font(size: 13, weight: .semibold))
                .padding(.top, 1)
            Text(text)
                .font(LumiTheme.font(size: 12, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(isError ? Color.red : LumiTheme.secondaryLabel)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(isError ? Color.red.opacity(0.08) : LumiTheme.raised.opacity(0.8))
        )
        .accessibilityElement(children: .combine)
    }
}

private struct LumiCloudInputModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(LumiTheme.font(size: 16, weight: .medium))
            .padding(.horizontal, 15)
            .frame(minHeight: 50)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(LumiTheme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(LumiTheme.stroke, lineWidth: 1)
            )
            .tint(LumiTheme.accent)
    }
}

private extension View {
    func lumiCloudInput() -> some View { modifier(LumiCloudInputModifier()) }
}

private struct LumiCloudIntroArt: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [LumiTheme.accent.opacity(0.24), LumiTheme.accentWarm.opacity(0.24)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                )
            Image(systemName: "cloud.fill")
                .font(LumiTheme.font(size: 28, weight: .semibold))
                .foregroundStyle(LumiTheme.accent)
        }
        .frame(width: 64, height: 64)
        .accessibilityHidden(true)
    }
}

// MARK: - Cloud entry

struct LumiCloudView: View {
    @EnvironmentObject private var cloud: LumiCloudManager

    var body: some View {
        Group {
            if let deletion = cloud.deletionNotice {
                LumiCloudDeletionOutcomeView(deletion: deletion)
            } else if cloud.isSignedIn {
                LumiCloudCenterView()
            } else {
                LumiCloudAuthView()
            }
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle(L10n("拾光云"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Auth

private struct LumiCloudAuthView: View {
    @EnvironmentObject private var cloud: LumiCloudManager
    @EnvironmentObject private var store: LumiStore
    @State private var mode: AuthMode = .login
    @State private var email = ""
    @State private var password = ""
    @State private var code = ""
    @State private var newPassword = ""
    @State private var busy = false
    @State private var sendingCode = false
    @State private var errorText = ""
    @State private var noticeText = ""
    @State private var cooldownUntil = Date.distantPast
    @State private var sentCode = false
    @State private var codeExpiresAt: Date?

    private enum AuthMode: String, CaseIterable, Identifiable {
        case login, register, forgot
        var id: String { rawValue }
        var title: String {
            switch self {
            case .login: return L10n("登录")
            case .register: return L10n("注册")
            case .forgot: return L10n("找回密码")
            }
        }
        var purpose: String { self == .register ? "register" : "reset_password" }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                introCard
                Picker("", selection: $mode) {
                    ForEach(AuthMode.allCases) { item in Text(item.title).tag(item) }
                }
                .pickerStyle(.segmented)
                .tint(LumiTheme.accent)
                .onChange(of: mode) { _, _ in
                    if store.state.settings.haptics { LumiFeedback.selection() }
                    errorText = ""
                    password = ""
                    newPassword = ""
                    code = ""
                }
                formCard
                privacyCard
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .padding(.bottom, LumiLayout.tabContentBottomClearance)
        }
        .onAppear { cloud.authFlowActive = true }
        .onDisappear { cloud.authFlowActive = false }
    }

    private var introCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            LumiCloudIntroArt()
            Text(L10n("你的记录，只去你自己的云端。"))
                .font(LumiTheme.font(size: 24, weight: .bold, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
            Text(L10n("登录后，可选择要同步的内容；不登录，本机一切照旧。"))
                .font(LumiTheme.font(size: 13, weight: .medium))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lumiCard(corner: 26, padding: 20)
    }

    @ViewBuilder private var formCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            fieldLabel(L10n("邮箱"))
            TextField("", text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .lumiCloudInput()
                .accessibilityLabel(L10n("邮箱"))
                .onChange(of: email) { _, _ in
                    if !errorText.isEmpty { errorText = "" }
                }
                .overlay(alignment: .leading) {
                    if email.isEmpty {
                        Text(verbatim: "name@example.com")
                            .font(LumiTheme.font(size: 16, weight: .medium))
                            .foregroundStyle(LumiTheme.tertiaryLabel)
                            .padding(.leading, 15)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            if mode != .login {
                VStack(alignment: .leading, spacing: 8) {
                    fieldLabel(L10n("验证码"))
                    HStack(alignment: .center, spacing: 8) {
                        TextField(L10n("6 位数字"), text: $code)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .lumiCloudInput()
                            .onChange(of: code) { _, value in
                                let cleaned = String(value.filter { $0.isNumber }.prefix(6))
                                if cleaned != value { code = cleaned }
                                if !errorText.isEmpty { errorText = "" }
                            }
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let remaining = max(0, Int(cooldownUntil.timeIntervalSince(context.date).rounded(.up)))
                            Button {
                                if store.state.settings.haptics { LumiFeedback.tap() }
                                Task { await sendCode() }
                            } label: {
                                Text(remaining > 0 ? L10nFormat("重新发送（%lld 秒）", remaining)
                                     : L10n(sentCode ? "重新发送" : "获取验证码"))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .buttonStyle(LumiSecondaryButtonStyle())
                            .disabled(busy || sendingCode || remaining > 0)
                            .opacity(remaining > 0 || busy || sendingCode ? 0.5 : 1)
                        }
                    }
                }
            }
            if mode == .login || mode == .register {
                fieldLabel(mode == .register ? L10n("设置密码（至少 8 位）") : L10n("密码"))
                SecureField("", text: $password)
                    .textContentType(mode == .register ? .newPassword : .password)
                    .lumiCloudInput()
                    .onChange(of: password) { _, _ in
                        if !errorText.isEmpty { errorText = "" }
                    }
                if mode == .register {
                    Text(L10n("密码需要 8 到 128 个字符。"))
                        .font(LumiTheme.font(size: 11))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
            }
            if mode == .forgot {
                fieldLabel(L10n("新密码（至少 8 位）"))
                SecureField("", text: $newPassword)
                    .textContentType(.newPassword)
                    .lumiCloudInput()
                    .onChange(of: newPassword) { _, _ in
                        if !errorText.isEmpty { errorText = "" }
                    }
            }
            if !errorText.isEmpty { LumiCloudBanner(text: errorText, isError: true) }
            Button {
                if store.state.settings.haptics { LumiFeedback.tap() }
                Task { await submit() }
            } label: {
                HStack(spacing: 7) {
                    if busy { ProgressView().tint(.white) }
                    Text(primaryTitle)
                }
            }
            .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))
            .disabled(busy || sendingCode)
            .opacity(busy || sendingCode ? 0.6 : 1)
            if !noticeText.isEmpty { LumiCloudBanner(text: noticeText) }
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private var primaryTitle: String {
        switch mode {
        case .login: return L10n("登录")
        case .register: return L10n("完成注册")
        case .forgot: return L10n("保存新密码")
        }
    }

    private var privacyCard: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "lock.shield.fill")
                .foregroundStyle(LumiTheme.accentForeground)
                .font(LumiTheme.font(size: 14, weight: .semibold))
            Text(L10n("DeepSeek API Key、应用锁密码和照片不会上传到拾光云。"))
                .font(LumiTheme.font(size: 11.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 3)
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(LumiTheme.font(size: 12, weight: .semibold))
            .foregroundStyle(LumiTheme.secondaryLabel)
    }

    private func sendCode() async {
        guard !busy, !sendingCode else { return }
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        errorText = ""
        noticeText = ""
        guard !cleanEmail.isEmpty else {
            errorText = L10n("先填一下邮箱。")
            return
        }
        sendingCode = true
        defer { sendingCode = false }
        do {
            let result = try await cloud.sendCode(email: cleanEmail, purpose: mode.purpose)
            let wait = max(1, result.resendAfter ?? 60)
            cooldownUntil = Date().addingTimeInterval(TimeInterval(wait))
            sentCode = true
            codeExpiresAt = Date().addingTimeInterval(TimeInterval(max(1, result.expiresIn ?? 600)))
            code = ""
            noticeText = L10nFormat("验证码已发送到 %@，10 分钟内有效。", cleanEmail)
        } catch {
            errorText = cloud.message(for: error)
        }
    }

    private func submit() async {
        guard !busy, !sendingCode else { return }
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        errorText = ""
        noticeText = ""
        switch mode {
        case .login:
            guard !cleanEmail.isEmpty, !password.isEmpty else { errorText = L10n("请填写邮箱和密码。"); return }
        case .register:
            guard !cleanEmail.isEmpty, !code.isEmpty, !password.isEmpty else { errorText = L10n("请填完整邮箱、验证码和密码。"); return }
            guard password.count >= 8 && password.count <= 128 else { errorText = L10n("密码需要 8 到 128 个字符。"); return }
            if let expiry = codeExpiresAt, Date() >= expiry {
                errorText = L10n("验证码已过期，请重新获取。")
                return
            }
        case .forgot:
            guard !cleanEmail.isEmpty, !code.isEmpty, !newPassword.isEmpty else { errorText = L10n("请填完整邮箱、验证码和新密码。"); return }
            guard newPassword.count >= 8 && newPassword.count <= 128 else { errorText = L10n("密码需要 8 到 128 个字符。"); return }
            if let expiry = codeExpiresAt, Date() >= expiry {
                errorText = L10n("验证码已过期，请重新获取。")
                return
            }
        }
        busy = true
        defer { busy = false }
        do {
            switch mode {
            case .login:
                try await cloud.login(email: cleanEmail, password: password)
            case .register:
                try await cloud.register(email: cleanEmail, code: code, password: password)
            case .forgot:
                try await cloud.resetPassword(email: cleanEmail, code: code, newPassword: newPassword)
                mode = .login
                password = ""
                newPassword = ""
                code = ""
                noticeText = L10n("密码已重置，请用新密码登录。")
            }
        } catch {
            if let cloudError = error as? LumiCloudRequestError,
               cloudError.code == "code_expired" ||
               (cloudError.code == "code_invalid" && codeExpiresAt.map({ Date() >= $0 }) == true) {
                errorText = L10n("验证码已过期，请重新获取。")
            } else {
                errorText = cloud.message(for: error)
            }
        }
    }
}

// MARK: - Sync center

private struct LumiCloudCenterView: View {
    @EnvironmentObject private var store: LumiStore
    @EnvironmentObject private var cloud: LumiCloudManager
    @State private var showClear = false
    @State private var showLogout = false
    @State private var showDeleteAccount = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                accountCard
                if !cloud.conflicts.isEmpty { conflictBlock }
                if let error = cloud.errorMessage, !error.isEmpty {
                    LumiCloudBanner(text: error, isError: true)
                }
                if let notice = cloud.noticeMessage, !notice.isEmpty {
                    LumiCloudBanner(text: notice)
                }
                categorySection
                privacyNote
                footerActions
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .padding(.bottom, LumiLayout.tabContentBottomClearance)
        }
        .sheet(isPresented: $showClear) {
            NavigationStack {
                LumiCloudClearView()
                    .environmentObject(cloud)
            }
            .environmentObject(store)
            .environmentObject(cloud)
        }
        .sheet(isPresented: $showDeleteAccount) {
            NavigationStack {
                LumiAccountDeletionView()
            }
            .environmentObject(store)
            .environmentObject(cloud)
        }
        .confirmationDialog(
            L10n("退出登录？"),
            isPresented: $showLogout,
            titleVisibility: .visible
        ) {
            Button(L10n("退出登录"), role: .destructive) {
                if store.state.settings.haptics { LumiFeedback.tap() }
                Task { await cloud.logout() }
            }
            Button(L10n("取消"), role: .cancel) {}
        } message: {
            Text(L10n("退出只清除这台设备的登录状态，本机记录都还在。"))
        }
    }

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 12) {
                LumiCloudIntroArt()
                    .scaleEffect(0.72)
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(cloud.currentUser?.email ?? "")
                        .font(LumiTheme.font(size: 15, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(statusText)
                        .font(LumiTheme.font(size: 11.5, weight: .medium))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            Button {
                if store.state.settings.haptics { LumiFeedback.tap() }
                Task { await cloud.syncAll(firstRun: false, announce: true) }
            } label: {
                HStack(spacing: 7) {
                    if cloud.isSyncing { ProgressView().controlSize(.small) }
                    else { Image(systemName: "arrow.triangle.2.circlepath") }
                    Text(cloud.isSyncing ? L10n("同步中…") : L10n("立即同步"))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(LumiSecondaryButtonStyle(fullWidth: true))
            .disabled(cloud.isSyncing || cloud.isClearing || cloud.isUpdatingSettings)
            .opacity(cloud.isSyncing || cloud.isClearing || cloud.isUpdatingSettings ? 0.55 : 1)
        }
        .lumiCard(corner: 26, padding: 18)
    }

    private var statusText: String {
        guard let profile = cloud.currentProfile else { return L10n("已连接拾光云。") }
        if cloud.isSyncing { return L10n("正在同步…") }
        if !cloud.conflicts.isEmpty {
            return L10nFormat("有 %lld 个类别需要你决定。", cloud.conflicts.count)
        }
        if !profile.confirmed { return L10n("首次连接待你确认。") }
        if let date = profile.lastSyncAt {
            return L10nFormat("已同步 · 上次 %@", date.formatted(date: .omitted, time: .shortened))
        }
        return L10n("已连接拾光云。")
    }

    @ViewBuilder private var conflictBlock: some View {
        if let conflict = cloud.conflicts.first {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n("这一类需要你决定"))
                            .font(LumiTheme.font(size: 15, weight: .bold, design: .rounded))
                        Text(L10nFormat("「%@」在这台设备和云端都有新内容。选一份保留，另一边不会被悄悄覆盖。", conflict.category.title))
                            .font(LumiTheme.font(size: 12))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack(spacing: 14) {
                    Text(L10nFormat("本机 %lld 项", conflict.localCount))
                    Text(L10nFormat("云端 %lld 项", conflict.remoteCount))
                }
                .font(LumiTheme.font(size: 11.5, weight: .semibold))
                .foregroundStyle(LumiTheme.secondaryLabel)
                HStack(spacing: 8) {
                    Button(L10n("使用云端")) {
                        if store.state.settings.haptics { LumiFeedback.tap() }
                        Task { await cloud.resolveConflict(conflict, useCloud: true) }
                    }
                    .buttonStyle(LumiSecondaryButtonStyle())
                    .frame(maxWidth: .infinity)
                    Button(L10n("使用本机")) {
                        if store.state.settings.haptics { LumiFeedback.tap() }
                        Task { await cloud.resolveConflict(conflict, useCloud: false) }
                    }
                    .buttonStyle(LumiPrimaryButtonStyle())
                    .frame(maxWidth: .infinity)
                }
                if cloud.conflicts.count > 1 {
                    Text(L10nFormat("还有 %lld 个类别等着你决定。", cloud.conflicts.count - 1))
                        .font(LumiTheme.font(size: 11))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color.orange.opacity(0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.orange.opacity(0.26), lineWidth: 1)
            )
        }
    }

    private var categorySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n("同步这些内容"))
                .font(LumiTheme.font(size: 20, weight: .bold, design: .rounded))
            Text(L10n("选择想带到其他设备的记录；关掉的类别只留在本机。"))
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(Array(LumiCloudCategory.allCases.enumerated()), id: \.element) { index, category in
                    categoryRow(category)
                    if index < LumiCloudCategory.allCases.count - 1 {
                        Divider().overlay(LumiTheme.stroke).padding(.leading, 52)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(LumiTheme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 1)
            )
        }
    }

    private func categoryRow(_ category: LumiCloudCategory) -> some View {
        let enabled = cloud.currentProfile?.settings?.enabled[category.rawValue] ?? true
        let count = LumiCloudCodec.count(for: category, state: store.state, aiMessages: store.aiMessages)
        return HStack(alignment: .center, spacing: 11) {
            Image(systemName: category.symbol)
                .font(LumiTheme.font(size: 15, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
                .frame(width: 36, height: 36)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LumiTheme.accent.opacity(0.11))
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(category.title)
                    .font(LumiTheme.font(size: 14, weight: .semibold))
                Text(category.detail)
                    .font(LumiTheme.font(size: 11))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .lineLimit(2)
                Text(L10nFormat("%lld 项", count))
                    .font(LumiTheme.font(size: 10.5, weight: .medium))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
            Spacer(minLength: 4)
            Toggle("", isOn: Binding(
                get: { enabled },
                set: { next in
                    if store.state.settings.haptics { LumiFeedback.selection() }
                    Task { await cloud.setCategoryEnabled(category, next) }
                }
            ))
            .labelsHidden()
            .tint(LumiTheme.accent)
            .disabled(cloud.isUpdatingSettings || cloud.isClearing || cloud.isSyncing)
            .accessibilityLabel(category.title)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
    }

    private var privacyNote: some View {
        VStack(alignment: .leading, spacing: 9) {
            noteRow(L10n("关闭某个开关只会停止这一类的新同步，不会删除本机或云上已有的内容。同步设置会跟着账号走。"))
            noteRow(L10n("DeepSeek API Key、应用锁密码、照片和相册引用不会上传。AI 聊天只同步文字。"))
        }
        .padding(.horizontal, 2)
    }

    private func noteRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "info.circle")
                .font(LumiTheme.font(size: 11, weight: .semibold))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .padding(.top, 1)
            Text(text)
                .font(LumiTheme.font(size: 11.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footerActions: some View {
        VStack(spacing: 10) {
            Button {
                if store.state.settings.haptics { LumiFeedback.tap() }
                showClear = true
            } label: {
                Label(L10n("清除云端数据"), systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LumiSecondaryButtonStyle(fullWidth: true))
            .disabled(cloud.isClearing || cloud.isSyncing || cloud.isUpdatingSettings)
            .opacity(cloud.isClearing || cloud.isSyncing || cloud.isUpdatingSettings ? 0.55 : 1)
            Button {
                if store.state.settings.haptics { LumiFeedback.tap() }
                showDeleteAccount = true
            } label: {
                Label(L10n("注销账号"), systemImage: "person.crop.circle.badge.xmark")
                    .font(LumiTheme.font(size: 13, weight: .semibold))
                    .foregroundStyle(Color.red)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Capsule().fill(Color.red.opacity(0.07)))
                    .overlay(Capsule().strokeBorder(Color.red.opacity(0.18), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .disabled(cloud.isClearing || cloud.isSyncing || cloud.isUpdatingSettings)
            .opacity(cloud.isClearing || cloud.isSyncing || cloud.isUpdatingSettings ? 0.55 : 1)
            Button {
                if store.state.settings.haptics { LumiFeedback.tap() }
                showLogout = true
            } label: {
                Text(L10n("退出登录"))
                    .font(LumiTheme.font(size: 13, weight: .semibold))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
            .disabled(cloud.isClearing || cloud.isSyncing)
        }
    }
}

// MARK: - Clear cloud copies

private struct LumiCloudClearView: View {
    @EnvironmentObject private var cloud: LumiCloudManager
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss
    @State private var revisions: [String: Int] = [:]
    @State private var selected = Set<LumiCloudCategory>()
    @State private var loading = true
    @State private var loadError: String?
    @State private var confirm = false
    @State private var busy = false

    private var available: [LumiCloudCategory] {
        LumiCloudCategory.allCases.filter { (revisions[$0.rawValue] ?? 0) > 0 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(L10n("只删云端，不动这台设备。"))
                    .font(LumiTheme.font(size: 22, weight: .bold, design: .rounded))
                Text(L10n("选择要从云端删除的类别。本机记录不会删除；清除后对应类别的同步会自动关闭，之后可以再次打开开关重新上传。"))
                    .font(LumiTheme.font(size: 13))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
                if loading {
                    ProgressView(L10n("正在查看云端副本…"))
                        .frame(maxWidth: .infinity, minHeight: 100)
                } else if let loadError {
                    LumiCloudBanner(text: loadError, isError: true)
                } else if available.isEmpty {
                    Text(L10n("云端还没有可以清除的数据。"))
                        .font(LumiTheme.font(size: 13))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .padding(.vertical, 24)
                } else {
                    selectionList
                }
                if let error = cloud.errorMessage, !error.isEmpty {
                    LumiCloudBanner(text: error, isError: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 104)
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle(L10n("清除云端数据"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L10n("关闭")) {
                    if store.state.settings.haptics { LumiFeedback.tap() }
                    dismiss()
                }
                    .disabled(busy)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !available.isEmpty {
                VStack(spacing: 8) {
                    Button {
                        if store.state.settings.haptics { LumiFeedback.tap() }
                        confirm = true
                    } label: {
                        HStack(spacing: 7) {
                            if busy { ProgressView().tint(.white) }
                            Text(selected.isEmpty ? L10n("选择要清除的类别") : L10nFormat("清除所选的 %lld 类", selected.count))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true, destructive: true))
                    .disabled(selected.isEmpty || busy)
                    .opacity(selected.isEmpty || busy ? 0.5 : 1)
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .background(.ultraThinMaterial)
            }
        }
        .task { await load() }
        .confirmationDialog(L10n("确认清除这些云端数据？"), isPresented: $confirm, titleVisibility: .visible) {
            Button(L10n("确认清除"), role: .destructive) {
                if store.state.settings.haptics { LumiFeedback.tap() }
                Task { await clear() }
            }
            Button(L10n("再想想"), role: .cancel) {}
        } message: {
            Text(L10n("本机记录会完整保留。其他设备之后也不会再自动上传这些类别的数据；如果以后想重新上传，可以在拾光云里再次打开开关。"))
        }
    }

    private var selectionList: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L10nFormat("已选 %lld 项", selected.count))
                    .font(LumiTheme.font(size: 12, weight: .semibold))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                Spacer()
                Button(selected.count == available.count ? L10n("取消全选") : L10n("全选")) {
                    if store.state.settings.haptics { LumiFeedback.selection() }
                    if selected.count == available.count { selected.removeAll() }
                    else { selected = Set(available) }
                }
                .font(LumiTheme.font(size: 12, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
                .frame(minHeight: 44)
            }
            ForEach(Array(available.enumerated()), id: \.element) { index, category in
                Button {
                    if store.state.settings.haptics { LumiFeedback.selection() }
                    if selected.contains(category) { selected.remove(category) }
                    else { selected.insert(category) }
                } label: {
                    HStack(spacing: 11) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(category.title)
                                .font(LumiTheme.font(size: 14, weight: .semibold))
                            Text(L10n("云端副本"))
                                .font(LumiTheme.font(size: 11))
                                .foregroundStyle(LumiTheme.secondaryLabel)
                        }
                        Spacer()
                        Image(systemName: selected.contains(category) ? "checkmark.circle.fill" : "circle")
                            .font(LumiTheme.font(size: 22, weight: .medium))
                            .foregroundStyle(selected.contains(category) ? LumiTheme.accent : LumiTheme.secondaryLabel)
                    }
                    .frame(minHeight: 58)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected.contains(category) ? .isSelected : [])
                if index < available.count - 1 { Divider().overlay(LumiTheme.stroke) }
            }
        }
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(LumiTheme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 1)
        )
    }

    private func load() async {
        loading = true
        loadError = nil
        do {
            revisions = try await cloud.loadRemoteRevisions()
        } catch {
            loadError = cloud.message(for: error)
        }
        loading = false
    }

    private func clear() async {
        guard !selected.isEmpty, !busy else { return }
        busy = true
        defer { busy = false }
        if await cloud.clearCloudData(selected) { dismiss() }
    }
}

// MARK: - Version & updates

struct LumiUpdateView: View {
    @EnvironmentObject private var cloud: LumiCloudManager
    @EnvironmentObject private var store: LumiStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                heroCard
                if cloud.updateChecking && cloud.updateInfo == nil {
                    checkingCard
                } else if let error = cloud.updateError, !error.isEmpty {
                    LumiCloudBanner(text: error, isError: true)
                    retryButton
                } else if let info = cloud.updateInfo, info.build > currentBuild {
                    updateCard(info)
                } else {
                    latestCard
                    retryButton
                }
                Text(L10n("新版本会出现在这里，确认后再安装。"))
                    .font(LumiTheme.font(size: 11.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .padding(.horizontal, 2)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .padding(.bottom, 36)
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle(L10n("版本与更新"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if cloud.updateCheckedAt == nil { await cloud.checkForUpdates() }
        }
    }

    private var currentBuild: Int { cloud.updateBuildNumber }
    private var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "4.5"
    }

    private var heroCard: some View {
        HStack(spacing: 13) {
            BrandTile(size: 50)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n("拾光 Lumi"))
                    .font(LumiTheme.font(size: 18, weight: .bold, design: .rounded))
                Text(L10nFormat("当前版本 v%@ · build %lld", currentVersion, currentBuild))
                    .font(LumiTheme.font(size: 11.5, weight: .medium))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
            Spacer()
        }
        .lumiCard(corner: 24, padding: 16)
    }

    private var checkingCard: some View {
        HStack(spacing: 11) {
            ProgressView()
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n("正在检查更新…"))
                    .font(LumiTheme.font(size: 14, weight: .semibold))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lumiCard(corner: 20, padding: 16)
    }

    private var latestCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(LumiTheme.accentForeground)
                Text(L10n("已经是最新版本"))
                    .font(LumiTheme.font(size: 16, weight: .bold, design: .rounded))
            }
            Text(cloud.updateCheckedAt.map { L10nFormat("上次检查：%@", $0.formatted(date: .omitted, time: .shortened)) } ?? L10n("刚从服务器确认过版本。"))
                .font(LumiTheme.font(size: 12))
                .foregroundStyle(LumiTheme.secondaryLabel)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lumiCard(corner: 22, padding: 17)
    }

    private var retryButton: some View {
        Button {
            if store.state.settings.haptics { LumiFeedback.tap() }
            Task { await cloud.checkForUpdates() }
        } label: {
            Label(L10n("再检查一次"), systemImage: "arrow.clockwise")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(LumiSecondaryButtonStyle(fullWidth: true))
        .disabled(cloud.updateChecking)
        .opacity(cloud.updateChecking ? 0.55 : 1)
    }

    private func updateCard(_ info: LumiCloudRelease) -> some View {
        let language = LumiLocalization.current.rawValue
        let notes = info.notes?[language] ?? info.notes?["zh-Hans"] ?? info.notes?["zh-Hant"] ?? info.notes?["en"] ?? ""
        let size = info.download.sizeBytes.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? ""
        let date = String((info.publishedAt ?? "").prefix(10))
        return VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                Text(L10n("发现新版本"))
            }
            .font(LumiTheme.font(size: 11.5, weight: .bold))
            .foregroundStyle(LumiTheme.accentForeground)
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(info.version)
                    .font(LumiTheme.font(size: 31, weight: .bold, design: .rounded))
                Text("build \(info.build)")
                    .font(LumiTheme.font(size: 12, weight: .medium))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
            if !notes.isEmpty {
                Text(notes)
                    .font(LumiTheme.font(size: 13.5))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text([size, date].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(LumiTheme.font(size: 11.5, weight: .medium))
                .foregroundStyle(LumiTheme.secondaryLabel)
            Button {
                if store.state.settings.haptics { LumiFeedback.tap() }
                if let url = URL(string: info.download.url) { UIApplication.shared.open(url) }
            } label: {
                Label(L10n("获取更新"), systemImage: "arrow.down.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))
            Text(L10n("会打开浏览器下载 IPA。iOS 未签名安装包不能由 App 直接安装；下载后请用你的签名工具安装。"))
                .font(LumiTheme.font(size: 11.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(17)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LumiTheme.accent.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(LumiTheme.accent.opacity(0.25), lineWidth: 1)
        )
    }
}
