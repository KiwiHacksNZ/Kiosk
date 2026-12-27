import { Controller } from "@hotwired/stimulus"
import { ask } from "confirm"

// Asks before a form that Turbo does not handle, such as a file download.
export default class extends Controller {
  async ask(event) {
    const button = event.submitter, message = button?.dataset.confirmMessage
    if (message && !this.agreed) {
      event.preventDefault()
      this.agreed = await ask(message, button.textContent.trim())
      if (this.agreed) this.element.requestSubmit(button)
      return
    }
    this.agreed = false
    // The page stays where it is during a download, so bring it up to date.
    setTimeout(() => window.Turbo.visit(location.href, { action: "replace" }), 1500)
  }
}
