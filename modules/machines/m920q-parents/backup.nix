{
  # The X1 backup key may unlock the Corsair volume, receive Pictures
  # snapshots into @laptop-pictures, and lock it again. It cannot delete
  # snapshots. The Samsung documents disk is a separate LUKS volume and
  # this unit does not open it.
  #
  # backup/luksPassword is the passphrase the previous unit used.
  flake.modules.nixos.m920qParentsBackup = {
    config,
    pkgs,
    ...
  }: let
    # unlock and lock stay outside btrbk's filter. Every other command from
    # this key has to be a receive or a read of /mnt/laptop/pictures.
    btrbkCmd = pkgs.writeShellScript "btrbk-cmd" ''
      case "''${SSH_ORIGINAL_COMMAND:-}" in
        unlock)
          exec /run/wrappers/bin/sudo ${pkgs.systemd}/bin/systemctl start backup-media-unlock
          ;;
        lock)
          exec /run/wrappers/bin/sudo ${pkgs.systemd}/bin/systemctl stop backup-media-unlock
          ;;
        *)
          exec ${pkgs.btrbk}/share/btrbk/scripts/ssh_filter_btrbk.sh \
            --sudo --target --info \
            --restrict-path /mnt/laptop/pictures
          ;;
      esac
    '';
    # sudo matches the path it resolved, so allow both the store path and
    # the path `sudo -n btrfs` finds on the system profile.
    btrfsRules = cmd: [
      {
        command = cmd;
        options = ["NOPASSWD"];
      }
      {
        command = "/run/current-system/sw/bin/${baseNameOf cmd}";
        options = ["NOPASSWD"];
      }
    ];
  in {
    sops.secrets."backup/luksPassword" = {
      sopsFile = ./secrets.yaml;
    };

    # `sudo -n btrfs` looks the command up on the system profile.
    environment.systemPackages = [pkgs.btrfs-progs];

    systemd.services.backup-media-unlock = {
      description = "Unlock and mount backup media drive";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = pkgs.writeShellScript "backup-media-unlock" ''
          set -euo pipefail
          mapper=/dev/mapper/crypted-media
          pictures=/mnt/backup-media/@laptop-pictures
          cleanup() {
            mountpoint -q /mnt/laptop/pictures && ${pkgs.util-linux}/bin/umount /mnt/laptop/pictures || true
            mountpoint -q /mnt/backup-documents && ${pkgs.util-linux}/bin/umount /mnt/backup-documents || true
            mountpoint -q /mnt/backup-media && ${pkgs.util-linux}/bin/umount /mnt/backup-media || true
            ${pkgs.cryptsetup}/bin/cryptsetup status crypted-media >/dev/null 2>&1 \
              && ${pkgs.cryptsetup}/bin/cryptsetup close crypted-media || true
          }
          trap cleanup ERR
          if ! ${pkgs.cryptsetup}/bin/cryptsetup status crypted-media >/dev/null 2>&1; then
            ${pkgs.cryptsetup}/bin/cryptsetup open \
              /dev/disk/by-uuid/26bd9737-ebc5-41ac-a0ba-a51b8781ce5b \
              crypted-media \
              --key-file ${config.sops.secrets."backup/luksPassword".path}
          fi
          ${pkgs.coreutils}/bin/mkdir -p /mnt/backup-media /mnt/backup-documents /mnt/laptop/pictures
          if ! ${pkgs.util-linux}/bin/mountpoint -q /mnt/backup-media; then
            ${pkgs.util-linux}/bin/mount -o compress=zstd:3,noatime "$mapper" /mnt/backup-media
          fi
          if ! ${pkgs.btrfs-progs}/bin/btrfs subvolume show "$pictures" >/dev/null 2>&1; then
            ${pkgs.btrfs-progs}/bin/btrfs subvolume create "$pictures"
          fi
          # The other two paths stay mounts of the filesystem root, as the
          # previous unit did. Pictures has to be the subvolume itself, or
          # btrfs receive writes into the root of the Corsair filesystem.
          if ${pkgs.util-linux}/bin/mountpoint -q /mnt/laptop/pictures \
            && ! ${pkgs.util-linux}/bin/findmnt -n -o OPTIONS /mnt/laptop/pictures | ${pkgs.gnugrep}/bin/grep -q 'subvol=/\{0,1\}@laptop-pictures'; then
            ${pkgs.util-linux}/bin/umount /mnt/laptop/pictures
          fi
          if ! ${pkgs.util-linux}/bin/mountpoint -q /mnt/laptop/pictures; then
            ${pkgs.util-linux}/bin/mount -o subvol=@laptop-pictures,compress=zstd:3,noatime \
              "$mapper" /mnt/laptop/pictures
          fi
          if ! ${pkgs.util-linux}/bin/mountpoint -q /mnt/backup-documents; then
            ${pkgs.util-linux}/bin/mount -o compress=zstd:3,noatime "$mapper" /mnt/backup-documents
          fi
          trap - ERR
        '';
        ExecStop = pkgs.writeShellScript "backup-media-lock" ''
          set -uo pipefail
          fail=0
          for mount in /mnt/laptop/pictures /mnt/backup-documents /mnt/backup-media; do
            if ${pkgs.util-linux}/bin/mountpoint -q "$mount"; then
              ${pkgs.util-linux}/bin/umount "$mount" || fail=1
            fi
          done
          if [ "$fail" -ne 0 ]; then
            echo "umount failed; leaving crypted-media open" >&2
            exit 1
          fi
          if ${pkgs.cryptsetup}/bin/cryptsetup status crypted-media >/dev/null 2>&1; then
            ${pkgs.cryptsetup}/bin/cryptsetup close crypted-media
          fi
        '';
      };
    };

    users.groups.btrbk = {};
    users.users.btrbk = {
      isSystemUser = true;
      group = "btrbk";
      shell = pkgs.bash;
      openssh.authorizedKeys.keys = [
        ''command="${btrbkCmd}",no-port-forwarding,no-X11-forwarding,no-agent-forwarding ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIE47s9CUtd3+YxUJvm2Ty5m6BUxpooB0unD9u53uEYUM backup@x1-carbon''
      ];
    };

    security.sudo.extraRules = [
      {
        users = ["btrbk"];
        commands =
          [
            {
              command = "${pkgs.systemd}/bin/systemctl start backup-media-unlock";
              options = ["NOPASSWD"];
            }
            {
              command = "${pkgs.systemd}/bin/systemctl stop backup-media-unlock";
              options = ["NOPASSWD"];
            }
          ]
          ++ btrfsRules "${pkgs.btrfs-progs}/bin/btrfs"
          ++ btrfsRules "${pkgs.coreutils}/bin/mkdir"
          ++ btrfsRules "${pkgs.coreutils}/bin/readlink";
      }
    ];
  };
}
