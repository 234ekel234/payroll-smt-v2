import { Controller } from "@hotwired/stimulus"

// Tracks per-row checkbox selection and points the bulk action links at the
// currently selected payroll IDs. When nothing is selected the action bar hides.
//
// Targets:
//   checkbox - one per row (value = payroll id)
//   all      - the header "select all" checkbox
//   bar      - the action bar shown only when something is selected
//   count    - element whose text shows the selected count
//   action   - each action link; needs data-base-url with the current filters
export default class extends Controller {
  static targets = ["checkbox", "all", "bar", "count", "action"]

  connect() {
    this.update()
  }

  toggleAll() {
    this.checkboxTargets.forEach((cb) => { cb.checked = this.allTarget.checked })
    this.update()
  }

  update() {
    const ids = this.checkboxTargets.filter((cb) => cb.checked).map((cb) => cb.value)

    if (this.hasCountTarget) this.countTarget.textContent = ids.length
    if (this.hasBarTarget) {
      // The bar uses flex layout, so toggle d-none/d-flex together.
      this.barTarget.classList.toggle("d-none", ids.length === 0)
      this.barTarget.classList.toggle("d-flex", ids.length > 0)
    }

    this.actionTargets.forEach((link) => {
      const url = new URL(link.dataset.baseUrl, window.location.origin)
      url.searchParams.delete("payroll_ids[]")
      ids.forEach((id) => url.searchParams.append("payroll_ids[]", id))
      link.href = url.pathname + url.search
    })

    if (this.hasAllTarget) {
      const total = this.checkboxTargets.length
      this.allTarget.checked = total > 0 && ids.length === total
      this.allTarget.indeterminate = ids.length > 0 && ids.length < total
    }
  }
}
