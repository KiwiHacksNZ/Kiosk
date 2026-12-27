import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["output"]

  show(event) {
    this.outputTarget.textContent = `${event.target.value}%`
    // Keeps a live refresh from moving the slider under somebody's finger.
    this.element.dataset.turboPermanent = ""
  }

  save() {
    delete this.element.dataset.turboPermanent
    this.element.requestSubmit()
  }
}
