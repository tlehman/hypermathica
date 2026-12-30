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

const undo = h("button", { hidden: true, title: "Bring back the notebook that was here", onclick: () => { if (before !== undefined) { book.load(fromFile(before)); undo.hidden = true; } } }, "Undo");
let before: string | undefined;
/** Shows another notebook. The one that was here can be brought back. */
const open = (text: string) => {
  const had = book.texts().some((c) => c.source.trim());
  before = had ? toFile(book.texts()) : undefined;
  undo.hidden = !had;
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

document.body.append(
  h("nav", {}, h("b", { class: "name" }, "Hypermathica"),
    button("New", "An empty notebook", () => open("")),
    button("Open", "Open a notebook", () => void openFile()), button("Save", "Save the notebook as Markdown", () => void saveFile()), menu, undo,
    button("Run all", "Run every cell", () => void book.runAll()), stop, h("span", { class: "grow" }), status, dark, button("AI", "Ask the AI", () => { panel.hidden = !panel.hidden; if (!panel.hidden) box.focus(); })),
  h("div", { class: "desk" }, book.root, panel));

// the keyboard of a phone covers the page: use what is left, so that the bar stays in sight
const seen = window.visualViewport;
if (seen && matchMedia("(hover: none)").matches) {
  const fit = () => {
    document.documentElement.style.setProperty("--screen", `${seen.height}px`);
    scrollTo(0, 0);
    const v = book.current?.view;
    if (v?.hasFocus) v.dispatch({ effects: EditorView.scrollIntoView(v.state.selection.main.head, { y: "nearest", yMargin: 30 }) });
  };
  seen.addEventListener("resize", fit);
  seen.addEventListener("scroll", () => { if (scrollY) scrollTo(0, 0); });
}

let later: ReturnType<typeof setTimeout> | undefined;
book.onChange = () => { clearTimeout(later); later = setTimeout(() => localStorage.setItem("notebook", toFile(book.texts())), 400); };
book.onAsk = (q) => void ask(q);
let up = false;
book.onBusy = (busy) => { stop.hidden = !busy; if (up) status.textContent = busy ? "running" : ""; };
kernel.onProgress = (what) => { status.textContent = what; };
kernel.onStop = (why) => { status.textContent = `The kernel stopped: ${why}`; };
void kernel.ready.then(() => { up = true; status.textContent = stop.hidden ? "" : "running"; status.title = `Mathlib was loaded in ${kernel.startup}`; });

open(localStorage.getItem("notebook") ?? examples[0]!.text);
