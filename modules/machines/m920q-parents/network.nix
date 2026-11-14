{
  # Flat LAN on every port, including lan3. This machine has no VLAN trunk,
  # so lan3 is a bridge member. The MACs are this machine's.
  flake.modules.nixos.m920qParentsNetwork = {
    systemd.network.links = {
      "10-wan" = {
        matchConfig.MACAddress = "00:e2:59:02:7b:89";
        linkConfig.Name = "wan0";
      };
      "10-lan0" = {
        matchConfig.MACAddress = "00:e2:59:02:7b:88";
        linkConfig.Name = "lan0";
      };
      "10-lan1" = {
        matchConfig.MACAddress = "00:e2:59:02:7b:87";
        linkConfig.Name = "lan1";
      };
      "10-lan2" = {
        matchConfig.MACAddress = "00:e2:59:02:7b:86";
        linkConfig.Name = "lan2";
      };
      "10-lan3" = {
        matchConfig.MACAddress = "8c:16:45:b4:6b:60";
        linkConfig.Name = "lan3";
      };
    };

    systemd.network.netdevs.br-lan.netdevConfig = {
      Name = "br-lan";
      Kind = "bridge";
    };

    systemd.network.networks = {
      "10-lan-port0" = {
        matchConfig.Name = "lan0";
        networkConfig.Bridge = "br-lan";
      };
      "10-lan-port1" = {
        matchConfig.Name = "lan1";
        networkConfig.Bridge = "br-lan";
      };
      "10-lan-port2" = {
        matchConfig.Name = "lan2";
        networkConfig.Bridge = "br-lan";
      };
      "10-lan-port3" = {
        matchConfig.Name = "lan3";
        networkConfig.Bridge = "br-lan";
      };

      "20-br-lan" = {
        matchConfig.Name = "br-lan";
        address = ["192.168.70.1/24"];
        networkConfig.ConfigureWithoutCarrier = true;
      };

      "30-wan" = {
        matchConfig.Name = "wan0";
        networkConfig.DHCP = "ipv4";
        dhcpV4Config.UseDNS = false;
      };
    };

    services.dnsmasq = {
      enable = true;
      settings = {
        log-queries = true;
        interface = ["br-lan"];
        bind-interfaces = true;
        listen-address = ["127.0.0.1" "192.168.70.1"];
        dhcp-range = ["192.168.70.100,192.168.70.200,12h"];
        local-service = true;
        server = ["1.1.1.1" "8.8.8.8"];
        domain-needed = true;
        bogus-priv = true;
        all-servers = true;
      };
    };
  };
}
