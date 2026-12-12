{
  # Naturfag (github:eivibro/naturfag, private), served at
  # https://naturfag.ebrox.xyz through the existing Cloudflare tunnel
  # "school-scheduler". PASSWORD PROTECTED (HTTP Basic Auth in static-web-server,
  # one shared user) because some images are scanned from a textbook.
  #
  # It deploys itself rather than riding on this flake's lock. A pull timer
  # fetches master with a read-only deploy key, publishes the app files, health-
  # checks the new tree and switches to it, rolling back if it does not come
  # up. A push to master is live within a couple of minutes, without touching
  # this repository or running nixos-rebuild. Only changes to how it is hosted
  # (port, secrets, tunnel) go through here.
  flake.modules.nixos.masterchiefNaturfag = {
    config,
    lib,
    pkgs,
    ...
  }: let
    port = 8092; # 8080 is Open WebUI, 8090 is the planner, 8091 is matteverkstedet
    hostname = "naturfag.ebrox.xyz";
    tunnelId = "699e3330-465d-4008-b13a-f9bdfa74edaa"; # tunnel "school-scheduler"
    remote = "git@github.com:eivibro/naturfag.git";
    branch = "master";

    deployDir = "/var/lib/naturfag-deploy"; # root: checkout, published trees, `current`

    # Only these paths are published from the repo (the repo also holds verktoy/,
    # LES-MEG.md, energi-okt1-2.html and README.md, which must not be served).
    # If the app gets a new runtime directory, add it here.
    publish = "index.html css js okter img";

    # Non-secret server config. Basic auth is NOT here; it comes from the sops
    # env file below. The built-in cache-control headers are turned off and
    # everything gets `private, no-store`, so Cloudflare never caches content
    # that is behind the password.
    serverConfig = pkgs.writeText "naturfag-sws.toml" ''
      [general]
      cache-control-headers = false
      directory-listing = false

      [advanced]

      [[advanced.headers]]
      source = "**/*"
      [advanced.headers.headers]
      Cache-Control = "private, no-store"
      X-Robots-Tag = "noindex, nofollow"
      X-Content-Type-Options = "nosniff"
      Referrer-Policy = "no-referrer"
    '';

    # GitHub's published host key, so the first fetch cannot be intercepted.
    knownHosts = pkgs.writeText "github-known-hosts" ''
      github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl
    '';

    update = pkgs.writeShellApplication {
      name = "naturfag-update";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.curl
        pkgs.git
        pkgs.gnutar
        pkgs.openssh
        pkgs.systemd
      ];
      text = ''
        cd ${deployDir}
        src=${deployDir}/src
        export GIT_SSH_COMMAND="ssh -i $CREDENTIALS_DIRECTORY/deploy_key -o IdentitiesOnly=yes -o UserKnownHostsFile=${knownHosts} -o StrictHostKeyChecking=yes"

        if [ ! -d "$src/.git" ]; then
          git clone --quiet --branch ${branch} --single-branch ${remote} "$src"
        fi
        git -C "$src" fetch --quiet origin ${branch}
        new=$(git -C "$src" rev-parse FETCH_HEAD)

        if [ -e current ] && [ "$(cat deployed-rev 2>/dev/null)" = "$new" ]; then exit 0; fi
        if [ "$(cat failed-rev 2>/dev/null)" = "$new" ]; then exit 0; fi # wait for the next push

        echo "publishing $new"
        git -C "$src" checkout --quiet --force --detach "$new"
        if [ ! -f "$src/index.html" ]; then
          echo "$new" > failed-rev
          echo "$new has no index.html; staying on $(cat deployed-rev 2>/dev/null)" >&2
          exit 1
        fi

        mkdir -p "gen/$new"
        # Only the allow-listed committed paths. Never serve the git checkout;
        # that would expose .git, the README, verktoy/ and the single-file copy.
        # shellcheck disable=SC2086
        if ! git -C "$src" archive "$new" ${publish} | tar -x -C "gen/$new"; then
          echo "$new" > failed-rev
          rm -rf "gen/$new"
          echo "archive of $new failed (a published path is missing?); staying on $(cat deployed-rev 2>/dev/null)" >&2
          exit 1
        fi

        prev=$(readlink current 2>/dev/null || true)
        ln -sfn "gen/$new" current.tmp && mv -T current.tmp current
        systemctl restart naturfag.service

        for _ in $(seq 30); do
          # Basic auth is on, so an unauthenticated request gets 401 when the
          # server is up (the update unit has no password). 200 or 401 = alive.
          code=$(curl -sS -o /dev/null -w '%{http_code}' http://127.0.0.1:${toString port}/ || true)
          if [ "$code" = 401 ] || [ "$code" = 200 ]; then
            echo "$new" > deployed-rev
            rm -f failed-rev
            echo "live: $new"
            # Keep the three newest trees.
            find gen -mindepth 1 -maxdepth 1 -printf '%T@ %p\n' | sort -rn | tail -n +4 | cut -d' ' -f2- | xargs -r rm -rf
            exit 0
          fi
          sleep 1
        done

        echo "$new did not answer on :${toString port}; rolling back to ''${prev:-nothing}" >&2
        echo "$new" > failed-rev
        if [ -n "$prev" ]; then
          ln -sfn "$prev" current.tmp && mv -T current.tmp current
          systemctl restart naturfag.service
        fi
        exit 1
      '';
    };
  in {
    sops.secrets."naturfag/github_deploy_key".sopsFile = ./secrets.yaml;
    # "user:bcrypt-hash" exactly as printed by `htpasswd -nBC 10 <user>`.
    sops.secrets."naturfag/basic_auth".sopsFile = ./secrets.yaml;

    # Rendered at activation into /run/secrets/rendered (tmpfs, root 0400), never
    # in the nix store. systemd's EnvironmentFile does no `$` expansion and the
    # value is unquoted, so the `$2y$10$...` hash arrives intact. Do NOT put this
    # value in `ExecStart`/`Environment=` (systemd would expand `$`).
    sops.templates."naturfag.env".content = ''
      SERVER_BASIC_AUTH=${config.sops.placeholder."naturfag/basic_auth"}
    '';

    users.users.naturfag = {
      isSystemUser = true;
      group = "naturfag";
    };
    users.groups.naturfag = {};

    systemd.tmpfiles.rules = [
      "d ${deployDir} 0755 root root -"
    ];

    systemd.services.naturfag = {
      description = "Naturfag static teaching app (basic auth)";
      wantedBy = ["multi-user.target"];
      after = ["network.target"];
      # Nothing to serve until the first update has published a tree.
      unitConfig.ConditionPathExists = "${deployDir}/current";
      serviceConfig = {
        ExecStart = "${lib.getExe pkgs.static-web-server} --host 127.0.0.1 --port ${toString port} --root ${deployDir}/current --config-file ${serverConfig}";
        EnvironmentFile = config.sops.templates."naturfag.env".path;
        User = "naturfag";
        Group = "naturfag";
        Restart = "always";
        RestartSec = 2;

        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateDevices = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectControlGroups = true;
        RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_UNIX"];
        LockPersonality = true;
      };
    };

    systemd.services.naturfag-update = {
      description = "Fetch and switch to the latest naturfag master";
      wants = ["network-online.target"];
      after = ["network-online.target"];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe update;
        LoadCredential = ["deploy_key:${config.sops.secrets."naturfag/github_deploy_key".path}"];
        TimeoutStartSec = "5min";
      };
    };

    systemd.timers.naturfag-update = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "30s";
        OnUnitInactiveSec = "60s";
      };
    };

    # Same tunnel as the planner. ingress attrs merge across modules; reuse the
    # existing credentials file so the two modules do not disagree on the path.
    services.cloudflared = {
      enable = true;
      tunnels.${tunnelId} = {
        credentialsFile = config.sops.secrets."planner/cloudflared_credentials".path;
        ingress.${hostname} = "http://127.0.0.1:${toString port}";
        default = "http_status:404";
      };
    };
  };
}
