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

  repoRoot = "${config.home.homeDirectory}/nix-config";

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

  # Static musl release binary so PTY allocation avoids glibc >= 2.42 under proot.
  herdr-core = pkgs.stdenvNoCC.mkDerivation {
    pname = "herdr-core";
    version = "0.1.23";
    src = pkgs.fetchurl {
      url = "https://releases.herdr.dev/core/0.1.23/herdr-core-linux-aarch64.tar.gz";
      sha256 = "7ea2d4a3ed1d5b8b93331f72666aabf6e219dc73c1791a84ab4ff4a6ef93483d";
    };
    sourceRoot = ".";
    installPhase = ''
      install -Dm755 herdr-core "$out/bin/herdr-core"
      ln -s herdr-core "$out/bin/hc"
    '';
  };

  # Prebuilt aarch64 release patched against droid's glibc 2.40 (max symbol GLIBC_2.39).
  tack = pkgs.stdenvNoCC.mkDerivation {
    pname = "tack";
    version = "2.0.0";
    src = pkgs.fetchurl {
      url = "https://github.com/manic-systems/tack/releases/download/v2.0.0/tack-linux-arm64";
      sha256 = "8ff697dad2faacf151a6184b99c4f07df6c0e39866b10661b70fa3efb9f1d1b8";
    };
    dontUnpack = true;
    nativeBuildInputs = [ pkgs.autoPatchelfHook ];
    buildInputs = [
      pkgs.stdenv.cc.cc.lib
      pkgs.zstd
    ];
    installPhase = ''
      install -Dm755 "$src" "$out/bin/tack"
    '';
  };

  antigravity-cli = pkgs.stdenvNoCC.mkDerivation {
    pname = "antigravity-cli";
    version = "1.5.31";
    src = pkgs.fetchurl {
      url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.31-6688508300099584/linux-arm/cli_linux_arm64.tar.gz";
      sha512 = "1d9356f01104f43ad851009ad0afd28edf909fe8e3d217469714841a44e38f788617468fa46990b95a53d3e56b7fe3602b76dc8781364215ddd6d498cd1527b9";
    };
    sourceRoot = ".";
    nativeBuildInputs = [ pkgs.autoPatchelfHook ];
    dontConfigure = true;
    dontBuild = true;
    installPhase = ''
      install -Dm755 antigravity "$out/bin/agy"
    '';
  };

  # Built in Node mode against droid's glibc-2.40 nodejs so PTYs work under proot,
  # keeping node_modules unpruned for Pi extensions (matches modules/home/pi.nix).
  pi =
    (pkgs.callPackage "${inputs.llm-agents}/packages/pi/package.nix" {
      useBun = false;
      bun = null;
      formatelf = null;
      libxcb = null;
      rcodesign = null;
      mkUpdater = _: null;
      versionCheckHomeHook = null;
      # nixos-25.11's prefetch-npm-deps-0.1.0 hashes the cache differently from
      # nixos-unstable's prefetch-npm-deps used by llm-agents.
      buildNpmPackage =
        args:
        pkgs.buildNpmPackage (
          args
          // {
            npmDepsHash = "sha256-UNTC9EvclHZuMQ6pehqukeXWf1eCq2nfnHJPA/QVjdo=";
          }
        );
    }).overrideAttrs
      (old: {
        nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkgs.makeWrapper ];
        dontNpmPrune = true;
        doInstallCheck = false;
      });

  piSettings = {
    theme = "noctalia";
    defaultProvider = "google-ai-ultra";
    defaultModel = "gemini-4-neon";
    hideThinkingBlock = false;
    enableSkillCommands = true;

    packages = [
      "./packages/pi-stage"
      "npm:pi-browser-harness"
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

  home.sessionVariables = {
    EDITOR = "nvim";
    VISUAL = "nvim";
  };

  home.packages = with pkgs; [
    # Core CLI & multiplexers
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
    gnumake
    httpie
    xh
    yq
    delta
    herdr
    herdr-core
    tack
    neovim

    # Nix & appsec CLI
    nixd
    nixfmt
    nix-output-monitor
    nvd
    ast-grep
    nuclei
    ffuf

    # Languages, LSPs, formatters & linters (provided natively so Neovim doesn't rely on Mason)
    nodejs
    pnpm
    typescript
    typescript-language-server
    vtsls
    vscode-langservers-extracted
    yaml-language-server
    tailwindcss-language-server
    lua-language-server
    stylua
    clang-tools
    go
    gopls
    gotools
    gofumpt
    golangci-lint
    delve
    python3
    ruff
    taplo
    oxlint
    prettier
    markdownlint-cli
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
    pi
    aiSkillsSync
  ];

  # Shared AI skills synced into ~/.claude/skills and ~/.gemini/config/skills,
  # plus Pi settings and mutable symlinks shared with modules/home/.
  home.file =
    pack "${inputs.ponytail}/skills" [
      "ponytail"
      "ponytail-audit"
      "ponytail-review"
    ]
    // pack "${inputs.cloudflare-skills}/skills" [
      "cloudflare"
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
    // pack "${inputs.pytholic-skills}" [
      "guided-implementation"
    ]
    // {
      ".agents/skills/design-taste-frontend" = {
        source = "${inputs.taste-skill}/skills/taste-skill";
        force = true;
      };
      ".agents/skills/polya-coach" = {
        source = config.lib.file.mkOutOfStoreSymlink "${repoRoot}/modules/home/skills/polya-coach";
        force = true;
      };
      ".agents/skills/rex" = {
        source = config.lib.file.mkOutOfStoreSymlink "${repoRoot}/modules/home/skills/rex";
        force = true;
      };
      ".agents/skills/stage" = {
        source = config.lib.file.mkOutOfStoreSymlink "${repoRoot}/modules/home/pi-stage/skills/stage";
        force = true;
      };

      ".pi/agent/settings.json" = {
        text = builtins.toJSON piSettings;
        force = true;
      };
      ".pi/agent/extensions/pi-footer.json" = {
        source = config.lib.file.mkOutOfStoreSymlink "${repoRoot}/modules/home/pi-footer.json";
        force = true;
      };
      ".pi-lens/config.json" = {
        source = config.lib.file.mkOutOfStoreSymlink "${repoRoot}/modules/home/pi-lens.json";
        force = true;
      };
      ".pi/agent/packages/pi-stage" = {
        source = config.lib.file.mkOutOfStoreSymlink "${repoRoot}/modules/home/pi-stage";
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
          run = "nvim %s";
          block = true;
          desc = "Neovim";
        }
      ];
    };
  };

  programs.rex = {
    enable = true;
    sshGuard = false;
  };
}
