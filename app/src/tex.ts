import katex from "katex";
import { marked } from "marked";
import DOMPurify from "dompurify";
import { h } from "./dom.ts";

/** Typeset, or the text itself when KaTeX does not know it. KaTeX runs without `trust`. */
export function tex(source: string, display = true): HTMLElement {
  const e = h("span", { class: "tex" });
  try { katex.render(source, e, { displayMode: display, throwOnError: true, strict: false }); }
  catch { e.textContent = source; e.className = "code"; }
  return e;
}

/** Markdown with $...$ and $$...$$. It may come from the AI or from a file of someone else, so it is
 * sanitized, and has no images or styles that could call out. */
export function markdown(source: string): HTMLElement {
  const math: [string, boolean][] = [];
  const keep = (t: string, d: boolean) => { math.push([t, d]); return `\uE000${math.length - 1}\uE001`; };
  // code first, so that a dollar in it stays one
  const parts = source.split(/(```[\s\S]*?```|`[^`\n]*`)/);
  const text = parts.map((p, i) => i % 2 ? p : p
    .replace(/\$\$([\s\S]+?)\$\$/g, (_, t) => keep(t, true))
    .replace(/\$([^\s$](?:[^$\n]*[^\s$])?)\$/g, (_, t) => keep(t, false))).join("");
  const e = h("div", { class: "markdown" });
  e.innerHTML = DOMPurify.sanitize(marked.parse(text, { async: false }) as string, { FORBID_TAGS: ["img", "style", "form", "input", "iframe", "video", "audio"], FORBID_ATTR: ["style"] });
  const walk = document.createTreeWalker(e, NodeFilter.SHOW_TEXT);
  const found: Text[] = [];
  while (walk.nextNode()) if (/\uE000/.test(walk.currentNode.nodeValue!)) found.push(walk.currentNode as Text);
  for (const n of found) {
    n.replaceWith(...n.nodeValue!.split(/\uE000(\d+)\uE001/).map((p, i) => i % 2 ? tex(...math[Number(p)]!) : p));
  }
  for (const a of e.querySelectorAll("a")) { a.target = "_blank"; a.rel = "noreferrer"; }
  return e;
}
