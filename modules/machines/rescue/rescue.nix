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
    # never becomes persist.mount. Mount the labeled partition here.
    # A read-write open of that partition fails while the ISO is mounted;
    # a read-only mount, then a loop over the partition's byte offset, are
    # the fallbacks.
    systemd.services.rescue-persist = {
      description = "Mount the RESCUE partition";
      wantedBy = ["multi-user.target"];
      before = [
        "rescue-ssh-host-key.service"
        "sshd.service"
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        i=0
        while [ ! -e /dev/disk/by-label/RESCUE ] && [ "$i" -lt 30 ]; do
          sleep 1
          i=$((i + 1))
        done
        if [ ! -e /dev/disk/by-label/RESCUE ]; then
          echo "No RESCUE filesystem."
          exit 0
        fi
        if ${pkgs.util-linux}/bin/findmnt /persist >/dev/null; then
          exit 0
        fi
        install -d -m 755 /persist
        part=$(readlink -f /dev/disk/by-label/RESCUE)
        name=''${part##*/}
        disk=$(${pkgs.util-linux}/bin/lsblk -ndo PKNAME "$part" || true)
        if [ -n "$disk" ]; then
          ${pkgs.util-linux}/bin/blockdev --setrw "/dev/$disk" || true
        fi
        ${pkgs.util-linux}/bin/blockdev --setrw "$part" || true
        if mount "$part" /persist; then
          exit 0
        fi
        if mount -o ro "$part" /persist; then
          exit 0
        fi
        if [ -n "$disk" ] && [ -r "/sys/block/$disk/$name/start" ]; then
          start=$(cat "/sys/block/$disk/$name/start")
          mount -o loop,offset=$((start * 512)) "/dev/$disk" /persist
        fi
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
