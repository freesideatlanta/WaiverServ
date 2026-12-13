{
  description = "Freeside kiosk apps";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  inputs.treefmt-nix.url = "github:numtide/treefmt-nix";
  inputs.treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";

  outputs =
    {
      self,
      nixpkgs,
      treefmt-nix,
    }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (s: f nixpkgs.legacyPackages.${s});
      ruffArgs = [
        "--config"
        "${./ruff.toml}"
      ];
      treefmtEval =
        pkgs:
        treefmt-nix.lib.evalModule pkgs {
          projectRootFile = "flake.nix";
          programs.nixfmt.enable = true;
          programs.ruff-format.enable = true;
          programs.ruff-check.enable = true;
          settings.formatter.ruff-format.options = ruffArgs;
          settings.formatter.ruff-check.options = ruffArgs;
        };
      waiverserv = import ./waiverserv/build.nix;
      bigsignTypes =
        pkgs:
        let
          python = pkgs.python313.withPackages (ps: [
            ps.beautifulsoup4
            ps.discordpy
            ps.pydantic
            ps.python-dotenv
            ps.requests
            ps.types-requests
          ]);
        in
        pkgs.runCommand "bigsign-typecheck" { nativeBuildInputs = [ pkgs.ty ]; } ''
          cd ${./bigsign}
          ty check --python ${python}/bin/python3
          touch "$out"
        '';
    in
    {
      packages = forAllSystems (pkgs: {
        default = (waiverserv pkgs).package;
      });

      formatter = forAllSystems (pkgs: (treefmtEval pkgs).config.build.wrapper);

      checks = forAllSystems (
        pkgs:
        (waiverserv pkgs).checks
        // {
          bigsign-types = bigsignTypes pkgs;
          formatting = (treefmtEval pkgs).config.build.check self;
        }
      );

      nixosModules.default = import ./waiverserv/module.nix;

      nixosConfigurations = nixpkgs.lib.genAttrs [ "waiverserv" "bigsign" ] (
        host:
        nixpkgs.lib.nixosSystem {
          system = "aarch64-linux";
          modules = [ ./${host} ];
        }
      );

      devShells = forAllSystems (pkgs: {
        default = (waiverserv pkgs).devShell;
      });
    };
}
