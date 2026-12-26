import Foundation
import Combine
import Network
import Security

// MARK: - Wire / stored values

struct LumiCloudUser: Codable, Equatable, Sendable {
    let id: String
    let email: String
    let name: String?
}

struct LumiCloudSession: Codable, Equatable, Sendable {
    let user: LumiCloudUser
    let accessToken: String
    let refreshToken: String
    let accessExpiresAt: Date
    let refreshExpiresAt: Date
}

struct LumiCloudCategoryMeta: Codable, Equatable {
    var revision: Int = 0
    var updatedAt: String? = nil
    var bytes: Int? = nil
    var hash: String? = nil
}

struct LumiCloudSettingsMeta: Codable, Equatable {
    var revision: Int = 0
    var updatedAt: String? = nil
    var enabled: [String: Bool] = [:]
}

struct LumiCloudProfile: Codable, Equatable {
    var categories: [String: LumiCloudCategoryMeta] = [:]
    var settings: LumiCloudSettingsMeta? = nil
    var confirmed: Bool = false
    var lastSyncAt: Date? = nil
}

struct LumiCloudServerDocument {
    let category: String
    let revision: Int
    let updatedAt: String?
    let data: Any
}

struct LumiCloudConflict: Identifiable {
    let id = UUID()
    let category: LumiCloudCategory
    let server: LumiCloudServerDocument
    let localCount: Int
    let remoteCount: Int
}

struct LumiCloudCodeResult: Decodable {
    let ok: Bool?
    let expiresIn: Int?
    let resendAfter: Int?
}

private struct LumiCloudAuthPayload: Decodable, Sendable {
    let user: LumiCloudUser
    let accessToken: String
    let refreshToken: String
    let accessExpiresIn: Int
    let refreshExpiresIn: Int
    let deletionCancelled: Bool?
}

struct LumiCloudReleaseDownload: Decodable {
    let url: String
    let sizeBytes: Int?
    let sha256: String?
}

struct LumiCloudRelease: Decodable {
    let schemaVersion: Int?
    let platform: String
    let channel: String?
    let version: String
    let build: Int
    let publishedAt: String?
    let notes: [String: String]?
    let download: LumiCloudReleaseDownload
    let mandatory: Bool?
}

struct LumiCloudDeletion: Decodable, Equatable, Sendable {
    let requestedAt: String?
    let requestedBy: String?
    let adminId: String?
    let reason: String?
    let userRecoverUntil: String?
    let purgeAt: String?
}

struct LumiCloudDeletionResult: Decodable {
    let status: String
    let deletion: LumiCloudDeletion?
}

struct LumiSupportMessage: Identifiable, Decodable, Equatable, Sendable {
    let id: String
    let from: String
    let text: String
    let createdAt: String

    var isFromUser: Bool { from == "user" }
}

struct LumiSupportThreadPage: Decodable {
    let messages: [LumiSupportMessage]
    let hasMore: Bool
    let unreadForUser: Int
    let lastReadAt: String?
    let updatedAt: String?
}

struct LumiSupportSendResult: Decodable {
    let message: LumiSupportMessage
    let unreadForUser: Int?
    let unreadForAdmin: Int?
}

struct LumiNotificationPayload: Decodable, Equatable, Sendable {
    let messageId: String?
    let userId: String?
}

struct LumiNotification: Identifiable, Decodable, Equatable, Sendable {
    let id: String
    let kind: String
    let title: String
    let body: String
    let createdAt: String
    var readAt: String?
    let payload: LumiNotificationPayload?

    var isUnread: Bool { readAt == nil || readAt?.isEmpty == true }
}

struct LumiNotificationList: Decodable {
    let unreadCount: Int
    let items: [LumiNotification]
}

enum LumiCloudWireDate {
    static func date(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let value = fractional.date(from: raw) { return value }
        return ISO8601DateFormatter().date(from: raw)
    }
}

// MARK: - Errors

struct LumiCloudRequestError: Error {
    let status: Int
    let code: String
    let message: String
    let retryAfter: Int?
    let body: Data?
}

private func cloudInt(_ value: Any?) -> Int? {
    guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
    return number.intValue
}

private func cloudText(_ value: Any?) -> String? { value as? String }

private func invalidCloudResponse(_ data: Data) -> LumiCloudRequestError {
    LumiCloudRequestError(status: 0, code: "invalid_response", message: "", retryAfter: nil, body: data)
}

// MARK: - API client

final class LumiCloudClient: @unchecked Sendable {
    private let base = URL(string: "https://lumi.dyd20100909.online")!
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 35
        config.timeoutIntervalForResource = 60
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpCookieAcceptPolicy = .never
        session = URLSession(configuration: config)
    }

    /// Returns the raw body for 2xx responses; throws LumiCloudRequestError
    /// for every non-2xx answer. Eventual JSON shape stays at the call site.
    func request(_ path: String, method: String = "GET", json: Any? = nil,
                 token: String? = nil, ifMatch: String? = nil) async throws -> Data {
        guard let url = URL(string: base.absoluteString + path) else {
            throw LumiCloudRequestError(status: 0, code: "invalid_path", message: "", retryAfter: nil, body: nil)
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 35)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let ifMatch { request.setValue(ifMatch, forHTTPHeaderField: "If-Match") }
        if let json {
            guard JSONSerialization.isValidJSONObject(json), let body = try? JSONSerialization.data(withJSONObject: json) else {
                throw LumiCloudRequestError(status: 0, code: "invalid_body", message: "", retryAfter: nil, body: nil)
            }
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw LumiCloudRequestError(status: 0, code: "network_error", message: "", retryAfter: nil, body: nil)
        }
        guard let http = response as? HTTPURLResponse else {
            throw LumiCloudRequestError(status: 0, code: "network_error", message: "", retryAfter: nil, body: nil)
        }
        guard (200..<300).contains(http.statusCode) else {
            let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            let rawError = parsed["error"]
            var code = "http_\(http.statusCode)"
            var message = ""
            if let text = rawError as? String {
                code = text
            } else if let object = rawError as? [String: Any] {
                if let value = object["code"] as? String { code = value }
                if let value = object["message"] as? String { message = value }
            }
            if let value = parsed["message"] as? String, !value.isEmpty { message = value }
            var retryAfter = cloudInt(parsed["retryAfter"])
            if retryAfter == nil, let object = rawError as? [String: Any] { retryAfter = cloudInt(object["retryAfter"]) }
            if retryAfter == nil, let header = http.value(forHTTPHeaderField: "Retry-After") { retryAfter = Int(header) }
            throw LumiCloudRequestError(status: http.statusCode, code: code, message: message, retryAfter: retryAfter, body: data)
        }
        return data
    }
}

// MARK: - Keychain

enum LumiCloudKeychain {
    private static let service = "com.lumi.moments.cloud"
    private static let account = "session"

    static func load() -> LumiCloudSession? {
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
        return try? JSONDecoder().decode(LumiCloudSession.self, from: data)
    }

    static func save(_ session: LumiCloudSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword as String,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let changes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String,
        ]
        let status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add.merge(changes) { _, new in new }
            _ = SecItemAdd(add as CFDictionary, nil)
        }
    }

    static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword as String,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Manager

@MainActor
final class LumiCloudManager: ObservableObject {
    private static let profilesKey = "LumiCloudProfilesV1"
    private let client = LumiCloudClient()

    @Published private(set) var session: LumiCloudSession?
    @Published private(set) var profiles: [String: LumiCloudProfile] = [:]
    @Published private(set) var conflicts: [LumiCloudConflict] = []
    @Published private(set) var isSyncing = false
    @Published private(set) var isUpdatingSettings = false
    @Published private(set) var isClearing = false
    @Published private(set) var remoteRevisions: [String: Int] = [:]
    @Published var errorMessage: String?
    @Published var noticeMessage: String?
    @Published private(set) var updateInfo: LumiCloudRelease?
    @Published private(set) var updateChecking = false
    @Published private(set) var updateError: String?
    @Published private(set) var updateCheckedAt: Date?
    @Published private(set) var notifications: [LumiNotification] = []
    @Published private(set) var notificationUnreadCount = 0
    @Published private(set) var notificationsLoading = false
    @Published var notificationsError: String?
    /// True while the sign-in / registration / password-reset form is on
    /// screen. The app keeps this flow alive longer when the user switches
    /// away to read an email verification code.
    @Published var authFlowActive = false
    /// Set after DELETE /auth/account succeeds. LumiCloudView shows the
    /// recovery timeline before returning to the sign-in screen.
    @Published private(set) var deletionNotice: LumiCloudDeletion?

    private weak var store: LumiStore?
    private var started = false
    private var localSyncTask: Task<Void, Never>?
    private var syncAgain = false
    private var applyingRemote = false
    private var refreshTask: Task<LumiCloudSession, Error>?
    private let networkMonitor = NWPathMonitor()
    private var monitorStarted = false
    private var notificationLoop: Task<Void, Never>?
    private var notificationGeneration = 0

    init() {
        session = LumiCloudKeychain.load()
        if let data = UserDefaults.standard.data(forKey: Self.profilesKey),
           let decoded = try? JSONDecoder().decode([String: LumiCloudProfile].self, from: data) {
            profiles = decoded
        }
    }

    var isSignedIn: Bool { session != nil }
    var currentProfile: LumiCloudProfile? {
        guard let id = session?.user.id else { return nil }
        return profiles[id]
    }
    var currentUser: LumiCloudUser? { session?.user }
    var updateBuildNumber: Int { 87 }

    // MARK: Lifecycle

    func start(with store: LumiStore) {
        self.store = store
        guard !started else { return }
        started = true
        startNetworkMonitor()
        Task { [weak self] in await self?.checkForUpdates() }
        guard session != nil else { return }
        restartNotificationPolling()
        Task { [weak self] in
            guard let self else { return }
            await self.syncAll(firstRun: false, announce: false)
        }
    }

    func foregrounded() {
        guard session != nil else { return }
        restartNotificationPolling()
        Task { [weak self] in await self?.refreshNotifications(silent: true) }
        scheduleSync(after: 0.25)
    }

    func localDidChange() {
        guard session != nil, !applyingRemote, isSignedIn else { return }
        guard let profile = currentProfile, profile.confirmed, conflicts.isEmpty else { return }
        scheduleSync(after: 1.25)
    }

    private func startNetworkMonitor() {
        guard !monitorStarted else { return }
        monitorStarted = true
        networkMonitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor [weak self] in self?.localDidChange() }
        }
        networkMonitor.start(queue: DispatchQueue(label: "lumi.cloud.network"))
    }

    private func scheduleSync(after seconds: TimeInterval) {
        guard session != nil else { return }
        localSyncTask?.cancel()
        localSyncTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0.01, seconds) * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            await self.syncAll(firstRun: false, announce: false)
        }
    }

    // MARK: Notifications

    private func stopNotificationPolling() {
        notificationLoop?.cancel()
        notificationLoop = nil
    }

    private func restartNotificationPolling() {
        stopNotificationPolling()
        guard session != nil else { return }
        notificationLoop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshNotifications(silent: true)
                do { try await Task.sleep(nanoseconds: 25_000_000_000) } catch { return }
            }
        }
    }

    /// Pull the signed-in user's notification list. The quiet path is used by
    /// the 25-second foreground poll and never surfaces transient network
    /// errors over whatever the user is editing.
    func refreshNotifications(silent: Bool = false) async {
        guard let userID = session?.user.id else { return }
        notificationGeneration += 1
        let generation = notificationGeneration
        if !silent {
            notificationsLoading = true
            notificationsError = nil
        }
        defer { if generation == notificationGeneration { notificationsLoading = false } }
        do {
            let data = try await authorizedRequest("/notifications?limit=30")
            guard session?.user.id == userID, generation == notificationGeneration else { return }
            let page = try JSONDecoder().decode(LumiNotificationList.self, from: data)
            notifications = page.items
            notificationUnreadCount = page.unreadCount
            notificationsError = nil
        } catch {
            guard session?.user.id == userID, generation == notificationGeneration else { return }
            if !silent { notificationsError = message(for: error) }
        }
    }

    private func readCount(from data: Data, key: String) -> Int? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return cloudInt(root[key])
    }

    private func isoNow() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: Date())
    }

    @discardableResult
    func markNotificationsRead(ids: Set<String>) async -> Bool {
        guard let userID = session?.user.id, !ids.isEmpty else { return false }
        do {
            let data = try await authorizedRequest("/notifications/read", method: "POST", json: ["ids": Array(ids)])
            guard session?.user.id == userID, let unread = readCount(from: data, key: "unreadCount") else { return false }
            notificationGeneration += 1
            let stamp = isoNow()
            notifications = notifications.map { item in
                guard ids.contains(item.id) else { return item }
                var copy = item
                if copy.readAt == nil { copy.readAt = stamp }
                return copy
            }
            notificationUnreadCount = unread
            notificationsError = nil
            // The server also marks the linked support message(s) read. Pull
            // the authoritative list so the thread unread and badge agree.
            await refreshNotifications(silent: true)
            return true
        } catch {
            notificationsError = message(for: error)
            return false
        }
    }

    @discardableResult
    func markAllNotificationsRead() async -> Bool {
        guard let userID = session?.user.id else { return false }
        do {
            let data = try await authorizedRequest("/notifications/read", method: "POST", json: ["all": true])
            guard session?.user.id == userID, let unread = readCount(from: data, key: "unreadCount") else { return false }
            notificationGeneration += 1
            let stamp = isoNow()
            notifications = notifications.map { item in
                var copy = item
                if copy.readAt == nil { copy.readAt = stamp }
                return copy
            }
            notificationUnreadCount = unread
            notificationsError = nil
            await refreshNotifications(silent: true)
            return true
        } catch {
            notificationsError = message(for: error)
            return false
        }
    }

    // MARK: Persistence

    private func persistProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: Self.profilesKey)
        }
    }

    private func saveProfile(_ profile: LumiCloudProfile) {
        guard let id = session?.user.id else { return }
        profiles[id] = profile
        persistProfiles()
    }

    private func ensureProfile(for user: LumiCloudUser) {
        if profiles[user.id] == nil {
            profiles[user.id] = LumiCloudProfile()
            persistProfiles()
        }
    }

    // MARK: Token / request

    private func storeSession(_ payload: LumiCloudAuthPayload) {
        let now = Date()
        let next = LumiCloudSession(
            user: payload.user,
            accessToken: payload.accessToken,
            refreshToken: payload.refreshToken,
            accessExpiresAt: now.addingTimeInterval(TimeInterval(payload.accessExpiresIn)),
            refreshExpiresAt: now.addingTimeInterval(TimeInterval(payload.refreshExpiresIn))
        )
        session = next
        ensureProfile(for: next.user)
        LumiCloudKeychain.save(next)
    }

    private func decodeAuth(_ data: Data) throws -> LumiCloudAuthPayload {
        do { return try JSONDecoder().decode(LumiCloudAuthPayload.self, from: data) }
        catch { throw LumiCloudRequestError(status: 0, code: "invalid_response", message: "", retryAfter: nil, body: data) }
    }

    private func refreshSession() async throws -> LumiCloudSession {
        if let task = refreshTask { return try await task.value }
        guard let current = session else {
            throw LumiCloudRequestError(status: 401, code: "invalid_refresh_token", message: "", retryAfter: nil, body: nil)
        }
        let task = Task { [client] in
            let data = try await client.request("/auth/refresh", method: "POST", json: ["refreshToken": current.refreshToken])
            return try JSONDecoder().decode(LumiCloudAuthPayload.self, from: data)
        }
        refreshTask = Task {
            do {
                let payload = try await task.value
                let now = Date()
                let next = LumiCloudSession(
                    user: payload.user,
                    accessToken: payload.accessToken,
                    refreshToken: payload.refreshToken,
                    accessExpiresAt: now.addingTimeInterval(TimeInterval(payload.accessExpiresIn)),
                    refreshExpiresAt: now.addingTimeInterval(TimeInterval(payload.refreshExpiresIn))
                )
                self.session = next
                self.ensureProfile(for: next.user)
                LumiCloudKeychain.save(next)
                return next
            } catch {
                if let cloud = error as? LumiCloudRequestError,
                   cloud.status == 401 || cloud.code == "invalid_refresh_token" || cloud.code == "account_disabled" || cloud.code == "account_deleted" {
                    self.clearLocalSession()
                }
                throw error
            }
        }
        let inFlight = refreshTask!
        defer { refreshTask = nil }
        return try await inFlight.value
    }

    private func authorizedRequest(_ path: String, method: String = "GET", json: Any? = nil, ifMatch: String? = nil) async throws -> Data {
        guard session != nil else {
            throw LumiCloudRequestError(status: 401, code: "invalid_token", message: "", retryAfter: nil, body: nil)
        }
        if let current = session, current.accessExpiresAt <= Date().addingTimeInterval(20) {
            _ = try await refreshSession()
        }
        do {
            let token = session?.accessToken
            return try await client.request(path, method: method, json: json, token: token, ifMatch: ifMatch)
        } catch let error as LumiCloudRequestError where error.status == 401 {
            let next = try await refreshSession()
            return try await client.request(path, method: method, json: json, token: next.accessToken, ifMatch: ifMatch)
        }
    }

    private func clearLocalSession() {
        session = nil
        conflicts = []
        notifications = []
        notificationUnreadCount = 0
        notificationsError = nil
        notificationsLoading = false
        notificationGeneration += 1
        deletionNotice = nil
        stopNotificationPolling()
        LumiCloudKeychain.clear()
    }

    // MARK: Friendly errors

    func message(for error: Error) -> String {
        if let cloud = error as? LumiCloudRequestError {
            switch cloud.code {
            case "network_error": return L10n("无法连接拾光云。请检查网络；本机记录不受影响。")
            case "invalid_token", "invalid_refresh_token", "not_authenticated": return L10n("登录状态已过期，请重新登录。")
            case "rate_limited":
                if let retry = cloud.retryAfter { return L10nFormat("操作有点频繁，请 %lld 秒后再试。", retry) }
                return L10n("操作有点频繁，请稍后再试。")
            case "code_expired": return L10n("验证码已过期，请重新获取。")
            case "code_invalid": return L10n("验证码不正确，或已超过 10 分钟有效期。请核对最新一封邮件，或重新获取。")
            case "code_attempts_exceeded": return L10n("验证码错太多次了，请重新获取。")
            case "email_already_registered": return L10n("这个邮箱已经注册过了，直接登录吧。")
            case "invalid_credentials": return L10n("邮箱或密码不正确。")
            case "invalid_password": return L10n("密码需要 8 到 128 个字符。")
            case "invalid_email": return L10n("邮箱格式看起来不太对。")
            case "email_send_failed": return L10n("验证码邮件这次没发出去，请稍后重试。")
            case "payload_too_large", "quota_exceeded": return L10n("这次要同步的内容太大了，先精简一些再试。")
            case "account_disabled": return L10n("这个账号目前被停用了。")
            case "account_deleted": return L10n("这个账号已注销，无法登录了。")
            case "invalid_message": return L10n("消息要在 1 到 2000 字之间，检查一下再发送吧。")
            case "idempotency_conflict": return L10n("这条消息刚才已经发过，请刷新后再试。")
            case "revision_conflict": return L10n("云端和本机都有新改动，需要你选一份保留。")
            default: break
            }
        }
        return L10n("云端操作没有完成，请稍后再试。")
    }

    private func setError(_ error: Error) {
        errorMessage = message(for: error)
        if !isSignedIn { conflicts = [] }
    }

    // MARK: Auth API

    func sendCode(email: String, purpose: String) async throws -> LumiCloudCodeResult {
        let data = try await client.request("/auth/code", method: "POST", json: ["email": email, "purpose": purpose])
        return (try? JSONDecoder().decode(LumiCloudCodeResult.self, from: data)) ?? LumiCloudCodeResult(ok: true, expiresIn: 600, resendAfter: 60)
    }

    func login(email: String, password: String) async throws {
        let data = try await client.request("/auth/login", method: "POST", json: ["email": email, "password": password])
        let payload = try decodeAuth(data)
        storeSession(payload)
        errorMessage = nil
        noticeMessage = nil
        await afterSignIn()
        if payload.deletionCancelled == true {
            noticeMessage = L10n("已取消注销，账号已恢复。")
            errorMessage = nil
        }
    }

    func register(email: String, code: String, password: String) async throws {
        let data = try await client.request("/auth/register", method: "POST", json: ["email": email, "code": code, "password": password])
        storeSession(try decodeAuth(data))
        errorMessage = nil
        noticeMessage = nil
        await afterSignIn()
    }

    func resetPassword(email: String, code: String, newPassword: String) async throws {
        _ = try await client.request("/auth/password/reset", method: "POST", json: ["email": email, "code": code, "newPassword": newPassword])
        clearLocalSession()
    }

    private func afterSignIn() async {
        guard session != nil else { return }
        conflicts = []
        noticeMessage = nil
        deletionNotice = nil
        restartNotificationPolling()
        do { _ = try await reloadSettings() } catch { setError(error) }
        await syncAll(firstRun: true, announce: true)
    }

    func logout() async {
        guard let current = session else { return }
        var token = current.accessToken
        var refresh = current.refreshToken
        if current.accessExpiresAt <= Date().addingTimeInterval(20) {
            if let next = try? await refreshSession() { token = next.accessToken; refresh = next.refreshToken }
        }
        do {
            _ = try await client.request("/auth/logout", method: "POST", json: ["refreshToken": refresh], token: token)
        } catch let error as LumiCloudRequestError where error.status == 401 {
            if let next = try? await refreshSession() {
                _ = try? await client.request("/auth/logout", method: "POST", json: ["refreshToken": next.refreshToken], token: next.accessToken)
            }
        } catch {}
        clearLocalSession()
        noticeMessage = L10n("已退出登录，本机记录都还在。")
        errorMessage = nil
    }

    func clearMessages() { errorMessage = nil; noticeMessage = nil }

    // MARK: Support thread

    private func queryEncoded(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    func loadSupportThread(before: String? = nil, limit: Int = 50) async throws -> LumiSupportThreadPage {
        let safeLimit = min(max(limit, 1), 100)
        var path = "/support/thread?limit=\(safeLimit)"
        if let before { path += "&before=" + queryEncoded(before) }
        let data = try await authorizedRequest(path)
        do { return try JSONDecoder().decode(LumiSupportThreadPage.self, from: data) }
        catch { throw invalidCloudResponse(data) }
    }

    func sendSupportMessage(text: String, clientMessageId: String) async throws -> LumiSupportSendResult {
        let data = try await authorizedRequest("/support/messages", method: "POST",
                                                 json: ["text": text, "clientMessageId": clientMessageId])
        do { return try JSONDecoder().decode(LumiSupportSendResult.self, from: data) }
        catch { throw invalidCloudResponse(data) }
    }

    func markSupportRead(upToMessageId: String) async throws -> Int {
        let data = try await authorizedRequest("/support/read", method: "POST",
                                                 json: ["upToMessageId": upToMessageId])
        guard let unread = readCount(from: data, key: "unreadForUser") else { throw invalidCloudResponse(data) }
        return unread
    }

    // MARK: Account deletion lifecycle

    @discardableResult
    func requestAccountDeletion(password: String) async throws -> LumiCloudDeletion {
        let data = try await authorizedRequest("/auth/account", method: "DELETE", json: ["password": password])
        let result: LumiCloudDeletionResult
        do { result = try JSONDecoder().decode(LumiCloudDeletionResult.self, from: data) }
        catch { throw invalidCloudResponse(data) }
        guard result.status == "pending_deletion", let deletion = result.deletion else {
            throw invalidCloudResponse(data)
        }
        clearLocalSession()
        deletionNotice = deletion
        noticeMessage = nil
        errorMessage = nil
        return deletion
    }

    func dismissDeletionNotice() { deletionNotice = nil }

    // MARK: Settings

    private func readSettingsMeta(_ data: Data) throws -> LumiCloudSettingsMeta {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LumiCloudRequestError(status: 0, code: "invalid_response", message: "", retryAfter: nil, body: data)
        }
        let raw = root["enabled"] as? [String: Any] ?? [:]
        var enabled: [String: Bool] = [:]
        for (key, value) in raw { enabled[key] = (value as? Bool) ?? (value as? NSNumber)?.boolValue }
        return LumiCloudSettingsMeta(revision: cloudInt(root["revision"]) ?? 0,
                                     updatedAt: cloudText(root["updatedAt"]), enabled: enabled)
    }

    @discardableResult
    private func reloadSettings() async throws -> LumiCloudSettingsMeta {
        guard var profile = currentProfile else {
            throw LumiCloudRequestError(status: 401, code: "not_authenticated", message: "", retryAfter: nil, body: nil)
        }
        let data = try await authorizedRequest("/sync/settings")
        let next = try readSettingsMeta(data)
        profile.settings = next
        saveProfile(profile)
        return next
    }

    func setCategoryEnabled(_ category: LumiCloudCategory, _ enabled: Bool) async {
        guard var profile = currentProfile, !isUpdatingSettings, !isClearing else { return }
        isUpdatingSettings = true
        errorMessage = nil
        noticeMessage = nil
        defer { isUpdatingSettings = false }
        do {
            let latest = try await reloadSettings()
            let data = try await authorizedRequest("/sync/settings", method: "PUT",
                                                   json: ["baseRevision": latest.revision, "enabled": [category.rawValue: enabled]])
            let merged = try readSettingsMeta(data)
            profile = currentProfile ?? profile
            profile.settings = merged
            saveProfile(profile)
            noticeMessage = enabled
                ? L10nFormat("已开启「%@」的同步。", category.title)
                : L10nFormat("已关闭「%@」的新同步；已有云端副本会保留。", category.title)
            if enabled, profile.confirmed, conflicts.isEmpty { scheduleSync(after: 0.08) }
        } catch let error as LumiCloudRequestError where error.code == "revision_conflict" {
            _ = try? await reloadSettings()
            errorMessage = L10n("同步选项已在另一台设备更新，请再试一次。")
        } catch {
            setError(error)
        }
    }

    // MARK: Sync engine

    private func manifestRevisions(_ data: Data) throws -> [String: Int] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LumiCloudRequestError(status: 0, code: "invalid_response", message: "", retryAfter: nil, body: data)
        }
        let categories = root["categories"] as? [String: Any] ?? [:]
        var result: [String: Int] = [:]
        for (key, value) in categories { result[key] = cloudInt((value as? [String: Any])?["revision"]) ?? 0 }
        return result
    }

    func loadRemoteRevisions() async throws -> [String: Int] {
        let data = try await authorizedRequest("/sync/manifest")
        let result = try manifestRevisions(data)
        remoteRevisions = result
        return result
    }

    private func parseDocument(_ data: Data) -> LumiCloudServerDocument? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let category = root["category"] as? String else { return nil }
        return LumiCloudServerDocument(category: category, revision: cloudInt(root["revision"]) ?? 0,
                                       updatedAt: cloudText(root["updatedAt"]), data: root["data"] ?? [String: Any]())
    }

    private func fetchCategory(_ category: LumiCloudCategory) async throws -> LumiCloudServerDocument? {
        do {
            let data = try await authorizedRequest("/sync/" + category.rawValue)
            return parseDocument(data)
        } catch let error as LumiCloudRequestError where error.status == 404 && error.code == "not_found" {
            return nil
        }
    }

    private func conflictFrom(_ error: LumiCloudRequestError, category: LumiCloudCategory) -> LumiCloudServerDocument? {
        guard error.status == 409, error.code == "revision_conflict", let body = error.body,
              let root = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let server = root["server"] as? [String: Any] else { return nil }
        return LumiCloudServerDocument(category: category.rawValue,
                                       revision: cloudInt(server["revision"]) ?? 0,
                                       updatedAt: cloudText(server["updatedAt"]),
                                       data: server["data"] ?? [String: Any]())
    }

    private func applyRemote(_ profile: inout LumiCloudProfile, _ category: LumiCloudCategory,
                             _ document: LumiCloudServerDocument) async throws {
        guard let store = self.store else { return }
        var state = store.state
        var ai = store.aiMessages
        let changed = LumiCloudCodec.apply(category, data: document.data, state: &state, aiMessages: &ai)
        guard changed else { return }
        applyingRemote = true
        store.state = state
        if category == .ai_chats { store.aiMessages = ai; store.persistAIHistory() }
        store.flushPendingSave()
        applyingRemote = false
        let exported = LumiCloudCodec.export(category, state: store.state, aiMessages: store.aiMessages)
        profile.categories[category.rawValue] = LumiCloudCategoryMeta(
            revision: document.revision, updatedAt: document.updatedAt,
            bytes: LumiCloudCodec.byteCount(exported), hash: LumiCloudCodec.hash(exported))
        saveProfile(profile)
    }

    private func putCategory(_ category: LumiCloudCategory, baseRevision: Int, data: [String: Any],
                             profile: inout LumiCloudProfile) async throws -> LumiCloudServerDocument {
        let payload: [String: Any] = ["baseRevision": baseRevision, "schemaVersion": 1, "data": data]
        let raw = try await authorizedRequest("/sync/" + category.rawValue, method: "PUT", json: payload)
        guard let doc = parseDocument(raw) else {
            throw LumiCloudRequestError(status: 0, code: "invalid_response", message: "", retryAfter: nil, body: raw)
        }
        profile.categories[category.rawValue] = LumiCloudCategoryMeta(
            revision: doc.revision, updatedAt: doc.updatedAt,
            bytes: LumiCloudCodec.byteCount(data), hash: LumiCloudCodec.hash(data))
        saveProfile(profile)
        return doc
    }

    func syncAll(firstRun: Bool = false, announce: Bool = false) async {
        guard let store = self.store, session != nil, let profileBefore = currentProfile else { return }
        if isSyncing { syncAgain = true; return }
        isSyncing = true
        errorMessage = nil
        defer {
            isSyncing = false
            if syncAgain {
                syncAgain = false
                scheduleSync(after: 0.05)
            }
        }
        var profile = profileBefore
        do {
            let settings = try await reloadSettings()
            profile = currentProfile ?? profile
            profile.settings = settings
            let manifestData = try await authorizedRequest("/sync/manifest")
            let revisions = try manifestRevisions(manifestData)
            remoteRevisions = revisions
            var foundConflicts: [LumiCloudConflict] = []

            for category in LumiCloudCategory.allCases {
                if let enabled = profile.settings?.enabled[category.rawValue], enabled == false { continue }
                let meta = profile.categories[category.rawValue] ?? LumiCloudCategoryMeta()
                let localData = LumiCloudCodec.export(category, state: store.state, aiMessages: store.aiMessages)
                let localHash = LumiCloudCodec.hash(localData)
                let localCount = LumiCloudCodec.count(for: category, state: store.state, aiMessages: store.aiMessages)
                let remoteRev = revisions[category.rawValue] ?? 0
                let knownRev = meta.revision
                let knownHash = (meta.hash?.isEmpty == false) ? meta.hash : nil
                // Per-category "never connected" is keyed only by the hash
                // baseline. Using !confirmed here would re-open the conflict
                // dialog for categories that were already uploaded while
                // another category was waiting for the user.
                let isFirst = knownHash == nil

                if remoteRev == 0 {
                    if localCount == 0 {
                        profile.categories[category.rawValue] = LumiCloudCategoryMeta(revision: 0, updatedAt: nil, bytes: 0, hash: localHash)
                        saveProfile(profile)
                        continue
                    }
                    if isFirst || knownHash != localHash {
                        do {
                            _ = try await putCategory(category, baseRevision: 0, data: localData, profile: &profile)
                        } catch let error as LumiCloudRequestError {
                            if let server = conflictFrom(error, category: category) {
                                foundConflicts.append(LumiCloudConflict(category: category, server: server, localCount: localCount, remoteCount: LumiCloudCodec.remoteCount(for: category, data: server.data)))
                            } else { throw error }
                        }
                    }
                    continue
                }

                if localCount == 0 {
                    if remoteRev != knownRev || knownHash == nil {
                        if let doc = try await fetchCategory(category) {
                            try await applyRemote(&profile, category, doc)
                        }
                    }
                    continue
                }

                if isFirst {
                    if let doc = try await fetchCategory(category) {
                        foundConflicts.append(LumiCloudConflict(category: category, server: doc, localCount: localCount, remoteCount: LumiCloudCodec.remoteCount(for: category, data: doc.data)))
                    } else {
                        do {
                            _ = try await putCategory(category, baseRevision: 0, data: localData, profile: &profile)
                        } catch let error as LumiCloudRequestError {
                            if let server = conflictFrom(error, category: category) {
                                foundConflicts.append(LumiCloudConflict(category: category, server: server, localCount: localCount, remoteCount: LumiCloudCodec.remoteCount(for: category, data: server.data)))
                            } else { throw error }
                        }
                    }
                    continue
                }

                if remoteRev == knownRev {
                    if localHash != knownHash {
                        do {
                            _ = try await putCategory(category, baseRevision: remoteRev, data: localData, profile: &profile)
                        } catch let error as LumiCloudRequestError {
                            if let server = conflictFrom(error, category: category) {
                                foundConflicts.append(LumiCloudConflict(category: category, server: server, localCount: localCount, remoteCount: LumiCloudCodec.remoteCount(for: category, data: server.data)))
                            } else { throw error }
                        }
                    }
                    continue
                }

                if remoteRev > knownRev {
                    if localHash == knownHash {
                        if let doc = try await fetchCategory(category) { try await applyRemote(&profile, category, doc) }
                    } else if let doc = try await fetchCategory(category) {
                        foundConflicts.append(LumiCloudConflict(category: category, server: doc, localCount: localCount, remoteCount: LumiCloudCodec.remoteCount(for: category, data: doc.data)))
                    }
                    continue
                }

                // A lower revision than the one we last saw is not normal.
                // Ask instead of silently overwriting someone else's state.
                if let doc = try await fetchCategory(category) {
                    foundConflicts.append(LumiCloudConflict(category: category, server: doc, localCount: localCount, remoteCount: LumiCloudCodec.remoteCount(for: category, data: doc.data)))
                }
            }

            profile.lastSyncAt = Date()
            conflicts = foundConflicts
            if foundConflicts.isEmpty { profile.confirmed = true }
            saveProfile(profile)
            if foundConflicts.isEmpty {
                if announce { noticeMessage = L10n("拾光云已同步。") }
                else { errorMessage = nil }
            } else if announce {
                noticeMessage = nil
            }
            store.flushPendingSave()
        } catch {
            setError(error)
            saveProfile(profile)
        }
    }

    // MARK: Conflict resolution

    func resolveConflict(_ conflict: LumiCloudConflict, useCloud: Bool) async {
        guard var profile = currentProfile, let store else { return }
        errorMessage = nil
        do {
            if useCloud {
                try await applyRemote(&profile, conflict.category, conflict.server)
            } else {
                let localData = LumiCloudCodec.export(conflict.category, state: store.state, aiMessages: store.aiMessages)
                do {
                    _ = try await putCategory(conflict.category, baseRevision: conflict.server.revision, data: localData, profile: &profile)
                } catch let error as LumiCloudRequestError {
                    if let server = conflictFrom(error, category: conflict.category) {
                        let replacement = LumiCloudConflict(category: conflict.category, server: server,
                                                            localCount: LumiCloudCodec.count(for: conflict.category, state: store.state, aiMessages: store.aiMessages),
                                                            remoteCount: LumiCloudCodec.remoteCount(for: conflict.category, data: server.data))
                        conflicts.removeAll { $0.category == conflict.category }
                        conflicts.insert(replacement, at: 0)
                        return
                    }
                    throw error
                }
            }
            conflicts.removeAll { $0.category == conflict.category }
            if conflicts.isEmpty {
                profile.confirmed = true
                self.noticeMessage = L10n("这一类的选择已保存。")
                scheduleSync(after: 0.08)
            }
            saveProfile(profile)
            store.flushPendingSave()
        } catch {
            setError(error)
        }
    }

    // MARK: Clear cloud copies

    func clearCloudData(_ categories: Set<LumiCloudCategory>) async -> Bool {
        guard var profile = currentProfile, session != nil, !categories.isEmpty else { return false }
        isClearing = true
        errorMessage = nil
        noticeMessage = nil
        defer { isClearing = false }
        do {
            let latest = try await reloadSettings()
            var changes: [String: Bool] = [:]
            for category in categories { changes[category.rawValue] = false }
            let raw = try await authorizedRequest("/sync/settings", method: "PUT", json: ["baseRevision": latest.revision, "enabled": changes])
            profile = currentProfile ?? profile
            profile.settings = try readSettingsMeta(raw)
            saveProfile(profile)

            let manifestData = try await authorizedRequest("/sync/manifest")
            let revisions = try manifestRevisions(manifestData)
            remoteRevisions = revisions
            for category in categories {
                let revision = revisions[category.rawValue] ?? 0
                if revision > 0 {
                    do {
                        _ = try await authorizedRequest("/sync/" + category.rawValue, method: "DELETE", ifMatch: String(revision))
                    } catch let error as LumiCloudRequestError where error.status == 409 && error.code == "revision_conflict" {
                        if let server = conflictFrom(error, category: category), server.revision > 0 {
                            _ = try await authorizedRequest("/sync/" + category.rawValue, method: "DELETE", ifMatch: String(server.revision))
                        }
                    } catch let error as LumiCloudRequestError where error.status == 404 {
                        // Someone else already cleared it; that is the desired state.
                    }
                }
                profile.categories[category.rawValue] = LumiCloudCategoryMeta(revision: 0, updatedAt: nil, bytes: 0, hash: nil)
                saveProfile(profile)
            }
            conflicts.removeAll { categories.contains($0.category) }
            if conflicts.isEmpty, !profile.confirmed { profile.confirmed = true }
            profile.lastSyncAt = Date()
            saveProfile(profile)
            noticeMessage = L10n("已清除所选云端数据。本机记录没有删除，相关同步开关也已关闭。")
            if conflicts.isEmpty { scheduleSync(after: 0.1) }
            return true
        } catch {
            setError(error)
            return false
        }
    }

    // MARK: In-app update

    func checkForUpdates() async {
        guard !updateChecking else { return }
        updateChecking = true
        updateError = nil
        defer { updateChecking = false }
        do {
            let data = try await client.request("/lumi/releases/ios/latest.json")
            let info = try JSONDecoder().decode(LumiCloudRelease.self, from: data)
            guard info.platform == "ios", info.build > 0, info.download.url.hasPrefix("https://") else {
                throw LumiCloudRequestError(status: 0, code: "invalid_response", message: "", retryAfter: nil, body: data)
            }
            updateInfo = info
            updateCheckedAt = Date()
        } catch let error as LumiCloudRequestError where error.status == 404 {
            // No iOS release has been published yet. That's a normal "no update" state.
            updateInfo = nil
            updateCheckedAt = Date()
            updateError = nil
        } catch {
            updateError = L10n("没有连上更新服务，请稍后再试。")
        }
    }

    func clearUpdateError() { updateError = nil }
}
