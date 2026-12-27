// Asks in a sheet that slides up under the thumb, not the browser's own box.
export function ask(message, action = "Continue", dangerous = false) {
  const sheet = document.getElementById("confirm")
  const yes = sheet.querySelector("[value=yes]")
  sheet.querySelector("p").textContent = message
  yes.textContent = action
  yes.classList.toggle("danger", dangerous)
  yes.classList.toggle("primary", !dangerous)
  sheet.returnValue = "no"
  sheet.showModal()
  sheet.onclick = (event) => { if (event.target === sheet) sheet.close("no") }
  return new Promise((resolve) => { sheet.onclose = () => resolve(sheet.returnValue === "yes") })
}

window.Turbo.config.forms.confirm = (message, form, submitter) => {
  const button = submitter || form.querySelector("button")
  return ask(message, button?.textContent.trim() || undefined, button?.matches(".danger"))
}
