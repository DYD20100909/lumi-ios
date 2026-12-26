// Zero-dependency client for the Lumi admin API.
// Every request uses an admin Bearer token (never cookies), and tokens live in
// browser storage only. This module is importable in Node tests by injection.

export const DEFAULT_API_BASE = 'https://lumi.dyd20100909.online'
export const SESSION_KEY = 'lumi.admin.session.v1'

export class ApiError extends Error {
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

export function normalizeBase(value) {
  return String(value || DEFAULT_API_BASE).trim().replace(/\/+$/, '')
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

export class AdminApi {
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
    this._refreshPromise = (async () => {
      let response
      try {
        response = await this.fetchImpl(`${this.baseUrl}/admin/auth/refresh`, {
          method: 'POST',
          headers: { Accept: 'application/json', 'Content-Type': 'application/json' },
          body: JSON.stringify({ refreshToken }),
          cache: 'no-store',
          credentials: 'omit',
          mode: 'cors',
        })
      } catch (_) {
        throw new ApiError({ status: 0, code: 'network_error', message: '连不上管理服务，请检查网络后再试。' })
      }
      const payload = await this._read(response)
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
    try {
      return await this._refreshPromise
    } finally {
      this._refreshPromise = null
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
