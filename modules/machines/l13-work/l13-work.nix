{inputs, ...}: {
  # ThinkPad L13 Gen 1, work laptop. Modelled on l390-work: same roles,
  # same tunnel shape. The user passwords and the wireguard key are sops
  # placeholders and must be replaced before this host is relied on.
  configurations.nixos.l13-work.module = {
    pkgs,
    config,
    ...
  }: {
    imports = [
      inputs.nixos-hardware.nixosModules.lenovo-thinkpad
      inputs.self.modules.nixos.l13Hardware
      inputs.self.modules.nixos.laptopDisko
      inputs.self.modules.nixos.common
      inputs.self.modules.nixos.hyprland
      inputs.self.modules.nixos.intelVideo
      inputs.self.modules.nixos.sops
      inputs.self.modules.nixos.l13WorkWireguard
      inputs.self.modules.nixos.work
    ];

    home-manager.users.eivbro.media.av1.enable = false;
    home-manager.users.eivbro.home.packages = [pkgs.moonlight-qt];
    home-manager.users.eivbro.imports = [
      inputs.self.modules.homeManager.vscodium
    ];

    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = true;

    networking.hostName = "l13-work";
    networking.networkmanager.enable = true;

    # The home tunnel is a NetworkManager profile. Membership is what lets
    # the graphical session turn it on and off without a root shell.
    users.users.eivbro.extraGroups = ["networkmanager"];

    # Needed for first-boot login; decrypt in the early pass into
    # /run/secrets-for-users/. The placeholders in secrets.yaml must be
    # replaced with real shadow hashes (or `passwd` on the console and a
    # re-encrypt) before the accounts are trusted.
    sops.secrets = {
      "users/eivbro" = {
        sopsFile = ./secrets.yaml;
        neededForUsers = true;
      };
      "users/root" = {
        sopsFile = ./secrets.yaml;
        neededForUsers = true;
      };
    };

    users.users.eivbro.hashedPasswordFile = config.sops.secrets."users/eivbro".path;
    users.users.root.hashedPasswordFile = config.sops.secrets."users/root".path;

    time.timeZone = "Europe/Oslo";

    i18n.defaultLocale = "en_US.UTF-8";
    console = {
      font = "Lat2-Terminus16";
      keyMap = "dvorak-no";
    };

    services.openssh.enable = true;

    system.stateVersion = "26.05";
  };
}
