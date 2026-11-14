{
  # The EcoTank on this machine is USB 04b8:118b. Its device id, read on
  # 2026-11-14, is MFG:EPSON MDL:ET-2850 Series, command set ESCPR1, serial
  # 583853383037303656. That is the ESC/P-R driver, not escpr2.
  #
  # CUPS listens on localhost only. The WAN input chain accepts new
  # connections, so a LAN or wildcard listen would also publish the queue
  # on the internet. usblp is blacklisted because the CUPS USB backend
  # claims the interface itself.
  flake.modules.nixos.m920qParentsPrinting = {pkgs, ...}: {
    boot.blacklistedKernelModules = ["usblp"];

    services.printing = {
      enable = true;
      drivers = [pkgs.epson-escpr];
    };

    hardware.printers = {
      ensureDefaultPrinter = "ET-2850";
      ensurePrinters = [
        {
          name = "ET-2850";
          description = "Epson EcoTank ET-2850";
          deviceUri = "usb://EPSON/ET-2850%20Series?serial=583853383037303656";
          model = "epson-inkjet-printer-escpr/Epson-ET-2850_Series-epson-escpr-en.ppd";
        }
      ];
    };

    environment.systemPackages = with pkgs; [
      cups
      system-config-printer
    ];
  };
}
