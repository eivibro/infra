{
  # Node exporter comes from the router role. Grafana refuses to start
  # without a secret key on this nixpkgs. grafana/secretKey is the key the
  # previous configuration installed.
  flake.modules.nixos.m920qParentsMonitoring = {config, ...}: {
    sops.secrets."grafana/secretKey" = {
      sopsFile = ./secrets.yaml;
      owner = "grafana";
      restartUnits = ["grafana.service"];
    };

    services.prometheus = {
      enable = true;
      port = 9090;
      exporters.wireguard = {
        enable = true;
        port = 9586;
      };
      scrapeConfigs = [
        {
          job_name = "m920q";
          static_configs = [{targets = ["localhost:9100"];}];
        }
        {
          job_name = "wireguard";
          static_configs = [{targets = ["localhost:9586"];}];
        }
      ];
    };

    services.grafana = {
      enable = true;
      settings = {
        server = {
          http_addr = "192.168.70.1";
          http_port = 3000;
        };
        security.secret_key = "$__file{${config.sops.secrets."grafana/secretKey".path}}";
      };
      provision = {
        enable = true;
        datasources.settings.datasources = [
          {
            name = "Prometheus";
            type = "prometheus";
            url = "http://localhost:9090";
            isDefault = true;
          }
        ];
      };
    };
  };
}
