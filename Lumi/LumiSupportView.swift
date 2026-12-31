import SwiftUI
import UIKit

// MARK: - Small shared pieces

private struct LumiSupportBanner: View {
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
    }
}

private enum LumiSupportTime {
    static func localTime(_ raw: String) -> String {
        guard let date = LumiCloudWireDate.date(raw) else { return raw }
        if LumiLogic.calendar.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    static func localDate(_ raw: String?) -> String {
        guard let date = LumiCloudWireDate.date(raw) else { return "" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

// MARK: - Support thread

struct LumiSupportView: View {
    @EnvironmentObject private var cloud: LumiCloudManager
    @EnvironmentObject private var store: LumiStore
    @State private var messages: [LumiSupportMessage] = []
    @State private var hasMore = false
    @State private var loading = true
    @State private var loadingOlder = false
    @State private var loadError: String?
    @State private var olderError: String?
    @State private var draft = ""
    @State private var sending = false
    @State private var sendError: String?
    @State private var pendingClientID: String?
    @State private var pendingText: String?
    @State private var unreadForUser = 0
    @FocusState private var inputFocused: Bool

    private let bottomAnchor = "lumi-support-bottom"

    var body: some View {
        Group {
            if cloud.isSignedIn {
                threadView
            } else {
                signedOutView
            }
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle(L10n("帮助与客服"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: cloud.session?.user.id) {
            guard cloud.isSignedIn else { return }
            await loadInitial()
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 20_000_000_000) } catch { break }
                guard !Task.isCancelled else { break }
                await refreshLatest()
            }
        }
    }

    private var signedOutView: some View {
        VStack(spacing: 12) {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(LumiTheme.font(size: 30, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
            Text(L10n("登录拾光云后可以给拾光客服留言。"))
                .font(LumiTheme.font(size: 14, weight: .semibold))
                .multilineTextAlignment(.center)
            Text(L10n("客服和站内消息只在登录后拉取；本机记录不受影响。"))
                .font(LumiTheme.font(size: 12))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .multilineTextAlignment(.center)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var threadView: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if messages.isEmpty, !loading, loadError == nil {
                            emptyState
                        } else if loading, messages.isEmpty {
                            HStack {
                                Spacer()
                                ProgressView(L10n("正在打开客服会话…"))
                                Spacer()
                            }
                            .padding(.vertical, 40)
                        } else if let loadError, messages.isEmpty {
                            errorState(loadError)
                        } else {
                            if hasMore || loadingOlder || olderError != nil {
                                olderControl(proxy)
                            }
                            ForEach(messages) { message in
                                messageRow(message)
                                    .id(message.id)
                            }
                        }
                        if let loadError, !messages.isEmpty {
                            LumiSupportBanner(text: loadError, isError: true)
                        }
                        if let sendError {
                            sendErrorRow(sendError)
                        }
                        Color.clear.frame(height: 1).id(bottomAnchor)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 10)
                }
                .refreshable { await refreshLatest() }
                .onChange(of: messages.last?.id) { _, _ in scrollToBottom(proxy) }
                .onAppear {
                    if !messages.isEmpty { scrollToBottom(proxy, animated: false) }
                }
            }
            composer
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "bubble.left.and.bubble.right.fill")
                .font(LumiTheme.font(size: 28, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
            Text(L10n("有问题可以给拾光留言"))
                .font(LumiTheme.font(size: 17, weight: .bold, design: .rounded))
            Text(L10n("请只发送文字，不要附上密码、验证码或支付信息。客服回复后会出现在这里。"))
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 16)
    }

    private func errorState(_ text: String) -> some View {
        VStack(spacing: 12) {
            LumiSupportBanner(text: text, isError: true)
            Button {
                if store.state.settings.haptics { LumiFeedback.tap() }
                Task { await loadInitial() }
            } label: {
                Label(L10n("重新加载"), systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(LumiSecondaryButtonStyle(fullWidth: true))
        }
        .padding(.vertical, 20)
    }

    private func olderControl(_ proxy: ScrollViewProxy) -> some View {
        VStack(spacing: 8) {
            if let olderError {
                LumiSupportBanner(text: olderError, isError: true)
            }
            Button {
                if store.state.settings.haptics { LumiFeedback.tap() }
                Task { await loadOlder(proxy) }
            } label: {
                HStack(spacing: 6) {
                    if loadingOlder { ProgressView().controlSize(.small) }
                    else { Image(systemName: "arrow.up.circle") }
                    Text(loadingOlder ? L10n("正在加载更早消息…") : L10n("加载更早消息"))
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(LumiSecondaryButtonStyle(fullWidth: true))
            .disabled(loadingOlder)
        }
    }

    private func messageRow(_ message: LumiSupportMessage) -> some View {
        HStack(alignment: .bottom, spacing: 7) {
            if message.isFromUser { Spacer(minLength: 34) }
            VStack(alignment: message.isFromUser ? .trailing : .leading, spacing: 4) {
                Text(message.isFromUser ? L10n("你") : L10n("拾光客服"))
                    .font(LumiTheme.font(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                Text(message.text)
                    .font(LumiTheme.font(size: 14))
                    .foregroundStyle(message.isFromUser ? Color.white : Color.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(
                                message.isFromUser
                                ? AnyShapeStyle(LinearGradient(colors: [LumiTheme.accentSolid, LumiTheme.accentWarmSolid], startPoint: .topLeading, endPoint: .bottomTrailing))
                                : AnyShapeStyle(LumiTheme.card)
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(message.isFromUser ? Color.clear : LumiTheme.stroke, lineWidth: 0.8)
                    )
                Text(LumiSupportTime.localTime(message.createdAt))
                    .font(LumiTheme.font(size: 10))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
            if !message.isFromUser { Spacer(minLength: 34) }
        }
        .frame(maxWidth: .infinity, alignment: message.isFromUser ? .trailing : .leading)
        .accessibilityElement(children: .combine)
    }

    private func sendErrorRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(Color.red)
                .font(LumiTheme.font(size: 13, weight: .semibold))
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 6) {
                Text(text)
                    .font(LumiTheme.font(size: 12, weight: .medium))
                    .foregroundStyle(Color.red)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    if store.state.settings.haptics { LumiFeedback.tap() }
                    Task { await send() }
                } label: {
                    Text(L10n("重试发送"))
                        .font(LumiTheme.font(size: 12, weight: .semibold))
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .disabled(sending)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.red.opacity(0.07)))
    }

    private var composer: some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField(L10n("给拾光留言…"), text: $draft, axis: .vertical)
                    .font(LumiTheme.font(size: 14))
                    .lineLimit(1...4)
                    .focused($inputFocused)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 19, style: .continuous).fill(LumiTheme.card))
                    .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                    .onChange(of: draft) { _, next in
                        if next.count > 2000 {
                            draft = String(next.prefix(2000))
                        }
                        if pendingClientID != nil, next != pendingText {
                            pendingClientID = nil
                            pendingText = nil
                            sendError = nil
                        }
                    }
                Button {
                    if store.state.settings.haptics { LumiFeedback.tap() }
                    Task { await send() }
                } label: {
                    ZStack {
                        Circle().fill(LumiTheme.accentSolid.opacity(sendDisabled ? 0.35 : 1))
                        if sending { ProgressView().tint(.white).controlSize(.small) }
                        else { Image(systemName: "arrow.up").font(LumiTheme.font(size: 15, weight: .bold)).foregroundStyle(.white) }
                    }
                    .frame(width: 44, height: 44)
                }
                .buttonStyle(LumiPressStyle(scale: 0.92))
                .disabled(sendDisabled)
                .accessibilityLabel(sending ? L10n("正在发送") : L10n("发送消息"))
            }
            HStack {
                Text(L10n("只发送文字。请不要发送密码、验证码或支付信息。"))
                    .font(LumiTheme.font(size: 10.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                Spacer(minLength: 8)
                Text("\(draft.count)/2000")
                    .font(LumiTheme.font(size: 10.5))
                    .foregroundStyle(draft.count >= 2000 ? Color.red : LumiTheme.secondaryLabel)
                    .monospacedDigit()
            }
            .padding(.horizontal, 4)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(.ultraThinMaterial)
    }

    private var sendDisabled: Bool {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty || text.count > 2000 || sending || loading
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool = true) {
        DispatchQueue.main.async {
            if animated {
                withAnimation(.easeOut(duration: 0.22)) {
                    proxy.scrollTo(bottomAnchor, anchor: .bottom)
                }
            } else {
                proxy.scrollTo(bottomAnchor, anchor: .bottom)
            }
        }
    }

    private func loadInitial() async {
        loading = true
        loadError = nil
        olderError = nil
        do {
            let page = try await cloud.loadSupportThread()
            messages = page.messages
            hasMore = page.hasMore
            unreadForUser = page.unreadForUser
            loading = false
            await markLatestSupportRead()
        } catch {
            loading = false
            loadError = cloud.message(for: error)
        }
    }

    private func loadOlder(_ proxy: ScrollViewProxy) async {
        guard hasMore, !loadingOlder, let firstID = messages.first?.id else { return }
        loadingOlder = true
        olderError = nil
        let anchor = firstID
        do {
            let page = try await cloud.loadSupportThread(before: firstID)
            let existing = Set(messages.map(\.id))
            let older = page.messages.filter { !existing.contains($0.id) }
            messages.insert(contentsOf: older, at: 0)
            hasMore = page.hasMore
            loadingOlder = false
            DispatchQueue.main.async {
                proxy.scrollTo(anchor, anchor: .top)
            }
        } catch {
            loadingOlder = false
            olderError = cloud.message(for: error)
        }
    }

    private func refreshLatest() async {
        guard !loading, !loadingOlder, !sending else { return }
        do {
            let page = try await cloud.loadSupportThread()
            let existing = Set(messages.map(\.id))
            let fresh = page.messages.filter { !existing.contains($0.id) }
            if !fresh.isEmpty {
                messages.append(contentsOf: fresh)
            }
            if page.unreadForUser > 0 {
                await markLatestSupportRead()
            }
        } catch {
            // Leave the already visible conversation untouched on a failed
            // background poll; the user can still send / pull to refresh.
        }
    }

    private func markLatestSupportRead() async {
        guard let latest = messages.last(where: { $0.from == "support" }) else { return }
        do {
            let unread = try await cloud.markSupportRead(upToMessageId: latest.id)
            unreadForUser = unread
            await cloud.refreshNotifications(silent: true)
        } catch {
            // Reading is best-effort; the message list stays visible and the
            // next load / notification read will retry server-side state.
        }
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 2000, !sending, !loading else { return }
        if pendingClientID == nil || pendingText != text {
            // A new text (or first attempt) gets a stable id; a retry of the
            // same text reuses it so a timed-out request stays idempotent.
            pendingClientID = UUID().uuidString
            pendingText = text
        }
        guard let clientID = pendingClientID else { return }
        sending = true
        sendError = nil
        do {
            let result = try await cloud.sendSupportMessage(text: text, clientMessageId: clientID)
            if !messages.contains(where: { $0.id == result.message.id }) {
                messages.append(result.message)
            }
            if let unread = result.unreadForUser { unreadForUser = unread }
            draft = ""
            pendingClientID = nil
            pendingText = nil
            sending = false
        } catch {
            sending = false
            sendError = cloud.message(for: error)
        }
    }
}

// MARK: - In-app notifications

struct LumiNotificationsView: View {
    @EnvironmentObject private var cloud: LumiCloudManager
    @EnvironmentObject private var store: LumiStore
    @State private var markingIDs: Set<String> = []
    @State private var markingAll = false
    @State private var showSupportThread = false

    var body: some View {
        Group {
            if cloud.isSignedIn {
                notificationList
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "bell.slash")
                        .font(LumiTheme.font(size: 28, weight: .semibold))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                    Text(L10n("登录拾光云后可以查看消息。"))
                        .font(LumiTheme.font(size: 14, weight: .semibold))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(28)
            }
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle(L10n("消息"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showSupportThread) {
            LumiSupportView()
                .environmentObject(cloud)
        }
        .task { await cloud.refreshNotifications(silent: false) }
    }

    private var notificationList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                listHeader
                if let error = cloud.notificationsError, !error.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        LumiSupportBanner(text: error, isError: true)
                        Spacer(minLength: 0)
                    }
                    Button {
                        if store.state.settings.haptics { LumiFeedback.tap() }
                        Task { await cloud.refreshNotifications(silent: false) }
                    } label: {
                        Label(L10n("重新加载"), systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(LumiSecondaryButtonStyle(fullWidth: true))
                }
                if cloud.notificationsLoading, cloud.notifications.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView(L10n("正在查看消息…"))
                        Spacer()
                    }
                    .padding(.vertical, 50)
                } else if cloud.notifications.isEmpty {
                    emptyState
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(cloud.notifications.enumerated()), id: \.element.id) { index, item in
                            notificationRow(item)
                            if index < cloud.notifications.count - 1 {
                                Divider().overlay(LumiTheme.stroke).padding(.leading, 50)
                            }
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(LumiTheme.card))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 1))
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .padding(.bottom, 32)
        }
        .refreshable { await cloud.refreshNotifications(silent: false) }
    }

    private var listHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "bell.fill")
                    .font(LumiTheme.font(size: 17, weight: .semibold))
                    .foregroundStyle(LumiTheme.accentForeground)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(LumiTheme.accent.opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(cloud.notificationUnreadCount > 0
                         ? L10nFormat("有 %lld 条未读", cloud.notificationUnreadCount)
                         : L10n("没有未读消息"))
                        .font(LumiTheme.font(size: 16, weight: .bold, design: .rounded))
                    Text(L10n("客服回复和消息会在这里显示。"))
                        .font(LumiTheme.font(size: 11.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
                Spacer(minLength: 0)
            }
            Button {
                if store.state.settings.haptics { LumiFeedback.tap() }
                Task { await markAll() }
            } label: {
                HStack(spacing: 6) {
                    if markingAll { ProgressView().controlSize(.small) }
                    Text(L10n("全部标为已读"))
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(LumiSecondaryButtonStyle(fullWidth: true))
            .disabled(cloud.notificationUnreadCount == 0 || markingAll)
            .opacity(cloud.notificationUnreadCount == 0 || markingAll ? 0.5 : 1)
            NavigationLink {
                LumiSupportView()
                    .environmentObject(cloud)
            } label: {
                Label(L10n("给拾光客服留言"), systemImage: "square.and.pencil")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))
            .accessibilityLabel(L10n("给拾光客服留言"))
        }
        .lumiCard(corner: 22, padding: 16)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "bell")
                .font(LumiTheme.font(size: 28, weight: .semibold))
                .foregroundStyle(LumiTheme.secondaryLabel)
            Text(L10n("还没有消息"))
                .font(LumiTheme.font(size: 16, weight: .bold, design: .rounded))
            Text(L10n("客服回复你之后，通知会出现在这里。"))
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
    }

    private func notificationRow(_ item: LumiNotification) -> some View {
        let unread = item.isUnread
        let busy = markingIDs.contains(item.id)
        return Button {
            if store.state.settings.haptics { LumiFeedback.tap() }
            // A support reply is not a dead-end: open the real thread (which
            // has the composer) and mark the notification read on the way in.
            if item.kind == "support_reply" {
                if unread, !busy { Task { await markRead(item.id) } }
                showSupportThread = true
                return
            }
            guard unread, !busy else { return }
            Task { await markRead(item.id) }
        } label: {
            HStack(alignment: .top, spacing: 11) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: item.kind == "support_reply" ? "bubble.left.and.bubble.right.fill" : "bell.fill")
                        .font(LumiTheme.font(size: 14, weight: .semibold))
                        .foregroundStyle(LumiTheme.accentForeground)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(LumiTheme.accent.opacity(0.12)))
                    if unread {
                        Circle().fill(LumiTheme.accentSolid).frame(width: 8, height: 8)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(LumiTheme.font(size: 14.5, weight: unread ? .bold : .semibold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(item.body)
                        .font(LumiTheme.font(size: 12.5))
                        .foregroundStyle(unread ? .primary : LumiTheme.secondaryLabel)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Text(LumiSupportTime.localTime(item.createdAt))
                            .font(LumiTheme.font(size: 10.5))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                        if busy {
                            ProgressView().controlSize(.mini)
                        } else if item.kind == "support_reply" {
                            Text(L10n("点按查看并回复"))
                                .font(LumiTheme.font(size: 10.5, weight: .semibold))
                                .foregroundStyle(LumiTheme.accentForeground)
                        } else if unread {
                            Text(L10n("点按标为已读"))
                                .font(LumiTheme.font(size: 10.5, weight: .semibold))
                                .foregroundStyle(LumiTheme.accentForeground)
                        } else {
                            Text(L10n("已读"))
                                .font(LumiTheme.font(size: 10.5))
                                .foregroundStyle(LumiTheme.secondaryLabel)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled((!unread && item.kind != "support_reply") || busy)
        .accessibilityLabel(item.kind == "support_reply"
                            ? L10nFormat("%@。点按查看并回复客服。", item.title)
                            : (unread ? L10nFormat("%@，未读。点按标为已读。", item.title) : item.title))
    }

    private func markRead(_ id: String) async {
        guard !markingIDs.contains(id) else { return }
        markingIDs.insert(id)
        _ = await cloud.markNotificationsRead(ids: [id])
        markingIDs.remove(id)
    }

    private func markAll() async {
        guard !markingAll else { return }
        markingAll = true
        _ = await cloud.markAllNotificationsRead()
        markingAll = false
    }
}

// MARK: - Account deletion outcome + confirmation

/// Shown after DELETE /auth/account succeeds. The server has already revoked
/// every token; the cloud view returns here before offering the sign-in page.
struct LumiCloudDeletionOutcomeView: View {
    @EnvironmentObject private var cloud: LumiCloudManager
    @EnvironmentObject private var store: LumiStore
    let deletion: LumiCloudDeletion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(LumiTheme.font(size: 28, weight: .semibold))
                        .foregroundStyle(LumiTheme.accentForeground)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n("注销申请已提交"))
                            .font(LumiTheme.font(size: 21, weight: .bold, design: .rounded))
                        Text(L10n("账号已停用，所有设备的登录都已失效。"))
                            .font(LumiTheme.font(size: 12.5))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.bottom, 6)
                timelineCard
                privacyNote
                Button {
                    if store.state.settings.haptics { LumiFeedback.tap() }
                    cloud.dismissDeletionNotice()
                } label: {
                    Text(L10n("用邮箱重新登录"))
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))
                Text(L10n("在恢复期内用邮箱和密码登录，就会自动取消注销并恢复账号。"))
                    .font(LumiTheme.font(size: 11.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .padding(.bottom, 32)
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle(L10n("账号注销"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var timelineCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            stepRow(symbol: "clock.arrow.circlepath",
                    title: L10n("15 天内可恢复"),
                    detail: L10nFormat("恢复截止：%@", dateText(deletion.userRecoverUntil) ?? L10n("以服务器为准")),
                    emphasis: true)
            Divider().overlay(LumiTheme.stroke)
            stepRow(symbol: "person.crop.circle.badge.questionmark",
                    title: L10n("15 天后由管理员保留 45 天恢复期"),
                    detail: L10n("这期间管理员可以恢复你的账号；仅登录不能恢复，需要联系拾光客服。"),
                    emphasis: false)
            Divider().overlay(LumiTheme.stroke)
            stepRow(symbol: "trash",
                    title: L10n("满 60 天自动永久删除"),
                    detail: L10nFormat("永久删除时间：%@", dateText(deletion.purgeAt) ?? L10n("以服务器为准")),
                    emphasis: false)
        }
        .lumiCard(corner: 24, padding: 16)
    }

    private var privacyNote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "iphone")
                .font(LumiTheme.font(size: 12, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
                .padding(.top, 1)
            Text(L10n("只注销拾光云账号和云端副本；这台手机上的日子、日记、待办与设置仍保留在本机。"))
                .font(LumiTheme.font(size: 12))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func stepRow(symbol: String, title: String, detail: String, emphasis: Bool) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: symbol)
                .font(LumiTheme.font(size: 15, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
                .frame(width: 32, height: 32)
                .background(Circle().fill(LumiTheme.accent.opacity(0.11)))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(LumiTheme.font(size: 14, weight: .semibold))
                    .foregroundStyle(emphasis ? LumiTheme.accentForeground : .primary)
                Text(detail)
                    .font(LumiTheme.font(size: 12))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func dateText(_ raw: String?) -> String? {
        guard let date = LumiCloudWireDate.date(raw) else { return nil }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

// MARK: - Account deletion confirmation

struct LumiAccountDeletionView: View {
    @EnvironmentObject private var cloud: LumiCloudManager
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirm = false
    @State private var busy = false
    @State private var errorText = ""
    @FocusState private var passwordFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "person.crop.circle.badge.xmark")
                        .font(LumiTheme.font(size: 25, weight: .semibold))
                        .foregroundStyle(Color.red)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n("注销拾光云账号？"))
                            .font(LumiTheme.font(size: 22, weight: .bold, design: .rounded))
                        Text(L10n("注销的是拾光云账号和云端副本；这台手机上的日子、日记、待办与设置仍然保留。"))
                            .font(LumiTheme.font(size: 12.5))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                timeline
                passwordField
                if !errorText.isEmpty {
                    LumiSupportBanner(text: errorText, isError: true)
                }
                Button {
                    if store.state.settings.haptics { LumiFeedback.tap() }
                    confirm = true
                } label: {
                    HStack(spacing: 7) {
                        if busy { ProgressView().tint(.white) }
                        Text(L10n("继续注销…"))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true, destructive: true))
                .disabled(busy || password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .opacity(busy || password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.55 : 1)
                Button(L10n("先不注销")) {
                    if store.state.settings.haptics { LumiFeedback.tap() }
                    dismiss()
                }
                    .font(LumiTheme.font(size: 13, weight: .semibold))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .buttonStyle(.plain)
                    .disabled(busy)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .padding(.bottom, 32)
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle(L10n("注销账号"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                LumiToolbarAction(title: "关闭", symbol: "xmark", kind: .neutral) { dismiss() }
            }
        }
        .onAppear { passwordFocused = false }
        .confirmationDialog(
            L10n("确认注销拾光云账号？"),
            isPresented: $confirm,
            titleVisibility: .visible
        ) {
            Button(L10n("确认注销"), role: .destructive) {
                if store.state.settings.haptics { LumiFeedback.tap() }
                Task { await submit() }
            }
            Button(L10n("再想想"), role: .cancel) {}
        } message: {
            Text(L10n("账号会立即停用。15 天内用邮箱和密码重新登录可取消注销；满 60 天自动永久删除云端账号与同步数据。本机记录仍保留。"))
        }
    }

    private var timeline: some View {
        VStack(alignment: .leading, spacing: 10) {
            warningRow("1", L10n("立即停用"), L10n("所有设备的登录立即失效，云端同步停止。"))
            warningRow("2", L10n("15 天内可恢复"), L10n("用当前邮箱和密码重新登录，会自动取消注销并恢复账号。"))
            warningRow("3", L10n("满 60 天自动永久删除"), L10n("之后 45 天管理员仍可恢复；到期后账号与同步数据永久删除。"))
        }
        .padding(15)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.red.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.red.opacity(0.18), lineWidth: 1))
    }

    private func warningRow(_ number: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(LumiTheme.font(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(Color.red)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.red.opacity(0.12)))
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(LumiTheme.font(size: 13.5, weight: .semibold))
                Text(detail)
                    .font(LumiTheme.font(size: 11.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var passwordField: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(L10n("输入当前密码确认"))
                .font(LumiTheme.font(size: 12.5, weight: .semibold))
                .foregroundStyle(LumiTheme.secondaryLabel)
            SecureField(L10n("当前密码"), text: $password)
                .textContentType(.password)
                .focused($passwordFocused)
                .font(LumiTheme.font(size: 16, weight: .medium))
                .padding(.horizontal, 15)
                .frame(minHeight: 50)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LumiTheme.card))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 1))
                .tint(LumiTheme.accent)
                .disabled(busy)
                .submitLabel(.done)
        }
    }

    private func submit() async {
        guard !busy else { return }
        let cleanPassword = password
        guard !cleanPassword.isEmpty else { return }
        busy = true
        errorText = ""
        defer { busy = false }
        do {
            _ = try await cloud.requestAccountDeletion(password: cleanPassword)
            password = ""
            dismiss()
        } catch {
            errorText = cloud.message(for: error)
        }
    }
}
