# ── Niri compositor ───────────────────────────────────────────────────────
# The raw config lives at ../../config/niri/config.kdl. It contains two
# placeholders — @POLKIT_GNOME@ (${pkgs.polkit_gnome}) and
# @XWAYLAND_SATELLITE@ (${pkgs.xwayland-satellite}) — because Nix string
# interpolation can't happen inside a plain file on disk, so they're
# substituted back in here at build time.
# A third placeholder, @SUDO_ASKPASS@, points the session at a graphical sudo
# prompt (fuzzel's password box; Touch ID answers first, like every sudo here).
# `sudo -A` uses it where there is no terminal: nixin's GUI/TUI apply (its Sudo
# backend runs `sudo -A -v` when SUDO_ASKPASS is set, 2026-11-04), scripts
# started from the bar. Plain sudo in a terminal is unchanged.
{ config, lib, pkgs, ... }:
let
  sudoAskpass = pkgs.writeShellScript "sudo-askpass" ''
    export WAYLAND_DISPLAY=''${WAYLAND_DISPLAY:-wayland-1} XDG_RUNTIME_DIR=''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
    exec ${pkgs.fuzzel}/bin/fuzzel --dmenu --password --lines 0 --prompt "sudo  "
  '';
in
{
  home.file.".config/niri/config.kdl".text =
    lib.replaceStrings
      [ "@POLKIT_GNOME@" "@XWAYLAND_SATELLITE@" "@SUDO_ASKPASS@" ]
      [ "${pkgs.polkit_gnome}" "${pkgs.xwayland-satellite}" "${sudoAskpass}" ]
      (builtins.readFile ../../config/niri/config.kdl);
  # shells too (hm-session-vars), so `sudo -A` and nixin in a terminal find it
  home.sessionVariables.SUDO_ASKPASS = "${sudoAskpass}";
}
