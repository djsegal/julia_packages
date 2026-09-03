const desktop = window.matchMedia("(min-width: 48rem)");
const dialog = () => document.getElementById("catalog-navigation");
const trigger = () => document.getElementById("catalog-navigation-trigger");

document.addEventListener("click", event => {
  const panel = dialog();
  const link = event.target.closest("a");
  if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;

  if (panel?.open && (event.target === panel || panel.contains(link))) {
    panel.close();
    return;
  }
  if (link !== trigger() || !link || desktop.matches || typeof panel?.showModal !== "function") return;

  event.preventDefault();
  link.focus();
  panel.showModal();
  link.setAttribute("aria-expanded", "true");
});

document.addEventListener("close", event => {
  if (event.target !== dialog()) return;

  trigger().setAttribute("aria-expanded", "false");
  if (!desktop.matches) trigger().focus();
}, true);

desktop.addEventListener("change", () => {
  if (desktop.matches && dialog()?.open) dialog().close();
});

document.addEventListener("turbolinks:before-cache", () => {
  if (!dialog()?.open) return;

  dialog().close();
  trigger().setAttribute("aria-expanded", "false");
});
