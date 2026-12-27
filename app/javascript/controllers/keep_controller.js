import { Controller } from "@hotwired/stimulus"

// Live refreshes would undo what somebody has filled in. Once a form has been
// touched it is left alone until it is sent. The form needs an id.
export default class extends Controller {
  touch() { this.element.dataset.turboPermanent = "" }

  release() { delete this.element.dataset.turboPermanent }
}
