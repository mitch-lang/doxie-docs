// Search, diagrams, the choice of colors, and the mark on the current section need this script. Everything else on a page
// works without it.
{
  const { src, dataset } = document.currentScript;
  const root = new URL("..", src);
  const page = document.documentElement;

  // Colors. Without a choice, the page follows the system.
  const systemIsDark = matchMedia("(prefers-color-scheme: dark)");
  document.querySelector("[data-action=theme]")?.addEventListener("click", () => {
    const wasDark = page.dataset.theme ? page.dataset.theme === "dark" : systemIsDark.matches;
    const theme = wasDark ? "light" : "dark";
    const isSystem = (theme === "dark") === systemIsDark.matches;
    if (isSystem) delete page.dataset.theme; else page.dataset.theme = theme;
    try {
      if (isSystem) localStorage.removeItem("doxiedocs-theme"); else localStorage.setItem("doxiedocs-theme", theme);
    } catch {} // The browser keeps no data for this site, so the choice ends with the page.
  });

  // A long sidebar starts at the current page.
  const sidebar = document.getElementById("dxd-sidebar");
  const current = sidebar?.querySelector("[aria-current]");
  if (current) sidebar.scrollTop = current.offsetTop - sidebar.clientHeight / 3;

  // The element that the last part of an address names, if any.
  const named = (hash) => {
    let id = hash.slice(1);
    try { id = decodeURIComponent(id); } catch {} // Not an address that this site made.
    return id ? document.getElementById(id) : null;
  };
  const addressTarget = () => named(location.hash);
  // How far below the top of the window the browser puts a heading that it scrolls to.
  const scrollPadding = () => parseFloat(getComputedStyle(page).scrollPaddingTop) || 0;
  // Whether the reader has moved the page since it went to the address.
  let hasMoved = false;
  for (const type of ["wheel", "touchstart", "keydown", "mousedown"]) {
    addEventListener(type, () => { hasMoved = true; }, { capture: true, passive: true });
  }
  addEventListener("hashchange", () => { hasMoved = false; });

  // The list of headings marks the section at the top of the window, and scrolls to keep the mark in view.
  const toc = document.querySelector(".toc");
  const sections = [...toc?.querySelectorAll("a") ?? []]
    .map((link) => ({ link, heading: named(link.hash) })).filter(({ heading }) => heading);
  let marked;
  const markSection = () => {
    const top = scrollPadding() + 2; // Browsers round the positions that they scroll to.
    let section = sections.filter(({ heading }) => heading.getBoundingClientRect().top <= top).pop();
    // At the end of the page, the last sections can be too short to reach the top. Mark the one that the reader went to, if
    // any, or else the last one, unless the whole page fits in the window.
    if (scrollY + innerHeight >= page.scrollHeight - 2) {
      const target = hasMoved ? null : addressTarget();
      section = sections.find(({ heading }) => heading === target) ?? (scrollY > 0 ? sections[sections.length - 1] : section);
    }
    if (section === marked) return; // Somebody may have scrolled the list.
    marked?.link.removeAttribute("aria-current");
    section?.link.setAttribute("aria-current", "location");
    marked = section;
    showMark();
  };
  const showMark = () => { toc.scrollTop = marked ? marked.link.offsetTop - toc.clientHeight / 3 : 0; };
  if (sections.length) {
    addEventListener("scroll", markSection, { passive: true });
    addEventListener("hashchange", markSection);
    // A wider window can show the list, which could not scroll while it was hidden.
    addEventListener("resize", () => { markSection(); showMark(); });
    markSection();
  }

  // Resolves once the page has stopped scrolling, for example at the end of the browser's own smooth scroll.
  const stopped = () => new Promise((resolve) => {
    let last = scrollY, still = 0;
    const check = () => {
      still = scrollY === last ? still + 1 : 0;
      last = scrollY;
      if (still >= 3) resolve(); else requestAnimationFrame(check);
    };
    requestAnimationFrame(check);
  });
  // What changes the height of the page after the browser has decided where the heading of the address is.
  const pending = [];
  // Once the images and diagrams above the heading are in place, go to it after all, unless the reader has moved. An image
  // has no height until it loads, and the browser scrolls before that. An instant scroll does not stop a smooth one in
  // every browser, so wait for that to end first.
  const goToTarget = async () => {
    const target = addressTarget();
    if (!target || hasMoved) return;
    const above = [...document.images].filter((image) => image.compareDocumentPosition(target) & Node.DOCUMENT_POSITION_FOLLOWING);
    // A lazy image far above the heading would load only when the reader scrolls back to it.
    for (const image of above) image.loading = "eager";
    await Promise.all([...pending, ...above.map((image) => image.decode().catch(() => {}))]);
    await stopped();
    if (!hasMoved && target === addressTarget()) target.scrollIntoView({ behavior: "instant" });
  };
  addEventListener("hashchange", goToTarget);

  // The search finds headings in all tabs, but a page shows only one tab.
  const showTarget = () => {
    const target = addressTarget();
    let panel = target?.closest(".tabs > .panel");
    if (!panel) return;
    for (; panel; panel = panel.parentElement.closest(".tabs > .panel")) panel.previousElementSibling.control.checked = true;
    target.scrollIntoView();
  };
  addEventListener("hashchange", showTarget);
  // There is no such event for a link to the address that is already open.
  document.addEventListener("click", (event) => {
    const link = event.target.closest?.("a");
    const isElsewhere = event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || link?.target;
    if (link?.href !== location.href || isElsewhere || event.defaultPrevented) return;
    hasMoved = false;
    showTarget();
    markSection();
  });
  showTarget();

  // Search
  const dialog = document.getElementById("dxd-search");
  if (dialog) {
    const input = dialog.querySelector("input");
    const list = dialog.querySelector("ol");
    const status = dialog.querySelector("[role=status]");
    let engine;
    let shown = ""; // What the results in the list are for.

    const load = () => engine ??= import(new URL("pagefind/pagefind.js", root));
    const open = () => {
      dialog.showModal();
      input.select();
      load().catch(fail);
    };
    const fail = (error) => {
      console.error("The search does not work:", error);
      status.textContent = "The search index could not be loaded.";
      list.replaceChildren();
      shown = "";
      engine = undefined; // The next attempt starts again.
    };

    const element = (name, className, text) => {
      const element = document.createElement(name);
      element.className = className;
      element.textContent = text;
      return element;
    };
    // Pagefind has already escaped the excerpts. They contain <mark> around the words that were found.
    const link = (url, parts, excerpt) => {
      const link = element("a", "", "");
      link.href = url;
      const text = element("span", "excerpt", "");
      text.innerHTML = excerpt;
      link.append(...parts, text);
      return link;
    };
    const item = (result) => {
      const item = element("li", "", "");
      const { title, trail } = result.meta;
      // What is below a heading has a link of its own.
      const top = result.sub_results.find(({ url }) => url === result.url);
      const headings = result.sub_results.filter((part) => part !== top).slice(0, 3);
      const excerpt = top?.excerpt ?? (headings.length ? "" : result.excerpt);
      item.append(link(result.url, [element("span", "title", title), element("span", "trail", trail ?? "")], excerpt));
      const inner = element("ol", "", "");
      for (const { url, title, excerpt } of headings) {
        const entry = element("li", "", "");
        entry.append(link(url, [element("span", "heading", title)], excerpt));
        inner.append(entry);
      }
      if (headings.length) item.append(inner);
      return item;
    };

    const search = async () => {
      const query = input.value.trim();
      let found, results;
      try {
        found = query ? await (await load()).debouncedSearch(query, {}, 120) : { results: [] };
        if (!found) return; // The next letter came first.
        results = await Promise.all(found.results.slice(0, 12).map((result) => result.data()));
      } catch (error) {
        if (query === input.value.trim()) fail(error);
        return;
      }
      if (query !== input.value.trim()) return;
      const count = found.results.length;
      status.textContent = !query ? "" : count ? `${count} page${count === 1 ? "" : "s"}` : `Nothing found for “${query}”`;
      list.replaceChildren(...results.map(item));
      shown = query;
    };

    document.querySelector("[data-action=search]")?.addEventListener("click", open);
    document.addEventListener("keydown", (event) => {
      const isTyping = event.target.closest?.("input, textarea, select, [contenteditable]");
      const isShortcut = event.key === "k" && (event.metaKey || event.ctrlKey) || event.key === "/" && !isTyping;
      if (!isShortcut || dialog.open) return;
      event.preventDefault();
      open();
    });
    input.addEventListener("input", search);
    dialog.querySelector("form").addEventListener("submit", async (event) => {
      event.preventDefault();
      const query = input.value.trim();
      if (query !== shown) await search();
      // Somebody can type on or close the search while it runs.
      if (query === shown && query === input.value.trim() && dialog.open) list.querySelector("a")?.click();
    });
    dialog.addEventListener("keydown", (event) => {
      const step = { ArrowDown: 1, ArrowUp: -1 }[event.key];
      if (!step) return;
      event.preventDefault();
      const stops = [input, ...list.querySelectorAll("a")];
      stops[(stops.indexOf(document.activeElement) + step + stops.length) % stops.length].focus();
    });
    // A click on the backdrop, or on a result that is on the current page.
    dialog.addEventListener("click", (event) => { if (event.target === dialog || event.target.closest("a")) dialog.close(); });
  }

  // Diagrams. There is one drawing for each color scheme, so that a switch or a printout needs no new one.
  const diagrams = [...document.querySelectorAll("pre.mermaid")];
  const draw = async () => {
    const { default: mermaid } = await import(new URL(dataset.mermaid, document.baseURI));
    const fontFamily = getComputedStyle(document.body).fontFamily;
    const drawings = diagrams.map(() => []);
    for (const [theme, className] of [["default", "light-only"], ["dark", "dark-only"]]) {
      mermaid.initialize({ startOnLoad: false, theme, fontFamily, suppressErrorRendering: true });
      for (const [index, diagram] of diagrams.entries()) {
        const drawing = document.createElement("div");
        drawing.className = className;
        try {
          drawing.innerHTML = (await mermaid.render(`dxd-diagram-${index + 1}-${theme}`, diagram.textContent)).svg;
          drawings[index].push(drawing);
        } catch (error) {
          if (theme !== "default") continue;
          const message = document.createElement("p");
          message.className = "diagram-error";
          message.textContent = `This diagram has a mistake: ${error.message}`;
          diagram.before(message);
        }
      }
    }
    // A drawing is not as tall as its text. Keep what the reader is looking at where it is, unless the page goes to the
    // heading of the address afterwards.
    const target = hasMoved ? null : addressTarget();
    const padding = scrollPadding();
    const main = document.getElementById("dxd-main") ?? document.body;
    const marker = target ? null : [...main.querySelectorAll("h1, h2, h3, h4, h5, h6, p, li, table, pre:not(.mermaid)")]
      .find((element) => element.getBoundingClientRect().top >= padding - 1);
    const before = marker?.getBoundingClientRect().top;
    for (const [index, diagram] of diagrams.entries()) {
      if (!drawings[index].length) continue;
      const figure = document.createElement("div");
      figure.className = "mermaid";
      figure.append(...drawings[index]);
      diagram.replaceWith(figure);
    }
    if (marker) scrollBy({ top: marker.getBoundingClientRect().top - before, behavior: "instant" });
  };
  if (diagrams.length && dataset.mermaid) pending.push(draw().catch((error) => console.error("The diagrams could not be drawn:", error)));
  goToTarget();
}
