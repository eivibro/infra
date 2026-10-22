{
  # The school timetable planner (github:eivibro/school-scheduler, private),
  # served at https://planner.ebrox.xyz through the existing Cloudflare tunnel.
  #
  # The planner deploys itself rather than riding on this flake's lock. A pull
  # timer fetches master with a read-only deploy key, builds the app's own
  # flake, health-checks the new build and switches to it, rolling back if it
  # does not come up. A push to master is live within a couple of minutes,
  # without touching this repository or running nixos-rebuild. Only changes to
  # how it is hosted (port, secrets, tunnel) go through here.
  flake.modules.nixos.masterchiefPlanner = {
    config,
    lib,
    pkgs,
    ...
  }: let
    port = 8090; # 8080 is Open WebUI's on this host
    hostname = "planner.ebrox.xyz";
    tunnelId = "699e3330-465d-4008-b13a-f9bdfa74edaa"; # tunnel "school-scheduler"
    remote = "git@github.com:eivibro/school-scheduler.git";
    branch = "master";

    deployDir = "/var/lib/school-scheduler-deploy"; # root: checkout, builds, `current`
    privateDir = "${deployDir}/private"; # gitignored data/private, copied in by hand

    # GitHub's published host key, so the first fetch cannot be intercepted.
    knownHosts = pkgs.writeText "github-known-hosts" ''
      github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl
    '';

    update = pkgs.writeShellApplication {
      name = "school-scheduler-update";
      runtimeInputs = [
        config.nix.package
        pkgs.coreutils
        pkgs.curl
        pkgs.findutils
        pkgs.git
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

        echo "building $new"
        git -C "$src" checkout --quiet --force --detach "$new"
        mkdir -p gen
        # Each out-link is a GC root, so the running build and the previous one
        # survive garbage collection.
        if ! nix build --no-write-lock-file --out-link "gen/$new" "git+file://$src?rev=$new#default"; then
          echo "$new" > failed-rev
          echo "build of $new failed; staying on $(cat deployed-rev 2>/dev/null)" >&2
          exit 1
        fi

        prev=$(readlink current 2>/dev/null || true)
        ln -sfn "gen/$new" current.tmp && mv -T current.tmp current
        systemctl restart school-scheduler.service

        # Direct loopback requests skip the login (see app/auth.py).
        for _ in $(seq 60); do
          if curl -fsS -o /dev/null http://127.0.0.1:${toString port}/; then
            echo "$new" > deployed-rev
            rm -f failed-rev
            echo "live: $new"
            # Keep the three newest builds.
            find gen -mindepth 1 -maxdepth 1 -printf '%T@ %p\n' | sort -rn | tail -n +4 | cut -d' ' -f2- | xargs -r rm -f
            exit 0
          fi
          sleep 1
        done

        echo "$new did not answer on :${toString port}; rolling back to ''${prev:-nothing}" >&2
        echo "$new" > failed-rev
        if [ -n "$prev" ]; then
          ln -sfn "$prev" current.tmp && mv -T current.tmp current
          systemctl restart school-scheduler.service
        fi
        exit 1
      '';
    };
  in {
    sops.secrets = {
      "planner/auth_password" = {
        sopsFile = ./secrets.yaml;
        restartUnits = ["school-scheduler.service"];
      };
      "planner/cloudflared_credentials" = {
        sopsFile = ./secrets.yaml;
        restartUnits = ["cloudflared-tunnel-${tunnelId}.service"];
      };
      "planner/github_deploy_key".sopsFile = ./secrets.yaml;
    };

    users.users.school-scheduler = {
      isSystemUser = true;
      group = "school-scheduler";
    };
    users.groups.school-scheduler = {};

    systemd.tmpfiles.rules = [
      "d ${deployDir} 0755 root root -"
      "d ${privateDir} 0750 root school-scheduler -"
    ];

    systemd.services.school-scheduler = {
      description = "School timetable planner";
      wantedBy = ["multi-user.target"];
      after = ["network.target"];
      # Nothing to run until the first update has built something.
      unitConfig.ConditionPathExists = "${deployDir}/current";
      environment = {
        HOST = "127.0.0.1";
        PORT = toString port;
        PLANNER_AUTH_USER = "skole";
        PLANNER_AUTH_PASSWORD_FILE = "%d/password";
        PLANNER_PRIVATE_DIR = privateDir; # needs the small app patch in the notes
      };
      serviceConfig = {
        ExecStart = "${deployDir}/current/bin/school-scheduler";
        User = "school-scheduler";
        Group = "school-scheduler";
        LoadCredential = ["password:${config.sops.secrets."planner/auth_password".path}"];
        Restart = "always";
        RestartSec = 5;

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

    systemd.services.school-scheduler-update = {
      description = "Fetch, build and switch to the latest school-scheduler master";
      wants = ["network-online.target"];
      after = ["network-online.target"];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = lib.getExe update;
        LoadCredential = ["deploy_key:${config.sops.secrets."planner/github_deploy_key".path}"];
        # nix keeps its fetcher cache under XDG_CACHE_HOME, and a root unit has no HOME.
        CacheDirectory = "school-scheduler-update";
        Environment = ["XDG_CACHE_HOME=%C/school-scheduler-update" "HOME=%C/school-scheduler-update"];
        TimeoutStartSec = "30min"; # a nixpkgs bump in the app rebuilds its Python env
      };
    };

    systemd.timers.school-scheduler-update = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "30s";
        OnUnitInactiveSec = "60s";
      };
    };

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
