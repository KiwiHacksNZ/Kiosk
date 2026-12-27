import { Controller } from "@hotwired/stimulus"

// Nothing reaches the kiosk until the button is pressed. Each request then keeps
// its camera on for a few seconds, so stopping or leaving is what turns it off.
export default class extends Controller {
  static targets = ["image", "status", "button"]
  static values = { url: String }

  disconnect() { this.stop() }

  toggle() { this.running ? this.stop() : this.start() }

  start() {
    this.running = {}
    // Live refreshes of the page leave a permanent element as it is.
    this.element.dataset.turboPermanent = ""
    this.buttonTarget.textContent = "Stop viewing"
    this.statusTarget.textContent = "Starting the camera…"
    this.loop(this.running)
  }

  stop() {
    if (!this.running) return
    this.running = null
    delete this.element.dataset.turboPermanent
    this.buttonTarget.textContent = "View camera"
    this.statusTarget.textContent = "Stopped. The camera turns off in a few seconds."
    this.imageTarget.hidden = true
    URL.revokeObjectURL(this.imageTarget.src)
    this.imageTarget.removeAttribute("src")
  }

  async loop(run) {
    while (this.running === run) {
      if (!document.hidden) await this.fetchFrame(run)
      await new Promise((resolve) => setTimeout(resolve, 900))
    }
  }

  async fetchFrame(run) {
    try {
      const response = await fetch(this.urlValue)
      const frame = response.status === 200 && await response.blob()
      if (this.running !== run) return

      if (frame) {
        const previous = this.imageTarget.src
        this.imageTarget.src = URL.createObjectURL(frame)
        this.imageTarget.hidden = false
        this.statusTarget.textContent = "Live"
        if (previous) URL.revokeObjectURL(previous)
      } else {
        this.statusTarget.textContent = response.status === 204 ? "Waiting for the camera…" : "The camera can't be viewed right now."
      }
    } catch {
      if (this.running === run) this.statusTarget.textContent = "Connection lost. Trying again…"
    }
  }
}
