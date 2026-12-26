# Packages that nixpkgs does not ship, or ships without a fix this config needs.
# Auto-discovered from `pkgs/<name>/package.nix`, exposed as `overlays.default`
# (applied on every host) and `packages` (`nix build .#wo-mic`).
{
  pkgs,
  inputs ? null,
}:
let
  entries = builtins.readDir ./.;
  names = builtins.filter (
    name:
    name != "vibe-desktop"
    && entries.${name} == "directory"
    && builtins.pathExists (./. + "/${name}/package.nix")
  ) (builtins.attrNames entries);

  vibePin = if pkgs.stdenv.hostPlatform.isDarwin then "vibe-desktop-darwin" else "vibe-desktop-linux";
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
// (
  if inputs != null then
    {
      vibe-desktop = pkgs.callPackage ./vibe-desktop/package.nix {
        src = inputs.${vibePin};
        version = inputs._meta.${vibePin}.version;
      };
    }
  else
    { }
)
