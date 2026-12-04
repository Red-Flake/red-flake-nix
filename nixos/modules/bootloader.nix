{ config
, isKVM
, pkgs
, inputs
, ...
}:
let
  cfg = config.custom;
  redflake-plymouth = pkgs.callPackage (inputs.redflakePlymouth + "/default.nix") { };
in
# NOTE: zfs datasets are created via install.sh
{
  boot = {
    # Kernel parameters are now set per-host in each host's hardware.nix

    # Kernel selection is handled by `custom.kernel.*` (see `nixos/modules/kernel.nix`).

    # Initramfs settings
    initrd = {
      # systemd stage-1 is the only initrd since NixOS 26.11 (scripted
      # initrd removed), so boot.initrd.systemd.enable no longer exists.

      # Enable ZFS filesystem support
      supportedFilesystems = [ "zfs" ];
    };

    # Enable ZFS filesystem support
    supportedFilesystems = [ "zfs" ];

    # ZFS settings
    zfs = {
      forceImportRoot = true;

      devNodes =
        if isKVM then
          "/dev/disk/by-partuuid"
        # use by-id for intel mobo when not in a vm
        else if config.hardware.cpu.intel.updateMicrocode then
          "/dev/disk/by-id"
        else
          "/dev/disk/by-path";

      # ZFS package is set by kernel.nix to ensure kernel module and userspace match

      requestEncryptionCredentials = cfg.zfs.encryption;
    };

    # Clear /tmp on boot, since it's a zfs dataset
    tmp.cleanOnBoot = true;

    # Enable Plymouth
    plymouth = {
      enable = true;
      themePackages = [ redflake-plymouth ];
      theme = "redflake-plymouth";
    };

    # Silent boot - suppress kernel messages so Plymouth can display
    # (boot.initrd.verbose only affected the scripted initrd; removed in 26.11)
    consoleLogLevel = 0;

    # Bootloader settings
    loader = {
      systemd-boot = {
        enable = true;
        configurationLimit = 20;
        editor = false;
      };

      timeout = 2;

      # EFI settings
      efi = {
        canTouchEfiVariables = true;
        efiSysMountPoint = "/boot";
      };
    };

  };

  environment.systemPackages = with pkgs; [
    # EFI bootloader management tool
    efibootmgr
  ];

}
