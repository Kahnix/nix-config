let
  basePackages =
    { pkgs, ... }:
    {
      environment.systemPackages = with pkgs; [
        curl
        git
        nano
        tack
        wget
      ];
    };
in
{
  flake.modules.nixos.base = {
    imports = [
      basePackages
    ];
    # Cap persistent systemd journal size so /var/log doesn't grow to gigabytes.
    services.journald.settings.Journal.SystemMaxUse = "500M";
  };
  flake.modules.darwin.base = basePackages;
}
