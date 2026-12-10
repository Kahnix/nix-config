# pi-stage

Background-first, zero-focus-steal computer use for the [Pi coding agent](https://github.com/badlogic/pi-mono).

## Backends

- **`qemu` (`winvm`)** — Connects directly to QEMU's QMP Unix socket (`$XDG_DATA_HOME/winvm/qmp.sock` or `PI_STAGE_QMP_SOCK`). Uses `screendump`, `input-send-event` (`usb-tablet` absolute pointer + QKeyCode keyboard), `winvm gui` / `winvm gui-stop`, and Windows UIAutomation via `winvm exec`. 100% headless, zero host focus stealing.
- **`hyprland`** — Creates a headless output (`hyprctl output create headless`) and launches apps silently onto `workspace name:pi-stage` (`grim` for capture, `ydotool`/`wtype` for input).
- **`macos`** — Captures occluded/background windows via `screencapture -x -o -l <windowId>`, launches apps in the background with `open -g -a`, and inspects UI trees via JXA / System Events Accessibility.

## Install

```bash
pi install ./pi-stage
# or once published:
pi install npm:pi-stage
```
