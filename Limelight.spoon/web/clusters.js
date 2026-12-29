// Cluster switcher. Lua calls ll.open(data) before showing the webview and
// ll.unreachable(id) when the picked cluster's monitor is unplugged; the page
// answers through the "limelight" message handler with pick, rename and cancel.
// Picking a cluster in view hides it; picking any other brings it forward.
(function () {
  "use strict";

  const $ = (id) => document.getElementById(id);
  const query = $("query");
  const list = $("list");
  const esc = (text) => String(text).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
  const post = (message) => window.webkit.messageHandlers.limelight.postMessage(message);

  let data = { rows: [] };
  let shown = [];
  let selected = 0;
  let renaming = null;
  let unreachable = null;

  // Every typed letter in the name or a window title, in order.
  function matches(typed, row) {
    if (!typed) return true;
    const texts = [row.name, ...row.windows.map((w) => w.title + " " + w.app)];
    return texts.some((text) => {
      const lower = text.toLowerCase();
      let from = 0;
      for (const letter of typed) {
        from = lower.indexOf(letter, from) + 1;
        if (!from) return false;
      }
      return true;
    });
  }

  function filter() {
    const typed = query.value.trim().toLowerCase().replace(/\s+/g, "");
    shown = data.rows.filter((row) => matches(typed, row));
    selected = Math.min(selected, Math.max(0, shown.length - 1));
  }

  const plural = (count, word) => `${count} ${word}${count === 1 ? "" : "s"}`;

  function rowHTML(row, i) {
    const sel = i === selected ? " sel" : "";
    const off = row.connected ? "" : " off";
    const name = row.id === renaming
      ? `<input class="rename" id="rename" value="${esc(row.name)}" spellcheck="false" aria-label="Cluster name">`
      : `<span class="t1">${esc(row.name)}</span>`;
    const chip = !row.connected
      ? '<span class="chip chip-off">Unplugged</span>'
      : row.shown ? '<span class="chip chip-cluster">Shown</span>'
      : '<span class="chip chip-hidden">Hidden</span>';
    const key = i < 9 ? `<span class="kbd">⌘${i + 1}</span>` : "";
    return `<div class="row${sel}${off}" data-i="${i}" role="option"><span class="stack">${row.windows.length}</span><span class="tx">${name}<span class="t2">${plural(row.windows.length, "window")} · ${esc(row.screen)}</span></span><span class="end">${chip}${key}</span></div>`;
  }

  function renderList() {
    $("count").textContent = plural(shown.length, "cluster");
    list.innerHTML = shown.length ? shown.map(rowHTML).join("") : `<div class="s-empty">No clusters match “${esc(query.value)}”.</div>`;
    const el = list.querySelector(".row.sel");
    if (el) {
      const top = el.offsetTop, bottom = top + el.offsetHeight;
      if (top < list.scrollTop + 6) list.scrollTop = top - 6;
      else if (bottom > list.scrollTop + list.clientHeight - 6) list.scrollTop = bottom - list.clientHeight + 6;
    }
  }

  // The slots drawn where they sit on their monitor, scaled to the pane.
  function renderPreview() {
    const row = shown[selected];
    const shot = $("shot"), meta = $("meta");
    if (!row) {
      shot.innerHTML = "";
      meta.innerHTML = "";
      return;
    }
    const box = shot.getBoundingClientRect();
    const area = row.area;
    const scale = Math.min(box.width / area.w, box.height / area.h);
    const cells = row.windows.map((w, i) => {
      const f = w.frame;
      const style = `left:${(f.x - area.x) * scale + 2}px;top:${(f.y - area.y) * scale + 2}px;width:${f.w * scale - 4}px;height:${f.h * scale - 4}px`;
      return `<div class="win" style="${style}"><b>${i + 1}</b>${w.icon ? `<img src="${w.icon}" alt="">` : ""}<span>${esc(w.title || w.app)}</span></div>`;
    }).join("");
    shot.innerHTML = `<div class="monitor${row.connected ? "" : " off"}" style="width:${area.w * scale}px;height:${area.h * scale}px">${cells}</div>`;
    const status = row.id === unreachable
      ? '<span class="unreachable">Its monitor is unplugged; plug it in to go there.</span>'
      : `${plural(row.windows.length, "window")} on ${esc(row.screen)}`;
    meta.innerHTML = `<div class="mt"><span class="m1">${esc(row.name)}</span><span class="m2">${status}</span></div>`;
  }

  function renderFoot() {
    const hints = renaming !== null
      ? [["↵", "save name"], ["esc", "cancel"]]
      : [["⌘N", "rename"], ["↵", shown[selected] && shown[selected].shown ? "hide" : "go to cluster"], ["esc", "close"]];
    $("foot").innerHTML =
      `<span class="hints"><span class="hint"><span class="kbd">↑</span><span class="kbd">↓</span> move</span><span class="hint"><span class="kbd">⌘1–9</span> pick</span></span>` +
      `<span class="hints">${hints.map(([key, text], i) => `<span class="hint${i === hints.length - 2 ? " primary" : ""}"><span class="kbd">${key}</span>${text}</span>`).join("")}</span>`;
  }

  function render() {
    renderList();
    renderPreview();
    renderFoot();
  }

  function pick(i) {
    const row = shown[i];
    if (row) post({ type: "pick", id: row.id });
  }

  function startRename() {
    const row = shown[selected];
    if (!row) return;
    renaming = row.id;
    render();
    const input = $("rename");
    input.focus();
    input.select();
  }

  function endRename(save) {
    const row = data.rows.find((r) => r.id === renaming);
    const name = $("rename").value.trim();
    renaming = null;
    if (save && name && name !== row.name) {
      row.name = name;
      post({ type: "rename", id: row.id, name });
    }
    render();
    query.focus();
  }

  query.addEventListener("input", () => {
    selected = 0;
    filter();
    render();
  });

  document.addEventListener("keydown", (e) => {
    if (renaming !== null) {
      if (e.key === "Enter" || e.key === "Escape") {
        e.preventDefault();
        endRename(e.key === "Enter");
      }
      return;
    }
    const count = shown.length;
    if (e.key === "Escape") {
      e.preventDefault();
      post({ type: "cancel" });
    } else if (e.key === "ArrowDown" && count) {
      e.preventDefault();
      selected = (selected + 1) % count;
      render();
    } else if (e.key === "ArrowUp" && count) {
      e.preventDefault();
      selected = (selected - 1 + count) % count;
      render();
    } else if (e.key === "Enter") {
      e.preventDefault();
      pick(selected);
    } else if (e.metaKey && e.key === "n") {
      e.preventDefault();
      startRename();
    } else if (e.metaKey && /^[1-9]$/.test(e.key)) {
      e.preventDefault();
      const i = Number(e.key) - 1;
      if (i < count) pick(i);
    }
  });

  list.addEventListener("mousemove", (e) => {
    // WebKit also sends mousemove when the list scrolls under a still pointer,
    // which would steal the row picked with the arrow keys
    if (!e.movementX && !e.movementY) return;
    const row = e.target.closest(".row");
    if (row && renaming === null && Number(row.dataset.i) !== selected) {
      selected = Number(row.dataset.i);
      render();
    }
  });
  list.addEventListener("click", (e) => {
    const row = e.target.closest(".row");
    if (row && renaming === null) pick(Number(row.dataset.i));
  });
  document.body.addEventListener("mousedown", (e) => {
    if (!e.target.closest(".search")) post({ type: "cancel" });
  });

  window.ll = {
    open(next) {
      data = next;
      // an empty Lua table arrives as {}, not []
      if (!Array.isArray(data.rows)) data.rows = [];
      data.rows.forEach((row) => {
        if (!Array.isArray(row.windows)) row.windows = [];
      });
      document.documentElement.dataset.theme = next.theme;
      selected = 0;
      renaming = null;
      unreachable = null;
      query.value = "";
      filter();
      render();
      query.focus();
    },
    unreachable(id) {
      unreachable = id;
      renderPreview();
    },
  };
})();
