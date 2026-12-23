import { execFile } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { promisify } from "node:util";
import { readPngDimensions, type ScreenshotResult, type StageBackend, type TargetInfo, type UiNode } from "../types.js";

const execFileAsync = promisify(execFile);

/**
 * macOS (nix-darwin) background-first backend.
 * - Captures occluded/background windows via `screencapture -x -o -l <windowId>` (zero focus steal).
 * - Launches apps in the background via `open -g -a`.
 * - Inspects & drives UI via JXA / System Events Accessibility API.
 */
export class MacOsBackend implements StageBackend {
  readonly name = "macos" as const;

  async available(): Promise<boolean> {
    return process.platform === "darwin";
  }

  async targets(): Promise<TargetInfo[]> {
    const jxa = `
      ObjC.import("CoreGraphics");
      // deepUnwrap of the CFArrayRef itself is not iterable on macOS 26 ("{} is not iterable"): cast it and read
      // each window by index instead.
      const raw = ObjC.castRefToObject($.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly, $.kCGNullWindowID));
      const out = [];
      for (let i = 0; i < Number(raw.count); i++) {
        const w = ObjC.deepUnwrap(raw.objectAtIndex(i));
        if (w.kCGWindowLayer !== 0) continue;
        const b = w.kCGWindowBounds || {};
        if (!b.Width || !b.Height) continue;
        out.push({
          id: String(w.kCGWindowNumber),
          backend: "macos",
          title: w.kCGWindowName || w.kCGWindowOwnerName || "Window",
          app: w.kCGWindowOwnerName || "",
          bounds: { x: b.X || 0, y: b.Y || 0, width: b.Width, height: b.Height },
          backgroundCapable: true,
          meta: { pid: w.kCGWindowOwnerPID }
        });
      }
      JSON.stringify(out);
    `;
    const { stdout } = await execFileAsync("osascript", ["-l", "JavaScript", "-e", jxa], {
      timeout: 10_000,
    });
    return JSON.parse(stdout.trim() || "[]") as TargetInfo[];
  }

  async screenshot(targetId?: string): Promise<ScreenshotResult> {
    const tmpFile = path.join(os.tmpdir(), `pi-stage-macos-${Date.now()}.png`);
    const args = ["-x", "-o"];
    if (targetId && /^\d+$/.test(targetId)) {
      args.push("-l", targetId);
    }
    args.push(tmpFile);
    try {
      await execFileAsync("screencapture", args, { timeout: 10_000 });
      const buf = fs.readFileSync(tmpFile);
      const { width, height } = readPngDimensions(buf);
      return {
        pngBase64: buf.toString("base64"),
        width,
        height,
        summary: targetId
          ? `macOS background window capture (id=${targetId}, ${width}x${height})`
          : `macOS display capture (${width}x${height})`,
      };
    } finally {
      fs.rmSync(tmpFile, { force: true });
    }
  }

  async tree(targetId?: string, maxNodes = 80): Promise<UiNode[]> {
    const appFilter = targetId ? JSON.stringify(targetId) : "null";
    const jxa = `
      const se = Application("System Events");
      const target = ${appFilter};
      const procs = target
        ? se.applicationProcesses.whose({ name: target })()
        : se.applicationProcesses.whose({ backgroundOnly: false })();
      const out = [];
      let idx = 0;
      for (const p of procs) {
        if (out.length >= ${Math.min(maxNodes, 150)}) break;
        try {
          for (const w of p.windows()) {
            if (out.length >= ${Math.min(maxNodes, 150)}) break;
            const pos = w.position();
            const sz = w.size();
            out.push({
              ref: "e" + (++idx),
              role: "window",
              name: p.name() + ": " + w.name(),
              bounds: { x: pos[0], y: pos[1], width: sz[0], height: sz[1] }
            });
            for (const el of w.entireContents()) {
              if (out.length >= ${Math.min(maxNodes, 150)}) break;
              try {
                const r = el.role();
                if (!/Button|TextField|TextArea|PopUpButton|CheckBox|MenuItem|StaticText/.test(r)) continue;
                const ep = el.position();
                const es = el.size();
                out.push({
                  ref: "e" + (++idx),
                  role: r,
                  name: el.title() || el.description() || el.name() || "",
                  bounds: { x: ep[0], y: ep[1], width: es[0], height: es[1] }
                });
              } catch (_) {}
            }
          }
        } catch (_) {}
      }
      JSON.stringify(out);
    `;
    const { stdout } = await execFileAsync("osascript", ["-l", "JavaScript", "-e", jxa], {
      timeout: 15_000,
    });
    return JSON.parse(stdout.trim() || "[]") as UiNode[];
  }

  async click(opts: {
    targetId?: string;
    x: number;
    y: number;
    button?: "left" | "right" | "middle";
    double?: boolean;
  }): Promise<string> {
    const btn = opts.button ?? "left";
    const downType =
      btn === "right"
        ? "$.kCGEventRightMouseDown"
        : btn === "middle"
          ? "$.kCGEventOtherMouseDown"
          : "$.kCGEventLeftMouseDown";
    const upType =
      btn === "right"
        ? "$.kCGEventRightMouseUp"
        : btn === "middle"
          ? "$.kCGEventOtherMouseUp"
          : "$.kCGEventLeftMouseUp";
    const mouseBtn =
      btn === "right"
        ? "$.kCGMouseButtonRight"
        : btn === "middle"
          ? "$.kCGMouseButtonCenter"
          : "$.kCGMouseButtonLeft";
    const clicks = opts.double ? 2 : 1;
    const jxa = `
      ObjC.import("CoreGraphics");
      const pt = $.CGPointMake(${opts.x}, ${opts.y});
      for (let i = 1; i <= ${clicks}; i++) {
        const down = $.CGEventCreateMouseEvent(null, ${downType}, pt, ${mouseBtn});
        const up = $.CGEventCreateMouseEvent(null, ${upType}, pt, ${mouseBtn});
        $.CGEventSetIntegerValueField(down, $.kCGMouseEventClickState, i);
        $.CGEventSetIntegerValueField(up, $.kCGMouseEventClickState, i);
        $.CGEventPost($.kCGHIDEventTap, down);
        $.CGEventPost($.kCGHIDEventTap, up);
      }
    `;
    await execFileAsync("osascript", ["-l", "JavaScript", "-e", jxa], { timeout: 5000 });
    return `${opts.double ? "Double-clicked" : "Clicked"} (${opts.x}, ${opts.y}) [${btn}] via CoreGraphics`;
  }

  async type(opts: { targetId?: string; text: string }): Promise<string> {
    const jxa = `Application("System Events").keystroke(${JSON.stringify(opts.text)});`;
    await execFileAsync("osascript", ["-l", "JavaScript", "-e", jxa], { timeout: 5000 });
    return `Typed ${opts.text.length} chars on macOS`;
  }

  async key(opts: { targetId?: string; combo: string }): Promise<string> {
    const parts = opts.combo.split("+").map((p) => p.trim().toLowerCase());
    const main = parts.pop() ?? "";
    const mods = parts.map((m) => {
      if (m === "cmd" || m === "meta" || m === "super") return "command down";
      if (m === "ctrl" || m === "control") return "control down";
      if (m === "alt" || m === "option") return "option down";
      if (m === "shift") return "shift down";
      return "";
    }).filter(Boolean);
    const jxa = `Application("System Events").keystroke(${JSON.stringify(main)}, { using: ${JSON.stringify(mods)} });`;
    await execFileAsync("osascript", ["-l", "JavaScript", "-e", jxa], { timeout: 5000 });
    return `Sent key combo "${opts.combo}" on macOS`;
  }

  async scroll(opts: { x: number; y: number; deltaY: number }): Promise<string> {
    const jxa = `
      ObjC.import("CoreGraphics");
      const pt = $.CGPointMake(${opts.x}, ${opts.y});
      const move = $.CGEventCreateMouseEvent(null, $.kCGEventMouseMoved, pt, $.kCGMouseButtonLeft);
      $.CGEventPost($.kCGHIDEventTap, move);
      const wheel = $.CGEventCreateScrollWheelEvent(null, $.kCGScrollEventUnitLine, 1, ${Math.round(-opts.deltaY)});
      $.CGEventPost($.kCGHIDEventTap, wheel);
    `;
    await execFileAsync("osascript", ["-l", "JavaScript", "-e", jxa], { timeout: 5000 });
    return `Scrolled deltaY=${opts.deltaY} at (${opts.x}, ${opts.y}) via CoreGraphics`;
  }

  async launch(opts: { command: string }): Promise<string> {
    await execFileAsync("open", ["-g", "-a", opts.command], { timeout: 10_000 });
    return `Launched "${opts.command}" in background via open -g -a (no focus stolen)`;
  }

  async stop(opts: { targetId?: string }): Promise<string> {
    if (!opts.targetId) throw new Error("Provide targetId (app name) to quit on macOS");
    await execFileAsync("osascript", ["-e", `tell application ${JSON.stringify(opts.targetId)} to quit`], {
      timeout: 5000,
    });
    return `Quit macOS app ${opts.targetId}`;
  }
}
