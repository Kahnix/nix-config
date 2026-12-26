{ config, inputs, ... }:
let
  inherit (config) mkNixdConfig;
in
{
  # claude-code ships under Anthropic's proprietary licence.
  unfreePackages = [
    "burpsuite"
    "claude-code"
    "antigravity-cli"
    "antigravity"
    "antigravity-ide"
    "vibe-desktop"
  ];

  # Desktop GUI developer tools (attached on NixOS desktop and macOS, not WSL).
  flake.modules.homeManager.dev-gui =
    { lib, pkgs, ... }:
    let
      system = pkgs.stdenv.hostPlatform.system;
    in
    {
      home.packages = [
        inputs.llm-agents.packages.${system}.opencode2-desktop
        pkgs.vibe-desktop
      ]
      ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux (
        with pkgs;
        [
          # Linux FHS wrapper; macOS installs the burp-suite Homebrew cask.
          burpsuite
          remmina
          herdr-desktop
          # Antigravity app; nixpkgs' `antigravity` is only an alias for
          # antigravity-ide, so the desktop app comes from the flake.
          inputs.antigravity-nix.packages.${system}.google-antigravity
        ]
      );
    };

  flake.modules.homeManager.dev =
    {
      config,
      lib,
      osConfig,
      pkgs,
      ...
    }:
    let
      system = pkgs.stdenv.hostPlatform.system;
    in
    {
      config.home.packages =
        (with pkgs; [
          tree-sitter
          git-lfs
          btop
          ripgrep
          fd
          jq
          bat
          unzip
          tree
          nodejs
          nil
          pnpm
          bun
          deno
          go
          rustup
          python3
          flutter
          nixd
          lua-language-server
          redis
          sqlite
          tailwindcss-language-server
          # Nightly follows Neovim master (currently 0.13-dev); config lives in
          # ~/.config/nvim (own repo), not managed here.
          inputs.neovim-nightly.packages.${system}.default
          # Linters, formatters, and debuggers expected on PATH by Neovim or CLI
          # workflows (not managed by Mason's ensure_installed).
          golangci-lint
          delve
          oxlint
          oxfmt
          ruff
          taplo
          typescript
          typescript-language-server
          vscode-langservers-extracted
          yaml-language-server
          just
          httpie
          xh
          yq
          delta
          devenv
          nixfmt
          hydra-check
          nix-index
          nix-init
          nix-inspect
          nix-melt
          optinix
          nix-output-monitor
          nix-search-tv
          nix-tree
          leetcode-cli
          nvd
          herdr
          # hc: herdr-app's terminal core. Needed on every machine the desktop
          # app reaches (hc machine add), not only where the app runs.
          herdr-core
          claude-code
          # Track latest upstream opencode (2.5.1+ for Google AI Ultra login)
          # via numtide/llm-agents.nix + cache.numtide.com instead of nixpkgs.
          inputs.llm-agents.packages.${system}.mistral-vibe
          inputs.llm-agents.packages.${system}.opencode
          inputs.antigravity-nix.packages.${system}.google-antigravity-cli
        ])
        ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux (
          with pkgs;
          [
            gcc
            # Clipboard utilities for CLI tools (e.g. agy): wl-clipboard on
            # Wayland and xclip as X11/Xwayland fallback when WAYLAND_DISPLAY
            # is unset (such as shells started remotely or before Hyprland).
            wl-clipboard
            xclip
          ]
        );

      config.home.sessionVariables = {
        EDITOR = "nvim";
        VISUAL = "nvim";
      };

      # Stylix supplies gui.theme; lazygit reads this same config.
      config.programs.lazygit = {
        enable = true;
        settings = {
          gui.nerdFontsVersion = "3";
          git.diffRenderers = [
            { command = "delta --{{colorScheme}} --paging=never "; }
          ];
        };
      };

      # Rex (the macOS terminal multiplexer app) keeps its palette in its own
      # GUI theme store, so Stylix cannot write it. Settings > Theme > Import
      # Theme File reads a Ghostty theme: this one, generated from the same
      # base16 colors, with every value '#'-prefixed because Rex parses hex
      # as "#RRGGBB" or "RRGGBB". Import once; Rex then owns the palette.
      config.home.file.".config/rex/stylix.ghostty" = lib.mkIf (config.stylix.enable or false) {
        text =
          let
            c = config.lib.stylix.colors.withHashtag;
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
          ''
            background = ${c.base00}
            foreground = ${c.base05}
            cursor-color = ${c.base05}
            selection-background = ${c.base02}
            selection-foreground = ${c.base05}
          ''
          + lib.concatStrings (lib.imap0 (i: name: "palette = ${toString i}=${c.${name}}\n") ansi);
      };

      # Generated git credential helper tracks the current gh store path,
      # unlike `gh auth setup-git`, which pins one that gets garbage-collected.
      config.programs.gh = {
        enable = true;
        settings.aliases.co = "pr checkout";
      };
    };
}
