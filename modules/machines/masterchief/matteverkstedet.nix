{
  # Matteverkstedet (github:eivibro/matteverkstedet, private), served at
  # https://matematikk.ebrox.xyz through the existing Cloudflare tunnel
  # "school-scheduler". A public static teaching app; no basic auth.
  #
  # It deploys itself rather than riding on this flake's lock. A pull timer
  # fetches master with a read-only deploy key, publishes index.html, health-
  # checks the new tree and switches to it, rolling back if it does not come
  # up. A push to master is live within a couple of minutes, without touching
  # this repository or running nixos-rebuild. Only changes to how it is hosted
  # (port, secrets, tunnel) go through here.
  flake.modules.nixos.masterchiefMatteverkstedet = {
    config,
    lib,
    pkgs,
    ...
  }: let
    port = 8091; # 8080 is Open WebUI, 8090 is the planner
    hostname = "matematikk.ebrox.xyz";
    tunnelId = "699e3330-465d-4008-b13a-f9bdfa74edaa"; # tunnel "school-scheduler"
    remote = "git@github.com:eivibro/matteverkstedet.git";
    branch = "master";

    deployDir = "/var/lib/matteverkstedet-deploy"; # root: checkout, published trees, `current`

    # GitHub's published host key, so the first fetch cannot be intercepted.
    knownHosts = pkgs.writeText "github-known-hosts" ''
      github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl
    '';

    update = pkgs.writeShellApplication {
      name = "matteverkstedet-update";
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
        # Only the committed index.html. Never serve the git checkout; that
        # would expose .git.
        git -C "$src" archive "$new" index.html | tar -x -C "gen/$new"

        prev=$(readlink current 2>/dev/null || true)
        ln -sfn "gen/$new" current.tmp && mv -T current.tmp current
        systemctl restart matteverkstedet.service

        for _ in $(seq 30); do
          if curl -fsS -o /dev/null http://127.0.0.1:${toString port}/; then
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
          systemctl restart matteverkstedet.service
        fi
        exit 1
      '';
    };
  in {
    sops.secrets."matteverkstedet/github_deploy_key".sopsFile = ./secrets.yaml;

    users.users.matteverkstedet = {
      isSystemUser = true;
      group = "matteverkstedet";
    };
    users.groups.matteverkstedet = {};

    systemd.tmpfiles.rules = [
      "d ${deployDir} 0755 root root -"
    ];

    systemd.services.matteverkstedet = {
      description = "Matteverkstedet static teaching app";
      wantedBy = ["multi-user.target"];
      after = ["network.target"];
      # Nothing to serve until the first update has published a tree.
      unitConfig.ConditionPathExists = "${deployDir}/current";
      serviceConfig = {
        ExecStart = "${lib.getExe pkgs.static-web-server} --host 127.0.0.1 --port ${toString port} --root ${deployDir}/current";
        User = "matteverkstedet";
        Group = "matteverkstedet";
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

    systemd.services.matteverkstedet-update = {
      description = "Fetch and switch to the latest matteverkstedet master";
      wants = ["network-online.target"];
      after = ["network-online.target"];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe update;
        LoadCredential = ["deploy_key:${config.sops.secrets."matteverkstedet/github_deploy_key".path}"];
        TimeoutStartSec = "5min";
      };
    };

    systemd.timers.matteverkstedet-update = {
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
