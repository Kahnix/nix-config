{
  config,
  inputs,
  pkgs,
  ...
}:
let
  port = 8022;
  homeDir = config.user.home;
  sshdDir = "${homeDir}/.local/share/sshd";
  hostKey = "${sshdDir}/ssh_host_ed25519_key";
  pidFile = "${sshdDir}/sshd.pid";
  authKeys = "${homeDir}/.ssh/authorized_keys";

  sshdConfig = pkgs.writeText "sshd_config" ''
    Port ${toString port}
    HostKey ${hostKey}
    PidFile ${pidFile}
    AuthorizedKeysFile ${authKeys}
    PasswordAuthentication no
    KbdInteractiveAuthentication no
    PubkeyAuthentication yes
    UsePAM no
    StrictModes no
    Subsystem sftp internal-sftp
    SetEnv PATH=${homeDir}/.nix-profile/bin:/usr/bin:/bin LANG=en_US.UTF-8 LOCALE_ARCHIVE=${pkgs.glibcLocales}/lib/locale/locale-archive
  '';

  sshdStart = pkgs.writeShellApplication {
    name = "sshd-start";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      mkdir -p "${sshdDir}" "${homeDir}/.ssh"
      chmod 700 "${homeDir}/.ssh"

      if [ ! -f "${hostKey}" ]; then
        echo "Generating SSH host key in ${sshdDir}..."
        "${pkgs.openssh}/bin/ssh-keygen" -t ed25519 -f "${hostKey}" -N ""
      fi

      if [ ! -s "${authKeys}" ]; then
        echo "warning: ${authKeys} is missing or empty; public-key logins will fail" >&2
      fi

      if [ -f "${pidFile}" ]; then
        pid="$(cat "${pidFile}")"
        if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
          echo "sshd already running on port ${toString port} (pid $pid)"
          exit 0
        fi
        rm -f "${pidFile}"
      fi

      if [ "''${1:-}" = "-f" ] || [ "''${1:-}" = "--foreground" ]; then
        exec "${pkgs.openssh}/bin/sshd" -f "${sshdConfig}" -D -e
      fi

      "${pkgs.openssh}/bin/sshd" -f "${sshdConfig}"
      echo "sshd listening on port ${toString port}"
    '';
  };

  sshdStop = pkgs.writeShellApplication {
    name = "sshd-stop";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      if [ ! -f "${pidFile}" ]; then
        echo "sshd is not running"
        exit 0
      fi

      pid="$(cat "${pidFile}")"
      if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
        kill "$pid"
        echo "stopped sshd (pid $pid)"
      else
        echo "sshd is not running (removed stale pidfile)"
      fi
      rm -f "${pidFile}"
    '';
  };

  termuxProperties = pkgs.writeText "termux.properties" ''
    use-black-ui = true
    bell-character = ignore
    extra-keys = [['ESC','/','-','HOME','UP','END','PGUP'],['TAB','CTRL','ALT','LEFT','DOWN','RIGHT','PGDN']]
  '';
  termuxDir = "${homeDir}/.termux";
in
{
  time.timeZone = "Europe/Warsaw";

  nix = {
    substituters = [
      "https://nix-community.cachix.org"
    ];
    trustedPublicKeys = [
      "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    ];
    extraOptions = ''
      experimental-features = nix-command flakes
      keep-going = true
      max-jobs = 4
    '';
  };

  environment = {
    packages = with pkgs; [
      curl
      diffutils
      dnsutils
      findutils
      git
      gnugrep
      gnused
      gnutar
      gzip
      hostname
      iproute2
      mosh
      nano
      ncurses
      openssh
      procps
      sshdStart
      sshdStop
      tzdata
      util-linux
      wget
      which
      xz
    ];
    etcBackupExtension = ".bak";
    motd = null;
    sessionVariables = {
      LANG = "en_US.UTF-8";
      # Nix-on-Droid's login-inner does not export SHELL; without it, fish and
      # herdr inherit an unset $SHELL and herdr panes fall back to /bin/sh.
      SHELL = "${pkgs.bashInteractive}/bin/bash";
      # Keep `go` on the Nix-provided toolchain; auto-downloaded upstream Go
      # toolchains SIGSEGV under Nix-on-Droid's proot.
      GOTOOLCHAIN = "local";
    };
  };

  # Gruvbox Paper + Berkeley Mono Nerd Font.
  terminal = {
    font = "${inputs.berkeley-mono-nerd}/fonts/BerkeleyMonoNerdFontMono-Regular.ttf";
    colors = {
      background = "#191919";
      foreground = "#e6decb";
      cursor = "#e6decb";
      color0 = "#191919";
      color1 = "#c47b6d";
      color2 = "#97ad7e";
      color3 = "#cbb586";
      color4 = "#88a2ac";
      color5 = "#b4909b";
      color6 = "#8aa89b";
      color7 = "#e6decb";
      color8 = "#757069";
      color9 = "#c47b6d";
      color10 = "#97ad7e";
      color11 = "#cbb586";
      color12 = "#88a2ac";
      color13 = "#b4909b";
      color14 = "#8aa89b";
      color15 = "#f8f9e8";
    };
  };

  android-integration = {
    termux-open.enable = true;
    termux-open-url.enable = true;
    termux-reload-settings.enable = true;
    termux-setup-storage.enable = true;
    termux-wake-lock.enable = true;
    termux-wake-unlock.enable = true;
    xdg-open.enable = true;
  };

  # Android's Termux frontend reads ~/.termux outside proot, where /nix/store
  # symlinks do not resolve, so install termux.properties as a real file.
  build.activation.termuxProperties = ''
    $DRY_RUN_CMD mkdir $VERBOSE_ARG -p "${termuxDir}"
    $DRY_RUN_CMD install -m 644 ${termuxProperties} "${termuxDir}/termux.properties"
  '';

  # Keep bash as login shell so /etc/profile runs on SSH logins and
  # non-interactive commands stay POSIX; interactive bash hands over to fish.
  user.shell = "${pkgs.bashInteractive}/bin/bash";

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "before-home-manager";
    extraSpecialArgs = { inherit inputs; };
    config = ./home.nix;
  };

  system.stateVersion = "24.05";
}
