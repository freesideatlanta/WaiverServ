## Screenshotting headless

From `waiverserv/`:

```
nix build ..
nix shell nixpkgs#xvfb-run nixpkgs#imagemagick nixpkgs#dbus -c \
  xvfb-run -a -s "-screen 0 1200x1920x24" dbus-run-session -- bash -c '
    env -u WAYLAND_DISPLAY GDK_BACKEND=x11 GSK_RENDERER=cairo \
      WAIVER_SAVE_DIR="$PI_SCRATCH/waivers" ./result/bin/waiverserv &
    pid=$!
    sleep 4
    import -window root "$PI_SCRATCH/shot.png"
    kill "$pid"'
```

There is no window manager on the Xvfb display, so `fullscreen()` is
best-effort — fine for checking layout: the window's default size is the
monitor size, and the layout follows the window.
