# ── Terminal — kitty ──────────────────────────────────────────────────────
{ ... }:
{
  programs.kitty = {
    enable = true;
    themeFile = "cyberpunk";
    extraConfig = "
      font_family      ProFont IIx Nerd Font Mono
      bold_font        auto
      italic_font      auto
      bold_italic_font auto
      cursor_trail 1
      cursor_trail_color blue
      cursor_trail_start_threshold 1
      cursor_trail_decay 0.1 0.6
      allow_remote_control socket-only
      listen_on unix:\${XDG_RUNTIME_DIR}/kitty-{kitty_pid}
      include \${HOME}/.local/state/wallpaper/kitty-accent.conf
      ";
    };

  # Wallpaper accent: the last line includes the file `wallpaper-accent`
  # (bar/quickshell-bottom.nix) writes on every wallpaper pick and ◐ toggle —
  # cursor, trail, selection, url, active border and tabs follow the wallpaper
  # when follow is on, the theme's own values otherwise; open kittys get it
  # live over the socket below. A missing file is skipped (kitty logs it).

  # Remote control (2026-11-05, the agents kiosk's YES / NO for nixos agents:
  # hosts/mbp13/agents/agent-answer.sh): socket-only = requests over the
  # per-instance socket are accepted, escape codes from programs in windows
  # (incl. over ssh) are refused. The socket sits in $XDG_RUNTIME_DIR (0700,
  # user), so only user's own processes can use it, and they can then
  # read and type into every window of that kitty. Needs a kitty restart.

  # kitty is the default terminal for desktop entries with Terminal=true
  # (btop, hx, …). Anything that honours the XDG terminal-exec spec — GTK /
  # gio launches, file managers, the quickshell bar's launcher — runs them
  # through `xdg-terminal-exec`, which reads ~/.config/xdg-terminals.list.
  # (fuzzel has its own `terminal = "kitty"` setting.)
  xdg.terminal-exec = {
    enable = true;
    settings.default = [ "kitty.desktop" ];
  };
}
