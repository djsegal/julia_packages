(() => {
  const panel = () => document.querySelector('.jp-project[open]')
  const about = () => document.getElementById('about-project')
  const narrow = window.matchMedia('(max-width: 24rem)')
  const updateHeader = () => {
    const search = document.querySelector('.catalog-topbar input[type="search"]')
    if (search) search.placeholder = narrow.matches ? 'Search' : 'Search packages'
    const key = document.querySelector('[data-package-jump]')
    if (!key) return
    const mac = /mac|iphone|ipad|ipod/i.test(navigator.userAgentData?.platform || navigator.platform)
    key.textContent = mac ? '⌘K' : 'Ctrl K'
    key.title = mac ? 'Search (⌘K)' : 'Search (Ctrl+K)'
  }
  const closeMenu = () => {
    const current = panel()
    if (current) current.open = false
  }
  const closeOutside = event => {
    const current = panel()
    if (current && !current.contains(event.target)) current.open = false
  }
  document.addEventListener('focusin', closeOutside)
  document.addEventListener('click', event => {
    closeOutside(event)
    const dialog = about()
    if (event.target === dialog) dialog.close()
    const link = event.target.closest('.jp-project-links a')
    if (!link || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
    const trigger = link.closest('details').querySelector('summary')
    closeMenu()
    if (link.hasAttribute('data-about-project') && dialog?.showModal) {
      event.preventDefault()
      trigger.focus({ preventScroll: true })
      dialog.showModal()
    }
  })
  document.addEventListener('keydown', event => {
    const current = panel()
    if (current && event.key === 'Escape') {
      event.preventDefault()
      current.open = false
      current.querySelector('summary').focus()
    }
  })
  const reset = () => {
    closeMenu()
    if (about()?.open) about().close()
  }
  document.addEventListener('turbolinks:before-cache', reset)
  window.addEventListener('pagehide', reset)
  document.addEventListener('turbolinks:load', updateHeader)
  narrow.addEventListener('change', updateHeader)
  updateHeader()
})()
