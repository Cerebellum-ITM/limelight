// Window search panel. Lua calls ll.open(data) before showing the webview and
// ll.setPreview(windowID, url) when a snapshot is ready; the page answers
// through the "limelight" message handler with highlight, pick and cancel.
(function () {
  "use strict";

  const MONITOR_SVG = '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.3"><rect x="1.5" y="2.5" width="13" height="8.5" rx="1.5"/><path d="M6 13.5h4M8 11v2.5"/></svg>';
  const REMOVE_SVG = '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"><circle cx="8" cy="8" r="6"/><path d="M5.2 8h5.6"/></svg>';

  const $ = (id) => document.getElementById(id);
  const query = $("query");
  const list = $("list");
  const esc = (text) => String(text).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
  const post = (message) => window.webkit.messageHandlers.limelight.postMessage(message);

  let data = { rows: [] };
  let shown = [];
  let selected = 0;
  let highlightedID = null;
  const previews = new Map();

  // Subsequence match: every typed letter in order, scored up for word starts
  // and runs, down for gaps.
  function subsequence(typed, text) {
    const lower = text.toLowerCase();
    const indexes = [];
    let from = 0, score = 0, previous = -2;
    for (const letter of typed) {
      const i = lower.indexOf(letter, from);
      if (i < 0) return null;
      if (i === 0 || /[\s\-—~/:.]/.test(text[i - 1])) score += 8;
      if (i === previous + 1) score += 5;
      score -= Math.min(i - from, 6) * 0.5;
      indexes.push(i);
      previous = i;
      from = i + 1;
    }
    return { indexes, score };
  }

  // App names rank above titles; a query spanning both matches last.
  function match(typed, row) {
    if (!typed) return { score: 0, app: [], title: [] };
    const app = subsequence(typed, row.app);
    if (app) return { score: app.score + 20, app: app.indexes, title: [] };
    const title = subsequence(typed, row.title);
    if (title) return { score: title.score, app: [], title: title.indexes };
    const both = subsequence(typed, row.app + " " + row.title);
    if (!both) return null;
    const offset = row.app.length + 1;
    return {
      score: both.score - 10,
      app: both.indexes.filter((i) => i < offset - 1),
      title: both.indexes.filter((i) => i >= offset).map((i) => i - offset),
    };
  }

  function marked(text, indexes) {
    const set = new Set(indexes);
    let out = "";
    for (let i = 0; i < text.length; i++) out += set.has(i) ? `<mark>${esc(text[i])}</mark>` : esc(text[i]);
    return out;
  }

  const icon = (url, className) => (url ? `<img class="${className}" src="${url}" alt="">` : `<span class="${className}"></span>`);

  function filter() {
    const typed = query.value.trim().toLowerCase().replace(/\s+/g, "");
    const found = [];
    data.rows.forEach((row, order) => {
      if (row.remove) return;
      const m = match(typed, row);
      if (m) found.push({ row, m, order });
    });
    found.sort((a, b) => b.m.score - a.m.score || a.order - b.order);
    shown = found;
    const remove = data.rows.find((row) => row.remove);
    if (remove) shown.push({ row: remove });
    selected = Math.min(selected, Math.max(0, shown.length - 1));
  }

  function renderContext() {
    const c = data.context || {};
    let html = `<span>${esc(c.text || "")}</span>`;
    if (c.title) html += `<span class="ctx-title">${c.icon ? `<img src="${c.icon}" alt="">` : ""}${esc(c.title)}</span>`;
    if (c.quote) html = `<span>${esc(c.text)} <span class="q">“${esc(c.quote)}”</span> ${esc(c.rest || "")}</span>`;
    if (c.steps > 1) {
      const dots = Array.from({ length: c.steps }, (_, i) => `<i class="${i + 1 < c.step ? "done" : i + 1 === c.step ? "on" : ""}"></i>`).join("");
      html += `<span class="steps">${dots}</span>`;
    }
    $("context").innerHTML = html;
  }

  function rowHTML(entry, i) {
    const row = entry.row;
    const sel = i === selected ? " sel" : "";
    if (row.remove) {
      return `<div class="s-sep"></div><div class="row remove${sel}" data-i="${i}" role="option"><span class="ri">${REMOVE_SVG}</span><span class="tx"><span class="t1">${esc(row.title)}</span><span class="t2">${esc(row.subtitle)}</span></span><span class="end"></span></div>`;
    }
    const title = row.untitled
      ? `<span class="t1 untitled">${MONITOR_SVG}${marked(row.title, entry.m.title)}</span>`
      : `<span class="t1">${marked(row.title, entry.m.title)}</span>`;
    const sub = marked(row.app, entry.m.app) + (row.position ? " · " + row.position : "");
    const chip = row.companion
      ? '<span class="chip chip-accent">Companion</span>'
      : row.cluster ? `<span class="chip chip-cluster">Window ${row.cluster}</span>` : "";
    const key = i < 9 ? `<span class="kbd">⌘${i + 1}</span>` : "";
    return `<div class="row${sel}" data-i="${i}" role="option">${icon(row.icon, "icon")}<span class="tx">${title}<span class="t2">${sub}</span></span><span class="end">${chip}${key}</span></div>`;
  }

  function renderList() {
    const windows = shown.filter((entry) => !entry.row.remove).length;
    $("count").textContent = windows + (windows === 1 ? " window" : " windows");
    let html = shown.map(rowHTML).join("");
    if (!windows) html = `<div class="s-empty">No windows match “${esc(query.value)}”.</div>` + html;
    list.innerHTML = html;
    const el = list.querySelector(".row.sel");
    if (el) {
      const top = el.offsetTop, bottom = top + el.offsetHeight;
      if (top < list.scrollTop + 6) list.scrollTop = top - 6;
      else if (bottom > list.scrollTop + list.clientHeight - 6) list.scrollTop = bottom - list.clientHeight + 6;
    }
  }

  function renderPreview() {
    const entry = shown[selected];
    const shot = $("shot"), meta = $("meta");
    if (!entry) {
      shot.innerHTML = "";
      meta.innerHTML = "";
      return;
    }
    const row = entry.row;
    if (row.remove) {
      const columns = row.slots <= 3 ? row.slots : Math.ceil(Math.sqrt(row.slots));
      const cells = Array.from({ length: row.slots }, (_, i) => `<i class="${i + 1 === row.slot ? "gone" : ""}">${i + 1}</i>`).join("");
      shot.innerHTML = `<div class="fallback"><div class="slot-map" style="grid-template-columns: repeat(${columns}, 1fr)">${cells}</div><span>Slot ${row.slot} is unbound and the cluster reflows to ${row.slots - 1} ${row.slots - 1 === 1 ? "window" : "windows"}.</span></div>`;
      meta.innerHTML = `<div class="mt"><span class="m1">Remove slot ${row.slot}</span><span class="m2">Cluster on ${esc(row.screen)} · ${row.slots} slots</span></div>`;
      return;
    }
    const preview = previews.get(row.windowID);
    if (preview === undefined) {
      shot.innerHTML = "";
    } else if (preview) {
      shot.innerHTML = `<img class="shot" src="${preview}" alt="">`;
    } else {
      shot.innerHTML = `<div class="fallback">${icon(row.icon, "")}<strong>${esc(row.title)}</strong><span>No snapshot: the window is minimized, on another Space, or Screen Recording is not allowed.</span></div>`;
    }
    const chips = (row.companion ? '<span class="chip chip-accent">Companion</span>' : "") + (row.cluster ? `<span class="chip chip-cluster">Window ${row.cluster}</span>` : "");
    meta.innerHTML = `<div class="mt"><span class="m1">${esc(row.title)}</span><span class="m2">${esc(row.app)}${row.position ? " · " + row.position : ""} · ${esc(row.screen)} · ${esc(row.size)}</span></div><div class="chips">${chips}</div>`;
  }

  function renderFoot() {
    const entry = shown[selected];
    const action = (entry && entry.row.pickLabel) || data.pickLabel;
    $("foot").innerHTML =
      `<span class="hints"><span class="hint"><span class="kbd">↑</span><span class="kbd">↓</span> move</span><span class="hint"><span class="kbd">⌘1–9</span> pick</span></span>` +
      `<span class="hints"><span class="hint primary"><span class="kbd">↵</span>${esc(action)}</span><span class="hint"><span class="kbd">esc</span> ${esc(data.cancelLabel)}</span></span>`;
  }

  function render() {
    renderList();
    renderPreview();
    renderFoot();
    const entry = shown[selected];
    const id = entry && !entry.row.remove ? entry.row.windowID : null;
    if (id !== highlightedID) {
      highlightedID = id;
      if (id !== null && !previews.has(id)) post({ type: "highlight", windowID: id });
    }
  }

  function pick(i) {
    const entry = shown[i];
    if (entry) post({ type: "pick", id: entry.row.id });
  }

  query.addEventListener("input", () => {
    selected = 0;
    filter();
    render();
  });

  document.addEventListener("keydown", (e) => {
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
    } else if (e.metaKey && /^[1-9]$/.test(e.key)) {
      e.preventDefault();
      const i = Number(e.key) - 1;
      if (i < count && !shown[i].row.remove) pick(i);
    }
  });

  list.addEventListener("mousemove", (e) => {
    // WebKit also sends mousemove when the list scrolls under a still pointer,
    // which would steal the row picked with the arrow keys
    if (!e.movementX && !e.movementY) return;
    const row = e.target.closest(".row");
    if (row && Number(row.dataset.i) !== selected) {
      selected = Number(row.dataset.i);
      render();
    }
  });
  list.addEventListener("click", (e) => {
    const row = e.target.closest(".row");
    if (row) pick(Number(row.dataset.i));
  });
  document.body.addEventListener("mousedown", (e) => {
    if (!e.target.closest(".search")) post({ type: "cancel" });
  });

  window.ll = {
    open(next) {
      data = next;
      // an empty Lua table arrives as {}, not []
      if (!Array.isArray(data.rows)) data.rows = [];
      document.documentElement.dataset.theme = next.theme;
      previews.clear();
      highlightedID = null;
      selected = 0;
      query.value = "";
      query.placeholder = next.placeholder || "Search windows";
      renderContext();
      filter();
      render();
      query.focus();
    },
    setPreview(windowID, url) {
      previews.set(windowID, url);
      if (highlightedID === windowID) renderPreview();
    },
    focus() {
      query.focus();
    },
  };
})();
