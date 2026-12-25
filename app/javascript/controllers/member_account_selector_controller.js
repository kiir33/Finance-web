import { Controller } from "@hotwired/stimulus"

// Filters the savings account dropdown to only show accounts belonging to the
// selected member. Falls back to showing every account when no member is chosen
// (or when JavaScript is unavailable), so the form still works without it.
export default class extends Controller {
  static targets = ["member", "account"]

  connect() {
    filterAccounts(this)
  }

  filterAccounts() {
    const memberId = this.memberTarget.value
    const accountSelect = this.accountTarget

    Array.from(accountSelect.options).forEach((option) => {
      const optionMemberId = option.dataset.memberId
      if (!memberId || optionMemberId === memberId) {
        option.removeAttribute("hidden")
      } else {
        option.setAttribute("hidden", "hidden")
      }
    })

    // Reset the account selection if the currently selected account is hidden.
    const selected = accountSelect.options[accountSelect.selectedIndex]
    if (selected && selected.hasAttribute("hidden")) {
      accountSelect.value = ""
    }
  }
}
