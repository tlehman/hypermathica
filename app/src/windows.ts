import { inApp } from "./kernel.ts";

/** On a computer every notebook has a window. The pages share one storage: each keeps its notebook
 * there under a key of its own, so that all of them are back at the next start. */

type Store = Pick<Storage, "getItem" | "setItem" | "removeItem" | "key" | "length">;
const first = "notebook", prefix = "notebook:", closed = "closed";
export const keyOf = (label: string) => label === "main" ? first : prefix + label;

/** The windows, besides the first, that were open when the app ended. If the first was not, one of
 * them takes its place. */
export function restore(s: Store): string[] {
  const labels = Array.from({ length: s.length }, (_, i) => s.key(i)!).filter((k) => k.startsWith(prefix)).map((k) => k.slice(prefix.length)).sort();
  if (s.getItem(first) === null && labels.length) {
    const k = keyOf(labels.shift()!);
    s.setItem(first, s.getItem(k)!); s.removeItem(k);
  }
  return labels;
}

/** A window closes. The last one is kept for the next start; of the others, the latest that had
 * anything in it can be brought back. */
export function close(s: Store, label: string, text: string, others: number) {
  if (!others) { s.setItem(keyOf(label), text); return; }
  s.removeItem(keyOf(label));
  if (text.trim()) s.setItem(closed, text);
}

export const lastClosed = (s: Store) => s.getItem(closed);

export interface Windows { key: string; open(text: string): Promise<void>; reopen(): Promise<void> }

/** `undefined` where there is only one window. `text` is the notebook of this one, as it is now. */
export async function windows(text: () => string): Promise<Windows | undefined> {
  if (!inApp) return;
  const { invoke } = await import("@tauri-apps/api/core");
  if (!await invoke<boolean>("many_windows")) return;
  const { getCurrentWindow, getAllWindows } = await import("@tauri-apps/api/window");
  const me = getCurrentWindow();
  // not when only the page was loaded again
  if (me.label === "main" && (await getAllWindows()).length === 1)
    for (const [i, label] of restore(localStorage).entries()) await invoke("window_new", { label, step: i + 1 });
  await me.onCloseRequested(async () => { close(localStorage, me.label, text(), (await getAllWindows()).length - 1); });
  const open = async (t: string) => {
    const label = `book-${Date.now()}`;
    localStorage.setItem(keyOf(label), t);
    try { await invoke("window_new", { label, step: 1 }); } catch (e) { localStorage.removeItem(keyOf(label)); throw e; }
  };
  return {
    key: keyOf(me.label), open,
    reopen: async () => { const t = lastClosed(localStorage); if (t !== null) { await open(t); localStorage.removeItem(closed); } },
  };
}
