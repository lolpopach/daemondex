// Front page only: search, the access marker, arrow keys and the reader bar. Without it every link still works, and Photos stays marked.
const $ = (s) => document.querySelector(s);
const names = [...document.querySelectorAll(".names a")], programs = names.filter((a) => !a.closest("details, .aside"));
const search = $("#q"), title = $("#title"), also = $("#also"), all = $("#all"), kinds = [...document.querySelectorAll(".kinds a")];
const reader = $(".reader"), helpers = $("details.group"), plainTitle = document.title;
const FIRST = kinds.find((k) => k.classList.contains("on")).dataset.k; // marked until the visitor searches or picks
const NONE = "none";
let picked = null; // null: nothing chosen yet, so the address stays clean

const nameOf = (a) => a.firstChild.data;
const titleOf = (key) => kinds.find((k) => k.dataset.k === key)?.dataset.t ?? key.replace("-", " "); // a kind that only extensions use has no link
const may = (a) => (a.dataset.a || "").split(" ").filter(Boolean);
const haystack = new Map(names.map((a) => [a, [nameOf(a), a.dataset.d, a.dataset.s, ...may(a).map(titleOf)].join(" ").toLowerCase()]));
// "indexing" should find "index", and people say CPU where the texts say processor.
const stem = (w) => (w.length > 5 ? w.replace(/(ing|ed|es|s)$/, "") : w);
const has = (text, w) => text.includes(stem(w)) || (w === "cpu" && text.includes("processor"));

function distance(a, b) {
  let row = [...Array(b.length + 1).keys()];
  for (let i = 1; i <= a.length; i++) {
    const next = [i];
    for (let j = 1; j <= b.length; j++) next[j] = Math.min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (a[i - 1] !== b[j - 1]));
    row = next;
  }
  return row[b.length];
}
function closest(q) {
  const near = Math.max(1, Math.floor(q.length / 4));
  return q.length < 4 ? [] : names.map((a) => ({ a, d: distance(q, nameOf(a).toLowerCase()) })).filter((x) => x.d <= near).sort((x, y) => x.d - y.d).slice(0, 3).map((x) => x.a);
}
function mark(a, on) {
  if (a.classList.contains("hit") === on) return;
  a.classList.toggle("hit", on);
  if (on) a.insertAdjacentHTML("beforeend", "<span class=vh>, marked</span>"); else a.querySelector(".vh")?.remove();
}
const count = (n, one, many) => `${n} ${n === 1 ? one : many}`;

function show() {
  const typed = search.value.trim(), q = typed.toLowerCase(), terms = q.split(/\s+/).filter(Boolean);
  const kind = kinds.find((k) => k.dataset.k === (picked ?? (q ? NONE : FIRST)));
  let marked = 0, found = 0, extra = 0, first = null;
  for (const a of names) {
    const name = nameOf(a).toLowerCase(), matches = !q || terms.every((w) => has(haystack.get(a), w));
    const inKind = !!kind && may(a).includes(kind.dataset.k);
    mark(a, matches && (kind ? inKind : !!q));
    a.classList.toggle("match", !!(q && kind && matches && !inKind));
    if (!matches || !(q || inKind)) continue;
    if (a.closest("details")) extra++; else found++;
    if (inKind && !a.closest("details")) marked++;
    const rank = name === q ? 0 : name.startsWith(terms.join("")) ? 1 : terms.every((w) => name.includes(w)) ? 2 : 3;
    if (q && (!first || rank < first.rank)) first = { a, rank };
  }
  document.body.classList.toggle("filtering", !!(q || kind));
  for (const k of kinds) { k.classList.toggle("on", k === kind); k.toggleAttribute("aria-current", k === kind); }
  if (q && !first) {
    const near = closest(q);
    title.textContent = `Nothing here matches “${typed}”.`;
    also.replaceChildren(near.length ? "The closest names: " : "It may belong to an app you installed, or go by another name.");
    near.forEach((a, i) => { const link = document.createElement("a"); link.href = a.href; link.textContent = nameOf(a); also.append(i ? ", " : "", link); });
    if (near.length) also.append(".");
  } else if (q) {
    title.textContent = `${count(found + extra, "program matches", "programs match")} “${typed}”.`;
    also.textContent = (kind ? (marked ? `${marked} marked in yellow may use ${kind.dataset.p} without asking you. ${found > marked ? "The others match, but are not on that list. " : ""}` : `None of them is on the list of programs that may use ${kind.dataset.p} without asking you, so none is marked. `) : "")
      + `Return opens ${nameOf(first.a)}.` + (extra ? ` ${extra} of the matches ${extra === 1 ? "is an XPC service or extension" : "are XPC services and extensions"}, at the end of the page.` : "");
  } else if (kind) {
    title.textContent = `${marked} of ${programs.length} background programs may use ${kind.dataset.p} without asking you.`;
    also.textContent = "They are marked in yellow. Apple's signature on them already says yes, so macOS does not ask. That is permission, not proof that they use it. Pick another kind below, or search." + (picked && extra ? ` ${count(extra, "XPC service or extension", "XPC services and extensions")} too, at the end of the page.` : "");
  } else { title.textContent = title.dataset.plain; also.textContent = "Pick a kind to mark who may use it, or search."; }
  document.title = picked && kind && !q ? title.textContent : plainTitle;
  if (extra && q) helpers.open = true;
  const url = new URL(location);
  q ? url.searchParams.set("q", typed) : url.searchParams.delete("q");
  picked ? url.searchParams.set("access", picked) : url.searchParams.delete("access");
  history.replaceState(null, "", url);
  const open = names.filter((a) => helpers.open || !a.closest("details"));
  stop(names, open.find((a) => a.matches(".hit")) || open.find((a) => a.matches(".match")) || names[0]);
  return first && first.a;
}

/** Of a set of links, only one is reached with Tab. Arrow keys move among the rest. */
function stop(links, a) { for (const l of links) l.tabIndex = l === a ? 0 : -1; }

for (const k of kinds) k.addEventListener("click", (e) => {
  if (e.metaKey || e.ctrlKey || e.shiftKey) return;
  e.preventDefault();
  picked = k.classList.contains("on") ? NONE : k.dataset.k;
  show();
  stop(kinds, k);
});
search.addEventListener("input", show);
search.addEventListener("keydown", (e) => {
  if (e.key === "Enter") { const a = show(); if (a && search.value.trim()) location = a.href; }
  if (e.key === "Escape") { search.value = ""; show(); }
  if (e.key === "ArrowDown") { e.preventDefault(); names.find((a) => a.tabIndex === 0).focus(); }
});
document.addEventListener("keydown", (e) => {
  if (e.key === "/" && document.activeElement !== search && !e.metaKey && !e.ctrlKey) { e.preventDefault(); search.focus(); }
  if (e.key === "Escape" && document.activeElement !== search && picked) { picked = null; show(); }
});
all.hidden = false;
all.addEventListener("click", () => all.setAttribute("aria-expanded", $(".pick").classList.toggle("open")));

// The kinds are one tab stop, so that Tab goes from the chosen kind straight to the first marked name.
$(".kinds").addEventListener("keydown", (e) => {
  const i = kinds.indexOf(document.activeElement), to = { ArrowRight: kinds[i + 1], ArrowLeft: kinds[i - 1], Home: kinds[0], End: kinds.at(-1), ArrowDown: names.find((a) => a.tabIndex === 0) }[e.key];
  if (i < 0 || !to) return;
  e.preventDefault();
  if (kinds.includes(to)) stop(kinds, to);
  to.focus();
});

// The directory is one tab stop too. With something marked, arrows step through the marked names.
$("main").addEventListener("keydown", (e) => {
  const from = document.activeElement;
  if (!names.includes(from)) return;
  const pool = names.filter((a) => (helpers.open || !a.closest("details")) && (!document.body.classList.contains("filtering") || a.matches(".hit, .match") || a === from));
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
  stop(names, to); to.focus();
});

function read(a) {
  reader.classList.toggle("show", !!a);
  if (!a) return;
  reader.querySelector("b").textContent = nameOf(a);
  reader.querySelector("i").textContent = a.dataset.d || "No sourced description yet.";
  reader.querySelector("span").textContent = may(a).length ? "May use without asking: " + may(a).map(titleOf).join(", ") : "";
}
$("main").addEventListener("pointerover", (e) => read(e.target.closest(".names a")));
$("main").addEventListener("focusin", (e) => read(e.target.closest(".names a")));
$("main").addEventListener("focusout", () => read(null));

const start = new URLSearchParams(location.search);
search.value = start.get("q") || "";
const wanted = start.get("access");
picked = wanted === NONE || kinds.some((k) => k.dataset.k === wanted) ? wanted : null;
stop(kinds, kinds.find((k) => k.dataset.k === (picked ?? FIRST)) || kinds[0]);
show();
const strip = $(".kinds"), on = $(".kinds .on"); // on a narrow screen the kinds scroll sideways: start at the marked one
if (on) strip.scrollLeft = on.getBoundingClientRect().left - strip.getBoundingClientRect().left - 60;
