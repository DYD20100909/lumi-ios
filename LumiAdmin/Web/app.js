import { AdminApi, DEFAULT_API_BASE, normalizeBase } from './api.js'
import {
  escapeHTML as esc, deletionEmailError, formatDateTime, formatDate,
  formatRelative, formatClock, formatBytes, statusInfo, categoryLabel, actionInfo,
  displayName, initialsFor, shortId, deletionInfo, deletionRemainText, greetingFor,
  mergeMessages, messageDayGroups, canReplyTo, errorCopy, dayLabel,
} from './format.js'
import { icon, brandMark } from './ui.js'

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
    notifications: { items: [], unreadCount: 0, filter: 'all', loading: false, error: null, busy: false, seq: 0 },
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
  } else if (route.name === 'users') {
    await loadUsers()
  } else if (route.name === 'user') {
    await loadUserDetail()
  } else if (route.name === 'support') {
    await loadSupport()
  } else if (route.name === 'support-thread') {
    await loadThread()
  } else if (route.name === 'notifications') {
    await loadNotifications()
  } else if (route.name === 'audit') {
    await loadAudit()
  }
}

function onHashChange() {
  if (!api.isSignedIn) { render(); return }
  handleRoute()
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
      state.lastAnimatedRoute = routeKey
    }
    modalRoot.innerHTML = state.dialog ? dialogHTML() : ''
    document.body.classList.toggle('dialog-open', !!state.dialog)
    document.title = `${routeTitle(state.route)} · 拾光 Lumi 管理台`
  }

  if (state.wantTop) {
    window.scrollTo(0, 0)
    state.wantTop = false
  } else {
    window.scrollTo(0, scrollY)
  }

  if (active) {
    const next = findFocusable(active.key)
    if (next) {
      next.focus({ preventScroll: true })
      if (active.start !== null && typeof next.setSelectionRange === 'function') {
        try { next.setSelectionRange(active.start, active.end) } catch (_) {}
      }
    }
  }

  if (state.focusAfterRender) {
    const next = findFocusable(state.focusAfterRender)
    state.focusAfterRender = null
    if (next) next.focus({ preventScroll: true })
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
    const changed = !isSameJson(data, state.summary.data)
    state.summary.data = data
    state.summary.loading = false
    state.summary.error = null
    if (data?.serverTime) {
      const offset = Date.parse(data.serverTime) - Date.now()
      if (Number.isFinite(offset)) state.serverOffset = offset
    }
    updateChrome()
    if (state.route.name === 'overview' && (changed || !silent)) render()
  } catch (error) {
    if (seq !== state.summarySeq) return
    if (error?.relogin) { handleAuthLost(error); return }
    state.summary.loading = false
    if (state.summary.data) {
      if (silent) reportTransient(error)
      else showToast(errorCopy(error), 'error')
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

async function markNotificationsRead({ ids = null, all = false }) {
  if (state.notifications.busy) return false
  state.notifications.busy = true
  state.notifications.error = null
  render()
  try {
    await api.markNotificationsRead(all ? { all: true } : { ids: ids || [] })
    state.notifications.busy = false
    await Promise.all([loadNotifications(), loadSummary({ silent: true })])
    return true
  } catch (error) {
    state.notifications.busy = false
    if (error?.relogin) { handleAuthLost(error); return false }
    state.notifications.error = error
    render()
    return false
  }
}

async function openNotification(id, userId) {
  if (state.notifications.busy) return
  const item = state.notifications.items.find((it) => it.id === id)
  if (item && !item.readAt) await markNotificationsRead({ ids: [id] })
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
        showToast(errorCopy(error), 'error')
        render()
        await loadUserDetail({ silent: true })
        return
      }
      render()
    } else {
      d.error = errorCopy(error)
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
    await refreshSummaryAndUnread()
    await loadUserAudit({ silent: true })
    render()
    showToast('账号已恢复为正常，用户可以重新登录。', 'success')
  } catch (error) {
    if (error?.relogin) { handleAuthLost(error); return }
    d.busy = false; d.error = errorCopy(error)
    render()
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Markup helpers

function userAvatar(user, sizeClass = '') {
  return `<span class="avatar ${sizeClass}" aria-hidden="true">${esc(initialsFor(user))}</span>`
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
    ${action ? `<button class="btn btn-secondary" type="button" data-action="${esc(action)}">${icon('refresh', 15)}${esc(actionLabel)}</button>` : ''}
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
      <button class="pager-btn" type="button" data-action="${esc(action)}" data-page="${current - 1}" ${current <= 1 ? 'disabled' : ''} aria-label="上一页">${icon('chevronLeft', 16)}</button>
      <span class="pager-page" aria-current="page">${current} / ${pages}</span>
      <button class="pager-btn" type="button" data-action="${esc(action)}" data-page="${current + 1}" ${current >= pages ? 'disabled' : ''} aria-label="下一页">${icon('chevronRight', 16)}</button>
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
  return `<a class="${mobile ? 'bottom-link' : 'nav-link'} ${active ? 'is-active' : ''}" href="${item.href}" ${active ? 'aria-current="page"' : ''}>
    <span class="nav-icon">${icon(item.icon, mobile ? 21 : 19)}</span>
    <span class="nav-label">${esc(item.label)}</span>
    ${item.badge ? `<span class="nav-badge" data-unread-badge ${count > 0 ? '' : 'hidden'}>${count > 99 ? '99+' : count}</span>` : ''}
  </a>`
}

function shellHTML() {
  const admin = state.admin || api.session?.admin || { email: '', name: '', role: '' }
  const adminName = String(admin.name || '').trim() || '管理员'
  return `<div class="app-shell">
    <aside class="sidebar">
      <a class="side-brand" href="#/overview" aria-label="拾光 Lumi 管理台 · 概览">${brandMark(42)}<span><strong>拾光 Lumi</strong><small>管理台</small></span></a>
      <div class="side-label">工作台</div>
      <nav class="side-nav" aria-label="主导航">${NAV.map((item) => navLink(item, false)).join('')}</nav>
      <div class="side-privacy">${icon('shield', 16)}<p>只看必要的信息。<br>日记、AI 对话、照片与同步内容不会出现在这里。</p></div>
      <div class="side-account">
        <span class="avatar avatar-admin" aria-hidden="true">${esc(initialsFor(admin))}</span>
        <span class="side-account-copy"><strong>${esc(adminName)}</strong><small>${esc(admin.email || '')}</small></span>
        <button class="icon-btn" type="button" data-action="logout" aria-label="退出登录" title="退出登录">${icon('logout', 18)}</button>
      </div>
    </aside>
    <header class="mobile-top">
      <a class="mobile-brand" href="#/overview" aria-label="拾光 Lumi 管理台 · 概览">${brandMark(30)}<span><strong>拾光 Lumi</strong><small>管理台</small></span></a>
      <div class="mobile-top-right">${envBadge()}<button class="icon-btn" type="button" data-action="logout" aria-label="退出登录" title="退出登录">${icon('logout', 18)}</button></div>
    </header>
    <div class="workspace" id="main-content" tabindex="-1">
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
    <button class="icon-btn refresh-btn ${state.summary.loading ? 'is-spinning' : ''}" type="button" data-action="refresh-overview" aria-label="刷新概览" title="刷新概览" ${state.summary.loading ? 'disabled' : ''}>${icon('refresh', 18)}</button>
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
    <section class="stats-grid" aria-label="账号与客服概览">${stats.map(card).join('')}</section>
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
      <section class="privacy-panel">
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
          <a class="user-email" href="#/users/${encodeURIComponent(user.id)}">${esc(user.email)}</a>
          ${statusPill(user.status)}
        </div>
        <div class="user-name-row"><span class="user-name">${esc(displayName(user))}</span><span class="dot-sep">·</span><span class="user-status-hint">${esc(statusPart)}</span></div>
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
    return `<button class="filter-chip ${us.status === f.value ? 'is-active' : ''}" type="button" data-action="users-status" data-status="${f.value}" aria-pressed="${us.status === f.value}">${esc(f.label)}${count != null ? `<span>${count}</span>` : ''}</button>`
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
    content = emptyBlock('users', hasFilter ? '没有找到符合条件的用户' : '还没有用户', hasFilter ? '换一个关键词，或清空状态筛选再看看。' : '当有人注册拾光云后，这里就会出现账号。', hasFilter ? `<button class="btn btn-secondary" type="button" data-action="users-clear">清空筛选</button>` : '')
  } else {
    const hasFilter = us.query || us.status !== 'all'
    content = `<div class="result-count"><span><strong>${us.total}</strong> 位用户${us.query ? `匹配“${esc(us.query)}”` : ''}</span>${hasFilter ? '<button class="text-link result-clear" type="button" data-action="users-clear">清空筛选</button>' : ''}</div>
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
          <p class="profile-email">${icon('mail', 15)}<span>${esc(user.email)}</span></p>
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
        <div class="thread-title-row"><strong>${esc(item.email)}</strong>${item.name ? `<span>${esc(item.name)}</span>` : ''}${item.accountStatus === 'user_deleted' ? `<span class="status-pill tone-deleted">用户端已注销</span>` : ''}</div>
        <p class="thread-preview">${isMine ? '<span class="preview-prefix">你：</span>' : '<span class="preview-prefix">用户：</span>'}${esc(last.text || '还没有消息')}</p>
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
        <button role="tab" type="button" class="${sp.filter === 'all' ? 'is-active' : ''}" data-action="support-filter" data-filter="all" aria-selected="${sp.filter === 'all'}">全部</button>
        <button role="tab" type="button" class="${sp.filter === 'unread' ? 'is-active' : ''}" data-action="support-filter" data-filter="unread" aria-selected="${sp.filter === 'unread'}">未读${Number(state.summary.data?.support?.unreadThreads) > 0 ? ` <span class="seg-count">${Number(state.summary.data.support.unreadThreads)}</span>` : ''}</button>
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
    content = emptyBlock('support', sp.filter === 'unread' ? '没有未读的客服消息' : (sp.query ? '没有找到对应的客服线程' : '还没有客服消息'), sp.filter === 'unread' ? '所有用户的留言都已经看过了。' : (sp.query ? '换个关键词试试，搜索只查邮箱和昵称。' : '当用户在 App 里发来客服消息时，会出现在这里。'), sp.query ? `<button class="btn btn-secondary" type="button" data-action="support-clear">清空搜索</button>` : '')
  } else {
    const hasFilter = sp.query || sp.filter === 'unread'
    content = `<div class="result-count"><span><strong>${sp.total}</strong> 个会话${sp.query ? `匹配“${esc(sp.query)}”` : ''}</span>${hasFilter ? '<button class="text-link result-clear" type="button" data-action="support-clear">清空筛选</button>' : ''}</div>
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
      <div class="thread-head-copy"><p class="eyebrow">客服会话</p><strong class="thread-email">${esc(user.email)}</strong><span class="thread-sub">${user.name ? esc(user.name) + ' · ' : ''}${esc(statusInfo(user.accountStatus || (user.status || 'active')).label)}</span></div>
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

function notificationHTML(n) {
  const unread = !n.readAt
  return `<article class="notice-card ${unread ? 'is-unread' : ''}">
    <span class="notice-icon ${unread ? 'is-unread' : ''}">${icon('support', 18)}</span>
    <div class="notice-copy">
      <div class="notice-title"><strong>${esc(n.title || '通知')}</strong>${unread ? '<span class="unread-dot" aria-label="未读"></span>' : ''}</div>
      <p>${esc(n.body || '')}</p>
      <time datetime="${esc(n.createdAt)}" title="${esc(formatDateTime(n.createdAt))}">${esc(formatRelative(n.createdAt, now()))} · ${esc(formatDateTime(n.createdAt))}</time>
    </div>
    <div class="notice-actions">
      ${n.payload?.userId ? `<button class="btn btn-secondary btn-small" type="button" data-action="notification-open" data-id="${esc(n.id)}" data-user-id="${esc(n.payload.userId)}">${unread ? '标为已读并打开会话' : '打开会话'}${icon('arrowRight', 14)}</button>` : ''}
      ${unread ? `<button class="btn btn-ghost btn-small" type="button" data-action="notification-read" data-id="${esc(n.id)}">标为已读</button>` : '<span class="read-label">已读</span>'}
    </div>
  </article>`
}

function notificationsHTML() {
  const ns = state.notifications
  const tabs = `<div class="segmented" role="tablist" aria-label="通知筛选">
    <button role="tab" type="button" class="${ns.filter === 'all' ? 'is-active' : ''}" data-action="notification-filter" data-filter="all" aria-selected="${ns.filter === 'all'}">全部</button>
    <button role="tab" type="button" class="${ns.filter === 'unread' ? 'is-active' : ''}" data-action="notification-filter" data-filter="unread" aria-selected="${ns.filter === 'unread'}">未读${ns.unreadCount > 0 ? ` <span class="seg-count">${ns.unreadCount}</span>` : ''}</button>
  </div>`
  const actions = `${tabs}<button class="btn btn-secondary btn-small" type="button" data-action="notifications-read-all" ${ns.unreadCount <= 0 || ns.busy ? 'disabled' : ''}>${icon('check', 14)}全部标为已读</button>`
  let content
  if (ns.error && !ns.items.length) content = errorBlock('bell', '通知没有加载出来', ns.error, 'retry-notifications')
  else if (ns.loading && !ns.items.length) content = `<div class="panel-list" aria-busy="true">${skeletonCards(3)}<span class="sr-only" role="status">正在加载通知…</span></div>`
  else if (!ns.items.length) content = emptyBlock('bell', ns.filter === 'unread' ? '没有未读通知' : '还没有通知', ns.filter === 'unread' ? '有人给你发新的客服消息时会出现在这里。' : '用户给客服发来新消息时，管理端会在这里收到通知。')
  else if (ns.items.every((it) => it.readAt) && ns.filter === 'unread') content = emptyBlock('bell', '没有未读通知', '所有未读消息都已经看过。')
  else content = `<div class="result-count"><span><strong>${ns.unreadCount}</strong> 条未读 · 最近通知</span></div><div class="notice-list">${ns.items.map(notificationHTML).join('')}</div>`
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
  const chips = AUDIT_ACTIONS.map((a) => `<button type="button" class="filter-chip ${au.action === a.value ? 'is-active' : ''}" data-action="audit-action" data-action-value="${a.value}" aria-pressed="${au.action === a.value}">${esc(a.label)}</button>`).join('')
  const targetChip = au.targetUserId ? `<span class="active-filter">${icon('users', 13)}只此账号<span class="mono-chip">${esc(shortId(au.targetUserId, 10))}</span><button type="button" data-action="audit-clear-target" aria-label="清除账号筛选" title="清除账号筛选">${icon('close', 13)}</button></span>` : ''
  let content
  if (au.error && !au.items.length) content = errorBlock('audit', '操作记录没有加载出来', au.error, 'retry-audit')
  else if (au.loading && !au.items.length) content = `<div class="panel-list" aria-busy="true">${skeletonCards(4)}<span class="sr-only" role="status">正在加载操作记录…</span></div>`
  else if (!au.items.length) content = emptyBlock('audit', au.action || au.targetUserId ? '没有符合条件的记录' : '还没有操作记录', au.action || au.targetUserId ? '换一个动作筛选，或清除账号筛选再看看。' : '申请注销、恢复账号、客服回复和读取都会记录在这里。', au.action || au.targetUserId ? `<button class="btn btn-secondary" type="button" data-action="audit-clear">清空筛选</button>` : '')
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
      <p class="dialog-email">${icon('mail', 15)}<span>${esc(d.email)}</span></p>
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

function handleFieldInput(target) {
  const field = target.dataset.field
  if (!field) return
  if (field === 'login-email') { state.login.email = target.value; if (state.login.error) state.login.error = ''; return }
  if (field === 'login-password') { state.login.password = target.value; if (state.login.error) state.login.error = ''; return }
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
  if (action === 'refresh-overview') { if (!state.summary.loading) { await Promise.allSettled([loadSummary(), loadOverviewAudit({ silent: true })]) } return }
  if (action === 'retry-overview') { state.overviewSeq++; state.summarySeq++; state.summary.error = null; state.overviewAudit.error = null; state.summary.loading = true; state.overviewAudit.loading = true; render(); await Promise.allSettled([loadSummary(), loadOverviewAudit()]); return }
  if (action === 'retry-user') { state.user.seq++; state.user.error = null; state.user.loading = true; state.user.data = null; render(); await loadUserDetail(); return }
  if (action === 'retry-user-audit') { await loadUserAudit(); return }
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
  if (action === 'notifications-read-all') { await markNotificationsRead({ all: true }); return }
  if (action === 'notification-read') { await markNotificationsRead({ ids: [actionEl.dataset.id] }); return }
  if (action === 'notification-open') { await openNotification(actionEl.dataset.id, actionEl.dataset.userId); return }
  if (action === 'notification-filter') { state.notifications.filter = actionEl.dataset.filter === 'unread' ? 'unread' : 'all'; state.wantTop = false; await loadNotifications(); return }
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
      if (!focusable.length) return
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

function boot() {
  api.onAuthLost = handleAuthLost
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
