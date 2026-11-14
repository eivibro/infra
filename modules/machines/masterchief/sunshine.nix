{
  # Game streaming to Moonlight clients, encoding on the NVIDIA card.
  flake.modules.nixos.masterchiefSunshine = {pkgs, ...}: {
    # Sunshine injects input through uinput and uhid.
    hardware.uinput.enable = true;

    services.udev.extraRules = ''
      KERNEL=="uinput", MODE="0660", GROUP="input", SYMLINK+="uinput"
      KERNEL=="uhid", MODE="0660", GROUP="input"
    '';

    services.sunshine = {
      enable = true;
      # Required for capture under Wayland.
      capSysAdmin = true;
      openFirewall = true;

      # CUDA for this one package only; nixpkgs.config.cudaSupport stays off.
      package = pkgs.sunshine.override {
        cudaSupport = true;
        cudaPackages = pkgs.cudaPackages;
      };

      settings = {
        encoder = "nvenc";
        # A low-latency preset suited to Turing (RTX 20-series); p6 or p7 trade
        # a little latency for quality.
        nv_preset = "p5";
        hevc_mode = "1";
        # Hyprland's portal does not implement RemoteDesktop. Leaving capture
        # unset still probes that portal during startup, and the probe waits
        # forever for a ScreenCast reply, so the web UI and Moonlight ports
        # never open. wlr-screencopy is the backend that already sees this desktop.
        capture = "wlr";
        # Wayland lists the LG TV first. The desk output is DP-3.
        output_name = "DP-3";
        # Moonlight clients keep Super for themselves. Right Alt is sent
        # through, and Hyprland's binds are all Super.
        key_rightalt_to_key_win = "enabled";
      };
    };
  };
}
