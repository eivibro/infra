{
  perSystem = {
    pkgs,
    lib,
    ...
  }: {
    # Writes the rescue ISO onto a whole disk and formats the free space
    # after the image as ext4 labeled RESCUE. The minimal ISO is an
    # isohybrid MBR, which sgdisk refuses to load, so that layout is
    # extended with sfdisk. A GPT image still uses sgdisk.
    # The SSH host key comes from modules/machines/rescue/secrets.yaml.
    # The WireGuard private key in that file is re-encrypted with age -p
    # onto the stick. An existing rescue.key.age on the same disk is copied
    # back so a rewrite does not prompt and does not change the peer.
    apps.write-rescue-usb.program = lib.getExe (pkgs.writeShellApplication {
      name = "write-rescue-usb";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.util-linux
        pkgs.gptfdisk
        pkgs.e2fsprogs
        pkgs.openssh
        pkgs.wireguard-tools
        pkgs.age
        pkgs.sops
        pkgs.gawk
      ];
      text = ''
        iso=''${1:-}
        disk=''${2:-}

        if [ -z "$iso" ] || [ -z "$disk" ]; then
          echo "usage: sudo nix run .#write-rescue-usb -- <iso> </dev/disk/by-id/...>" >&2
          exit 1
        fi
        if [ "$(id -u)" -ne 0 ]; then
          echo "This writes a whole disk. Run it with sudo." >&2
          exit 1
        fi
        if [ ! -f "$iso" ]; then
          echo "ISO not found: $iso" >&2
          exit 1
        fi

        disk=$(readlink -f "$disk")
        if [ ! -b "$disk" ]; then
          echo "Not a block device: $disk" >&2
          exit 1
        fi
        kind=$(lsblk -dn -o TYPE "$disk")
        if [ "$kind" != "disk" ]; then
          echo "Pass the whole disk. $disk is a $kind." >&2
          exit 1
        fi
        if [ -n "$(lsblk -nr -o MOUNTPOINT "$disk" | awk 'NF { print; exit }')" ]; then
          echo "A filesystem on $disk is mounted. Unmount it first." >&2
          exit 1
        fi

        base=$(basename "$disk")
        model=$(cat "/sys/block/$base/device/model" 2>/dev/null || echo "unknown model")
        size=$(lsblk -dn -o SIZE "$disk")
        echo "Disk:  $disk"
        echo "Model: $model"
        echo "Size:  $size"
        echo "ISO:   $iso"
        echo "This erases $disk and creates a RESCUE partition in the free space."
        printf 'Type %s to continue: ' "$base"
        read -r answer
        if [ "$answer" != "$base" ]; then
          echo "Aborted." >&2
          exit 1
        fi

        root=$PWD
        while [ ! -f "$root/modules/machines/rescue/secrets.yaml" ]; do
          if [ "$root" = / ]; then
            echo "Run this from the infra flake checkout. secrets.yaml was not found." >&2
            exit 1
          fi
          root=$(dirname "$root")
        done
        secrets=$root/modules/machines/rescue/secrets.yaml

        owner=''${SUDO_USER:-}
        if [ -n "$owner" ]; then
          home=$(getent passwd "$owner" | cut -d: -f6)
          if [ -z "''${SOPS_AGE_KEY_FILE:-}" ] && [ -n "$home" ] && [ -f "$home/.config/sops/age/keys.txt" ]; then
            export SOPS_AGE_KEY_FILE=$home/.config/sops/age/keys.txt
          fi
        fi

        keep=$(mktemp -d)
        mnt=$(mktemp -d)
        priv=$(mktemp)
        chmod 700 "$keep"
        chmod 600 "$priv"
        cleanup() {
          if mountpoint -q "$mnt"; then
            umount "$mnt"
          fi
          rm -rf "$mnt"
          if [ -f "$priv" ]; then
            shred -u "$priv" || rm -f "$priv"
          fi
          if [ -f "$keep/ssh/ssh_host_ed25519_key" ]; then
            shred -u "$keep/ssh/ssh_host_ed25519_key" || rm -f "$keep/ssh/ssh_host_ed25519_key"
          fi
          rm -rf "$keep"
        }
        trap cleanup EXIT

        install -d -m 700 "$keep/ssh"
        sops -d --extract '["ssh_host_ed25519_key"]' "$secrets" > "$keep/ssh/ssh_host_ed25519_key"
        chmod 600 "$keep/ssh/ssh_host_ed25519_key"
        ssh-keygen -y -f "$keep/ssh/ssh_host_ed25519_key" > "$keep/ssh/ssh_host_ed25519_key.pub"

        old=$(lsblk -lnpo NAME,LABEL "$disk" | awk '$2 == "RESCUE" { print $1; exit }')
        if [ -n "$old" ]; then
          oldmnt=$(mktemp -d)
          if mount -o ro "$old" "$oldmnt"; then
            if [ -f "$oldmnt/wireguard/rescue.key.age" ]; then
              mkdir -p "$keep/wireguard"
              cp -a "$oldmnt/wireguard/rescue.key.age" "$keep/wireguard/"
              echo "Saved the existing WireGuard key."
            fi
            umount "$oldmnt"
          else
            echo "Could not read the existing RESCUE filesystem." >&2
          fi
          rmdir "$oldmnt"
        fi
        if [ ! -f "$keep/wireguard/rescue.key.age" ]; then
          sops -d --extract '["wireguard_private_key"]' "$secrets" > "$priv"
          chmod 600 "$priv"
        fi

        dd if="$iso" of="$disk" bs=4M conv=fsync status=progress
        sync
        partx -u "$disk" || true

        pttype=$(lsblk -dn -o PTTYPE "$disk")
        want_start=""
        if [ "$pttype" = "gpt" ]; then
          # The ISO's backup GPT sits at the end of the image, which is the
          # middle of a larger stick. Move it to the end, then use the gap.
          sgdisk -e "$disk" || true
          sgdisk -n 0:0:0 -t 0:8300 -c 0:RESCUE "$disk"
        else
          # The isohybrid entry covers the whole image and starts at sector 0.
          # parted does not list that entry, so its "free space" includes the
          # image. Start RESCUE after both the image and every existing entry.
          iso_sectors=$(( ($(stat -c %s "$iso") + 511) / 512 ))
          last=$(sfdisk -d "$disk" | awk -F'[=,]' '/start=/ {
            end = ($2 + 0) + ($4 + 0) - 1
            if (end > max) max = end
          } END { print max + 0 }')
          start=$((last + 1))
          if [ "$start" -lt "$iso_sectors" ]; then
            start=$iso_sectors
          fi
          echo "Adding the RESCUE partition at sector $start."
          # Do not wipe the ISO signature. sfdisk suggests that because the
          # image looks like a filesystem at the start of the disk.
          printf 'start=%s, type=83\n' "$start" | sfdisk --append --wipe never --wipe-partitions never "$disk"
          # lsblk START is a sector number, including with --bytes.
          want_start=$start
        fi
        partx -u "$disk" || true

        part=""
        i=0
        while [ "$i" -lt 20 ]; do
          part=$(lsblk -ln -o NAME,PARTLABEL "$disk" | awk '$2 == "RESCUE" { print $1; exit }')
          if [ -z "$part" ] && [ -n "$want_start" ]; then
            part=$(lsblk -ln -o NAME,START "$disk" | awk -v s="$want_start" '$2 + 0 == s { print $1; exit }')
          fi
          if [ -n "$part" ] && [ -b "/dev/$part" ]; then
            break
          fi
          part=""
          i=$((i + 1))
          sleep 0.5
        done
        if [ -z "$part" ] || [ ! -b "/dev/$part" ]; then
          echo "The RESCUE partition did not appear." >&2
          lsblk -o NAME,START,SIZE,TYPE "$disk" >&2
          exit 1
        fi
        bytes=$(blockdev --getsize64 "/dev/$part")
        if [ "$bytes" -lt 536870912 ]; then
          echo "RESCUE is only $bytes bytes. Refusing to format it." >&2
          exit 1
        fi

        mkfs.ext4 -L RESCUE -F "/dev/$part"
        mount "/dev/$part" "$mnt"
        install -d -m 700 "$mnt/ssh" "$mnt/wireguard"
        install -m 600 "$keep/ssh/ssh_host_ed25519_key" "$mnt/ssh/ssh_host_ed25519_key"
        install -m 644 "$keep/ssh/ssh_host_ed25519_key.pub" "$mnt/ssh/ssh_host_ed25519_key.pub"
        if [ -f "$keep/wireguard/rescue.key.age" ]; then
          install -m 600 "$keep/wireguard/rescue.key.age" "$mnt/wireguard/rescue.key.age"
          echo "Restored the WireGuard key."
        else
          echo "Choose a passphrase for the WireGuard key. The tunnel stays down until rescue-up asks for it."
          age -p -o "$mnt/wireguard/rescue.key.age" "$priv"
          chmod 600 "$mnt/wireguard/rescue.key.age"
          echo "Encrypted the WireGuard key."
        fi
        sync

        echo
        echo "SSH host key:"
        cat "$mnt/ssh/ssh_host_ed25519_key.pub"
        echo "WireGuard public key (already the 10.202.0.6/32 peer on m920q-home):"
        wg pubkey < "$priv" 2>/dev/null || echo "kept the key already on the stick"
      '';
    });
  };
}
