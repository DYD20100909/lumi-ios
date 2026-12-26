// Pure formatting / validation helpers shared by the UI and the tests.

export function escapeHTML(value) {
  return String(value ?? '').replace(/[&<>"']/g, (ch) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  }[ch]))
}

export function normalizeEmail(value) {
  return String(value ?? '').trim().toLowerCase()
}

export function deletionEmailError(input, email) {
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

export function formatDateTime(iso) {
  const d = DATE(iso)
  if (!d) return '—'
  return `${d.getFullYear()}年${d.getMonth() + 1}月${d.getDate()}日 ${pad(d.getHours())}:${pad(d.getMinutes())}`
}

export function formatDate(iso) {
  const d = DATE(iso)
  if (!d) return '—'
  return `${d.getFullYear()}年${d.getMonth() + 1}月${d.getDate()}日`
}

export function formatShortDate(iso) {
  const d = DATE(iso)
  if (!d) return '—'
  return `${d.getMonth() + 1}月${d.getDate()}日`
}

export function formatClock(iso) {
  const d = DATE(iso)
  if (!d) return '—'
  return `${pad(d.getHours())}:${pad(d.getMinutes())}`
}

export function dayKey(iso) {
  const d = DATE(iso)
  if (!d) return ''
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`
}

export function dayLabel(iso, now = new Date()) {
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
export function formatRelative(iso, nowMs = Date.now()) {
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

export function formatBytes(value) {
  const n = Number(value)
  if (!Number.isFinite(n) || n < 0) return '—'
  if (n < 1024) return `${Math.round(n)} B`
  if (n < 1024 * 1024) return `${(n / 1024).toFixed(n < 10240 ? 1 : 0)} KB`
  if (n < 1024 * 1024 * 1024) return `${(n / 1024 / 1024).toFixed(1)} MB`
  return `${(n / 1024 / 1024 / 1024).toFixed(2)} GB`
}

export function statusInfo(status) {
  switch (status) {
    case 'active': return { label: '正常', tone: 'active', hint: '账号可以正常登录与同步' }
    case 'pending_deletion': return { label: '注销中 · 用户恢复期', tone: 'pending', hint: '用户重新登录会自动取消注销' }
    case 'user_deleted': return { label: '用户已注销 · 管理员恢复期', tone: 'deleted', hint: '只能管理员恢复；不能重新申请注销' }
    default: return { label: status || '未知', tone: 'neutral', hint: '' }
  }
}

export function categoryLabel(category) {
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

export function actionInfo(action) {
  switch (action) {
    case 'user.deletion.request': return { label: '申请注销', tone: 'danger', icon: 'trash' }
    case 'user.deletion.restore': return { label: '恢复账号', tone: 'ok', icon: 'rotate' }
    case 'support.reply': return { label: '客服回复', tone: 'accent', icon: 'send' }
    case 'support.read': return { label: '客服已读', tone: 'neutral', icon: 'check' }
    default: return { label: action || '操作', tone: 'neutral', icon: 'activity' }
  }
}

export function displayName(user) {
  const name = String(user?.name ?? '').trim()
  return name || '未设置昵称'
}

export function firstGrapheme(text) {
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

export function initialsFor(user) {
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

export function shortId(value, len = 8) {
  const s = String(value ?? '')
  return s.length > len ? s.slice(0, len) + '…' : s
}

const DAY = 86_400_000

export function deletionInfo(user, nowMs = Date.now()) {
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

export function deletionRemainText(info) {
  if (!info) return ''
  if (info.remainingMs <= 0) return '即将处理'
  return `还剩 ${info.remainDays} 天`
}

export function greetingFor(date = new Date()) {
  const h = date.getHours()
  if (h < 6) return '夜深了'
  if (h < 12) return '上午好'
  if (h < 18) return '下午好'
  return '晚上好'
}

/** Merge a freshly fetched page into already-loaded older messages. */
export function mergeMessages(existing, incoming) {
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

export function messageDayGroups(messages) {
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

export function isDeletableStatus(status) {
  return status === 'active' || status === 'pending_deletion'
}

export function canReplyTo(user) {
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

export function errorCopy(error) {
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
