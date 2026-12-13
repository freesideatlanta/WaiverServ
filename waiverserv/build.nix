pkgs:
let
  inherit (pkgs.lib) fileset;
  appFiles = fileset.unions [
    ./main.py
    ./topaz.py
    ./FS_Waiver_Apr_2019.png
  ];
  source =
    files:
    fileset.toSource {
      root = ./.;
      fileset = files;
    };
  pythonEnv = pkgs.python3.withPackages (ps: [
    ps.pygobject3
    ps.pycairo
  ]);
  testInputs = {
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
  package = pkgs.stdenv.mkDerivation {
    pname = "waiverserv";
    version = "0.1.0";
    src = source appFiles;

    nativeBuildInputs = [
      pkgs.wrapGAppsHook4
      pkgs.gobject-introspection
    ];
    buildInputs = [
      pythonEnv
      pkgs.gtk4
    ];

    installPhase = ''
      runHook preInstall
      mkdir -p $out/share/waiverserv $out/bin
      cp main.py topaz.py FS_Waiver_Apr_2019.png $out/share/waiverserv/
      makeWrapper ${pythonEnv}/bin/python3 $out/bin/waiverserv \
        --add-flags $out/share/waiverserv/main.py
      runHook postInstall
    '';
  };

  checks = {
    e2e = pkgs.stdenv.mkDerivation (
      testInputs
      // {
        name = "waiverserv-e2e";
        src = source (fileset.union appFiles ./test_e2e.py);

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
      nodes.machine.imports = [ ./module.nix ];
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
  };

  devShell = pkgs.mkShell testInputs;
}
