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

    static var isEnabled: Bool { load() != nil }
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

    @discardableResult
    static func save(_ raw: String, kind: LumiPasscodeKind) -> Bool {
        if validate(raw, kind: kind) != nil { return false }
        let salt = UUID().uuidString
        let digest = digest(raw, salt: salt)
        let record = Record(salt: salt, hash: digest, kind: kind.rawValue)
        guard let data = try? JSONEncoder().encode(record) else { return false }
        deleteItem()
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword as String,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String,
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func verify(_ raw: String) -> Bool {
        guard let record = load(), let data = digest(raw, salt: record.salt).data(using: .utf8),
              let expected = record.hash.data(using: .utf8) else { return false }
        // Constant-time comparison avoids leaking the digest timing.
        guard data.count == expected.count else { return false }
        var difference: UInt8 = 0
        for (left, right) in zip(data, expected) { difference |= left ^ right }
        return difference == 0
    }

    @discardableResult
    static func clear() -> Bool {
        let status = deleteItem()
        return status == errSecSuccess || status == errSecItemNotFound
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
    @FocusState private var customFocused: Bool

    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "delete.left"]

    var body: some View {
        ZStack {
            LumiTheme.background.ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer(minLength: 16)
                BrandTile(size: 68)
                Text("拾光已锁定")
                    .font(LumiTheme.font(size: 25, weight: .bold, design: .rounded))
                Text(store.passcodeKind.hint)
                    .font(LumiTheme.font(size: 13, weight: .medium))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                if store.faceIDEnabled && LumiBiometric.isAvailable {
                    Button {
                        attemptFaceID()
                    } label: {
                        Label(L10nFormat("使用%@解锁", LumiBiometric.label), systemImage: LumiBiometric.icon)
                            .font(LumiTheme.font(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(LumiTheme.accent)
                            .padding(.horizontal, 18)
                            .frame(minHeight: 44)
                            .background(Capsule().fill(LumiTheme.accent.opacity(0.12)))
                            .overlay(Capsule().strokeBorder(LumiTheme.accent.opacity(0.26), lineWidth: 0.8))
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.95))
                    .padding(.top, 2)
                }
                if store.passcodeKind == .sixDigits {
                    dots
                        .padding(.top, 8)
                    keypad
                        .padding(.top, 8)
                } else {
                    SecureField("输入密码", text: $input)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($customFocused)
                        .submitLabel(.done)
                        .onSubmit { attempt() }
                        .font(LumiTheme.font(size: 17, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .frame(height: 52)
                        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(LumiTheme.card))
                        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 1))
                        .padding(.horizontal, 34)
                        .padding(.top, 12)
                    Button("解锁拾光") { attempt() }
                        .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))
                        .padding(.horizontal, 34)
                        .disabled(input.isEmpty)
                }
                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(LumiTheme.font(size: 12, weight: .semibold))
                        .foregroundStyle(Color.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                        .transition(.opacity)
                }
                Text("密码只保存在这台设备上，不会上传，也不会写进备份。")
                    .font(LumiTheme.font(size: 10.5))
                    .foregroundStyle(LumiTheme.tertiaryLabel)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
                Spacer(minLength: 20)
            }
            .offset(x: shakes)
        }
        .interactiveDismissDisabled(true)
        .onAppear {
            if store.faceIDEnabled && LumiBiometric.isAvailable && !didTryFaceID {
                didTryFaceID = true
                attemptFaceID()
            }
            if store.passcodeKind == .custom { customFocused = true }
        }
    }

    private var dots: some View {
        HStack(spacing: 14) {
            ForEach(0..<6, id: \.self) { index in
                Circle()
                    .fill(index < input.count ? LumiTheme.accent : LumiTheme.raised)
                    .frame(width: 12, height: 12)
                    .overlay(Circle().strokeBorder(index < input.count ? LumiTheme.accent : LumiTheme.strokeStrong, lineWidth: 1))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10nFormat("已输入 %lld 位，共 6 位", input.count))
    }

    private var keypad: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(72), spacing: 18), count: 3), spacing: 13) {
            ForEach(keys, id: \.self) { key in
                if key.isEmpty {
                    Color.clear.frame(width: 72, height: 58)
                } else {
                    Button {
                        press(key)
                    } label: {
                        Group {
                            if key == "delete.left" {
                                Image(systemName: key)
                                    .font(LumiTheme.font(size: 18, weight: .semibold))
                            } else {
                                Text(key)
                                    .font(LumiTheme.font(size: 26, weight: .semibold, design: .rounded))
                            }
                        }
                        .foregroundStyle(.primary)
                        .frame(width: 72, height: 58)
                        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(LumiTheme.card))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.92))
                    .accessibilityLabel(key == "delete.left" ? "删除一位" : key)
                }
            }
        }
    }

    private func press(_ key: String) {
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
        errorMessage = L10n("密码不对，再试一次。")
        input = ""
        if store.state.settings.haptics { LumiFeedback.warning(enabled: true) }
        withAnimation(.easeInOut(duration: 0.08).repeatCount(3, autoreverses: true)) { shakes = 8 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { shakes = 0 }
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
                        .foregroundStyle(isError ? Color.red : LumiTheme.accent)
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
