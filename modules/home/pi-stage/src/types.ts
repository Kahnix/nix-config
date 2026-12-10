export type BackendName = "qemu" | "hyprland" | "macos";

export interface Rect {
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface TargetInfo {
  id: string;
  backend: BackendName;
  title: string;
  app?: string;
  bounds?: Rect;
  backgroundCapable: boolean;
  meta?: Record<string, unknown>;
}

export interface ScreenshotResult {
  pngBase64: string;
  width: number;
  height: number;
  summary: string;
}

export interface UiNode {
  ref: string;
  role: string;
  name: string;
  bounds?: Rect;
  value?: string;
}

export interface StageBackend {
  readonly name: BackendName;
  available(): Promise<boolean>;
  targets(): Promise<TargetInfo[]>;
  screenshot(targetId?: string): Promise<ScreenshotResult>;
  tree(targetId?: string, maxNodes?: number): Promise<UiNode[]>;
  click(opts: {
    targetId?: string;
    x: number;
    y: number;
    button?: "left" | "right" | "middle";
    double?: boolean;
  }): Promise<string>;
  type(opts: { targetId?: string; text: string }): Promise<string>;
  key(opts: { targetId?: string; combo: string }): Promise<string>;
  scroll(opts: {
    targetId?: string;
    x: number;
    y: number;
    deltaY: number;
  }): Promise<string>;
  launch(opts: { command: string; cwd?: string }): Promise<string>;
  stop(opts: { targetId?: string }): Promise<string>;
}

/** Read PNG width and height from IHDR header (bytes 16..23, big-endian). */
export function readPngDimensions(buf: Buffer): { width: number; height: number } {
  if (buf.length < 24 || buf.toString("ascii", 1, 4) !== "PNG") {
    return { width: 0, height: 0 };
  }
  return {
    width: buf.readUInt32BE(16),
    height: buf.readUInt32BE(20),
  };
}
