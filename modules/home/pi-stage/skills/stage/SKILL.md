---
name: stage
description: Background computer-use workflow for testing GUI apps inside QEMU/winvm, Hyprland headless outputs, and macOS background windows without stealing focus.
---

# pi-stage Workflow

Use the `stage_*` tools whenever you need to spin up a GUI app, inspect its rendered state, interact with it, and verify fixes:

1. **Discover targets first**: call `stage_targets` to see whether `qemu` (`winvm`), `hyprland`, or `macos` is active.
2. **Launch in the background**: call `stage_launch` (e.g. `pnpm tauri:dev` on `qemu`, or an app command on `hyprland` / `macos`).
3. **Observe before acting**: call `stage_screenshot` (and `stage_tree` when you want exact control bounding boxes) before clicking.
4. **Act & verify**: perform one logical interaction (`stage_click`, `stage_type`, `stage_key`, `stage_scroll`), then call `stage_screenshot` to confirm the result.
5. **Clean up**: call `stage_stop` when finished testing so background test apps don't linger.
