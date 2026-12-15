{
  flake.modules.nixos.ssh = {
    services.openssh = {
      enable = true;
      # SSH is exposed only on tailscale0, where each host opts into port 22
      # through my.tailscale.ownDevicesOnly.
      openFirewall = false;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };
  };
}
