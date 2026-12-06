import { Controller } from "@hotwired/stimulus"

// Shared by picker instances across Turbo visits; bounded and short lived.
const choicesCache = new Map()
function cachedChoices(endpoint, params) {
  const url = new URL(endpoint, location.origin)
  Object.entries(params).forEach(([key, value]) => { if (value) url.searchParams.set(key, value) })
  const key = url.href
  const cached = choicesCache.get(key)
  if (cached && cached.expires > Date.now()) return cached.promise
  const entry = { expires: Date.now() + 30000 }
  entry.promise = fetch(url, { headers: { Accept: "application/json" } }).then(async response => {
    if (!response.ok) throw new Error("choices unavailable")
    const data = await response.json()
    const age = Number(response.headers.get("Cache-Control")?.match(/max-age=(\d+)/)?.[1] || 0)
    entry.expires = Date.now() + Math.min(age, 30) * 1000
    return data
  }).catch(error => { if (choicesCache.get(key) === entry) choicesCache.delete(key); throw error })
  choicesCache.set(key, entry)
  if (choicesCache.size > 80) choicesCache.delete(choicesCache.keys().next().value)
  return entry.promise
}

export default class extends Controller {
  static targets = ["value", "station", "legacy", "label", "trigger", "dialog", "query", "selectedLabel", "breadcrumbs", "status", "recent", "popular", "choices", "choicesTitle", "apply"]
  static values = { endpoint: String, searchRoot: String, selected: Object, initial: Object, formAction: String, registration: Boolean }
  get entityName() { return "エリア" }
  get browseDirectChoices() { return true }
  get recentStorageKey() { return "suelog-recent-areas-v1" }
  connect() {
    this.current = null
    this.sequence = 0
    this.restore = () => this.restoreFromForm()
    document.addEventListener("turbo:load", this.restore)
    window.addEventListener("pageshow", this.restore)
    this.beforeCache = () => this.close()
    document.addEventListener("turbo:before-cache", this.beforeCache)
    this.syncAreaFields = () => this.restoreFromForm(new URLSearchParams({ area_id: this.valueTarget.value, station: this.stationTarget.value, area: this.legacyTarget.value }))
    this.element.addEventListener("area-picker:sync", this.syncAreaFields)
    this.restoreFromForm()
    // Fetch only the initial choice level after rendering, never the full catalog.
    if (!navigator.connection?.saveData) this.warmTimer = setTimeout(() => this.preload(), 800)
  }
  preload() {
    cachedChoices(this.endpointValue, { parent: this.selectedValue.id || null }).catch(() => {})
  }
  disconnect() {
    this.abort?.abort(); clearTimeout(this.timer); clearTimeout(this.warmTimer)
    document.removeEventListener("turbo:load", this.restore)
    window.removeEventListener("pageshow", this.restore)
    this.element.removeEventListener("area-picker:sync", this.syncAreaFields)
    document.removeEventListener("turbo:before-cache", this.beforeCache)
  }
  restoreFromForm(params = new URLSearchParams(location.search)) {
    if (this.registrationValue) {
      const id = this.valueTarget.value
      this.selectedValue = [this.selectedValue, this.initialValue].find(item => id && String(item.id) === id) || {}
      this.labelTarget.textContent = this.stationTarget.value || "最寄駅を選ぶ"
      this.selectedLabelTarget.textContent = `現在：${this.stationTarget.value || "指定なし"}`
      return
    }
    // Turbo caches the form after editing; restore the applied selection from the URL.
    const id = params.get("area_id") || ""
    let item = id ? [this.selectedValue, this.initialValue].find(node => String(node.id) === id) : (params.has("area_id") ? null : this.initialValue)
    this.valueTarget.value = id
    this.stationTarget.value = params.get("station") || ""
    this.legacyTarget.value = params.get("area") || ""
    this.selectedValue = item || {}
    this.labelTarget.textContent = item?.name || this.stationTarget.value || "エリア・駅を選ぶ"
    this.triggerTarget.title = item?.label || ""
    this.selectedLabelTarget.textContent = `現在：${item?.label || this.stationTarget.value || "指定なし"}`
    const form = this.element.closest("form")
    if (form) form.action = this.formActionValue || this.searchRootValue
    if (id && !item) {
      fetch(this.choicesUrl({ ids: id }), { headers: { Accept: "application/json" } })
        .then(response => response.json()).then(data => {
          const node = data.results?.find(row => String(row.id) === id)
          if (!node || !this.element.isConnected || this.valueTarget.value !== id) return
          this.selectedValue = node; this.labelTarget.textContent = node.name; this.triggerTarget.title = node.label
          this.selectedLabelTarget.textContent = `現在：${node.label}`
        }).catch(() => {})
    }
  }

  open() {
    this.queryTarget.value = ""
    this.dialogTarget.showModal()
    this.triggerTarget.setAttribute("aria-expanded", "true")
    this.shortcutSelectionId = this.selectedValue.shortcut ? this.selectedValue.id : null
    try {
      const origin = JSON.parse(sessionStorage.getItem(`${this.recentStorageKey}-origin`) || "null")
      if (origin?.id === this.selectedValue.id && origin.shortcut) this.shortcutSelectionId = origin.id
    } catch (_) {}
    this.load(this.selectedValue.id || null, false)
    if (matchMedia("(min-width: 641px) and (pointer: fine)").matches) this.queryTarget.focus({ preventScroll: true })
  }
  escape(event) { event.preventDefault(); this.close() }
  close() { if (this.dialogTarget.open) this.dialogTarget.close() }
  closed() {
    this.triggerTarget.setAttribute("aria-expanded", "false")
    ++this.sequence; this.abort?.abort(); clearTimeout(this.timer)
    if (!this.forwardingFocus) this.triggerTarget.focus({ preventScroll: true })
    this.forwardingFocus = false
  }
  backdrop(event) {
    if (event.target !== this.dialogTarget) return
    const rect = this.dialogTarget.getBoundingClientRect()
    if (event.clientY >= rect.top && event.clientY <= rect.bottom && event.clientX >= rect.left && event.clientX <= rect.right) return
    // Closing a modal normally consumes the first click. Resolve the underlying
    // search control after closing, and carry that same user action through.
    this.forwardingFocus = true
    this.close()
    const control = document.elementFromPoint(event.clientX, event.clientY)?.closest("input, select, button")
    const form = this.element.closest("form")
    if (!control || !form?.contains(control) || !control.closest(".search-field") || control.disabled) {
      this.forwardingFocus = false
      return
    }
    event.preventDefault()
    control.focus({ preventScroll: true })
    if (control.matches("button")) control.click()
    else if (control.matches("select")) {
      try { control.showPicker?.() } catch (_) { /* Focus remains usable where showPicker is unsupported. */ }
    }
  }
  choicesUrl(params) {
    const url = new URL(this.endpointValue, location.origin)
    Object.entries(params).forEach(([key, value]) => url.searchParams.set(key, value))
    return url.href
  }
  async fetchData(params) {
    return cachedChoices(this.endpointValue, params)
  }

  async load(id, skip = true, chooseLeaf = false, trail = []) {
    const seq = ++this.sequence
    this.applyTarget.hidden = true
    this.choicesTarget.replaceChildren(); this.popularTarget.replaceChildren(); this.recentTarget.replaceChildren()
    this.statusTarget.textContent = "読み込み中…"
    try {
      const data = await this.fetchData({ parent: id, trail: trail.join(",") })
      if (seq !== this.sequence) return
      this.current = data.current
      const path = data.current?.id === this.shortcutSelectionId ? [data.current] : data.breadcrumbs
      this.browsePath = path
      if (chooseLeaf && !data.children.length && data.current) return this.choose(data.current)
      // A one-choice administrative step is skipped, but remains reachable in breadcrumbs.
      if (id && skip && data.children.length === 1 && ["region", "prefecture", "municipality"].includes(data.children[0].kind)) return this.load(data.children[0].id, true, chooseLeaf, data.breadcrumbs.map(item => item.id))
      this.renderBreadcrumbs(path)
      this.choicesTarget.replaceChildren(...data.children.map(item => this.choice(item, false)))
      this.choicesTarget.classList.toggle("area-picker__choices--roots", !id)
      this.choicesTitleTarget.textContent = id ? "さらに絞り込む" : "地域から探す"
      this.popularTarget.replaceChildren()
      this.recentTarget.replaceChildren()
      if (!id) {
        this.section(this.popularTarget, this.entityName === "ジャンル" ? "人気ジャンル" : "人気エリア・主要駅", data.popular)
        this.loadRecent(seq).catch(() => {})
      }
      if (seq !== this.sequence) return
      this.applyTarget.textContent = this.current ? `${this.current.name}全体を選ぶ` : "全エリアを選ぶ"
      this.applyTarget.hidden = false
      if (this.registrationValue && this.entityName === "エリア") {
        this.applyTarget.disabled = this.current?.kind !== "station"
        this.applyTarget.textContent = this.current?.kind === "station" ? `${this.current.name}を選ぶ` : "最寄駅まで選択してください"
      }
      this.statusTarget.textContent = data.children.length ? "" : `この${this.entityName}全体を選べます`
    } catch (error) {
      if (seq === this.sequence && error.name !== "AbortError") this.statusTarget.textContent = `読み込めませんでした。${this.entityName}欄を開き直してください。`
    }
  }
  choice(item, direct) {
    const button = document.createElement("button")
    button.type = "button"
    button.className = "area-picker__choice"
    const text = document.createElement("span")
    text.textContent = direct ? item.label : item.name
    const count = document.createElement("small")
    count.textContent = this.registrationValue ? (direct && !this.browseDirectChoices ? "" : "›") : `${item.count || 0}件${direct && !this.browseDirectChoices ? "" : " ›"}`
    button.append(text, count)
    button.addEventListener("click", () => {
      if (direct && this.browseDirectChoices) {
        this.shortcutSelectionId = item.id
        this.queryTarget.value = ""
        this.load(item.id, false, true)
      } else if (direct) this.choose({ ...item, shortcut: true })
      else this.openChild(item)
    })
    return button
  }
  openChild(item) {
    this.queryTarget.value = ""
    this.load(item.id, true, true, (this.browsePath || []).map(node => node.id))
  }
  section(target, title, items) {
    if (!items.length) return
    const heading = document.createElement("h3"); heading.textContent = title
    target.append(heading, ...items.map(item => this.choice(item, true)))
  }
  renderBreadcrumbs(items) {
    const all = document.createElement("button"); all.type = "button"; all.textContent = "全国"; all.addEventListener("click", () => this.load(null, false))
    this.breadcrumbsTarget.replaceChildren()
    if (items.length) {
      const back = document.createElement("button"); back.type = "button"; back.textContent = "‹ 戻る"
      back.addEventListener("click", () => { this.queryTarget.value = ""; this.load(items.at(-2)?.id || null, false, false, items.slice(0, -2).map(item => item.id)) })
      this.breadcrumbsTarget.append(back)
    }
    this.breadcrumbsTarget.append(all)
    items.forEach((item, index) => {
      const arrow = document.createElement("span"); arrow.textContent = "›"; arrow.setAttribute("aria-hidden", "true")
      const button = document.createElement("button"); button.type = "button"; button.textContent = item.name
      button.addEventListener("click", () => { this.queryTarget.value = ""; this.load(item.id, false, false, items.slice(0, index).map(node => node.id)) })
      this.breadcrumbsTarget.append(arrow, button)
    })
  }
  search() {
    clearTimeout(this.timer)
    const query = this.queryTarget.value.trim()
    if (!query) return this.load(null)
    ++this.sequence
    this.abort?.abort()
    this.applyTarget.hidden = true
    this.choicesTarget.replaceChildren(); this.popularTarget.replaceChildren(); this.recentTarget.replaceChildren()
    this.statusTarget.textContent = "検索中…"
    this.timer = setTimeout(() => this.runSearch(query), 180)
  }
  async runSearch(query) {
    const seq = ++this.sequence
    this.statusTarget.textContent = "検索中…"
    try {
      const data = await this.fetchData({ q: query })
      if (seq !== this.sequence || this.queryTarget.value.trim() !== query) return
      this.current = null
      this.choicesTitleTarget.textContent = "検索結果"
      this.choicesTarget.classList.remove("area-picker__choices--roots")
      this.breadcrumbsTarget.replaceChildren(); this.popularTarget.replaceChildren(); this.recentTarget.replaceChildren()
      this.choicesTarget.replaceChildren(...data.results.map(item => this.choice(item, true)))
      this.applyTarget.hidden = true
      this.statusTarget.textContent = data.results.length ? "候補をタップして選択" : "候補がありません。別の表記でお試しください。"
      if (this.registrationValue && this.entityName === "エリア" && !data.results.length) {
        const useName = document.createElement("button")
        useName.type = "button"; useName.className = "area-picker__choice"
        useName.textContent = `候補にない駅名「${query}」を登録する`
        useName.addEventListener("click", () => this.choose({name: query, label: query, kind: "station"}))
        this.choicesTarget.append(useName)
      }
    } catch (error) { if (seq === this.sequence && error.name !== "AbortError") this.statusTarget.textContent = "検索できませんでした。もう一度お試しください。" }
  }
  enter(event) { event.preventDefault(); clearTimeout(this.timer); if (this.queryTarget.value.trim()) this.runSearch(this.queryTarget.value.trim()) }
  apply() { this.choose(this.current) }
  rememberSelectionOrigin(item) {
    try {
      sessionStorage.setItem(`${this.recentStorageKey}-origin`, JSON.stringify({ id: item?.id || null,
        shortcut: !!item?.shortcut || (!!item && item.id === this.shortcutSelectionId) }))
    } catch (_) {}
  }
  choose(item) {
    if (this.registrationValue && item?.kind !== "station") {
      this.statusTarget.textContent = "最寄駅を選択してください。地域名では登録できません。"
      return
    }
    if (this.registrationValue) {
      this.valueTarget.value = item?.id || ""
      this.stationTarget.value = item?.name || ""
      this.legacyTarget.value = ""
      this.selectedValue = item || {}
      this.labelTarget.textContent = item?.name || "最寄駅を選ぶ"
      this.selectedLabelTarget.textContent = `現在：${item?.label || item?.name || "指定なし"}`
      if (item?.id) { try { localStorage.setItem(this.recentStorageKey, JSON.stringify([item.id, ...this.recentIds().filter(id => id !== item.id)].slice(0, 6))) } catch (_) {} }
      this.close()
      return
    }
    this.rememberSelectionOrigin(item)
    this.valueTarget.value = item?.id || ""
    this.stationTarget.value = ""; this.legacyTarget.value = ""
    this.selectedValue = item || {}
    this.labelTarget.textContent = item?.name || "エリア・駅を選ぶ"
    this.triggerTarget.title = item?.label || ""
    this.selectedLabelTarget.textContent = `現在：${item?.label || "指定なし"}`
    const form = this.element.closest("form")
    if (form) form.action = this.searchRootValue
    if (item) {
      try { const ids = [item.id, ...this.recentIds().filter(id => id !== item.id)].slice(0, 6); localStorage.setItem(this.recentStorageKey, JSON.stringify(ids)) } catch (_) { /* Private browsing can disable storage. */ }
    }
    this.close()
    this.dispatch("selected", { detail: { id: item?.id || null } })
  }
  recentIds() { try { return JSON.parse(localStorage.getItem(this.recentStorageKey) || "[]").filter(id => Number.isInteger(id)).slice(0, 6) } catch (_) { return [] } }
  async loadRecent(seq) {
    const ids = this.recentIds()
    if (!ids.length) return
    const response = await fetch(this.choicesUrl({ ids: ids.join(',') }), { headers: { Accept: "application/json" } })
    if (!response.ok || seq !== this.sequence) return
    const data = await response.json()
    if (seq !== this.sequence) return
    this.section(this.recentTarget, `最近選んだ${this.entityName}`, ids.map(id => data.results.find(item => item.id === id)).filter(Boolean).slice(0, 3))
  }
}
