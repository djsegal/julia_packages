let timer;
let pending;

function openJump(event) {
  const trigger = event.target.closest("[data-package-jump]");
  if (!trigger || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;

  const dialog = document.getElementById("package-jump");
  if (typeof dialog?.showModal !== "function") return;

  event.preventDefault();
  dialog.showModal();
  document.getElementById("package-jump-query").focus();
}

function showGroup(container, title, packages) {
  if (!packages.length) return;

  const heading = document.createElement("h3");
  heading.className = "px-2 pt-2 text-sm font-semibold text-gray-700";
  heading.textContent = title;
  const list = document.createElement("ul");
  for (const pkg of packages) {
    const item = document.createElement("li");
    const link = document.createElement("a");
    link.className = "block rounded-md px-2 py-2 text-sm text-indigo-700 hover:bg-gray-100";
    link.href = pkg.url;
    link.textContent = `${pkg.name} · ${pkg.registered ? "Registered" : "Verified unregistered"}`;
    item.append(link);
    list.append(item);
  }
  container.append(heading, list);
}

document.addEventListener("click", openJump);
document.addEventListener("keydown", event => {
  const dialog = event.target.closest("#package-jump[open]");
  if (dialog && event.key === "Escape") {
    event.preventDefault();
    dialog.close();
  }
}, true);
document.addEventListener("input", event => {
  const field = event.target;
  if (field.id !== "package-jump-query") return;

  clearTimeout(timer);
  pending?.abort();
  const results = document.getElementById("package-jump-results");
  const status = document.getElementById("package-jump-status");
  results.replaceChildren();
  status.textContent = "";
  const search = field.value.trim();
  if (search.length < 2) return;

  const params = new URLSearchParams({ search, category: field.dataset.category || "" });
  timer = setTimeout(async () => {
    pending = new AbortController();
    try {
      const response = await fetch(`/api/v1/jump?${params}`, { signal: pending.signal });
      if (!response.ok) throw new Error("Suggestions unavailable");
      const { scoped, other } = await response.json();
      showGroup(results, "In this topic", scoped);
      showGroup(results, field.dataset.category ? "Elsewhere in the catalog" : "Packages", other);
      status.textContent = `${scoped.length + other.length} suggestions. Use Tab to select one or submit the search.`;
    } catch (error) {
      if (error.name !== "AbortError") status.textContent = "Suggestions unavailable. Submit to search the catalog.";
    }
  }, 180);
});
