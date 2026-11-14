{
  # ThinkCentre M920q at the parents' house. The initrd module list is the
  # one nixos-generate-config wrote for that machine. Jellyfin's
  # i915.enable_guc=2, intel-ocl and intel-compute-runtime-legacy1 are not
  # carried over.
  flake.modules.nixos.m920qParentsHardware = {
    config,
    lib,
    modulesPath,
    pkgs,
    ...
  }: {
    imports = [
      (modulesPath + "/installer/scan/not-detected.nix")
    ];

    boot = {
      initrd.availableKernelModules = [
        "xhci_pci"
        "ehci_pci"
        "ahci"
        "usb_storage"
        "sd_mod"
        "rtsx_pci_sdmmc"
      ];
      initrd.kernelModules = [];
      kernelModules = [];
      extraModulePackages = [];
      # SOF claims the Cannon Lake audio device and then times out talking
      # to the Management Engine, so no sound card is registered. The legacy
      # HDA driver serves the headphone jack and HDMI. A digital mic needs SOF.
      extraModprobeConfig = "options snd-intel-dspcfg dsp_driver=1";
    };

    nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";

    hardware = {
      enableRedistributableFirmware = true;
      # The generated file left microcode commented. The NixOS default is
      # this line, so it follows the firmware switch above.
      cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;

      graphics = {
        enable = true;
        extraPackages = with pkgs; [
          intel-media-driver
          libva
          libva-utils
        ];
      };
    };
  };
}
