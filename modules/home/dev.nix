{ inputs, ... }:
{
  # claude-code ships under Anthropic's proprietary licence.
  unfreePackages = [
    "claude-code"
    "antigravity-cli"
    "antigravity"
    "antigravity-ide"
  ];

  flake.modules.homeManager.dev =
    {
      config,
      lib,
      osConfig ? { },
      pkgs,
      ...
    }:
    let
      system = pkgs.stdenv.hostPlatform.system;
      isNixOnDroid = osConfig ? android-integration;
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
          pnpm
          go
          python3
          nixd
          lua-language-server
          sqlite
          tailwindcss-language-server
          # Nightly follows Neovim master (currently 0.13-dev); config lives in
          # ~/.config/nvim (own repo), not managed here. Nix-on-Droid uses the
          # cached nixpkgs build instead of compiling nightly inside proot.
          (if isNixOnDroid then neovim else inputs.neovim-nightly.packages.${system}.default)
          typescript
          typescript-language-server
          vscode-langservers-extracted
          yaml-language-server
          just
          httpie
          xh
          yq
          delta
          nixfmt
          nix-output-monitor
          nvd
          herdr
          claude-code
          opencode
          antigravity-cli
        ])
        ++ lib.optionals (!isNixOnDroid) (
          with pkgs;
          [
            # hc: herdr-app's terminal core. Needed on every machine the desktop
            # app reaches (hc machine add), not only where the app runs.
            # Uncached on aarch64-linux; compiling Rust inside Android proot hits
            # glibc allocator corruption.
            herdr-core
            opencode-desktop
            nil
            bun
            deno
            rustup
            flutter
            redis
            devenv
            hydra-check
            nix-index
            nix-init
            nix-inspect
            nix-melt
            optinix
            nix-search-tv
            nix-tree
            leetcode-cli
          ]
        )
        ++ lib.optionals isNixOnDroid (
          with pkgs;
          [
            # Native Rust toolchain works inside proot without nix-ld (unlike rustup).
            rustc
            cargo
            rustfmt
            clippy
            rust-analyzer
          ]
        )
        ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
          pkgs.gcc
        ]
        ++ lib.optionals (pkgs.stdenv.hostPlatform.isLinux && !isNixOnDroid) (
          with pkgs;
          [
            # Linux FHS wrapper; macOS installs the burp-suite Homebrew cask.
            burpsuite
            wl-clipboard
            herdr-desktop
            # Upstream's `history_stats_button_opens_and_closes_the_dialog`
            # UI test fails in the build sandbox, so skip the check suite.
            (inputs.opencode-hex.packages.${system}.hex.overrideAttrs (_: {
              doCheck = false;
            }))
            # Antigravity app; nixpkgs' `antigravity` is only an alias for
            # antigravity-ide, so the desktop app comes from the flake.
            inputs.antigravity-nix.packages.${system}.google-antigravity
          ]
        );

      # Helix config is generated: ~/.config/helix/{config,languages}.toml are
      # read-only store symlinks, so editor settings live here. Stylix's helix
      # target writes themes/stylix.toml and defines `settings.theme` itself;
      # setting theme here would be a second, conflicting definition.
      config.programs.helix = {
        enable = true;

        # Sets EDITOR and VISUAL to hx.
        defaultEditor = true;

        # hx only finds language servers on PATH, so they are installed beside
        # it rather than fetched by an editor plugin.
        extraPackages =
          (with pkgs; [
            gopls
            golangci-lint
            golangci-lint-langserver
            oxlint
            oxfmt
            # Not wired to any language: a repo that wants it sets
            # `formatter = { command = "prettier", args = ["--stdin-filepath", "%{buffer_name}"] }`
            # in its own .helix/languages.toml.
            prettier
            ruff
            taplo
            markdown-oxide # wikilinks/backlinks for the ~/Notes Obsidian vault
            delve # dlv
          ])
          ++ lib.optionals (!isNixOnDroid) (
            with pkgs;
            [
              clang-tools # clangd
              qt6.qtdeclarative
              lldb # lldb-dap
            ]
          );

        settings = lib.mkMerge [
          {
            editor = {
              scrolloff = 10;
              cursorline = true;
              bufferline = "multiple";
              color-modes = true;
              indent-guides.render = true;
              soft-wrap.enable = true;
              line-number = "relative";
              whitespace = {
                render = {
                  tab = "all";
                  space = "none";
                };
                characters.tab = "→";
              };
              # Pickers show dotfiles.
              file-picker.hidden = true;
              lsp.display-progress-messages = true;
              # hx paints block cursors itself as an inverted cell and hides
              # the terminal cursor, so the terminal's own cursor rendering
              # (animation, blink) only applies to bar/underline shapes.
              cursor-shape.insert = "bar";
            };
            # Ctrl-e: pick a file in yazi, starting at the current buffer, and
            # open it. yazi takes over the terminal, so hx's alternate screen
            # and bracketed paste are re-enabled before redrawing.
            keys.normal.C-e = [
              ":sh rm -f /tmp/hx-yazi-chooser"
              ":insert-output yazi %{buffer_name} --chooser-file=/tmp/hx-yazi-chooser"
              ":insert-output printf '\\033[?1049h\\033[?2004h' > /dev/tty"
              ":open %sh{cat /tmp/hx-yazi-chooser}"
              ":redraw"
            ];
          }
          # WSL has no Stylix, so load the same transparent Gruvbox Paper theme
          # directly instead of Stylix's generated themes/stylix.toml.
          (lib.mkIf (!(config.stylix.enable or false)) { theme = "gruvbox-paper"; })
        ];

        themes = lib.mkIf (!(config.stylix.enable or false)) {
          gruvbox-paper = builtins.fromTOML (builtins.readFile ./gruvbox-paper.toml);
        };

        languages = {
          language-server = {
            # Option completion (programs.git.<tab>) comes from this host's own
            # configuration in the live flake checkout, not a store copy.
            nixd = {
              args = [ "--semantic-tokens=true" ];
              config.nixd =
                let
                  flake = ''(builtins.getFlake "${config.home.homeDirectory}/nix-config")'';
                  system =
                    if pkgs.stdenv.hostPlatform.isDarwin then
                      "${flake}.darwinConfigurations.macbook-pro-m4"
                    else if isNixOnDroid then
                      "${flake}.nixOnDroidConfigurations.magic-v2"
                    else if osConfig.wsl.enable or false then
                      "${flake}.nixosConfigurations.wsl"
                    else
                      "${flake}.nixosConfigurations.nixos";
                  systemOption =
                    if pkgs.stdenv.hostPlatform.isDarwin then
                      "nix-darwin"
                    else if isNixOnDroid then
                      "nix-on-droid"
                    else
                      "nixos";
                  hmExpr =
                    if isNixOnDroid then
                      "${system}.options.home-manager.config.type.getSubOptions [ ]"
                    else
                      "${system}.options.home-manager.users.type.getSubOptions [ ]";
                in
                {
                  formatting.command = [ "nixfmt" ];
                  nixpkgs.expr = "import ${flake}.inputs.nixpkgs { }";
                  options = {
                    ${systemOption}.expr = "${system}.options";
                    home-manager.expr = hmExpr;
                  };
                };
            };
            clangd.args = [
              "--background-index"
              "--clang-tidy"
              "--header-insertion=never"
            ];
            # vscode-json-language-server ships no schema catalog, so tsconfig
            # gets no completion/hover until a schema is mapped to the file name.
            vscode-json-language-server.config.json = {
              validate.enable = true;
              schemas = [
                {
                  fileMatch = [
                    "tsconfig.json"
                    "tsconfig.*.json"
                  ];
                  url = "https://json.schemastore.org/tsconfig.json";
                }
              ];
            };
            oxlint = {
              command = "oxlint";
              args = [ "--lsp" ];
            };
            oxfmt = {
              command = "oxfmt";
              args = [ "--lsp" ];
            };
          };

          language = [
            {
              name = "nix";
              language-servers = [ "nixd" ];
              auto-format = true; # nixd runs nixfmt
            }
            # Helix's defaults list servers that are not installed on purpose
            # (nil beside nixd, marksman beside markdown-oxide, and so on); a
            # missing binary fails on every buffer, so name one server each.
            {
              name = "markdown";
              language-servers = [ "markdown-oxide" ];
            }
            {
              name = "python";
              language-servers = [ "ruff" ];
            }
            {
              name = "toml";
              language-servers = [ "taplo" ];
            }
            {
              name = "yaml";
              language-servers = [ "yaml-language-server" ];
            }
            {
              name = "html";
              language-servers = [ "vscode-html-language-server" ];
            }
          ]
          # oxlint adds diagnostics and fixes beside typescript-language-server;
          # oxfmt owns formatting, so tsserver's formatter is switched off.
          ++
            map
              (name: {
                inherit name;
                auto-format = true;
                language-servers = [
                  {
                    name = "typescript-language-server";
                    except-features = [ "format" ];
                  }
                  "oxlint"
                  {
                    name = "oxfmt";
                    only-features = [ "format" ];
                  }
                ];
              })
              [
                "javascript"
                "jsx"
                "typescript"
                "tsx"
              ];
        };
      };

      # leetcode-cli: `leetcode edit <id>` writes solutions into
      # ~/Documents/learning/leetcode (cache stays in ~/.leetcode). Cookies are
      # left empty so it reads them from Chrome; LEETCODE_SESSION and
      # LEETCODE_CSRF env vars override that. $EDITOR (hx) overrides `editor`.
      # Read-only symlink: `leetcode edit -l <lang>` would try to rewrite it.
      config.home.file.".leetcode/leetcode.toml" = lib.mkIf (!isNixOnDroid) {
        source = (pkgs.formats.toml { }).generate "leetcode.toml" {
          code = {
            editor = "hx";
            lang = "typescript";
            comment_problem_desc = true;
            comment_leading = "//";
            test = true;
          };
          cookies = {
            csrf = "";
            session = "";
            site = "leetcode.com";
          };
          storage = {
            root = "~/.leetcode";
            code = "${config.home.homeDirectory}/Documents/learning/leetcode";
            scripts = "scripts";
          };
        };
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
