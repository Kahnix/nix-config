{ config, inputs, ... }:
let
  # Home Manager modules every host's user gets; host and feature modules add
  # more through home-manager.sharedModules or home-manager.users.<name>.
  homeModules = with config.flake.modules.homeManager; [
    base
    dev
    shell
    ai-usage
  ];

  # Nix-on-Droid skips ai-usage so updating does not compile its Rust crate
  # inside proot.
  droidHomeModules = with config.flake.modules.homeManager; [
    base
    dev
    shell
  ];

  homeManagerSettings = user: {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "before-home-manager";
    users.${user}.imports = homeModules;
  };
in
{
  flake.modules.nixos.user =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      imports = [ inputs.home-manager.nixosModules.home-manager ];

      options.my.user = lib.mkOption {
        type = lib.types.str;
        default = "kacper";
        description = "Login account that Home Manager configures.";
      };

      config = {
        users.users.${config.my.user} = {
          isNormalUser = true;
          extraGroups = [ "wheel" ];
        };
        programs.fish.enable = true;

        # Login shell stays bash so tools that pipe POSIX scripts into it (VS Code
        # Remote-SSH, scp, rsync) work; interactive bash hands over to fish.
        programs.bash.interactiveShellInit = ''
          if [[ $(${pkgs.procps}/bin/ps --no-header --pid=$PPID --format=comm) != "fish" && -z ''${BASH_EXECUTION_STRING} ]]; then
            shopt -q login_shell && LOGIN_OPTION='--login' || LOGIN_OPTION=""
            exec ${pkgs.fish}/bin/fish $LOGIN_OPTION
          fi
        '';

        home-manager = homeManagerSettings config.my.user;
      };
    };

  flake.modules.darwin.user =
    { config, pkgs, ... }:
    let
      user = config.system.primaryUser;
    in
    {
      imports = [ inputs.home-manager.darwinModules.home-manager ];

      users.users.${user}.home = "/Users/${user}";

      # The macOS admin account is owned by macOS rather than nix-darwin.
      # Register Fish here, then select it once with:
      #   chsh -s /run/current-system/sw/bin/fish
      programs.fish.enable = true;
      environment.shells = [ pkgs.fish ];

      home-manager = homeManagerSettings user;
    };

  flake.modules.nixOnDroid.user =
    { config, pkgs, ... }:
    {
      # Keep bash as login shell so /etc/profile (nix-on-droid-session-init.sh)
      # runs on SSH logins and non-interactive commands stay POSIX.
      user.shell = "${pkgs.bashInteractive}/bin/bash";

      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        backupFileExtension = "before-home-manager";
        extraSpecialArgs = {
          osConfig = config;
        };
        config = {
          imports = droidHomeModules;

          programs.bash = {
            enable = true;
            initExtra = ''
              if [[ $(${pkgs.procps}/bin/ps --no-header --pid=$PPID --format=comm 2>/dev/null) != "fish" && -z ''${BASH_EXECUTION_STRING:-} ]]; then
                shopt -q login_shell && LOGIN_OPTION='--login' || LOGIN_OPTION=""
                exec ${pkgs.fish}/bin/fish $LOGIN_OPTION
              fi
            '';
          };
        };
      };
    };
}
