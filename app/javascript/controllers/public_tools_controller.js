import { Controller } from "@hotwired/stimulus"
import { read, write, safeSearch } from "visit_memory"

export default class extends Controller {
  static targets = ["favorite", "status"]
  static values = { url: String, title: String, shopId: Number, track: Boolean, confirmedEvent: String }
  connect() {
    if (this.shopIdValue > 0) {
      const data = read()
      data.history = [{ id: this.shopIdValue, at: Date.now() }, ...data.history.filter(row => row.id !== this.shopIdValue)].slice(0, 20)
      write(data)
    }
    this.refresh()
    // Only the successful, CSRF-protected server submission sets this marker.
    if (this.confirmedEventValue === "submit_smoking_report" && this.trackValue && typeof window.gtag === "function") window.gtag("event", "submit_smoking_report", { item_id: this.shopIdValue })
    this.confirmedEventValue = ""
  }
  refresh() {
    if (!this.hasFavoriteTarget) return
    const saved = read().favorites.some(row => row.id === this.shopIdValue)
    this.favoriteTarget.textContent = saved ? "保存済み（解除）" : "店舗を保存"
    this.favoriteTarget.setAttribute("aria-pressed", String(saved))
  }
  toggleFavorite(event) {
    const data = read(), saved = data.favorites.some(row => row.id === this.shopIdValue)
    if (!saved && data.favorites.length >= 50) { this.message("保存できる店舗は50件までです。"); return }
    data.favorites = saved ? data.favorites.filter(row => row.id !== this.shopIdValue) : [{ id: this.shopIdValue, at: Date.now() }, ...data.favorites]
    if (!write(data)) { this.message("このブラウザでは保存できません。"); return }
    this.refresh(); this.message(saved ? "保存を解除しました。" : "このブラウザに保存しました。")
    this.track(event, saved ? "remove_saved_shop" : "save_shop")
  }
  saveSearch(event) {
    const path = safeSearch(this.urlValue)
    if (!path) return
    const data = read()
    data.searches = [{ path, at: Date.now() }, ...data.searches.filter(row => row.path !== path)].slice(0, 10)
    if (!write(data)) { this.message("このブラウザでは保存できません。"); return }
    this.message("検索条件をこのブラウザに保存しました。")
    this.track(event, "save_search")
  }
  shareUrl(method) {
    const url = new URL(this.urlValue)
    url.searchParams.set("utm_source", method); url.searchParams.set("utm_medium", "share")
    return url.href
  }
  async share(event) {
    if (!navigator.share) { await this.copy(event); return }
    try { await navigator.share({ title: this.titleValue, url: this.shareUrl("native") }); this.track(event, "share", "native") }
    catch (error) { if (error.name !== "AbortError") this.message("共有できませんでした。URLのコピーをご利用ください。") }
  }
  async copy(event) {
    try { await navigator.clipboard.writeText(this.shareUrl("copy")); this.message("URLをコピーしました。"); this.track(event, "copy_link", "copy") }
    catch (_) {
      const input = document.createElement("input"); input.readOnly = true; input.value = this.shareUrl("copy")
      this.statusTarget.replaceChildren(input); input.focus(); input.select()
    }
  }
  trackShare(event) { this.track(event, "share", event.currentTarget.dataset.method) }
  track(event, name, method) {
    if (event.isTrusted && this.trackValue && typeof window.gtag === "function") window.gtag("event", name, { method, content_type: this.shopIdValue ? "shop" : "page", item_id: this.shopIdValue || new URL(this.urlValue).pathname })
  }
  message(text) { this.statusTarget.textContent = text }
}
