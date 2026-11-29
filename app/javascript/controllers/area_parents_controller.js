import { Controller } from "@hotwired/stimulus"
export default class extends Controller {
  static targets = ["query", "selected", "choices", "fields"]
  static values = { endpoint: String, selected: Array, fieldName: { type: String, default: "area_node[parent_ids][]" } }
  connect() { this.render() }
  disconnect() { clearTimeout(this.timer); this.abort?.abort() }
  render() {
    this.selectedTarget.replaceChildren(); this.fieldsTarget.replaceChildren()
    const empty = document.createElement("input"); empty.type = "hidden"; empty.name = this.fieldNameValue; this.fieldsTarget.append(empty)
    this.selectedValue.forEach(item => {
      const button = document.createElement("button"); button.type = "button"; button.textContent = `${item.label} ×`; button.style.margin = "6px"
      button.addEventListener("click", () => { this.selectedValue = this.selectedValue.filter(node => node.id !== item.id); this.render() })
      this.selectedTarget.append(button)
      const hidden = document.createElement("input"); hidden.type = "hidden"; hidden.name = this.fieldNameValue; hidden.value = item.id; this.fieldsTarget.append(hidden)
    })
  }
  enter(event) { event.preventDefault(); this.search() }
  search() {
    clearTimeout(this.timer); this.abort?.abort()
    if (!this.queryTarget.value.trim()) { this.choicesTarget.replaceChildren(); return }
    this.timer = setTimeout(async () => {
      try {
        this.abort = new AbortController()
        const response = await fetch(`${this.endpointValue}?q=${encodeURIComponent(this.queryTarget.value)}`, { signal: this.abort.signal })
        if (!response.ok) return
        const items = await response.json()
        this.choicesTarget.replaceChildren()
        items.filter(item => !this.selectedValue.some(node => node.id === item.id)).forEach(item => {
          const button = document.createElement("button"); button.type = "button"; button.textContent = item.label; button.style.cssText = "display:block;padding:8px;margin:4px 0"
          button.addEventListener("click", () => { this.selectedValue = [...this.selectedValue, item]; this.render(); this.queryTarget.value = ""; this.choicesTarget.replaceChildren() })
          this.choicesTarget.append(button)
        })
      } catch (_) { /* Editing existing parents and the rest of the form remains available. */ }
    }, 180)
  }
}
