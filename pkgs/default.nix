# Packages that nixpkgs does not ship, or ships without a fix this config needs.
# Auto-discovered from `pkgs/<name>/package.nix`, exposed as `overlays.default`
# (applied on every host) and `packages.x86_64-linux` (`nix build .#wo-mic`).
{ pkgs }:
let
  entries = builtins.readDir ./.;
  names = builtins.filter (
    name: entries.${name} == "directory" && builtins.pathExists (./. + "/${name}/package.nix")
  ) (builtins.attrNames entries);
in
(builtins.listToAttrs (
  map (name: {
    inherit name;
    value = pkgs.callPackage (./. + "/${name}/package.nix") { };
  }) names
))
// {
  # Preloaded into Steam's 32-bit client, so it is built for i686.
  steam-voicechat-fix = pkgs.pkgsi686Linux.callPackage ./steam-voicechat-fix/package.nix { };
}
