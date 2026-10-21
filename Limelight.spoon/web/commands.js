// Command bar. Lua calls ll.open(data) before showing the webview and
// ll.setPreview(windowID, url) when a snapshot is ready; the page answers
// through the "limelight" message handler with highlight, run and cancel.
(function () {
  "use strict";

  const GLYPHS = {
    enlarge: '<path d="M9.5 2.5h4v4M6.5 13.5h-4v-4M13.5 2.5 9 7M2.5 13.5 7 9"/>',
    close: '<path d="m4 4 8 8M12 4l-8 8"/>',
    remove: '<circle cx="8" cy="8" r="6"/><path d="M5.2 8h5.6"/>',
    behind: '<rect x="5.5" y="1.5" width="9" height="7" rx="1.5"/><path d="M3.5 5.5h-1a1 1 0 0 0-1 1v7a1 1 0 0 0 1 1h7a1 1 0 0 0 1-1v-1"/>',
    forward: '<rect x="1.5" y="5.5" width="9" height="7" rx="1.5"/><path d="M5.5 3.5v-1a1 1 0 0 1 1-1h7a1 1 0 0 1 1 1v6a1 1 0 0 1-1 1h-1"/>',
    layout: '<rect x="1.5" y="2.5" width="13" height="11" rx="1.5"/><path d="M8 2.5v11M8 8h6.5"/>',
    panel: '<rect x="1.5" y="2.5" width="13" height="11" rx="1.5"/><path d="M10.5 2.5v11"/>',
    split: '<rect x="1.5" y="2.5" width="13" height="11" rx="1.5"/><path d="M8 2.5v11M4 8h2M5 7l1 1-1 1"/>',
    prompt: '<rect x="1.5" y="4.5" width="13" height="7" rx="1.5"/><path d="M5 6.5v3"/>',
    pin: '<path d="M6 1.5h4M7 1.5v4L4.5 9h7L9 5.5v-4M8 9v5.5"/>',
    save: '<path d="M2.5 2.5h8.5l2.5 2.5v8.5h-11z"/><path d="M5 2.5v3.5h5V2.5M5 13.5V9.5h6v4"/>',
  };
  const glyph = (kind) => `<span class="glyph"><svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">${GLYPHS[kind]}</svg></span>`;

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

  // Same subsequence scoring as the window search: word starts and runs count
  // up, gaps count down.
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

  // Every word typed has to match: a number names the window, anything else
  // the command name first and the window title otherwise, so "close 2" and
  // "cl ssh" both work.
  function match(words, row) {
    const result = { score: 0, name: [], title: [] };
    for (const word of words) {
      if (/^\d+$/.test(word) && row.index) {
        if (Number(word) !== row.index) return null;
        result.score += 30;
        continue;
      }
      const name = subsequence(word, row.name);
      if (name) {
        result.score += name.score + 10;
        result.name.push(...name.indexes);
        continue;
      }
      const title = row.title ? subsequence(word, row.title) : null;
      if (!title) return null;
      result.score += title.score;
      result.title.push(...title.indexes);
    }
    return result;
  }

  function marked(text, indexes) {
    const set = new Set(indexes);
    let out = "";
    for (let i = 0; i < text.length; i++) out += set.has(i) ? `<mark>${esc(text[i])}</mark>` : esc(text[i]);
    return out;
  }

  const appIcon = (url) => (url ? `<img src="${url}" alt="">` : '<span class="blank"></span>');

  function filter() {
    const words = query.value.trim().toLowerCase().split(/\s+/).filter(Boolean);
    const found = [];
    data.rows.forEach((row, order) => {
      const m = match(words, row);
      if (m) found.push({ row, m, order });
    });
    found.sort((a, b) => b.m.score - a.m.score || a.order - b.order);
    shown = found;
    selected = Math.min(selected, Math.max(0, shown.length - 1));
  }

  function rowHTML(entry, i) {
    const row = entry.row;
    const classes = "row " + row.kind + (i === selected ? " sel" : "");
    const lead = row.index ? `${appIcon(row.icon)}<span class="num">${row.index}</span>` : glyph(row.kind);
    const sub = row.index ? marked(row.title || "", entry.m.title) + (row.app ? " · " + esc(row.app) : "") : esc(row.description);
    const key = i < 9 ? `<span class="kbd">⌘${i + 1}</span>` : "";
    return `<div class="${classes}" data-i="${i}" role="option"><span class="lead">${lead}</span><span class="tx"><span class="t1">${marked(row.name, entry.m.name)}</span><span class="t2">${sub}</span></span><span class="end">${key}</span></div>`;
  }

  function renderList() {
    $("count").textContent = shown.length + (shown.length === 1 ? " command" : " commands");
    list.innerHTML = shown.length ? shown.map(rowHTML).join("") : `<div class="c-empty">No commands match “${esc(query.value)}”.</div>`;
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
    if (!row.index) {
      shot.innerHTML = `<div class="fallback">${glyph(row.kind)}<strong>${esc(row.name)}</strong><span>${esc(row.description)}</span></div>`;
      meta.innerHTML = "";
      return;
    }
    const preview = row.windowID ? previews.get(row.windowID) : null;
    if (preview === undefined) {
      shot.innerHTML = "";
    } else if (preview) {
      shot.innerHTML = `<img class="shot" src="${preview}" alt="">`;
    } else {
      const reason = row.windowID ? "No snapshot: the window is minimized, on another Space, or Screen Recording is not allowed." : "The window is not open.";
      shot.innerHTML = `<div class="fallback">${appIcon(row.icon)}<strong>${esc(row.title || "")}</strong><span>${reason}</span></div>`;
    }
    const details = [row.app, row.size].filter(Boolean).map(esc).join(" · ");
    const chips = (row.kind === "close" ? '<span class="chip chip-danger">Closes the window</span>' : "") + `<span class="chip chip-cluster">Window ${row.index}</span>`;
    meta.innerHTML = `<div class="mt"><span class="m1">${esc(row.title || "")}</span><span class="m2">${details}</span></div><div class="chips">${chips}</div>`;
  }

  function renderFoot() {
    const entry = shown[selected];
    const run = entry
      ? `<span class="hint primary${entry.row.kind === "close" ? " danger" : ""}"><span class="kbd">↵</span>${esc(entry.row.label)}</span>`
      : "";
    $("foot").innerHTML =
      `<span class="hints"><span class="hint"><span class="kbd">↑</span><span class="kbd">↓</span> move</span><span class="hint"><span class="kbd">⌘1–9</span> run</span></span>` +
      `<span class="hints">${run}<span class="hint"><span class="kbd">esc</span> close</span></span>`;
  }

  function render() {
    renderList();
    renderPreview();
    renderFoot();
    const entry = shown[selected];
    const id = entry && entry.row.windowID ? entry.row.windowID : null;
    if (id !== highlightedID) {
      highlightedID = id;
      if (id !== null && !previews.has(id)) post({ type: "highlight", windowID: id });
    }
  }

  function run(i) {
    const entry = shown[i];
    if (entry) post({ type: "run", id: entry.row.id });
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
      run(selected);
    } else if (e.metaKey && /^[1-9]$/.test(e.key)) {
      e.preventDefault();
      run(Number(e.key) - 1);
    }
  });

  list.addEventListener("mousemove", (e) => {
    // see search.js: a scroll under a still pointer also sends mousemove
    if (!e.movementX && !e.movementY) return;
    const row = e.target.closest(".row");
    if (row && Number(row.dataset.i) !== selected) {
      selected = Number(row.dataset.i);
      render();
    }
  });
  list.addEventListener("click", (e) => {
    const row = e.target.closest(".row");
    if (row) run(Number(row.dataset.i));
  });
  document.body.addEventListener("mousedown", (e) => {
    if (!e.target.closest(".bar")) post({ type: "cancel" });
  });

  window.ll = {
    open(next) {
      data = next;
      document.documentElement.dataset.theme = next.theme;
      previews.clear();
      highlightedID = null;
      selected = 0;
      query.value = "";
      filter();
      render();
      query.focus();
    },
    setPreview(windowID, url) {
      previews.set(windowID, url);
      if (highlightedID === windowID) renderPreview();
    },
  };
})();
