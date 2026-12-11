{
  description = "WaiverServ kiosk waiver signing app";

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
      treefmtEval =
        pkgs:
        treefmt-nix.lib.evalModule pkgs {
          projectRootFile = "flake.nix";
          programs.nixfmt.enable = true;
          programs.ruff-format.enable = true;
          programs.ruff-check.enable = true;
        };
      pythonEnv =
        pkgs:
        pkgs.python3.withPackages (ps: [
          ps.pygobject3
          ps.pycairo
        ]);
      testInputs = pkgs: {
        nativeBuildInputs = [
          pkgs.gobject-introspection
          pkgs.wrapGAppsHook4
        ];
        buildInputs = [
          (pkgs.python3.withPackages (ps: [
            ps.pygobject3
            ps.pycairo
            ps.pytest
          ]))
          pkgs.gtk4
          pkgs.xvfb-run
          pkgs.dbus
        ];
      };
    in
    {
      packages = forAllSystems (pkgs: {
        default = pkgs.stdenv.mkDerivation {
          pname = "waiverserv";
          version = "0.1.0";
          src = ./.;

          nativeBuildInputs = [
            pkgs.wrapGAppsHook4
            pkgs.gobject-introspection
          ];
          buildInputs = [
            (pythonEnv pkgs)
            pkgs.gtk4
          ];

          installPhase = ''
            runHook preInstall
            mkdir -p $out/share/waiverserv $out/bin
            cp main.py topaz.py FS_Waiver_Apr_2019.png $out/share/waiverserv/
            makeWrapper ${pythonEnv pkgs}/bin/python3 $out/bin/waiverserv \
              --add-flags $out/share/waiverserv/main.py
            runHook postInstall
          '';
        };
      });

      formatter = forAllSystems (pkgs: (treefmtEval pkgs).config.build.wrapper);

      checks = forAllSystems (pkgs: {
        formatting = (treefmtEval pkgs).config.build.check self;

        e2e = pkgs.stdenv.mkDerivation (
          (testInputs pkgs)
          // {
            name = "waiverserv-e2e";
            src = ./.;

            FONTCONFIG_FILE = pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; };

            dontWrapGApps = true;
            buildPhase = ''
              runHook preBuild
              export HOME=$TMPDIR
              export XDG_DATA_DIRS=$GSETTINGS_SCHEMAS_PATH''${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}
              xvfb-run -n 87 -s "-screen 0 1280x1024x24" \
                dbus-run-session --config-file=${pkgs.dbus}/share/dbus-1/session.conf -- \
                env GDK_BACKEND=x11 GSK_RENDERER=cairo python -m pytest -v
              runHook postBuild
            '';
            installPhase = "touch $out";
          }
        );

        polkit = pkgs.testers.runNixOSTest {
          name = "waiverserv-polkit";
          nodes.machine.imports = [ self.nixosModules.default ];
          testScript = ''
            start_all()
            machine.wait_for_unit("multi-user.target")

            def started():
                return machine.succeed(
                    "systemctl show waiverserv-sync.service "
                    "-p ExecMainStartTimestampMonotonic --value").strip()

            def start(unit):
                return ("su waiver -s /bin/sh -c 'busctl call org.freedesktop.systemd1 "
                        "/org/freedesktop/systemd1 org.freedesktop.systemd1.Manager "
                        "StartUnit ss {} replace'".format(unit))

            assert started() == "0", "sync ran before we asked it to"

            machine.succeed(start("waiverserv-sync.service"))
            machine.wait_until_succeeds(
                "test $(systemctl show waiverserv-sync.service "
                "-p ExecMainStartTimestampMonotonic --value) != 0")

            machine.fail(start("sshd.service"))
          '';
        };
      });

      nixosModules.default = import ./systems/waiverserv/module.nix;

      nixosConfigurations = nixpkgs.lib.genAttrs [ "waiverserv" "bigsign" ] (
        host:
        nixpkgs.lib.nixosSystem {
          system = "aarch64-linux";
          specialArgs = { inherit self; };
          modules = [ ./systems/${host} ];
        }
      );

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell (testInputs pkgs);
      });
    };
}
