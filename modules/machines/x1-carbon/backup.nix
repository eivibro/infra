{
  # sudo backup-pictures snapshots /home/eivbro/Pictures and sends it to
  # @laptop-pictures on m920q-parents. There is no timer. The parents'
  # machine has to be switched first: its btrbk login still refuses the
  # receive until that generation is running.
  #
  # Local snapshots live on the root subvolume, which is the same btrfs
  # filesystem as /home. The latest one is always kept so the next run can
  # send an increment, and anything older than 14 days is deleted here.
  # Received snapshots on the parents' disk are kept.
  flake.modules.nixos.x1CarbonBackup = {pkgs, ...}: let
    picturesConf = pkgs.writeTextFile {
      name = "btrbk-pictures.conf";
      text = ''
        backend btrfs-progs
        backend_remote btrfs-progs-sudo
        ssh_identity /run/secrets/ssh/backup-x1-carbon
        ssh_user btrbk
        snapshot_create onchange
        snapshot_preserve_min latest
        snapshot_preserve 14d
        target_preserve_min all

        volume /home/eivbro
          snapshot_dir /var/lib/btrbk/pictures
          subvolume Pictures
            target ssh://m920q-backup/mnt/laptop/pictures
      '';
      checkPhase = ''
        set +e
        ${pkgs.btrbk}/bin/btrbk -c "$out" dryrun
        # btrbk exits 2 when the file does not parse. A missing volume
        # during the build is expected and is not a parse error.
        if [[ $? == 2 ]]; then
          echo "btrbk configuration is invalid:"
          cat "$out"
          exit 1
        fi
        set -e
      '';
    };
  in {
    environment.etc."btrbk/pictures.conf".source = picturesConf;

    systemd.tmpfiles.rules = [
      "d /var/lib/btrbk 0755 root root -"
      "d /var/lib/btrbk/pictures 0755 root root -"
    ];

    environment.systemPackages = [
      pkgs.btrbk
      (pkgs.writeShellScriptBin "backup-pictures" ''
        set -eu
        if [ "$(id -u)" -ne 0 ]; then
          echo "backup-pictures must run as root: sudo backup-pictures" >&2
          exit 1
        fi
        exec 9>/run/backup-pictures.lock
        ${pkgs.util-linux}/bin/flock -n 9 || {
          echo "backup-pictures is already running" >&2
          exit 1
        }
        ${pkgs.coreutils}/bin/mkdir -p /var/lib/btrbk/pictures
        echo "Backing up /home/eivbro/Pictures to m920q-backup."
        ${pkgs.openssh}/bin/ssh -o BatchMode=yes m920q-backup unlock
        code=0
        ${pkgs.btrbk}/bin/btrbk -c /etc/btrbk/pictures.conf run || code=$?
        if ! ${pkgs.openssh}/bin/ssh -o BatchMode=yes m920q-backup lock; then
          echo "The backup volume stayed unlocked. Run: sudo ssh m920q-backup lock" >&2
          [ "$code" -eq 0 ] && code=1
        fi
        exit "$code"
      '')
    ];
  };
}
