// The kernel as a child process, a line at a time.
const program = process.env.HYPERKERNEL ?? new URL("../../kernel/.lake/build/bin/hyperkernel", import.meta.url).pathname;

export class Kernel {
  private child: Bun.Subprocess<"pipe", "pipe", "inherit">;
  readonly closed: Promise<void>;
  constructor(on: (line: string) => void) {
    const child = Bun.spawn([program], { stdin: "pipe", stdout: "pipe", stderr: "inherit" });
    this.child = child;
    void child.exited.then((code) => { if (code) console.error(`the kernel ended with ${code}`); });
    this.closed = (async () => {
      let rest = "";
      const text = new TextDecoder();
      for await (const chunk of child.stdout) {
        const lines = (rest + text.decode(chunk, { stream: true })).split("\n");
        rest = lines.pop()!;
        lines.forEach(on);
      }
    })();
  }
  send(line: string) { this.child.stdin.write(line + "\n"); this.child.stdin.flush(); }
  stop() { this.child.kill(); }
}
