require("@rails/ujs").start()

require("turbolinks").start()
require("@rails/activestorage").start()
require("../channels")

import $ from 'jquery';
window.jQuery = $;
window.$ = $;

require("alpinejs")
require("jquery-ui-dist/jquery-ui")

require("./monthpicker")

import tippy from "tippy.js";
window.tippy = tippy;

require("chartkick/chart.js")

import { autocompleteCategorySearch } from '../javascripts/autocomplete_categories.js';
import './package_jump.js';

$(document).on("turbolinks:load", function () {
  autocompleteCategorySearch();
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
    await navigator.clipboard.writeText(code.textContent.trim());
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
