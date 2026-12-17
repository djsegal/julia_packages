const fieldSelector = "[data-package-search]";
let timer;
let pending;
let activeField;
let selected = -1;

function listFor(field) {
  return document.getElementById(field.getAttribute("aria-controls"));
}

function closePreview() {
  clearTimeout(timer);
  pending?.abort();
  pending = null;
  if (!activeField) return;

  const list = listFor(activeField);
  list.hidden = true;
  list.replaceChildren();
  activeField.setAttribute("aria-expanded", "false");
  activeField.removeAttribute("aria-activedescendant");
  activeField.form.querySelector("[data-search-status]").textContent = "";
  activeField = null;
  selected = -1;
}

function showPreview(field) {
  closePreview();
  const search = field.value.trim();
  if (!search) return;

  activeField = field;
  const list = listFor(field);
  const status = field.form.querySelector("[data-search-status]");
  const params = new URLSearchParams(new FormData(field.form));
  params.set("search", search);
  timer = setTimeout(async () => {
    const request = new AbortController();
    pending = request;
    try {
      const response = await fetch(`${field.dataset.packageSearch}?${params}`, { signal: request.signal });
      if (!response.ok) throw new Error("Suggestions unavailable");
      const { packages } = await response.json();
      if (request.signal.aborted) return;

      packages.forEach((pkg, index) => {
        const option = document.createElement("a");
        option.id = `${list.id}-${index}`;
        option.href = pkg.url;
        option.tabIndex = -1;
        option.setAttribute("role", "option");
        option.setAttribute("aria-selected", "false");
        for (const [part, value] of Object.entries({
          name: pkg.name,
          description: pkg.description || "Purpose unavailable",
          category: pkg.category || "Uncategorized"
        })) {
          const label = document.createElement("span");
          label.className = `search-preview-${part}`;
          label.textContent = value;
          option.append(label);
        }
        list.append(option);
      });
      list.hidden = packages.length === 0;
      field.setAttribute("aria-expanded", String(!list.hidden));
      status.textContent = packages.length ? `${packages.length} suggestions. Use the arrow keys to select.` :
        "No suggestions. Submit to see full results.";
    } catch (error) {
      if (error.name !== "AbortError") status.textContent = "Suggestions unavailable. Submit to search the catalog.";
    } finally {
      if (pending === request) pending = null;
    }
  }, 150);
}

document.addEventListener("turbolinks:load", () => {
  document.querySelectorAll(fieldSelector).forEach(field => {
    field.setAttribute("role", "combobox");
    field.setAttribute("aria-autocomplete", "list");
    field.setAttribute("aria-expanded", "false");
    field.setAttribute("aria-controls", `${field.id}-options`);
  });
});
document.addEventListener("turbolinks:before-cache", closePreview);
window.addEventListener("pagehide", closePreview);

document.addEventListener("input", event => {
  if (event.target.matches(fieldSelector) && !event.isComposing) showPreview(event.target);
});
document.addEventListener("focusout", event => {
  if (event.target === activeField) closePreview();
});
document.addEventListener("submit", event => {
  if (event.target === activeField?.form) closePreview();
});
document.addEventListener("mousedown", event => {
  if (event.target.closest("[data-search-preview] [role=option]")) event.preventDefault();
});
function openPackageJump(event) {
  const dialog = document.getElementById("package-jump");
  if (typeof dialog?.showModal !== "function" || document.querySelector("dialog[open]")) return;

  event.preventDefault();
  dialog.showModal();
  const field = dialog.querySelector(fieldSelector);
  field.focus();
  field.select();
}

document.addEventListener("click", event => {
  const trigger = event.target.closest("[data-package-jump]");
  if (!trigger || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;

  openPackageJump(event);
});

document.addEventListener("keydown", event => {
  const field = event.target;
  if (event.isComposing || event.defaultPrevented) return;

  const slash = event.key === "/" && !event.ctrlKey && !event.metaKey && !event.altKey &&
    !field.closest("input, textarea, select, [contenteditable], dialog[open]");
  const command = event.key.toLowerCase() === "k" && (event.ctrlKey || event.metaKey) && !event.altKey && !event.shiftKey;
  if (slash || command) {
    const target = document.querySelector(`dialog[open] ${fieldSelector}`) ||
      document.querySelector("[data-primary-search]");
    if (target) {
      event.preventDefault();
      target.focus();
      target.select();
    } else {
      openPackageJump(event);
    }
    return;
  }
  if (field !== activeField) {
    const jump = field.closest("#package-jump[open]");
    if (jump && event.key === "Escape") {
      event.preventDefault();
      jump.close();
    } else if (field.matches(fieldSelector) && event.key === "ArrowDown" && field.value.trim()) {
      event.preventDefault();
      showPreview(field);
    }
    return;
  }

  const options = listFor(field).children;
  if (event.key === "Escape") {
    event.preventDefault();
    closePreview();
  } else if (options.length && ["ArrowDown", "ArrowUp"].includes(event.key)) {
    event.preventDefault();
    options[selected]?.setAttribute("aria-selected", "false");
    selected = event.key === "ArrowDown" ? (selected + 1) % options.length :
      (selected <= 0 ? options.length - 1 : selected - 1);
    const option = options[selected];
    option.setAttribute("aria-selected", "true");
    field.setAttribute("aria-activedescendant", option.id);
    option.scrollIntoView({ block: "nearest" });
  } else if (event.key === "Enter" && options[selected]) {
    event.preventDefault();
    window.location.assign(options[selected].href);
  }
});
