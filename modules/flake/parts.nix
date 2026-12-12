{ inputs, lib, ... }:
{
  # Enables `flake.modules.<class>.<name>`, the registry every feature file
  # writes into and every host reads from.
  imports = [ inputs.flake-parts.flakeModules.modules ];

  config.systems = [
    "x86_64-linux"
    "aarch64-darwin"
  ];

  options.unfreePackages = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = ''
      Unfree package names allowed on every host and in `packages`. Feature
      files append the names they install.
    '';
  };

  options.mkNixdConfig = lib.mkOption {
    type = lib.types.raw;
    readOnly = true;
    description = "Shared nixd LSP configuration for Helix and VS Code.";
    default =
      {
        config,
        osConfig,
        pkgs,
      }:
      let
        flakePath = config.programs.nh.flake or "${config.home.homeDirectory}/nix-config";
        flake = ''(builtins.getFlake "${flakePath}")'';
        isDarwin = pkgs.stdenv.hostPlatform.isDarwin;
        host =
          if isDarwin then
            "macbook-pro-m4"
          else if osConfig.wsl.enable or false then
            "wsl"
          else
            osConfig.networking.hostName or "nixos";
        system =
          if isDarwin then
            "${flake}.darwinConfigurations.${host}"
          else
            "${flake}.nixosConfigurations.${host}";
      in
      {
        formatting.command = [ "nixfmt" ];
        nixpkgs.expr = ''import (import ${flakePath}/.tack).nixpkgs { }'';
        options = {
          ${if isDarwin then "nix-darwin" else "nixos"}.expr = "${system}.options";
          home-manager.expr = "${system}.options.home-manager.users.type.getSubOptions [ ]";
        };
      };
  };
}
