{
  # wg0 is the Silke path, wg1 is the roadwarrior, wg2 is the link to
  # m920q-home. The generic forwarding and anti-spoof sysctls come from the
  # router role. Conntrack is judged before the anti-spoof drop: that drop
  # is right for new inbound connections, and it also matches replies to
  # connections this router opened itself.
  flake.modules.nixos.m920qParentsFirewall = {
    boot.kernel.sysctl = {
      "net.ipv4.conf.wan0.rp_filter" = 1;
      # Loose mode on the bridge: return paths differ once traffic can leave
      # through a tunnel rather than through wan0.
      "net.ipv4.conf.br-lan.rp_filter" = 2;
      "net.ipv4.conf.wan0.send_redirects" = 0;
      "net.ipv4.conf.wan0.accept_redirects" = 0;
      "net.ipv4.conf.wan0.accept_source_route" = 0;
      "net.ipv4.conf.wan0.log_martians" = 1;
    };

    networking.nftables.tables = {
      filter = {
        family = "inet";
        content = ''
          chain input {
            type filter hook input priority filter; policy drop;

            iif "lo" accept
            ct state established,related accept

            iifname "wan0" ip saddr {
              0.0.0.0/8, 10.0.0.0/8, 127.0.0.0/8, 169.254.0.0/16,
              172.16.0.0/12, 192.168.0.0/16, 224.0.0.0/4, 240.0.0.0/4,
              255.255.255.255/32
            } log prefix "SPOOF-INP: " drop comment "anti-spoofing"

            iifname "wan0" udp dport 51437 accept comment "wg2 site-to-site"
            iifname "wan0" udp dport 51434 accept comment "WireGuard from Internet"
            iifname "wan0" udp dport 51435 accept comment "WireGuard roadwarrior from Internet"

            iifname "wg2" accept comment "wg2 to router"
            iifname "wg0" accept comment "WireGuard tunnel to m920q host"
            iifname "wg1" accept comment "WireGuard roadwarrior to m920q host"

            iifname { "br-lan", "lan0", "lan1", "lan2", "lan3" } accept comment "LAN to router"

            iifname "wan0" ct state new meter ipv4-wan-new { ip saddr limit rate 10/second burst 25 packets } accept comment "rate-limit new connections from Internet"
            iifname "wan0" ct state new log prefix "RATE-LIMIT-EXCEED: " flags all drop comment "log & drop excess new WAN connections"

            iifname "wan0" log prefix "DROP-WAN-UNWANTED: " drop comment "log & drop all other WAN input"
          }

          chain forward {
            type filter hook forward priority filter; policy drop;

            iifname "wg0" oifname "wan0" tcp flags syn tcp option maxseg size set rt mtu comment "MSS clamp wg0 to WAN"
            iifname "wan0" oifname "wg0" tcp flags syn tcp option maxseg size set rt mtu comment "MSS clamp WAN to wg0"

            ct state established,related accept
            iifname "br-lan" oifname { "wan0", "wg0" } accept
            iifname "wg0" oifname "br-lan" accept
            iifname "wg0" oifname "wan0" accept
            iifname "wg0" oifname "wg1" accept comment "site-to-site to roadwarrior"
            iifname "wg1" oifname "wan0" accept comment "roadwarrior to WAN"
            iifname "wg1" oifname "br-lan" accept comment "roadwarrior to LAN"
            iifname "wg1" oifname "wg0" accept comment "roadwarrior to site-to-site tunnel"
            iifname "wg2" oifname "br-lan" accept
            iifname "br-lan" oifname "wg2" accept
          }
        '';
      };

      nat = {
        family = "ip";
        content = ''
          chain postrouting {
            type nat hook postrouting priority srcnat; policy accept;
            ip saddr 192.168.70.0/24 oifname "wan0" masquerade comment "NAT LAN clients to WAN"
            ip saddr 192.168.41.0/24 oifname "wan0" masquerade comment "NAT silke LAN clients to WAN"
            ip saddr 10.200.0.0/24 oifname "wan0" masquerade comment "NAT site-to-site tunnel to WAN"
            ip saddr 10.201.0.0/24 oifname "wan0" masquerade comment "NAT roadwarrior clients to WAN"
          }
        '';
      };
    };
  };
}
