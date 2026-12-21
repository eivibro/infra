{
  # wg1 carries the roadwarrior clients (the phone at 10.202.0.2, l390-work
  # at 10.202.0.3, l13-work at 10.202.0.4, and x1-carbon at 10.202.0.5).
  # 10.202.0.6 is the rescue live USB. The private key is in
  # modules/machines/rescue/secrets.yaml and is age-passphrase encrypted
  # onto the stick. This host only has the public key.
  # wg2 is the site-to-site link to the m920q
  # at the parents' house and takes over what the pfSense
  # WG_HAAKONSVEI_M920Q tunnel does today.
  #
  # Both private keys come from sops.
  flake.modules.nixos.m920qHomeWireguard = {config, ...}: {
    # networkd reads PrivateKeyFile as systemd-network when it creates the
    # netdev, so a root-only secret yields an interface with no key and no
    # obvious error.
    sops.secrets = let
      forNetworkd = {
        sopsFile = ./secrets.yaml;
        owner = "systemd-network";
        group = "systemd-network";
        mode = "0400";
        restartUnits = ["systemd-networkd.service"];
      };
    in {
      "wireguard/wg1" = forNetworkd;
      "wireguard/wg2" = forNetworkd;
    };

    systemd.network.netdevs = {
      "30-wg1" = {
        netdevConfig = {
          Kind = "wireguard";
          Name = "wg1";
        };
        wireguardConfig = {
          PrivateKeyFile = config.sops.secrets."wireguard/wg1".path;
          ListenPort = 51436;
        };
        wireguardPeers = [
          {
            # Phone.
            PublicKey = "aUIYehx6eqdlmCKNu+erVL9a6grudv/XwBOivY1hBkU=";
            AllowedIPs = ["10.202.0.2/32"];
            PersistentKeepalive = 25;
          }
          {
            # l390-work. The laptop dials in, so this side has no Endpoint.
            PublicKey = "T9VV9sDAwlcxUws8eNjNsDkkCHjO2+Pw+rjpN65tlBE=";
            AllowedIPs = ["10.202.0.3/32"];
            PersistentKeepalive = 25;
          }
          {
            # l13-work. Dials in like l390-work; its private key is
            # wireguard/home in its own secrets.yaml.
            PublicKey = "vg1DnJdbbjXUCUvxFSlXWR1jdTqp50WYC681szRkO1w=";
            AllowedIPs = ["10.202.0.4/32"];
            PersistentKeepalive = 25;
          }
          {
            # x1-carbon. Dials in like the other laptops; its private key
            # is wireguard/home in its own secrets.yaml.
            PublicKey = "FAqoWHSBcakahZ0/VYaTH8IL1X11E1NNCDvwUXyx1B8=";
            AllowedIPs = ["10.202.0.5/32"];
            PersistentKeepalive = 25;
          }
          {
            # Rescue live USB. Dials in; its private key is age-passphrase
            # encrypted on the stick, not stored on this host.
            PublicKey = "DxusRQO+v8Ca97fMafEbMU2XuYzLp8MEYzkz8QMIPE0=";
            AllowedIPs = ["10.202.0.6/32"];
            PersistentKeepalive = 25;
          }
        ];
      };

      "40-wg2" = {
        netdevConfig = {
          Kind = "wireguard";
          Name = "wg2";
        };
        wireguardConfig = {
          PrivateKeyFile = config.sops.secrets."wireguard/wg2".path;
          ListenPort = 51437;
        };
        wireguardPeers = [
          {
            PublicKey = "0kd/HJkbp8uPx+rtWsjjrc8SNULocOvrb/7PddHYoyQ=";
            Endpoint = "wireguard.ebrox.xyz:51437";
            AllowedIPs = [
              "10.203.0.2/32"
              "192.168.70.0/24"
            ];
            PersistentKeepalive = 25;
          }
        ];
      };
    };

    systemd.network.networks = {
      "30-wg1" = {
        matchConfig.Name = "wg1";
        address = ["10.202.0.1/24"];
        networkConfig.IPv4Forwarding = true;
      };

      "40-wg2" = {
        matchConfig.Name = "wg2";
        address = ["10.203.0.1/24"];
        networkConfig.IPv4Forwarding = true;
        routes = [
          {Destination = "192.168.70.0/24";}
        ];
      };
    };
  };
}
