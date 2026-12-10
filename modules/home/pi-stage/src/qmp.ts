import net from "node:net";

interface QmpResponse {
  return?: unknown;
  error?: { class: string; desc: string };
  QMP?: unknown;
  event?: string;
}

/**
 * Minimal zero-dependency QEMU Machine Protocol (QMP) client over a Unix socket.
 * Opens a fresh connection per command batch so QEMU never holds stale sessions.
 */
export async function withQmp<T>(
  socketPath: string,
  fn: (send: (execute: string, args?: Record<string, unknown>) => Promise<unknown>) => Promise<T>,
  timeoutMs = 10_000,
): Promise<T> {
  return new Promise<T>((resolve, reject) => {
    const socket = net.createConnection(socketPath);
    let buffer = "";
    let settled = false;
    let queue: Array<{
      resolve: (v: unknown) => void;
      reject: (e: Error) => void;
    }> = [];
    let greeted = false;

    const timer = setTimeout(() => {
      fail(new Error(`QMP timeout after ${timeoutMs}ms on ${socketPath}`));
    }, timeoutMs);

    const fail = (err: Error) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      socket.destroy();
      for (const item of queue) item.reject(err);
      queue = [];
      reject(err);
    };

    const send = (execute: string, args?: Record<string, unknown>): Promise<unknown> =>
      new Promise((res, rej) => {
        queue.push({ resolve: res, reject: rej });
        const payload = args ? { execute, arguments: args } : { execute };
        socket.write(`${JSON.stringify(payload)}\n`);
      });

    socket.on("error", (err) => fail(err));

    socket.on("data", (chunk) => {
      buffer += chunk.toString("utf8");
      let nl = buffer.indexOf("\n");
      while (nl !== -1) {
        const line = buffer.slice(0, nl).trim();
        buffer = buffer.slice(nl + 1);
        nl = buffer.indexOf("\n");
        if (!line) continue;

        let msg: QmpResponse;
        try {
          msg = JSON.parse(line) as QmpResponse;
        } catch {
          continue;
        }

        if (msg.QMP && !greeted) {
          greeted = true;
          void (async () => {
            try {
              await send("qmp_capabilities");
              const result = await fn(send);
              if (!settled) {
                settled = true;
                clearTimeout(timer);
                socket.end();
                resolve(result);
              }
            } catch (err) {
              fail(err instanceof Error ? err : new Error(String(err)));
            }
          })();
          continue;
        }

        if (msg.event) continue;

        const next = queue.shift();
        if (!next) continue;
        if (msg.error) {
          next.reject(new Error(`QMP ${msg.error.class}: ${msg.error.desc}`));
        } else {
          next.resolve(msg.return);
        }
      }
    });
  });
}

const KEY_ALIASES: Record<string, string> = {
  enter: "ret",
  return: "ret",
  esc: "esc",
  escape: "esc",
  tab: "tab",
  space: "spc",
  backspace: "backspace",
  bs: "backspace",
  delete: "delete",
  del: "delete",
  insert: "insert",
  home: "home",
  end: "end",
  pageup: "pgup",
  pgup: "pgup",
  pagedown: "pgdn",
  pgdn: "pgdn",
  up: "up",
  down: "down",
  left: "left",
  right: "right",
  ctrl: "ctrl",
  control: "ctrl",
  alt: "alt",
  shift: "shift",
  meta: "meta_l",
  super: "meta_l",
  win: "meta_l",
  cmd: "meta_l",
  "-": "minus",
  "=": "equal",
  "[": "bracket_left",
  "]": "bracket_right",
  "\\": "backslash",
  ";": "semicolon",
  "'": "apostrophe",
  "`": "grave_accent",
  ",": "comma",
  ".": "dot",
  "/": "slash",
};

const SHIFTED_CHARS: Record<string, string> = {
  "!": "1",
  "@": "2",
  "#": "3",
  $: "4",
  "%": "5",
  "^": "6",
  "&": "7",
  "*": "8",
  "(": "9",
  ")": "0",
  _: "minus",
  "+": "equal",
  "{": "bracket_left",
  "}": "bracket_right",
  "|": "backslash",
  ":": "semicolon",
  '"': "apostrophe",
  "~": "grave_accent",
  "<": "comma",
  ">": "dot",
  "?": "slash",
};

export function toQKeyCode(raw: string): string {
  const lower = raw.toLowerCase();
  if (KEY_ALIASES[lower]) return KEY_ALIASES[lower];
  if (/^[a-z0-9]$/.test(lower)) return lower;
  if (/^f([1-9]|1[0-2])$/.test(lower)) return lower;
  return lower;
}

export function charToQmpKeyEvents(ch: string): Array<Record<string, unknown>> {
  if (ch === "\n" || ch === "\r") {
    return keyPulse("ret");
  }
  if (ch === "\t") {
    return keyPulse("tab");
  }
  if (ch === " ") {
    return keyPulse("spc");
  }
  if (/^[A-Z]$/.test(ch)) {
    return shiftedKeyPulse(ch.toLowerCase());
  }
  if (SHIFTED_CHARS[ch]) {
    return shiftedKeyPulse(SHIFTED_CHARS[ch]);
  }
  return keyPulse(toQKeyCode(ch));
}

export function keyEvent(qcode: string, down: boolean): Record<string, unknown> {
  return {
    type: "key",
    data: { key: { type: "qcode", data: qcode }, down },
  };
}

function keyPulse(qcode: string): Array<Record<string, unknown>> {
  return [keyEvent(qcode, true), keyEvent(qcode, false)];
}

function shiftedKeyPulse(qcode: string): Array<Record<string, unknown>> {
  return [
    keyEvent("shift", true),
    keyEvent(qcode, true),
    keyEvent(qcode, false),
    keyEvent("shift", false),
  ];
}
