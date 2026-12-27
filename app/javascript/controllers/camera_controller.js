import { Controller } from "@hotwired/stimulus"

// Each request also keeps the kiosk's camera on for a few seconds, so leaving
// this page is what turns it off.
export default class extends Controller {
  static targets = ["image", "status"]
  static values = { url: String }

  connect() { this.running = true; this.loop() }
  disconnect() { this.running = false; URL.revokeObjectURL(this.imageTarget.src) }

  async loop() {
    while (this.running) {
      if (!document.hidden) await this.fetchFrame()
      await new Promise((resolve) => setTimeout(resolve, 900))
    }
  }

  async fetchFrame() {
    try {
      const response = await fetch(this.urlValue)
      if (response.status === 200) {
        const previous = this.imageTarget.src
        this.imageTarget.src = URL.createObjectURL(await response.blob())
        this.imageTarget.hidden = false
        this.statusTarget.textContent = "Live"
        if (previous) URL.revokeObjectURL(previous)
      } else {
        this.statusTarget.textContent = response.status === 204 ? "Waiting for the camera…" : "The camera can't be viewed right now."
      }
    } catch { this.statusTarget.textContent = "Connection lost. Trying again…" }
  }
}
