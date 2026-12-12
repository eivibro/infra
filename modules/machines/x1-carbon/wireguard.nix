{
  # Adapted from l390WorkWireguard/l13WorkWireguard: the same roadwarrior
  # profile shape — a full tunnel to m920q-home's wg1, router DNS over the
  # tunnel, with a negative dns-priority so that resolver is preferred
  # while the tunnel is up. The LAN dnsmasq at 192.168.80.1 is a second
  # entry purely as a fallback: if the tunnel dies, the endpoint name
  # (wireguard.brox.tech) can still be re-resolved and the connection can
  # re-establish itself instead of deadlocking on a resolver that only
  # lives behind the tunnel. Both entries are the router's own dnsmasq,
  # so answers are identical. The phone is 10.202.0.2, l390-work is
  # 10.202.0.3, l13-work is 10.202.0.4, this laptop is 10.202.0.5.
  #
  # The router side needs a peer entry for this laptop's public key with
  # address 10.202.0.5, which lives in m920q-home's config, not here.
  #
  # The profile template in the Nix store contains only
  # $WG_HOME_PRIVATE_KEY. Activation writes the real key into the
  # root-only runtime profile. NetworkManager's secret agent never
  # answered on the l390 either, so the key has to be in the profile
  # itself.
  #
  # The peer section is named with the router's public key. Any other
  # name is discarded. NetworkManager also keeps a copy of a loaded
  # profile under /etc, and that copy is the one that kept losing the
  # peer on l390-work, so activation removes it before reloading.
  flake.modules.nixos.x1CarbonWireguard = {
    config,
    lib,
    pkgs,
    ...
  }: let
    privateKey = config.sops.secrets."wireguard/home".path;
    profileUuid = "980b5194-4218-4fb7-ae36-1919050e7961";
  in {
    sops.secrets."wireguard/home" = {
      sopsFile = ./secrets.yaml;
      owner = "root";
      mode = "0400";
      restartUnits = [
        "wireguard-home-env.service"
        "NetworkManager-ensure-profiles.service"
      ];
    };

    networking.networkmanager.ensureProfiles.profiles.home-wireguard = {
      connection = {
        id = "home";
        type = "wireguard";
        uuid = profileUuid;
        interface-name = "wg-home";
        autoconnect = true;
      };
      wireguard.private-key = "$WG_HOME_PRIVATE_KEY";
      "wireguard-peer.WZCCzJiqDPyGevUO9ugZoENESyu40rRmNq9/hNWyRUU=" = {
        endpoint = "wireguard.brox.tech:51436";
        allowed-ips = "0.0.0.0/0;::/0;";
        persistent-keepalive = 25;
      };
      ipv4 = {
        method = "manual";
        address1 = "10.202.0.5/32";
        dns = "10.202.0.1;192.168.80.1;";
        dns-priority = -50;
      };
      ipv6.method = "disabled";
    };

    systemd.services.wireguard-home-env = {
      description = "Environment file for the home WireGuard profile";
      requiredBy = ["NetworkManager-ensure-profiles.service"];
      before = ["NetworkManager-ensure-profiles.service"];
      after = ["sops-install-secrets.service"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        umask 077
        printf 'WG_HOME_PRIVATE_KEY=%s\n' "$(tr -d '\n' < ${privateKey})" \
          > /run/wireguard-home.env
      '';
    };

    systemd.services.NetworkManager-ensure-profiles = {
      requires = ["wireguard-home-env.service"];
      after = ["wireguard-home-env.service"];
      serviceConfig = {
        EnvironmentFile = lib.mkForce ["/run/wireguard-home.env"];
        ExecStartPre = pkgs.writeShellScript "drop-stale-home-wireguard" ''
          shopt -s nullglob
          for f in /etc/NetworkManager/system-connections/*.nmconnection; do
            if grep -q -e ${lib.escapeShellArg profileUuid} -e 'wireguard-peer.m920q-home' "$f"; then
              rm -f -- "$f"
            fi
          done
        '';
      };
    };

    environment.systemPackages = [pkgs.wireguard-tools];
  };
}
