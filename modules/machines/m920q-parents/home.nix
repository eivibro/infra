{
  # Where this machine's home differs from the shared desktop roles.
  # The old shared Hyprland file forced a DP-3 mode on every host that
  # imported it. That line is not copied. The shared monitor line follows
  # whatever is plugged in.
  #
  # Hyprland 0.57 reads the Lua config. The keyboard override has to be
  # config.input.kb_variant. A bare input.kb_variant does not reach it.
  # The value is plain Norwegian first and Dvorak second, which is what the
  # previous configuration set for this account.
  flake.modules.homeManager.m920qParents = {
    lib,
    pkgs,
    ...
  }: {
    home.packages = with pkgs; [
      aisleriot
      appimage-run
      croc
      darktable
      element-desktop
      freecad-wayland
      jellyfin-desktop
      moonlight-qt
      nmap
      p7zip
      powertop
      steam
      tor-browser
      unrar
    ];

    wayland.windowManager.hyprland.settings = {
      config.input.kb_variant = lib.mkForce ",dvorak";

      device = [
        {
          name = "zmk-project-broxboard-keyboard";
          kb_layout = "no";
        }
        {
          name = "broxboard-keyboard";
          kb_layout = "no";
        }
      ];
    };

    # The previous mpv and yt-dlp config capped streams at 1440p and skipped
    # AV1. The shared media module's defaults are 1080p with AV1 allowed.
    media = {
      av1.enable = false;
      maxHeight = 1440;
    };

    # autoEnable is off in this repo. The previous home themed Neovim.
    stylix.targets.neovim.enable = true;

    programs.neovim = {
      enable = true;
      defaultEditor = true;
      # Both default to true only because home.stateVersion predates 26.05.
      withPython3 = false;
      withRuby = false;
      initLua = ''
        vim.opt.relativenumber = true
        vim.opt.cursorline = true
      '';
    };

    # Pinned to where the profile already lives. The 26.05 default is under
    # ~/.config, and adopting it means moving the profile directory by hand.
    programs.firefox.configPath = ".mozilla/firefox";

    programs.bash = {
      enable = true;
      enableCompletion = true;
      historyFileSize = 10000;
    };
  };
}
