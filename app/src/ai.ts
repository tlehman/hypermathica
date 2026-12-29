import Anthropic from "@anthropic-ai/sdk";
import type { Kernel } from "./kernel.ts";
import { inApp } from "./kernel.ts";
import { h } from "./dom.ts";
import { markdown } from "./tex.ts";

/** What the AI needs of the notebook. */
export interface Desk {
  /** the cells with what they showed, as text */
  read(): string;
  /** the Lean cells up to the one in use */
  cells(): string[];
  /** adds a cell under the one in use, and runs it */
  add(source: string): void;
}
export interface Settings { key: string; model: string; effort: "low" | "medium" | "high" | "xhigh" | "max"; url: string }
export const defaults: Settings = { key: "", model: "claude-opus-5-6", effort: "medium", url: "" };

/** In the app, settings are a file only the user can read; in a browser, they last as long as the tab. */
export async function load(): Promise<Settings> {
  let text: string | null = null;
  if (inApp) { const { invoke } = await import("@tauri-apps/api/core"); text = await invoke<string | null>("settings_load"); }
  else text = sessionStorage.getItem("ai");
  try { return { ...defaults, ...(text ? JSON.parse(text) : {}) }; } catch { return defaults; }
}
export async function store(s: Settings) {
  const text = JSON.stringify(s);
  if (inApp) { const { invoke } = await import("@tauri-apps/api/core"); await invoke("settings_save", { text }); }
  else sessionStorage.setItem("ai", text);
}

type Msg = Anthropic.Beta.BetaMessageParam;

/** A conversation about the notebook. What the AI is told and what it can do comes from the kernel
 * (`Hypermathica/AI.lean`); this only carries messages, and shows them. */
export class Assistant {
  private messages: Msg[] = [];
  private spec?: { system: string; tools: any[] };
  private stream?: { abort(): void };
  private stopped = false;
  private seen = "";
  busy = false;
  private kernel: Kernel; private desk: Desk; private log: HTMLElement;
  constructor(kernel: Kernel, desk: Desk, log: HTMLElement) { this.kernel = kernel; this.desk = desk; this.log = log; }

  private say(cls: string, ...c: (Node | string)[]) {
    const e = h("div", { class: `turn ${cls}` }, ...c);
    this.log.append(e); e.scrollIntoView({ block: "end" });
    return e;
  }
  reset() { this.messages = []; this.seen = ""; this.log.replaceChildren(); }
  stop() { this.stopped = true; this.stream?.abort(); void this.kernel.interrupt(); }

  async ask(question: string, settings: Settings) {
    if (this.busy) return;
    this.busy = true; this.stopped = false;
    this.say("you", question);
    const before = this.messages.length;
    try { await this.turn(question, settings); }
    catch (e) {
      // a turn that broke off is taken back as a whole, so that the conversation stays a valid one
      this.messages.length = before; this.seen = "";
      this.say("error", this.stopped ? "Stopped." : explain(e));
    } finally { this.busy = false; this.stream = undefined; }
  }

  private async turn(question: string, settings: Settings) {
    this.spec ??= await this.kernel.agent();
    const own = !settings.url;
    const client = new Anthropic({ apiKey: settings.key, baseURL: settings.url || undefined, dangerouslyAllowBrowser: true });
    // the conversation only grows: the notebook is sent again, at the end, when it has changed
    const now = this.desk.read();
    const notebook = now === this.seen ? "" : `<notebook>\n${now}\n</notebook>\n\n`;
    this.seen = now;
    this.messages.push({ role: "user", content: notebook + question });
    const tools = this.spec.tools.map((t) => (own ? { ...t, eager_input_streaming: true } : t));
    let broken = 0;
    for (;;) {
      const out = this.say("ai", h("span", { class: "hint" }, "thinking"));
      const stream = client.beta.messages.stream({
        model: settings.model, max_tokens: 64000, output_config: { effort: settings.effort },
        cache_control: { type: "ephemeral" }, system: this.spec.system, tools, messages: this.messages,
        // if a safety filter declines, another model answers in the same call
        ...(own ? { betas: ["server-side-fallback-2026-07-01"], fallbacks: "default" as const } : {}),
      });
      this.stream = stream;
      let text = "", drawn = 0;
      stream.on("text", (d) => {
        text += d;
        if (performance.now() - drawn > 120) { drawn = performance.now(); out.replaceChildren(markdown(text)); out.scrollIntoView({ block: "end" }); }
      });
      let m: Anthropic.Beta.BetaMessage;
      try { m = await stream.finalMessage(); broken = 0; }
      catch (e) {
        if (this.stopped || e instanceof Anthropic.APIError || broken++ >= 2) throw e;
        out.remove(); continue;
      }
      if (text) out.replaceChildren(markdown(text)); else out.remove();
      if (m.stop_reason === "refusal") throw new Error("The model declined to answer this.");
      if (m.stop_reason === "max_tokens") throw new Error("The answer was too long and was cut off.");
      this.messages.push({ role: "assistant", content: m.content });
      if (m.stop_reason === "pause_turn") continue;
      if (m.stop_reason !== "tool_use") return;
      const results: Anthropic.Beta.BetaToolResultBlockParam[] = [];
      for (const b of m.content) if (b.type === "tool_use") results.push(await this.use(b));
      if (this.stopped) throw new Error("stopped");
      this.messages.push({ role: "user", content: results });
    }
  }

  private async use(b: Anthropic.Beta.BetaToolUseBlock): Promise<Anthropic.Beta.BetaToolResultBlockParam> {
    const result = (content: string, is_error = false) => ({ type: "tool_result" as const, tool_use_id: b.id, content, is_error });
    const tool = this.spec!.tools.find((t) => t.name === b.name);
    const input = b.input as Record<string, unknown>;
    // the input was streamed unchecked
    const missing = !tool || typeof input !== "object" || input === null || tool.input_schema.required.some((k: string) => typeof input[k] !== "string");
    if (missing) return result(JSON.stringify({ INVALID_JSON: JSON.stringify(b.input) }), true);
    const words: Record<string, string> = { run_cell: "ran", write_cell: "wrote", search_library: "searched", describe: "looked up" };
    const box = h("details", { class: "tool" }, h("summary", {}, `${words[b.name] ?? b.name} `, h("code", {}, Object.values(input).join(" ").split("\n")[0]!.slice(0, 80))));
    this.say("used", box);
    try {
      const r = await this.kernel.tool(this.desk.cells(), b.name, input);
      box.append(h("pre", {}, Object.values(input).join("\n")), h("pre", { class: r.isError ? "error" : "" }, r.text));
      box.classList.add(r.isError ? "bad" : "good");
      if (b.name !== "write_cell") return result(r.text, r.isError);
      // Lean has the last word: a cell with an error does not reach the page
      if (r.isError) return result(`Not added, because it has an error:\n${r.text}`, true);
      this.desk.add(String(input.source));
      return result(`Added.\n${r.text}`);
    } catch (e) { return result(String(e), true); }
  }
}

function explain(e: unknown): string {
  if (e instanceof Anthropic.AuthenticationError) return "The API key was not accepted. Check it in the settings.";
  if (e instanceof Anthropic.PermissionDeniedError) return "This key may not use this model.";
  if (e instanceof Anthropic.NotFoundError) return "There is no such model. Check its name in the settings.";
  if (e instanceof Anthropic.RateLimitError) return "Too many requests for now. Try again in a moment.";
  if (e instanceof Anthropic.APIConnectionError) return "The AI cannot be reached. Everything else works without it.";
  if (e instanceof Anthropic.APIError) return `The AI answered with an error: ${e.message}`;
  return e instanceof Error ? e.message : String(e);
}
