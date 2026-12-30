import "katex/dist/katex.min.css";
import "@fontsource/juliamono/400.css";
import "./style.css";
import { EditorView } from "@codemirror/view";
import { Kernel, inApp } from "./kernel.ts";
import { Notebook } from "./notebook.ts";
import { Assistant, load, store } from "./ai.ts";
import { fromFile, toFile } from "./file.ts";
import { h } from "./dom.ts";
import { examples } from "./examples.ts";
import { lastClosed, windows } from "./windows.ts";

const saved = localStorage.getItem("dark");
document.documentElement.classList.toggle("dark", saved ? saved === "1" : matchMedia("(prefers-color-scheme: dark)").matches);

const kernel = new Kernel();
const book = new Notebook(kernel);
const status = h("span", { class: "status", role: "status" }, "loading Mathlib");
const log = h("div", { class: "log" });
const ai = new Assistant(kernel, {
  read: () => book.read(), cells: () => book.upTo(),
  add: (source) => { const c = book.insert({ kind: "math", source }, book.current ? book.cells.indexOf(book.current) + 1 : book.cells.length); void book.run(c); },
}, log);

let settings = await load();
const invoke = async <T>(cmd: string, args?: Record<string, unknown>) => (await import("@tauri-apps/api/core")).invoke<T>(cmd, args);

// on a computer, a new notebook gets a window
const many = await windows(() => toFile(book.texts()));
const key = many?.key ?? "notebook";

const undo = h("button", { hidden: true, title: "Bring back the notebook that was here, or in the window closed last", onclick: () => {
  if (before !== undefined) { book.load(fromFile(before)); before = undefined; offer(); } else void many?.reopen().then(offer);
} }, "Last notebook");
let before: string | undefined;
const offer = () => { undo.hidden = before === undefined && !(many && lastClosed(localStorage) !== null); };
// another window closed, or brought its notebook back
addEventListener("storage", offer);
/** Shows another notebook. The one that was here can be brought back. */
const open = (text: string) => {
  const had = book.texts().some((c) => c.source.trim());
  before = had ? toFile(book.texts()) : undefined;
  offer();
  book.load(fromFile(text));
};
const button = (label: string, title: string, onclick: () => void) => h("button", { title, onclick }, label);
const stop = h("button", { title: "Stop what is running", hidden: true, onclick: () => void kernel.interrupt() }, "Stop");

const menu = h("select", { "aria-label": "Examples", onchange: () => {
  const e = examples[Number(menu.value)];
  menu.value = "";
  if (e) open(e.text);
} }, h("option", { value: "" }, "Examples"), ...examples.map((e, i) => h("option", { value: i }, e.name)));

async function openFile() {
  if (inApp) { const t = await invoke<string | null>("notebook_open"); if (t !== null) open(t); return; }
  const pick = h("input", { type: "file", accept: ".md,text/markdown", onchange: async () => { const f = pick.files?.[0]; if (f) open(await f.text()); } });
  pick.click();
}
async function saveFile() {
  const text = toFile(book.texts());
  if (inApp) { await invoke("notebook_save", { text }); return; }
  const a = h("a", { href: URL.createObjectURL(new Blob([text], { type: "text/markdown" })), download: "notebook.md" });
  a.click(); URL.revokeObjectURL(a.href);
}

// the AI
const box = h("textarea", { rows: 2, placeholder: "Ask about this notebook", "aria-label": "question" });
const send = h("button", {}, "Ask");
const form = h("form", { class: "settings", hidden: true });
const panel = h("aside", { class: "ai", hidden: true, "aria-label": "AI" },
  h("header", {}, h("b", {}, "AI"), h("span", { class: "grow" }), button("New", "Start a new conversation", () => { if (!ai.busy) ai.reset(); }), button("Settings", "The key and the model", () => { form.hidden = !form.hidden; }),
    button("Close", "Close", () => { panel.hidden = true; })),
  form, log, h("div", { class: "ask" }, box, send));
const field = (name: string, input: HTMLElement, note = "") => h("label", {}, name, input, note && h("small", {}, note));
{
  const key = h("input", { type: "password", autocomplete: "off", value: settings.key });
  const model = h("input", { value: settings.model, spellcheck: "false" });
  const effort = h("select", {}, ...["low", "medium", "high", "xhigh", "max"].map((x) => h("option", { selected: x === settings.effort }, x)));
  const url = h("input", { value: settings.url, placeholder: "https://api.anthropic.com", spellcheck: "false" });
  form.append(
    field("API key", key, inApp ? "From platform.claude.com. It is kept in a file on this device that only you can read, and sent to nobody but the address below." : "From platform.claude.com. It is forgotten when this tab closes."),
    field("Model", model), field("Effort", effort), field("Address", url, "Only for a gateway of your own that speaks the Claude API."),
    h("button", { type: "submit" }, "Save"));
  form.addEventListener("submit", async (e) => {
    e.preventDefault();
    settings = { key: key.value.trim(), model: model.value.trim() || "claude-opus-5-6", effort: effort.value as typeof settings.effort, url: url.value.trim() };
    await store(settings); form.hidden = true;
  });
}
async function ask(q: string) {
  panel.hidden = false;
  if (!settings.key) { form.hidden = false; box.value = q; form.querySelector("input")?.focus(); return; }
  if (ai.busy) { box.value = q; return; }
  box.value = ""; send.textContent = "Stop";
  await ai.ask(q, settings);
  send.textContent = "Ask";
}
send.addEventListener("click", () => { if (ai.busy) ai.stop(); else if (box.value.trim()) void ask(box.value.trim()); });
box.addEventListener("keydown", (e) => { if (e.key === "Enter" && !e.shiftKey && !e.isComposing) { e.preventDefault(); if (!ai.busy && box.value.trim()) void ask(box.value.trim()); } });

const dark = button("Dark", "Light or dark", () => {
  const d = document.documentElement.classList.toggle("dark");
  localStorage.setItem("dark", d ? "1" : "0"); dark.textContent = d ? "Light" : "Dark";
});
dark.textContent = document.documentElement.classList.contains("dark") ? "Light" : "Dark";

const fresh = () => { if (many) void many.open("").catch((e) => { status.textContent = `No new window: ${e}`; }); else open(""); };
if (many) document.addEventListener("keydown", (e) => {
  const mac = navigator.platform.startsWith("Mac");
  if ((mac ? e.metaKey && !e.ctrlKey : e.ctrlKey && !e.metaKey) && !e.shiftKey && !e.altKey && e.key.toLowerCase() === "n") { e.preventDefault(); if (!e.repeat) fresh(); }
}, true);

// on a phone, all but the most needed is behind one button
const more = h("div", { class: "more", id: "more" },
  button("New", many ? "An empty notebook in a new window" : "An empty notebook", fresh),
  button("Open", "Open a notebook", () => void openFile()), button("Save", "Save the notebook as Markdown", () => void saveFile()), menu, undo,
  h("span", { class: "late" }, dark, button("AI", "Ask the AI", () => { panel.hidden = !panel.hidden; if (!panel.hidden) box.focus(); })));
const burger = h("button", { class: "burger", "aria-label": "Menu", "aria-controls": "more", "aria-expanded": "false", onclick: () => unfold(!more.classList.contains("open")) }, h("i"), h("i"), h("i"));
const unfold = (yes: boolean) => { more.classList.toggle("open", yes); burger.setAttribute("aria-expanded", String(yes)); };
more.addEventListener("click", (e) => { if ((e.target as Element).closest("button")) unfold(false); });
menu.addEventListener("change", () => unfold(false));
document.addEventListener("pointerdown", (e) => { if (!(e.target as Element).closest(".more, .burger")) unfold(false); });
document.addEventListener("keydown", (e) => { if (e.key === "Escape" && more.classList.contains("open")) { unfold(false); burger.focus(); } });

document.body.append(
  h("nav", {}, h("b", { class: "name" }, "Hypermathica"), more,
    h("button", { class: "run", title: "Run every cell", onclick: () => void book.runAll() }, "Run all"), stop, h("span", { class: "grow" }), status, burger),
  h("div", { class: "desk" }, book.root, panel));

// the keyboard of a phone covers the page: use what is left, so that the bar stays in sight
const seen = window.visualViewport;
if (seen && matchMedia("(hover: none)").matches) {
  const ruler = h("div", { style: "position: fixed; top: 0; height: 100vh; visibility: hidden" });
  document.body.append(ruler);
  const fit = () => {
    const full = ruler.offsetHeight, page = document.documentElement.style;
    // less than this is the space of the clock and the home bar, which iOS leaves out while no keyboard is there
    if (full - seen.height < 150) page.removeProperty("--screen");
    else page.setProperty("--screen", `${seen.height}px`);
    scrollTo(0, 0);
    const v = book.current?.view;
    if (v?.hasFocus) v.dispatch({ effects: EditorView.scrollIntoView(v.state.selection.main.head, { y: "nearest", yMargin: 30 }) });
  };
  seen.addEventListener("resize", fit);
  seen.addEventListener("scroll", () => { if (scrollY) scrollTo(0, 0); });
}

let later: ReturnType<typeof setTimeout> | undefined;
book.onChange = () => { clearTimeout(later); later = setTimeout(() => localStorage.setItem(key, toFile(book.texts())), 400); };
book.onAsk = (q) => void ask(q);
let up = false;
book.onBusy = (busy) => { stop.hidden = !busy; if (up) status.textContent = busy ? "running" : ""; };
kernel.onProgress = (what) => { status.textContent = what; };
kernel.onStop = (why) => { status.textContent = `The kernel stopped: ${why}`; };
void kernel.ready.then(() => { up = true; status.textContent = stop.hidden ? "" : "running"; status.title = `Mathlib was loaded in ${kernel.startup}`; });

open(localStorage.getItem(key) ?? examples[0]!.text);
