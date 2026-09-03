require("@rails/ujs").start()

require("turbolinks").start()

import $ from 'jquery';
window.jQuery = $;
window.$ = $;

require("alpinejs")

import './package_jump.js';
import './catalog_navigation.js';

document.addEventListener("ajax:beforeSend", event => {
  const link = event.target;
  if (link.id !== "next_link") return;
  if (link.dataset.loading) {
    event.preventDefault();
    return;
  }
  link.dataset.loading = "true";
});

document.addEventListener("ajax:complete", event => {
  if (event.target.id === "next_link") delete event.target.dataset.loading;
});

$(document).on("turbolinks:load", function () {
  if (navigator.clipboard) {
    document.querySelectorAll("[data-copy-command]").forEach(button => { button.hidden = false; });
  }
});

document.addEventListener("click", async event => {
  const button = event.target.closest("[data-copy-command]");
  if (!button) return;

  const code = document.getElementById(button.dataset.copyCommand);
  if (!code) return;

  try {
    await navigator.clipboard.writeText(button.hasAttribute("data-copy-exact") ? code.textContent : code.textContent.trim());
    button.textContent = "Copied";
  } catch {
    const selection = window.getSelection();
    const range = document.createRange();
    range.selectNodeContents(code);
    selection.removeAllRanges();
    selection.addRange(range);
    button.textContent = "Command selected";
  }
});
