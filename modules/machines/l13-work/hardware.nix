{
  # ThinkPad L13 Gen 1 (20R4): Comet Lake i3-10110U, i915 UHD, iwlwifi
  # 9560, e1000e I219-V, Toshiba KXG6 NVMe, Genesys GL9750 SD host.
  flake.modules.nixos.l13Hardware = {
    config,
    lib,
    modulesPath,
    ...
  }: {
    imports = [
      (modulesPath + "/installer/scan/not-detected.nix")
    ];

    boot = {
      initrd = {
        availableKernelModules = [
          "xhci_pci"
          "nvme"
          "usb_storage"
          "sd_mod"
          # The SD host is a Genesys GL9750 (sdhci-pci), not the Realtek
          # reader the L390 has.
          "sdhci_pci"
        ];
        kernelModules = ["i915"];
      };

      kernelModules = ["kvm-intel"];
      extraModulePackages = [];
    };

    nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";

    hardware = {
      bluetooth.enable = true;
      cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
    };
  };
}
