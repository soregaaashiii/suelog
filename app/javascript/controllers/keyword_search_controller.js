import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["query"]

  connect() { this.pending = false; this.composing = false; this.frame = null }
  disconnect() { this.clearCommitWait(); cancelAnimationFrame(this.frame) }
  compositionStart() { this.composing = true }
  compositionEnd() { this.composing = false }
  finished() { this.pending = false }

  submitter(event) {
    const button = event.target.closest?.('button[type="submit"], input[type="submit"]')
    return button?.form === this.element ? button : null
  }

  preserveFocus(event) {
    // A mobile keyboard can move the button on blur before the click arrives.
    // Keep the input focused until that click has actually reached the button.
    if (event.button === 0 && this.submitter(event) && document.activeElement === this.queryTarget) event.preventDefault()
  }

  search(event) {
    const button = this.submitter(event)
    if (!button) return
    if (this.pending) { event.preventDefault(); return }
    if (document.activeElement !== this.queryTarget && !this.composing) return
    event.preventDefault()
    this.pending = true
    const wasComposing = this.composing
    const ready = () => {
      this.clearCommitWait()
      if (this.frame) return
      // compositionend may precede its final input event. Serialize the form on
      // the next frame so its current value, not a previously committed value, wins.
      this.frame = requestAnimationFrame(() => {
        this.frame = null
        if (!this.element.isConnected) return
        if (!this.element.reportValidity()) { this.pending = false; return }
        this.element.requestSubmit(button)
      })
    }
    if (wasComposing) {
      this.commitListener = ready
      this.queryTarget.addEventListener("compositionend", ready, { once: true })
      // Some keyboards do not emit compositionend on blur; their live DOM value
      // must still be searchable without another tap.
      this.commitTimer = setTimeout(ready, 120)
    }
    this.queryTarget.blur()
    if (!wasComposing) ready()
  }

  clearCommitWait() {
    clearTimeout(this.commitTimer)
    if (this.commitListener) this.queryTarget.removeEventListener("compositionend", this.commitListener)
    this.commitListener = null
  }
}
