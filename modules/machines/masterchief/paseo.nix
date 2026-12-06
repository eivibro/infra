{inputs, ...}: {
  flake-file.inputs.paseo = {
    url = "github:getpaseo/paseo";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  flake.modules.nixos.masterchiefPaseo = {
    imports = [inputs.paseo.nixosModules.default];

    services.paseo = {
      enable = true;

      # Run as the primary user so spawned agents inherit git, ssh keys and the
      # home-manager profile (claude, codex, opencode, ...). State lives in
      # /home/eivbro/.paseo.
      user = "eivbro";
      group = "users";

      # Daemon binds loopback; remote access goes through the hosted relay
      # (app.paseo.sh) which is the module default. Pair this host with the
      # Paseo app to finish setup.
      listenAddress = "127.0.0.1";
      port = 6767;
      relay.enable = true;
      relay.mode = "hosted";
    };
  };
}
