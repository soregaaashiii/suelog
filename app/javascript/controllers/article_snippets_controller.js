import { Controller } from "@hotwired/stimulus"

// Bind to the current form only; Stimulus removes the listener on Turbo navigation.
export default class extends Controller {
  insert(event) {
    const button = event.target.closest(".article-snippet-btn[data-snippet]")
    if (!button || !this.element.contains(button)) return
    const editor = this.element.querySelector("trix-editor")
    if (!editor?.editor) return
    event.preventDefault()
    editor.editor.insertString((button.dataset.snippet || "") + "\n")
    editor.focus()
  }
}
