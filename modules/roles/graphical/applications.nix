{
  flake.modules.homeManager.graphical = {
    lib,
    pkgs,
    ...
  }: {
    home.packages = with pkgs; [
      brightnessctl
      pavucontrol
      playerctl
      wl-clipboard
      wlopm
      wlr-randr
    ];

    stylix.targets = {
      gtk = {
        enable = true;
        flatpakSupport.enable = false;
      };
      kitty.enable = true;
      tofi.enable = true;
    };

    gtk.iconTheme = {
      package = pkgs.adwaita-icon-theme;
      name = "Adwaita";
    };

    programs.kitty = {
      enable = true;
      font.size = lib.mkForce 10;
      # Kitty treats a Hyprland tile as maximized and restores that on the
      # next launch, so the new terminal covers the other windows.
      settings.remember_window_size = false;
    };

    # tofi-drun keeps ~/.cache/tofi-drun and only rebuilds it when an
    # applications directory is newer than the cache. Everything under
    # /nix/store is dated 1970, so a package installed later stays invisible
    # until this file is removed.
    home.activation.clearTofiDrunCache = lib.hm.dag.entryAfter ["writeBoundary"] ''
      run rm -f "''${XDG_CACHE_HOME:-$HOME/.cache}/tofi-drun"
    '';

    programs.tofi = {
      enable = true;
      settings = {
        horizontal = true;
        height = "5%";
        border-width = 3;
        outline-width = 0;
        prompt-padding = 10;
        result-spacing = 20;
        corner-radius = 10;
        anchor = "top";
        padding-top = 2;
        width = "99%";
        clip-to-padding = true;
        margin-top = "1%";
      };
    };
  };
}
