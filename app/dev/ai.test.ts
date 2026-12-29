// The conversation with the AI, against a stand-in for its server. No key and no network are used.
import { afterAll, expect, test } from "bun:test";

class El { children: any[] = []; classList = { add() {} }; className = ""; append(...c: any[]) { this.children.push(...c); } replaceChildren(...c: any[]) { this.children = c; } remove() {} scrollIntoView() {} addEventListener() {} setAttribute() {} }
Object.assign(globalThis, { document: { createElement: () => new El(), createElementNS: () => new El(), createTextNode: (t: string) => t, addEventListener() {} }, window: globalThis });
const { mock } = await import("bun:test");
mock.module("../src/tex.ts", () => ({ markdown: (s: string) => s, tex: (s: string) => s }));
const { Assistant, defaults } = await import("../src/ai.ts");

const bodies: any[] = [];
const block = (i: number, b: object, d: object) => [{ type: "content_block_start", index: i, content_block: b }, { type: "content_block_delta", index: i, delta: d }, { type: "content_block_stop", index: i }];
const answers = [
  { stop: "tool_use", blocks: [["write_cell", { source: "1 + 1 = 3" }], ["write_cell", { source: "1 + 1" }], ["run_cell", { wrong: 1 }]] },
  { stop: "end_turn", text: "It is 2." },
  { stop: "refusal" },
  { stop: "end_turn", text: "Again." },
];
const server = Bun.serve({ port: 0, hostname: "127.0.0.1", async fetch(req) {
  bodies.push(await req.json());
  const a = answers[bodies.length - 1]!;
  const events: any[] = [{ type: "message_start", message: { id: "m", type: "message", role: "assistant", model: "x", content: [], stop_reason: null, stop_sequence: null, usage: { input_tokens: 1, output_tokens: 1 } } }];
  a.blocks?.forEach(([name, input], i) => events.push(...block(i, { type: "tool_use", id: `t${i}`, name, input: {} }, { type: "input_json_delta", partial_json: JSON.stringify(input) })));
  if (a.text) events.push(...block(0, { type: "text", text: "" }, { type: "text_delta", text: a.text }));
  events.push({ type: "message_delta", delta: { stop_reason: a.stop, stop_sequence: null }, usage: { output_tokens: 5 } }, { type: "message_stop" });
  return new Response(events.map((e) => `event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`).join(""), { headers: { "content-type": "text/event-stream" } });
} });
afterAll(() => { server.stop(true); });

test("tools run in Lean first, and a wrong cell does not reach the page", async () => {
  const added: string[] = [], ran: any[] = [];
  const schema = { type: "object", properties: { source: { type: "string" } }, required: ["source"] };
  const kernel: any = {
    agent: async () => ({ system: "S", tools: ["run_cell", "write_cell"].map((name) => ({ name, description: "", input_schema: schema })) }),
    tool: async (_: string[], name: string, input: any) => { ran.push([name, input]); return input.source.includes("3") ? { text: "false", isError: true } : { text: "2", isError: false }; },
    interrupt: async () => null,
  };
  const a = new Assistant(kernel, { read: () => "In[1]: x", cells: () => [], add: (s) => added.push(s) }, new El() as any);
  const settings = { ...defaults, key: "test", url: `http://127.0.0.1:${server.port}` };
  await a.ask("What is 1 + 1?", settings);

  expect(added).toEqual(["1 + 1"]);
  expect(ran.length).toBe(2);
  expect(bodies.length).toBe(2);
  const results = bodies[1].messages.at(-1).content;
  expect(results.map((r: any) => !!r.is_error)).toEqual([true, false, true]);
  expect(bodies[0].messages[0].content).toContain("In[1]: x");
  // the request a current model accepts
  expect(bodies[0].model).toBe("claude-opus-5-6");
  for (const k of ["thinking", "temperature", "tool_choice"]) expect(bodies[0]).not.toHaveProperty(k);

  // a refusal is taken back whole, and the next question still makes a valid conversation
  await a.ask("no", settings);
  await a.ask("again", settings);
  const last = bodies[3].messages;
  expect(last.map((m: any) => m.role)).toEqual(["user", "assistant", "user", "assistant", "user"]);
  expect(last.slice(0, 3)).toEqual(bodies[1].messages);
  expect(a.busy).toBe(false);
});
