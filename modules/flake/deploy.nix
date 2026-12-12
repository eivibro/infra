{
  perSystem = {
    lib,
    pkgs,
    ...
  }: {
    # Installs a host with nixos-anywhere, placing that host's SSH host key on
    # the target before the first boot.
    #
    # The key has to exist beforehand rather than being generated during the
    # install, because it is also the host's age identity: secrets can only be
    # encrypted to a host whose key is already known. Pre-placing it means the
    # very first activation can already decrypt, which matters for secrets
    # marked neededForUsers — a host that cannot read those comes up with no
    # password set on any account.
    #
    # The public half is also written to /root/.ssh/authorized_keys, so a fresh
    # install is reachable over SSH straight after the first boot instead of
    # being console-only until someone seeds the key by hand.
    apps.deploy.program = lib.getExe (pkgs.writeShellApplication {
      name = "deploy";

      runtimeInputs = [
        pkgs.openssh
        pkgs.ssh-to-age
      ];

      text = ''
        host=''${1:-}
        target=''${2:-}
        diskKey=''${3:-}

        if [ -z "$host" ] || [ -z "$target" ]; then
          echo "usage: nix run .#deploy -- <host> <user@address> [disk-key-file]" >&2
          echo "   eg: nix run .#deploy -- m920q-router root@192.168.10.1" >&2
          echo "" >&2
          echo "disk-key-file is optional; pass it for hosts whose disko config" >&2
          echo "reads a LUKS passphrase from /tmp/secret.key (laptopDisko and" >&2
          echo "friends). It is uploaded to that path on the target via" >&2
          echo "nixos-anywhere's --disk-encryption-keys." >&2
          exit 2
        fi

        if [ -n "$diskKey" ] && [ ! -f "$diskKey" ]; then
          echo "No such disk key file: $diskKey" >&2
          exit 1
        fi

        keydir="''${NIXOS_HOST_KEYS:-$HOME/.local/share/nixos-host-keys}/$host"
        key="$keydir/ssh_host_ed25519_key"

        if [ ! -f "$key" ]; then
          echo "No host key for '$host' at $key" >&2
          echo >&2
          echo "Create one, then add the age key it prints to .sops.yaml and" >&2
          echo "re-encrypt whatever secrets this host has to read:" >&2
          echo >&2
          echo "  mkdir -p $keydir" >&2
          echo "  ssh-keygen -t ed25519 -N \"\" -C $host -f $key" >&2
          echo "  ssh-to-age -i $key.pub" >&2
          exit 1
        fi

        extra=$(mktemp -d)
        trap 'rm -rf "$extra"' EXIT

        install -d -m 0755 "$extra/etc/ssh"
        install -m 0600 "$key" "$extra/etc/ssh/ssh_host_ed25519_key"
        install -m 0644 "$key.pub" "$extra/etc/ssh/ssh_host_ed25519_key.pub"

        # nixos-anywhere preserves modes; sshd's StrictModes wants 0700 on
        # /root/.ssh and 0600 on authorized_keys or the key is silently
        # ignored. A re-run over an existing install is fine: disko wipes the
        # disk anyway, so nothing pre-existing can be clobbered here.
        install -d -m 0700 "$extra/root/.ssh"
        install -m 0600 "$key.pub" "$extra/root/.ssh/authorized_keys"

        echo "deploying $host to $target"
        echo "host age identity: $(ssh-to-age -i "$key.pub")"

        args=(--flake ".#$host" --extra-files "$extra")
        if [ -n "$diskKey" ]; then
          args+=(--disk-encryption-keys /tmp/secret.key "$diskKey")
        fi

        exec nix run github:nix-community/nixos-anywhere -- "''${args[@]}" "$target"
      '';
    });
  };
}
