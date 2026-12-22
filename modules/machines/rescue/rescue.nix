{
  inputs,
  lib,
  ...
}: {
  # Live image for pulling a disk or reaching home from a machine that is not
  # one of ours. Build with `nix build .#rescue-iso`. The write script in
  # write-rescue-usb.nix turns that image into a stick with a persistent
  # partition. Nothing here is a normal host, so it stays out of flake check.
  configurations.nixos.rescue.module = {
    config,
    lib,
    pkgs,
    modulesPath,
    ...
  }: let
    routerPublicKey = "WZCCzJiqDPyGevUO9ugZoENESyu40rRmNq9/hNWyRUU=";
    # The isohybrid image has the same ISO label on the whole disk and on
    # partition 1. udev must point by-label at the partition. A whole-disk
    # mount claims the disk, and the RESCUE partition then will not open.
    # The rules read ID_FS_LABEL, so they must sort after
    # 60-persistent-storage.rules, which sets it.
    rescueIsoLabelRules = pkgs.writeTextFile {
      name = "rescue-iso-partition";
      destination = "/etc/udev/rules.d/61-rescue-iso-partition.rules";
      text = ''
        SUBSYSTEM=="block", ENV{ID_FS_LABEL}=="RESCUE_ISO", ENV{DEVTYPE}=="disk", OPTIONS+="link_priority=-100"
        SUBSYSTEM=="block", ENV{ID_FS_LABEL}=="RESCUE_ISO", ENV{DEVTYPE}=="partition", OPTIONS+="link_priority=100"
      '';
    };
    rescueUp = pkgs.writeShellApplication {
      name = "rescue-up";
      runtimeInputs = [
        pkgs.age
        pkgs.wireguard-tools
        pkgs.iproute2
      ];
      text = ''
        mode=''${1:-split}
        case "$mode" in
          split)
            allowed="10.202.0.0/24, 192.168.80.0/24"
            ;;
          full)
            allowed="0.0.0.0/0, ::/0"
            ;;
          *)
            echo "usage: rescue-up [split|full]" >&2
            exit 1
            ;;
        esac

        key=/persist/wireguard/rescue.key.age
        if [ ! -f "$key" ]; then
          echo "No WireGuard key at $key." >&2
          echo "Write the stick with: sudo nix run .#write-rescue-usb -- <iso> <disk>" >&2
          exit 1
        fi
        install -d -m 700 /run/wireguard
        if [ -f /run/wireguard/rescue.conf ]; then
          wg-quick down /run/wireguard/rescue.conf || true
          rm -f /run/wireguard/rescue.conf
        fi
        if [ ! -s /run/wireguard/rescue.key ]; then
          age -d -o /run/wireguard/rescue.key "$key"
          chmod 600 /run/wireguard/rescue.key
        fi
        umask 077
        {
          echo "[Interface]"
          echo "Address = 10.202.0.6/32"
          printf 'PrivateKey = %s\n' "$(tr -d '\n' < /run/wireguard/rescue.key)"
          echo
          echo "[Peer]"
          echo "PublicKey = ${routerPublicKey}"
          printf 'AllowedIPs = %s\n' "$allowed"
          echo "Endpoint = wireguard.brox.tech:51436"
          echo "PersistentKeepalive = 25"
        } > /run/wireguard/rescue.conf
        wg-quick up /run/wireguard/rescue.conf
        if [ "$mode" = "full" ]; then
          echo "Tunnel is up. All internet traffic goes through it."
        else
          echo "Tunnel is up. Home is 10.202.0.0/24 and 192.168.80.0/24."
        fi
      '';
    };
    rescueUpFull = pkgs.writeShellApplication {
      name = "rescue-up-full";
      runtimeInputs = [rescueUp];
      text = ''
        exec rescue-up full
      '';
    };
    rescueKeymap = pkgs.writeShellApplication {
      name = "kbd";
      runtimeInputs = [pkgs.kbd];
      text = ''
        choice=''${1:-dvorak-no}
        case "$choice" in
          no)
            map=no
            ;;
          dvorak-no | no-dvorak)
            map=dvorak-no
            ;;
          *)
            echo "usage: kbd [dvorak-no|no]" >&2
            exit 1
            ;;
        esac
        loadkeys "$map"
        echo "Console keymap is $map."
      '';
    };
    rescueDown = pkgs.writeShellApplication {
      name = "rescue-down";
      runtimeInputs = [
        pkgs.wireguard-tools
        pkgs.iproute2
      ];
      text = ''
        if [ -f /run/wireguard/rescue.conf ]; then
          wg-quick down /run/wireguard/rescue.conf || true
        fi
        rm -f /run/wireguard/rescue.key /run/wireguard/rescue.conf
        echo "Tunnel is down."
      '';
    };
  in {
    imports = [
      (modulesPath + "/installer/cd-dvd/installation-cd-minimal.nix")
    ];

    nixpkgs.hostPlatform = "x86_64-linux";
    networking.hostName = "rescue";
    networking.firewall.allowedTCPPorts = [22];

    # The keyboard on the machines this stick is used from is Norwegian.
    # The laptops use dvorak-no; this image does not.
    console.keyMap = "no";

    # Console login stays open with an empty password, as on the stock
    # minimal image. SSH accepts only the key already used for root.
    users.users.root = {
      initialHashedPassword = "";
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIODszKxVNbFzpfLPTrnx9hP/LBuBgv5lHEAPU9Mq5pXQ eivbro@nixos"
      ];
    };
    # The minimal image autologins as the nixos user. This stick is used at
    # the console as root, with an empty password, and over SSH by key only.
    services.getty.autologinUser = lib.mkForce "root";

    services.openssh = {
      enable = true;
      hostKeys = [
        {
          type = "ed25519";
          path = "/etc/ssh/ssh_host_ed25519_key";
        }
      ];
      settings = {
        PermitRootLogin = "prohibit-password";
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
      };
    };

    # The host key is written onto the RESCUE partition by write-rescue-usb,
    # so a rebuilt image keeps the same key. A stick without that partition
    # still boots; sshd then generates a one-boot key.
    systemd.services.rescue-ssh-host-key = {
      description = "Install the rescue SSH host key";
      wantedBy = ["multi-user.target"];
      after = ["rescue-persist.service"];
      before = ["sshd.service"];
      unitConfig = {
        ConditionPathIsMountPoint = "/persist";
        ConditionPathExists = "/persist/ssh/ssh_host_ed25519_key";
      };
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        install -d -m 755 /etc/ssh
        install -m 600 /persist/ssh/ssh_host_ed25519_key /etc/ssh/ssh_host_ed25519_key
        if [ -f /persist/ssh/ssh_host_ed25519_key.pub ]; then
          install -m 644 /persist/ssh/ssh_host_ed25519_key.pub /etc/ssh/ssh_host_ed25519_key.pub
        fi
      '';
    };
    systemd.services.sshd.after = ["rescue-ssh-host-key.service"];

    services.avahi = {
      enable = true;
      nssmdns4 = true;
      settings.publish = {
        "disable-publishing" = false;
        "publish-addresses" = true;
        "publish-workstation" = true;
      };
    };

    # installation-cd-base.nix replaces fileSystems, so a /persist entry
    # never becomes persist.mount. This service mounts the labeled partition.
    # The service PATH does not include util-linux unless path is set, so
    # mount, blkid, and losetup have to come from there. If stage 1 still
    # mounted the whole stick on /iso, the partition will not open; a loop
    # over its byte range is the way through.
    services.udev.packages = [rescueIsoLabelRules];
    boot.initrd.services.udev.packages = [rescueIsoLabelRules];
    systemd.services.rescue-persist = {
      description = "Mount the RESCUE partition";
      wantedBy = ["multi-user.target"];
      before = [
        "rescue-ssh-host-key.service"
        "sshd.service"
      ];
      path = [
        pkgs.coreutils
        pkgs.util-linux
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        part=""
        i=0
        while [ "$i" -lt 30 ]; do
          part=$(blkid -L RESCUE || true)
          if [ -n "$part" ]; then
            break
          fi
          sleep 1
          i=$((i + 1))
        done
        if [ -z "$part" ]; then
          echo "No RESCUE filesystem."
          exit 0
        fi
        if findmnt /persist >/dev/null; then
          exit 0
        fi
        install -d -m 755 /persist
        part=$(readlink -f "$part")
        name=''${part##*/}
        disk=$(lsblk -ndo PKNAME "$part" || true)
        if [ -n "$disk" ]; then
          blockdev --setrw "/dev/$disk" || true
        fi
        blockdev --setrw "$part" || true
        if mount -t ext4 "$part" /persist; then
          exit 0
        fi
        echo "Could not mount $part directly."
        if mount -o ro -t ext4 "$part" /persist; then
          echo "Mounted $part read-only."
          exit 0
        fi
        if [ -z "$disk" ] || [ ! -r "/sys/block/$disk/$name/start" ]; then
          echo "RESCUE at $part has no parent disk to map."
          exit 1
        fi
        # sysfs start and size are 512-byte sectors.
        start=$(cat "/sys/block/$disk/$name/start")
        size=$(cat "/sys/block/$disk/$name/size")
        offset=$((start * 512))
        limit=$((size * 512))
        loop=$(losetup -f --show --offset "$offset" --sizelimit "$limit" "/dev/$disk" || true)
        if [ -n "$loop" ] && mount -t ext4 "$loop" /persist; then
          exit 0
        fi
        if [ -n "$loop" ]; then
          losetup -d "$loop" || true
        fi
        loop=$(losetup -f -r --show --offset "$offset" --sizelimit "$limit" "/dev/$disk" || true)
        if [ -n "$loop" ] && mount -o ro,noload -t ext4 "$loop" /persist; then
          echo "Mounted RESCUE read-only through $loop."
          exit 0
        fi
        echo "Could not mount RESCUE ($part on /dev/$disk, offset $offset)."
        findmnt /iso || true
        lsblk -o NAME,TYPE,FSTYPE,LABEL,MOUNTPOINT || true
        exit 1
      '';
    };

    # ext4 has to be loaded from the initrd. Loading it later reads the
    # module from the squashfs on the stick, which fails when that read fails.
    boot.initrd.kernelModules = ["ext4"];

    systemd.tmpfiles.rules = [
      "d /persist 0755 root root -"
    ];

    isoImage.volumeID = "RESCUE_ISO";

    environment.systemPackages = [
      pkgs.ntfs3g
      pkgs.gptfdisk
      pkgs.efibootmgr
      pkgs.nvme-cli
      pkgs.ddrescue
      pkgs.hivex
      pkgs.age
      pkgs.wireguard-tools
      rescueUp
      rescueUpFull
      rescueDown
      rescueKeymap
    ];

    # The tunnel is started by rescue-up after the passphrase decrypts the
    # key on /persist. It is not a boot service.
    system.stateVersion = config.system.nixos.release;
  };

  perSystem = {pkgs, ...}: {
    packages.rescue-iso = inputs.self.nixosConfigurations.rescue.config.system.build.isoImage;
  };
}
