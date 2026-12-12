{ config, ... }:
let
  inherit (config) mkNixdConfig;
in
{
  unfreePackages = [ "vscode" ];

  # Vanilla VS Code beside Helix (hx stays EDITOR). Desktop hosts only (dev-gui).
  flake.modules.homeManager.dev-gui =
    {
      config,
      osConfig,
      pkgs,
      ...
    }:
    {
      programs.vscode = {
        enable = true;

        # Chromium/Electron only auto-detects gnome-keyring under GNOME/XFCE;
        # on Hyprland it falls back to "basic" unless told explicitly.
        package =
          if pkgs.stdenv.hostPlatform.isLinux then
            pkgs.vscode.override {
              commandLineArgs = "--password-store=gnome-libsecret";
            }
          else
            pkgs.vscode;

        # Extensions live in VS Code's marketplace / Settings Sync rather than
        # Nix (except Stylix's theme extension) to avoid duplicate versions and
        # let VS Code manage updates directly.
        mutableExtensionsDir = true;

        profiles.default = {
          enableUpdateCheck = false;
          enableExtensionUpdateCheck = true;

          # Writable settings.json: Home Manager merges only the Nix-managed keys
          # below (plus Stylix theme & fonts) on rebuild, leaving icon themes and
          # every other UI preference free to change in VS Code.
          mutableUserSettings = true;

          # Stylix's vscode target is disabled above so workbench.colorTheme stays
          # user-managed; keep the system fonts pinned here.
          userSettings = {
            "editor.fontFamily" = "BerkeleyMono Nerd Font Mono";
            "editor.fontSize" = 12;
            "terminal.integrated.fontFamily" = "BerkeleyMono Nerd Font Mono";
            "terminal.integrated.fontSize" = 12;
            "chat.editor.fontFamily" = "BerkeleyMono Nerd Font Mono";
            "debug.console.fontFamily" = "BerkeleyMono Nerd Font Mono";
            "editor.inlayHints.fontFamily" = "BerkeleyMono Nerd Font Mono";
            "editor.inlineSuggest.fontFamily" = "BerkeleyMono Nerd Font Mono";
            "scm.inputFontFamily" = "BerkeleyMono Nerd Font Mono";
            "chat.fontFamily" = "Inter";
            "markdown.preview.fontFamily" = "Inter";

            "eslint.workingDirectories" = [ { mode = "auto"; } ];
            # Only run oxlint in repos with an oxlint config so it stays quiet in
            # ESLint repos (e.g. LoungeMatch).
            "oxc.requireConfig" = true;

            "nix.enableLanguageServer" = true;
            "nix.serverPath" = "nixd";
            # nix.formatterPath is ignored when nix.enableLanguageServer is true;
            # nixd owns both formatting and flake/HM option completion here.
            "nix.serverSettings".nixd = mkNixdConfig { inherit config osConfig pkgs; };

            "telemetry.telemetryLevel" = "off";
          };
        };
      };
    };
}
