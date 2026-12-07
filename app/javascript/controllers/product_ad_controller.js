import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { context: String }
  connect() {
    this.items = []
    if (!this.element.children.length) this.element.appendChild(document.createElement("span"))
    this.abort = new AbortController()
    this.observer = new IntersectionObserver(entries => {
      if (entries.some(entry => entry.isIntersecting)) { this.observer.disconnect(); this.load() }
    }, { rootMargin: "300px" })
    // A hidden placeholder cannot intersect; reserve only a one-pixel sentinel until loaded.
    this.element.hidden = false
    this.element.style.minHeight = "1px"
    this.observer.observe(this.element)
    this.visibility = () => this.scheduleView()
    document.addEventListener("visibilitychange", this.visibility)
  }
  async load() {
    try {
      const response = await fetch("/product_ads/serve", { method: "POST", signal: this.abort.signal, credentials: "same-origin",
        headers: { "Content-Type": "application/json", "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "" },
        body: JSON.stringify({ context: this.contextValue }) })
      if (response.status === 204 || !response.ok) { this.element.hidden = true; return }
      const data = await response.json()
      this.element.replaceChildren()
      for (const result of (data.items || [data])) {
        const container = document.createElement("div")
        container.innerHTML = result.html
        this.element.appendChild(container)
        const item = { element: container, token: result.token, viewed: false, isViewable: false }
        this.items.push(item)
        this.event("display", item)
      }
      this.viewObserver = new IntersectionObserver(entries => {
        for (const entry of entries) {
          const item = this.items.find(item => item.element === entry.target)
          if (item) item.isViewable = entry.intersectionRatio >= 0.5
        }
        this.scheduleView()
      }, { threshold: [0, 0.5] })
      this.items.forEach(item => this.viewObserver.observe(item.element))
    } catch (error) { if (error.name !== "AbortError") this.element.hidden = true }
  }
  scheduleView() {
    for (const item of this.items) {
      clearTimeout(item.timer)
      if (item.isViewable && !document.hidden && !item.viewed) item.timer = setTimeout(() => this.event("view", item), 1100)
    }
  }
  async event(kind, item) {
    if (!item?.token) return
    try {
      const response = await fetch("/product_ads/events", { method: "POST", credentials: "same-origin", keepalive: true,
        headers: { "Content-Type": "application/json", "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "" },
        body: JSON.stringify({ token: item.token, kind }) })
      const result = await response.json()
      if (kind === "view" && result.accepted) item.viewed = true
      if (result.accepted && typeof window.gtag === "function") window.gtag("event", `product_ad_${kind}`, { ...result.dimensions, transport_type: "beacon" })
    } catch (_) { /* Never interrupt navigation or the page for ad measurement. */ }
  }
  disconnect() {
    this.abort?.abort(); this.observer?.disconnect(); this.viewObserver?.disconnect(); this.items?.forEach(item => clearTimeout(item.timer))
    document.removeEventListener("visibilitychange", this.visibility)
    this.element.replaceChildren()
  }
}
