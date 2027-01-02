'use strict';
const __api = (function () {
'use strict';
// Zero-dependency client for the Lumi admin API.
// Every request uses an admin Bearer token (never cookies), and tokens live in
// browser storage only. This module is importable in Node tests by injection.

const DEFAULT_API_BASE = 'https://lumi.dyd20100909.online'
const SESSION_KEY = 'lumi.admin.session.v1'

class ApiError extends Error {
  constructor({
    status = 0, code = 'request_failed', message = '', field = null,
    retryAfter = null, relogin = false, data = null,
  } = {}) {
    super(message || '请求没有完成，请稍后再试。')
    this.name = 'ApiError'
    this.status = status
    this.code = code
    this.field = field
    this.retryAfter = retryAfter
    this.relogin = relogin
    this.data = data
  }
}

function normalizeBase(value) {
  // Only HTTPS endpoints are accepted. Plain HTTP stays available for the
  // local mock server used by the regression suite, never for a remote host.
  // An invalid ?api= value is ignored instead of turning the login page into
  // an uncaught module error.
  try {
    const parsed = new URL(String(value || DEFAULT_API_BASE).trim())
    const local = parsed.hostname === 'localhost' || parsed.hostname === '127.0.0.1' || parsed.hostname === '[::1]'
    if (parsed.protocol !== 'https:' && !(local && parsed.protocol === 'http:')) return DEFAULT_API_BASE
    if (parsed.username || parsed.password || parsed.search || parsed.hash) return DEFAULT_API_BASE
    if (parsed.pathname !== '/' && parsed.pathname !== '') return DEFAULT_API_BASE
    return parsed.origin
  } catch (_) {
    return DEFAULT_API_BASE
  }
}

function safeStorage(kind) {
  try {
    const s = globalThis[kind]
    if (!s) return null
    const probe = '__lumi_admin_probe__'
    s.setItem(probe, '1')
    s.removeItem(probe)
    return s
  } catch (_) {
    return null
  }
}

function parseBody(text) {
  if (!text) return null
  try { return JSON.parse(text) } catch (_) { return text }
}

function errorFromResponse(status, payload, response) {
  let code = `http_${status}`
  let message = ''
  let field = null
  let retryAfter = null
  if (payload && typeof payload === 'object') {
    const raw = payload.error
    if (raw && typeof raw === 'object') {
      code = String(raw.code || code)
      message = String(raw.message || '')
      field = raw.field || null
      if (raw.retryAfter != null) retryAfter = Number(raw.retryAfter) || null
    } else if (typeof raw === 'string' && raw) {
      code = raw
    } else if (typeof payload.title === 'string' && payload.title) {
      // Reverse-proxy / Cloudflare responses do not have the API envelope.
      message = String(payload.detail || payload.title)
    }
    if (payload.retryAfter != null) retryAfter = Number(payload.retryAfter) || retryAfter
  }
  if (retryAfter == null && response && response.headers && typeof response.headers.get === 'function') {
    const headerRetry = Number(response.headers.get('Retry-After') || 0)
    if (headerRetry) retryAfter = headerRetry
  }
  return new ApiError({ status, code, message, field, retryAfter, data: payload })
}

function queryString(params) {
  const q = new URLSearchParams()
  for (const [key, value] of Object.entries(params || {})) {
    if (value === undefined || value === null || value === '') continue
    q.set(key, String(value))
  }
  const out = q.toString()
  return out ? `?${out}` : ''
}

class AdminApi {
  constructor(options = {}) {
    this.baseUrl = normalizeBase(options.baseUrl)
    // Scope credentials to the API origin. Opening an `?api=` override must
    // never send (or restore) the production admin token against another host.
    this.storageKey = options.storageKey || `${SESSION_KEY}:${this.baseUrl}`
    this.fetchImpl = options.fetch || globalThis.fetch?.bind(globalThis)
    this.localStorage = options.localStorage !== undefined
      ? options.localStorage : safeStorage('localStorage')
    this.sessionStorage = options.sessionStorage !== undefined
      ? options.sessionStorage : safeStorage('sessionStorage')
    this.session = null
    this.remember = false
    this._refreshPromise = null
    this._sessionEpoch = 0
    this.onAuthLost = null
    this.restoreSession()
  }

  get isSignedIn() {
    return !!(this.session && this.session.accessToken && this.session.admin)
  }

  restoreSession() {
    let fromLocal = null
    let fromSession = null
    try { fromLocal = JSON.parse(this.localStorage?.getItem(this.storageKey) || 'null') } catch (_) {}
    try { fromSession = JSON.parse(this.sessionStorage?.getItem(this.storageKey) || 'null') } catch (_) {}
    const valid = (s) => s && typeof s.accessToken === 'string' && typeof s.refreshToken === 'string' && s.admin && typeof s.admin.id === 'string'
    let chosen = valid(fromLocal) ? { session: fromLocal, remember: true } : null
    let chosenAt = chosen ? Number(chosen.session.accessExpiresAt || 0) : 0
    if (valid(fromSession) && Number(fromSession.accessExpiresAt || 0) >= chosenAt) {
      chosen = { session: fromSession, remember: false }
    }
    if (!chosen) return null
    if (chosen.session.refreshExpiresAt && Number(chosen.session.refreshExpiresAt) <= Date.now()) {
      this.clearSession()
      return null
    }
    this.session = chosen.session
    this.remember = chosen.remember
    return this.session
  }

  _saveSession() {
    if (!this.session) return
    const value = JSON.stringify(this.session)
    try {
      if (this.remember) {
        this.localStorage?.setItem(this.storageKey, value)
        this.sessionStorage?.removeItem(this.storageKey)
      } else {
        this.sessionStorage?.setItem(this.storageKey, value)
        this.localStorage?.removeItem(this.storageKey)
      }
    } catch (_) {}
  }

  clearSession() {
    // Any refresh already in flight belongs to the session we are clearing.
    // Bumping the epoch makes its eventual response a no-op instead of a
    // login that comes back to life after logout.
    this._sessionEpoch += 1
    this.session = null
    this._refreshPromise = null
    try { this.localStorage?.removeItem(this.storageKey) } catch (_) {}
    try { this.sessionStorage?.removeItem(this.storageKey) } catch (_) {}
  }

  _applyAuth(payload, remember = this.remember) {
    if (!payload || typeof payload.accessToken !== 'string' || typeof payload.refreshToken !== 'string' || !payload.admin?.id) {
      throw new ApiError({ status: 200, code: 'invalid_response', message: '登录响应不完整，请稍后再试。' })
    }
    const now = Date.now()
    this.session = {
      admin: payload.admin,
      accessToken: payload.accessToken,
      refreshToken: payload.refreshToken,
      accessExpiresAt: now + Math.max(1, Number(payload.accessExpiresIn) || 3600) * 1000,
      refreshExpiresAt: now + Math.max(1, Number(payload.refreshExpiresIn) || 2592000) * 1000,
    }
    this.remember = !!remember
    this._saveSession()
    return this.session
  }

  _loseSession(error) {
    const had = !!this.session
    this.clearSession()
    if (had) this.onAuthLost?.(error)
  }

  async _read(response) {
    const text = await response.text().catch(() => '')
    return parseBody(text)
  }

  async _raw(path, { method = 'GET', body, auth = true, retry = true, headers = {} } = {}) {
    if (auth && this.session && this.session.accessExpiresAt &&
        this.session.accessExpiresAt <= Date.now() + 20_000) {
      try {
        await this.refresh()
      } catch (error) {
        if (error && error.relogin) {
          this._loseSession(error)
          throw error
        }
        // A transient refresh failure should not throw away the screen data.
        throw error
      }
    }
    const reqHeaders = { Accept: 'application/json', ...headers }
    if (body !== undefined) reqHeaders['Content-Type'] = 'application/json'
    if (auth && this.session) reqHeaders.Authorization = `Bearer ${this.session.accessToken}`
    const url = this.baseUrl + path
    let response
    try {
      response = await this.fetchImpl(url, {
        method,
        headers: reqHeaders,
        body: body !== undefined ? JSON.stringify(body) : undefined,
        cache: 'no-store',
        credentials: 'omit',
        mode: 'cors',
        redirect: 'error',
        referrerPolicy: 'no-referrer',
      })
    } catch (networkError) {
      throw new ApiError({
        status: 0, code: 'network_error',
        message: '连不上管理服务，请检查网络后再试。', data: null,
      })
    }
    const payload = await this._read(response)
    if (response.status === 401 && auth && this.session && retry) {
      try {
        await this.refresh()
      } catch (refreshError) {
        if (refreshError && refreshError.relogin) {
          this._loseSession(refreshError)
        }
        throw refreshError
      }
      return this._raw(path, { method, body, auth, retry: false, headers })
    }
    if (response.status === 401 && auth && retry === false) {
      const error = errorFromResponse(response.status, payload, response)
      const expired = new ApiError({
        status: 401,
        code: error.code,
        message: '登录已过期，请重新登录。',
        relogin: true,
        data: payload,
      })
      this._loseSession(expired)
      throw expired
    }
    if (!response.ok) throw errorFromResponse(response.status, payload, response)
    return payload
  }

  async refresh() {
    if (!this.session?.refreshToken) {
      const e = new ApiError({ status: 401, code: 'invalid_admin_refresh_token', message: '登录已过期，请重新登录。', relogin: true })
      throw e
    }
    if (this._refreshPromise) return this._refreshPromise
    const refreshToken = this.session.refreshToken
    const remember = this.remember
    const epoch = this._sessionEpoch
    const promise = (async () => {
      let response
      try {
        response = await this.fetchImpl(`${this.baseUrl}/admin/auth/refresh`, {
          method: 'POST',
          headers: { Accept: 'application/json', 'Content-Type': 'application/json' },
          body: JSON.stringify({ refreshToken }),
          cache: 'no-store',
          credentials: 'omit',
          mode: 'cors',
          redirect: 'error',
          referrerPolicy: 'no-referrer',
        })
      } catch (_) {
        throw new ApiError({ status: 0, code: 'network_error', message: '连不上管理服务，请检查网络后再试。' })
      }
      const payload = await this._read(response)
      if (epoch !== this._sessionEpoch) {
        throw new ApiError({
          status: 401, code: 'session_changed',
          message: '登录状态已变化，请重新登录。', relogin: true,
        })
      }
      if (response.status === 401) {
        const original = errorFromResponse(response.status, payload, response)
        const expired = new ApiError({
          status: 401, code: original.code || 'invalid_admin_refresh_token',
          message: '登录已过期，请重新登录。', relogin: true, data: payload,
        })
        this.clearSession()
        // The caller of refresh() may be a proactive check inside _raw, so the
        // session-loss event has to originate here (before _loseSession's
        // "had a session" guard can see that it was already cleared).
        this.onAuthLost?.(expired)
        throw expired
      }
      if (!response.ok) throw errorFromResponse(response.status, payload, response)
      return this._applyAuth(payload, remember)
    })()
    this._refreshPromise = promise
    try {
      return await promise
    } finally {
      // clearSession() may have already started a new epoch/promise; only
      // the owner of this slot may clear it.
      if (this._refreshPromise === promise) this._refreshPromise = null
    }
  }

  async login(email, password, { remember = false } = {}) {
    const result = await this._raw('/admin/auth/login', {
      method: 'POST', auth: false, body: { email, password },
    })
    return this._applyAuth(result, remember)
  }

  async logout() {
    const session = this.session
    if (!session) return
    try {
      await this._raw('/admin/auth/logout', {
        method: 'POST', body: { refreshToken: session.refreshToken }, retry: false,
      })
    } finally {
      this.clearSession()
    }
  }

  me() { return this._raw('/admin/auth/me') }
  summary() { return this._raw('/admin/summary') }

  listUsers(params = {}) {
    return this._raw('/admin/users' + queryString(params))
  }

  getUser(userId) {
    return this._raw('/admin/users/' + encodeURIComponent(userId))
  }

  requestDeletion(userId, { confirmEmail, reason } = {}) {
    const body = { confirmEmail }
    if (reason !== undefined && String(reason).trim() !== '') body.reason = String(reason).trim()
    return this._raw('/admin/users/' + encodeURIComponent(userId) + '/request-deletion', { method: 'POST', body })
  }

  restoreUser(userId, { reason } = {}) {
    const body = {}
    if (reason !== undefined && String(reason).trim() !== '') body.reason = String(reason).trim()
    return this._raw('/admin/users/' + encodeURIComponent(userId) + '/restore', { method: 'POST', body })
  }

  listAuditLogs(params = {}) {
    return this._raw('/admin/audit-logs' + queryString(params))
  }

  listThreads(params = {}) {
    return this._raw('/admin/support/threads' + queryString(params))
  }

  getThread(userId, params = {}) {
    return this._raw('/admin/support/threads/' + encodeURIComponent(userId) + '/messages' + queryString(params))
  }

  replyThread(userId, { text, clientMessageId } = {}) {
    const body = { text }
    if (clientMessageId) body.clientMessageId = clientMessageId
    return this._raw('/admin/support/threads/' + encodeURIComponent(userId) + '/messages', { method: 'POST', body })
  }

  markThreadRead(userId, upToMessageId) {
    return this._raw('/admin/support/threads/' + encodeURIComponent(userId) + '/read', {
      method: 'POST', body: { upToMessageId },
    })
  }

  listNotifications(params = {}) {
    return this._raw('/admin/notifications' + queryString(params))
  }

  markNotificationsRead({ ids, all } = {}) {
    const body = all ? { all: true } : { ids: Array.isArray(ids) ? ids : [] }
    return this._raw('/admin/notifications/read', { method: 'POST', body })
  }
}

return { DEFAULT_API_BASE, SESSION_KEY, ApiError, normalizeBase, AdminApi };
})();
const __format = (function () {
'use strict';
// Pure formatting / validation helpers shared by the UI and the tests.

function escapeHTML(value) {
  return String(value ?? '').replace(/[&<>"']/g, (ch) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  }[ch]))
}

function normalizeEmail(value) {
  return String(value ?? '').trim().toLowerCase()
}

function deletionEmailError(input, email) {
  const value = normalizeEmail(input)
  if (!value) return '请输入这个账号的邮箱来确认。'
  if (value !== normalizeEmail(email)) return '邮箱不一致，请再核对一下。'
  return ''
}

const DATE = (iso) => {
  if (!iso) return null
  const d = new Date(iso)
  return Number.isNaN(d.getTime()) ? null : d
}
const pad = (n) => String(n).padStart(2, '0')

function formatDateTime(iso) {
  const d = DATE(iso)
  if (!d) return '—'
  return `${d.getFullYear()}年${d.getMonth() + 1}月${d.getDate()}日 ${pad(d.getHours())}:${pad(d.getMinutes())}`
}

function formatDate(iso) {
  const d = DATE(iso)
  if (!d) return '—'
  return `${d.getFullYear()}年${d.getMonth() + 1}月${d.getDate()}日`
}

function formatShortDate(iso) {
  const d = DATE(iso)
  if (!d) return '—'
  return `${d.getMonth() + 1}月${d.getDate()}日`
}

function formatClock(iso) {
  const d = DATE(iso)
  if (!d) return '—'
  return `${pad(d.getHours())}:${pad(d.getMinutes())}`
}

function dayKey(iso) {
  const d = DATE(iso)
  if (!d) return ''
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`
}

function dayLabel(iso, now = new Date()) {
  const d = DATE(iso)
  if (!d) return ''
  const a = dayKey(iso)
  const b = dayKey(now.toISOString ? now.toISOString() : now)
  if (a === b) return '今天'
  const yesterday = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1)
  if (a === dayKey(yesterday.toISOString())) return '昨天'
  return d.getFullYear() === now.getFullYear() ? `${d.getMonth() + 1}月${d.getDate()}日` : formatDate(iso)
}

/** Relative label used in scannable list rows; exact time goes in title. */
function formatRelative(iso, nowMs = Date.now()) {
  const d = DATE(iso)
  if (!d) return '—'
  const diff = nowMs - d.getTime()
  if (diff < 0) return d.getMonth() === new Date(nowMs).getMonth() && d.getDate() === new Date(nowMs).getDate() ? '今天 ' + formatClock(iso) : '未来'
  if (diff < 45_000) return '刚刚'
  if (diff < 3_600_000) return `${Math.max(1, Math.floor(diff / 60_000))} 分钟前`
  if (diff < 86_400_000) return `${Math.floor(diff / 3_600_000)} 小时前`
  if (diff < 172_800_000) return '昨天'
  if (diff < 7 * 86_400_000) return `${Math.floor(diff / 86_400_000)} 天前`
  return formatShortDate(iso)
}

function formatBytes(value) {
  const n = Number(value)
  if (!Number.isFinite(n) || n < 0) return '—'
  if (n < 1024) return `${Math.round(n)} B`
  if (n < 1024 * 1024) return `${(n / 1024).toFixed(n < 10240 ? 1 : 0)} KB`
  if (n < 1024 * 1024 * 1024) return `${(n / 1024 / 1024).toFixed(1)} MB`
  return `${(n / 1024 / 1024 / 1024).toFixed(2)} GB`
}

function statusInfo(status) {
  switch (status) {
    case 'active': return { label: '正常', tone: 'active', hint: '账号可以正常登录与同步' }
    case 'pending_deletion': return { label: '注销中 · 用户恢复期', tone: 'pending', hint: '用户重新登录会自动取消注销' }
    case 'user_deleted': return { label: '用户已注销 · 管理员恢复期', tone: 'deleted', hint: '只能管理员恢复；不能重新申请注销' }
    default: return { label: status || '未知', tone: 'neutral', hint: '' }
  }
}

function categoryLabel(category) {
  switch (category) {
    case 'days': return '日子与日记'
    case 'sleep': return '睡眠记录'
    case 'grades': return '成绩记录'
    case 'todos': return '待办事项'
    case 'notes': return '每日小记'
    case 'focus': return '专注统计'
    case 'preferences': return '偏好设置'
    case 'ai_chats': return 'AI 聊天'
    default: return category || '未知分类'
  }
}

function actionInfo(action) {
  switch (action) {
    case 'user.deletion.request': return { label: '申请注销', tone: 'danger', icon: 'trash' }
    case 'user.deletion.restore': return { label: '恢复账号', tone: 'ok', icon: 'rotate' }
    case 'support.reply': return { label: '客服回复', tone: 'accent', icon: 'send' }
    case 'support.read': return { label: '客服已读', tone: 'neutral', icon: 'check' }
    default: return { label: action || '操作', tone: 'neutral', icon: 'activity' }
  }
}

function displayName(user) {
  const name = String(user?.name ?? '').trim()
  return name || '未设置昵称'
}

function firstGrapheme(text) {
  const s = String(text ?? '').trim()
  if (!s) return '?'
  try {
    const seg = new Intl.Segmenter(undefined, { granularity: 'grapheme' })
    const first = seg.segment(s)[Symbol.iterator]().next().value
    return first?.segment || s[0]
  } catch (_) {
    return Array.from(s)[0] || '?'
  }
}

function initialsFor(user) {
  const name = String(user?.name ?? '').trim()
  if (name) {
    const words = name.split(/\s+/).filter(Boolean)
    if (words.length > 1) {
      return (firstGrapheme(words[0]) + firstGrapheme(words[words.length - 1])).toUpperCase().slice(0, 3)
    }
    const chars = Array.from(words[0])
    // A lone Latin name reads better as two letters; a Chinese given name as one.
    return (/^[A-Za-z0-9]/.test(chars[0]) ? chars.slice(0, 2).join('') : chars[0]).toUpperCase()
  }
  const email = String(user?.email ?? '').trim()
  return firstGrapheme(email).toUpperCase()
}

function shortId(value, len = 8) {
  const s = String(value ?? '')
  return s.length > len ? s.slice(0, len) + '…' : s
}

const DAY = 86_400_000

function deletionInfo(user, nowMs = Date.now()) {
  const deletion = user?.deletion
  if (!deletion) return null
  const requestedAt = DATE(deletion.requestedAt)
  const userRecoverUntil = DATE(deletion.userRecoverUntil)
  const purgeAt = DATE(deletion.purgeAt)
  if (!requestedAt || !userRecoverUntil || !purgeAt) return null
  const pending = user.status === 'pending_deletion'
  const remainingMs = Math.max(0, (pending ? userRecoverUntil.getTime() : purgeAt.getTime()) - nowMs)
  const remainDays = Math.ceil(remainingMs / DAY)
  const total = Math.max(1, purgeAt.getTime() - requestedAt.getTime())
  const progress = Math.min(1, Math.max(0, (nowMs - requestedAt.getTime()) / total))
  return {
    pending,
    remainingMs,
    remainDays,
    label: pending ? '用户恢复期' : '管理员恢复期',
    nextAt: pending ? deletion.userRecoverUntil : deletion.purgeAt,
    nextLabel: pending ? '15 天用户恢复期结束' : '60 天到期自动删除',
    hint: pending
      ? `用户在 ${formatDate(deletion.userRecoverUntil)} 之前重新登录，会自动取消注销。`
      : `用户端已注销。你可以在 ${formatDate(deletion.purgeAt)} 之前恢复账号。`,
    requestedAt: deletion.requestedAt,
    userRecoverUntil: deletion.userRecoverUntil,
    purgeAt: deletion.purgeAt,
    requestedBy: deletion.requestedBy,
    reason: deletion.reason || '',
    progress,
  }
}

function deletionRemainText(info) {
  if (!info) return ''
  if (info.remainingMs <= 0) return '即将处理'
  return `还剩 ${info.remainDays} 天`
}

function greetingFor(date = new Date()) {
  const h = date.getHours()
  if (h < 6) return '夜深了'
  if (h < 12) return '上午好'
  if (h < 18) return '下午好'
  return '晚上好'
}

/** Merge a freshly fetched page into already-loaded older messages. */
function mergeMessages(existing, incoming) {
  const map = new Map()
  for (const m of existing || []) map.set(m.id, m)
  for (const m of incoming || []) map.set(m.id, m)
  return [...map.values()].sort((a, b) => {
    const ta = new Date(a.createdAt).getTime()
    const tb = new Date(b.createdAt).getTime()
    if (ta !== tb) return ta - tb
    return String(a.id).localeCompare(String(b.id))
  })
}

function messageDayGroups(messages) {
  const groups = []
  for (const message of messages || []) {
    const key = dayKey(message.createdAt)
    let group = groups[groups.length - 1]
    if (!group || group.key !== key) {
      group = { key, createdAt: message.createdAt, items: [] }
      groups.push(group)
    }
    group.items.push(message)
  }
  return groups
}

function isDeletableStatus(status) {
  return status === 'active' || status === 'pending_deletion'
}

function canReplyTo(user) {
  return user?.accountStatus !== 'user_deleted'
}

const ERROR_MESSAGES = {
  invalid_admin_credentials: '邮箱或密码不正确。',
  admin_disabled: '这个管理员账号已被停用，请联系维护者。',
  admin_auth_required: '请先登录。',
  invalid_admin_token: '登录已过期，请重新登录。',
  invalid_admin_refresh_token: '登录已过期，请重新登录。',
  admin_forbidden: '当前管理员没有这项权限。',
  user_not_found: '没有找到这个账号，它可能已经被永久删除。',
  confirm_email_mismatch: '邮箱不一致，请重新输入这个账号的邮箱。',
  already_user_deleted: '这个账号已经进入用户端已注销阶段，只能恢复，不能再申请注销。',
  recipient_deleted: '这个用户已经注销，不能再发送客服回复。',
  invalid_message: '消息需要 1–2000 个字。',
  idempotency_conflict: '这条消息和之前的发送内容不一致，请重新发送。',
  message_not_found: '这条消息已不存在，请刷新线程。',
  invalid_before: '这一页之前的内容找不到了，请重新打开。',
  invalid_request: '请求里的某些内容不太对，请检查后再试。',
  network_error: '连不上管理服务，请检查网络后再试。',
  invalid_response: '管理服务返回了不完整的内容，请稍后再试。',
  payload_too_large: '这次提交的内容太大了。',
}

function errorCopy(error) {
  const code = String(error?.code || '')
  if (code === 'rate_limited') {
    const retry = Number(error?.retryAfter) || 0
    return retry > 0 ? `尝试次数有点多，请 ${retry} 秒后再试。` : '尝试次数有点多，请稍后再试。'
  }
  if (ERROR_MESSAGES[code]) return ERROR_MESSAGES[code]
  if (code === 'http_403') return '管理服务拒绝了这次请求（HTTP 403）。'
  if (/^http_5\d\d$/.test(code)) return '管理服务暂时出了点问题，请稍后再试。'
  const fallback = String(error?.message || '').trim()
  if (fallback && fallback.length <= 120) return fallback
  return '操作没有完成，请稍后再试。'
}

return { escapeHTML, normalizeEmail, deletionEmailError, formatDateTime, formatDate, formatShortDate, formatClock, dayKey, dayLabel, formatRelative, formatBytes, statusInfo, categoryLabel, actionInfo, displayName, firstGrapheme, initialsFor, shortId, deletionInfo, deletionRemainText, greetingFor, mergeMessages, messageDayGroups, isDeletableStatus, canReplyTo, errorCopy };
})();
const __ui = (function () {
'use strict';
// Small, dependency-free presentation helpers (inline SVG icon set).
const ICONS = {
  overview: '<rect x="3.5" y="3.5" width="7" height="7" rx="2"/><rect x="13.5" y="3.5" width="7" height="7" rx="2"/><rect x="3.5" y="13.5" width="7" height="7" rx="2"/><rect x="13.5" y="13.5" width="7" height="7" rx="2"/>',
  users: '<path d="M16 20v-1.7a3.8 3.8 0 0 0-3.8-3.8H6.8A3.8 3.8 0 0 0 3 18.3V20"/><circle cx="9.5" cy="7.5" r="3.5"/><path d="M21 20v-1.7a3.8 3.8 0 0 0-2.9-3.7M15.7 4.2a3.5 3.5 0 0 1 0 6.7"/>',
  support: '<path d="M20.5 11.5a8 8 0 0 1-11.8 7L4 20l1.5-4.5A8 8 0 1 1 20.5 11.5Z"/><path d="M8.7 11.5h.01M12.2 11.5h.01M15.8 11.5h.01"/>',
  bell: '<path d="M18 8.5a6 6 0 0 0-12 0c0 7-2.7 7-2.7 8.5h17.4C20.7 15.5 18 15.5 18 8.5Z"/><path d="M13.7 20a2 2 0 0 1-3.4 0"/>',
  audit: '<path d="M8 6h12M8 12h12M8 18h7"/><path d="M4 6h.01M4 12h.01M4 18h.01"/>',
  search: '<circle cx="10.6" cy="10.6" r="6.4"/><path d="m15.4 15.4 4.6 4.6"/>',
  chevronLeft: '<path d="m14.5 5-7 7 7 7"/>',
  chevronRight: '<path d="m9.5 5 7 7-7 7"/>',
  chevronDown: '<path d="m5 9 7 7 7-7"/>',
  refresh: '<path d="M20 7v5h-5"/><path d="M4 17v-5h5"/><path d="M6.1 7.6a7 7 0 0 1 11.4-1.3L20 9M4 15l2.5 2.7A7 7 0 0 0 18 16"/>',
  logout: '<path d="M9 20H5.5A1.5 1.5 0 0 1 4 18.5v-13A1.5 1.5 0 0 1 5.5 4H9"/><path d="m15 16 4-4-4-4M19 12H9"/>',
  shield: '<path d="M12 21s7-3.3 7-9V5.5L12 3 5 5.5V12c0 5.7 7 9 7 9Z"/><path d="m9 11.8 2 2 4-4.2"/>',
  trash: '<path d="M4 7h16M9 7V4.5h6V7M6.5 7l.8 12.5h9.4L17.5 7M10 11v5M14 11v5"/>',
  rotate: '<path d="M4 8v5h5"/><path d="M5.4 12.5A7 7 0 1 1 8 18.2"/>',
  check: '<path d="m5 12.5 4.3 4.3L19 6.8"/>',
  close: '<path d="m6 6 12 12M18 6 6 18"/>',
  send: '<path d="m21 3-7.2 18-4-7.3L3 9.8 21 3Z"/><path d="M9.8 13.7 21 3"/>',
  alert: '<path d="M10.3 3.8 2.6 17.3A2 2 0 0 0 4.3 20h15.4a2 2 0 0 0 1.7-2.7L13.7 3.8a2 2 0 0 0-3.4 0Z"/><path d="M12 9v4.5M12 17h.01"/>',
  info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v5M12 8h.01"/>',
  mail: '<rect x="3" y="5" width="18" height="14" rx="2.5"/><path d="m3.5 7 8.5 6 8.5-6"/>',
  clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7.5V12l3 2"/>',
  cloud: '<path d="M7.2 18h10.3a4 4 0 0 0 .8-7.9 6 6 0 0 0-11.5 1.5A3.3 3.3 0 0 0 7.2 18Z"/>',
  arrowLeft: '<path d="M20 12H4M10 6l-6 6 6 6"/>',
  arrowRight: '<path d="M4 12h16M14 6l6 6-6 6"/>',
  eye: '<path d="M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12Z"/><circle cx="12" cy="12" r="2.8"/>',
  eyeOff: '<path d="M3 3l18 18M10.6 6A11.6 11.6 0 0 1 12 5.5c6 0 9.5 6.5 9.5 6.5a16 16 0 0 1-3.2 4.1M6.2 7.1A15.7 15.7 0 0 0 2.5 12S6 18.5 12 18.5a9.7 9.7 0 0 0 4-.9M10 10a2.8 2.8 0 0 0 4 4"/>',
  lock: '<rect x="4.5" y="10" width="15" height="11" rx="2.5"/><path d="M8 10V7.5a4 4 0 0 1 8 0V10M12 14v3"/>',
  sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2.5v2M12 19.5v2M4.6 4.6 6 6M18 18l1.4 1.4M2.5 12h2M19.5 12h2M4.6 19.4 6 18M18 6l1.4-1.4"/>',
  activity: '<path d="M3 12h4l2.2-5 4.2 10 2.4-5H21"/>',
  arrowUpRight: '<path d="M7 17 17 7M8 7h9v9"/>',
  external: '<path d="M14 4h6v6M20 4 10 14"/><path d="M18 13v5a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h5"/>',
  sparkle: '<path d="M12 2.8c.6 5.2 3.9 8.5 9.2 9.2-5.3.6-8.6 4-9.2 9.2-.6-5.2-3.9-8.6-9.2-9.2 5.3-.7 8.6-4 9.2-9.2Z"/>',
}

function icon(name, size = 18, extraClass = '') {
  const body = ICONS[name] || ICONS.info
  return `<svg class="icon ${extraClass}" width="${Number(size)}" height="${Number(size)}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" focusable="false">${body}</svg>`
}

function brandMark(size = 40) {
  return `<img class="brand-mark" src="assets/admin-mark.svg" width="${size}" height="${size}" alt="" decoding="async">`
}

return { icon, brandMark };
})();
(function () {
'use strict';
const { AdminApi, DEFAULT_API_BASE, normalizeBase } = __api;
const { escapeHTML: esc, deletionEmailError, formatDateTime, formatDate, formatRelative, formatClock, formatBytes, statusInfo, categoryLabel, actionInfo, displayName, initialsFor, shortId, deletionInfo, deletionRemainText, greetingFor, mergeMessages, messageDayGroups, canReplyTo, errorCopy, dayLabel } = __format;
const { icon, brandMark } = __ui;
// The Android launcher gets a Material 3 Expressive shell (docked navigation,
// tonal indicators, ripple + native haptics). iOS and Windows keep the
// existing Apple-inspired shell, so every new style is gated by this marker.
const ANDROID_UI = /Android/i.test(navigator.userAgent || '')
if (ANDROID_UI) document.documentElement.dataset.lumiPlatform = 'android'

// ─────────────────────────────────────────────────────────────────────────────
// Setup & state. No secrets live in this file. Admin credentials are only read
// from the login form at runtime and tokens are scoped to the API origin.

const config = window.LUMI_ADMIN_CONFIG || {}
const urlParams = new URLSearchParams(window.location.search)
const API_BASE = normalizeBase(urlParams.get('api') || config.apiBase || DEFAULT_API_BASE)
const API_OVERRIDE = API_BASE !== normalizeBase(DEFAULT_API_BASE)
const api = new AdminApi({ baseUrl: API_BASE })
const appEl = document.getElementById('app')
const modalRoot = document.getElementById('modal-root')
const toastRoot = document.getElementById('toasts')

const PAGE_SIZE = 25
const NAV = [
  { name: 'overview', label: '概览', icon: 'overview', href: '#/overview' },
  { name: 'users', label: '用户', icon: 'users', href: '#/users' },
  { name: 'support', label: '客服', icon: 'support', href: '#/support' },
  { name: 'notifications', label: '通知', icon: 'bell', href: '#/notifications', badge: true },
  { name: 'audit', label: '审计', icon: 'audit', href: '#/audit' },
]
const STATUS_FILTERS = [
  { value: 'all', label: '全部' },
  { value: 'active', label: '正常' },
  { value: 'pending_deletion', label: '用户恢复期' },
  { value: 'user_deleted', label: '管理员恢复期' },
]
const SORTS = [
  { value: '-createdAt', label: '最新注册' },
  { value: 'createdAt', label: '最早注册' },
  { value: '-lastSeenAt', label: '最近活跃' },
  { value: 'lastSeenAt', label: '最久未活跃' },
]
const AUDIT_ACTIONS = [
  { value: '', label: '全部动作' },
  { value: 'user.deletion.request', label: '申请注销' },
  { value: 'user.deletion.restore', label: '恢复账号' },
  { value: 'support.reply', label: '客服回复' },
  { value: 'support.read', label: '客服已读' },
]

function emptyUser() {
  return { id: null, data: null, audit: null, loading: false, error: null, auditError: null, auditLoading: false, seq: 0 }
}
function emptyThread(userId = null) {
  return {
    userId, data: null, loading: false, error: null, loadingOlder: false,
    olderError: '', draft: '', sending: false, pending: null, composeError: '',
    markInFlight: false, seq: 0, scrollBottom: false, restoreScroll: null,
  }
}
function initialViewState() {
  return {
    summary: { data: null, loading: false, error: null },
    overviewAudit: { data: null, loading: false, error: null },
    users: { items: [], total: 0, limit: PAGE_SIZE, offset: 0, query: '', draft: '', status: 'all', sort: '-createdAt', page: 1, loading: false, error: null, seq: 0, debounce: null },
    user: emptyUser(),
    support: { items: [], total: 0, limit: PAGE_SIZE, offset: 0, filter: 'all', query: '', draft: '', page: 1, loading: false, error: null, seq: 0, debounce: null },
    thread: emptyThread(),
    notifications: { items: [], unreadCount: 0, filter: 'all', loading: false, error: null, busy: false, busyId: null, busyKind: '', seq: 0 },
    audit: { items: [], total: 0, limit: PAGE_SIZE, offset: 0, page: 1, action: '', targetUserId: '', loading: false, error: null, seq: 0 },
    overviewSeq: 0,
  }
}

const state = {
  ...initialViewState(),
  session: null,
  route: parseRoute(),
  lastAnimatedRoute: '',
  admin: api.session?.admin || null,
  login: { email: '', password: '', remember: false, showPassword: false, busy: false, error: '', notice: '' },
  dialog: null,
  serverOffset: 0,
  wantTop: true,
  focusAfterRender: null,
  returnFocus: null,
  pollBusy: false,
  lastNetworkNoticeAt: 0,
  summarySeq: 0,
}

const now = () => Date.now() + state.serverOffset
const nowDate = () => new Date(now())

// ─────────────────────────────────────────────────────────────────────────────
// Routing

function parseRoute() {
  let raw = location.hash.replace(/^#\/?/, '')
  if (!raw || raw === 'main-content') raw = 'overview'
  const qIndex = raw.indexOf('?')
  const path = qIndex >= 0 ? raw.slice(0, qIndex) : raw
  let query = new URLSearchParams(qIndex >= 0 ? raw.slice(qIndex + 1) : '')
  let parts = path.split('/').filter(Boolean).map((p) => { try { return decodeURIComponent(p) } catch (_) { return p } })
  let name = parts[0] || 'overview'
  let userId = null
  if (name === 'users' && parts[1]) { name = 'user'; userId = parts[1] }
  else if (name === 'support' && parts[1]) { name = 'support-thread'; userId = parts[1] }
  if (!['overview', 'users', 'user', 'support', 'support-thread', 'notifications', 'audit'].includes(name)) {
    name = 'overview'; userId = null
  }
  return { name, userId, params: query }
}

function validPage(value) {
  const n = Number.parseInt(value, 10)
  return Number.isFinite(n) && n > 0 ? n : 1
}
function validStatus(value) {
  return STATUS_FILTERS.some((f) => f.value === value) ? value : 'all'
}
function validSort(value) {
  return SORTS.some((f) => f.value === value) ? value : '-createdAt'
}
function validAction(value) {
  return AUDIT_ACTIONS.some((a) => a.value === value) ? value : ''
}

function queryString(params) {
  const q = new URLSearchParams()
  for (const [key, value] of Object.entries(params)) {
    if (value === undefined || value === null || value === '') continue
    q.set(key, String(value))
  }
  const out = q.toString()
  return out ? '?' + out : ''
}

function updateHash(hash) {
  if (location.hash === hash) return false
  history.replaceState(null, '', hash)
  return true
}

function usersRoute(patch = {}) {
  const next = { query: state.users.query, status: state.users.status, sort: state.users.sort, page: state.users.page, ...patch }
  const params = {
    query: next.query?.trim() || '',
    status: next.status !== 'all' ? next.status : '',
    sort: next.sort !== '-createdAt' ? next.sort : '',
    page: Number(next.page) > 1 ? String(next.page) : '',
  }
  state.wantTop = true
  updateHash('#/users' + queryString(params))
  return handleRoute()
}
function supportRoute(patch = {}) {
  const next = { filter: state.support.filter, query: state.support.query, page: state.support.page, ...patch }
  const params = {
    filter: next.filter === 'unread' ? 'unread' : '',
    query: next.query?.trim() || '',
    page: Number(next.page) > 1 ? String(next.page) : '',
  }
  state.wantTop = true
  updateHash('#/support' + queryString(params))
  return handleRoute()
}
function notificationsRoute(patch = {}) {
  const next = { filter: state.notifications.filter, ...patch }
  updateHash('#/notifications' + queryString({ unread: next.filter === 'unread' ? '1' : '' }))
  return handleRoute()
}
function auditRoute(patch = {}) {
  const next = { action: state.audit.action, targetUserId: state.audit.targetUserId, page: state.audit.page, ...patch }
  const params = {
    action: next.action || '',
    targetUserId: next.targetUserId || '',
    page: Number(next.page) > 1 ? String(next.page) : '',
  }
  state.wantTop = true
  updateHash('#/audit' + queryString(params))
  return handleRoute()
}

function prepareRoute(route) {
  clearTimeout(state.users.debounce); state.users.debounce = null
  clearTimeout(state.support.debounce); state.support.debounce = null
  state.wantTop = true
  state.focusAfterRender = null
  state.dialog = null
  if (route.name === 'overview') {
    state.summary.loading = true
    state.summary.error = null
    state.overviewAudit = { data: null, loading: true, error: null }
  } else if (route.name === 'users') {
    state.users.query = (route.params.get('query') || '').trim()
    state.users.draft = state.users.query
    state.users.status = validStatus(route.params.get('status') || '')
    state.users.sort = validSort(route.params.get('sort') || '')
    state.users.page = validPage(route.params.get('page'))
    state.users.items = []; state.users.total = 0; state.users.offset = 0
    state.users.loading = true; state.users.error = null; state.users.seq += 1
  } else if (route.name === 'user') {
    state.user = { ...emptyUser(), id: route.userId, loading: true, seq: state.user.seq + 1 }
  } else if (route.name === 'support') {
    state.support.filter = route.params.get('filter') === 'unread' ? 'unread' : 'all'
    state.support.query = (route.params.get('query') || '').trim()
    state.support.draft = state.support.query
    state.support.page = validPage(route.params.get('page'))
    state.support.items = []; state.support.total = 0; state.support.offset = 0
    state.support.loading = true; state.support.error = null; state.support.seq += 1
  } else if (route.name === 'support-thread') {
    state.thread = { ...emptyThread(route.userId), loading: true, seq: state.thread.seq + 1 }
  } else if (route.name === 'notifications') {
    state.notifications.filter = route.params.get('unread') === '1' ? 'unread' : 'all'
    state.notifications.items = []; state.notifications.unreadCount = 0
    state.notifications.loading = true; state.notifications.error = null; state.notifications.seq += 1
  } else if (route.name === 'audit') {
    state.audit.action = validAction(route.params.get('action') || '')
    state.audit.targetUserId = route.params.get('targetUserId') || ''
    state.audit.page = validPage(route.params.get('page'))
    state.audit.items = []; state.audit.total = 0; state.audit.offset = 0
    state.audit.loading = true; state.audit.error = null; state.audit.seq += 1
  }
}

async function handleRoute() {
  const route = parseRoute()
  state.route = route
  if (!api.isSignedIn) { state.admin = null; render(); return }
  state.admin = api.session?.admin || state.admin
  prepareRoute(route)
  render()
  await loadForRoute(route)
}

async function loadForRoute(route) {
  if (route.name === 'overview') {
    await Promise.allSettled([loadSummary(), loadOverviewAudit()])
    return
  }
  // A reload/deep link to any other route still needs summary: the nav badge
  // and the user/support counters are rendered from it, not from the list API.
  const jobs = [loadSummary({ silent: !!state.summary.data })]
  if (route.name === 'users') jobs.push(loadUsers())
  else if (route.name === 'user') jobs.push(loadUserDetail())
  else if (route.name === 'support') jobs.push(loadSupport())
  else if (route.name === 'support-thread') jobs.push(loadThread())
  else if (route.name === 'notifications') jobs.push(loadNotifications())
  else if (route.name === 'audit') jobs.push(loadAudit())
  await Promise.allSettled(jobs)
}

async function onHashChange() {
  if (!api.isSignedIn) { render(); return }
  const startHash = location.hash
  await handleRoute()
  if (!api.isSignedIn || location.hash !== startHash) return
  const focused = document.activeElement
  if (!focused || focused === document.body) document.getElementById('main-content')?.focus({ preventScroll: true })
}

// ─────────────────────────────────────────────────────────────────────────────
// Render entry points; all user-provided text goes through esc().

function captureFocus() {
  const el = document.activeElement
  if (!(el instanceof HTMLElement) || !el.dataset.focusKey) return null
  return {
    key: el.dataset.focusKey,
    start: typeof el.selectionStart === 'number' ? el.selectionStart : null,
    end: typeof el.selectionEnd === 'number' ? el.selectionEnd : null,
  }
}

function findFocusable(key) {
  if (!key) return null
  return [...document.querySelectorAll('[data-focus-key]')].find((el) => el.dataset.focusKey === key) || null
}

function render() {
  const active = captureFocus()
  const scrollY = window.scrollY
  const previousChatTop = document.querySelector('[data-chat-log]')?.scrollTop ?? null

  if (!api.isSignedIn) {
    state.admin = null
    state.lastAnimatedRoute = ''
    appEl.innerHTML = loginHTML()
    appEl.inert = false
    modalRoot.innerHTML = ''
    document.body.classList.remove('dialog-open')
    document.title = '登录 · 拾光 Lumi 管理台'
    state.dialog = null
  } else {
    state.admin = api.session?.admin || state.admin
    appEl.innerHTML = shellHTML()
    const routeKey = `${state.route.name}:${state.route.userId || ''}`
    if (routeKey !== state.lastAnimatedRoute) {
      appEl.querySelector('.workspace')?.classList.add('is-arriving')
      appEl.querySelector('.bottom-nav')?.classList.add('is-nav-arriving')
      state.lastAnimatedRoute = routeKey
    }
    modalRoot.innerHTML = state.dialog ? dialogHTML() : ''
    appEl.inert = !!state.dialog
    document.body.classList.toggle('dialog-open', !!state.dialog)
    document.title = `${routeTitle(state.route)} · 拾光 Lumi 管理台`
  }

  if (state.wantTop) {
    window.scrollTo(0, 0)
    state.wantTop = false
  } else {
    window.scrollTo(0, scrollY)
  }

  let focusLost = false
  if (active) {
    const next = findFocusable(active.key)
    if (next && !next.disabled && !next.hidden) {
      next.focus({ preventScroll: true })
      if (active.start !== null && typeof next.setSelectionRange === 'function') {
        try { next.setSelectionRange(active.start, active.end) } catch (_) {}
      }
    } else if (!next) focusLost = true
  }

  const wantedFocus = state.focusAfterRender
  state.focusAfterRender = null
  let explicitFocus = false
  if (wantedFocus) {
    const next = findFocusable(wantedFocus)
    if (next && !next.disabled && !next.hidden) {
      next.focus({ preventScroll: true })
      explicitFocus = true
    } else focusLost = true
  }
  // A control that disappeared after its action (a cleared filter, consumed
  // notification, etc.) must not drop keyboard focus onto <body>. In a normal
  // page (not behind a dialog) fall back to the main content landmark.
  if (!explicitFocus && focusLost && !state.dialog) {
    const nowFocused = document.activeElement
    if (!nowFocused || nowFocused === document.body) document.getElementById('main-content')?.focus({ preventScroll: true })
  }

  postRender(previousChatTop)
}

function postRender(previousChatTop) {
  if (!api.isSignedIn) return
  if (state.route.name === 'support-thread') {
    const log = document.querySelector('[data-chat-log]')
    if (log && state.thread.scrollBottom) {
      log.scrollTop = log.scrollHeight
      state.thread.scrollBottom = false
    }
    if (log && state.thread.restoreScroll) {
      const { fromHeight, fromTop } = state.thread.restoreScroll
      log.scrollTop = fromTop + (log.scrollHeight - fromHeight)
      state.thread.restoreScroll = null
    } else if (log && previousChatTop !== null) {
      // A full re-render replaces the scroll container. Keep the reader's
      // place for polls / mark-read updates unless a flow asked to scroll.
      log.scrollTop = previousChatTop
    }
  }
}

function updateChrome() {
  const n = Number(state.summary.data?.support?.unreadMessages) || 0
  document.querySelectorAll('[data-unread-badge]').forEach((el) => {
    el.textContent = n > 99 ? '99+' : String(n)
    el.hidden = n <= 0
  })
  document.querySelectorAll('[data-bell-dot]').forEach((el) => { el.hidden = n <= 0 })
}

function routeTitle(route) {
  switch (route.name) {
    case 'overview': return '概览'
    case 'users': return '用户'
    case 'user': return '用户详情'
    case 'support': return '客服'
    case 'support-thread': return '客服会话'
    case 'notifications': return '通知'
    case 'audit': return '操作审计'
    default: return '概览'
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Toasts & transient errors

let toastSerial = 0
function showToast(message, tone = 'info') {
  if (!toastRoot) return
  const el = document.createElement('div')
  el.className = `toast toast-${tone}`
  el.setAttribute('role', tone === 'error' ? 'alert' : 'status')
  const iconName = tone === 'error' ? 'alert' : tone === 'success' ? 'check' : 'info'
  el.innerHTML = icon(iconName, 17)
  const span = document.createElement('span')
  span.className = 'toast-copy'
  span.textContent = message
  el.appendChild(span)
  const close = document.createElement('button')
  close.type = 'button'
  close.className = 'toast-close'
  close.setAttribute('aria-label', '关闭提示')
  close.innerHTML = icon('close', 14)
  close.addEventListener('click', () => dismissToast(el))
  el.appendChild(close)
  toastRoot.appendChild(el)
  while (toastRoot.children.length > 3) toastRoot.firstElementChild?.remove()
  const serial = ++toastSerial
  setTimeout(() => { if (serial <= toastSerial) dismissToast(el) }, 4800)
}

function dismissToast(el) {
  if (!el || !el.isConnected) return
  el.classList.add('is-leaving')
  setTimeout(() => el.remove(), 180)
}

function reportTransient(error) {
  if (!error || error.relogin) return
  const nowMs = Date.now()
  if (nowMs - state.lastNetworkNoticeAt < 12_000) return
  state.lastNetworkNoticeAt = nowMs
  showToast(errorCopy(error), 'error')
}

// ─────────────────────────────────────────────────────────────────────────────
// Auth lifecycle

function resetDataState() {
  const login = state.login
  const seqs = {
    summary: state.summarySeq, overview: state.overviewSeq, users: state.users.seq,
    user: state.user.seq, support: state.support.seq, thread: state.thread.seq,
    notifications: state.notifications.seq, audit: state.audit.seq,
  }
  Object.assign(state, initialViewState())
  state.login = login
  state.serverOffset = 0
  // Never let a response from the previous session match the next session's
  // sequence number: move every counter forward instead of resetting to zero.
  state.summarySeq = seqs.summary + 1
  state.overviewSeq = seqs.overview + 1
  state.users.seq = seqs.users + 1
  state.user.seq = seqs.user + 1
  state.support.seq = seqs.support + 1
  state.thread.seq = seqs.thread + 1
  state.notifications.seq = seqs.notifications + 1
  state.audit.seq = seqs.audit + 1
}

function handleAuthLost(error) {
  if (!api.isSignedIn && !state.admin) return
  const previousEmail = state.admin?.email || state.login.email || ''
  api.clearSession()
  state.admin = null
  state.session = null
  state.dialog = null
  state.login = {
    ...state.login, email: previousEmail, password: '', busy: false, showPassword: false,
    remember: false, error: '', notice: errorCopy(error) || '登录已过期，请重新登录。',
  }
  state.wantTop = true
  resetDataState()
  state.focusAfterRender = 'login-email'
  render()
}

function applyLoginState(patch) {
  Object.assign(state.login, patch)
}

async function submitLogin() {
  if (state.login.busy) return
  const email = state.login.email.trim()
  const password = state.login.password
  if (!email) { state.login.error = '请输入管理员邮箱。'; state.focusAfterRender = 'login-email'; render(); return }
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) { state.login.error = '邮箱格式看起来不太对。'; state.focusAfterRender = 'login-email'; render(); return }
  if (!password) { state.login.error = '请输入密码。'; state.focusAfterRender = 'login-password'; render(); return }
  state.login.busy = true
  state.login.error = ''
  state.login.notice = ''
  render()
  try {
    await api.login(email, password, { remember: state.login.remember })
    state.admin = api.session?.admin || null
    state.login = { email, password: '', remember: state.login.remember, showPassword: false, busy: false, error: '', notice: '' }
    resetDataState()
    state.login = { email, password: '', remember: state.login.remember, showPassword: false, busy: false, error: '', notice: '' }
    if (location.hash !== '#/overview') history.replaceState(null, '', '#/overview')
    state.wantTop = true
    await handleRoute()
    if (!document.activeElement || document.activeElement === document.body) {
      document.getElementById('main-content')?.focus({ preventScroll: true })
    }
  } catch (error) {
    state.login.busy = false
    state.login.error = error.relogin ? '登录已过期，请重新登录。' : errorCopy(error)
    state.focusAfterRender = 'login-password'
    render()
  }
}

async function logout() {
  if (!api.isSignedIn) return
  const previousEmail = state.admin?.email || ''
  try {
    await api.logout()
  } catch (error) {
    if (!error?.relogin) showToast('已从这台设备退出；未能通知服务器结束会话。', 'error')
  } finally {
    api.clearSession()
  }
  state.admin = null
  state.session = null
  state.dialog = null
  state.login = { email: previousEmail, password: '', remember: false, showPassword: false, busy: false, error: '', notice: '已安全退出。' }
  state.wantTop = true
  resetDataState()
  history.replaceState(null, '', '#/overview')
  state.focusAfterRender = 'login-email'
  render()
}

// ─────────────────────────────────────────────────────────────────────────────
// Loading functions

function isSameJson(a, b) {
  return JSON.stringify(a) === JSON.stringify(b)
}

async function loadSummary({ silent = false } = {}) {
  const seq = ++state.summarySeq
  if (!silent) { state.summary.loading = true; state.summary.error = null }
  try {
    const data = await api.summary()
    if (seq !== state.summarySeq) return
    const prev = state.summary.data
    // serverTime changes on every poll. It must not re-render the whole view
    // (and discard focus) when all visible counts stayed the same.
    const comparable = (value) => value ? { ...value, serverTime: undefined } : value
    const changed = !isSameJson(comparable(data), comparable(prev))
    state.summary.data = data
    state.summary.loading = false
    state.summary.error = null
    if (data?.serverTime) {
      const offset = Date.parse(data.serverTime) - Date.now()
      if (Number.isFinite(offset)) state.serverOffset = offset
    }
    updateChrome()
    if (state.route.name === 'overview' && (changed || !silent)) render()
    else if (changed && (state.route.name === 'users' || state.route.name === 'support')) render()
  } catch (error) {
    if (seq !== state.summarySeq) return
    if (error?.relogin) { handleAuthLost(error); return }
    state.summary.loading = false
    if (state.summary.data) {
      if (silent) reportTransient(error)
      else { showToast(errorCopy(error), 'error'); render() }
    } else {
      state.summary.error = error
      render()
    }
  }
}

async function loadOverviewAudit({ silent = false } = {}) {
  const seq = state.overviewSeq + 1
  state.overviewSeq = seq
  if (!silent) { state.overviewAudit.loading = true; state.overviewAudit.error = null }
  try {
    const data = await api.listAuditLogs({ limit: 5, offset: 0 })
    if (seq !== state.overviewSeq) return
    const changed = !isSameJson(data, state.overviewAudit.data)
    state.overviewAudit.data = data
    state.overviewAudit.loading = false
    state.overviewAudit.error = null
    if (state.route.name === 'overview' && (changed || !silent)) render()
  } catch (error) {
    if (seq !== state.overviewSeq) return
    if (error?.relogin) { handleAuthLost(error); return }
    state.overviewAudit.loading = false
    if (state.overviewAudit.data) { if (silent) reportTransient(error) }
    else { state.overviewAudit.error = error; render() }
  }
}

async function loadUsers({ silent = false } = {}) {
  const seq = state.users.seq
  if (!state.users.items.length) state.users.loading = true
  try {
    const data = await api.listUsers({
      query: state.users.query || '', status: state.users.status, sort: state.users.sort,
      limit: PAGE_SIZE, offset: (state.users.page - 1) * PAGE_SIZE,
    })
    if (seq !== state.users.seq || state.route.name !== 'users') return
    const changed = !isSameJson(data.items, state.users.items)
    state.users.items = data.items || []
    state.users.total = Number(data.total) || 0
    state.users.limit = Number(data.limit) || PAGE_SIZE
    state.users.offset = Number(data.offset) || 0
    state.users.loading = false
    state.users.error = null
    const lastUsersPage = Math.max(1, Math.ceil(state.users.total / state.users.limit))
    if (state.users.page > lastUsersPage) { await usersRoute({ page: lastUsersPage }); return }
    if (changed || !silent) render()
  } catch (error) {
    if (seq !== state.users.seq) return
    if (error?.relogin) { handleAuthLost(error); return }
    state.users.loading = false
    if (state.users.items.length) { reportTransient(error); render() }
    else { state.users.error = error; render() }
  }
}

async function loadUserDetail({ silent = false } = {}) {
  const id = state.user.id
  const seq = state.user.seq
  if (!id) return
  if (!state.user.data) state.user.loading = true
  try {
    const data = await api.getUser(id)
    if (seq !== state.user.seq || state.route.name !== 'user') return
    const changed = !isSameJson(data, state.user.data)
    state.user.data = data
    state.user.loading = false
    state.user.error = null
    if (!silent) { state.user.auditLoading = true; state.user.auditError = null }
    if (changed || !silent) render()
    await loadUserAudit({ silent })
  } catch (error) {
    if (seq !== state.user.seq) return
    if (error?.relogin) { handleAuthLost(error); return }
    state.user.loading = false
    if (state.user.data) { reportTransient(error); render() }
    else { state.user.error = error; render() }
  }
}

async function loadUserAudit({ silent = false } = {}) {
  const id = state.user.id
  const seq = state.user.seq
  if (!id) return
  if (!silent) { state.user.auditLoading = true; state.user.auditError = null }
  try {
    const data = await api.listAuditLogs({ targetUserId: id, limit: 5, offset: 0 })
    if (seq !== state.user.seq || state.route.name !== 'user') return
    const changed = !isSameJson(data, state.user.audit)
    state.user.audit = data
    state.user.auditLoading = false
    state.user.auditError = null
    if (changed || !silent) render()
  } catch (error) {
    if (seq !== state.user.seq) return
    if (error?.relogin) { handleAuthLost(error); return }
    state.user.auditLoading = false
    if (state.user.audit) { if (silent) reportTransient(error) }
    else { state.user.auditError = error; render() }
  }
}

async function loadSupport({ silent = false } = {}) {
  const seq = state.support.seq
  if (!state.support.items.length) state.support.loading = true
  try {
    const data = await api.listThreads({
      filter: state.support.filter, query: state.support.query || '', limit: PAGE_SIZE,
      offset: (state.support.page - 1) * PAGE_SIZE,
    })
    if (seq !== state.support.seq || state.route.name !== 'support') return
    const changed = !isSameJson(data.items, state.support.items)
    state.support.items = data.items || []
    state.support.total = Number(data.total) || 0
    state.support.limit = Number(data.limit) || PAGE_SIZE
    state.support.offset = Number(data.offset) || 0
    state.support.loading = false
    state.support.error = null
    const lastSupportPage = Math.max(1, Math.ceil(state.support.total / state.support.limit))
    if (state.support.page > lastSupportPage) { await supportRoute({ page: lastSupportPage }); return }
    if (changed || !silent) render()
  } catch (error) {
    if (seq !== state.support.seq) return
    if (error?.relogin) { handleAuthLost(error); return }
    state.support.loading = false
    if (state.support.items.length) { reportTransient(error); render() }
    else { state.support.error = error; render() }
  }
}

async function loadThread({ silent = false } = {}) {
  const userId = state.thread.userId
  const seq = state.thread.seq
  if (!userId) return
  if (!state.thread.data) state.thread.loading = true
  const oldLog = document.querySelector('[data-chat-log]')
  const nearBottomBefore = !oldLog || (oldLog.scrollHeight - oldLog.scrollTop - oldLog.clientHeight) < 72
  try {
    const raw = await api.getThread(userId, { limit: 50 })
    if (seq !== state.thread.seq || state.route.name !== 'support-thread') return
    let data = raw
    const prev = state.thread.data
    if (silent && prev?.messages?.length) {
      data = { ...raw, messages: mergeMessages(prev.messages, raw.messages || []), hasMore: prev.hasMore }
    }
    const changed = !isSameJson(data, prev)
    state.thread.data = data
    state.thread.loading = false
    state.thread.error = null
    if (changed || !silent) {
      state.thread.scrollBottom = !silent || nearBottomBefore
      render()
      if (silent) {
        const nextLast = raw.messages?.[raw.messages.length - 1]?.id
        const prevLast = prev?.messages?.[prev.messages.length - 1]?.id
        if (nextLast && nextLast !== prevLast && !nearBottomBefore) showToast('收到一条新的客服消息。', 'info')
      }
    }
    await markThreadReadIfNeeded()
  } catch (error) {
    if (seq !== state.thread.seq) return
    if (error?.relogin) { handleAuthLost(error); return }
    state.thread.loading = false
    if (state.thread.data) { reportTransient(error); render() }
    else { state.thread.error = error; render() }
  }
}

async function markThreadReadIfNeeded() {
  const thread = state.thread
  const data = thread.data
  if (!data || state.route.name !== 'support-thread' || state.route.userId !== thread.userId) return
  if (!(Number(data.unreadForAdmin) > 0) || !Array.isArray(data.messages) || !data.messages.length) return
  if (thread.markInFlight) return
  thread.markInFlight = true
  const seq = thread.seq
  const latest = data.messages[data.messages.length - 1]
  try {
    const result = await api.markThreadRead(thread.userId, latest.id)
    if (seq !== thread.seq || state.thread.userId !== thread.userId) return
    state.thread.data.unreadForAdmin = Number(result?.unreadForAdmin) || 0
    if (state.support.items.length) {
      state.support.items = state.support.items.map((item) => item.userId === thread.userId ? { ...item, unreadForAdmin: 0 } : item)
    }
    await refreshSummaryAndUnread()
    render()
  } catch (error) {
    if (error?.relogin) { handleAuthLost(error); return }
    // Read marking is helpful but not worth clearing the conversation for.
    reportTransient(error)
  } finally {
    state.thread.markInFlight = false
  }
}

async function loadOlderMessages() {
  const thread = state.thread
  const data = thread.data
  if (!data || !data.hasMore || thread.loadingOlder) return
  const first = data.messages?.[0]
  if (!first) return
  const oldLog = document.querySelector('[data-chat-log]')
  const saved = { fromHeight: oldLog ? oldLog.scrollHeight : 0, fromTop: oldLog ? oldLog.scrollTop : 0 }
  thread.loadingOlder = true
  thread.olderError = ''
  thread.scrollBottom = false
  thread.restoreScroll = saved
  render()
  try {
    const raw = await api.getThread(thread.userId, { limit: 50, before: first.id })
    if (state.thread.userId !== thread.userId) return
    state.thread.data = {
      ...data,
      messages: mergeMessages(raw.messages || [], data.messages || []),
      hasMore: !!raw.hasMore,
      unreadForAdmin: raw.unreadForAdmin ?? data.unreadForAdmin,
    }
    state.thread.loadingOlder = false
    state.thread.restoreScroll = saved
    render()
  } catch (error) {
    if (error?.relogin) { handleAuthLost(error); return }
    state.thread.loadingOlder = false
    state.thread.olderError = error
    state.thread.restoreScroll = saved
    render()
  }
}

async function sendReply() {
  const thread = state.thread
  const data = thread.data
  if (!thread.userId || !data || thread.sending) return
  if (!canReplyTo(data.user)) {
    thread.composeError = '这个用户已进入用户端注销阶段，不能再发送客服回复。'
    render()
    return
  }
  const text = String(thread.draft || '').trim()
  if (!text) {
    thread.composeError = '写点什么再发送。'
    state.focusAfterRender = 'thread-composer'
    render()
    return
  }
  if (text.length > 2000) {
    thread.composeError = '消息最多 2000 个字，请精简后再发送。'
    render()
    return
  }
  if (!thread.pending || thread.pending.userId !== thread.userId || thread.pending.text !== text) {
    thread.pending = { userId: thread.userId, text, id: newClientId() }
  }
  const pending = thread.pending
  thread.sending = true
  thread.composeError = ''
  render()
  try {
    const result = await api.replyThread(thread.userId, { text: pending.text, clientMessageId: pending.id })
    if (state.thread.userId !== thread.userId) return
    const t = state.thread
    t.sending = false
    t.pending = null
    t.draft = ''
    t.composeError = ''
    if (result?.message) t.data.messages = mergeMessages(t.data.messages || [], [result.message])
    if (result?.unreadForAdmin != null) t.data.unreadForAdmin = Number(result.unreadForAdmin) || 0
    t.scrollBottom = true
    await refreshSummaryAndUnread()
    render()
    showToast('回复已发送，用户会收到站内通知。', 'success')
  } catch (error) {
    if (error?.relogin) { handleAuthLost(error); return }
    state.thread.sending = false
    state.thread.composeError = errorCopy(error)
    if (error?.code === 'recipient_deleted') {
      state.thread.data = { ...state.thread.data, user: { ...state.thread.data.user, accountStatus: 'user_deleted' } }
    }
    state.focusAfterRender = 'thread-composer'
    render()
  }
}

async function loadNotifications({ silent = false } = {}) {
  const seq = state.notifications.seq
  if (!state.notifications.items.length) state.notifications.loading = true
  try {
    const data = await api.listNotifications({
      limit: 30, ...(state.notifications.filter === 'unread' ? { unreadOnly: 'true' } : {}),
    })
    if (seq !== state.notifications.seq || state.route.name !== 'notifications') return
    const changed = !isSameJson(data, { items: state.notifications.items, unreadCount: state.notifications.unreadCount })
    state.notifications.items = data.items || []
    state.notifications.unreadCount = Number(data.unreadCount) || 0
    state.notifications.loading = false
    state.notifications.error = null
    if (changed || !silent) render()
  } catch (error) {
    if (seq !== state.notifications.seq) return
    if (error?.relogin) { handleAuthLost(error); return }
    state.notifications.loading = false
    if (state.notifications.items.length) { reportTransient(error); render() }
    else { state.notifications.error = error; render() }
  }
}

async function loadAudit({ silent = false } = {}) {
  const seq = state.audit.seq
  if (!state.audit.items.length) state.audit.loading = true
  try {
    const data = await api.listAuditLogs({
      limit: PAGE_SIZE, offset: (state.audit.page - 1) * PAGE_SIZE,
      ...(state.audit.action ? { action: state.audit.action } : {}),
      ...(state.audit.targetUserId ? { targetUserId: state.audit.targetUserId } : {}),
    })
    if (seq !== state.audit.seq || state.route.name !== 'audit') return
    const changed = !isSameJson(data.items, state.audit.items)
    state.audit.items = data.items || []
    state.audit.total = Number(data.total) || 0
    state.audit.limit = Number(data.limit) || PAGE_SIZE
    state.audit.offset = Number(data.offset) || 0
    state.audit.loading = false
    state.audit.error = null
    const lastAuditPage = Math.max(1, Math.ceil(state.audit.total / state.audit.limit))
    if (state.audit.page > lastAuditPage) { await auditRoute({ page: lastAuditPage }); return }
    if (changed || !silent) render()
  } catch (error) {
    if (seq !== state.audit.seq) return
    if (error?.relogin) { handleAuthLost(error); return }
    state.audit.loading = false
    if (state.audit.items.length) { reportTransient(error); render() }
    else { state.audit.error = error; render() }
  }
}

async function refreshSummaryAndUnread() {
  const jobs = [loadSummary({ silent: true })]
  if (state.route.name === 'notifications') jobs.push(loadNotifications({ silent: true }))
  await Promise.allSettled(jobs)
}

async function markNotificationsRead({ ids = null, all = false, kind = 'read' }) {
  if (state.notifications.busy) return false
  state.notifications.busy = true
  state.notifications.busyId = all ? null : (ids?.[0] || null)
  state.notifications.busyKind = all ? 'all' : kind
  state.notifications.error = null
  render()
  try {
    await api.markNotificationsRead(all ? { all: true } : { ids: ids || [] })
    state.notifications.busy = false
    state.notifications.busyId = null
    state.notifications.busyKind = ''
    await Promise.all([loadNotifications(), loadSummary({ silent: true })])
    if (state.route.name === 'notifications' && (!document.activeElement || document.activeElement === document.body)) {
      document.getElementById('main-content')?.focus({ preventScroll: true })
    }
    return true
  } catch (error) {
    state.notifications.busy = false
    state.notifications.busyId = null
    state.notifications.busyKind = ''
    if (error?.relogin) { handleAuthLost(error); return false }
    state.notifications.error = error
    render()
    return false
  }
}

async function openNotification(id, userId) {
  if (state.notifications.busy) return
  const item = state.notifications.items.find((it) => it.id === id)
  if (item && !item.readAt) await markNotificationsRead({ ids: [id], kind: 'open' })
  if (api.isSignedIn && item?.payload?.userId) {
    location.hash = '#/support/' + encodeURIComponent(item.payload.userId)
  } else if (api.isSignedIn && userId) {
    location.hash = '#/support/' + encodeURIComponent(userId)
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Dialog actions

function openDialog(type, user) {
  state.returnFocus = document.activeElement?.dataset?.focusKey || null
  if (type === 'deletion') {
    state.dialog = { type, userId: user.id, email: user.email, confirmEmail: '', reason: '', error: '', fieldError: '', busy: false }
    state.focusAfterRender = 'dialog-confirm'
  } else if (type === 'restore') {
    state.dialog = { type, userId: user.id, email: user.email, reason: '', error: '', busy: false }
    state.focusAfterRender = 'dialog-reason'
  }
  render()
}
function closeDialog() {
  if (state.dialog?.busy) return
  const key = state.returnFocus
  state.dialog = null
  state.returnFocus = null
  render()
  if (key) {
    const el = findFocusable(key)
    if (el) el.focus({ preventScroll: true })
  }
  if (!document.activeElement || document.activeElement === document.body) {
    document.getElementById('main-content')?.focus?.({ preventScroll: true })
  }
}

function updateDialogValidation() {
  const d = state.dialog
  if (!d || d.type !== 'deletion') return
  const message = deletionEmailError(d.confirmEmail, d.email)
  const errorEl = document.querySelector('[data-dialog-field-error]')
  const submit = document.querySelector('[data-dialog-submit]')
  if (errorEl) errorEl.textContent = d.confirmEmail ? message : ''
  if (submit) submit.disabled = !!message || !!d.busy
  const errorBanner = document.querySelector('[data-dialog-error]')
  if (errorBanner && d.error) errorBanner.hidden = true
}

async function submitDeletionDialog() {
  const d = state.dialog
  if (!d || d.type !== 'deletion' || d.busy) return
  const message = deletionEmailError(d.confirmEmail, d.email)
  if (message) { d.fieldError = message; render(); return }
  d.busy = true; d.error = ''; d.fieldError = ''
  render()
  try {
    const result = await api.requestDeletion(d.userId, { confirmEmail: d.confirmEmail, reason: d.reason })
    if (state.user.id === d.userId && result?.user) state.user.data = result.user
    if (state.users.items.length) state.users.items = state.users.items.map((u) => u.id === d.userId ? result.user : u)
    state.dialog = null
    state.returnFocus = null
    state.wantTop = false
    state.focusAfterRender = 'restore-user'
    await refreshSummaryAndUnread()
    await loadUserAudit({ silent: true })
    render()
    showToast('已进入用户恢复期。15 天内用户重新登录会自动取消注销。', 'success')
  } catch (error) {
    if (error?.relogin) { handleAuthLost(error); return }
    d.busy = false
    const recoverable = ['confirm_email_mismatch', 'already_user_deleted', 'user_not_found'].includes(error?.code)
    if (recoverable) {
      d.error = errorCopy(error)
      if (error?.code === 'already_user_deleted' || error?.code === 'user_not_found') {
        state.dialog = null
        state.focusAfterRender = 'main-content'
        showToast(errorCopy(error), 'error')
        render()
        await loadUserDetail({ silent: true })
        return
      }
      state.focusAfterRender = 'dialog-confirm'
      render()
    } else {
      d.error = errorCopy(error)
      state.focusAfterRender = 'dialog-confirm'
      render()
    }
  }
}

async function submitRestoreDialog() {
  const d = state.dialog
  if (!d || d.type !== 'restore' || d.busy) return
  d.busy = true; d.error = ''
  render()
  try {
    const result = await api.restoreUser(d.userId, { reason: d.reason })
    if (state.user.id === d.userId && result?.user) state.user.data = result.user
    if (state.users.items.length) state.users.items = state.users.items.map((u) => u.id === d.userId ? result.user : u)
    state.dialog = null
    state.returnFocus = null
    state.focusAfterRender = 'delete-user'
    await refreshSummaryAndUnread()
    await loadUserAudit({ silent: true })
    render()
    showToast('账号已恢复为正常，用户可以重新登录。', 'success')
  } catch (error) {
    if (error?.relogin) { handleAuthLost(error); return }
    d.busy = false; d.error = errorCopy(error)
    state.focusAfterRender = 'dialog-reason'
    render()
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Markup helpers

function userAvatar(user, sizeClass = '') {
  return `<span class="avatar ${sizeClass}" aria-hidden="true">${esc(initialsFor(user))}</span>`
}

// Give long addresses natural wrap points so a narrow card breaks at the
// domain instead of leaving one orphaned letter on a line.
function breakableEmail(value) {
  return esc(String(value || '')).replace(/([@._-])/g, '$1<wbr>')
}

function statusPill(status) {
  const info = statusInfo(status)
  return `<span class="status-pill tone-${esc(info.tone)}" title="${esc(info.hint)}"><span class="status-dot" aria-hidden="true"></span>${esc(info.label)}</span>`
}

function envBadge() {
  return API_OVERRIDE ? `<span class="env-chip" title="${esc(API_BASE)}">自定义 API</span>` : ''
}

function emptyBlock(iconName, title, text, actionHTML = '') {
  return `<div class="empty-state">
    <span class="empty-icon">${icon(iconName, 26)}</span>
    <strong>${esc(title)}</strong>
    <p>${esc(text)}</p>
    ${actionHTML}
  </div>`
}

function errorBlock(iconName, title, error, action = '', actionLabel = '再试一次') {
  return `<div class="error-state" role="alert">
    <span class="empty-icon error">${icon(iconName || 'alert', 26)}</span>
    <strong>${esc(title)}</strong>
    <p>${esc(errorCopy(error))}</p>
    ${action ? `<button class="btn btn-secondary" type="button" data-action="${esc(action)}" data-focus-key="retry-${esc(action)}">${icon('refresh', 15)}${esc(actionLabel)}</button>` : ''}
  </div>`
}

function skeletonCards(count = 3) {
  return `<div class="skeleton-stack" aria-hidden="true">${Array.from({ length: count }).map(() => `
    <div class="skeleton-row"><span class="skeleton skeleton-avatar"></span><span class="skeleton-lines"><i class="skeleton skeleton-line w-40"></i><i class="skeleton skeleton-line w-25"></i></span><i class="skeleton skeleton-pill"></i></div>`).join('')}</div>`
}

function pagination({ total, limit, offset, action, label = '条' }) {
  if (!total) return ''
  const current = Math.floor(offset / Math.max(1, limit)) + 1
  const pages = Math.max(1, Math.ceil(total / Math.max(1, limit)))
  const from = offset + 1
  const to = Math.min(offset + limit, total)
  return `<div class="pager" role="navigation" aria-label="分页">
    <span class="pager-count">第 ${from}–${to} ${esc(label)}，共 ${total} ${esc(label)}</span>
    <div class="pager-buttons">
      <button class="pager-btn" type="button" data-action="${esc(action)}" data-page="${current - 1}" data-focus-key="${esc(action)}-prev" ${current <= 1 ? 'disabled' : ''} aria-label="上一页">${icon('chevronLeft', 16)}</button>
      <span class="pager-page" aria-current="page">${current} / ${pages}</span>
      <button class="pager-btn" type="button" data-action="${esc(action)}" data-page="${current + 1}" data-focus-key="${esc(action)}-next" ${current >= pages ? 'disabled' : ''} aria-label="下一页">${icon('chevronRight', 16)}</button>
    </div>
  </div>`
}

function pageHeader({ kicker = '', title, description = '', actions = '' }) {
  return `<header class="page-head">
    <div class="page-head-copy">${kicker ? `<p class="eyebrow">${esc(kicker)}</p>` : ''}<h1 tabindex="-1">${esc(title)}</h1>${description ? `<p class="lede">${esc(description)}</p>` : ''}</div>
    ${actions ? `<div class="page-head-actions">${actions}</div>` : ''}
  </header>`
}

// ─────────────────────────────────────────────────────────────────────────────
// Login page

function loginHTML() {
  const busy = state.login.busy
  const host = (() => { try { return new URL(API_BASE).host } catch (_) { return API_BASE } })()
  return `<main class="login-shell">
    <section class="login-story" aria-label="拾光 Lumi 管理台">
      <div class="story-orb story-orb-one" aria-hidden="true"></div>
      <div class="story-orb story-orb-two" aria-hidden="true"></div>
      <a class="story-brand" href="#/overview" aria-label="拾光 Lumi 管理台">
        ${brandMark(44)}
        <span><strong>拾光 Lumi</strong><small>管理台</small></span>
      </a>
      <div class="story-copy">
        <p class="story-kicker"><span></span>幕后的小小工作台</p>
        <h1>认真照看，<br><em>每一份托付。</em></h1>
        <p class="story-lede">账号状态、客服消息、站内通知——把该处理的事放在眼前，也把不该看见的留在门外。</p>
      </div>
      <ul class="story-principles">
        <li>${icon('shield', 18)}<div><strong>只读必要的信息</strong><span>账号资料、同步用量与客服消息</span></div></li>
        <li>${icon('lock', 18)}<div><strong>不进入云端内容</strong><span>日记、AI 对话、待办与照片不会返回</span></div></li>
        <li>${icon('audit', 18)}<div><strong>每一步都有记录</strong><span>注销、恢复与客服回复都会写入审计</span></div></li>
      </ul>
      <p class="story-foot">拾光 Lumi · 仅限管理员使用</p>
    </section>
    <section class="login-side">
      <div class="auth-card">
        <div class="auth-top"><span class="auth-dot"></span>管理员入口${envBadge()}</div>
        <h2>欢迎回来</h2>
        <p class="auth-lede">使用独立的管理员账号进入，不是拾光 App 的账号密码。</p>
        ${state.login.notice ? `<div class="banner banner-success" role="status">${icon('info', 16)}<span>${esc(state.login.notice)}</span></div>` : ''}
        <form class="auth-form" data-form="login" novalidate>
          <label class="field" for="login-email"><span>管理员邮箱</span>
            <div class="input-shell">${icon('mail', 17)}<input id="login-email" data-field="login-email" data-focus-key="login-email" type="email" inputmode="email" autocomplete="username" autocapitalize="none" spellcheck="false" placeholder="name@example.com" value="${esc(state.login.email)}" ${busy ? 'disabled' : ''}></div>
          </label>
          <label class="field" for="login-password"><span>密码</span>
            <div class="input-shell">${icon('lock', 17)}<input id="login-password" data-field="login-password" data-focus-key="login-password" type="${state.login.showPassword ? 'text' : 'password'}" autocomplete="current-password" placeholder="输入管理员密码" value="${esc(state.login.password)}" ${busy ? 'disabled' : ''}>
              <button class="reveal-btn" type="button" data-action="toggle-password" data-focus-key="login-toggle" aria-label="${state.login.showPassword ? '隐藏密码' : '显示密码'}" title="${state.login.showPassword ? '隐藏密码' : '显示密码'}">${icon(state.login.showPassword ? 'eyeOff' : 'eye', 17)}</button>
            </div>
          </label>
          ${state.login.error ? `<div class="banner banner-error" role="alert">${icon('alert', 16)}<span>${esc(state.login.error)}</span></div>` : ''}
          <label class="remember-row"><input type="checkbox" data-field="login-remember" ${state.login.remember ? 'checked' : ''} ${busy ? 'disabled' : ''}><span class="checkbox-ui">${icon('check', 12)}</span><span>在这台设备上记住登录</span></label>
          <button class="btn btn-primary auth-submit" type="submit" ${busy ? 'disabled' : ''}>${busy ? '<span class="spinner" aria-hidden="true"></span>正在登录…' : `${icon('arrowRight', 17)}<span>进入管理台</span>`}</button>
        </form>
        <p class="auth-note">${icon('shield', 14)}<span>登录凭据只发送到 <strong>${esc(host)}</strong>。管理令牌保存在本机浏览器，不会写入地址栏。${API_OVERRIDE ? '<br>当前使用自定义测试接口，登录前请确认地址可信。' : ''}</span></p>
      </div>
      <p class="auth-foot">拾光 Lumi 管理台 · v1</p>
    </section>
  </main>`
}

// ─────────────────────────────────────────────────────────────────────────────
// App shell

function navLink(item, mobile = false) {
  const active = state.route.name === item.name ||
    (item.name === 'users' && state.route.name === 'user') ||
    (item.name === 'support' && state.route.name === 'support-thread')
  const count = Number(state.summary.data?.support?.unreadMessages) || 0
  return `<a class="${mobile ? 'bottom-link' : 'nav-link'} ${active ? 'is-active' : ''}" href="${item.href}" data-focus-key="${mobile ? 'nav-mobile' : 'nav-side'}-${item.name}" ${active ? 'aria-current="page"' : ''}>
    <span class="nav-icon">${icon(item.icon, mobile ? 21 : 19)}</span>
    <span class="nav-label">${esc(item.label)}</span>
    ${item.badge ? `<span class="nav-badge" data-unread-badge ${count > 0 ? '' : 'hidden'}>${count > 99 ? '99+' : count}</span>` : ''}
  </a>`
}

function shellHTML() {
  const admin = state.admin || api.session?.admin || { email: '', name: '', role: '' }
  const adminName = String(admin.name || '').trim() || '管理员'
  return `<div class="app-shell ${state.route.name === 'support-thread' ? 'app-shell--thread' : ''}">
    <aside class="sidebar">
      <a class="side-brand" href="#/overview" aria-label="拾光 Lumi 管理台 · 概览">${brandMark(42)}<span><strong>拾光 Lumi</strong><small>管理台</small></span></a>
      <div class="side-label">工作台</div>
      <nav class="side-nav" aria-label="主导航">${NAV.map((item) => navLink(item, false)).join('')}</nav>
      <div class="side-privacy">${icon('shield', 16)}<p>只看必要的信息。<br>日记、AI 对话、照片与同步内容不会出现在这里。</p></div>
      <div class="side-account">
        <span class="avatar avatar-admin" aria-hidden="true">${esc(initialsFor(admin))}</span>
        <span class="side-account-copy"><strong title="${esc(adminName)}">${esc(adminName)}</strong><small title="${esc(admin.email || '')}">${breakableEmail(admin.email || '')}</small></span>
        <button class="icon-btn" type="button" data-action="logout" aria-label="退出登录" title="退出登录">${icon('logout', 18)}</button>
      </div>
    </aside>
    <header class="mobile-top">
      <a class="mobile-brand" href="#/overview" aria-label="拾光 Lumi 管理台 · 概览">${brandMark(30)}<span><strong>拾光 Lumi</strong><small>管理台</small></span></a>
      <div class="mobile-top-right">${envBadge()}<button class="icon-btn" type="button" data-action="logout" aria-label="退出登录" title="退出登录">${icon('logout', 18)}</button></div>
    </header>
    <div class="workspace" id="main-content" tabindex="-1" data-focus-key="main-content">
      ${viewHTML()}
    </div>
    <nav class="bottom-nav" aria-label="主导航">${NAV.map((item) => navLink(item, true)).join('')}</nav>
  </div>`
}

function viewHTML() {
  switch (state.route.name) {
    case 'overview': return overviewHTML()
    case 'users': return usersHTML()
    case 'user': return userDetailHTML()
    case 'support': return supportHTML()
    case 'support-thread': return threadHTML()
    case 'notifications': return notificationsHTML()
    case 'audit': return auditHTML()
    default: return overviewHTML()
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Overview

function auditSummaryHTML(item, compact = false) {
  const info = actionInfo(item.action)
  const target = item.targetUserId
    ? `<a href="#/users/${encodeURIComponent(item.targetUserId)}" class="text-link">${esc(shortId(item.targetUserId, 8))}</a>`
    : `<span class="hash-text" title="${esc(item.targetUserIdHash || '')}">已永久删除 · ${esc(shortId(item.targetUserIdHash || '', 12))}</span>`
  const actions = {
    'user.deletion.request': `申请注销了 ${target}`,
    'user.deletion.restore': `恢复了 ${target}`,
    'support.reply': `回复了 ${target} 的客服消息`,
    'support.read': `读取了 ${target} 的客服线程`,
  }
  const line = actions[item.action] || `${esc(info.label)} · ${target}`
  return `<article class="audit-item ${compact ? 'is-compact' : ''}">
    <span class="audit-icon tone-${info.tone}">${icon(info.icon, 16)}</span>
    <div class="audit-copy">
      <div class="audit-headline"><span class="action-chip tone-${info.tone}" title="${esc(item.action)}">${esc(info.label)}</span><span>${line}</span></div>
      <p class="audit-meta"><span>${esc(formatDateTime(item.createdAt))}</span><span>操作者 ${esc(item.actor?.email || item.actor?.adminId || '未知')}</span></p>
      ${item.reason ? `<p class="audit-reason">原因：${esc(item.reason)}</p>` : ''}
      ${item.metadata && Object.keys(item.metadata).length ? `<p class="audit-metadata">${Object.entries(item.metadata).map(([k, v]) => `<span>${esc(k)}=${esc(String(v))}</span>`).join('')}</p>` : ''}
    </div>
  </article>`
}

function overviewHTML() {
  const s = state.summary.data
  const date = nowDate()
  const dateText = new Intl.DateTimeFormat('zh-CN', { month: 'long', day: 'numeric', weekday: 'long' }).format(date)
  const head = `<header class="page-head overview-head">
    <div class="page-head-copy"><p class="eyebrow">${esc(dateText)}</p><h1 tabindex="-1">${esc(greetingFor(date))}，${esc(state.admin?.name || '管理员')}</h1><p class="lede">账号、客服与通知，一眼看清。今天也把该照看的事照看好。</p></div>
    <button class="icon-btn refresh-btn ${state.summary.loading ? 'is-spinning' : ''}" type="button" data-action="refresh-overview" data-focus-key="refresh-overview" aria-label="刷新概览" title="刷新概览" ${state.summary.loading ? 'disabled' : ''}>${icon('refresh', 18)}</button>
  </header>`
  if (!s) {
    if (state.summary.error) return `<div class="view">${head}${errorBlock('cloud', '概览没有加载出来', state.summary.error, 'retry-overview')}</div>`
    return `<div class="view">${head}${overviewSkeleton()}</div>`
  }
  const u = s.users || {}
  const support = s.support || {}
  const stats = [
    { label: '全部用户', value: u.total ?? 0, helper: '已经注册的账号', tone: 'accent', icon: 'users', href: '#/users' },
    { label: '正常使用', value: u.active ?? 0, helper: '可以正常登录与同步', tone: 'ok', icon: 'activity', href: '#/users?status=active' },
    { label: '用户恢复期', value: u.pendingDeletion ?? 0, helper: '重新登录可自动取消', tone: 'pending', icon: 'clock', href: '#/users?status=pending_deletion' },
    { label: '管理员恢复期', value: u.userDeleted ?? 0, helper: '用户端已注销，可恢复', tone: 'deleted', icon: 'rotate', href: '#/users?status=user_deleted' },
    { label: '客服未读', value: support.unreadMessages ?? 0, helper: `${support.unreadThreads ?? 0} 个会话等待查看`, tone: 'info', icon: 'support', href: '#/support?filter=unread' },
  ]
  const card = (x) => `<a class="stat-card tone-${x.tone}" href="${x.href}">
    <span class="stat-icon">${icon(x.icon, 20)}</span>
    <span class="stat-label">${esc(x.label)}</span>
    <strong class="stat-value">${Number(x.value).toLocaleString('zh-CN')}</strong>
    <span class="stat-helper">${esc(x.helper)}</span>
    <span class="stat-arrow">${icon('arrowUpRight', 15)}</span>
  </a>`
  const recent = state.overviewAudit.data?.items || []
  const recentBlock = state.overviewAudit.error
    ? `<div class="inline-note is-error">${icon('alert', 15)}<span>最近操作暂时没有加载出来。${esc(errorCopy(state.overviewAudit.error))}</span></div>`
    : state.overviewAudit.loading
      ? skeletonCards(2)
      : recent.length
        ? `<div class="audit-list">${recent.map((it) => auditSummaryHTML(it, true)).join('')}</div>`
        : `<p class="quiet-line">还没有操作记录。</p>`
  return `<div class="view">
    ${head}
    <section class="stats-grid" aria-label="账号与客服概览" aria-busy="${state.summary.loading}">${stats.map(card).join('')}</section>
    ${state.summary.error ? `<div class="banner banner-error" role="alert">${icon('alert', 16)}<span>${esc(errorCopy(state.summary.error))}</span><button class="text-link" type="button" data-action="retry-overview">刷新</button></div>` : ''}
    <div class="overview-columns">
      <section class="panel">
        <div class="panel-head"><div><p class="eyebrow">从这里开始</p><h2>该处理的事，直接去。</h2></div></div>
        <div class="quick-grid">
          <a class="quick-card" href="#/users"><span class="quick-icon">${icon('users', 19)}</span><span><strong>找一位用户</strong><small>按邮箱、昵称、状态查找</small></span>${icon('chevronRight', 16)}</a>
          <a class="quick-card" href="#/support?filter=unread"><span class="quick-icon">${icon('support', 19)}</span><span><strong>看看客服未读</strong><small>${Number(support.unreadMessages) || 0} 条消息，${Number(support.unreadThreads) || 0} 个会话</small></span>${icon('chevronRight', 16)}</a>
          <a class="quick-card" href="#/audit"><span class="quick-icon">${icon('audit', 19)}</span><span><strong>翻翻操作记录</strong><small>每一次管理动作都有迹可循</small></span>${icon('chevronRight', 16)}</a>
        </div>
      </section>
      <section class="panel policy-panel">
        <div class="panel-head"><div><p class="eyebrow">注销生命周期</p><h2>15 天用户恢复 · 45 天管理员恢复</h2></div></div>
        <ol class="mini-timeline">
          <li><span class="mini-step done">1</span><div><strong>申请即停用</strong><small>0 天 · 所有登录失效</small></div></li>
          <li><span class="mini-step pending">2</span><div><strong>用户重新登录可取消</strong><small>15 天内 · 自动恢复</small></div></li>
          <li><span class="mini-step deleted">3</span><div><strong>管理员仍可恢复</strong><small>第 15–60 天 · 数据保留</small></div></li>
          <li><span class="mini-step">4</span><div><strong>满 60 天自动删除</strong><small>不需要手动确认</small></div></li>
        </ol>
        <p class="policy-note">${icon('info', 14)}<span>时间由服务器实时计算；管理员不能提前手动永久删除。</span></p>
      </section>
    </div>
    <div class="overview-columns overview-lower">
      <section class="panel">
        <div class="panel-head"><div><p class="eyebrow">最近</p><h2>操作记录</h2></div><a href="#/audit" class="text-link panel-link">全部记录 ${icon('arrowRight', 14)}</a></div>
        ${recentBlock}
      </section>
      <section class="panel privacy-panel">
        <div class="privacy-icon">${icon('shield', 24)}</div>
        <p class="eyebrow">信息边界</p>
        <h2>这里看不到的，比看得到的更重要。</h2>
        <p>管理台只显示账号资料、同步的<b>用量元数据</b>、客服消息与操作记录。日记、AI 对话、待办内容、照片、密码与登录令牌都不会返回。</p>
        <div class="privacy-tags"><span>${icon('lock', 13)}不查看同步内容</span><span>${icon('shield', 13)}不保存管理员密码</span></div>
      </section>
    </div>
  </div>`
}

function overviewSkeleton() {
  return `<section class="stats-grid" aria-hidden="true">${Array.from({ length: 5 }).map(() => `<div class="stat-card skeleton-stat"><i class="skeleton skeleton-circle"></i><i class="skeleton skeleton-line w-40"></i><i class="skeleton skeleton-line h-34 w-25"></i><i class="skeleton skeleton-line w-60"></i></div>`).join('')}</section>
    <p class="sr-only" role="status">正在加载概览…</p>
    <div class="overview-columns"><section class="panel"><div class="skeleton"><i class="skeleton skeleton-line w-40"></i><i class="skeleton skeleton-line w-80"></i><i class="skeleton skeleton-line w-65"></i></div></section><section class="panel"><div class="skeleton"><i class="skeleton skeleton-line w-50"></i><i class="skeleton skeleton-line w-80"></i></div></section></div>`
}

// ─────────────────────────────────────────────────────────────────────────────
// Users

function userMetaLine(user) {
  const lastSeen = user.lastSeenAt
    ? `<span title="${esc(user.lastSeenAt)}">最近活跃 ${esc(formatRelative(user.lastSeenAt, now()))}</span>`
    : '<span>还没有活跃记录</span>'
  return `<span title="${esc(user.createdAt || '')}">注册 ${esc(formatDate(user.createdAt))}</span>${lastSeen}`
}

function userCard(user) {
  const info = deletionInfo(user, now())
  const deleted = info && !info.pending
  const sync = user.sync || {}
  const support = user.support || {}
  const unread = Number(support.unreadForAdmin) || 0
  const statusPart = info ? `${info.pending ? '注销中' : '用户端已注销'} · ${deletionRemainText(info)}` : statusInfo(user.status).hint
  return `<article class="user-card" data-user-id="${esc(user.id)}">
    <div class="user-card-main">
      ${userAvatar(user, 'avatar-md')}
      <div class="user-card-copy">
        <div class="user-title-row">
          <a class="user-email" href="#/users/${encodeURIComponent(user.id)}">${breakableEmail(user.email)}</a>
          ${statusPill(user.status)}
        </div>
        <div class="user-name-row"><span class="user-name" title="${esc(displayName(user))}">${esc(displayName(user))}</span><span class="dot-sep">·</span><span class="user-status-hint" title="${esc(statusPart)}">${esc(statusPart)}</span></div>
        <div class="user-meta-row">${userMetaLine(user)}</div>
      </div>
      <div class="user-card-side">
        <span class="usage-chip" title="${Number(sync.totalBytes) || 0} bytes">${icon('cloud', 14)}${formatBytes(sync.totalBytes)} <small>· ${Number(sync.categoriesWithData) || 0} 类</small></span>
        <a class="support-chip ${unread > 0 ? 'has-unread' : ''}" href="#/support/${encodeURIComponent(user.id)}" title="打开客服线程">${icon('support', 14)}${unread > 0 ? `<span>未读 ${unread}</span>` : `<span>客服线程</span>`}</a>
        <a class="icon-btn user-open" href="#/users/${encodeURIComponent(user.id)}" aria-label="查看 ${esc(user.email)} 的账号详情" title="查看账号详情">${icon('chevronRight', 18)}</a>
      </div>
    </div>
    ${deleted || info ? `<div class="user-card-foot">
      <span class="foot-clock">${icon('clock', 13)}${esc(info.pending ? '用户端恢复窗口' : '管理员恢复窗口')} 至 ${esc(formatDate(info.nextAt))}</span>
      <span class="foot-id">ID ${esc(shortId(user.id, 10))}</span>
    </div>` : ''}
  </article>`
}

function countForStatus(status) {
  const u = state.summary.data?.users
  if (!u) return null
  if (status === 'all') return u.total
  if (status === 'active') return u.active
  if (status === 'pending_deletion') return u.pendingDeletion
  if (status === 'user_deleted') return u.userDeleted
  return null
}

function usersToolbar() {
  const us = state.users
  const chips = STATUS_FILTERS.map((f) => {
    const count = countForStatus(f.value)
    return `<button class="filter-chip ${us.status === f.value ? 'is-active' : ''}" type="button" data-action="users-status" data-status="${f.value}" data-focus-key="users-status-${f.value}" aria-pressed="${us.status === f.value}">${esc(f.label)}${count != null ? `<span>${count}</span>` : ''}</button>`
  }).join('')
  return `<div class="list-toolbar">
    <label class="search-box" for="users-search">${icon('search', 17)}<input id="users-search" data-field="users-query" data-focus-key="users-search" type="search" placeholder="搜索邮箱或昵称…" autocomplete="off" spellcheck="false" value="${esc(us.draft)}" aria-label="搜索用户邮箱或昵称"></label>
    <div class="toolbar-right">
      <div class="filter-chips" role="group" aria-label="按账号状态筛选">${chips}</div>
      <label class="select-box"><span class="sr-only">排序方式</span><select data-field="users-sort" data-focus-key="users-sort" aria-label="排序方式">${SORTS.map((s) => `<option value="${s.value}" ${us.sort === s.value ? 'selected' : ''}>${esc(s.label)}</option>`).join('')}</select>${icon('chevronDown', 14)}</label>
    </div>
  </div>`
}

function usersHTML() {
  const us = state.users
  let content
  if (us.error) content = errorBlock('users', '用户列表没有加载出来', us.error, 'retry-users')
  else if (us.loading && !us.items.length) content = `<div class="panel-list" aria-busy="true">${skeletonCards(4)}<span class="sr-only" role="status">正在加载用户…</span></div>`
  else if (!us.items.length) {
    const hasFilter = us.query || us.status !== 'all'
    content = emptyBlock('users', hasFilter ? '没有找到符合条件的用户' : '还没有用户', hasFilter ? '换一个关键词，或清空状态筛选再看看。' : '当有人注册拾光云后，这里就会出现账号。', hasFilter ? `<button class="btn btn-secondary" type="button" data-action="users-clear" data-focus-key="users-clear">清空筛选</button>` : '')
  } else {
    const hasFilter = us.query || us.status !== 'all'
    content = `<div class="result-count"><span><strong>${us.total}</strong> 位用户${us.query ? `匹配“${esc(us.query)}”` : ''}</span>${hasFilter ? '<button class="text-link result-clear" type="button" data-action="users-clear" data-focus-key="users-clear">清空筛选</button>' : ''}</div>
      <div class="user-list" role="list" aria-busy="${us.loading}">${us.items.map(userCard).join('')}</div>
      ${pagination({ total: us.total, limit: us.limit, offset: us.offset, action: 'users-page', label: '位' })}`
  }
  return `<div class="view">
    ${pageHeader({ kicker: '用户', title: '用户', description: '账号资料、注销时间表与云端用量。同步内容永远不会出现在这里。' })}
    ${usersToolbar()}
    ${content}
  </div>`
}

// ─────────────────────────────────────────────────────────────────────────────
// User detail

function timelineHTML(user) {
  const info = deletionInfo(user, now())
  if (!info) return ''
  const pending = info.pending
  return `<section class="panel timeline-panel">
    <div class="panel-head">
      <div><p class="eyebrow">注销时间线</p><h2>${esc(info.label)} · ${esc(deletionRemainText(info))}</h2></div>
      <span class="status-pill tone-${pending ? 'pending' : 'deleted'}"><span class="status-dot"></span>${pending ? '等待用户恢复窗口' : '用户端已注销'}</span>
    </div>
    <p class="timeline-lede">${esc(info.hint)}</p>
    <div class="timeline-bar" aria-hidden="true"><span style="width:${Math.round(info.progress * 100)}%"></span></div>
    <ol class="timeline-steps">
      <li class="timeline-step done">
        <span class="timeline-bullet">${icon('check', 13)}</span>
        <div><strong>申请注销 · 账号立即停用</strong><span>${esc(formatDateTime(info.requestedAt))} · ${info.requestedBy === 'admin' ? '管理员发起' : '用户发起'}</span>${info.reason ? `<em>原因：${esc(info.reason)}</em>` : ''}</div>
      </li>
      <li class="timeline-step ${pending ? 'current' : 'done'}">
        <span class="timeline-bullet">${pending ? '' : icon('check', 13)}</span>
        <div><strong>15 天用户恢复期结束</strong><span>${esc(formatDateTime(info.userRecoverUntil))}${pending ? ' · 之前重新登录会自动取消注销' : ' · 已不能再靠登录恢复'}</span></div>
      </li>
      <li class="timeline-step ${pending ? '' : 'current'}">
        <span class="timeline-bullet"></span>
        <div><strong>60 天到期 · 自动永久删除</strong><span>${esc(formatDateTime(info.purgeAt))} · 账号、同步数据、客服与通知会被清除</span></div>
      </li>
    </ol>
    <p class="policy-note">${icon('info', 14)}<span>管理员可以在到期前恢复账号。永久删除由服务器在到期后自动执行，不能手动提前删除，也不需要再次确认。</span></p>
  </section>`
}

function activeDeletionNoteHTML() {
  return `<section class="panel timeline-panel is-quiet">
    <div class="panel-head"><div><p class="eyebrow">如果以后需要注销</p><h2>先停用，给彼此留出缓冲。</h2></div></div>
    <ol class="mini-timeline">
      <li><span class="mini-step done">1</span><div><strong>申请后立即停用</strong><small>0 天 · 全部登录失效</small></div></li>
      <li><span class="mini-step pending">2</span><div><strong>15 天内用户重新登录</strong><small>自动取消注销</small></div></li>
      <li><span class="mini-step deleted">3</span><div><strong>管理员仍有 45 天恢复期</strong><small>第 15–60 天 · 只能管理员恢复</small></div></li>
      <li><span class="mini-step">4</span><div><strong>满 60 天自动永久删除</strong><small>不提前，不需要再次确认</small></div></li>
    </ol>
  </section>`
}

function syncCardHTML(user) {
  const sync = user.sync || {}
  const cats = Array.isArray(sync.categories) ? sync.categories : []
  const rows = cats.length ? `<div class="sync-list">${cats.map((c) => `<div class="sync-row">
      <span class="sync-cat"><strong>${esc(categoryLabel(c.category))}</strong><small>${esc(c.category)}</small></span>
      <span class="sync-rev" title="revision">rev ${esc(String(c.revision ?? '—'))}</span>
      <span class="sync-bytes" title="${Number(c.bytes) || 0} bytes">${esc(formatBytes(c.bytes))}</span>
      <span class="sync-time" title="${esc(c.updatedAt || '')}">${esc(c.updatedAt ? formatRelative(c.updatedAt, now()) : '—')}</span>
    </div>`).join('')}</div>` : `<p class="quiet-line">这个账号还没有云端副本。</p>`
  return `<section class="panel">
    <div class="panel-head"><div><p class="eyebrow">云端用量</p><h2>${esc(formatBytes(sync.totalBytes))} <small>· ${esc(String(sync.categoriesWithData ?? 0))} 类有数据</small></h2></div><span class="privacy-pill">${icon('lock', 13)}不显示同步内容</span></div>
    <p class="panel-lede">这里只能看到分类、版本、大小和更新时间。日记、AI 对话、待办与偏好设置的具体内容不会被管理台读取。</p>
    ${rows}
  </section>`
}

function supportEntryHTML(user) {
  const s = user.support || {}
  const unread = Number(s.unreadForAdmin) || 0
  const blocked = user.status === 'user_deleted'
  return `<section class="panel support-entry">
    <div class="support-entry-icon">${icon('support', 22)}</div>
    <div class="support-entry-copy"><p class="eyebrow">客服线程</p><h2>${esc(String(s.messageCount ?? 0))} 条消息${unread > 0 ? ` · <span class="accent-text">${unread} 条未读</span>` : ''}</h2><p>${blocked ? '这个用户已进入用户端注销阶段，不能再发送客服回复，仍可查看历史消息。' : (s.lastMessageAt ? `最后消息 ${esc(formatDateTime(s.lastMessageAt))}` : '还没有消息。你可以主动向这个用户发一条消息，它会出现在用户的站内通知里。')}</p></div>
    <a class="btn ${unread > 0 ? 'btn-primary' : 'btn-secondary'}" href="#/support/${encodeURIComponent(user.id)}">${unread > 0 ? '打开并回复' : (s.messageCount ? '打开线程' : '写一条消息')}${icon('arrowRight', 15)}</a>
  </section>`
}

function userDetailHTML() {
  const us = state.user
  const back = `<a class="back-link" href="#/users">${icon('chevronLeft', 16)}<span>返回用户列表</span></a>`
  if (us.loading && !us.data) {
    return `<div class="view user-detail-view">${back}<div class="profile-card skeleton-profile"><i class="skeleton skeleton-avatar-big"></i><div class="skeleton-lines"><i class="skeleton skeleton-line w-30"></i><i class="skeleton skeleton-line w-50"></i><i class="skeleton skeleton-line w-40"></i></div></div><div class="panel">${skeletonCards(3)}</div></div>`
  }
  if (us.error) {
    return `<div class="view user-detail-view">${back}${errorBlock('users', '这个账号没有加载出来', us.error, 'retry-user')}</div>`
  }
  const user = us.data
  if (!user) return `<div class="view user-detail-view">${back}</div>`
  const info = deletionInfo(user, now())
  const active = user.status === 'active'
  const actionHTML = active
    ? `<button class="btn btn-danger-quiet" type="button" data-action="open-delete" data-focus-key="delete-user">${icon('trash', 16)}<span>申请注销账号…</span></button>`
    : `<button class="btn btn-primary" type="button" data-action="open-restore" data-focus-key="restore-user">${icon('rotate', 16)}<span>恢复账号…</span></button>${user.status === 'pending_deletion' ? '<span class="action-hint">也可以等用户重新登录自动取消。</span>' : '<span class="action-hint">用户端已注销，只能由管理员恢复。</span>'}`
  const auditItems = us.audit?.items || []
  const auditBlock = us.auditError
    ? `<p class="quiet-line is-error">操作记录暂时没有加载出来。<button class="text-link" type="button" data-action="retry-user-audit">重试</button></p>`
    : us.auditLoading
      ? skeletonCards(2)
      : auditItems.length
        ? `<div class="audit-list">${auditItems.map((it) => auditSummaryHTML(it)).join('')}</div>`
        : '<p class="quiet-line">这个账号还没有管理操作记录。</p>'
  return `<div class="view user-detail-view">
    ${back}
    <section class="profile-card">
      <div class="profile-main">
        ${userAvatar(user, 'avatar-xl')}
        <div class="profile-copy">
          <p class="eyebrow">账号详情 <span class="profile-id" title="${esc(user.id)}">ID ${esc(shortId(user.id, 12))}</span></p>
          <div class="profile-title-row"><h1>${esc(displayName(user))}</h1>${statusPill(user.status)}</div>
          <p class="profile-email">${icon('mail', 15)}<span>${breakableEmail(user.email)}</span></p>
        </div>
        <div class="profile-actions">${actionHTML}</div>
      </div>
      <dl class="fact-grid">
        <div><dt>${icon('clock', 14)}注册时间</dt><dd>${esc(formatDateTime(user.createdAt))}</dd></div>
        <div><dt>${icon('activity', 14)}最近活跃</dt><dd>${user.lastSeenAt ? esc(formatDateTime(user.lastSeenAt)) : '还没有活跃记录'}</dd></div>
        <div><dt>${icon('shield', 14)}账号 ID</dt><dd class="mono-id">${esc(user.id)}</dd></div>
      </dl>
      <div class="profile-footer">
        <a class="btn btn-secondary" href="#/support/${encodeURIComponent(user.id)}">${icon('support', 15)}打开客服线程</a>
        <span class="profile-note">${icon('shield', 14)}这里只显示账号资料；同步内容从不上屏。</span>
      </div>
    </section>
    ${info ? timelineHTML(user) : activeDeletionNoteHTML()}
    <div class="detail-grid">
      <div class="detail-stack">
        ${syncCardHTML(user)}
        ${supportEntryHTML(user)}
      </div>
      <section class="panel activity-panel">
        <div class="panel-head"><div><p class="eyebrow">操作记录</p><h2>这个账号的管理动作</h2></div><a href="#/audit?targetUserId=${encodeURIComponent(user.id)}" class="text-link panel-link">全部记录 ${icon('arrowRight', 14)}</a></div>
        ${auditBlock}
      </section>
    </div>
  </div>`
}

// ─────────────────────────────────────────────────────────────────────────────
// Support list

function threadCard(item) {
  const last = item.lastMessage || {}
  const isMine = last.from === 'support'
  return `<article class="thread-card">
    <a class="thread-main" href="#/support/${encodeURIComponent(item.userId)}" aria-label="打开 ${esc(item.email)} 的客服会话">
      ${userAvatar({ name: item.name, email: item.email }, 'avatar-md')}
      <div class="thread-copy">
        <div class="thread-title-row"><strong>${breakableEmail(item.email)}</strong>${item.name ? `<span>${esc(item.name)}</span>` : ''}${item.accountStatus === 'user_deleted' ? `<span class="status-pill tone-deleted">用户端已注销</span>` : ''}</div>
        <p class="thread-preview" title="${esc(last.text || '还没有消息')}">${isMine ? '<span class="preview-prefix">你：</span>' : '<span class="preview-prefix">用户：</span>'}${esc(last.text || '还没有消息')}</p>
      </div>
      <div class="thread-side">
        <span class="thread-time" title="${esc(item.lastMessageAt || '')}">${esc(formatRelative(item.lastMessageAt, now()))}</span>
        ${Number(item.unreadForAdmin) > 0 ? `<span class="unread-bubble">${Number(item.unreadForAdmin) > 99 ? '99+' : Number(item.unreadForAdmin)}<span class="sr-only">条未读</span></span>` : icon('chevronRight', 17)}
      </div>
    </a>
  </article>`
}

function supportToolbar() {
  const sp = state.support
  return `<div class="list-toolbar">
    <label class="search-box" for="support-search">${icon('search', 17)}<input id="support-search" data-field="support-query" data-focus-key="support-search" type="search" placeholder="搜索邮箱或昵称…" autocomplete="off" spellcheck="false" value="${esc(sp.draft)}" aria-label="搜索客服线程的邮箱或昵称"></label>
    <div class="toolbar-right">
      <div class="segmented" role="tablist" aria-label="客服线程筛选">
        <button role="tab" type="button" class="${sp.filter === 'all' ? 'is-active' : ''}" data-action="support-filter" data-filter="all" data-focus-key="support-filter-all" aria-selected="${sp.filter === 'all'}">全部</button>
        <button role="tab" type="button" class="${sp.filter === 'unread' ? 'is-active' : ''}" data-action="support-filter" data-filter="unread" data-focus-key="support-filter-unread" aria-selected="${sp.filter === 'unread'}">未读${Number(state.summary.data?.support?.unreadThreads) > 0 ? ` <span class="seg-count">${Number(state.summary.data.support.unreadThreads)}</span>` : ''}</button>
      </div>
    </div>
  </div>`
}

function supportHTML() {
  const sp = state.support
  let content
  if (sp.error) content = errorBlock('support', '客服线程没有加载出来', sp.error, 'retry-support')
  else if (sp.loading && !sp.items.length) content = `<div class="panel-list" aria-busy="true">${skeletonCards(3)}<span class="sr-only" role="status">正在加载客服线程…</span></div>`
  else if (!sp.items.length) {
    const hasQuery = !!sp.query
    const title = hasQuery ? '没有找到对应的客服线程' : (sp.filter === 'unread' ? '没有未读的客服消息' : '还没有客服消息')
    const text = hasQuery ? '换个关键词试试，搜索只查邮箱和昵称。' : (sp.filter === 'unread' ? '所有用户的留言都已经看过了。' : '当用户在 App 里发来客服消息时，会出现在这里。')
    const action = hasQuery ? '<button class="btn btn-secondary" type="button" data-action="support-clear-query" data-focus-key="support-clear-query">清空搜索</button>' : ''
    content = emptyBlock('support', title, text, action)
  } else {
    const hasFilter = sp.query || sp.filter === 'unread'
    content = `<div class="result-count"><span><strong>${sp.total}</strong> 个会话${sp.query ? `匹配“${esc(sp.query)}”` : ''}</span>${hasFilter ? '<button class="text-link result-clear" type="button" data-action="support-clear" data-focus-key="support-clear">清空筛选</button>' : ''}</div>
      <div class="thread-list" role="list" aria-busy="${sp.loading}">${sp.items.map(threadCard).join('')}</div>
      ${pagination({ total: sp.total, limit: sp.limit, offset: sp.offset, action: 'support-page', label: '个' })}`
  }
  return `<div class="view">
    ${pageHeader({ kicker: '客服', title: '客服', description: '只有用户主动发来的客服消息与你的回复；其他拾光数据不会出现在这里。' })}
    ${supportToolbar()}
    ${content}
  </div>`
}

// ─────────────────────────────────────────────────────────────────────────────
// Support thread

function chatDayDivider(iso) {
  return `<div class="chat-day"><span>${esc(dayLabel(iso, nowDate()))}</span></div>`
}

function messageHTML(m) {
  const fromSupport = m.from === 'support'
  return `<article class="bubble-row ${fromSupport ? 'is-support' : 'is-user'}">
    ${!fromSupport ? `<span class="bubble-avatar" aria-hidden="true">${icon('users', 14)}</span>` : ''}
    <div class="bubble ${fromSupport ? 'bubble-support' : 'bubble-user'}">
      <span class="bubble-speaker">${fromSupport ? '客服' : '用户'}</span>
      <p>${esc(m.text)}</p>
      <time datetime="${esc(m.createdAt)}" title="${esc(formatDateTime(m.createdAt))}">${esc(formatClock(m.createdAt))}</time>
    </div>
  </article>`
}

function threadMessagesHTML(data) {
  const groups = messageDayGroups(data.messages || [])
  const parts = []
  for (const group of groups) {
    parts.push(chatDayDivider(group.createdAt))
    for (const message of group.items) parts.push(messageHTML(message))
  }
  return parts.join('')
}

function threadHTML() {
  const t = state.thread
  const back = `<a class="back-link" href="#/support">${icon('chevronLeft', 16)}<span>返回客服</span></a>`
  if (t.loading && !t.data) {
    return `<div class="view thread-view">${back}<div class="thread-head skeleton-thread-head"><i class="skeleton skeleton-avatar"></i><div class="skeleton-lines"><i class="skeleton skeleton-line w-30"></i><i class="skeleton skeleton-line w-40"></i></div></div><section class="panel chat-panel"><div class="skeleton-stack">${skeletonCards(3)}</div></section></div>`
  }
  if (t.error) return `<div class="view thread-view">${back}${errorBlock('support', '这个客服线程没有加载出来', t.error, 'retry-thread')}</div>`
  const data = t.data
  if (!data) return `<div class="view thread-view">${back}</div>`
  const user = data.user || { id: t.userId, email: '', name: null, accountStatus: 'active' }
  const blocked = !canReplyTo(user)
  const messages = data.messages || []
  const noMessages = messages.length === 0
  const head = `<section class="thread-head">
      ${userAvatar({ name: user.name, email: user.email }, 'avatar-md')}
      <div class="thread-head-copy"><p class="eyebrow">客服会话</p><strong class="thread-email">${breakableEmail(user.email)}</strong><span class="thread-sub">${user.name ? esc(user.name) + ' · ' : ''}${esc(statusInfo(user.accountStatus || (user.status || 'active')).label)}</span></div>
      <div class="thread-head-actions">${statusPill(user.accountStatus || user.status || 'active')}<a class="btn btn-secondary btn-small" href="#/users/${encodeURIComponent(t.userId)}">${icon('users', 14)}账号资料</a></div>
    </section>`
  const older = data.hasMore ? `<div class="chat-older"><button class="btn btn-secondary btn-small" type="button" data-action="thread-load-older" ${t.loadingOlder ? 'disabled' : ''}>${t.loadingOlder ? '<span class="spinner" aria-hidden="true"></span>正在加载…' : '加载更早的消息'}</button>${t.olderError ? `<span class="inline-error">${esc(errorCopy(t.olderError))}</span>` : ''}</div>` : ''
  const empty = noMessages ? `<div class="chat-empty">${icon('support', 28)}<strong>这里还没有消息</strong><p>${blocked ? '用户端已注销，不能再发送客服回复。' : '你可以主动向这个用户发一条消息，它会被放进用户的站内通知。'}</p></div>` : ''
  const composer = blocked
    ? `<div class="composer-blocked">${icon('lock', 16)}<span>这个用户已进入用户端注销阶段，不能再发送客服回复。仍可查看历史消息。</span></div>`
    : `<form class="composer" data-form="reply">
        <label class="sr-only" for="composer-draft">回复客服消息</label>
        <textarea id="composer-draft" data-field="thread-draft" data-focus-key="thread-composer" rows="3" maxlength="2000" placeholder="写一条回复…  Ctrl / ⌘ + Enter 发送" ${t.sending ? 'disabled' : ''}>${esc(t.draft)}</textarea>
        ${t.composeError ? `<p class="composer-error" role="alert">${esc(t.composeError)}</p>` : ''}
        <div class="composer-foot"><span class="composer-hint">纯文字 · 1–2000 字 · 用户会收到站内通知</span><button class="btn btn-primary" type="submit" ${t.sending ? 'disabled' : ''}>${t.sending ? '<span class="spinner" aria-hidden="true"></span>发送中…' : `${icon('send', 15)}<span>发送回复</span>`}</button></div>
      </form>`
  return `<div class="view thread-view">
    ${back}
    ${head}
    <section class="panel chat-panel" aria-label="客服消息">
      <div class="chat-log" data-chat-log tabindex="0" role="log" aria-live="polite" aria-relevant="additions">
        ${older}
        ${empty || threadMessagesHTML(data)}
      </div>
      ${composer}
    </section>
    <p class="thread-footnote">${icon('shield', 13)}客服消息只有你和该用户可见；管理台的用户列表和审计记录里不会出现消息正文。</p>
  </div>`
}

// ─────────────────────────────────────────────────────────────────────────────
// Notifications

function notificationHTML(n, ns) {
  const unread = !n.readAt
  const busy = !!ns.busy
  const openBusy = busy && ns.busyId === n.id && ns.busyKind === 'open'
  const readBusy = busy && ns.busyId === n.id && ns.busyKind === 'read'
  const openLabel = openBusy
    ? '<span class="spinner" aria-hidden="true"></span>正在打开…'
    : `${unread ? '标为已读并打开会话' : '打开会话'}${icon('arrowRight', 14)}`
  const readLabel = readBusy ? '<span class="spinner" aria-hidden="true"></span>标记中…' : '标为已读'
  return `<article class="notice-card ${unread ? 'is-unread' : ''}">
    <span class="notice-icon ${unread ? 'is-unread' : ''}">${icon('support', 18)}</span>
    <div class="notice-copy">
      <div class="notice-title"><strong>${esc(n.title || '通知')}</strong>${unread ? '<span class="unread-dot" aria-label="未读"></span>' : ''}</div>
      <p>${esc(n.body || '')}</p>
      <time datetime="${esc(n.createdAt)}" title="${esc(formatDateTime(n.createdAt))}">${esc(formatRelative(n.createdAt, now()))} · ${esc(formatDateTime(n.createdAt))}</time>
    </div>
    <div class="notice-actions">
      ${n.payload?.userId ? `<button class="btn btn-secondary btn-small" type="button" data-action="notification-open" data-id="${esc(n.id)}" data-user-id="${esc(n.payload.userId)}" ${busy ? 'disabled' : ''}>${openLabel}</button>` : ''}
      ${unread ? `<button class="btn btn-ghost btn-small" type="button" data-action="notification-read" data-id="${esc(n.id)}" ${busy ? 'disabled' : ''}>${readLabel}</button>` : '<span class="read-label">已读</span>'}
    </div>
  </article>`
}

function notificationsHTML() {
  const ns = state.notifications
  const tabs = `<div class="segmented" role="tablist" aria-label="通知筛选">
    <button role="tab" type="button" class="${ns.filter === 'all' ? 'is-active' : ''}" data-action="notification-filter" data-filter="all" data-focus-key="notification-filter-all" aria-selected="${ns.filter === 'all'}">全部</button>
    <button role="tab" type="button" class="${ns.filter === 'unread' ? 'is-active' : ''}" data-action="notification-filter" data-filter="unread" data-focus-key="notification-filter-unread" aria-selected="${ns.filter === 'unread'}">未读${ns.unreadCount > 0 ? ` <span class="seg-count">${ns.unreadCount}</span>` : ''}</button>
  </div>`
  const actions = `${tabs}<button class="btn btn-secondary btn-small" type="button" data-action="notifications-read-all" ${ns.unreadCount <= 0 || ns.busy ? 'disabled' : ''}>${ns.busy && ns.busyKind === 'all' ? '<span class="spinner" aria-hidden="true"></span>正在标记…' : `${icon('check', 14)}全部标为已读`}</button>`
  let content
  if (ns.error && !ns.items.length) content = errorBlock('bell', '通知没有加载出来', ns.error, 'retry-notifications')
  else if (ns.loading && !ns.items.length) content = `<div class="panel-list" aria-busy="true">${skeletonCards(3)}<span class="sr-only" role="status">正在加载通知…</span></div>`
  else if (!ns.items.length) content = emptyBlock('bell', ns.filter === 'unread' ? '没有未读通知' : '还没有通知', ns.filter === 'unread' ? '有人给你发新的客服消息时会出现在这里。' : '用户给客服发来新消息时，管理端会在这里收到通知。')
  else if (ns.items.every((it) => it.readAt) && ns.filter === 'unread') content = emptyBlock('bell', '没有未读通知', '所有未读消息都已经看过。')
  else content = `<div class="result-count"><span><strong>${ns.unreadCount}</strong> 条未读 · 最近通知</span></div><div class="notice-list" aria-busy="${ns.busy}">${ns.items.map((n) => notificationHTML(n, ns)).join('')}</div>`
  return `<div class="view">
    ${pageHeader({ kicker: '通知', title: '通知', description: '用户给客服的新消息会出现在这里。读掉通知，也会把对应客服消息一起标为已读。' })}
    <div class="list-toolbar notifications-toolbar"><div class="toolbar-right">${actions}</div></div>
    ${ns.error && ns.items.length ? `<div class="banner banner-error" role="alert">${icon('alert', 16)}<span>${esc(errorCopy(ns.error))}</span></div>` : ''}
    ${content}
  </div>`
}

// ─────────────────────────────────────────────────────────────────────────────
// Audit

function auditHTML() {
  const au = state.audit
  const chips = AUDIT_ACTIONS.map((a) => `<button type="button" class="filter-chip ${au.action === a.value ? 'is-active' : ''}" data-action="audit-action" data-action-value="${a.value}" data-focus-key="audit-action-${a.value || 'all'}" aria-pressed="${au.action === a.value}">${esc(a.label)}</button>`).join('')
  const targetChip = au.targetUserId ? `<span class="active-filter">${icon('users', 13)}只此账号<span class="mono-chip">${esc(shortId(au.targetUserId, 10))}</span><button type="button" data-action="audit-clear-target" data-focus-key="audit-clear-target" aria-label="清除账号筛选" title="清除账号筛选">${icon('close', 13)}</button></span>` : ''
  let content
  if (au.error && !au.items.length) content = errorBlock('audit', '操作记录没有加载出来', au.error, 'retry-audit')
  else if (au.loading && !au.items.length) content = `<div class="panel-list" aria-busy="true">${skeletonCards(4)}<span class="sr-only" role="status">正在加载操作记录…</span></div>`
  else if (!au.items.length) content = emptyBlock('audit', au.action || au.targetUserId ? '没有符合条件的记录' : '还没有操作记录', au.action || au.targetUserId ? '换一个动作筛选，或清除账号筛选再看看。' : '申请注销、恢复账号、客服回复和读取都会记录在这里。', au.action || au.targetUserId ? `<button class="btn btn-secondary" type="button" data-action="audit-clear" data-focus-key="audit-clear">清空筛选</button>` : '')
  else content = `<div class="result-count"><span><strong>${au.total}</strong> 条记录</span></div><div class="panel audit-panel"><div class="audit-list">${au.items.map((it) => auditSummaryHTML(it)).join('')}</div></div>${pagination({ total: au.total, limit: au.limit, offset: au.offset, action: 'audit-page', label: '条' })}`
  return `<div class="view">
    ${pageHeader({ kicker: '审计', title: '操作记录', description: '只记录管理动作的元数据，不记录同步内容或客服正文。按时间从新到旧排列。' })}
    <div class="list-toolbar audit-toolbar"><div class="filter-chips" role="group" aria-label="按动作筛选">${chips}${targetChip}</div></div>
    ${au.error && au.items.length ? `<div class="banner banner-error" role="alert">${icon('alert', 16)}<span>${esc(errorCopy(au.error))}</span></div>` : ''}
    ${content}
  </div>`
}

// ─────────────────────────────────────────────────────────────────────────────
// Dialog

function dialogHTML() {
  const d = state.dialog
  if (!d) return ''
  const busy = !!d.busy
  if (d.type === 'deletion') {
    const mismatch = deletionEmailError(d.confirmEmail, d.email)
    return `<div class="dialog-scrim" data-action="dialog-backdrop">
      <section class="dialog-panel" data-dialog-panel role="dialog" aria-modal="true" aria-labelledby="dialog-title" aria-describedby="dialog-desc">
        <div class="dialog-top"><span class="dialog-icon danger">${icon('trash', 22)}</span><button class="icon-btn dialog-close" type="button" data-action="close-dialog" aria-label="关闭" title="关闭" ${busy ? 'disabled' : ''}>${icon('close', 18)}</button></div>
        <h2 id="dialog-title">申请注销这个账号？</h2>
        <p id="dialog-desc" class="dialog-lede">这一步会立即停用账号，并让该用户的全部登录失效。</p>
        <ol class="dialog-steps">
          <li><strong>0 天</strong><span>进入用户恢复期。用户在 15 天内重新登录，会自动取消注销。</span></li>
          <li><strong>15 天后</strong><span>用户端视为已注销。你仍有 45 天可以恢复，数据继续保留。</span></li>
          <li><strong>60 天后</strong><span>服务器自动永久删除该账号及数据，不能提前手动删除，也不需要再次确认。</span></li>
        </ol>
        <form class="dialog-form" data-form="deletion" novalidate>
          <label class="field" for="dialog-confirm"><span>输入这个账号的邮箱以确认</span>
            <div class="input-shell">${icon('mail', 17)}<input id="dialog-confirm" data-field="dialog-confirm" data-focus-key="dialog-confirm" type="email" inputmode="email" autocomplete="off" autocapitalize="none" spellcheck="false" placeholder="输入 ${esc(d.email)}" value="${esc(d.confirmEmail)}" ${busy ? 'disabled' : ''}></div>
          </label>
          <p class="field-hint" data-dialog-field-error>${esc(d.confirmEmail ? mismatch : '请输入该账号的完整邮箱。')}</p>
          <label class="field" for="dialog-reason"><span>原因（可选）</span>
            <textarea id="dialog-reason" data-field="dialog-reason" data-focus-key="dialog-reason" rows="2" maxlength="200" placeholder="例如：用户联系客服要求注销" ${busy ? 'disabled' : ''}>${esc(d.reason)}</textarea>
          </label>
          ${d.error ? `<div class="banner banner-error" data-dialog-error role="alert">${icon('alert', 16)}<span>${esc(d.error)}</span></div>` : ''}
          <div class="dialog-actions"><button class="btn btn-secondary" type="button" data-action="close-dialog" ${busy ? 'disabled' : ''}>先不注销</button><button class="btn btn-danger" type="submit" data-dialog-submit ${busy || !!mismatch ? 'disabled' : ''}>${busy ? '<span class="spinner" aria-hidden="true"></span>正在申请…' : `${icon('trash', 15)}<span>确认申请注销</span>`}</button></div>
        </form>
      </section>
    </div>`
  }
  return `<div class="dialog-scrim" data-action="dialog-backdrop">
    <section class="dialog-panel" data-dialog-panel role="dialog" aria-modal="true" aria-labelledby="dialog-title" aria-describedby="dialog-desc">
      <div class="dialog-top"><span class="dialog-icon ok">${icon('rotate', 22)}</span><button class="icon-btn dialog-close" type="button" data-action="close-dialog" aria-label="关闭" title="关闭" ${busy ? 'disabled' : ''}>${icon('close', 18)}</button></div>
      <h2 id="dialog-title">恢复这个账号？</h2>
      <p id="dialog-desc" class="dialog-lede">账号会立即恢复正常，用户可以重新用原邮箱和密码登录。旧登录不会复活。</p>
      <p class="dialog-email">${icon('mail', 15)}<span>${breakableEmail(d.email)}</span></p>
      <form class="dialog-form" data-form="restore" novalidate>
        <label class="field" for="dialog-reason"><span>原因（可选）</span><textarea id="dialog-reason" data-field="dialog-reason" data-focus-key="dialog-reason" rows="2" maxlength="200" placeholder="例如：用户联系客服恢复" ${busy ? 'disabled' : ''}>${esc(d.reason)}</textarea></label>
        ${d.error ? `<div class="banner banner-error" data-dialog-error role="alert">${icon('alert', 16)}<span>${esc(d.error)}</span></div>` : ''}
        <div class="dialog-actions"><button class="btn btn-secondary" type="button" data-action="close-dialog" ${busy ? 'disabled' : ''}>先不恢复</button><button class="btn btn-primary" type="submit" ${busy ? 'disabled' : ''}>${busy ? '<span class="spinner" aria-hidden="true"></span>正在恢复…' : `${icon('rotate', 15)}<span>确认恢复账号</span>`}</button></div>
      </form>
    </section>
  </div>`
}

// ─────────────────────────────────────────────────────────────────────────────
// Events

function newClientId() {
  try { return crypto.randomUUID() } catch (_) {
    return 'admin-' + Date.now().toString(36) + '-' + Math.random().toString(36).slice(2, 10)
  }
}

function flushUsersSearch() {
  if (state.route.name !== 'users') return
  clearTimeout(state.users.debounce); state.users.debounce = null
  const query = state.users.draft.trim()
  if (query === state.users.query) return
  usersRoute({ query, page: 1 })
}

function flushSupportSearch() {
  if (state.route.name !== 'support') return
  clearTimeout(state.support.debounce); state.support.debounce = null
  const query = state.support.draft.trim()
  if (query === state.support.query) return
  supportRoute({ query, page: 1 })
}

function clearLoginError() {
  if (!state.login.error) return
  state.login.error = ''
  document.querySelector('.auth-card .banner-error')?.remove()
}

function handleFieldInput(target) {
  const field = target.dataset.field
  if (!field) return
  if (field === 'login-email') { state.login.email = target.value; clearLoginError(); return }
  if (field === 'login-password') { state.login.password = target.value; clearLoginError(); return }
  if (field === 'users-query') {
    state.users.draft = target.value
    clearTimeout(state.users.debounce)
    state.users.debounce = setTimeout(() => { state.users.debounce = null; flushUsersSearch() }, 260)
    return
  }
  if (field === 'support-query') {
    state.support.draft = target.value
    clearTimeout(state.support.debounce)
    state.support.debounce = setTimeout(() => { state.support.debounce = null; flushSupportSearch() }, 260)
    return
  }
  if (field === 'dialog-confirm') {
    if (state.dialog?.type === 'deletion') { state.dialog.confirmEmail = target.value; updateDialogValidation() }
    return
  }
  if (field === 'dialog-reason') {
    if (state.dialog) state.dialog.reason = target.value
    return
  }
  if (field === 'thread-draft') {
    if (state.thread.data) {
      state.thread.draft = target.value
      if (state.thread.composeError) {
        state.thread.composeError = ''
        const err = document.querySelector('.composer-error')
        if (err) err.remove()
      }
    }
  }
}

function handleFieldChange(target) {
  const field = target.dataset.field
  if (field === 'login-remember') { state.login.remember = !!target.checked; return }
  if (field === 'users-sort') { usersRoute({ query: state.users.draft.trim(), sort: validSort(target.value), page: 1 }) }
  if (field === 'support-filter') { supportRoute({ filter: target.value === 'unread' ? 'unread' : 'all', page: 1 }) }
}

async function onClick(event) {
  const actionEl = event.target.closest?.('[data-action]')
  if (!actionEl) return
  const action = actionEl.dataset.action
  if (action === 'skip-main') {
    event.preventDefault()
    const main = document.getElementById('main-content')
    if (main) main.focus()
    else findFocusable('login-email')?.focus()
    return
  }
  if (action === 'dialog-backdrop') {
    if (event.target.closest('[data-dialog-panel]')) return
    closeDialog()
    return
  }
  if (action === 'toggle-password') {
    if (state.login.busy) return
    state.login.showPassword = !state.login.showPassword
    state.focusAfterRender = 'login-toggle'
    render()
    return
  }
  if (action === 'logout') { event.preventDefault(); await logout(); return }
  if (action === 'close-dialog') { closeDialog(); return }
  if (action === 'refresh-overview') {
    if (!state.summary.loading) {
      // Show the spinning/disabled state immediately; loadSummary() alone only
      // flips the flag in memory and would render after the response arrives.
      state.summary.loading = true
      render()
      await Promise.allSettled([loadSummary(), loadOverviewAudit({ silent: true })])
    }
    return
  }
  if (action === 'retry-overview') { state.overviewSeq++; state.summarySeq++; state.summary.error = null; state.overviewAudit.error = null; state.summary.loading = true; state.overviewAudit.loading = true; render(); await Promise.allSettled([loadSummary(), loadOverviewAudit()]); return }
  if (action === 'retry-user') { state.user.seq++; state.user.error = null; state.user.loading = true; state.user.data = null; render(); await loadUserDetail(); return }
  if (action === 'retry-user-audit') { const pending = loadUserAudit(); render(); await pending; return }
  if (action === 'retry-users') { state.users.seq++; state.users.error = null; state.users.loading = true; render(); await loadUsers(); return }
  if (action === 'retry-support') { state.support.seq++; state.support.error = null; state.support.loading = true; render(); await loadSupport(); return }
  if (action === 'retry-thread') { state.thread.seq++; state.thread.error = null; state.thread.loading = true; state.thread.data = null; render(); await loadThread(); return }
  if (action === 'retry-notifications') { state.notifications.seq++; state.notifications.error = null; state.notifications.loading = true; render(); await loadNotifications(); return }
  if (action === 'retry-audit') { state.audit.seq++; state.audit.error = null; state.audit.loading = true; render(); await loadAudit(); return }

  if (action === 'users-status') { usersRoute({ query: state.users.draft.trim(), status: validStatus(actionEl.dataset.status), page: 1 }); return }
  if (action === 'users-page') { usersRoute({ query: state.users.draft.trim(), page: validPage(actionEl.dataset.page) }); return }
  if (action === 'users-clear') { state.users.draft = ''; usersRoute({ query: '', status: 'all', page: 1 }); return }
  if (action === 'support-filter') { supportRoute({ query: state.support.draft.trim(), filter: actionEl.dataset.filter === 'unread' ? 'unread' : 'all', page: 1 }); return }
  if (action === 'support-page') { supportRoute({ query: state.support.draft.trim(), page: validPage(actionEl.dataset.page) }); return }
  if (action === 'support-clear') { state.support.draft = ''; supportRoute({ query: '', filter: 'all', page: 1 }); return }
  if (action === 'support-clear-query') { state.support.draft = ''; supportRoute({ query: '', page: 1 }); return }
  if (action === 'notifications-read-all') { await markNotificationsRead({ all: true }); return }
  if (action === 'notification-read') { await markNotificationsRead({ ids: [actionEl.dataset.id] }); return }
  if (action === 'notification-open') { await openNotification(actionEl.dataset.id, actionEl.dataset.userId); return }
  if (action === 'notification-filter') { await notificationsRoute({ filter: actionEl.dataset.filter === 'unread' ? 'unread' : 'all' }); return }
  if (action === 'audit-action') { auditRoute({ action: actionEl.dataset.actionValue || '', page: 1 }); return }
  if (action === 'audit-page') { auditRoute({ page: validPage(actionEl.dataset.page) }); return }
  if (action === 'audit-clear-target') { auditRoute({ targetUserId: '', page: 1 }); return }
  if (action === 'audit-clear') { auditRoute({ action: '', targetUserId: '', page: 1 }); return }
  if (action === 'thread-load-older') { await loadOlderMessages(); return }
  if (action === 'open-delete') { if (state.user.data) openDialog('deletion', state.user.data); return }
  if (action === 'open-restore') { if (state.user.data) openDialog('restore', state.user.data); return }
}

function onInput(event) {
  const target = event.target.closest?.('[data-field]')
  if (target) handleFieldInput(target)
}
function onChange(event) {
  const target = event.target.closest?.('[data-field]')
  if (target) handleFieldChange(target)
}

function onSubmit(event) {
  const form = event.target.closest?.('form[data-form]')
  if (!form) return
  event.preventDefault()
  const kind = form.dataset.form
  if (kind === 'login') return submitLogin()
  if (kind === 'deletion') return submitDeletionDialog()
  if (kind === 'restore') return submitRestoreDialog()
  if (kind === 'reply') return sendReply()
}

function onClickCapture(event) {
  const a = event.target.closest?.('a[href^="#/"], a[href="#main-content"]')
  if (!a) return
  // A sheet/modal is a trap while open; nav links are behind the scrim anyway.
  if (state.dialog) event.preventDefault()
}

function onKeyDown(event) {
  if (state.dialog) {
    if (event.key === 'Escape') { event.preventDefault(); closeDialog(); return }
    if (event.key === 'Tab') {
      const panel = modalRoot.querySelector('[data-dialog-panel]')
      if (!panel) return
      const focusable = [...panel.querySelectorAll('button, input, textarea, select, a[href]')].filter((el) => !el.disabled && el.offsetParent !== null)
      if (!focusable.length) { event.preventDefault(); return }
      const first = focusable[0], last = focusable[focusable.length - 1]
      if (event.shiftKey && (document.activeElement === first || !panel.contains(document.activeElement))) { event.preventDefault(); last.focus() }
      else if (!event.shiftKey && document.activeElement === last) { event.preventDefault(); first.focus() }
    }
    return
  }
  if (event.key === 'Enter' || event.key === ' ') {
    const target = event.target
    if (target?.matches?.('.notice-main')) { /* reserved */ }
  }
  if ((event.metaKey || event.ctrlKey) && event.key === 'Enter' && event.target?.id === 'composer-draft') {
    event.preventDefault()
    sendReply()
  }
}

async function poll(force = false) {
  if (!api.isSignedIn || document.visibilityState === 'hidden') return
  if (state.pollBusy) return
  state.pollBusy = true
  try {
    await loadSummary({ silent: true })
    if (state.route.name === 'support-thread' && (state.thread.sending || state.thread.loadingOlder)) return
    if (state.route.name === 'overview') await loadOverviewAudit({ silent: true })
    else if (state.route.name === 'users') await loadUsers({ silent: true })
    else if (state.route.name === 'user') await loadUserDetail({ silent: true })
    else if (state.route.name === 'support') await loadSupport({ silent: true })
    else if (state.route.name === 'support-thread') await loadThread({ silent: true })
    else if (state.route.name === 'notifications') await loadNotifications({ silent: true })
    else if (state.route.name === 'audit') await loadAudit({ silent: true })
  } finally {
    state.pollBusy = false
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Boot

function installAndroidTouchFeedback() {
  if (!ANDROID_UI) return
  document.addEventListener('pointerdown', (event) => {
    if (event.button !== 0) return
    const target = event.target && typeof event.target.closest === 'function'
      ? event.target.closest('button, a[href], [role="button"]') : null
    if (!target || target.disabled || target.getAttribute('aria-disabled') === 'true') return
    const bridge = window.LumiAndroid
    if (bridge && typeof bridge.haptic === 'function') {
      try {
        if (target.matches('.bottom-link, .nav-link, .filter-chip, .segmented button, .support-chip')) bridge.haptic('selection')
        else if (target.matches('.btn-primary, .btn-danger, .auth-submit')) bridge.haptic('confirm')
        else if (target.matches('.icon-btn, .reveal-btn, .pager-btn, .toast-close, .btn-secondary, .btn-ghost')) bridge.haptic('soft')
      } catch (_) {}
    }
    const reduce = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches
    if (reduce || typeof target.animate !== 'function') return
    const rect = target.getBoundingClientRect()
    if (rect.width < 8 || rect.height < 8) return
    const style = getComputedStyle(target)
    const host = document.createElement('span')
    host.className = 'android-ripple'
    host.setAttribute('aria-hidden', 'true')
    Object.assign(host.style, {
      position: 'fixed', left: rect.left + 'px', top: rect.top + 'px',
      width: rect.width + 'px', height: rect.height + 'px',
      borderRadius: style.borderRadius, overflow: 'hidden', pointerEvents: 'none',
      zIndex: '2147483000',
    })
    const dot = document.createElement('span')
    const size = Math.hypot(
      Math.max(event.clientX - rect.left, rect.right - event.clientX),
      Math.max(event.clientY - rect.top, rect.bottom - event.clientY),
    ) * 2
    Object.assign(dot.style, {
      position: 'absolute', width: size + 'px', height: size + 'px', borderRadius: '50%',
      left: (event.clientX - rect.left - size / 2) + 'px',
      top: (event.clientY - rect.top - size / 2) + 'px',
      background: style.color, opacity: '0.16', transform: 'scale(0)',
    })
    host.appendChild(dot)
    document.body.appendChild(host)
    const remove = () => { if (host.isConnected) host.remove() }
    try {
      dot.animate([{ transform: 'scale(0)' }, { transform: 'scale(1)' }], {
        duration: 360, easing: 'cubic-bezier(0.2, 0, 0, 1)', fill: 'forwards',
      })
      const fade = host.animate([{ opacity: 1 }, { opacity: 0 }], {
        duration: 480, easing: 'cubic-bezier(0.2, 0, 0, 1)', fill: 'forwards',
      })
      fade.finished.then(remove, remove)
      setTimeout(remove, 850)
    } catch (_) { remove() }
  }, { passive: true })
}

function boot() {
  api.onAuthLost = handleAuthLost
  installAndroidTouchFeedback()
  document.addEventListener('click', onClickCapture, true)
  document.addEventListener('click', onClick)
  document.addEventListener('input', onInput)
  document.addEventListener('change', onChange)
  document.addEventListener('submit', onSubmit)
  document.addEventListener('keydown', onKeyDown)
  window.addEventListener('hashchange', onHashChange)
  window.addEventListener('focus', () => { if (api.isSignedIn) poll(true) })
  document.addEventListener('visibilitychange', () => { if (!document.hidden && api.isSignedIn) poll(true) })
  window.addEventListener('online', () => { if (api.isSignedIn) poll(true) })

  if (api.isSignedIn) {
    state.admin = api.session.admin
    state.wantTop = true
    const initialHash = location.hash || '#/overview'
    if (!location.hash) history.replaceState(null, '', '#/overview')
    handleRoute()
  } else {
    state.wantTop = true
    state.focusAfterRender = 'login-email'
    render()
  }
  setInterval(() => { poll(true) }, 25_000)
}

boot()

})();
