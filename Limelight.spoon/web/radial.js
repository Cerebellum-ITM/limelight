// Layouts radial. The keyboard stays with Lua's modal, so this page never
// takes focus: Lua calls ll.render(state) after every key and ll.shake(index)
// for a refused toggle; a click on a tile posts { type: "toggle", index }.
(function () {
  "use strict";

  const CHECK_SVG = '<svg viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m2.5 6.3 2.3 2.2 4.7-5"/></svg>';
  const ARROW_SVG = '<svg viewBox="0 0 8 8" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"><path d="m3 1.5 2.5 2.5L3 6.5"/></svg>';
  const CENTER = 230;
  const RADIUS = 152;

  const dial = document.getElementById("dial");
  const idle = document.getElementById("idle");
  const esc = (text) => String(text).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
  const post = (message) => window.webkit.messageHandlers.limelight.postMessage(message);
  const rect = (u, inset) => `left:calc(${u[0] * 100}% + ${inset}px);top:calc(${u[1] * 100}% + ${inset}px);width:calc(${u[2] * 100}% - ${inset * 2}px);height:calc(${u[3] * 100}% - ${inset * 2}px)`;
  const diagram = (layout) => `<b class="m" style="${rect(layout.main, 1.5)}"></b>` + (layout.side ? `<b class="s" style="${rect(layout.side, 1.5)}"></b>` : "");

  let built = "";

  // Items sit on a circle, the first one at twelve o'clock, clockwise.
  function buildTiles(layouts) {
    dial.querySelectorAll(".tile").forEach((tile) => tile.remove());
    layouts.forEach((layout, i) => {
      const angle = -Math.PI / 2 + (i * 2 * Math.PI) / layouts.length;
      const tile = document.createElement("div");
      tile.className = "tile";
      tile.style.left = CENTER + RADIUS * Math.cos(angle) - 59 + "px";
      tile.style.top = CENTER + RADIUS * Math.sin(angle) - 46 + "px";
      tile.innerHTML = `<span class="kbd num">${i + 1}</span><span class="chk">${CHECK_SVG}</span><span class="dia">${diagram(layout)}</span><span class="lbl">${esc(layout.label)}</span>`;
      tile.addEventListener("click", () => post({ type: "toggle", index: i + 1 }));
      dial.appendChild(tile);
    });
  }

  function restartIdle(seconds) {
    idle.style.setProperty("--idle", seconds + "s");
    idle.classList.remove("run");
    void idle.getBoundingClientRect();
    idle.classList.add("run");
  }

  window.ll = {
    render(state) {
      document.documentElement.dataset.theme = state.theme;
      const signature = JSON.stringify(state.layouts);
      if (signature !== built) {
        buildTiles(state.layouts);
        built = signature;
      }
      const selected = new Set(state.selected);
      const hasCompanion = state.companions > 0;
      dial.querySelectorAll(".tile").forEach((tile, i) => {
        const layout = state.layouts[i];
        tile.classList.toggle("on", selected.has(layout.id));
        tile.classList.toggle("cur", i + 1 === state.cursor);
        tile.classList.toggle("dim", !hasCompanion && !!layout.side);
      });

      const cycle = state.layouts.filter((layout) => selected.has(layout.id) && (hasCompanion || !layout.side));
      const skipped = state.layouts.filter((layout) => selected.has(layout.id) && layout.side && !hasCompanion).length;
      const minis = cycle.map((layout) => `<span class="mini">${diagram(layout)}</span>`).join(ARROW_SVG);
      let status = `${cycle.length} in cycle`;
      if (hasCompanion) status += ` · ${state.companions} ${state.companions === 1 ? "companion" : "companions"}`;
      else if (skipped) status = `${skipped} skipped until a companion`;
      document.getElementById("center").innerHTML =
        (state.icon ? `<img src="${state.icon}" alt="">` : "") +
        `<span class="rt">${esc(state.title || "")}</span><span class="r-cycle">${minis}</span><span class="rs">${status}</span>`;

      document.getElementById("hints").innerHTML = state.hints
        .map((hint) => `<span class="hint">${hint.keys.map((key) => `<span class="kbd">${esc(key)}</span>`).join("")} ${esc(hint.text)}</span>`)
        .join("");
      restartIdle(state.timeout);
    },
    shake(index) {
      const tile = dial.querySelectorAll(".tile")[index - 1];
      if (!tile) return;
      tile.classList.remove("shake");
      void tile.offsetWidth;
      tile.classList.add("shake");
    },
  };
})();
