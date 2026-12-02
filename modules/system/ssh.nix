{
  flake.modules.nixos.ssh = {
    services.openssh = {
      enable = true;
      settings = {
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };
  };

  flake.modules.nixOnDroid.ssh =
    { config, pkgs, ... }:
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
    in
    {
      environment.packages = [
        pkgs.openssh
        sshdStart
        sshdStop
      ];
    };
}
