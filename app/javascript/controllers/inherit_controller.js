import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["toggle", "value"]

  update() {
    this.valueTarget.disabled = !this.toggleTarget.checked
    if (this.toggleTarget.checked) this.valueTarget.querySelector("select, input:not([type=hidden]), textarea")?.focus()
  }
}
