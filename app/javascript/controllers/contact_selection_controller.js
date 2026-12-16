import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["all", "item", "submit", "count"]

  connect() {
    this.refresh()
  }

  toggleAll() {
    this.itemTargets.forEach(item => { item.checked = this.allTarget.checked })
    this.refresh()
  }

  refresh() {
    const selected = this.itemTargets.filter(item => item.checked).length
    this.allTarget.disabled = this.itemTargets.length === 0
    this.allTarget.checked = selected > 0 && selected === this.itemTargets.length
    this.allTarget.indeterminate = selected > 0 && selected < this.itemTargets.length
    this.submitTarget.disabled = selected === 0
    this.countTarget.textContent = `${selected}件選択中`
  }
}
