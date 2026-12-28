import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["toggle", "value", "switch"]

  update() {
    const own = this.toggleTarget.checked
    if (this.hasSwitchTarget) {
      if (!own) this.switchTarget.checked = this.switchTarget.dataset.inherited === "true"
      return
    }
    this.valueTarget.disabled = !own
    if (own) this.valueTarget.querySelector("select, input:not([type=hidden]), textarea")?.focus()
  }

  // Turning a switch is choosing for here.
  own() {
    this.toggleTarget.checked = true
  }
}
