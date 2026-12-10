import { execFile, spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { promisify } from "node:util";
import { charToQmpKeyEvents, keyEvent, toQKeyCode, withQmp } from "../qmp.js";
import { readPngDimensions, type ScreenshotResult, type StageBackend, type TargetInfo, type UiNode } from "../types.js";

const execFileAsync = promisify(execFile);

function resolveQmpSocket(targetId?: string): string {
  if (targetId && targetId.endsWith(".sock") && fs.existsSync(targetId)) {
    return targetId;
  }
  if (process.env.PI_STAGE_QMP_SOCK) {
    return process.env.PI_STAGE_QMP_SOCK;
  }
  const xdg = process.env.XDG_DATA_HOME || path.join(os.homedir(), ".local", "share");
  return path.join(xdg, "winvm", "qmp.sock");
}

/**
 * QEMU / winvm backend: 100% background headless control via QMP + winvm CLI.
 * Uses QEMU `screendump` and `input-send-event` (usb-tablet absolute coordinates),
 * never touching the host display, mouse, or focus.
 */
export class QemuBackend implements StageBackend {
  readonly name = "qemu" as const;
  private lastSize = { width: 1280, height: 800 };

  async available(): Promise<boolean> {
    return fs.existsSync(resolveQmpSocket());
  }

  async targets(): Promise<TargetInfo[]> {
    const sock = resolveQmpSocket();
    if (!fs.existsSync(sock)) return [];
    let status = "running";
    try {
      const res = (await withQmp(sock, (send) => send("query-status"))) as { status?: string };
      if (res?.status) status = res.status;
    } catch {
      status = "unreachable";
    }
    return [
      {
        id: "winvm",
        backend: "qemu",
        title: `Windows 11 QEMU VM (${status})`,
        app: "winvm",
        backgroundCapable: true,
        meta: { qmpSocket: sock, status },
      },
    ];
  }

  async screenshot(targetId?: string): Promise<ScreenshotResult> {
    const sock = resolveQmpSocket(targetId);
    const tmpFile = path.join(os.tmpdir(), `pi-stage-qemu-${Date.now()}.png`);
    try {
      await withQmp(sock, (send) =>
        send("screendump", { filename: tmpFile, format: "png" }),
      );
      const buf = fs.readFileSync(tmpFile);
      const { width, height } = readPngDimensions(buf);
      if (width > 0 && height > 0) this.lastSize = { width, height };
      return {
        pngBase64: buf.toString("base64"),
        width,
        height,
        summary: `QEMU screendump ${width}x${height} (headless, no focus stolen)`,
      };
    } finally {
      fs.rmSync(tmpFile, { force: true });
    }
  }

  async tree(_targetId?: string, maxNodes = 80): Promise<UiNode[]> {
    const ps = [
      "Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes;",
      "$root = [System.Windows.Automation.AutomationElement]::RootElement;",
      "$cond = [System.Windows.Automation.Condition]::TrueCondition;",
      `$els = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond);`,
      "$out = @(); $i = 0;",
      "foreach ($e in $els) {",
      `  if ($out.Count -ge ${Math.min(maxNodes, 200)}) { break }`,
      "  try {",
      "    $c = $e.Current;",
      "    if (-not $c.IsOffscreen -and $c.Name -and $c.BoundingRectangle.Width -gt 0) {",
      "      $r = $c.BoundingRectangle;",
      "      $out += [pscustomobject]@{ ref = ('e' + (++$i)); role = $c.ControlType.ProgrammaticName.Replace('ControlType.',''); name = $c.Name; bounds = @{ x = [int]$r.X; y = [int]$r.Y; width = [int]$r.Width; height = [int]$r.Height } }",
      "    }",
      "  } catch {}",
      "}",
      "$out | ConvertTo-Json -Depth 4 -Compress",
    ].join(" ");

    const { stdout } = await execFileAsync("winvm", ["exec", ps], {
      timeout: 20_000,
      maxBuffer: 4 * 1024 * 1024,
    });
    const trimmed = stdout.trim();
    if (!trimmed) return [];
    const parsed = JSON.parse(trimmed) as UiNode | UiNode[];
    return Array.isArray(parsed) ? parsed : [parsed];
  }

  async click(opts: {
    targetId?: string;
    x: number;
    y: number;
    button?: "left" | "right" | "middle";
    double?: boolean;
  }): Promise<string> {
    const sock = resolveQmpSocket(opts.targetId);
    const { width, height } = this.lastSize;
    const absX = Math.max(0, Math.min(32767, Math.round((opts.x * 32767) / Math.max(1, width - 1))));
    const absY = Math.max(0, Math.min(32767, Math.round((opts.y * 32767) / Math.max(1, height - 1))));
    const btn = opts.button ?? "left";

    const clickEvents: Array<Record<string, unknown>> = [
      { type: "abs", data: { axis: "x", value: absX } },
      { type: "abs", data: { axis: "y", value: absY } },
      { type: "btn", data: { button: btn, down: true } },
      { type: "btn", data: { button: btn, down: false } },
    ];
    if (opts.double) {
      clickEvents.push(
        { type: "btn", data: { button: btn, down: true } },
        { type: "btn", data: { button: btn, down: false } },
      );
    }

    await withQmp(sock, (send) => send("input-send-event", { events: clickEvents }));
    return `${opts.double ? "Double-clicked" : "Clicked"} (${opts.x}, ${opts.y}) [${btn}] on QEMU VM`;
  }

  async type(opts: { targetId?: string; text: string }): Promise<string> {
    const sock = resolveQmpSocket(opts.targetId);
    const events: Array<Record<string, unknown>> = [];
    for (const ch of opts.text) {
      events.push(...charToQmpKeyEvents(ch));
    }
    if (events.length > 0) {
      await withQmp(sock, (send) => send("input-send-event", { events }));
    }
    return `Typed ${opts.text.length} chars into QEMU VM`;
  }

  async key(opts: { targetId?: string; combo: string }): Promise<string> {
    const sock = resolveQmpSocket(opts.targetId);
    const parts = opts.combo
      .split("+")
      .map((p) => toQKeyCode(p.trim()))
      .filter(Boolean);
    if (parts.length === 0) throw new Error("Empty key combo");
    const events: Array<Record<string, unknown>> = [];
    for (const k of parts) events.push(keyEvent(k, true));
    for (const k of [...parts].reverse()) events.push(keyEvent(k, false));
    await withQmp(sock, (send) => send("input-send-event", { events }));
    return `Sent key combo "${opts.combo}" to QEMU VM`;
  }

  async scroll(opts: {
    targetId?: string;
    x: number;
    y: number;
    deltaY: number;
  }): Promise<string> {
    const sock = resolveQmpSocket(opts.targetId);
    const { width, height } = this.lastSize;
    const absX = Math.max(0, Math.min(32767, Math.round((opts.x * 32767) / Math.max(1, width - 1))));
    const absY = Math.max(0, Math.min(32767, Math.round((opts.y * 32767) / Math.max(1, height - 1))));
    const wheelBtn = opts.deltaY < 0 ? "wheel-up" : "wheel-down";
    const steps = Math.max(1, Math.min(20, Math.abs(Math.round(opts.deltaY))));
    const events: Array<Record<string, unknown>> = [
      { type: "abs", data: { axis: "x", value: absX } },
      { type: "abs", data: { axis: "y", value: absY } },
    ];
    for (let i = 0; i < steps; i++) {
      events.push(
        { type: "btn", data: { button: wheelBtn, down: true } },
        { type: "btn", data: { button: wheelBtn, down: false } },
      );
    }
    await withQmp(sock, (send) => send("input-send-event", { events }));
    return `Scrolled ${wheelBtn} x${steps} at (${opts.x}, ${opts.y}) on QEMU VM`;
  }

  async launch(opts: { command: string; cwd?: string }): Promise<string> {
    const child = spawn("winvm", ["gui", opts.command], {
      cwd: opts.cwd || process.cwd(),
      detached: true,
      stdio: "ignore",
    });
    child.unref();
    return `Started guest GUI command via winvm gui: ${opts.command} (use stage_screenshot to inspect, stage_stop to terminate)`;
  }

  async stop(): Promise<string> {
    await execFileAsync("winvm", ["gui-stop"], { timeout: 15_000 });
    return "Stopped running winvm guest GUI command";
  }
}
