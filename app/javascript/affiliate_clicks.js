// One delegated handler covers dynamically inserted map and product-ad links too.
function affiliateLink(event) {
  const link = event.target.closest?.('a')
  const wrapper = link?.closest('[data-affiliate-click-url]')
  if (!link || (!link.hasAttribute('data-affiliate-click') && !wrapper) || !event.isTrusted || event.defaultPrevented || (event.type === 'click' && event.button !== 0) || (event.type === 'auxclick' && event.button !== 1)) return
  const url = new URL(wrapper?.dataset.affiliateClickUrl || link.href, location.href)
  if (url.origin !== location.origin || url.pathname !== '/affiliate_clicks') return
  event.preventDefault()
  event.stopImmediatePropagation()
  const separate = link.target === '_blank' || event.ctrlKey || event.metaKey || event.shiftKey || event.button === 1
  const popup = separate ? window.open('about:blank', '_blank') : null
  if (popup) popup.opener = null
  const navigate = destination => {
    if (popup && !popup.closed) popup.location.replace(destination)
    else location.assign(destination)
  }
  const abort = new AbortController()
  const timeout = setTimeout(() => abort.abort(), 4000)
  fetch(url.pathname, { method: 'POST', credentials: 'same-origin', keepalive: true, signal: abort.signal,
    headers: { 'Content-Type': 'application/json', 'Accept': 'application/json', 'X-CSRF-Token': document.querySelector('meta[name="csrf-token"]')?.content || '' },
    body: JSON.stringify({ token: url.searchParams.get('token') })
  }).then(async response => {
    if (response.status === 204) { popup?.close(); return }
    if (!response.ok) { popup?.close(); return }
    const result = await response.json()
    let navigated = false
    const finish = () => { if (!navigated) { navigated = true; navigate(result.destination) } }
    if (result.eligible && typeof window.gtag === 'function') {
      setTimeout(finish, 400)
      try { window.gtag('event', 'affiliate_click', { ...result.dimensions, transport_type: 'beacon', event_callback: finish, event_timeout: 350 }) } catch (_) { finish() }
    } else finish()
  }).catch(() => navigate(url.href)).finally(() => clearTimeout(timeout)) // Local fallback still checks bots and registered destinations.
}
document.addEventListener('click', affiliateLink, true)
document.addEventListener('auxclick', affiliateLink, true)
document.addEventListener('turbo:before-prefetch', event => {
  if (event.target.closest?.('a[data-affiliate-click], a[href*="/affiliate_clicks"], a[href*="kind=affiliate_click"], [data-affiliate-click-url]')) event.preventDefault()
})
