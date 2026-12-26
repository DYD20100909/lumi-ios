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

export function icon(name, size = 18, extraClass = '') {
  const body = ICONS[name] || ICONS.info
  return `<svg class="icon ${extraClass}" width="${Number(size)}" height="${Number(size)}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true" focusable="false">${body}</svg>`
}

export function brandMark(size = 40) {
  return `<img class="brand-mark" src="assets/admin-mark.svg" width="${size}" height="${size}" alt="" decoding="async">`
}
