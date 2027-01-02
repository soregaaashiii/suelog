export const KEY = "suelog.visit-memory.v1"
const MAX_AGE = 90 * 86400000
export const empty = () => ({ favorites: [], history: [], searches: [] })
export function safeSearch(value, origin = location.origin) {
  try {
    const url = new URL(value, origin)
    if (url.origin !== origin || !/^\/(?:$|map$|(?:areas|stations|chains|umeda|namba)(?:\/[a-zA-Z0-9_%\-]+)*$)/.test(url.pathname) || url.href.length > 1500) return null
    return url.pathname + url.search
  } catch (_) { return null }
}
export function read(storage = null, now = Date.now(), origin = location.origin) {
  try {
    storage ||= globalThis.localStorage
    const raw = storage.getItem(KEY) || "null"
    if (raw.length > 65536) return empty()
    const data = JSON.parse(raw) || empty()
    const result = empty()
    for (const [key, limit] of [["favorites", 50], ["history", 20]]) {
      const seen = new Set()
      result[key] = (Array.isArray(data[key]) ? data[key] : []).filter(row => {
        if (!Number.isSafeInteger(row?.id) || row.id < 1 || row.id > 999999999999 || !Number.isFinite(row.at) || seen.has(row.id)) return false
        if (key !== "favorites" && !(row.at <= now && row.at >= now - MAX_AGE)) return false
        seen.add(row.id)
        return true
      }).slice(0, limit).map(({ id, at }) => ({ id, at }))
    }
    result.searches = (Array.isArray(data.searches) ? data.searches : []).filter(row =>
      row?.at <= now && row.at >= now - MAX_AGE && safeSearch(row.path, origin)).slice(0, 10)
      .map(row => ({ path: safeSearch(row.path, origin), at: row.at }))
    return result
  } catch (_) { return empty() }
}
export function write(data, storage = null) {
  try { (storage || globalThis.localStorage).setItem(KEY, JSON.stringify(data)); return true } catch (_) { return false }
}
