import CryptoKit
import LocalAuthentication
import Security
import SwiftUI

enum LumiBiometric {
    static var info: (available: Bool, label: String, icon: String) {
        let context = LAContext()
        var error: NSError?
        let canUse = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        switch context.biometryType {
        case .faceID:
            return (canUse, L10n("面容 ID"), "faceid")
        case .touchID:
            return (canUse, L10n("触控 ID"), "touchid")
        case .opticID:
            return (canUse, L10n("光学 ID"), "opticid")
        default:
            return (false, L10n("面容 ID"), "faceid")
        }
    }

    static var isAvailable: Bool { info.available }
    static var label: String { info.label }
    static var icon: String { info.icon }

    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else { return false }
        return await withCheckedContinuation { continuation in
            context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { success, _ in
                continuation.resume(returning: success)
            }
        }
    }
}

enum LumiPasscodeKind: String, CaseIterable, Identifiable {
    case sixDigits
    case custom

    var id: String { rawValue }
    var title: String { L10n(self == .sixDigits ? "6 位数字密码" : "自定义密码") }
    var shortTitle: String { L10n(self == .sixDigits ? "6 位密码" : "自定义密码") }
    var hint: String {
        L10n(self == .sixDigits ? "输入 6 位数字" : "输入自定义密码")
    }
}

/// Passcodes never enter AppState or backups. A random salt and SHA-256
/// digest live in this device's Keychain; the raw passcode is never stored.
enum LumiPasscodeStore {
    private struct Record: Codable {
        var salt: String
        var hash: String
        var kind: String
    }

    private static let service = "com.lumi.moments.passcode"
    private static let account = "primary"
    private static let configuredFlagKey = "LumiPasscodeConfiguredV1"
    private static let failureCountKey = "LumiPasscodeFailuresV1"
    private static let lockoutUntilKey = "LumiPasscodeLockoutUntilV1"

    static var isEnabled: Bool {
        // The Keychain record is authoritative. A stale UserDefaults flag
        // alone (for example after a device transfer) must never lock the app
        // with a password that no longer exists.
        let hasRecord = load() != nil
        if UserDefaults.standard.bool(forKey: configuredFlagKey) != hasRecord {
            UserDefaults.standard.set(hasRecord, forKey: configuredFlagKey)
        }
        return hasRecord
    }

    static var lockoutRemaining: TimeInterval {
        let until = Date(timeIntervalSinceReferenceDate: UserDefaults.standard.double(forKey: lockoutUntilKey))
        return max(0, until.timeIntervalSinceNow)
    }
    static var kind: LumiPasscodeKind {
        LumiPasscodeKind(rawValue: load()?.kind ?? "") ?? .sixDigits
    }

    static func validate(_ raw: String, kind: LumiPasscodeKind) -> String? {
        if kind == .sixDigits {
            guard raw.count == 6, raw.allSatisfy({ $0.isASCII && $0.isNumber }) else {
                return L10n("6 位密码只能包含 6 个数字。")
            }
            return nil
        }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count >= 4, value.count <= 12 else {
            return L10n("自定义密码需要 4–12 个字符。")
        }
        guard !value.contains(where: { $0.isWhitespace }) else {
            return L10n("自定义密码不能包含空格。")
        }
        return nil
    }

    private static func normalize(_ raw: String, kind: LumiPasscodeKind) -> String {
        kind == .sixDigits ? raw : raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @discardableResult
    static func save(_ raw: String, kind: LumiPasscodeKind) -> Bool {
        if validate(raw, kind: kind) != nil { return false }
        let salt = UUID().uuidString
        let digest = digest(normalize(raw, kind: kind), salt: salt)
        let record = Record(salt: salt, hash: digest, kind: kind.rawValue)
        guard let data = try? JSONEncoder().encode(record) else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword as String,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let changes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String,
        ]
        // Update in place first. The old record remains intact if either
        // SecItemUpdate or the Add fallback fails; never delete protection
        // before knowing the new record is safely stored.
        let updated = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        if updated == errSecSuccess {
            UserDefaults.standard.set(true, forKey: configuredFlagKey)
            return true
        }
        guard updated == errSecItemNotFound else { return false }
        var add = query
        add.merge(changes) { _, new in new }
        let added = SecItemAdd(add as CFDictionary, nil)
        if added == errSecSuccess {
            UserDefaults.standard.set(true, forKey: configuredFlagKey)
            return true
        }
        return false
    }

    static func verify(_ raw: String) -> Bool {
        if lockoutRemaining > 0 { return false }
        guard let record = load(), let expected = record.hash.data(using: .utf8) else { return false }
        let kind = LumiPasscodeKind(rawValue: record.kind) ?? .sixDigits
        // Prefer the normalised value. Comparing the raw value too keeps
        // legacy records created before whitespace normalisation unlockable.
        var candidates: [String] = [normalize(raw, kind: kind)]
        if raw != candidates[0] { candidates.append(raw) }
        for candidate in candidates {
            guard let data = digest(candidate, salt: record.salt).data(using: .utf8),
                  data.count == expected.count else { continue }
            // Constant-time comparison avoids leaking the digest timing.
            var difference: UInt8 = 0
            for (left, right) in zip(data, expected) { difference |= left ^ right }
            if difference == 0 {
                UserDefaults.standard.set(0, forKey: failureCountKey)
                UserDefaults.standard.removeObject(forKey: lockoutUntilKey)
                return true
            }
        }
        // Throttle repeated guesses after five misses. The delay grows
        // exponentially to five minutes so a six-digit code is not practical
        // to enumerate by rapid repeated taps.
        let failures = UserDefaults.standard.integer(forKey: failureCountKey) + 1
        UserDefaults.standard.set(failures, forKey: failureCountKey)
        if failures >= 5 {
            let delay = min(300, 30 * (1 << min(failures - 5, 4)))
            UserDefaults.standard.set(Date().addingTimeInterval(TimeInterval(delay)).timeIntervalSinceReferenceDate, forKey: lockoutUntilKey)
        }
        return false
    }

    @discardableResult
    static func clear() -> Bool {
        let status = deleteItem()
        let cleared = status == errSecSuccess || status == errSecItemNotFound
        if cleared {
            UserDefaults.standard.set(false, forKey: configuredFlagKey)
            UserDefaults.standard.removeObject(forKey: failureCountKey)
            UserDefaults.standard.removeObject(forKey: lockoutUntilKey)
        }
        return cleared
    }

    private static func load() -> Record? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword as String,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data)
    }

    private static func deleteItem() -> OSStatus {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword as String,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        return SecItemDelete(query as CFDictionary)
    }

    private static func digest(_ raw: String, salt: String) -> String {
        let data = Data((salt + "|" + raw).utf8)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

struct PasscodeLockView: View {
    @EnvironmentObject private var store: LumiStore
    @State private var input = ""
    @State private var errorMessage = ""
    @State private var shakes: CGFloat = 0
    @State private var didTryFaceID = false
    @State private var showForgotReset = false
    @FocusState private var customFocused: Bool

    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "delete.left"]

    var body: some View {
        ZStack {
            LumiBackground()
            VStack(spacing: 0) {
                Spacer(minLength: 12)
                lockEmblem
                Text("拾光已锁定")
                    .font(LumiTheme.font(size: 26, weight: .bold, design: .rounded))
                    .tracking(-0.3)
                    .padding(.top, 16)
                Text(store.passcodeKind == .sixDigits
                     ? L10n("输入 6 位密码，回到你的拾光。")
                     : L10n("输入密码，回到你的拾光。"))
                    .font(LumiTheme.font(size: 13, weight: .medium))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .padding(.top, 6)

                if store.passcodeKind == .sixDigits {
                    dots
                        .padding(.top, 20)
                        .offset(x: shakes)
                    errorSlot
                    keypad
                        .padding(.top, 8)
                    if store.faceIDEnabled && LumiBiometric.isAvailable {
                        faceIDButton
                            .padding(.top, 12)
                    }
                } else {
                    customField
                        .padding(.top, 20)
                    errorSlot
                    Button("解锁拾光") { attempt() }
                        .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))
                        .padding(.horizontal, 34)
                        .disabled(input.isEmpty)
                        .opacity(input.isEmpty ? 0.6 : 1)
                    if store.faceIDEnabled && LumiBiometric.isAvailable {
                        faceIDButton
                            .padding(.top, 12)
                    }
                }
                Button("忘记密码？") {
                    showForgotReset = true
                }
                .font(LumiTheme.font(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(LumiTheme.accentForeground)
                .frame(minHeight: 44)
                .padding(.top, 2)
                .accessibilityHint("重置整个应用以重新进入")
                Spacer(minLength: 12)
                Label("只属于这台 iPhone", systemImage: "lock.shield.fill")
                    .font(LumiTheme.font(size: 10.5, weight: .medium))
                    .foregroundStyle(LumiTheme.tertiaryLabel)
                    .padding(.bottom, 10)
            }
            .padding(.horizontal, 24)
        }
        .interactiveDismissDisabled(true)
        .onAppear {
            if store.faceIDEnabled && LumiBiometric.isAvailable && !didTryFaceID {
                didTryFaceID = true
                attemptFaceID()
            }
            if store.passcodeKind == .custom { customFocused = true }
        }
        .confirmationDialog("忘记密码？", isPresented: $showForgotReset, titleVisibility: .visible) {
            Button("重置整个应用", role: .destructive) {
                _ = store.resetForForgottenPasscode()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("无法找回锁屏密码。重置会清除这台 iPhone 上的所有日子、待办、专注记录、照片备注、聊天记录、API Key、锁屏密码和面容 ID，然后回到初始的拾光，无法撤销。")
        }
    }

    private var lockEmblem: some View {
        ZStack {
            Circle()
                .fill(LumiTheme.card.opacity(0.72))
                .frame(width: 106, height: 106)
                .overlay(Circle().strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                .shadow(color: LumiTheme.accent.opacity(0.14), radius: 20, y: 10)
            BrandTile(size: 64)
            Image(systemName: "lock.fill")
                .font(LumiTheme.font(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Circle().fill(LumiTheme.accentSolid))
                .overlay(Circle().strokeBorder(LumiTheme.background, lineWidth: 2.5))
                .offset(x: 39, y: 39)
        }
        .accessibilityHidden(true)
    }

    private var errorSlot: some View {
        Group {
            if !errorMessage.isEmpty {
                Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                    .font(LumiTheme.font(size: 12, weight: .semibold))
                    .foregroundStyle(Color.red)
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            } else {
                Text(" ")
                    .accessibilityHidden(true)
            }
        }
        .frame(height: 24)
        .padding(.top, 4)
    }

    private var faceIDButton: some View {
        Button {
            attemptFaceID()
        } label: {
            Label(L10nFormat("使用%@解锁", LumiBiometric.label), systemImage: LumiBiometric.icon)
                .font(LumiTheme.font(size: 13.5, weight: .semibold, design: .rounded))
                .foregroundStyle(LumiTheme.accentForeground)
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .background(Capsule().fill(LumiTheme.accent.opacity(0.10)))
                .overlay(Capsule().strokeBorder(LumiTheme.accent.opacity(0.24), lineWidth: 0.8))
        }
        .buttonStyle(LumiPressStyle(scale: 0.95))
    }

    private var customField: some View {
        HStack(spacing: 9) {
            Image(systemName: "lock.fill")
                .font(LumiTheme.font(size: 13, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
            SecureField("输入密码", text: $input)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($customFocused)
                .submitLabel(.done)
                .onSubmit { attempt() }
                .font(LumiTheme.font(size: 17, weight: .semibold))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 16)
        .frame(height: 54)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LumiTheme.card))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(LumiTheme.strokeStrong, lineWidth: 1))
        .padding(.horizontal, 10)
    }

    private var dots: some View {
        HStack(spacing: 17) {
            ForEach(0..<6, id: \.self) { index in
                Circle()
                    .fill(index < input.count ? LumiTheme.accentSolid : LumiTheme.raised)
                    .frame(width: 14, height: 14)
                    .overlay(Circle().strokeBorder(index < input.count ? Color.clear : LumiTheme.strokeStrong, lineWidth: 1))
                    .scaleEffect(index < input.count ? 1.0 : 0.9)
                    .animation(.snappy(duration: 0.16, extraBounce: 0.08), value: input.count)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10nFormat("已输入 %lld 位，共 6 位", input.count))
    }

    private var keypad: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(76), spacing: 20), count: 3), spacing: 12) {
            ForEach(keys, id: \.self) { key in
                if key.isEmpty {
                    Color.clear.frame(width: 76, height: 66)
                } else {
                    Button {
                        press(key)
                    } label: {
                        Group {
                            if key == "delete.left" {
                                Image(systemName: key)
                                    .font(LumiTheme.font(size: 19, weight: .semibold))
                            } else {
                                Text(key)
                                    .font(LumiTheme.font(size: 27, weight: .medium, design: .rounded))
                            }
                        }
                        .foregroundStyle(.primary)
                        .frame(width: 76, height: 66)
                        .background(Circle().fill(LumiTheme.card.opacity(0.88)))
                        .overlay(Circle().strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                        .shadow(color: Color.black.opacity(0.045), radius: 8, y: 4)
                        .contentShape(Circle())
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.9))
                    .accessibilityLabel(key == "delete.left" ? "删除一位" : key)
                    .accessibilityHint(key == "delete.left" ? "删除刚输入的一位" : "输入数字 \(key)")
                }
            }
        }
    }

    private func press(_ key: String) {
        if store.state.settings.haptics { LumiFeedback.tap() }
        if key == "delete.left" {
            if !input.isEmpty { input.removeLast() }
            errorMessage = ""
            return
        }
        guard input.count < 6 else { return }
        input.append(key)
        errorMessage = ""
        if input.count == 6 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { attempt() }
        }
    }

    private func attempt() {
        if store.verifyPasscode(input) {
            input = ""
            errorMessage = ""
            return
        }
        let wait = Int(ceil(LumiPasscodeStore.lockoutRemaining))
        errorMessage = wait > 0
            ? L10nFormat("尝试次数较多，请 %lld 秒后再试。", wait)
            : L10n("密码不对，再试一次。")
        input = ""
        if store.state.settings.haptics { LumiFeedback.warning(enabled: true) }
        withAnimation(.easeInOut(duration: 0.07).repeatCount(3, autoreverses: true)) { shakes = 7 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) { shakes = 0 }
    }

    private func attemptFaceID() {
        Task { _ = await store.unlockWithFaceID() }
    }
}

struct PasscodeSettingsView: View {
    @EnvironmentObject private var store: LumiStore
    @State private var kind: LumiPasscodeKind = LumiPasscodeStore.kind
    @State private var current = ""
    @State private var first = ""
    @State private var second = ""
    @State private var message = ""
    @State private var isError = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: store.passcodeEnabled ? "lock.fill" : "lock.open.fill")
                        .font(LumiTheme.font(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LumiTheme.accentSolid))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n(store.passcodeEnabled ? "锁屏密码已开启" : "锁屏密码未开启"))
                            .font(LumiTheme.font(size: 19, weight: .bold, design: .rounded))
                        Text(store.passcodeEnabled ? L10nFormat("当前：%@", store.passcodeKind.title) : L10n("开启后，回到拾光需要先解锁。"))
                            .font(LumiTheme.font(size: 12))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lumiCard(corner: 22, padding: 0)

                faceIDCard

                if store.passcodeEnabled {
                    field(title: "当前密码", text: $current, placeholder: "先验证当前密码")
                }
                VStack(alignment: .leading, spacing: 9) {
                    Text(L10n(store.passcodeEnabled ? "新的密码类型" : "选择密码类型"))
                        .font(LumiTheme.font(size: 12, weight: .semibold))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                    Picker("密码类型", selection: $kind) {
                        ForEach(LumiPasscodeKind.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                field(
                    title: store.passcodeEnabled ? "新密码" : "设置密码",
                    text: $first,
                    placeholder: kind == .sixDigits ? "6 位数字" : "4–12 个字符"
                )
                field(title: "再输入一次", text: $second, placeholder: "确认密码")

                if !message.isEmpty {
                    Label(message, systemImage: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .font(LumiTheme.font(size: 12, weight: .medium))
                        .foregroundStyle(isError ? Color.red : LumiTheme.accentForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button(L10n(store.passcodeEnabled ? "保存新密码" : "开启锁屏密码")) {
                    saveOrEnable()
                }
                .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))

                if store.passcodeEnabled {
                    Button(role: .destructive) {
                        disable()
                    } label: {
                        Label("关闭锁屏密码", systemImage: "lock.slash.fill")
                            .font(LumiTheme.font(size: 14, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.red.opacity(0.09)))
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.985))
                }

                Text("拾光使用 Keychain 保存加盐摘要，不保存密码原文。密码不会出现在备份里。锁屏密码用于保护本机应用，不会改变系统锁屏或加密 iCloud 备份。")
                    .font(LumiTheme.font(size: 11))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle("锁屏密码")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: kind) { _, _ in message = "" }
    }

    private func field(title: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(LumiTheme.font(size: 12, weight: .semibold))
                .foregroundStyle(LumiTheme.secondaryLabel)
            SecureField(placeholder, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(LumiTheme.font(size: 15, weight: .medium))
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(LumiTheme.card))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
        }
    }

    private var faceIDCard: some View {
        let biometric = LumiBiometric.info
        return VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(
                get: { store.faceIDEnabled },
                set: { store.setFaceIDEnabled($0) }
            )) {
                HStack(spacing: 11) {
                    Image(systemName: biometric.icon)
                        .font(LumiTheme.font(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(LumiTheme.accentSolid))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10nFormat("使用%@解锁", biometric.label))
                            .font(LumiTheme.font(size: 15, weight: .bold, design: .rounded))
                        Text(store.faceIDEnabled ? "已开启 · 上锁后可直接刷脸，也可输入密码。" : "开启后，上锁页面可直接使用生物识别解锁。")
                            .font(LumiTheme.font(size: 11.5))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .tint(LumiTheme.accent)
            .disabled(!store.passcodeEnabled || !biometric.available)
            .opacity(store.passcodeEnabled && biometric.available ? 1 : 0.55)

            if !biometric.available {
                Text("此设备尚未设置面容 ID，请先在系统设置里录入。")
                    .font(LumiTheme.font(size: 11))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !store.passcodeEnabled {
                Text("先开启锁屏密码，才能使用面容 ID。")
                    .font(LumiTheme.font(size: 11))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            } else {
                Text("面容 ID 只用于本机解锁验证，不会上传，也不会写进备份。")
                    .font(LumiTheme.font(size: 11))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .lumiCard(corner: 20, padding: 0)
    }

    private func saveOrEnable() {
        let needsCurrent = store.passcodeEnabled
        if needsCurrent, !store.verifyStoredPasscode(current) {
            isError = true
            message = L10n("当前密码不正确。")
            return
        }
        if let validation = LumiPasscodeStore.validate(first, kind: kind) {
            isError = true
            message = validation
            return
        }
        guard first == second else {
            isError = true
            message = L10n("两次输入的密码不一样。")
            return
        }
        let saved: Bool
        if needsCurrent {
            saved = store.changePasscode(new: first, kind: kind)
        } else {
            saved = store.enablePasscode(first, kind: kind)
        }
        if saved {
            isError = false
            message = L10n(needsCurrent ? "锁屏密码已更新。" : "锁屏密码已开启，下次回到拾光时需要解锁。")
            current = ""
            first = ""
            second = ""
        } else {
            isError = true
            message = L10n("没能把密码保存到本机钥匙串，请再试一次。")
        }
    }

    private func disable() {
        if store.disablePasscode(current: current) {
            isError = false
            message = L10n("锁屏密码已关闭。")
            current = ""
            first = ""
            second = ""
        } else {
            isError = true
            message = L10n("先输入正确的当前密码，才能关闭锁屏密码。")
        }
    }
}
