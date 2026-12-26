{
  config,
  inputs,
  ...
}:
let
  unfreePackages = config.unfreePackages;
in
{
  flake.overlays.default =
    final: _prev:
    import ../../pkgs {
      pkgs = final;
      inherit inputs;
    };

  perSystem =
    { pkgs, system, ... }:
    {
      _module.args.pkgs = import inputs.nixpkgs {
        inherit system;
        config.allowUnfreePackages = unfreePackages;
      };

      # Everything in pkgs/ targets the Linux desktop, except winvm and
      # vibe-desktop, which also run on the Apple Silicon Mac.
      packages =
        let
          all = import ../../pkgs { inherit pkgs inputs; };
        in
        if pkgs.stdenv.hostPlatform.isLinux then
          all
        else
          {
            inherit (all) winvm vibe-desktop;
          };

      # `nix fmt` formats the whole tree with nixfmt.
      formatter = pkgs.nixfmt-tree;
    };
}
