import { Controller } from "@hotwired/stimulus"
let registration
export default class extends Controller {
  connect() {
    if (!registration && "serviceWorker" in navigator && window.isSecureContext && window.top === window.self && !location.pathname.startsWith("/panel_")) {
      registration = navigator.serviceWorker.register("/service-worker.js", { scope: "/" }).catch(() => { registration = null })
    }
  }
}
