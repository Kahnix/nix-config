let
  basePackages =
    { pkgs, ... }:
    {
      environment.systemPackages = with pkgs; [
        curl
        git
        wget
      ];
    };
in
{
  flake.modules.nixos.base = {
    imports = [
      basePackages
    ];
  };
  flake.modules.darwin.base = basePackages;

  flake.modules.nixOnDroid.base =
    { pkgs, ... }:
    {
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
        };
      };
    };
}
