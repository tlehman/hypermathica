// What the kernel sends, as `Hypermathica/View.lean` and `Hypermathica/Cell.lean` define it.
// Lean writes an inductive type as an object with one key, the constructor, and a constructor
// without arguments as a string.

export interface Trace { label: string; points: (number | null)[]; dots: boolean }
export interface Plot { traces: Trace[]; x: [number, number]; y: [number, number] | null; xlabel: string; ylabel: string }
export type Vec3 = [number, number, number];
export type Solid =
  | { surface: { x: [number, number]; y: [number, number]; nx: number; ny: number; z: (number | null)[] } }
  | { curve: { points: Vec3[] } }
  | { points: { points: Vec3[] } }
  | { mesh: { vertices: Vec3[]; faces: Vec3[] } };
export interface GraphPic { name: string; n: number; edges: [number, number][]; labels: string[]; positions: [number, number][]; colours: number[] }
export type Trust =
  | { proved: { statement: string; tex: string; by_: string; axioms: string[] } }
  | { computed: { how: string } }
  | { sampled: { how: string } }
  | "shown";
export interface DiagramItem {
  kind: "obj" | "hom" | "cell" | "comm"; state: string; why?: string | null; id?: string; name?: string; src?: string; tgt?: string;
  row?: number; col?: number; term?: string; tex?: string; bend?: number; swap?: boolean; dashed?: boolean;
}
export interface Diagram { title: string; items: DiagramItem[]; svg?: string; tikz?: string; status?: string; source?: string; notes?: string[] }
export type View =
  | { text: { s: string } } | { code: { s: string } } | { tex: { s: string } } | { markdown: { s: string } } | { svg: { s: string } }
  | { diagram: { spec: Diagram } }
  | { graph: { g: GraphPic } }
  | { plot: { p: Plot } }
  | { scene: { s: Solid[] } }
  | { table: { header: string[]; rows: View[][] } }
  | { column: { vs: View[] } }
  | { answer: { input: View; output: View; trust: Trust; details: [string, string][] } }
  | { ask: { question: string } };
export type Item =
  | { view: { view: View } }
  | { message: { severity: "error" | "warning" | "info"; text: string; line: number; col: number; endLine: number; endCol: number } };

export interface CellResult { items: Item[]; ms: number }
