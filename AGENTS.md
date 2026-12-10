# AGENTS.md

## Hard rules

- **Never run `nix run .#deploy`.** It is nixos-anywhere plus disko and wipes
  the target disk, including masterchief's.
- **Never push.**
- **Never activate or deploy anything** (`nixos-rebuild switch`/`boot`, remote
  rebuilds) unless the user explicitly asks. Prefer evaluating.
- **Never edit `flake.nix`.** It is generated. Declare inputs with
  `flake-file.inputs` in a module under `modules/`, then run
  `nix run .#write-flake`. Every input needs
  `inputs.nixpkgs.follows = "nixpkgs"`.
- **Never commit secrets.** The repository is public; `secrets.yaml` files hold
  sops-encrypted secrets only and are excluded from treefmt.
- **Keep the closed NVIDIA modules** on masterchief:
  `hardware.nvidia.open = false`.
- `HANDOFF.md`, `WIREGUARD-SOPS.md` and `CUTOVER.md` are local and gitignored.
  Never copy their content into tracked files.

## Workflow

1. Inspect the relevant files and `git status` before editing. Preserve
   unrelated changes; do not stage, stash, reset or commit files you were not
   asked to touch.
2. Pass `--accept-flake-config` to nix commands (the flake enables
   `pipe-operators`).
3. The flake only sees tracked files: `git add` a new module before evaluating
   it, and only that file.
4. Evaluate every host you touched, and prefer evaluating over building:
   - `nix eval --accept-flake-config .#nixosConfigurations.<host>.config.system.build.toplevel.drvPath`
   - `nix flake check --no-build --accept-flake-config` evaluates every check,
     including each host toplevel; a plain `nix flake check` builds them.
     The warning about the unknown `modules` output is expected.
5. Format with `nix fmt --accept-flake-config` (alejandra, prettier).
6. Verify option and package names against this flake's pinned nixpkgs, not
   nixpkgs unstable, search.nixos.org or an mcp-nixos tool (which searches
   unstable):
   `nix eval --accept-flake-config '.#nixosConfigurations.<host>.options.<option>.description'`
   `nix eval --accept-flake-config .#nixosConfigurations.<host>.pkgs.<name>.version`
   Empty output with stderr suppressed is not a negative result. Watch for
   deprecated or renamed options that still evaluate without error.

## Conventions

- Built with `flake-parts` + `flake-file` + `import-tree` (dendritic); everything
  under `modules/` is discovered automatically.
- Files contribute to shared deferred modules, `flake.modules.nixos.<name>`
  and `flake.modules.homeManager.<name>`.
- Compose hosts from named module references
  (`inputs.self.modules.nixos.common`), not path imports.
- `configurations.nixos.<name>.module` (defined in
  `modules/flake/nixos-configurations.nix`) produces
  `nixosConfigurations.<name>` and adds its toplevel to the flake checks.
- Hosts: `l390-work` (work laptop), `m920q-home` (home router), `masterchief`
  (AMD + NVIDIA desktop), `x1-carbon` (ThinkPad laptop), `m920q-parents` (the
  parents' M920q).

## Collaboration

1. Build concretely for the real hardware first; no invented option interfaces.
2. Explain unfamiliar module-system or networking mechanisms when relevant.
3. Prefer explicit composition over abstraction.
4. Flag real secret and public-repo risks; skip speculative complexity.
5. **Do not add anything that was not asked for.**

## More detail

`HANDOFF.md` (local, untracked, may not exist) has current state and per-host
detail. Read only the relevant section when a task needs it. Where it differs
from the repository, the repository wins.
