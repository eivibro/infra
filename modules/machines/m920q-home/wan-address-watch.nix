{
  # Publishes the publicly visible address to wireguard.brox.tech and warns
  # when it changes.
  #
  # Certificate renewal still depends on a Namecheap API allowlist maintained
  # by hand, so the ntfy alert stays. Dynamic DNS uses its own password and
  # accepts the update from any address, which is what lets the A record move
  # without that allowlist.
  #
  # The address is the one Namecheap sees as the source of the update, not the
  # address configured on wan0. wan0 can sit in 100.64.0.0/10 while the ISP
  # translates outbound traffic to a different address. Publishing the wan0
  # address puts an unroutable value in DNS. Omitting the ip parameter makes
  # Namecheap record the source address, which is also the address its API
  # allowlist checks.
  #
  # The host record in Namecheap has to be an "A + Dynamic DNS" record for
  # "wireguard", and the password below is the domain's Dynamic DNS password,
  # not the API key.
  flake.modules.nixos.m920qHomeWanAddressWatch = {
    config,
    pkgs,
    ...
  }: let
    # ntfy topic to publish to. Subscribe to this on your phone. Posted
    # straight to the service host rather than through nginx, so an alert does
    # not depend on the proxy being healthy.
    topic = "brox-router-alerts";
    ddnsPassword = config.sops.secrets."namecheap/ddns-password".path;
  in {
    sops.secrets."namecheap/ddns-password" = {
      sopsFile = ./secrets.yaml;
      mode = "0400";
      # A oneshot has nothing to restart into, but starting it again picks up
      # a replaced password and retries a publish that the last run missed.
      restartUnits = ["wan-address-watch.service"];
    };

    systemd.services.wan-address-watch = {
      description = "Publish the WAN address and warn when it changes";

      after = [
        "network-online.target"
        "sops-install-secrets.service"
      ];
      wants = ["network-online.target"];

      # Every command the script calls, named explicitly. A unit's PATH is not
      # the login shell's.
      path = [
        pkgs.coreutils
        pkgs.curl
      ];

      serviceConfig = {
        Type = "oneshot";
        StateDirectory = "wan-address-watch";
      };

      script = ''
            set -u

            # "address" is the last value we managed to announce. The update
            # runs on every tick because the public address can change while
            # wan0's address stays the same.
            notified="$STATE_DIRECTORY/address"
            previous=$(cat "$notified" 2>/dev/null || true)

            umask 077
            cfg="$STATE_DIRECTORY/curl.cfg"
            pass=$(cat ${ddnsPassword})
            pass="''${pass%%$'\n'}"
            {
              printf '%s\n' \
                'silent' \
                'show-error' \
                'max-time = 15' \
                'get' \
                'url = "https://dynamicdns.park-your-domain.com/update"' \
                'data-urlencode = "host=wireguard"' \
                'data-urlencode = "domain=brox.tech"'
              printf 'data-urlencode = "password=%s"\n' "$pass"
            } > "$cfg"
            unset pass
            if ! response=$(curl --config "$cfg"); then
              rm -f "$cfg"
              echo "Namecheap Dynamic DNS request failed"
              exit 1
            fi
            rm -f "$cfg"
            case "$response" in
              *'<ErrCount>0</ErrCount>'*) ;;
              *)
                echo "Namecheap rejected the Dynamic DNS update:"
                printf '%s\n' "$response"
                exit 1
                ;;
            esac

            address="''${response#*<IP>}"
            address="''${address%%</IP>*}"
            address=$(printf '%s' "$address" | tr -d '[:space:]')
            case "$address" in
              *.*.*.*) ;;
              *)
                echo "Namecheap accepted the update but returned no address:"
                printf '%s\n' "$response"
                exit 1
                ;;
            esac
            echo "wireguard.brox.tech set to $address"

            if [ "$address" = "$previous" ]; then
              exit 0
            fi

            # Nothing recorded yet means first run, not a change worth waking
            # anyone for.
            if [ -z "$previous" ]; then
              printf '%s' "$address" > "$notified"
              exit 0
            fi

            if curl -fsS --max-time 15 \
              -H 'Title: Router WAN address changed' \
              -H 'Priority: high' \
              -H 'Tags: warning' \
              -d "$previous -> $address

            wireguard.brox.tech was updated.
            Add the new address to the Namecheap API allowlist, or renewal of the
            *.brox.tech certificate will be refused." \
              'http://${config.homeServices.host}:8085/${topic}'
            then
              printf '%s' "$address" > "$notified"
            fi
      '';
    };

    systemd.timers.wan-address-watch = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "3m";
        OnUnitActiveSec = "15m";
        Persistent = true;
      };
    };
  };
}
