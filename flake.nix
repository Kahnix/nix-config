{
  description = "Kacper's NixOS, WSL, and macOS configs";

  # Inputs are managed by Tack in .tack/pins.toml (locked in .tack/pins.lock.json).
  inputs = { };

  # Dendritic layout: every .nix file under ./modules is a flake-parts module.
  # Feature files contribute flake.modules.{nixos,darwin,homeManager}.<name>;
  # files under ./modules/hosts compose those into system configurations.
  outputs =
    { self, ... }@args:
    let
      inputs =
        (import ./.tack {
          overrides = args.tackOverrides or { };
        })
        // {
          inherit self;
        };
    in
    inputs.flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./modules);
}
