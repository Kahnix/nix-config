{ config, inputs, ... }:
let
  modules = config.flake.modules.nixOnDroid;

  magic-v2 = inputs.nix-on-droid.lib.nixOnDroidConfiguration {
    pkgs = import inputs.nixpkgs {
      system = "aarch64-linux";
      config.allowUnfreePackages = config.unfreePackages;
      overlays = [ inputs.nix-on-droid.overlays.default ];
    };
    home-manager-path = inputs.home-manager.outPath;
    modules = with modules; [
      host-magic-v2

      base
      nix
      user
      theme
      ssh
      rex
    ];
  };
in
{
  flake.nixOnDroidConfigurations = {
    inherit magic-v2;
    default = magic-v2;
  };

  flake.modules.nixOnDroid.host-magic-v2 =
    { config, pkgs, ... }:
    let
      termuxProperties = pkgs.writeText "termux.properties" ''
        use-black-ui = true
        bell-character = ignore
        extra-keys = [['ESC','/','-','HOME','UP','END','PGUP'],['TAB','CTRL','ALT','LEFT','DOWN','RIGHT','PGDN']]
      '';
      termuxDir = "${config.user.home}/.termux";
    in
    {
      time.timeZone = "Europe/Warsaw";

      android-integration = {
        termux-open.enable = true;
        termux-open-url.enable = true;
        termux-reload-settings.enable = true;
        termux-setup-storage.enable = true;
        termux-wake-lock.enable = true;
        termux-wake-unlock.enable = true;
        xdg-open.enable = true;
      };

      # Android's Termux frontend reads ~/.termux outside proot, where /nix/store
      # symlinks do not resolve, so install termux.properties as a real file.
      build.activation.termuxProperties = ''
        $DRY_RUN_CMD mkdir $VERBOSE_ARG -p "${termuxDir}"
        $DRY_RUN_CMD install -m 644 ${termuxProperties} "${termuxDir}/termux.properties"
      '';

      home-manager.config.programs.fish.shellAliases.rebuild =
        "nix-on-droid switch --flake ~/nix-config#magic-v2";

      system.stateVersion = "24.05";
    };
}
