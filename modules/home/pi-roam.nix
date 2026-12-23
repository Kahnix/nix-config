{ inputs, ... }:
{
  flake.modules.homeManager.pi-roam =
    { pkgs, ... }:
    let
      inherit (pkgs.stdenv.hostPlatform) system;
    in
    {
      # Pi Roam server and its `pi-roam` CLI, packaged by AodhanHayter/pi-roam-nix
      # from the official release tarballs (not the desktop app).
      home.packages = [ inputs.pi-roam.packages.${system}.pi-roam ];
    };
}
