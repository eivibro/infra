{
  config,
  lib,
  ...
}: {
  options.configurations.nixos = lib.mkOption {
    type = lib.types.lazyAttrsOf (
      lib.types.submodule {
        options.module = lib.mkOption {
          type = lib.types.deferredModule;
        };
      }
    );
  };

  config.flake = {
    nixosConfigurations =
      config.configurations.nixos
      |> lib.mapAttrs (
        name: {module}:
          lib.nixosSystem {
            modules = [module];
          }
      );

    checks =
      config.flake.nixosConfigurations
      # The rescue image is an installer ISO. Its toplevel is a full live
      # system, and the artifact people build is config.system.build.isoImage
      # (`nix build .#rescue-iso`), so flake check does not build it.
      |> lib.filterAttrs (name: _: name != "rescue")
      |> lib.mapAttrsToList (
        name: nixos: {
          ${nixos.config.nixpkgs.hostPlatform.system} = {
            "configurations:nixos:${name}" = nixos.config.system.build.toplevel;
          };
        }
      )
      |> lib.mkMerge;
  };
}
