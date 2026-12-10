{ inputs, ... }:
{
  flake.modules.homeManager.dev =
    {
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
        defaultModel = "gemini-4-hydrogen";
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
          "git:github.com/nicobailon/pi-mcp-adapter"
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
          "npm:@heyhuynhgiabuu/pi-pretty"
          "npm:pi-footer"
          "npm:@marckrenn/pi-sub-core"
          "npm:pi-web-access"
        ];
      };
      piFooterConfig = {
        version = 1;
        enabled = true;
        preset = "powerline";
        iconMode = "nerd";
      };
    in
    {
      home.packages =
        [ piPackage ]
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
        ".pi/agent/extensions/pi-footer.json" = {
          text = builtins.toJSON piFooterConfig;
          force = true;
        };
        ".pi/agent/packages/pi-stage" = {
          source = ./pi-stage;
          force = true;
        };
      };
    };
}
