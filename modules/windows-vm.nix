{
  # `winvm`: Windows 11 VM for building/testing the Windows app. QEMU/HVF on the
  # Apple Silicon Mac (ARM64 guest), QEMU/KVM on the desktop (x64 guest).
  flake.modules.darwin.windows-vm =
    { pkgs, ... }:
    {
      environment.systemPackages = [ pkgs.winvm ];
    };

  flake.modules.nixos.windows-vm =
    { config, pkgs, ... }:
    {
      environment.systemPackages = [ pkgs.winvm ];
      users.users.${config.my.user}.extraGroups = [ "kvm" ];
      # Allow unprivileged QEMU (`winvm usb attach`) to pass through Razer
      # peripherals (including bootloader/DFU PIDs) and the TP-Link BT dongle.
      services.udev.extraRules = ''
        SUBSYSTEM=="usb", ATTR{idVendor}=="1532", TAG+="uaccess"
        SUBSYSTEM=="usb", ATTR{idVendor}=="37ad", ATTR{idProduct}=="0600", TAG+="uaccess"
      '';
    };
}
