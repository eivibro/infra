{
  # The wildcard certificate that currently lives on pfSense, for the handful
  # of services reached by name on the LAN. DNS-01 because none of them are
  # published to the internet, so there is no inbound path for HTTP-01.
  flake.modules.nixos.m920qHomeCertificates = {
    config,
    pkgs,
    ...
  }: let
    # Same topic as the WAN address watcher. Posted straight to the service
    # host rather than through nginx, so the alert does not depend on the
    # certificate that just failed to renew.
    topic = "brox-router-alerts";
  in {
    sops.secrets = {
      "namecheap/api-user".sopsFile = ./secrets.yaml;
      "namecheap/api-key".sopsFile = ./secrets.yaml;
    };

    # The renew service exits 0 when the certificate is not due yet, and
    # restarts itself 12 hours after a real failure. Notify on that failure,
    # then at most daily until a run succeeds.
    systemd.services."acme-order-renew-brox.tech" = {
      onFailure = ["acme-renew-failed.service"];
      onSuccess = ["acme-renew-ok.service"];
    };

    systemd.services.acme-renew-failed = {
      description = "Notify when ACME renewal fails";
      path = [
        pkgs.coreutils
        pkgs.curl
      ];
      serviceConfig = {
        Type = "oneshot";
        StateDirectory = "acme-renew-failed";
      };
      script = ''
        set -u
        stamp="$STATE_DIRECTORY/last"
        now=$(date +%s)
        if [ -e "$stamp" ]; then
          last=$(cat "$stamp")
          if [ $((now - last)) -lt 86400 ]; then
            echo "renewal failure already reported"
            exit 0
          fi
        fi
        if curl -fsS --max-time 15 \
          -H 'Title: Certificate renewal failed' \
          -H 'Priority: high' \
          -H 'Tags: warning' \
          -d 'Renewal of *.brox.tech failed.
        journalctl -u acme-order-renew-brox.tech' \
          'http://${config.homeServices.host}:8085/${topic}'
        then
          printf '%s' "$now" > "$stamp"
        fi
      '';
    };

    systemd.services.acme-renew-ok = {
      description = "Forget a reported ACME renewal failure";
      path = [pkgs.coreutils];
      serviceConfig = {
        Type = "oneshot";
        StateDirectory = "acme-renew-failed";
      };
      script = ''
        rm -f "$STATE_DIRECTORY/last"
      '';
    };

    security.acme = {
      acceptTerms = true;
      defaults.email = "eivbro@gmail.com";
      # Let's Encrypt allows 5 failed validations per hostname per hour.
      # The module default retries after 15 minutes, which spends that
      # allowance in the first hour. Twice a day stays clear of it.
      defaults.renewIntervalFailed = "12h";

      certs."brox.tech" = {
        # One wildcard rather than a certificate per name: Let's Encrypt counts
        # certificates per set of names, and six subdomains would otherwise eat
        # the rate limit on every reissue.
        domain = "*.brox.tech";

        dnsProvider = "namecheap";

        # credentialFiles strips the _FILE suffix and hands lego
        # NAMECHEAP_API_USER and NAMECHEAP_API_KEY through systemd credentials,
        # so the values never reach a unit's environment or the store.
        credentialFiles = {
          NAMECHEAP_API_USER_FILE = config.sops.secrets."namecheap/api-user".path;
          NAMECHEAP_API_KEY_FILE = config.sops.secrets."namecheap/api-key".path;
        };

        # nginx reads the key, so it needs to be in the owning group.
        group = "nginx";
      };
    };
  };
}
