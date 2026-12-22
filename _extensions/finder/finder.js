// Client-side filtering for finder pages built by finder.lua.
//
// Single-select groups: a tile matches when it lists the selected option.
// Multi-select groups:  a tile matches when it lists *all* selected options.
// Groups without a selection do not restrict anything.
// Non-matching tiles are greyed out, not hidden.
(function () {
  function initFinder(root) {
    const form = root.querySelector(".finder-filters");
    const count = root.querySelector(".finder-count");
    const groups = Array.from(form.querySelectorAll("fieldset[data-key]"));
    const tiles = Array.from(root.querySelectorAll(".finder-tile")).map((el) => ({
      el,
      filter: JSON.parse(el.dataset.filter || "{}"),
    }));

    function update() {
      const selection = groups.map((g) => ({
        key: g.dataset.key,
        multi: g.dataset.type === "multi",
        values: Array.from(g.querySelectorAll("input:checked")).map((i) => i.value),
      }));

      let matches = 0;
      tiles.forEach(({ el, filter }) => {
        const ok = selection.every(({ key, multi, values }) => {
          if (values.length === 0) return true;
          const allowed = Array.isArray(filter[key]) ? filter[key] : [];
          return multi
            ? values.every((v) => allowed.includes(v))
            : values.some((v) => allowed.includes(v));
        });
        el.classList.toggle("finder-nomatch", !ok);
        if (ok) matches++;
      });

      if (count) {
        count.textContent =
          matches === tiles.length
            ? `Showing all ${tiles.length} options`
            : `${matches} of ${tiles.length} options match your requirements`;
      }
    }

    // Give every tile the height of the tallest tile.
    function equalizeHeights() {
      tiles.forEach(({ el }) => (el.style.minHeight = ""));
      const max = Math.max(...tiles.map(({ el }) => el.offsetHeight));
      tiles.forEach(({ el }) => (el.style.minHeight = `${max}px`));
    }

    // Coming from the site search (?q=...), Quarto has already wrapped the
    // matches in <mark>. Matches inside a closed popup are invisible, so
    // flag the tile or filter that holds them, and the link that opens the
    // popup. This must run before the popups are moved out of the finder.
    const hits = [];
    root.querySelectorAll(".finder-tile, .finder-group").forEach((el) => {
      if (!el.querySelector("mark")) return;
      el.classList.add("finder-search-match");
      hits.push(el);
      el.querySelectorAll("[data-bs-target]").forEach((link) => {
        const modal = el.querySelector(link.dataset.bsTarget);
        if (modal && modal.querySelector("mark")) link.classList.add("finder-search-match");
      });
    });
    const modals = Array.from(root.querySelectorAll(".finder-modal"));
    if (hits.length) {
      // Quarto scrolls to the first <mark> on pageshow, which fails when it
      // sits in a hidden popup; scroll to the first flagged element after it.
      window.addEventListener("pageshow", () =>
        requestAnimationFrame(() => requestAnimationFrame(() =>
          hits[0].scrollIntoView({ behavior: "smooth", block: "center" }))),
        { once: true });
      // Quarto removes its marks from <main> when the search text changes;
      // do the same for the popups (moved out of <main>) and the flags.
      const search = document.getElementById("quarto-search");
      if (search) {
        search.addEventListener("input", () => {
          modals.forEach((m) => m.querySelectorAll("mark").forEach((mark) => {
            const parent = mark.parentNode;
            mark.replaceWith(...mark.childNodes);
            parent.normalize();
          }));
          root.querySelectorAll(".finder-search-match")
            .forEach((el) => el.classList.remove("finder-search-match"));
        }, { once: true });
      }
    }

    // Popups for filter and tile descriptions. Move them to <body>: the
    // sticky sidebar and greyed-out tiles create stacking contexts that
    // would otherwise put a popup underneath its backdrop.
    modals.forEach((m) => document.body.appendChild(m));

    equalizeHeights();
    window.addEventListener("load", equalizeHeights);
    window.addEventListener("resize", equalizeHeights);
    if (document.fonts) document.fonts.ready.then(equalizeHeights);

    // Clicking anywhere on a tile opens its description, except on links
    // and buttons inside the tile, which keep their own behaviour.
    root.querySelectorAll(".finder-tile[data-modal]").forEach((el) => {
      el.addEventListener("click", (e) => {
        if (e.target.closest("a, button, input, label, summary")) return;
        if (window.getSelection().toString()) return; // user is selecting text
        const modal = document.querySelector(el.dataset.modal);
        if (modal && window.bootstrap) bootstrap.Modal.getOrCreateInstance(modal).show();
      });
    });

    form.addEventListener("change", update);
    // The reset event fires before the inputs are cleared.
    form.addEventListener("reset", () => setTimeout(update));
    update();
  }

  document.addEventListener("DOMContentLoaded", () => {
    document.querySelectorAll(".finder").forEach(initFinder);
  });
})();
