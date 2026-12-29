// Front page only: search, the access marker, arrow keys and the reader bar. Without it every link still works.
const $ = (s) => document.querySelector(s);
const names = [...document.querySelectorAll(".names a")], programs = names.filter((a) => !a.closest("details, .aside"));
const search = $("#q"), title = $("#title"), kinds = [...document.querySelectorAll(".kinds a")];
const reader = $(".reader"), helpers = $("details.group"), plain = title.textContent, plainTitle = document.title;
let access = "";

function show() {
  const q = search.value.trim().toLowerCase();
  const kind = kinds.find((k) => k.dataset.k === access);
  let hits = 0, extra = 0, first = null;
  for (const a of names) {
    const name = a.textContent.toLowerCase();
    const named = name.includes(q), told = q.length > 2 && (a.dataset.d || "").toLowerCase().includes(q);
    const hit = (q || kind) && (!q || named || told) && (!kind || (a.dataset.a || "").split(" ").includes(access));
    a.classList.toggle("hit", !!hit);
    if (!hit) continue;
    if (a.closest("details")) extra++; else hits++;
    const rank = name === q ? 0 : name.startsWith(q) ? 1 : named ? 2 : 3;
    if (!first || rank < first.rank) first = { a, rank };
  }
  document.body.classList.toggle("filtering", !!(q || kind));
  for (const k of kinds) { k.classList.toggle("on", k === kind); k.toggleAttribute("aria-current", k === kind); }
  const more = extra ? ` ${extra} XPC services and extensions too, below.` : "";
  $("#also").textContent = kind && !q ? "Apple's signature on them already says yes, so macOS does not ask you. That is permission, not proof that they use it." + more
    : q ? (first ? `Return opens ${first.a.textContent}.` + more : "No background program that ships with macOS matches. It may belong to an app you installed.") : $("#also").dataset.plain;
  title.textContent = q ? `${hits + extra} program${hits + extra === 1 ? " matches" : "s match"} “${search.value.trim()}”${kind ? " and may use " + kind.dataset.p : ""}.`
    : kind ? `${hits} of ${programs.length} background programs may use ${kind.dataset.p} without asking you.` : plain;
  document.title = kind && !q ? title.textContent : plainTitle;
  if (extra && q) helpers.open = true;
  const url = new URL(location);
  q ? url.searchParams.set("q", search.value.trim()) : url.searchParams.delete("q");
  access ? url.searchParams.set("access", access) : url.searchParams.delete("access");
  history.replaceState(null, "", url);
  return first && first.a;
}

for (const k of kinds) k.addEventListener("click", (e) => {
  if (e.metaKey || e.ctrlKey || e.shiftKey) return;
  e.preventDefault();
  access = access === k.dataset.k ? "" : k.dataset.k;
  show();
});
search.addEventListener("input", show);
search.addEventListener("keydown", (e) => {
  if (e.key === "Enter") { const a = show(); if (a && search.value.trim()) location = a.href; }
  if (e.key === "Escape") { search.value = ""; show(); }
  if (e.key === "ArrowDown") { e.preventDefault(); (names.find((a) => a.classList.contains("hit")) || names[0]).focus(); }
});
document.addEventListener("keydown", (e) => {
  if (e.key === "/" && document.activeElement !== search && !e.metaKey && !e.ctrlKey) { e.preventDefault(); search.focus(); }
  if (e.key === "Escape" && document.activeElement !== search && access) { access = ""; show(); }
});

// One tab stop for the whole directory; arrows move inside it. With a filter on, they step through the marked names.
names.forEach((a, i) => (a.tabIndex = i ? -1 : 0));
$("main").addEventListener("keydown", (e) => {
  const from = document.activeElement;
  if (!names.includes(from)) return;
  const pool = names.filter((a) => (helpers.open || !a.closest("details")) && (!document.body.classList.contains("filtering") || a.classList.contains("hit") || a === from));
  const i = pool.indexOf(from);
  let to;
  if (e.key === "ArrowRight") to = pool[i + 1];
  if (e.key === "ArrowLeft") to = pool[i - 1];
  if (e.key === "Home") to = pool[0];
  if (e.key === "End") to = pool.at(-1);
  if (e.key === "ArrowDown" || e.key === "ArrowUp") {
    const down = e.key === "ArrowDown", r = from.getBoundingClientRect(), x = r.left + r.width / 2;
    let best = Infinity;
    for (const a of down ? pool.slice(i + 1, i + 90) : pool.slice(Math.max(0, i - 90), i)) {
      const b = a.getBoundingClientRect(), dy = down ? b.top - r.top : r.top - b.top;
      if (dy < 4) continue;
      const cost = dy * 4 + Math.abs(b.left + b.width / 2 - x);
      if (cost < best) { best = cost; to = a; }
    }
  }
  if (!to) return;
  e.preventDefault();
  from.tabIndex = -1; to.tabIndex = 0; to.focus();
});

function read(a) {
  reader.classList.toggle("show", !!a);
  if (!a) return;
  reader.querySelector("b").textContent = a.textContent;
  reader.querySelector("i").textContent = a.dataset.d || "No sourced description yet.";
  const may = (a.dataset.a || "").split(" ").filter(Boolean).map((k) => kinds.find((c) => c.dataset.k === k).dataset.t);
  reader.querySelector("span").textContent = may.length ? "May use without asking: " + may.join(", ") : "";
}
$("main").addEventListener("pointerover", (e) => read(e.target.closest(".names a")));
$("main").addEventListener("focusin", (e) => read(e.target.closest(".names a")));
$("main").addEventListener("focusout", () => read(null));

const start = new URLSearchParams(location.search);
search.value = start.get("q") || "";
access = kinds.some((k) => k.dataset.k === start.get("access")) ? start.get("access") : "";
if (search.value || access) show();
