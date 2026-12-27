import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["panel", "button"]

  open() {
    this.show(true)
    this.panelTarget.querySelector("[aria-current], a").focus({ preventScroll: true })
  }

  close() {
    if (!this.element.classList.contains("drawer-open")) return
    this.show(false)
    this.buttonTarget.focus({ preventScroll: true })
  }

  show(open) {
    this.element.classList.toggle("drawer-open", open)
    this.buttonTarget.setAttribute("aria-expanded", open)
  }

  // Pages refresh themselves as kiosks change. That must not shut the menu.
  keep(event) {
    const ours = event.target === this.element && event.detail.attributeName === "class"
    if (ours || (event.target === this.buttonTarget && event.detail.attributeName === "aria-expanded")) event.preventDefault()
  }
}
