{
  # Same roadwarrior profile as the phone: a full tunnel to m920q-home's
  # wg1. The phone is 10.202.0.2; this laptop is 10.202.0.3. DNS is the
  # router address on the tunnel, which is where dnsmasq answers
  # *.brox.tech. A negative dns-priority makes that resolver preferred
  # while the tunnel is up, so queries do not leave through the network
  # the laptop is sitting on. The LAN dnsmasq at 192.168.80.1 is a second
  # entry purely as a fallback: if the tunnel dies, the endpoint name
  # (wireguard.brox.tech) can still be re-resolved and the connection can
  # re-establish itself instead of deadlocking on a resolver that only
  # lives behind the tunnel. Both entries are the router's own dnsmasq,
  # so answers are identical.
  #
  # The profile template in the Nix store contains only
  # $WG_HOME_PRIVATE_KEY. Activation writes the real key into the
  # root-only runtime profile. NetworkManager's secret agent never
  # answered on this machine ("No agents were available"), so the key
  # has to be in the profile itself.
  #
  # The peer section is named with the router's public key. Any other
  # name is discarded, which is what happened to wireguard-peer.m920q-home.
  # NetworkManager also keeps a copy under /etc once it has loaded a
  # profile, and that copy is the one that kept losing the peer, so
  # activation removes it before reloading.
  flake.modules.nixos.l390WorkWireguard = {
    config,
    lib,
    pkgs,
    ...
  }: let
    privateKey = config.sops.secrets."wireguard/home".path;
    profileUuid = "4c2f6750-6997-4ae8-9c0b-59eb41f1ba31";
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
        address1 = "10.202.0.3/32";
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
        # The module sets this from ensureProfiles.environmentFiles, which
        # is empty. The runtime file does not exist at evaluation time, so
        # it cannot go through that option.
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
