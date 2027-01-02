import { Controller } from "@hotwired/stimulus"
import { read, KEY } from "visit_memory"

export default class extends Controller {
  static targets = ["list", "status"]
  static values = { endpoint: String }
  connect() { this.favorites() }
  disconnect() { this.abort?.abort() }
  favorites() { this.load("favorites") }
  history() { this.load("history") }
  searches() {
    this.abort?.abort()
    this.listTarget.replaceChildren()
    for (const row of read().searches) {
      const item = document.createElement("p"), link = document.createElement("a")
      link.href = row.path; link.textContent = `検索条件を開く：${row.path}`; item.append(link); this.listTarget.append(item)
    }
    this.statusTarget.textContent = read().searches.length ? "保存した検索条件" : "検索条件はまだ保存されていません。"
  }
  async load(kind) {
    this.abort?.abort(); const abort = new AbortController(); this.abort = abort
    this.listTarget.replaceChildren()
    const ids = read()[kind].map(row => row.id)
    this.statusTarget.textContent = kind === "history" ? "最近見た店舗" : "保存した店舗"
    if (!ids.length) { this.statusTarget.textContent += "はまだありません。"; return }
    try {
      const response = await fetch(this.endpointValue, { method: "POST", signal: abort.signal, headers: { "Content-Type": "application/json", "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "" }, body: JSON.stringify({ ids }) })
      if (!response.ok) throw new Error("load failed")
      const html = await response.text()
      if (abort.signal.aborted || this.abort !== abort) return
      this.listTarget.innerHTML = html // Same-origin, escaped server-rendered facts; stored strings are never HTML.
    } catch (error) { if (error.name !== "AbortError") this.statusTarget.textContent = "現在の店舗情報を取得できませんでした。再度お試しください。" }
  }
  clear() {
    this.abort?.abort()
    try { localStorage.removeItem(KEY); this.listTarget.replaceChildren(); this.statusTarget.textContent = "このブラウザの保存情報を削除しました。" }
    catch (_) { this.statusTarget.textContent = "このブラウザでは保存情報を操作できません。" }
  }
}
