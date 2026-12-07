{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  pack =
    skillsDir: names:
    builtins.listToAttrs (
      map (name: {
        name = ".agents/skills/${name}";
        value = {
          source = "${skillsDir}/${name}";
          force = true;
        };
      }) names
    );

  herdr = pkgs.stdenvNoCC.mkDerivation {
    pname = "herdr";
    version = "0.9.5";
    src = pkgs.fetchurl {
      url = "https://github.com/herdrdev/herdr/releases/download/v0.9.5/herdr-linux-aarch64";
      hash = "sha256-F9dTby2lCFlSNoDvJ53/ysjkojX05G/o2mwuxEFBiXw=";
    };
    dontUnpack = true;
    installPhase = ''
      install -Dm755 "$src" "$out/bin/herdr"
    '';
  };

  antigravity-cli = pkgs.stdenvNoCC.mkDerivation {
    pname = "antigravity-cli";
    version = "1.5.21";
    src = pkgs.fetchurl {
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.21-5949881047711744/linux-arm/cli_linux_arm64.tar.gz";
      hash = "sha512-H2844tSBYYAHbpKhlDvsgC3QYDEdZlxHcB/MnOESvaooKqgvO1sH/KVvzjW8Br47Wy/C2rwXurOKyqA1gdsMhg==";
    };
    sourceRoot = ".";
    nativeBuildInputs = [ pkgs.autoPatchelfHook ];
    dontConfigure = true;
    dontBuild = true;
    installPhase = ''
      install -Dm755 antigravity "$out/bin/agy"
    '';
  };

  aiSkillsSync = pkgs.writeShellApplication {
    name = "ai-skills-sync";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      home="''${1:-$HOME}"
      root="$home/.agents/skills"
      targets=(
        "$home/.claude/skills"
        "$home/.gemini/config/skills"
      )

      if [ ! -d "$root" ]; then
        echo "ai-skills-sync: $root does not exist, nothing to link" >&2
        exit 0
      fi

      for target in "''${targets[@]}"; do
        mkdir -p "$target"
        for src in "$root"/*; do
          [ -d "$src" ] || continue
          name="$(basename "$src")"
          dest="$target/$name"
          if [ -L "$dest" ]; then
            ln -sfn "$src" "$dest"
          elif [ -e "$dest" ]; then
            echo "ai-skills-sync: $dest is not a symlink, leaving it alone" >&2
          else
            ln -s "$src" "$dest"
          fi
        done

        for dest in "$target"/*; do
          [ -L "$dest" ] || continue
          case "$(readlink "$dest")" in
            "$root"/*) [ -e "$dest" ] || rm -f "$dest" ;;
          esac
        done
      done
    '';
  };
in
{
  imports = [ inputs.rex.homeManagerModules.default ];

  home.stateVersion = "25.11";
  programs.home-manager.enable = true;

  home.sessionPath = [ "${config.home.homeDirectory}/.local/bin" ];

  home.packages = with pkgs; [
    # Core CLI & multiplexer
    tree-sitter
    git-lfs
    btop
    ripgrep
    fd
    jq
    bat
    eza
    unzip
    tree
    just
    httpie
    xh
    yq
    delta
    herdr
    neovim

    # Nix & appsec CLI
    nixd
    nixfmt
    nix-output-monitor
    nvd
    ast-grep
    nuclei
    ffuf

    # Languages & runtimes (native nixpkgs Rust works in proot without nix-ld)
    nodejs
    pnpm
    typescript
    typescript-language-server
    vscode-langservers-extracted
    yaml-language-server
    tailwindcss-language-server
    lua-language-server
    go
    python3
    rustc
    cargo
    rustfmt
    clippy
    rust-analyzer
    gcc
    sqlite

    # AI agents & skills helper
    antigravity-cli
    claude-code
    opencode
    aiSkillsSync
  ];

  # Shared AI skills synced into ~/.claude/skills and ~/.gemini/config/skills.
  home.file =
    pack "${inputs.ponytail}/skills" [
      "ponytail"
      "ponytail-audit"
      "ponytail-debt"
      "ponytail-gain"
      "ponytail-help"
      "ponytail-review"
    ]
    // pack "${inputs.cloudflare-skills}/skills" [
      "agents-sdk"
      "cloudflare"
      "cloudflare-email-service"
      "cloudflare-one"
      "cloudflare-one-migrations"
      "durable-objects"
      "turnstile-spin"
      "web-perf"
      "workers-best-practices"
      "wrangler"
    ]
    // pack "${inputs.supabase-skills}/skills" [
      "supabase"
      "supabase-postgres-best-practices"
    ]
    // pack "${inputs.janestreet-skills}" [
      "socratic-tutor"
    ]
    // pack "${inputs.anti-slop}/skills" [
      "install-anti-slop"
    ]
    // {
      ".agents/skills/design-taste-frontend" = {
        source = "${inputs.taste-skill}/skills/taste-skill";
        force = true;
      };
    };

  home.activation.aiSkills = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run ${aiSkillsSync}/bin/ai-skills-sync ${lib.escapeShellArg config.home.homeDirectory}
  '';

  programs.bash = {
    enable = true;
    initExtra = ''
      if [[ $(${pkgs.procps}/bin/ps --no-header --pid=$PPID --format=comm 2>/dev/null) != "fish" && -z ''${BASH_EXECUTION_STRING:-} ]]; then
        shopt -q login_shell && LOGIN_OPTION='--login' || LOGIN_OPTION=""
        exec ${pkgs.fish}/bin/fish $LOGIN_OPTION
      fi
    '';
  };

  programs.git = {
    enable = true;
    settings.user = {
      name = "kahnix";
      email = "kacperdev@gmail.com";
    };
  };

  programs.gh = {
    enable = true;
    settings.aliases.co = "pr checkout";
  };

  programs.lazygit = {
    enable = true;
    settings.git.diffRenderers = [
      { command = "delta --{{colorScheme}} --paging=never "; }
    ];
  };

  programs.fish = {
    enable = true;
    interactiveShellInit = ''
      set -g fish_greeting
    '';
    shellAliases = {
      ll = "eza -la";
      gs = "git status";
      lg = "lazygit";
      bt = "btop";
      rebuild = "nix-on-droid switch --flake ~/nix-config/droid#magic-v2";
    };
  };

  programs.starship = {
    enable = true;
    enableFishIntegration = true;
    enableZshIntegration = false;
    settings = {
      command_timeout = 3000;
      scan_timeout = 50;
      format = "$all$username$hostname$directory";
      character = {
        success_symbol = "[➜](bold green) ";
        error_symbol = "[×](bold red) ";
      };
    };
  };

  programs.fzf = {
    enable = true;
    enableFishIntegration = true;
    enableZshIntegration = false;
    defaultCommand = "fd --type f --hidden --follow --exclude .git";
    defaultOptions = [
      "--height 40%"
      "--layout=reverse"
      "--border"
    ];
    fileWidgetOptions = [ "--preview 'bat --style=numbers --color=always --line-range :200 {}'" ];
    fileWidgetCommand = "fd --type f --hidden --follow --exclude .git";
    changeDirWidgetOptions = [ "--preview 'eza --tree --level=2 --color=always {}'" ];
    changeDirWidgetCommand = "fd --type d --hidden --follow --exclude .git";
  };

  programs.zoxide = {
    enable = true;
    enableFishIntegration = true;
    enableNushellIntegration = false;
    enableZshIntegration = false;
  };

  programs.direnv = {
    enable = true;
    enableZshIntegration = false;
    silent = true;
    nix-direnv.enable = true;
  };

  programs.yazi = {
    enable = true;
    enableFishIntegration = true;
    extraPackages = with pkgs; [
      _7zz
      ffmpeg
      exiftool
      file
      imagemagick
      poppler-utils
    ];
    settings = {
      mgr = {
        show_hidden = true;
        sort_dir_first = true;
      };
      opener.edit = [
        {
          run = "hx %s";
          block = true;
          desc = "Helix";
        }
      ];
    };
  };

  programs.rex = {
    enable = true;
    sshGuard = false;
  };

  programs.helix = {
    enable = true;
    defaultEditor = true;

    extraPackages = with pkgs; [
      gopls
      golangci-lint
      golangci-lint-langserver
      oxlint
      prettier
      ruff
      taplo
      markdown-oxide
      delve
    ];

    settings = {
      theme = "gruvbox-paper";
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
        file-picker.hidden = true;
        lsp.display-progress-messages = true;
        cursor-shape.insert = "bar";
      };
      keys.normal.C-e = [
        ":sh rm -f /tmp/hx-yazi-chooser"
        ":insert-output yazi %{buffer_name} --chooser-file=/tmp/hx-yazi-chooser"
        ":insert-output printf '\\033[?1049h\\033[?2004h' > /dev/tty"
        ":open %sh{cat /tmp/hx-yazi-chooser}"
        ":redraw"
      ];
    };

    themes.gruvbox-paper = builtins.fromTOML (builtins.readFile ./gruvbox-paper.toml);

    languages = {
      language-server = {
        nixd = {
          args = [ "--semantic-tokens=true" ];
          config.nixd =
            let
              flake = ''(builtins.getFlake "${config.home.homeDirectory}/nix-config/droid")'';
              system = "${flake}.nixOnDroidConfigurations.magic-v2";
            in
            {
              formatting.command = [ "nixfmt" ];
              nixpkgs.expr = "import ${flake}.inputs.nixpkgs { }";
              options = {
                nix-on-droid.expr = "${system}.options";
                home-manager.expr = "${system}.options.home-manager.config.type.getSubOptions [ ]";
              };
            };
        };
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
      };

      language = [
        {
          name = "nix";
          language-servers = [ "nixd" ];
          auto-format = true;
        }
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
      ++
        map
          (name: {
            inherit name;
            auto-format = true;
            language-servers = [
              "typescript-language-server"
              "oxlint"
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
}
