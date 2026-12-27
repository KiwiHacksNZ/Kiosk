import { Controller } from "@hotwired/stimulus"

// Catches what no event announces, such as a kiosk going quiet. Stays out of
// the way while the page is hidden or somebody is using a form.
export default class extends Controller {
  static values = { seconds: Number }

  connect() {
    this.timer = setInterval(() => {
      if (document.hidden || document.activeElement?.closest("form select, form input, form textarea")) return
      Turbo.session.refresh(location.href)
    }, this.secondsValue * 1000)
  }

  disconnect() { clearInterval(this.timer) }
}
