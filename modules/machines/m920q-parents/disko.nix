{inputs, ...}: {
  # The OS disk's attribute is `os`, so disko's labels are disk-os-ESP and
  # disk-os-root. A rebuild switch does not format these disks. Never
  # `nix run .#deploy`: that formats the OS disk and both LUKS disks.
  #
  # Confirmed on m920q-multi on 2026-11-14. The previous file commented a
  # by-id path with a hyphen before the serial. The live node has an
  # underscore there, and it is nvme1n1. / is subvol @rootfs, /boot is the
  # ESP, and the partlabels are disk-os-ESP and disk-os-root.
  flake.modules.nixos.m920qParentsDisko = {
    imports = [
      inputs.disko.nixosModules.disko
    ];

    disko.devices.disk = {
      os = {
        type = "disk";
        device = "/dev/disk/by-id/nvme-WDC_PC_SN730_SDBQNTY-256G-1001_200903805081_1";
        content = {
          type = "gpt";
          partitions = {
            ESP = {
              size = "512M";
              type = "EF00";
              content = {
                type = "filesystem";
                format = "vfat";
                mountpoint = "/boot";
                # vfat has no permissions. Without these masks the ESP, and
                # the systemd-boot random seed on it, are world-readable.
                mountOptions = [
                  "defaults"
                  "fmask=0077"
                  "dmask=0077"
                ];
              };
            };
            root = {
              size = "100%";
              content = {
                type = "btrfs";
                extraArgs = ["-f"];
                subvolumes = {
                  "@rootfs" = {
                    mountpoint = "/";
                    mountOptions = ["compress=zstd:3" "noatime"];
                  };
                  "@home" = {
                    mountpoint = "/home";
                    mountOptions = ["compress=zstd:3" "noatime"];
                  };
                  "@nix" = {
                    mountpoint = "/nix";
                    mountOptions = ["compress=zstd:3" "noatime"];
                  };
                  "@swap" = {
                    mountpoint = "/.swapvol";
                    swap.swapfile.size = "16G";
                    mountOptions = ["noatime"];
                  };
                };
              };
            };
          };
        };
      };

      documents = {
        type = "disk";
        device = "/dev/disk/by-id/nvme-SAMSUNG_MZVLB256HAHQ-000L7_S41GNY0K708627_1";
        content = {
          type = "gpt";
          partitions.luks = {
            size = "100%";
            content = {
              type = "luks";
              name = "crypted-documents";
              initrdUnlock = false;
              passwordFile = "/tmp/secret.key";
              settings.allowDiscards = true;
              content = {
                type = "btrfs";
                extraArgs = ["-f"];
                subvolumes."@backup" = {
                  mountpoint = "/mnt/backup-documents";
                  mountOptions = ["nofail" "compress=zstd:3" "noatime" "noauto"];
                };
              };
            };
          };
        };
      };

      media = {
        type = "disk";
        device = "/dev/disk/by-id/nvme-Corsair_MP600_ELITE_AA4HB442003AQO_1";
        content = {
          type = "gpt";
          partitions.luks = {
            size = "100%";
            content = {
              type = "luks";
              name = "crypted-media";
              initrdUnlock = false;
              passwordFile = "/tmp/secret.key";
              settings.allowDiscards = true;
              content = {
                type = "btrfs";
                extraArgs = ["-f"];
                subvolumes = {
                  "@backup" = {
                    mountpoint = "/mnt/backup-media";
                    mountOptions = ["nofail" "compress=zstd:3" "noatime" "noauto"];
                  };
                  "@laptop-pictures" = {
                    mountpoint = "/mnt/laptop/pictures";
                    mountOptions = ["nofail" "compress=zstd:3" "noatime" "noauto"];
                  };
                  "@desktop-pictures" = {
                    mountpoint = "/mnt/backup-media/desktop/pictures";
                    mountOptions = ["nofail" "compress=zstd:3" "noatime" "noauto"];
                  };
                };
              };
            };
          };
        };
      };
    };
  };
}
