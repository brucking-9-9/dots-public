# ── Quickshell shell: top bar + bottom "scanline rail" ────────────────────
#
# Top bar (TopBar.qml, Oct 2026): waybar's layout redrawn in QML — same
# pills, glyphs, paddings and colours (config/waybar/ is kept as the
# reference), backed by Quickshell's Pipewire / Bluetooth / Networking /
# SystemTray services plus a /proc + sysfs sampler (services/Sys.qml) for
# cpu, load, memory, core temperature and the battery (no UPower daemon
# here). The power glyph is power-profiles-daemon + the quiet-mode unit
# (services/Power.qml; power/quiet.nix pokes `qs ipc -c bottom call top
# refresh`). Clicks spawn through niri so toggle_bluetooth, power-cycle,
# nmtui… get the login environment. Same 25 px exclusive zone as waybar had,
# so struts.top in config.kdl is untouched. Iterate on it alone with
#   quickshell -p /etc/nixos/home/config/quickshell/bottom/top-only.qml
#
# Bottom bar for niri (mockup option A, reshaped into two unfolding islands).
# Two HUD islands always sit in the bottom corners at 22 px (niri reserves
# that with struts.bottom in config.kdl, and pulls windows up under waybar
# with a negative struts.top): bottom-left the workspace segments plus the
# running apps, bottom-right K · clock · ✉. Hovering an island unfolds it to
# 46 px with its full content sliding in; hovering the centre of the edge
# raises the media island; Mod+B unfolds everything with the prompt focused:
#
#   ▬▬ ▬ kitty firefox ............ (media) ............ 4500K │ 23:02 │ ✉2
#   > _ ▬▬ ▬ 1:kitty● 2:hx 3:firefox●    ⬡ │ ☼⌒☾ 6500K night·auto │ 23:02:17 │ ✉ 2
#
#   * apps       — mini: running apps only, names cut to 3 letters when the
#                  row would reach the media zone, wheel-scrolls past that.
#                  Full: `> _` prompt + text chips, runtime pinning (right-click → pin/unpin/move,
#                  state in ~/.local/state/quickshell-bottom/pins.json,
#                  seeded from defaultPins below), typing filters desktop
#                  entries, digits 1-9 focus-or-spawn a pin.
#   * media      — centre island whenever an MPRIS player exists, tucked
#                  below the edge until the bottom-centre strip is hovered:
#                  24 cava bars, scrolling title, output volume and mic
#                  (wheel = level, click = mute, via Quickshell's Pipewire
#                  service). Slides aside from an expanded tab; hover → card
#                  with art, oscilloscope seek bar and transport. Replaces
#                  waybar's custom/music + custom/cava.
#   * launcher   — typing in the `> _` prompt raises a vertical result list
#                  above the apps island (Enter/click launch, right-click pins).
#                  Mod+D "summons" it alone: apps island centred, surface on
#                  the overlay layer (visible over fullscreen windows, with
#                  exclusive keyboard focus); Esc / Mod+D / a launch closes it.
#                  niri's Mod+Alt+N / Mod+Alt+Shift+N call `bar pin N` /
#                  `bar killpin N` directly: pin N launches/focuses or dies
#                  without the launcher showing.
#   * sys        — ⬡ wallpaper strip (hover previews via awww, click sets,
#                  remembered in ~/.local/state/wallpaper/current), the night
#                  arc, the clock, and notifications (✉ count → list of open
#                  + past ones with actions/dismiss/clear; right-click = dnd,
#                  middle-click = mute; the tab line turns pink while pending).
#   * notifs     — the bar IS the notification daemon (Quickshell's
#                  NotificationServer in services/Notif.qml, mako retired):
#                  HUD cards slide in top-right (NotifPopups.qml), glow by
#                  urgency, drain a timeout bar, show action chips and icons;
#                  chime via pw-play, dnd/mute/history persisted in
#                  ~/.local/state/quickshell-bottom/notif.json. dnd turns
#                  itself on in quiet hours (below); criticals still pop.
#   * night mode — wl-gammarelay-rs daemon + a drag-able sun arc (live
#                  temperature over DBus) + `night-schedule`, a per-minute
#                  timer that ramps day/dusk/night at the times below. A
#                  manual drag sticks until the next phase change (marker in
#                  $XDG_RUNTIME_DIR, so a reboot returns to the schedule).
#
# The sys island's pop-out (ControlPanel.qml) has four pages that slide
# sideways, and a sound page above system (SoundPage.qml: PipeWire devices
# and app streams with their volumes, no helper). The four: desk (LightPage.qml, left of system: a map of the desk with
# the brightness of the laptop's screen and keys, mbp13's screen and the
# Stream Deck's trim through `desk-light` below, the RK-S70's brightness,
# lighting chips, connection and battery via services/Peripherals.qml and the
# rk-s70-ripple service in tools/rk-s70, and the G305 mouse's battery),
# system (night light, fans),
# internet (NetPage.qml: the connection, the tailnet and the Wi-Fi networks,
# each opening into a bigger view on click — addresses/radio/traffic/pings,
# the tailnet's devices with on/off and exit node through `tailnet-set`
# below, the network list with rescan and forget; tailscale and ping are
# called from /run/current-system/sw/bin since the unit's PATH lacks them)
# and bluetooth (BtPage.qml: radio via toggle_bluetooth, paired devices,
# scan and code-less pairing). The top bar's network and Bluetooth icons
# open it on their page; `qs ipc … call bar page <name>` does the same and
# `call bar net <wifi|tail|nets>` opens a section of the internet page.
#
# The QML lives in ../../config/quickshell/bottom/ (one PanelWindow per
# screen, services/ singletons for niri/mpris/night/wallpapers/pins). Nix
# only supplies the tunables (as JSON, since the config dir itself is a
# read-only store symlink), PATH for the systemd unit, and the night units.
#
# Live iteration without a rebuild:
#   quickshell -p /etc/nixos/home/config/quickshell/bottom
#   qs ipc -p /etc/nixos/home/config/quickshell/bottom call bar open|summon|"search fi"
{
  config,
  lib,
  pkgs,
  ...
}:
let
  # ── schedule tunables ──────────────────────────────────────────────────
  day = "07:30";
  dayK = 6500;
  dusk = "18:30";
  duskK = 4500;
  night = "20:30";
  nightK = 3000;
  rampMin = 30; # minutes to ramp between temperatures at each anchor
  # Dynamic wallpapers (Pictures/Wallpapers/Dynamic/{Dark,Light} pairs): the
  # schedule phases that show the Dark member; the rest show Light. Read by
  # the bar (config.json → services/Wallpapers.qml) and by wallpaper-apply.
  dynamicDarkPhases = [
    "dusk"
    "night"
  ];

  # Seed only — once pins.json exists the bar owns the list.
  defaultPins = [
    "obsidian"
    "steam"
    "firefox"
    "kitty"
  ];
  wallpaperDir = "${config.home.homeDirectory}/Pictures/Wallpapers";
  # what wallpaper-ingest converts clips to: the built-in panel's pixels, 30 fps
  videoW = 2560;
  videoH = 1600;
  videoFps = 30;
  chime = "${pkgs.sound-theme-freedesktop}/share/sounds/freedesktop/stereo/message-new-instant.oga";
  # the bar's do-not-disturb schedule (H-H, local; "" = none): 23:00-08:00, the
  # same hours as mbp13's companion and nixin's outdated toast (packages.nix).
  # Right-click on the ✉ flips it by hand until the schedule's next turn.
  quietHours = "23-8";

  gammaBus = "rs.wl-gammarelay / rs.wl.gammarelay";

  # night-schedule apply|set K|auto|status — stateless piecewise-linear
  # temperature from wall time. Run by the timer every minute; `set` is what
  # the bar's arc calls, `auto` returns to the schedule.
  nightSchedule = pkgs.writeShellScriptBin "night-schedule" ''
    set -u
    PATH=${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.systemd
        pkgs.gawk
      ]
    }
    day=${day}; dusk=${dusk}; night=${night}
    dayK=${toString dayK}; duskK=${toString duskK}; nightK=${toString nightK}
    ramp=${toString rampMin}
    marker="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/night-mode/manual"
    bus="${gammaBus}"

    mins() { local h m; IFS=: read -r h m <<<"$1"; echo $(( 10#$h * 60 + 10#$m )); }
    now=$(( 10#$(date +%H) * 60 + 10#$(date +%M) ))
    D=$(mins "$day"); U=$(mins "$dusk"); N=$(mins "$night")

    # [s, e) on a 24 h circle
    in_range() { if (( $1 <= $2 )); then (( $3 >= $1 && $3 < $2 )); else (( $3 >= $1 || $3 < $2 )); fi; }
    # linear a→b over $ramp minutes starting at anchor s
    interp() { local a=$1 b=$2 s=$3 d=$(( ($4 - $3 + 1440) % 1440 ));
      if (( d >= ramp )); then echo "$b"; else echo $(( a + (b - a) * d / ramp )); fi; }

    if in_range "$D" "$U" "$now"; then phase=day;   K=$(interp "$nightK" "$dayK"  "$D" "$now")
    elif in_range "$U" "$N" "$now"; then phase=dusk; K=$(interp "$dayK"  "$duskK" "$U" "$now")
    else phase=night; K=$(interp "$duskK" "$nightK" "$N" "$now"); fi

    # shellcheck disable=SC2086
    current() { busctl --user get-property $bus Temperature 2>/dev/null | awk '{print $2}'; }
    # shellcheck disable=SC2086
    write() { busctl --user set-property $bus Temperature q "$1"; }

    case "''${1:-status}" in
      apply)
        # daemon not up yet (timer fired before graphical-session): nothing to do
        [ -n "$(current)" ] || exit 0
        if [ -f "$marker" ]; then
          # a manual override holds until the phase it was made in ends
          [ "$(cat "$marker")" = "$phase" ] && exit 0
          rm -f "$marker"
        fi
        [ "$(current)" = "$K" ] || write "$K"
        ;;
      set)
        k=''${2:?usage: night-schedule set <kelvin>}
        write "$k" || exit 1
        mkdir -p "$(dirname "$marker")" && echo "$phase" > "$marker"
        ;;
      auto)
        rm -f "$marker"
        exec "$0" apply
        ;;
      status)
        cur=$(current); [ -n "$cur" ] || cur=--
        mode=auto; [ -f "$marker" ] && mode=manual
        echo "$cur $phase $mode"
        ;;
      *) echo "usage: night-schedule [apply|set K|auto|status]" >&2; exit 2 ;;
    esac
  '';
  # waits for the daemon's socket, then shows the remembered wallpaper (the
  # bar writes ~/.local/state/wallpaper/current on every pick)
  # A Dynamic pair member is swapped for the variant the schedule's phase
  # wants (the bar does the same while running), so a reboot at night after a
  # daytime pick comes up Dark. Pairs match by name with the trailing
  # -Dark/_dark/-Light/_light stripped, case-insensitively.
  # `wallpaper-dynamic-pick PATH`: a Dynamic pair member → the member the
  # schedule's phase wants (Dark in dynamicDarkPhases, else Light); anything
  # else unchanged. One place for wallpaper-apply (the still / poster) and
  # wallpaper-video (the clip), so after a reboot at night both show the Dark
  # member of a video pair, not the Light one that was picked by day.
  dynamicPick = pkgs.writeShellScriptBin "wallpaper-dynamic-pick" ''
    PATH=${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.findutils
        pkgs.gawk
        nightSchedule
      ]
    }
    img=$1
    case "$img" in
      */Dynamic/Dark/*|*/Dynamic/Light/*)
        phase=$(night-schedule status 2>/dev/null | awk '{print $2}')
        want=Light
        case " ${lib.concatStringsSep " " dynamicDarkPhases} " in *" $phase "*) want=Dark ;; esac
        base=$(basename "$img"); base=''${base%.*}; base=''${base,,}
        base=''${base%[-_]dark}; base=''${base%[-_]light}
        hit=$(find "$(dirname "$(dirname "$img")")/$want" -maxdepth 1 -iname "$base[-_]$want.*" | head -n1)
        [ -r "$hit" ] && img=$hit
        ;;
    esac
    printf '%s\n' "$img"
  '';

  wallpaperApply = pkgs.writeShellScriptBin "wallpaper-apply" ''
    PATH=${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.findutils
        pkgs.gawk
        pkgs.awww
        pkgs.ffmpeg # a clip's first-frame poster, made on first use (below)
        dynamicPick
      ]
    }
    for _ in $(seq 50); do awww query >/dev/null 2>&1 && break; sleep 0.2; done
    img=$(cat "$HOME/.local/state/wallpaper/current" 2>/dev/null || true)
    [ -r "$img" ] || img="$HOME/Pictures/Wallpapers/wallpaper.png"
    img=$(wallpaper-dynamic-pick "$img")
    # a video: awww shows its first frame at full resolution (Animated/.posters,
    # written by wallpaper-ingest, or made here the first time) under
    # wallpaper-video.service, which starts on that same frame. The 480 px
    # strip thumb is only a fallback: stretched to the screen it looked soft.
    case "''${img,,}" in
      *.mp4|*.webm|*.mkv|*.mov)
        poster="$(dirname "$img")/.posters/$(basename "''${img%.*}").png"
        if [ ! -s "$poster" ]; then
          mkdir -p "$(dirname "$poster")"
          ffmpeg -nostdin -hide_banner -loglevel error -y -i "$img" -frames:v 1 "$poster.tmp.png" \
            && mv "$poster.tmp.png" "$poster" || rm -f "$poster.tmp.png"
        fi
        if [ -s "$poster" ]; then img=$poster
        else img="$(dirname "$img")/.thumbs/$(basename "''${img%.*}").jpg"; fi
        [ -r "$img" ] || img="$HOME/Pictures/Wallpapers/wallpaper.png"
        ;;
    esac
    exec awww img "$img" --transition-type wipe --transition-fps 60
  '';

  # ── video wallpapers ───────────────────────────────────────────────────
  # awww can't play video and preloads every frame of a GIF (a 4K, 4000-frame
  # one never finishes loading), so clips go through mpvpaper instead:
  #   * wallpaper-video.service plays ~/.local/state/wallpaper/current when it
  #     is a video (VA-API decode, paused while the wallpaper is hidden) and
  #     exits when it is a still. By default a clip plays on mains power and
  #     holds its first frame on battery; ~/.local/state/wallpaper/video-mode
  #     ("play" | "still", written by the bar's ▶ toggle) overrides that until
  #     the power source flips. The bar restarts/stops it on every pick, on a
  #     toggle and when the power source flips.
  #   * wallpaper-ingest converts whatever lands in Wallpapers/Animated-stage
  #     to a display-sized 30 fps H.264 loop in Wallpapers/Animated (+ a thumb
  #     in .thumbs for the strip and wallpaper-accent, and a full-size first
  #     frame in .posters for awww, both beside the clip). Subfolders carry
  #     over: Animated-stage/Anime/x.gif → Animated/Anime/x.mp4, and every
  #     folder of Animated gets an empty twin in the stage to drop into. The
  #     source moves to the same subfolder of Wallpapers/.animated-originals
  #     (of .animated-originals/failed if ffmpeg choked on it), so the stage
  #     ends up holding only empty folders. Before that it backfills clips
  #     moved around by hand: a clip without a thumb / poster beside it gets
  #     the orphaned one from where it used to live, or a fresh one.
  #     wallpaper-ingest-watch starts it on any write under the stage (a path
  #     unit is not recursive), and the bar starts it on every strip open.
  wallpaperVideo = pkgs.writeShellScript "wallpaper-video" ''
    img=$(${pkgs.coreutils}/bin/cat "$HOME/.local/state/wallpaper/current" 2>/dev/null || true)
    # a Dynamic video pair: the member the phase wants, like wallpaper-apply
    img=$(${dynamicPick}/bin/wallpaper-dynamic-pick "$img")
    case "''${img,,}" in
      *.mp4|*.webm|*.mkv|*.mov) [ -r "$img" ] || exit 0 ;;
      *) exit 0 ;;
    esac
    # Still = mpv paused on the first frame: the real frame at full quality,
    # and after that first decode no new frames at all. Without -p, because
    # mpvpaper's auto-pause would un-pause it whenever the wallpaper becomes
    # visible again. The bar's ▶ toggle writes video-mode (play | still);
    # without it a clip plays on mains power and is still on battery, where
    # playing keeps the iGPU busy for a moving background.
    opts="no-audio loop hwdec=auto-safe panscan=1.0 no-osc no-input-default-bindings"
    mode=
    { read -r mode < "$HOME/.local/state/wallpaper/video-mode"; } 2>/dev/null || true
    still=
    case "$mode" in
      still) still=1 ;;
      play) ;;
      *)
        for s in /sys/class/power_supply/*; do
          t= st=
          read -r t < "$s/type" 2>/dev/null || continue
          [ "$t" = Battery ] || continue
          read -r st < "$s/status" 2>/dev/null || continue
          [ "$st" = Discharging ] && still=1
        done
        ;;
    esac
    if [ -n "$still" ]; then
      exec ${pkgs.mpvpaper}/bin/mpvpaper -o "$opts pause" '*' "$img"
    fi
    exec ${pkgs.mpvpaper}/bin/mpvpaper -p -o "$opts" '*' "$img"
  '';

  wallpaperIngest = pkgs.writeShellScriptBin "wallpaper-ingest" ''
    set -u
    PATH=${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.findutils
        pkgs.ffmpeg
        pkgs.libnotify
      ]
    }
    root="${wallpaperDir}"
    stage="$root/Animated-stage"
    out="$root/Animated"
    orig="$root/.animated-originals"
    mkdir -p "$stage" "$out" "$orig/failed"
    # one stage folder per Animated folder, to drop into
    find "$out" -mindepth 1 -type d -not -path '*/.*' -printf '%P\0' | while IFS= read -r -d "" d; do
      mkdir -p "$stage/$d"
    done

    # backfill: every clip needs .thumbs/<name>.jpg and .posters/<name>.png
    # beside it. A clip moved by hand left them in its old folder: move the
    # orphan (one whose clip is gone) over, else make a new one.
    vids() { find "$root" -mindepth 1 -not -path '*/.*' -not -path "$stage/*" -type f \
      \( -iname '*.mp4' -o -iname '*.webm' -o -iname '*.mkv' -o -iname '*.mov' \) -print0; }
    orphan() { # orphan <kind> <name> <ext> → path of an unclaimed one, if any
      find "$root" -not -path "$stage/*" -path "*/$1/*" -type f -name "*.$3" -print0 |
        while IFS= read -r -d "" t; do
          n=$(basename "$t"); [ "''${n%.*}" = "$2" ] || continue
          home=$(dirname "$(dirname "$t")")
          ls "$home/$2".* >/dev/null 2>&1 && continue   # still has its clip
          printf '%s\n' "$t"; break
        done
    }
    vids | while IFS= read -r -d "" v; do
      d=$(dirname "$v"); n=$(basename "''${v%.*}")
      th="$d/.thumbs/$n.jpg"; po="$d/.posters/$n.png"
      if [ ! -s "$th" ]; then
        mkdir -p "$d/.thumbs"
        o=$(orphan .thumbs "$n" jpg)
        if [ -n "$o" ]; then mv "$o" "$th"
        else
          ffmpeg -nostdin -hide_banner -loglevel error -y -ss 1 -i "$v" -frames:v 1 -vf scale=480:-2 "$th" </dev/null \
            || ffmpeg -nostdin -hide_banner -loglevel error -y -i "$v" -frames:v 1 -vf scale=480:-2 "$th" </dev/null \
            || rm -f "$th"
        fi
      fi
      if [ ! -s "$po" ]; then
        mkdir -p "$d/.posters"
        o=$(orphan .posters "$n" png)
        if [ -n "$o" ]; then mv "$o" "$po"
        else
          ffmpeg -nostdin -hide_banner -loglevel error -y -i "$v" -frames:v 1 "$po.tmp.png" </dev/null \
            && mv "$po.tmp.png" "$po" || rm -f "$po.tmp.png"
        fi
      fi
    done

    # never upscale; a source bigger than the panel shrinks until it just covers it
    vf="scale=w='min(iw,${toString videoW})':h='min(ih,${toString videoH})':force_original_aspect_ratio=increase:force_divisible_by=2:flags=lanczos,fps=${toString videoFps},format=yuv420p"
    # move a source out of the stage dir without clobbering an earlier one
    keep() {
      dst="$2/$(basename "$1")"
      [ ! -e "$dst" ] || dst="$2/$(date +%s)-$(basename "$1")"
      mv "$1" "$dst"
    }
    while :; do
      f=$(find "$stage" -mindepth 1 -type f -not -path '*/.*' | sort | head -n1)
      [ -n "$f" ] || break
      # still being copied in?
      s1=$(stat -c %s "$f"); sleep 3; s2=$(stat -c %s "$f" 2>/dev/null || echo gone)
      [ "$s1" = "$s2" ] || continue
      # its folder under the stage ("" or "Anime" or "Anime/Old") carries over
      sub=$(dirname "''${f#"$stage"/}"); [ "$sub" = . ] && sub=""
      to="$out''${sub:+/$sub}"
      mkdir -p "$to/.thumbs" "$to/.posters"
      base=$(basename "''${f%.*}")
      name=$base; n=2
      while [ -e "$to/$name.mp4" ]; do name="$base-$n"; n=$((n + 1)); done
      tmp="$to/.$name.tmp.mp4"
      if ffmpeg -nostdin -hide_banner -loglevel error -y -i "$f" -map 0:v:0 -an -map_metadata -1 \
           -vf "$vf" -c:v libx264 -preset slow -crf 20 -movflags +faststart "$tmp" \
         && ffmpeg -nostdin -hide_banner -loglevel error -y -ss 1 -i "$tmp" -frames:v 1 -vf scale=480:-2 "$to/.thumbs/$name.jpg" \
         && ffmpeg -nostdin -hide_banner -loglevel error -y -i "$tmp" -frames:v 1 "$to/.posters/$name.png"; then
        mv "$tmp" "$to/$name.mp4"
        mkdir -p "$orig''${sub:+/$sub}"
        keep "$f" "$orig''${sub:+/$sub}"
        notify-send -a wallpaper -i "$to/.thumbs/$name.jpg" "Wallpaper ready" "''${sub:+$sub/}$name" || true
      else
        rm -f "$tmp" "$to/.thumbs/$name.jpg" "$to/.posters/$name.png"
        mkdir -p "$orig/failed''${sub:+/$sub}"
        keep "$f" "$orig/failed''${sub:+/$sub}"
        notify-send -a wallpaper "Wallpaper convert failed" "''${sub:+$sub/}$(basename "$f") → .animated-originals/failed" || true
      fi
    done
  '';

  # nixos-switch — the bar's 󱄅 button (bottom/Bar.qml, sys fold), also fine
  # from a terminal. Runs the rebuild as the transient user unit
  # `nixos-switch` rather than under the bar, because the switch restarts
  # quickshell.service. sudo is the only auth (Touch ID first, then the
  # fuzzel askpass after its 10 s timeout); its own prompts and errors go to
  # `auth`, so `log` stays empty until it has authenticated and the bar's
  # SwitchHud (services/Switch.qml) slides down only after a good scan.
  # A second call while a run is live does nothing.
  # `nixos-switch --remote[-all]` builds on mbp13 (tools/remote-build.nix).
  # nixos-rebuild's output goes through `nix-plan --filter` (also in
  # remote-build.nix), which renders it readable into `log` and records the
  # derivation plan for mbp13's build kiosk.
  # `nixos-switch --preview` (the bar's click) builds /etc/nixos as the user
  # first (no sudo: nix reads the root-owned checkout fine, the daemon
  # builds), writes what would change to `preview` and waits for
  # `nixos-switch --go` / `--cancel` (the HUD's Switch / Cancel chips). Go
  # switches to that very store path (`--store-path`: no second eval, and
  # nothing that landed in /etc/nixos meanwhile sneaks in); Cancel, or no
  # answer in 15 min, ends with status `cancel`, which the HUD reads as idle.
  #   phase    build | ready | switch (preview runs only)
  #   preview  `@key value` lines, then `nix store diff-closures` output
  # tailnet-set — the internet page's tailnet switches (bottom/NetPage.qml).
  # tailscale has no operator set, so a change needs root: this runs the one
  # tailscale command through sudo (Touch ID first, then the fuzzel askpass)
  # and accepts nothing else:
  #   tailnet-set up | down
  #   tailnet-set exit <host>   use that device as exit node; "" clears it.
  #                             <host> must be a peer that offers one
  # The outcome ("ok" or the error text) goes to $XDG_RUNTIME_DIR/
  # tailnet-set.status, which the page watches.
  tailnetAskpass = pkgs.writeShellScript "tailnet-set-askpass" ''
    exec ${pkgs.fuzzel}/bin/fuzzel --dmenu --password --lines 0 --prompt "sudo tailscale  "
  '';
  tailnetSet = pkgs.writeShellScriptBin "tailnet-set" ''
    ts=/run/current-system/sw/bin/tailscale
    out=''${XDG_RUNTIME_DIR:-/tmp}/tailnet-set.status
    fail() { printf '%s\n' "$1" > "$out"; echo "tailnet-set: $1" >&2; exit "''${2:-1}"; }
    case "''${1:-}" in
      up | down) [ $# -eq 1 ] || fail "usage: tailnet-set up|down|exit <host>" 2; set -- "$1" ;;
      exit)
        [ $# -eq 2 ] || fail "usage: tailnet-set up|down|exit <host>" 2
        node=$2
        if [ -n "$node" ]; then
          "$ts" status --json | ${pkgs.jq}/bin/jq -e --arg n "$node" \
            '[.Peer[]? | select(.ExitNodeOption) | .HostName] | index($n) != null' > /dev/null \
            || fail "$node does not offer an exit node" 2
        fi
        set -- set "--exit-node=$node"
        ;;
      *) fail "usage: tailnet-set up|down|exit <host>" 2 ;;
    esac
    : > "$out"
    if msg=$(SUDO_ASKPASS=${tailnetAskpass} /run/wrappers/bin/sudo -A "$ts" "$@" 2>&1); then
      echo ok > "$out"
    else
      fail "''${msg##*$'\n'}"
    fi
  '';

  # desk-light — the lighting page's reach to mbp13 (bottom/services/
  # DeskLight.qml): the 13's screen backlight and the Stream Deck's trim (the
  # deck follows that screen; the trim is how far above or below it runs, read
  # by the kioskdeck plugin from ~/.local/state/kiosk/deck-trim on mbp13).
  #   desk-light get            print the state
  #   desk-light 13 <1-100>     the 13's screen, in percent
  #   desk-light trim <-60-60>  the deck's trim, in percentage points
  # Every call prints "<screen %> <trim>" as it is afterwards. One ssh, kept
  # open for two minutes so a drag does not reconnect for each value. The
  # backlight is set through logind as the session on the 13's seat, which
  # needs no root and no rule on mbp13.
  deskLight = pkgs.writeShellScriptBin "desk-light" ''
    usage() { echo "usage: desk-light get | 13 <1-100> | trim <-60-60>" >&2; exit 2; }
    num() { case "$1" in "" | - | *[!0-9-]* | ?*-*) usage ;; esac; }
    case "''${1:-}" in
      get) [ $# -eq 1 ] || usage; set -- get 0 ;;
      13) [ $# -eq 2 ] || usage; num "$2"; [ "$2" -ge 1 ] && [ "$2" -le 100 ] || usage ;;
      trim) [ $# -eq 2 ] || usage; num "$2"; [ "$2" -ge -60 ] && [ "$2" -le 60 ] || usage ;;
      *) usage ;;
    esac
    exec /run/current-system/sw/bin/ssh -o BatchMode=yes -o ConnectTimeout=4 \
      -o ControlMaster=auto -o ControlPersist=120 \
      -o "ControlPath=''${XDG_RUNTIME_DIR:-/tmp}/desk-light-%C" \
      mbp13 sh -s -- "$1" "$2" <<'REMOTE'
    set -u
    op=$1 val=$2
    trimf=''${XDG_STATE_HOME:-$HOME/.local/state}/kiosk/deck-trim
    for bl in /sys/class/backlight/*; do [ -r "$bl/max_brightness" ] && break; done
    read -r max < "$bl/max_brightness" || exit 1
    case $op in
      13)
        id=$(loginctl list-sessions --no-legend | awk '$4 == "seat0" { print $1; exit }')
        [ -n "$id" ] || { echo "no session on the 13's seat" >&2; exit 1; }
        path=$(busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager GetSession s "$id" | cut -d'"' -f2)
        raw=$(( (val * max + 50) / 100 )); [ "$raw" -ge 1 ] || raw=1
        busctl call org.freedesktop.login1 "$path" org.freedesktop.login1.Session SetBrightness ssu backlight "''${bl##*/}" "$raw" > /dev/null || exit 1
        ;;
      trim)
        mkdir -p "''${trimf%/*}" && echo "$val" > "$trimf.new" && mv "$trimf.new" "$trimf" || exit 1
        ;;
    esac
    read -r cur < "$bl/brightness" || exit 1
    trim=0
    [ -r "$trimf" ] && read -r t < "$trimf" && case $t in "" | - | *[!0-9-]* | ?*-*) ;; *) trim=$t ;; esac
    echo "$(( (cur * 100 + max / 2) / max )) $trim"
    REMOTE
  '';

  switchAskpass = pkgs.writeShellScript "nixos-switch-askpass" ''
    exec ${pkgs.fuzzel}/bin/fuzzel --dmenu --password --lines 0 --prompt "sudo nixos-rebuild  "
  '';
  switchRun = pkgs.writeShellScript "nixos-switch-run" ''
    # full system PATH: sudo passes it on to nixos-rebuild
    PATH=${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.libnotify
      ]
    }:/run/wrappers/bin:/run/current-system/sw/bin
    d=$1
    shift # then --preview, then extra nixos-rebuild args (--remote's --builders ...)
    pre=""; [ "''${1:-}" = --preview ] && { pre=1; shift; }
    np=${config.home.profileDirectory}/bin/nix-plan
    host=$(cat /proc/sys/kernel/hostname)
    lbl="nixos-switch"
    case "$*" in *builders*) lbl="nixos-switch --remote" ;; esac
    lbl="$lbl · $host system"
    put() { echo "$2" > "$d/$1.tmp" && mv -f "$d/$1.tmp" "$d/$1"; }
    # run "$@" with its output (nix's internal-json when nix-plan is there)
    # rendered into `log`; its own stderr (sudo's prompts) goes to `auth`
    fmt=(); [ -x "$np" ] && fmt=(-v --log-format internal-json)
    logged() {
      local label=$1; shift
      if [ -x "$np" ]; then
        rm -f "$d/rc"
        {
          "$@" 2>>"$d/auth"
          r=$?
          echo "$r" > "$d/rc"
          echo "@nix-plan-rc $r"
        } | {
          # if the filter dies mid-switch, keep draining the pipe (raw lines into
          # the log) so nixos-rebuild never takes a SIGPIPE halfway through
          "$np" --filter --label "$label" >"$d/log" 2>&1 || cat >>"$d/log"
        }
        r=$(cat "$d/rc" 2>/dev/null || echo 1)
      else
        "$@" >"$d/log" 2>>"$d/auth"
        r=$?
      fi
    }
    src=(--flake /etc/nixos)
    if [ -n "$pre" ]; then
      put phase build
      logged "$lbl · preview" sh -c 'exec nix build "$@" 2>&1' sh --out-link "$d/result" \
        "/etc/nixos#nixosConfigurations.\"$host\".config.system.build.toplevel" "''${fmt[@]}" "$@"
      [ "$r" = 0 ] || { put status "$r"; exit 0; }
      new=$(readlink -f "$d/result")
      old=$(readlink -f /run/current-system)
      {
        [ "$new" = "$old" ] && echo "@same"
        # closure size delta in MiB (two DB lookups; path-info sorts by hash)
        a=""; b=""
        while read -r p z; do
          [ "$p" = "$old" ] && a=$z
          [ "$p" = "$new" ] && b=$z
        done < <(nix path-info -S "$old" "$new" 2>/dev/null)
        [ -n "$a" ] && [ -n "$b" ] && echo "@size $(( (b - a) / 1048576 ))"
        # services whose unit file changes: what switch-to-configuration
        # restarts or reloads if they run (an upper bound: some opt out)
        u=()
        for f in "$new"/etc/systemd/system/*.service; do
          o=$old/etc/systemd/system/''${f##*/}
          [ -e "$o" ] && [ ! "$o" -ef "$f" ] && u+=("''${f##*/}")
        done
        echo "@units ''${#u[@]} ''${u[*]}"
        if [ ! "$new/kernel" -ef /run/booted-system/kernel ]; then
          k=$(readlink -f "$new/kernel"); k=''${k%/*}
          echo "@kernel ''${k#/nix/store/*-}"
        fi
        NO_COLOR=1 nix store diff-closures "$old" "$new" 2>&1
      } > "$d/preview.tmp"
      mv -f "$d/preview.tmp" "$d/preview"
      rm -f "$d/answer"
      put phase ready
      # wait for the HUD's Switch / Cancel (nixos-switch --go / --cancel);
      # read -t on a pipe nothing writes to is the pause, no sleep fork
      exec {fd}<> <(:)
      a=""
      for ((i = 0; i < 1800; i++)); do
        [ -s "$d/answer" ] && { read -r a < "$d/answer"; break; }
        read -r -t 0.5 -u "$fd" _
      done
      exec {fd}<&-
      rm -f "$d/preview"
      if [ "$a" != go ]; then
        rm -f "$d/result"
        put status cancel
        exit 0
      fi
      put phase switch
      # the built system itself: builders are moot, nothing left to build
      src=(--store-path "$new")
      set --
    fi
    logged "$lbl" sudo -A -H ${pkgs.bash}/bin/sh -c 'exec /run/current-system/sw/bin/nixos-rebuild switch "$@" 2>&1' sh "''${src[@]}" "''${fmt[@]}" "$@"
    rm -f "$d/result"
    put status "$r"
    if [ "$r" != 0 ] && [ ! -s "$d/log" ]; then
      notify-send -a nixos-switch "Switch cancelled" "$(tail -n1 "$d/auth")" || true
    fi
  '';
  # the unit's ExecStopPost: a run that was stopped or killed before writing
  # `status` (systemctl --user stop nixos-switch, OOM) would leave the bar's
  # SwitchHud on "running" until the next switch; write systemd's exit status
  # (TERM, KILL, ...) so it reads as failed. A finished run's status stays.
  switchStopPost = pkgs.writeShellScript "nixos-switch-stoppost" ''
    d=$1
    [ -e "$d/status" ] || { echo "''${EXIT_STATUS:-1}" > "$d/status.tmp" && ${pkgs.coreutils}/bin/mv -f "$d/status.tmp" "$d/status"; }
  '';
  nixosSwitch = pkgs.writeShellScriptBin "nixos-switch" ''
    set -u
    PATH=${
      lib.makeBinPath [
        pkgs.coreutils
        pkgs.systemd
      ]
    }
    unit=nixos-switch
    d="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/nixos-switch"
    pre=()
    case "''${1:-}" in
      # the HUD's Switch / Cancel: answer a preview that is waiting for one
      --go|--cancel)
        [ "$(cat "$d/phase" 2>/dev/null)" = ready ] || exit 1
        echo "''${1#--}" > "$d/answer.tmp" && mv -f "$d/answer.tmp" "$d/answer"
        exit 0 ;;
      --preview) pre=(--preview); shift ;;
    esac
    systemctl --user is-active -q "$unit" && exit 0
    # --remote / --remote-all: build on mbp13 (tools/remote-build.nix). Only
    # big-parallel jobs (the T2 kernel) by default, everything with -all.
    # mbp13 asleep/offline -> a normal local switch, with a notification.
    extra=()
    case "''${1:-}" in
      --remote|--remote-all)
        mode=""; [ "$1" = --remote-all ] && mode=--all
        if b=$(${config.home.profileDirectory}/bin/mbp13-builders $mode 2>/dev/null); then
          extra=(--option builders "$b" --option builders-use-substitutes true)
          [ -n "$mode" ] && extra+=(--max-jobs 0)
        else
          ${pkgs.libnotify}/bin/notify-send -a nixos-switch "mbp13 unreachable" "Switching with a local build instead" || true
          echo "nixos-switch: mbp13 unreachable, building locally" >&2
        fi ;;
    esac
    mkdir -p "$d"
    : > "$d/log"
    rm -f "$d/status" "$d/auth" "$d/phase" "$d/preview" "$d/answer"
    systemctl --user reset-failed "$unit" 2>/dev/null
    exec systemd-run --user --quiet --collect --unit="$unit" \
      --setenv=SUDO_ASKPASS=${switchAskpass} \
      --property="ExecStopPost=${switchStopPost} $d" \
      ${switchRun} "$d" "''${pre[@]}" "''${extra[@]}"
  '';

  # ── follow-wallpaper accent ────────────────────────────────────────────
  # `wallpaper-accent [--follow on|off] [image]` — called by the bar when a
  # wallpaper is picked (services/Wallpapers.qml) and when the ◐ accent chip
  # is toggled (Theme.qml). Finds the image's dominant vibrant hue (matugen's
  # own picker prefers tiny saturated details over the colour that fills the
  # frame) and hands it to wallpaper-accent-derive (wallpaper-accent-derive.py
  # beside this file), which builds three accents from it: the source itself
  # and two hue rotations, checked against famously bad pairs (red/green,
  # red/blue), colour-blind confusion and the fixed status colours. Writes:
  #   ~/.local/state/wallpaper/accent-colors.json  accent (60, ring/glow),
  #                                                 accentText (80, → cyan),
  #                                                 accentHi (90), accentDim (35),
  #                                                 accent2/accent2Text (60/70, → pink),
  #                                                 accent3 (70, → purple), the
  #                                                 seeds, and `notes` on rejects
  #   ~/.local/state/wallpaper/palette.json        full matugen JSON (source hue)
  #   ~/.local/state/wallpaper/niri-accent.kdl     focus-ring active-color when
  #                                                 follow is on, a comment when off
  # niri `include optional=true`s that last file (config.kdl) and live-reloads.
  # Monochrome wallpaper (no vivid colour, or only tiny specks of it) → the
  # helper measures the image itself and builds an "inverse shade" set: almost
  # white accents on a dark wallpaper, deeper tinted ones on a light one, hue
  # opposite the image's grey cast (stock cyan's hue without one).
  wallpaperAccentDerive =
    pkgs.writers.writePython3Bin "wallpaper-accent-derive"
      {
        flakeIgnore = [
          "E501"
          "E741"
        ];
      }
      (
        builtins.replaceStrings
          [ "@matugen@" "@magick@" ]
          [ "${pkgs.matugen}/bin/matugen" "${pkgs.imagemagick}/bin/magick" ]
          (builtins.readFile ./wallpaper-accent-derive.py)
      );

  wallpaperAccent = pkgs.writeShellScriptBin "wallpaper-accent" ''
            set -u
            PATH=${
              lib.makeBinPath [
                pkgs.coreutils
                pkgs.diffutils # cmp
                pkgs.gawk
                pkgs.imagemagick
              ]
            }
            state="$HOME/.local/state/wallpaper"
            mkdir -p "$state"
            follow=""
            if [ "''${1:-}" = "--follow" ]; then follow=$2; shift 2; fi
            img="''${1:-$(cat "$state/current" 2>/dev/null || true)}"
        # a video: sample its poster frame (written by wallpaper-ingest)
        case "''${img,,}" in
          *.mp4|*.webm|*.mkv|*.mov) img="$(dirname "$img")/.thumbs/$(basename "''${img%.*}").jpg" ;;
        esac
            # (gawk, not grep: grep is not on this script's PATH)
            [ -n "$follow" ] || { gawk '/"follow": *true/ { f=1 } END { exit !f }' "$state/accent.json" 2>/dev/null && follow=on || follow=off; }

            # dominant vibrant hue: 120x120 copy quantised to 24 colours, each weighted
            # pixels*sat*val², summed into 15° hue buckets (3-bucket window); print the
            # most vivid colour of the winning family. Greys only → print nothing, so
            # the stock palette stays (matugen would otherwise invent a teal from grey).
            dominant() {
              magick "$1" -resize '120x120!' -colors 24 -depth 8 -format '%c' histogram:info:- 2>/dev/null | gawk '
                match($0, /^ *([0-9]+): *\(([0-9]+),([0-9]+),([0-9]+)/, m) {
                  n=m[1]; R=m[2]; G=m[3]; B=m[4]; r=R/255; g=G/255; b=B/255
                  mx=(r>g?r:g); mx=(mx>b?mx:b); mn=(r<g?r:g); mn=(mn<b?mn:b); d=mx-mn
                  v=mx; s=(mx>0)?d/mx:0
                  if (s < 0.25 || v < 0.25) next
                  if (d == 0) h=0; else if (mx==r) h=60*(((g-b)/d)%6); else if (mx==g) h=60*((b-r)/d+2); else h=60*((r-g)/d+4)
                  if (h < 0) h+=360
                  k++; hue[k]=h; vivid[k]=s*v; hex[k]=sprintf("#%02x%02x%02x", R, G, B)
                  bk=int(h/15); acc[bk]+=n*s*v*v
                }
                END {
                  if (k == 0) exit
                  best=-1
                  for (i=0;i<24;i++) { w=acc[(i+23)%24]+acc[i]+acc[(i+1)%24]; if (w>best) { best=w; bb=i } }
                  bv=-1
                  for (j=1;j<=k;j++) { d=int(hue[j]/15)-bb; if (d<0) d=-d; if (d>12) d=24-d; if (d<=1 && vivid[j]>bv) { bv=vivid[j]; out=hex[j] } }
                  print out
                }'
            }
            src=""
            if [ -n "$img" ] && [ -r "$img" ]; then src=$(dominant "$img"); fi
            # writes accent-colors.json (monochrome set for a colourless image), prints
            # ring (tone 60), dim (35), text (80, → cyan), accent3 (→ purple),
            # accent2 (60, → pink) and accent2Text (70)
            read -r accent dim text purple pink pinktext hi < <(${wallpaperAccentDerive}/bin/wallpaper-accent-derive "$src" "$state" "$img")
            [ -n "''${hi:-}" ] || { accent="#00ffc8"; dim="#563466"; text="#00ffc8"; purple="#d57bff"; pink="#ff0055"; pinktext="#ff0055"; hi="#00ffc8"; }
            # replace FILE with FILE.tmp only when it changed (niri reloads its whole
            # config on every write); fails when nothing changed
            swap() { if cmp -s "$1.tmp" "$1"; then rm -f "$1.tmp"; return 1; else mv "$1.tmp" "$1"; fi; }
            if [ "$follow" = on ]; then
              printf '// written by wallpaper-accent — focus ring follows the wallpaper (tone 60),\n// the inactive ring tone 35, the column insert hint the ring at 50%%\nlayout {\n  focus-ring {\n    active-color "%s"\n    inactive-color "%s"\n  }\n  insert-hint {\n    color "%s80"\n  }\n}\n' "$accent" "$dim" "$accent" > "$state/niri-accent.kdl.tmp"
            else
              printf '// written by wallpaper-accent — accent off, config.kdl colours apply\n' > "$state/niri-accent.kdl.tmp"
              # stock palette for everything below (hyprlock, kitty, the writers)
              accent="#00ffc8"; dim="#563466"; text="#00ffc8"; hi="#00ffc8"
              purple="#d57bff"; pink="#ff0055"; pinktext="#ff0055"
            fi
            swap "$state/niri-accent.kdl" || true
            # hyprlock (lock/hyprlock.nix) `source`s this at every lock: clock, ring
            # and text = cyan, date + Touch ID prompt + verifying = purple. Its
            # fail / caps-lock colours stay fixed there.
            printf '# written by wallpaper-accent (follow %s)\n$lock_cyan = rgb(%s)\n$lock_purple = rgb(%s)\n' "$follow" "''${text#\#}" "''${purple#\#}" > "$state/hyprlock-accent.conf.tmp"
            swap "$state/hyprlock-accent.conf" || true
            # kitty (terminal/kitty.nix) `include`s this; open kittys get it live
            # through their remote-control sockets. Decoration only: cursor, trail,
            # selection, url, active border, tabs. The 16 ANSI colours, the text
            # colour and the bell stay the theme's. Follow off = the theme's values.
            if [ "$follow" = on ]; then
              set -- on "$text" "$accent" "$dim" "#eeffff" "$purple" "$pink" "$pink" "$pinktext"
            else
              # cyberpunk.conf (kitty-themes) + kitty.nix's own cursor_trail_color
              set -- off "#00ffc8" blue "#563466" none "#fffc58" "#ff0055" "#ff0055" "#ff0055"
            fi
            {
              echo "# written by wallpaper-accent (follow $1)"
              echo "cursor $2"
              echo "cursor_trail_color $3"
              echo "selection_background $4"
              echo "selection_foreground $5"
              echo "url_color $6"
              echo "active_border_color $7"
              echo "active_tab_background $8"
              echo "inactive_tab_foreground $9"
            } > "$state/kitty-accent.conf.tmp"
            if swap "$state/kitty-accent.conf"; then
              for sock in "''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"/kitty-*; do
                [ -S "$sock" ] || continue
                timeout 3 ${pkgs.kitty}/bin/kitten @ --to "unix:$sock" set-colors --all --configured "$state/kitty-accent.conf" >/dev/null 2>&1 &
              done
              wait
            fi
    ${writers}  '';

  # per-app writers from other modules (option wallpaperAccent.writers below),
  # each in its own subshell so one failing app can't stop the others
  writers = lib.concatStrings (
    lib.mapAttrsToList (name: snippet: ''
      # ── writer: ${name} ──
      ( ${snippet}
      ) || echo "wallpaper-accent: writer ${name} failed" >&2
    '') config.wallpaperAccent.writers
  );

in
{
  # Other modules add their app's accent file here, e.g.
  #   wallpaperAccent.writers.fuzzel = ''
  #     printf '...' "$text" > "$state/fuzzel-accent.ini.tmp"
  #     swap "$state/fuzzel-accent.ini" || true
  #   '';
  # A snippet runs at the end of `wallpaper-accent` (every wallpaper pick and
  # ◐ toggle), in bash, in a subshell, after the bar's own files. It sees:
  #   $follow  on | off  (off: write the app's own stock colours)
  #   $state   ~/.local/state/wallpaper (write your file here)
  #   $accent (tone 60, ring) $dim (35) $text (80, → cyan) $hi (90)
  #   $pink (accent2, 60) $pinktext (accent2Text, 70) $purple (accent3, 70)
  #     — when follow is off these hold the stock palette
  #   swap FILE   move FILE.tmp over FILE only if it changed (returns 1 if not)
  # PATH has only coreutils, diffutils, gawk and imagemagick: use
  # ''${pkgs.foo}/bin/foo for anything else. Decoration only: anything that
  # means failed / warning / ok keeps its fixed colour (Theme.qml).
  options.wallpaperAccent.writers = lib.mkOption {
    type = lib.types.attrsOf lib.types.lines;
    default = { };
    description = "Per-app shell snippets the wallpaper-accent script runs to write accent files.";
  };

  config = {
    # ── mbp13's kiosks follow this palette too ─────────────────────────────
    # Sends the effective palette (stock when follow is off) to
    # master@mbp13:~/.local/state/accent/nixos.json, which the kiosks' shared
    # Theme.qml (hosts/mbp13) watches. In the background, so a wallpaper pick
    # never waits on ssh; `mbp13-accent.pushed` records what mbp13 last got,
    # so an offline mbp13 gets the palette on the next run after it's back.
    wallpaperAccent.writers.mbp13 = ''
      f=false; [ "$follow" = on ] && f=true
      printf '{"follow": %s, "cyan": "%s", "pink": "%s", "pinkText": "%s", "purple": "%s", "ring": "%s", "dim": "%s", "hi": "%s", "from": "nixos"' \
        "$f" "$text" "$pink" "$pinktext" "$purple" "$accent" "$dim" "$hi" > "$state/mbp13-accent.json"
      if ! cmp -s "$state/mbp13-accent.json" "$state/mbp13-accent.pushed"; then
        (
          printf '%s, "at": "%s"}\n' "$(cat "$state/mbp13-accent.json")" "$(date -Iseconds)" |
            timeout 20 ${pkgs.openssh}/bin/ssh -o BatchMode=yes -o ConnectTimeout=6 mbp13 \
              'mkdir -p ~/.local/state/accent && cat > ~/.local/state/accent/nixos.json.tmp && mv ~/.local/state/accent/nixos.json.tmp ~/.local/state/accent/nixos.json' \
            && cp "$state/mbp13-accent.json" "$state/mbp13-accent.pushed"
        ) >/dev/null 2>&1 &
      fi
    '';

    programs.quickshell = {
      enable = true;
      configs.bottom = ../../config/quickshell/bottom;
      activeConfig = "bottom";
      systemd = {
        enable = true;
        target = "graphical-session.target";
      };
    };
    # The hm module doesn't restart the bar when the QML changes: the switch
    # only swaps the ~/.config/quickshell/bottom link, which quickshell's file
    # watcher doesn't notice (2026-11-20: new TopBar code sat unloaded until a
    # manual restart). Tie the unit to the QML store path so a change restarts it.
    systemd.user.services.quickshell.Unit.X-Restart-Triggers = [
      "${../../config/quickshell/bottom}"
    ];

    # ── wallpaper daemon ───────────────────────────────────────────────────
    # awww-daemon as a user service (Restart=always from the HM module) instead
    # of niri's spawn-at-startup: the niri-spawned one died silently on
    # 2026-10-13 and nothing brought it back. ExecStartPost re-applies the
    # remembered wallpaper every (re)start; ExecStartPre clears a stray daemon
    # left over from the spawn-at-startup days so the socket is free (match on
    # the full command line: the nix wrapper's comm is ".awww-daemon-wr", so
    # `pkill -x awww-daemon` finds nothing — that bit us on 2026-10-13).
    services.awww.enable = true;
    systemd.user.services.awww.Service = {
      ExecStartPre = "-${pkgs.procps}/bin/pkill -f 'awww-daemon(-wrapped)?$'";
      ExecStartPost = "-${wallpaperApply}/bin/wallpaper-apply";
      RestartSec = lib.mkForce 1;
    };

    # video wallpapers (see wallpaperVideo / wallpaperIngest above)
    systemd.user.services.wallpaper-video = {
      Unit = {
        Description = "Video wallpaper (mpvpaper) when the remembered wallpaper is a clip";
        PartOf = [ "graphical-session.target" ];
        After = [
          "graphical-session.target"
          "awww.service"
        ];
      };
      Service = {
        ExecStart = "${wallpaperVideo}";
        Restart = "on-failure";
        RestartSec = 2;
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };
    systemd.user.services.wallpaper-ingest = {
      Unit.Description = "Convert clips dropped into Wallpapers/Animated-stage";
      Service = {
        Type = "oneshot";
        ExecStart = "${wallpaperIngest}/bin/wallpaper-ingest";
        Nice = 19;
        IOSchedulingClass = "idle";
      };
    };
    # a .path unit only watches the stage folder itself, not the subfolders,
    # so inotifywait -r stands in for it. Starting an ingest that is already
    # running does nothing; its loop finds the new file on its next pass.
    # Once at startup too, for whatever landed while logged out.
    systemd.user.services.wallpaper-ingest-watch = {
      Unit.Description = "Watch Wallpapers/Animated-stage (and its folders) for new clips";
      Service = {
        ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p ${wallpaperDir}/Animated-stage";
        ExecStart = "${pkgs.writeShellScript "wallpaper-ingest-watch" ''
          ${pkgs.inotify-tools}/bin/inotifywait -m -r -q -e close_write -e moved_to --exclude '/\.' --format x "${wallpaperDir}/Animated-stage" |
            while read -r _; do ${pkgs.systemd}/bin/systemctl --user start --no-block wallpaper-ingest.service; done
        ''}";
        ExecStartPost = "${pkgs.systemd}/bin/systemctl --user start --no-block wallpaper-ingest.service";
        # the pipeline's status is the read loop's, so restart on any exit
        Restart = "always";
        RestartSec = 5;
      };
      Install.WantedBy = [ "default.target" ];
    };

    # The HM unit runs `quickshell --config bottom` with the bare systemd
    # environment, not the login PATH that niri-spawned waybar gets.
    systemd.user.services.quickshell = {
      Unit = {
        After = [ "wl-gammarelay-rs.service" ];
        PartOf = [ "graphical-session.target" ];
      };
      Service.Environment = [
        "PATH=${
          lib.makeBinPath [
            pkgs.niri
            pkgs.cava
            pkgs.awww
            pkgs.pipewire # pw-play, the notification chime
            pkgs.systemd
            pkgs.coreutils
            pkgs.findutils
            pkgs.bash
            nightSchedule
            pkgs.wl-gammarelay-rs
            pkgs.glib # gdbus: the Touch ID HUD listens on the system bus
            pkgs.brightnessctl # the OSD's screen / keyboard backlight steps (services/Osd.qml)
            pkgs.networkmanager # nmcli: the top bar's wifi frequency tooltip (services/Net.qml)
            wallpaperAccent # palette + niri focus-ring colour on wallpaper pick / accent toggle
          ]
        }:${config.home.profileDirectory}/bin" # power-cycle (power/quiet.nix) for the top bar's power glyph
      ];
    };

    systemd.user.services.wl-gammarelay-rs = {
      Unit = {
        Description = "wl-gammarelay-rs — display temperature over DBus";
        PartOf = [ "graphical-session.target" ];
        After = [ "graphical-session.target" ];
      };
      Service = {
        Type = "dbus";
        BusName = "rs.wl-gammarelay";
        ExecStart = "${pkgs.wl-gammarelay-rs}/bin/wl-gammarelay-rs run";
        Restart = "on-failure";
      };
      Install.WantedBy = [ "graphical-session.target" ];
    };

    systemd.user.services.night-schedule = {
      Unit = {
        Description = "Apply the night-mode temperature schedule";
        After = [ "wl-gammarelay-rs.service" ];
      };
      Service = {
        Type = "oneshot";
        ExecStart = "${nightSchedule}/bin/night-schedule apply";
      };
    };
    systemd.user.timers.night-schedule = {
      Unit.Description = "Night-mode schedule tick";
      Timer = {
        OnCalendar = "*:0/1";
        AccuracySec = "10s";
      };
      Install.WantedBy = [ "timers.target" ];
    };

    home.packages = [
      nightSchedule
      nixosSwitch
      tailnetSet # the internet page's tailnet on/off and exit node (sudo)
      deskLight # the lighting page's reach to mbp13: its screen and the deck's trim (ssh)
      pkgs.wl-gammarelay-rs
      wallpaperAccent # `wallpaper-accent --follow on|off [image]` by hand
      wallpaperIngest # `wallpaper-ingest` by hand (the path unit runs it on drops)
    ];

    # nix → QML tunables. Not inside quickshell/bottom/: that dir is a
    # read-only store symlink (programs.quickshell.configs), and a live
    # `quickshell -p <source dir>` run would not see a file placed there.
    xdg.configFile."quickshell-bottom/config.json".text = builtins.toJSON {
      inherit
        defaultPins
        wallpaperDir
        chime
        quietHours
        dynamicDarkPhases
        ;
      schedule = {
        inherit
          day
          dusk
          night
          dayK
          duskK
          nightK
          rampMin
          ;
      };
    };

    # helper scripts the top bar's clicks / menus run (inherited from the waybar
    # config, which called them from ~/.local/bin); `launch` and `themesw` are
    # kept for the shell
    home.file = {
      ".local/bin/toggle_bluetooth" = {
        executable = true;
        source = ../../scripts/waybar/toggle_bluetooth;
      };
      ".local/bin/themesw" = {
        executable = true;
        source = ../../scripts/waybar/themesw;
      };
      ".local/bin/caffeine" = {
        executable = true;
        source = ../../scripts/waybar/caffeine;
      };
      ".local/bin/powersafe" = {
        executable = true;
        source = ../../scripts/waybar/powersafe;
      };
      ".local/bin/refreshrate" = {
        executable = true;
        source = ../../scripts/waybar/refreshrate;
      };
      ".local/bin/launch" = {
        executable = true;
        source = ../../scripts/waybar/launch;
      };
    };

    # state dirs the bar writes into (FileView's atomic writes need the parent)
    xdg.stateFile."quickshell-bottom/.keep".text = "";
    xdg.stateFile."wallpaper/.keep".text = "";
  };
}
