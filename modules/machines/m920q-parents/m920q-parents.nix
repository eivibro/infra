{inputs, ...}: {
  # Flake attribute m920q-parents, hostname m920q-multi. A rebuild names the
  # attribute:
  #
  #   nixos-rebuild switch --flake .#m920q-parents \
  #     --target-host eivbro@192.168.70.1 \
  #     --elevate sudo --ask-elevate-password --accept-flake-config
  #
  # Never `nix run .#deploy`. That is nixos-anywhere plus disko and formats
  # the OS disk and both LUKS disks. Run `set-rollback-switch` on the machine
  # before the switch. The switch activates the new system immediately, and
  # starting sysinit starts nix-autorollback. Run `cancel-rollback` within
  # 90 seconds. If the marker is still there when that timer ends, the
  # service switches back to the recorded system. It does not reboot.
  # `set-rollback` is the command whose timer reboots.
  #
  # secrets.yaml holds this machine's users/eivbro, users/robro, users/mamma,
  # users/root,
  # grafana/secretKey, backup/luksPassword, wireguard/tunnel/haakonsvei and
  # wireguard/external-haakonsvei/interface. The last five were copied from
  # the previous secrets file on 2026-11-14 and match the installed
  # /run/secrets. users/eivbro is the live /etc/shadow hash from that day:
  # the installed secret was an older hash, after the password was changed
  # with passwd. A switch drops the previous /run/secrets generation, so the
  # other keys have to stay. wg2 reads /etc/wireguard/wg2-private.key and is
  # not one of them.
  configurations.nixos.m920q-parents.module = {
    config,
    pkgs,
    ...
  }: {
    imports = [
      inputs.self.modules.nixos.m920qParentsHardware
      inputs.self.modules.nixos.m920qParentsDisko
      inputs.self.modules.nixos.common
      inputs.self.modules.nixos.hyprland
      inputs.self.modules.nixos.router
      inputs.self.modules.nixos.sops
      inputs.self.modules.nixos.switchFix
      inputs.self.modules.nixos.m920qParentsNetwork
      inputs.self.modules.nixos.m920qParentsFirewall
      inputs.self.modules.nixos.m920qParentsWireguard
      inputs.self.modules.nixos.m920qParentsMonitoring
      inputs.self.modules.nixos.m920qParentsBackup
      inputs.self.modules.nixos.m920qParentsPrinting
    ];

    home-manager.users.eivbro = {
      imports = [
        inputs.self.modules.homeManager.m920qParents
      ];

      # This home was first activated on 23.05, under the previous
      # configuration.
      home.stateVersion = "23.05";
    };

    sops.secrets = {
      "users/eivbro" = {
        sopsFile = ./secrets.yaml;
        neededForUsers = true;
      };
      "users/robro" = {
        sopsFile = ./secrets.yaml;
        neededForUsers = true;
      };
      "users/mamma" = {
        sopsFile = ./secrets.yaml;
        neededForUsers = true;
      };
      "users/root" = {
        sopsFile = ./secrets.yaml;
        neededForUsers = true;
      };
    };

    users.users.eivbro = {
      hashedPasswordFile = config.sops.secrets."users/eivbro".path;
      extraGroups = [
        "docker"
        "audio"
        "video"
        "networkmanager"
        "adbusers"
      ];
    };

    users.users.robro = {
      isNormalUser = true;
      hashedPasswordFile = config.sops.secrets."users/robro".path;
    };

    users.users.mamma = {
      isNormalUser = true;
      hashedPasswordFile = config.sops.secrets."users/mamma".path;
    };

    users.users.root = {
      hashedPasswordFile = config.sops.secrets."users/root".path;
      openssh.authorizedKeys.keys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIODszKxVNbFzpfLPTrnx9hP/LBuBgv5lHEAPU9Mq5pXQ eivbro@nixos"
      ];
    };

    boot = {
      loader.systemd-boot.enable = true;
      loader.efi.canTouchEfiVariables = true;
      supportedFilesystems = ["ntfs"];
      kernel.sysctl."kernel.sysrq" = 1;
    };

    networking = {
      hostName = "m920q-multi";
      enableIPv6 = false;
      nameservers = ["127.0.0.1"];
    };

    # Unfree here is Steam and the other packages the previous configuration
    # allowed through a blanket flag.
    nixpkgs.config.allowUnfree = true;

    # cuda-maintainers.cachix.org answers 401, and the hyprland cache key in
    # the old flake was mistyped. Nothing on this host needs either cache.
    nix.settings = {
      substituters = [
        "https://nix-community.cachix.org"
      ];
      trusted-public-keys = [
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
      download-buffer-size = 524288000;
    };

    programs.neovim = {
      enable = true;
      defaultEditor = true;
    };

    programs.direnv = {
      enable = true;
      loadInNixShell = true;
      nix-direnv.enable = true;
    };

    virtualisation = {
      podman = {
        enable = true;
        defaultNetwork.settings.dns_enabled = true;
      };
      docker.enable = true;
    };

    hardware.bluetooth.enable = true;

    environment.systemPackages = with pkgs; [
      android-tools
      # The previous configuration installed this as adb-sync.
      better-adb-sync
      cryptsetup
      hfsprogs
      libva-utils
    ];

    environment.pathsToLink = ["/share/bash-completion"];

    services.fstrim.enable = true;
    services.btrfs.autoScrub = {
      enable = true;
      interval = "monthly";
      fileSystems = ["/" "/home"];
    };

    time.timeZone = "Europe/Oslo";

    i18n.defaultLocale = "en_US.UTF-8";
    console = {
      font = "Lat2-Terminus16";
      keyMap = "no";
    };

    services.openssh.enable = true;

    system.stateVersion = "23.05";
  };
}
