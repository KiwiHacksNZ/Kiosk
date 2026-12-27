import { Controller } from "@hotwired/stimulus"

// Lifts a message out of the page, so that it can be seen from wherever they
// had scrolled to and the next refresh does not take it away.
export default class extends Controller {
  connect() {
    if (this.element.parentElement !== document.documentElement) {
      document.querySelectorAll("html > .toast").forEach((old) => old.remove())
      this.element.classList.add("toast")
      document.documentElement.append(this.element)
      return // Moving it connects this again.
    }
    this.timer = setTimeout(() => this.dismiss(), this.element.matches(".alert") ? 9000 : 4000)
  }

  disconnect() { clearTimeout(this.timer) }

  dismiss() { this.element.remove() }
}
