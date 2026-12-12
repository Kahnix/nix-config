{ config, inputs, ... }:
let
  modules = config.flake.modules.nixos;
  homeModules = config.flake.modules.homeManager;
in
{
  # Desktop: Ryzen 3700X, NVIDIA (580 legacy driver), 3440x1440 ultrawide.
  flake.nixosConfigurations.nixos = inputs.nixpkgs.lib.nixosSystem {
    modules = with modules; [
      host-nixos

      base
      nix
      user
      theme
      ssh
      tailscale
      nix-ld
      cachyos-settings

      kernel
      nvidia
      pipewire
      wo-mic

      hyprland
      quickshell
      desktop-apps
      ghostty
      rex

      gaming
      streaming
      virtualisation
      windows-vm
      notes-sync
    ];
  };

  flake.modules.nixos.host-nixos =
    { config, pkgs, ... }:
    {
      nixpkgs.hostPlatform = "x86_64-linux";

      boot.loader = {
        systemd-boot.enable = true;
        efi.canTouchEfiVariables = true;
      };

      networking = {
        hostName = "nixos";
        networkmanager.enable = true;
        firewall.interfaces.enp7s0.allowedUDPPorts = [ 49152 ];
      };

      # SSH from my own tailnet devices only.
      services.openssh.openFirewall = false;
      my.tailscale.ownDevicesOnly.allowedTCPPorts = [ 22 ];

      time.timeZone = "Europe/Warsaw";
      i18n = {
        defaultLocale = "en_US.UTF-8";
        extraLocaleSettings = {
          LC_ADDRESS = "pl_PL.UTF-8";
          LC_IDENTIFICATION = "pl_PL.UTF-8";
          LC_MEASUREMENT = "pl_PL.UTF-8";
          LC_MONETARY = "pl_PL.UTF-8";
          LC_NAME = "pl_PL.UTF-8";
          LC_NUMERIC = "pl_PL.UTF-8";
          LC_PAPER = "pl_PL.UTF-8";
          LC_TELEPHONE = "pl_PL.UTF-8";
          LC_TIME = "pl_PL.UTF-8";
        };
      };
      console.keyMap = "us";
      services.xserver.xkb.layout = "us";

      users.users.${config.my.user} = {
        description = "Kacper";
        extraGroups = [
          "audio"
          "input"
          "networkmanager"
          "video"
          "ydotool"
        ];

        # Herdr's ssh clears SSH_AUTH_SOCK, so it can't use the Mac's agent
        # key; this passphrase-less key is how herdr connects without a login.
        openssh.authorizedKeys.keys = [
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPTNdCC+9xelhyD1S1rMtKn7vfy1IUEMjR9oM7cOs7Gp herdr@kacpers-macbook-pro"
        ];
      };

      # The only way to inject input on Wayland: a uinput device from a daemon.
      # Clients (already in the `ydotool` group) then move/click/type at the
      # compositor's scale, so headless UI checks don't need an X server.
      programs.ydotool.enable = true;

      services.logind.settings.Login = {
        HandleHibernateKey = "ignore";
        HandleLidSwitch = "ignore";
        HandlePowerKey = "ignore";
        IdleAction = "ignore";
      };

      systemd.sleep.settings.Sleep = {
        AllowSuspend = true;
        AllowHibernation = true;
        AllowHybridSleep = true;
        AllowSuspendThenHibernate = true;
      };

      # 16 GiB RAM: give the kernel a compressed eviction target first. lz4
      # decompresses ~3x faster than the default zstd, which is the trade that
      # matters when swapped pages are faulted back in mid-frame. zram alone filled
      # up and OOM-killed AION 2, so a disk swapfile (hardware.nix) backs it as
      # lower-priority overflow. Forza Horizon 6 alone holds ~9 GiB resident, so let
      # zram cover all of RAM (~3:1 with lz4) before anything reaches the NVMe file.
      zramSwap = {
        enable = true;
        algorithm = "lz4";
        memoryPercent = 100;
      };

      # Swap is in-memory zram first: prefer swapping cold anon pages over dropping
      # the page cache that games stream assets from (>100 is valid with zram), and
      # fault single pages back in, since readahead only pays off on disks.
      boot.kernel.sysctl = {
        "vm.swappiness" = 180;
        "vm.page-cluster" = 0;
      };

      # A game that fills RAM can starve zram of the memory it compresses into,
      # and the kernel then livelocks in reclaim (STALKER GAMMA froze the whole
      # desktop this way, past the kernel OOM killer). systemd-oomd watches memory
      # pressure in user sessions and kills the worst cgroup (usually the game's
      # Steam unit) after 10 s above the limit, instead of the 30 s default.
      systemd.oomd = {
        enableUserSlices = true;
        settings.OOM.DefaultMemoryPressureDurationSec = "10s";
      };

      environment.systemPackages = [ pkgs.pciutils ];

      home-manager.users.${config.my.user} = {
        imports = [ homeModules.dev-gui ];
        programs.fish.shellAliases.rebuild = "nh os switch -H nixos";
      };

      system.stateVersion = "26.05";
    };
}
