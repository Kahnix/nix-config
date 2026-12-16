#!/usr/bin/env node
/**
 * Zero-dependency MCP (Model Context Protocol) stdio server for pi-stage.
 * Reuses the exact QEMU/winvm, Hyprland, and macOS backends from pi-stage so
 * Antigravity (and any MCP client) gets the same headless computer-use tools as Pi.
 */
import { execFile } from "node:child_process";
import module from "node:module";
import readline from "node:readline";
import { promisify } from "node:util";
import type { BackendName, StageBackend } from "./types.ts";

// Allow Node 24's native TypeScript runner to resolve `.js` relative specifiers
// inside pi-stage's existing `.ts` backend modules without editing them.
if (typeof module.registerHooks === "function") {
  module.registerHooks({
    resolve(specifier, context, nextResolve) {
      try {
        return nextResolve(specifier, context);
      } catch (err) {
        if (specifier.startsWith(".") && specifier.endsWith(".js")) {
          return nextResolve(specifier.slice(0, -3) + ".ts", context);
        }
        throw err;
      }
    },
  });
}

const [{ HyprlandBackend }, { MacOsBackend }, { QemuBackend }] = await Promise.all([
  import("./backends/hyprland.ts"),
  import("./backends/macos.ts"),
  import("./backends/qemu.ts"),
]);

const execFileAsync = promisify(execFile);

const backends: Record<BackendName, StageBackend> = {
  qemu: new QemuBackend(),
  hyprland: new HyprlandBackend(),
  macos: new MacOsBackend(),
};

async function isBackendReachable(name: BackendName): Promise<boolean> {
  if (!(await backends[name].available())) return false;
  if (name === "qemu") {
    const targets = await backends.qemu.targets();
    return targets.some((t) => t.meta?.status !== "unreachable");
  }
  return true;
}

async function resolveBackend(requested?: BackendName): Promise<StageBackend> {
  if (requested) {
    const b = backends[requested];
    if (!b || !(await b.available())) {
      throw new Error(`Backend "${requested}" is not currently available on this host.`);
    }
    return b;
  }
  for (const name of ["qemu", "hyprland", "macos"] as const) {
    if (await isBackendReachable(name)) return backends[name];
  }
  throw new Error(
    "No pi-stage backend reachable (checked qemu/winvm, hyprland, macos). If using winvm, start it with `winvm up`.",
  );
}

const BACKEND_PROP = {
  type: "string",
  enum: ["qemu", "hyprland", "macos"],
  description: "Target backend: qemu (winvm headless VM), hyprland (Linux Wayland), or macos (nix-darwin)",
};

interface McpToolDef {
  name: string;
  description: string;
  inputSchema: Record<string, unknown>;
}

const TOOLS: McpToolDef[] = [
  {
    name: "stage_targets",
    description:
      "List available computer-use targets (running QEMU/winvm boxes, Hyprland outputs/windows, macOS windows).",
    inputSchema: {
      type: "object",
      properties: { backend: BACKEND_PROP },
    },
  },
  {
    name: "stage_screenshot",
    description:
      "Capture a PNG screenshot of a QEMU/winvm display, Hyprland headless output/window, or macOS background window without stealing focus.",
    inputSchema: {
      type: "object",
      properties: {
        backend: BACKEND_PROP,
        targetId: { type: "string", description: "Optional target id from stage_targets" },
      },
    },
  },
  {
    name: "stage_tree",
    description:
      "Inspect visible windows and UI controls (with bounding boxes) inside winvm (Windows UIAutomation) or the native desktop.",
    inputSchema: {
      type: "object",
      properties: {
        backend: BACKEND_PROP,
        targetId: { type: "string", description: "Optional target/app filter" },
        maxNodes: { type: "number", description: "Max UI nodes to return (default: 80)" },
      },
    },
  },
  {
    name: "stage_click",
    description: "Click at pixel coordinates (x, y) on the target screen.",
    inputSchema: {
      type: "object",
      required: ["x", "y"],
      properties: {
        backend: BACKEND_PROP,
        targetId: { type: "string" },
        x: { type: "number", description: "X coordinate in pixels" },
        y: { type: "number", description: "Y coordinate in pixels" },
        button: { type: "string", enum: ["left", "right", "middle"], description: "Mouse button (default: left)" },
        double: { type: "boolean", description: "Double-click if true" },
      },
    },
  },
  {
    name: "stage_type",
    description: "Type text into the focused control on the target backend.",
    inputSchema: {
      type: "object",
      required: ["text"],
      properties: {
        backend: BACKEND_PROP,
        targetId: { type: "string" },
        text: { type: "string", description: "Text to type" },
      },
    },
  },
  {
    name: "stage_key",
    description: 'Send a key or shortcut combo (e.g. "enter", "ctrl+c", "alt+f4", "cmd+l").',
    inputSchema: {
      type: "object",
      required: ["combo"],
      properties: {
        backend: BACKEND_PROP,
        targetId: { type: "string" },
        combo: { type: "string", description: 'Key combo like "enter", "ctrl+s", "alt+tab"' },
      },
    },
  },
  {
    name: "stage_scroll",
    description:
      "Scroll vertically at (x, y) on the target backend (negative deltaY scrolls up, positive scrolls down).",
    inputSchema: {
      type: "object",
      required: ["x", "y", "deltaY"],
      properties: {
        backend: BACKEND_PROP,
        targetId: { type: "string" },
        x: { type: "number" },
        y: { type: "number" },
        deltaY: { type: "number", description: "Scroll steps (negative = up, positive = down)" },
      },
    },
  },
  {
    name: "stage_launch",
    description:
      "Launch an app or dev command in the background on the target backend (winvm gui, Hyprland silent headless output, or macOS open -g -a).",
    inputSchema: {
      type: "object",
      required: ["command"],
      properties: {
        backend: BACKEND_PROP,
        command: { type: "string", description: "Command or macOS application name to launch" },
        cwd: { type: "string", description: "Working directory for qemu/winvm launch" },
      },
    },
  },
  {
    name: "stage_stop",
    description: "Stop the launched app or close the target window.",
    inputSchema: {
      type: "object",
      properties: {
        backend: BACKEND_PROP,
        targetId: { type: "string", description: "Window address (hyprland) or app name (macos)" },
      },
    },
  },
  {
    name: "stage_exec",
    description:
      "Run a PowerShell command inside the running Windows VM via `winvm ssh` to read files, check processes, inspect logs, or query guest state.",
    inputSchema: {
      type: "object",
      required: ["command"],
      properties: {
        command: { type: "string", description: "PowerShell command to execute inside winvm" },
        timeoutMs: { type: "number", description: "Timeout in milliseconds (default: 20000, max: 120000)" },
      },
    },
  },
];

type ContentItem =
  | { type: "text"; text: string }
  | { type: "image"; data: string; mimeType: string };

async function callTool(name: string, args: Record<string, unknown>): Promise<ContentItem[]> {
  const reqBackend = args.backend as BackendName | undefined;
  const targetId = args.targetId as string | undefined;

  switch (name) {
    case "stage_targets": {
      const list = [];
      const names: BackendName[] = reqBackend ? [reqBackend] : ["qemu", "hyprland", "macos"];
      for (const n of names) {
        if (await backends[n].available()) {
          list.push(...(await backends[n].targets()));
        }
      }
      return [{ type: "text", text: JSON.stringify(list, null, 2) }];
    }

    case "stage_screenshot": {
      const b = await resolveBackend(reqBackend);
      const shot = await b.screenshot(targetId);
      return [
        { type: "text", text: shot.summary },
        { type: "image", data: shot.pngBase64, mimeType: "image/png" },
      ];
    }

    case "stage_tree": {
      const b = await resolveBackend(reqBackend);
      const nodes = await b.tree(targetId, typeof args.maxNodes === "number" ? args.maxNodes : undefined);
      return [{ type: "text", text: JSON.stringify(nodes, null, 2) }];
    }

    case "stage_click": {
      const b = await resolveBackend(reqBackend);
      const msg = await b.click({
        targetId,
        x: Number(args.x),
        y: Number(args.y),
        button: args.button as "left" | "right" | "middle" | undefined,
        double: Boolean(args.double),
      });
      return [{ type: "text", text: msg }];
    }

    case "stage_type": {
      const b = await resolveBackend(reqBackend);
      const msg = await b.type({ targetId, text: String(args.text ?? "") });
      return [{ type: "text", text: msg }];
    }

    case "stage_key": {
      const b = await resolveBackend(reqBackend);
      const msg = await b.key({ targetId, combo: String(args.combo ?? "") });
      return [{ type: "text", text: msg }];
    }

    case "stage_scroll": {
      const b = await resolveBackend(reqBackend);
      const msg = await b.scroll({
        targetId,
        x: Number(args.x),
        y: Number(args.y),
        deltaY: Number(args.deltaY),
      });
      return [{ type: "text", text: msg }];
    }

    case "stage_launch": {
      const b = await resolveBackend(reqBackend);
      const msg = await b.launch({
        command: String(args.command ?? ""),
        cwd: typeof args.cwd === "string" ? args.cwd : undefined,
      });
      return [{ type: "text", text: msg }];
    }

    case "stage_stop": {
      const b = await resolveBackend(reqBackend);
      const msg = await b.stop({ targetId });
      return [{ type: "text", text: msg }];
    }

    case "stage_exec": {
      const command = String(args.command ?? "").trim();
      if (!command) throw new Error("command is required");
      const rawTimeout = typeof args.timeoutMs === "number" ? args.timeoutMs : 20_000;
      const timeout = Math.max(1000, Math.min(120_000, rawTimeout));
      const { stdout, stderr } = await execFileAsync(
        "winvm",
        ["ssh", `$ProgressPreference = 'SilentlyContinue'; ${command}`],
        { timeout, maxBuffer: 4 * 1024 * 1024 },
      );
      const combined = [stdout.trimEnd(), stderr.trimEnd() ? `[stderr]\n${stderr.trimEnd()}` : ""]
        .filter(Boolean)
        .join("\n");
      return [{ type: "text", text: combined || "(no output)" }];
    }

    default:
      throw new Error(`Unknown tool: ${name}`);
  }
}

interface JsonRpcRequest {
  jsonrpc: "2.0";
  id?: string | number | null;
  method: string;
  params?: Record<string, unknown>;
}

function sendJson(msg: Record<string, unknown>): void {
  process.stdout.write(`${JSON.stringify(msg)}\n`);
}

async function handleRequest(req: JsonRpcRequest): Promise<void> {
  const { id, method, params } = req;

  // Notifications have no id and require no response.
  if (id === undefined) {
    return;
  }

  try {
    switch (method) {
      case "initialize": {
        const clientVersion =
          typeof params?.protocolVersion === "string" ? params.protocolVersion : "2024-11-05";
        sendJson({
          jsonrpc: "2.0",
          id,
          result: {
            protocolVersion: clientVersion,
            capabilities: { tools: {} },
            serverInfo: { name: "pi-stage", version: "0.1.0" },
          },
        });
        return;
      }

      case "ping": {
        sendJson({ jsonrpc: "2.0", id, result: {} });
        return;
      }

      case "tools/list": {
        sendJson({ jsonrpc: "2.0", id, result: { tools: TOOLS } });
        return;
      }

      case "tools/call": {
        const toolName = typeof params?.name === "string" ? params.name : "";
        const toolArgs =
          params?.arguments && typeof params.arguments === "object"
            ? (params.arguments as Record<string, unknown>)
            : {};
        try {
          const content = await callTool(toolName, toolArgs);
          sendJson({ jsonrpc: "2.0", id, result: { content, isError: false } });
        } catch (err) {
          const msg = err instanceof Error ? err.message : String(err);
          sendJson({
            jsonrpc: "2.0",
            id,
            result: {
              content: [{ type: "text", text: msg }],
              isError: true,
            },
          });
        }
        return;
      }

      default: {
        sendJson({
          jsonrpc: "2.0",
          id,
          error: { code: -32601, message: `Method not found: ${method}` },
        });
      }
    }
  } catch (err) {
    sendJson({
      jsonrpc: "2.0",
      id,
      error: { code: -32603, message: err instanceof Error ? err.message : String(err) },
    });
  }
}

const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
rl.on("line", (line) => {
  const trimmed = line.trim();
  if (!trimmed) return;
  let parsed: JsonRpcRequest;
  try {
    parsed = JSON.parse(trimmed) as JsonRpcRequest;
  } catch {
    return;
  }
  void handleRequest(parsed);
});
