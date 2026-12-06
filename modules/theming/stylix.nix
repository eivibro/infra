{inputs, ...}: {
  flake-file.inputs.stylix = {
    url = "github:nix-community/stylix";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  flake.modules.nixos.stylix = {pkgs, ...}: {
    imports = [
      inputs.self.modules.nixos.homeManager
      inputs.stylix.nixosModules.stylix
    ];

    stylix = {
      enable = true;
      # Temporary: stylix master still reports 26.11 while nixpkgs-unstable
      # and home-manager master are already 27.05. Turn this back on once
      # stylix master (or a merged nix-community/stylix#2570) advertises 27.05.
      enableReleaseChecks = false;
      autoEnable = false;
      image = ./wallpaper.jpg;
      imageScalingMode = "fill";
      polarity = "dark";

      cursor = {
        package = pkgs.bibata-cursors;
        name = "Bibata-Modern-Ice";
        size = 16;
      };

      opacity = {
        desktop = 0.9;
        terminal = 0.9;
      };
    };
  };
}
