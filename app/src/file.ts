/** A notebook file is Markdown. The cells that Lean reads are fenced as `hyper`; the rest is prose. */
export interface CellText { kind: "math" | "text"; source: string }

export function toFile(cells: CellText[]): string {
  return cells.map((c) => {
    if (c.kind === "text") return c.source.trim();
    // a fence longer than any in the cell
    const n = Math.max(3, ...[...c.source.matchAll(/`+/g)].map((m) => m[0].length + 1));
    return `${"`".repeat(n)}hyper\n${c.source}\n${"`".repeat(n)}`;
  }).filter(Boolean).join("\n\n") + "\n";
}

export function fromFile(text: string): CellText[] {
  const out: CellText[] = [];
  let prose: string[] = [];
  const flush = () => { const s = prose.join("\n").trim(); if (s) out.push({ kind: "text", source: s }); prose = []; };
  const lines = text.replace(/\r\n/g, "\n").split("\n");
  for (let i = 0; i < lines.length; i++) {
    const open = /^(`{3,})hyper\s*$/.exec(lines[i]!);
    if (!open) { prose.push(lines[i]!); continue; }
    const end = lines.indexOf(open[1]!, i + 1);
    if (end < 0) { prose.push(lines[i]!); continue; }
    flush();
    out.push({ kind: "math", source: lines.slice(i + 1, end).join("\n") });
    i = end;
  }
  flush();
  return out;
}

/** Puts `next` in the place of the `diagram` or `graph` command of a cell: the only one, or the one
 * with the same name. */
export function replaceCommand(cell: string, next: string, kind: "diagram" | "graph"): string {
  const key = (s: string) => kind === "graph" ? /^graph\s+(\S+)/.exec(s)?.[1] : /^diagram\??\s*("(?:[^"\\]|\\.)*")/.exec(s)?.[1];
  const lines = cell.split("\n");
  const blocks: [number, number][] = [];
  for (let i = 0; i < lines.length; i++) {
    if (key(lines[i]!) === undefined) continue;
    let j = i + 1;
    while (j < lines.length && /^\s+\S/.test(lines[j]!)) j++;
    blocks.push([i, j]); i = j - 1;
  }
  const b = blocks.length === 1 ? blocks[0] : blocks.find(([i]) => key(lines[i]!) === key(next));
  if (!b) return cell.trimEnd() + "\n" + next;
  return [...lines.slice(0, b[0]), next, ...lines.slice(b[1])].join("\n");
}
