{
  # wg0 is the Silke path. wg1 is the roadwarrior, and this machine is
  # 10.201.0.1/24. An uncommitted edit in the previous tree set that address
  # to 10.201.0.2/24, which is the peer. That edit is not taken.
  #
  # wg2 is this machine's end of the site-to-site link to m920q-home. Home
  # dials wireguard.ebrox.xyz and keeps the tunnel up, so the endpoint below
  # is left as written even though that address is no longer home's WAN.
  # The private key stays the file the tunnel already uses.
  #
  # The wg0 and wg1 private keys are the ones the previous configuration
  # installed from sops.
  flake.modules.nixos.m920qParentsWireguard = {config, ...}: {
    # networkd reads PrivateKeyFile as systemd-network when it creates the
    # netdev, so a root-only secret yields an interface with no key.
    sops.secrets = let
      forNetworkd = {
        sopsFile = ./secrets.yaml;
        owner = "systemd-network";
        group = "systemd-network";
        mode = "0400";
        restartUnits = ["systemd-networkd.service"];
      };
    in {
      "wireguard/tunnel/haakonsvei" = forNetworkd;
      "wireguard/external-haakonsvei/interface" = forNetworkd;
    };

    systemd.network.netdevs = {
      wg0 = {
        netdevConfig = {
          Kind = "wireguard";
          Name = "wg0";
        };
        wireguardConfig = {
          PrivateKeyFile = config.sops.secrets."wireguard/tunnel/haakonsvei".path;
          ListenPort = 51434;
        };
        wireguardPeers = [
          {
            PublicKey = "tLNNGNbIwqyMaHLGSGrB7/XfRiuFTW7YyXIzQt3hAzE=";
            AllowedIPs = ["192.168.41.0/24" "192.168.44.0/24" "10.200.0.1/32"];
            Endpoint = "wireguard.brox.tech:51434";
            PersistentKeepalive = 25;
          }
        ];
      };

      wg1 = {
        netdevConfig = {
          Kind = "wireguard";
          Name = "wg1";
        };
        wireguardConfig = {
          PrivateKeyFile = config.sops.secrets."wireguard/external-haakonsvei/interface".path;
          ListenPort = 51435;
        };
        wireguardPeers = [
          {
            PublicKey = "+tuTjpk6mA0CAwft6a9XJxpDQpka28FprVlRW0NEqQ8=";
            AllowedIPs = ["10.201.0.2/32"];
          }
        ];
      };

      wg2 = {
        netdevConfig = {
          Kind = "wireguard";
          Name = "wg2";
        };
        wireguardConfig = {
          PrivateKeyFile = "/etc/wireguard/wg2-private.key";
          ListenPort = 51437;
        };
        wireguardPeers = [
          {
            PublicKey = "yZJb1sc1CK2HSXJQA00D/WjNSQvm+w7hkS1HcrJzIUY=";
            Endpoint = "82.148.170.51:51437";
            AllowedIPs = ["10.203.0.1/32" "192.168.80.0/24"];
          }
        ];
      };
    };

    systemd.network.networks = {
      wg0 = {
        matchConfig.Name = "wg0";
        address = ["10.200.0.2/24"];
        routes = [
          {Destination = "192.168.41.0/24";}
          {Destination = "192.168.44.0/24";}
        ];
      };

      wg1 = {
        matchConfig.Name = "wg1";
        address = ["10.201.0.1/24"];
      };

      wg2 = {
        matchConfig.Name = "wg2";
        address = ["10.203.0.2/24"];
        networkConfig.IPv4Forwarding = true;
        routes = [
          {Destination = "192.168.80.0/24";}
        ];
      };
    };
  };
}
