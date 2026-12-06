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

    # Slideshow for the picture backups. Still images stay in swayimg.
    # Return, keypad Enter, or a gallery click on a video opens it in mpv.
    # The slideshow skips videos, so it does not sit on a storyboard.
    # Nested film rolls are included. Sidecars swayimg cannot decode are
    # dropped when it reaches them.
    programs.swayimg = {
      enable = true;
      initLua = ''
        local mpv = "${lib.getExe pkgs.mpv}"

        local video_ext = {
          ["3gp"] = true,
          avi = true,
          m2ts = true,
          m4v = true,
          mkv = true,
          mov = true,
          mp4 = true,
          mpeg = true,
          mpg = true,
          webm = true,
          wmv = true,
        }

        local function is_video(path)
          local ext = path:match("%.([^%.]+)$")
          return ext ~= nil and video_ext[ext:lower()] == true
        end

        local quote = string.char(39)
        local function shell_quote(text)
          return quote .. text:gsub(quote, quote .. "\\" .. quote .. quote) .. quote
        end

        local function open_in_mpv(path)
          os.execute("nohup " .. mpv .. " -- " .. shell_quote(path) .. " >/dev/null 2>&1 &")
          swayimg.text.status = "Opened in mpv"
        end

        local function choose(get_image, image_action)
          return function()
            local ok, img = pcall(get_image)
            if ok and img and is_video(img.path) then
              open_in_mpv(img.path)
            else
              image_action()
            end
          end
        end

        swayimg.imagelist.recursive = true

        local choose_keys = { "Return", "KP_Enter" }

        swayimg.gallery.on_key(choose_keys, choose(swayimg.gallery.get_image, function()
          swayimg.mode = "viewer"
        end))
        swayimg.gallery.on_mouse("MouseLeft", choose(swayimg.gallery.get_image, function()
          swayimg.mode = "viewer"
        end))

        swayimg.viewer.on_key(choose_keys, choose(swayimg.viewer.get_image, function()
          swayimg.mode = "gallery"
        end))

        swayimg.slideshow.on_key(choose_keys, choose(swayimg.slideshow.get_image, function()
          swayimg.mode = "gallery"
        end))

        local skipping = false
        swayimg.slideshow.on_image_change(function()
          if skipping then
            return
          end
          local ok, img = pcall(swayimg.slideshow.get_image)
          if not ok or not img or not is_video(img.path) then
            return
          end
          skipping = true
          local start = img.path
          local guard = 0
          while guard < 1000 do
            if not swayimg.slideshow.open("next") then
              break
            end
            local now_ok, now = pcall(swayimg.slideshow.get_image)
            if not now_ok or not now or not is_video(now.path) or now.path == start then
              break
            end
            guard = guard + 1
          end
          skipping = false
        end)
      '';
    };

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
