{ inputs, ... }:
{
  flake.modules.homeManager.dev =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      inherit (pkgs.stdenv.hostPlatform) system;

      # Node mode + keeping node_modules unpruned retains the Pi SDK modules
      # that extensions such as pi-subagents import at runtime.
      piRaw = inputs.llm-agents.packages.${system}.pi;
      piPackage =
        if piRaw ? override then
          (piRaw.override { useBun = false; }).overrideAttrs {
            dontNpmPrune = true;
          }
        else
          piRaw;

      piSettings = {
        theme = "noctalia";
        defaultProvider = "google-ai-ultra";
        defaultModel = "gemini-4-neon";
        hideThinkingBlock = false;
        enableSkillCommands = true;

        # Unpinned package specs so `pi update --extensions` keeps them fresh across hosts.
        packages = [
          # Local Nix-managed background computer-use package (QEMU/winvm, Hyprland, macOS).
          "./packages/pi-stage"

          # Browser control over real Chrome/Chromium via CDP (no Playwright).
          "npm:pi-browser-harness"

          # Core dev workflow (borrowed from wimpysworld/nix-config).
          "npm:context-mode"
          "npm:@tintinweb/pi-subagents"
          "npm:pi-lens"
          {
            source = "npm:typescript";
            extensions = [ ];
            skills = [ ];
            prompts = [ ];
            themes = [ ];
          }
          "npm:@juicesharp/rpiv-ask-user-question"
          "npm:@tintinweb/pi-tasks"
          "npm:@pi-vault/pi-usage"
          "npm:pi-web-access"
          "npm:@narumitw/pi-btw"
          "npm:@narumitw/pi-worktree"
        ];
      };
    in
    {
      home.packages = [
        piPackage
      ]
      ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
        pkgs.grim
        pkgs.wtype
        pkgs.ydotool
      ];

      home.file = {
        ".pi/agent/settings.json" = {
          text = builtins.toJSON piSettings;
          force = true;
        };
        # Mutable out-of-store symlinks so `/footer` in pi (and direct JSON edits)
        # write straight back to the repo without needing a rebuild.
        ".pi/agent/extensions/pi-footer.json" = {
          source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nix-config/modules/home/pi-footer.json";
          force = true;
        };
        ".pi-lens/config.json" = {
          source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nix-config/modules/home/pi-lens.json";
          force = true;
        };
        ".pi/agent/packages/pi-stage" = {
          source = ./pi-stage;
          force = true;
        };
        # Pi Roam's machine mcp.json: pi-stage as a stdio MCP server for sessions on this machine
        # (macOS windows, or Hyprland on the Linux desktop). Rewrites pi-stage's tools as mcp__stage__*.
        ".config/pi/mcp.json" = {
          text = builtins.toJSON {
            mcpServers.stage = {
              command = "${config.home.profileDirectory}/bin/node";
              args = [ "${config.home.homeDirectory}/.pi/agent/packages/pi-stage/src/mcp.ts" ];
              cwd = "${config.home.homeDirectory}/.pi/agent/packages/pi-stage";
              description = "pi-stage: background computer use (macOS windows, Hyprland, QEMU/winvm)";
            };
          };
          force = true;
        };
        # Pi Roam's Browser plugin (local.browser): which Chromium to drive. It only searches Linux /usr/bin paths
        # and ~/.cache/ms-playwright on its own, so name the desktop Chrome here.
        ".config/pi/server/default/local.browser.json" = {
          text = builtins.toJSON {
            executable =
              if pkgs.stdenv.hostPlatform.isDarwin then
                "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
              else
                "${config.home.profileDirectory}/bin/google-chrome";
          };
          force = true;
        };
      };
    };
}
