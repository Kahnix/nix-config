{ inputs, ... }:
let
  version = "1.001";

  fetchOpenMonoNerd =
    pkgs:
    pkgs.fetchurl {
      url = "https://github.com/anomalyco/openmono/releases/download/v${version}/OpenMonoNerd-${version}.zip";
      hash = "sha256-HOQfwJ7BgCROzBwV0B2it1X+SRKMR5ZLiiPnYx3A5mc=";
    };

  fetchOpenMono =
    pkgs:
    pkgs.fetchurl {
      url = "https://github.com/anomalyco/openmono/releases/download/v${version}/OpenMono-${version}.zip";
      hash = "sha256-lDK1CMseeoOSYmFuaWfFjNr88Y0e9tukbRGsNpVjdHc=";
    };

  # OpenMono Nerd (4 styles, 1-cell Nerd Fonts v3.5.1 icons). Used on its own by Nix-on-Droid.
  openmonoNerdPackage =
    pkgs:
    pkgs.runCommandLocal "openmono-nerd-${version}" { nativeBuildInputs = [ pkgs.unzip ]; } ''
      unzip -q ${fetchOpenMonoNerd pkgs} 'OpenMonoNerd-${version}/ttf/*.ttf'
      install -Dm444 -t $out/share/fonts/truetype OpenMonoNerd-${version}/ttf/*.ttf
    '';

  # Installs both OpenMono (90 styles, for editors) and OpenMono Nerd (4 styles, for terminals).
  openmonoPackage =
    pkgs:
    pkgs.runCommandLocal "openmono-${version}" { nativeBuildInputs = [ pkgs.unzip ]; } ''
      unzip -q ${fetchOpenMono pkgs} 'OpenMono-${version}/ttf/*.ttf'
      unzip -q ${fetchOpenMonoNerd pkgs} 'OpenMonoNerd-${version}/ttf/*.ttf'
      install -Dm444 -t $out/share/fonts/truetype \
        OpenMono-${version}/ttf/*.ttf \
        OpenMonoNerd-${version}/ttf/*.ttf
    '';

  # Gruvbox Paper everywhere Stylix reaches; Stylix also themes the Home
  # Manager side through its Home Manager integration.
  stylix =
    { pkgs, lib, ... }:
    {
      stylix = {
        enable = true;
        autoEnable = true;
        polarity = "dark";
        base16Scheme = ./gruvbox-paper.yaml;

        fonts = {
          serif = {
            package = pkgs.noto-fonts;
            name = "Noto Serif";
          };
          sansSerif = {
            package = pkgs.inter;
            name = "Inter";
          };
          # OpenMono (90 styles, for editors) and OpenMono Nerd (4 styles, 1-cell
          # Nerd Fonts v3.5.1 icons, for terminals and status bars).
          monospace = {
            package = openmonoPackage pkgs;
            name = "OpenMono Nerd";
          };
          emoji = {
            # Noto 3D emoji (googlefonts/noto-emoji 3D/fonts), pinned to a commit.
            # Its internal family is "Noto Color Emoji", so the name below is unchanged.
            package = pkgs.runCommandLocal "noto-3d-emoji" { } ''
              install -Dm444 -t $out/share/fonts/truetype ${
                pkgs.fetchurl {
                  url = "https://media.githubusercontent.com/media/googlefonts/noto-emoji/1ffdd21391dd1f25c081fa93a9dea0c7c029442b/3D/fonts/Noto-3D-128.ttf";
                  hash = "sha256-b0MSp8AtDJ3ogJXuZeMg/+kxbS2NVuTFFecYH8pe1Dk=";
                }
              }
            '';
            name = "Noto Color Emoji";
          };
          sizes = {
            applications = 11;
            desktop = 11;
            popups = 11;
            terminal = 9;
          };
        };

        opacity = {
          applications = 1.0;
          desktop = 0.92;
          popups = 0.92;
          terminal = 1.0;
        };
      };

      # Helix only: drop the editor background so the terminal shows through.
      # Stylix derives this from opacity.terminal at normal priority, hence mkForce.
      home-manager.sharedModules = [
        { stylix.targets.helix.transparent = lib.mkForce true; }
        # Let VS Code own workbench.colorTheme instead of Stylix resetting it on rebuild.
        { stylix.targets.vscode.enable = false; }
      ];
    };
in
{
  flake.modules.nixos.theme =
    { pkgs, ... }:
    {
      imports = [
        inputs.stylix.nixosModules.stylix
        stylix
      ];
      # nix-darwin's Stylix has no cursor option.
      stylix.cursor = {
        package = pkgs.bibata-cursors;
        name = "Bibata-Modern-Ice";
        size = 24;
      };
    };
  flake.modules.darwin.theme = {
    imports = [
      inputs.stylix.darwinModules.stylix
      stylix
    ];
  };

  flake.modules.nixOnDroid.theme =
    { lib, pkgs, ... }:
    let
      palette = builtins.listToAttrs (
        lib.filter (x: x != null) (
          map (
            line:
            let
              m = builtins.match "^[[:space:]]*(base0[0-9A-F]):[[:space:]]*\"(#[0-9a-fA-F]{6})\".*" line;
            in
            if m == null then
              null
            else
              {
                name = builtins.elemAt m 0;
                value = builtins.elemAt m 1;
              }
          ) (lib.splitString "\n" (builtins.readFile ./gruvbox-paper.yaml))
        )
      );
      ansi = [
        "base00"
        "base08"
        "base0B"
        "base0A"
        "base0D"
        "base0E"
        "base0C"
        "base05"
        "base03"
        "base08"
        "base0B"
        "base0A"
        "base0D"
        "base0E"
        "base0C"
        "base07"
      ];
    in
    {
      terminal = {
        font = "${openmonoNerdPackage pkgs}/share/fonts/truetype/OpenMonoNerd-Regular.ttf";
        colors = {
          background = palette.base00;
          foreground = palette.base05;
          cursor = palette.base05;
        }
        // builtins.listToAttrs (
          lib.imap0 (i: name: {
            name = "color${toString i}";
            value = palette.${name};
          }) ansi
        );
      };

      android-integration.termux-reload-settings.enable = true;
    };
}
