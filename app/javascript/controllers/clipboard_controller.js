import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["source"]

  async copy({ currentTarget }) {
    await navigator.clipboard.writeText(this.sourceTarget.textContent)
    currentTarget.textContent = "Copied"
    setTimeout(() => { currentTarget.textContent = "Copy" }, 2000)
  }
}
