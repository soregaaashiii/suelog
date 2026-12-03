import AreaPickerController from "controllers/area_picker_controller"
import { genreIcon } from "genre_icons"

// Same dialog, navigation, async cancellation and recents as the area picker.
export default class extends AreaPickerController {
  get entityName() { return "ジャンル" }
  get browseDirectChoices() { return false }
  get recentStorageKey() { return "suelog-recent-genres-v1" }
  connect() {
    super.connect()
    this.syncFields = () => this.restoreFromFields()
    this.element.addEventListener("genre-picker:sync", this.syncFields)
  }
  disconnect() {
    this.element.removeEventListener("genre-picker:sync", this.syncFields)
    super.disconnect()
  }
  restoreFromFields() {
    const id = this.valueTarget.value
    const item = [this.selectedValue, this.initialValue].find(node => String(node.id || "") === id)
    this.selectedValue = item || {}
    this.updateLabel(item)
    if (id && !item) fetch(this.choicesUrl({ ids: id })).then(response => response.json()).then(data => {
      const node = data.results?.find(row => String(row.id) === id)
      if (node && this.element.isConnected && this.valueTarget.value === id) { this.selectedValue = node; this.updateLabel(node) }
    }).catch(() => {})
  }
  restoreFromForm() {
    if (this.registrationValue) {
      const id = this.valueTarget.value
      this.selectedValue = [this.selectedValue, this.initialValue].find(item => id && String(item.id) === id) || {}
      this.updateLabel(this.selectedValue)
      return
    }
    const params = new URLSearchParams(location.search)
    const id = params.get("genre_id") || ""
    const item = id ? [this.selectedValue, this.initialValue].find(node => String(node.id) === id) : this.initialValue
    this.valueTarget.value = id
    this.legacyTarget.value = params.get("genre") || this.element.dataset.legacyInitial || ""
    this.selectedValue = item || {}
    this.updateLabel(item)
    if (id && !item) {
      fetch(this.choicesUrl({ ids: id })).then(response => response.json()).then(data => {
        const node = data.results?.find(row => String(row.id) === id)
        if (node && this.element.isConnected && this.valueTarget.value === id) { this.selectedValue = node; this.updateLabel(node) }
      }).catch(() => {})
    }
  }
  updateLabel(item) {
    this.labelTarget.textContent = item?.name || this.legacyTarget.value || "ジャンルを選ぶ"
    this.selectedLabelTarget.textContent = `現在：${item?.name || this.legacyTarget.value || "指定なし"}`
    this.triggerTarget.title = item?.name || ""
    this.triggerTarget.lastElementChild.hidden = !!item?.id || !!this.legacyTarget.value
    this.element.querySelector('[data-genre-clear]').hidden = !item?.id && !this.legacyTarget.value
  }
  async load(...args) {
    await super.load(...args)
    if (this.queryTarget.value.trim()) return
    this.choicesTitleTarget.textContent = this.current ? "さらに絞り込む" : "大分類から探す"
    this.choicesTarget.classList.toggle("area-picker__choices--roots", !this.current)
    this.applyTarget.textContent = this.registrationValue
      ? (this.current ? `${this.current.name}を選ぶ` : "ジャンルを選択してください")
      : (this.current ? `${this.current.name}全体を選ぶ` : "指定なし・すべてのジャンル")
    if (this.registrationValue) this.applyTarget.disabled = !this.current
    const all = [...this.breadcrumbsTarget.querySelectorAll("button")].find(button => button.textContent === "全国")
    if (all) all.textContent = "すべて"
  }
  choice(item, direct) {
    const button = super.choice(item, direct)
    if (!direct && (item.kind === "category" || item.icon)) {
      const label = button.querySelector("span")
      label.classList.add("genre-choice-label")
      label.prepend(genreIcon(item.icon_key))
    }
    return button
  }
  clear() { this.choose(null) }
  choose(item) {
    if (this.registrationValue) {
      this.valueTarget.value = item?.id || ""
      this.legacyTarget.value = item?.registration_value || item?.name || ""
      this.selectedValue = item || {}
      this.updateLabel(item)
      if (item?.id) { try { localStorage.setItem(this.recentStorageKey, JSON.stringify([item.id, ...this.recentIds().filter(id => id !== item.id)].slice(0, 6))) } catch (_) {} }
      this.close()
      return
    }
    this.rememberSelectionOrigin(item)
    this.valueTarget.value = item?.id || ""
    this.legacyTarget.value = ""
    this.selectedValue = item || {}
    this.updateLabel(item)
    const form = this.element.closest("form")
    if (form) {
      // Leaving a genre SEO route must retain its region/station context.
      const area = form.querySelector('[data-controller~="area-picker"]')
      const areaField = area?.querySelector('[data-area-picker-target="value"]')
      if (areaField && !areaField.value) {
        try { areaField.value = JSON.parse(area.dataset.areaPickerSelectedValue || "{}").id || "" } catch (_) {}
      }
      form.action = this.searchRootValue
    }
    if (item) {
      try { localStorage.setItem(this.recentStorageKey, JSON.stringify([item.id, ...this.recentIds().filter(id => id !== item.id)].slice(0, 6))) } catch (_) {}
    }
    this.close()
    if (!form) this.legacyTarget.dispatchEvent(new Event("change", { bubbles: true }))
  }
}
