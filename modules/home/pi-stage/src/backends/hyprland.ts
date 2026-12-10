import { execFile } from "node:child_process";
import { promisify } from "node:util";
import { readPngDimensions, type ScreenshotResult, type StageBackend, type TargetInfo, type UiNode } from "../types.js";

const execFileAsync = promisify(execFile);

interface HyprMonitor {
  name: string;
  width: number;
  height: number;
  x: number;
  y: number;
  activeWorkspace?: { id: number; name: string };
}

interface HyprClient {
  address: string;
  title: string;
  class: string;
  at: [number, number];
  size: [number, number];
  workspace: { id: number; name: string };
  pid: number;
}

const STAGE_OUTPUT = "HEADLESS-pi-stage";
const STAGE_WORKSPACE = "name:pi-stage";

/**
 * Hyprland (Linux Wayland) backend.
 * Uses Hyprland headless outputs + silent workspace dispatch + grim so apps can
 * launch and be captured offscreen without stealing focus from your active workspace.
 */
export class HyprlandBackend implements StageBackend {
  readonly name = "hyprland" as const;

  async available(): Promise<boolean> {
    if (process.platform !== "linux" || !process.env.HYPRLAND_INSTANCE_SIGNATURE) {
      return false;
    }
    try {
      await execFileAsync("hyprctl", ["version"], { timeout: 3000 });
      return true;
    } catch {
      return false;
    }
  }

  private async getMonitors(): Promise<HyprMonitor[]> {
    const { stdout } = await execFileAsync("hyprctl", ["monitors", "-j"], { timeout: 5000 });
    return JSON.parse(stdout) as HyprMonitor[];
  }

  private async getClients(): Promise<HyprClient[]> {
    const { stdout } = await execFileAsync("hyprctl", ["clients", "-j"], { timeout: 5000 });
    return JSON.parse(stdout) as HyprClient[];
  }

  private async ensureHeadlessOutput(): Promise<string> {
    const monitors = await this.getMonitors();
    const existing = monitors.find((m) => m.name.startsWith("HEADLESS"));
    if (existing) return existing.name;
    await execFileAsync("hyprctl", ["output", "create", "headless", STAGE_OUTPUT], { timeout: 5000 });
    const updated = await this.getMonitors();
    return updated.find((m) => m.name.startsWith("HEADLESS"))?.name ?? STAGE_OUTPUT;
  }

  async targets(): Promise<TargetInfo[]> {
    const [monitors, clients] = await Promise.all([this.getMonitors(), this.getClients()]);
    const result: TargetInfo[] = [];

    for (const m of monitors) {
      result.push({
        id: `output:${m.name}`,
        backend: "hyprland",
        title: `Monitor ${m.name} (${m.width}x${m.height})`,
        bounds: { x: m.x, y: m.y, width: m.width, height: m.height },
        backgroundCapable: m.name.startsWith("HEADLESS"),
      });
    }

    for (const c of clients) {
      result.push({
        id: c.address,
        backend: "hyprland",
        title: c.title || c.class,
        app: c.class,
        bounds: { x: c.at[0], y: c.at[1], width: c.size[0], height: c.size[1] },
        backgroundCapable: c.workspace.name === "pi-stage",
        meta: { pid: c.pid, workspace: c.workspace.name },
      });
    }

    return result;
  }

  async screenshot(targetId?: string): Promise<ScreenshotResult> {
    const args: string[] = [];
    let label = "full desktop";

    if (targetId?.startsWith("output:")) {
      const output = targetId.slice("output:".length);
      args.push("-o", output);
      label = `output ${output}`;
    } else if (targetId) {
      const clients = await this.getClients();
      const client = clients.find((c) => c.address === targetId || c.class === targetId);
      if (!client) throw new Error(`Hyprland window not found: ${targetId}`);
      args.push("-g", `${client.at[0]},${client.at[1]} ${client.size[0]}x${client.size[1]}`);
      label = `window ${client.class} (${client.title})`;
    } else {
      const monitors = await this.getMonitors();
      const headless = monitors.find((m) => m.name.startsWith("HEADLESS"));
      if (headless) {
        args.push("-o", headless.name);
        label = `headless output ${headless.name}`;
      }
    }
    args.push("-");

    const { stdout } = await execFileAsync("grim", args, {
      encoding: "buffer",
      maxBuffer: 20 * 1024 * 1024,
      timeout: 10_000,
    });
    const buf = stdout as unknown as Buffer;
    const { width, height } = readPngDimensions(buf);
    return {
      pngBase64: buf.toString("base64"),
      width,
      height,
      summary: `Hyprland grim capture of ${label} (${width}x${height})`,
    };
  }

  async tree(targetId?: string, maxNodes = 80): Promise<UiNode[]> {
    const clients = await this.getClients();
    const filtered = targetId
      ? clients.filter((c) => c.address === targetId || c.class === targetId)
      : clients;
    return filtered.slice(0, maxNodes).map((c, idx) => ({
      ref: `w${idx + 1}`,
      role: "window",
      name: `${c.class}: ${c.title}`,
      bounds: { x: c.at[0], y: c.at[1], width: c.size[0], height: c.size[1] },
    }));
  }

  async click(opts: {
    targetId?: string;
    x: number;
    y: number;
    button?: "left" | "right" | "middle";
    double?: boolean;
  }): Promise<string> {
    const btnCode = opts.button === "right" ? "0xC1" : opts.button === "middle" ? "0xC2" : "0xC0";
    const clickArgs = ["click", ...(opts.double ? ["--repeat", "2"] : []), btnCode];
    await execFileAsync("ydotool", ["mousemove", "--absolute", "-x", String(opts.x), "-y", String(opts.y)], {
      timeout: 5000,
    });
    await execFileAsync("ydotool", clickArgs, { timeout: 5000 });
    return `Clicked (${opts.x}, ${opts.y}) [${opts.button ?? "left"}] via ydotool`;
  }

  async type(opts: { targetId?: string; text: string }): Promise<string> {
    await execFileAsync("wtype", [opts.text], { timeout: 10_000 });
    return `Typed ${opts.text.length} chars via wtype`;
  }

  async key(opts: { targetId?: string; combo: string }): Promise<string> {
    const parts = opts.combo.split("+").map((p) => p.trim()).filter(Boolean);
    const args: string[] = [];
    const mods = parts.slice(0, -1);
    const main = parts[parts.length - 1];
    for (const m of mods) args.push("-M", m.toLowerCase());
    if (main) args.push("-k", main);
    for (const m of [...mods].reverse()) args.push("-m", m.toLowerCase());
    await execFileAsync("wtype", args, { timeout: 5000 });
    return `Sent key combo "${opts.combo}" via wtype`;
  }

  async scroll(opts: {
    targetId?: string;
    x: number;
    y: number;
    deltaY: number;
  }): Promise<string> {
    await execFileAsync("ydotool", ["mousemove", "--absolute", "-x", String(opts.x), "-y", String(opts.y)], {
      timeout: 5000,
    });
    await execFileAsync("ydotool", ["mousemove", "--wheel", "-y", String(-Math.round(opts.deltaY))], {
      timeout: 5000,
    });
    return `Scrolled deltaY=${opts.deltaY} at (${opts.x}, ${opts.y}) via ydotool`;
  }

  async launch(opts: { command: string }): Promise<string> {
    const output = await this.ensureHeadlessOutput();
    await execFileAsync("hyprctl", ["dispatch", "moveworkspacetomonitor", STAGE_WORKSPACE, output], {
      timeout: 5000,
    }).catch(() => {});
    await execFileAsync(
      "hyprctl",
      ["dispatch", "exec", `[workspace ${STAGE_WORKSPACE} silent] ${opts.command}`],
      { timeout: 5000 },
    );
    return `Launched "${opts.command}" silently on headless output ${output} (${STAGE_WORKSPACE}, no focus stolen)`;
  }

  async stop(opts: { targetId?: string }): Promise<string> {
    if (!opts.targetId) {
      throw new Error("Provide targetId (Hyprland window address) to close a window");
    }
    await execFileAsync("hyprctl", ["dispatch", "closewindow", `address:${opts.targetId}`], {
      timeout: 5000,
    });
    return `Closed Hyprland window ${opts.targetId}`;
  }
}
