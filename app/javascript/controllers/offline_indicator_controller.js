import { Controller } from "@hotwired/stimulus"

// Shows the browser's online/offline connection status in the UI.
export default class extends Controller {
  static targets = ["dot", "text"]

  connect() {
    this.update()
    window.addEventListener("online", () => this.update())
    window.addEventListener("offline", () => this.update())
  }

  update() {
    const online = navigator.onLine
    this.textTarget.textContent = online ? "Online" : "Offline"
    this.dotTarget.className = online ? "w-1.5 h-1.5 rounded-full bg-success" : "w-1.5 h-1.5 rounded-full bg-danger"
    this.textTarget.className = online ? "text-xs text-success" : "text-xs text-danger"
  }
}
