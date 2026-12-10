import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { StringEnum } from "@earendil-works/pi-ai";
import { Type } from "typebox";
import { HyprlandBackend } from "./backends/hyprland.js";
import { MacOsBackend } from "./backends/macos.js";
import { QemuBackend } from "./backends/qemu.js";
import type { BackendName, StageBackend } from "./types.js";

const BACKEND_ENUM = StringEnum(["qemu", "hyprland", "macos"] as const, {
  description: "Target backend: qemu (winvm headless VM), hyprland (Linux Wayland), or macos (nix-darwin)",
});

const BUTTON_ENUM = StringEnum(["left", "right", "middle"] as const, {
  description: "Mouse button (default: left)",
});

export default function (pi: ExtensionAPI) {
  const backends: Record<BackendName, StageBackend> = {
    qemu: new QemuBackend(),
    hyprland: new HyprlandBackend(),
    macos: new MacOsBackend(),
  };

  async function resolveBackend(requested?: BackendName): Promise<StageBackend> {
    if (requested) {
      const b = backends[requested];
      if (!(await b.available())) {
        throw new Error(`Backend "${requested}" is not currently available on this host.`);
      }
      return b;
    }
    // Prefer headless QEMU VM if running, otherwise the native desktop backend.
    for (const name of ["qemu", "hyprland", "macos"] as const) {
      if (await backends[name].available()) return backends[name];
    }
    throw new Error("No pi-stage backend available (checked qemu, hyprland, macos).");
  }

  pi.registerTool({
    name: "stage_targets",
    label: "Stage Targets",
    description: "List available computer-use targets (running QEMU/winvm boxes, Hyprland outputs/windows, macOS windows).",
    parameters: Type.Object({
      backend: Type.Optional(BACKEND_ENUM),
    }),
    async execute(_id, params) {
      const list = [];
      const names: BackendName[] = params.backend ? [params.backend] : ["qemu", "hyprland", "macos"];
      for (const name of names) {
        if (await backends[name].available()) {
          const targets = await backends[name].targets();
          list.push(...targets);
        }
      }
      return {
        content: [{ type: "text", text: JSON.stringify(list, null, 2) }],
        details: { count: list.length },
      };
    },
  });

  pi.registerTool({
    name: "stage_screenshot",
    label: "Stage Screenshot",
    description: "Capture a PNG screenshot of a QEMU VM, Hyprland headless output/window, or macOS background window without stealing focus.",
    parameters: Type.Object({
      backend: Type.Optional(BACKEND_ENUM),
      targetId: Type.Optional(Type.String({ description: "Optional target id from stage_targets" })),
    }),
    async execute(_id, params) {
      const backend = await resolveBackend(params.backend);
      const shot = await backend.screenshot(params.targetId);
      return {
        content: [
          { type: "text", text: shot.summary },
          { type: "image", data: shot.pngBase64, mimeType: "image/png" },
        ],
        details: { backend: backend.name, width: shot.width, height: shot.height },
      };
    },
  });

  pi.registerTool({
    name: "stage_tree",
    label: "Stage UI Tree",
    description: "Inspect visible windows and UI controls (with bounding boxes) on the target backend.",
    parameters: Type.Object({
      backend: Type.Optional(BACKEND_ENUM),
      targetId: Type.Optional(Type.String({ description: "Optional target/app filter" })),
      maxNodes: Type.Optional(Type.Number({ description: "Max UI nodes to return (default: 80)" })),
    }),
    async execute(_id, params) {
      const backend = await resolveBackend(params.backend);
      const nodes = await backend.tree(params.targetId, params.maxNodes);
      return {
        content: [{ type: "text", text: JSON.stringify(nodes, null, 2) }],
        details: { backend: backend.name, count: nodes.length },
      };
    },
  });

  pi.registerTool({
    name: "stage_click",
    label: "Stage Click",
    description: "Click at pixel coordinates (x, y) on the target screen.",
    parameters: Type.Object({
      backend: Type.Optional(BACKEND_ENUM),
      targetId: Type.Optional(Type.String()),
      x: Type.Number({ description: "X coordinate in pixels" }),
      y: Type.Number({ description: "Y coordinate in pixels" }),
      button: Type.Optional(BUTTON_ENUM),
      double: Type.Optional(Type.Boolean({ description: "Double-click if true" })),
    }),
    async execute(_id, params) {
      const backend = await resolveBackend(params.backend);
      const msg = await backend.click(params);
      return { content: [{ type: "text", text: msg }], details: { backend: backend.name } };
    },
  });

  pi.registerTool({
    name: "stage_type",
    label: "Stage Type",
    description: "Type text into the focused control on the target backend.",
    parameters: Type.Object({
      backend: Type.Optional(BACKEND_ENUM),
      targetId: Type.Optional(Type.String()),
      text: Type.String({ description: "Text to type" }),
    }),
    async execute(_id, params) {
      const backend = await resolveBackend(params.backend);
      const msg = await backend.type(params);
      return { content: [{ type: "text", text: msg }], details: { backend: backend.name } };
    },
  });

  pi.registerTool({
    name: "stage_key",
    label: "Stage Key",
    description: 'Send a key or shortcut combo (e.g. "enter", "ctrl+c", "alt+f4", "cmd+l").',
    parameters: Type.Object({
      backend: Type.Optional(BACKEND_ENUM),
      targetId: Type.Optional(Type.String()),
      combo: Type.String({ description: 'Key combo like "enter", "ctrl+s", "alt+tab"' }),
    }),
    async execute(_id, params) {
      const backend = await resolveBackend(params.backend);
      const msg = await backend.key(params);
      return { content: [{ type: "text", text: msg }], details: { backend: backend.name } };
    },
  });

  pi.registerTool({
    name: "stage_scroll",
    label: "Stage Scroll",
    description: "Scroll vertically at (x, y) on the target backend (negative deltaY scrolls up, positive scrolls down).",
    parameters: Type.Object({
      backend: Type.Optional(BACKEND_ENUM),
      targetId: Type.Optional(Type.String()),
      x: Type.Number(),
      y: Type.Number(),
      deltaY: Type.Number({ description: "Scroll steps (negative = up, positive = down)" }),
    }),
    async execute(_id, params) {
      const backend = await resolveBackend(params.backend);
      const msg = await backend.scroll(params);
      return { content: [{ type: "text", text: msg }], details: { backend: backend.name } };
    },
  });

  pi.registerTool({
    name: "stage_launch",
    label: "Stage Launch",
    description: "Launch an app or dev command in the background on the target backend (winvm gui, Hyprland silent headless output, or macOS open -g -a).",
    parameters: Type.Object({
      backend: Type.Optional(BACKEND_ENUM),
      command: Type.String({ description: "Command or macOS application name to launch" }),
      cwd: Type.Optional(Type.String({ description: "Working directory for qemu/winvm launch" })),
    }),
    async execute(_id, params) {
      const backend = await resolveBackend(params.backend);
      const msg = await backend.launch(params);
      return { content: [{ type: "text", text: msg }], details: { backend: backend.name } };
    },
  });

  pi.registerTool({
    name: "stage_stop",
    label: "Stage Stop",
    description: "Stop the launched app or close the target window.",
    parameters: Type.Object({
      backend: Type.Optional(BACKEND_ENUM),
      targetId: Type.Optional(Type.String({ description: "Window address (hyprland) or app name (macos)" })),
    }),
    async execute(_id, params) {
      const backend = await resolveBackend(params.backend);
      const msg = await backend.stop(params);
      return { content: [{ type: "text", text: msg }], details: { backend: backend.name } };
    },
  });
}
