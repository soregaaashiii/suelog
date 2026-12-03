import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  validate(event) {
    for (const [name, controller] of [["nearest_station", "area-picker"], ["genre", "genre-picker"]]) {
      const input = this.element.querySelector(`[name="shop[${name}]"]`)
      if (input?.value.trim()) continue
      event.preventDefault()
      const element = input.closest(`[data-controller~="${controller}"]`)
      const picker = this.application.getControllerForElementAndIdentifier(element, controller)
      picker?.open()
      return
    }
  }
}
