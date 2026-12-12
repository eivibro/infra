{
  # Grok Bot's desktop client, on masterchief only. Bots still do their work
  # on the hosted computer. This is the app used to sign in, talk to them,
  # and approve actions.
  flake.modules.homeManager.masterchief = {
    pkgs,
    lib,
    ...
  }: let
    grok-bot = pkgs.appimageTools.wrapType2 (finalAttrs: {
      pname = "grok-bot";
      version = "1.7.0";

      # Stable linux-x64 feed, 2026-12-05:
      # https://api2.cursor.sh/updates/api/download/stable/linux-x64/sand
      src = pkgs.fetchurl {
        url = "https://downloads.cursor.com/grokbot/stable/6a60430c0dc190e5160df6a7fc69e7d674205e1f/linux/x64/Grok_Bot_1.7.0.AppImage";
        hash = "sha256-r4ohno06SZ8G6JxKUQl3zM8Seh7Ytbuu31EIfJhyqv4=";
      };

      nativeBuildInputs = [pkgs.makeWrapper];

      # The bundled chrome-sandbox is not setuid. This session is Wayland.
      extraInstallCommands = ''
        wrapProgram $out/bin/grok-bot \
          --add-flags "--no-sandbox" \
          --add-flags "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations --enable-wayland-ime=true}}"

        install -m 444 -D ${finalAttrs.contents}/grok-bot.desktop -t $out/share/applications
        substituteInPlace $out/share/applications/grok-bot.desktop \
          --replace-fail 'Exec=AppRun --no-sandbox -- %U' 'Exec=grok-bot %U'
        cp -r ${finalAttrs.contents}/usr/share/icons $out/share
      '';

      meta = {
        description = "Grok Bot desktop client";
        homepage = "https://grok.com/bot/download";
        license = pkgs.lib.licenses.unfree;
        mainProgram = "grok-bot";
        platforms = ["x86_64-linux"];
        sourceProvenance = with pkgs.lib.sourceTypes; [binaryNativeCode];
      };
    });
  in {
    home.packages = [grok-bot];

    # A second listener. The generated one starts the session target, and
    # Home Manager does not turn exec-once into Lua.
    wayland.windowManager.hyprland.extraConfig = ''
      hl.on("hyprland.start", function()
        hl.exec_cmd("${lib.getExe grok-bot}")
      end)
    '';
  };
}
