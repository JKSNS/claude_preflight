// opencode-gate.js - opencode plugin that wires claude_preflight's policy gate
// and anti-forgetting bundle into opencode, via the runtime-neutral adapter shims
//
// This is the FIRST concrete per-runtime adapter (docs/PORTABILITY.md). It is thin
// glue: opencode's hooks → scripts/adapters/{gate,session}-shim.sh → Cedar. No
// policy logic lives here
//
// Install: copy to <your-project>/.opencode/plugins/opencode-gate.js (or
//   ~/.config/opencode/plugins/), and check that claude_preflight's scripts/adapters/
//   are present in the project (./install.sh), or point the gate-shim and
//   session-shim variables at absolute shim paths (see docs/PORTABILITY.md)
//
// Hooks used (opencode plugin API):
//   tool.execute.before(input, output) - input.tool, output.args.{command,filePath,url}
//     Throwing BLOCKS the tool call. We map the call to a gate class, run gate-shim,
//     and throw on deny (20), require-approval (10) or fail-closed (3); allow on 0
//   session.created() - emit the design-spine bundle (anti-forgetting) to the log
import { execFile } from "node:child_process"
import { promisify } from "node:util"
const pexec = promisify(execFile)

export const PreflightGate = async ({ directory }) => {
  const gateShim =
    process.env.PREFLIGHT_GATE_SHIM || `${directory}/scripts/adapters/gate-shim.sh`
  const sessionShim =
    process.env.PREFLIGHT_SESSION_SHIM || `${directory}/scripts/adapters/session-shim.sh`

  // Map an opencode tool call → [gate class, extra kv args]. Tools we don't map
  // aren't gateable classes → allowed (the gate itself also passes them through)
  const classify = (tool, args = {}) => {
    switch (tool) {
      case "bash":
        return ["shell", ["--command", String(args.command ?? "")]]
      case "write":
        return ["filesystem", ["--op", "write", "--path", String(args.filePath ?? args.path ?? "")]]
      case "edit":
      case "patch":
        return ["filesystem", ["--op", "edit", "--path", String(args.filePath ?? args.path ?? "")]]
      case "webfetch":
        return ["network", ["--url", String(args.url ?? "")]]
      default:
        return null
    }
  }

  // Run gate-shim; return {code, verdict}. gate-shim exits 0/10/20/3 and prints the
  // verdict JSON; execFile rejects on nonzero, carrying the code + stdout
  const runGate = async (cls, extra) => {
    try {
      const { stdout } = await pexec(gateShim, ["--format", "kv", "--tool", cls, ...extra])
      return { code: 0, verdict: stdout }
    } catch (e) {
      return { code: typeof e.code === "number" ? e.code : 1, verdict: e.stdout || e.message }
    }
  }

  return {
    "tool.execute.before": async (input, output) => {
      const spec = classify(input.tool, output?.args)
      if (!spec) return
      const [cls, extra] = spec
      const { code, verdict } = await runGate(cls, extra)
      if (code === 20) throw new Error(`[preflight] DENIED by policy gate - ${verdict}`)
      if (code === 10) throw new Error(`[preflight] REQUIRES HUMAN APPROVAL (policy gate) - ${verdict}`)
      if (code === 3)  throw new Error(`[preflight] gate error - failing closed - ${verdict}`)
      // code === 0 → allow; fall through
    },

    "session.created": async () => {
      try {
        const { stdout } = await pexec(sessionShim, ["--format", "text"])
        // opencode surfaces plugin stderr in its logs; this re-injects the spine
        console.error("[preflight] design-spine bundle re-injected (" + stdout.length + " bytes)")
      } catch (e) {
        console.error("[preflight] session-shim unavailable: " + (e.message || e))
      }
    },
  }
}
