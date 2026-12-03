import QtQuick
import Quickshell
import Quickshell.Io
import "services"

// Bottom "scanline rail" for niri. One Bar per screen; `qs ipc -c bottom
// call bar <open|close|toggle|summon|strip|notifs|dnd|silent>` drives it (niri binds Mod+B
// to toggle and Mod+D to summon).
ShellRoot {
    id: shell

    function eachBar(f) {
        for (let i = 0; i < bars.instances.length; i++) f(bars.instances[i]);
    }

    Variants {
        id: bars
        model: Quickshell.screens
        Bar {}
    }
    // top bar (TopBar.qml, waybar's successor since Oct 2026) + its tooltip / menu popups
    Variants {
        id: tops
        model: Quickshell.screens
        TopBar {}
    }
    TopTip {}
    TopMenu {}
    // notification popups, top-right (the Notif service is the daemon)
    Variants {
        model: Quickshell.screens
        NotifPopups {}
    }
    // fingerprint prompt HUD above the bar (the TouchId service listens to the T2 bridge)
    Variants {
        model: Quickshell.screens
        TouchIdHud {}
    }
    // nixos-rebuild strip along the top edge (the Switch service reads the nixos-switch unit's log)
    Variants {
        model: Quickshell.screens
        SwitchHud {}
    }
    // volume / brightness / media-key OSD (the Osd service does the change)
    Variants {
        model: Quickshell.screens
        OsdHud {}
    }

    // the top bar's network / Bluetooth icons open the control panel on their screen's bar
    Connections {
        target: TopUi
        function onControlsRequested(name, screen) { shell.eachBar(b => { if (b.screen && screen && b.screen.name === screen.name) b.openCtl(name); }); }
    }

    IpcHandler {
        target: "bar"
        function open(): void { shell.eachBar(b => b.openAll()); }
        function close(): void { shell.eachBar(b => b.closeAll()); }
        function toggle(): void { shell.eachBar(b => b.toggle()); }
        function summon(): void { shell.eachBar(b => b.toggleSummon()); }
        function strip(): void { shell.eachBar(b => b.toggleStrip()); }
        // toggle the follow-wallpaper accent (Theme.follow); `accentinfo` prints the state (debugging)
        function accent(): void { Theme.toggleFollow(); }
        function accentinfo(): string {
            return (Theme.follow ? "on" : "off") + (Theme.accentOk ? "" : " (no palette)")
                + " ring=" + Theme.accent + " text=" + Theme.accentText + " hi=" + Theme.accentHi + " dim=" + Theme.accentDim
                + " 2=" + Theme.accent2 + " 2text=" + Theme.accent2Text + " 3=" + Theme.accent3;
        }
        // Dynamic wallpaper pairs: fake a phase (day|dusk|night), force a member (dark|light),
        // `toggle` = the ◑ chip, `auto` = back to the schedule
        function dynamic(what: string): void {
            switch (what) {
            case "auto":   Wallpapers.phaseOverride = ""; Wallpapers.darkOverride = ""; break;
            case "dark": case "light": Wallpapers.darkOverride = what; break;
            case "toggle": Wallpapers.toggleDark(); break;
            default:       Wallpapers.phaseOverride = what;
            }
        }
        // nixin island: fake "something to do" (due) / all clear (clear), `auto` = the real numbers
        function nixin(what: string): void { Nixin.attentionOverride = what === "auto" ? "" : what; }
        // the Extra and lanes islands: the same (due|clear|auto)
        function extra(what: string): void { Extra.attentionOverride = what === "auto" ? "" : what; }
        function lanes(what: string): void { Lanes.attentionOverride = what === "auto" ? "" : what; }
        function notifs(): void { shell.eachBar(b => b.toggleNotifs()); }
        function controls(): void { shell.eachBar(b => b.toggleCtl()); }   // the sys island's control panel
        // the same panel on one page: lighting | system | desk | internet | bluetooth
        function page(name: string): void { shell.eachBar(b => b.openCtl(name)); }
        // open (or fold, with "") a section of the internet page: wifi | tail | nets
        function net(section: string): void { shell.eachBar(b => b.netSection(section)); }
        // niri binds Mod+Shift+N to `dnd` (flips it against quiet hours until
        // their next turn); `silent` mutes the chime
        function dnd(): void { Notif.toggleDnd(); }
        function silent(): void { Notif.toggleSilent(); }
        // scripts: fire the newest open notification's first action / dismiss everything
        function act(): void { const e = Notif.live[0]; if (e && e.actions.length) Notif.invoke(e, e.actions[0].id); }
        function dismissall(): void { Notif.dismissAll(); }
        function apps(): void { shell.eachBar(b => b.appsOpen = !b.appsOpen); }
        function media(): void { shell.eachBar(b => b.toggleMedia()); }
        function sys(): void { shell.eachBar(b => b.sysOpen = !b.sysOpen); }
        // open the launcher with a query already typed (debugging / scripts)
        function search(q: string): void { shell.eachBar(b => b.search(q)); }
        // niri binds Mod+Alt+N / Mod+Alt+Shift+N to these: the bar's pins
        // (1-based, as the chips are numbered) without the launcher ever opening
        function pin(n: int): void { Pins.activate(n - 1); }
        function killpin(n: int): void { const p = Pins.pins[n - 1]; if (p) Niri.killApp(p.appId); }
        function state(): string {
            const b = bars.instances[0];
            return JSON.stringify({ apps: b.appsOpen, media: b.mediaOpen, sys: b.sysOpen, notifs: b.notifOpen, strip: b.stripOpen, locked: b.allLocked, summoned: b.summoned, pending: b.pendingCount,
                barsActive: Media.barsActive, playing: Media.player ? Media.player.isPlaying : null, levels: Media.levels.length,
                nixin: { open: b.nixOpen, attention: Nixin.attention, commits: Nixin.commits, files: Nixin.files, outdated: Nixin.outdated, switchDue: Nixin.switchDue },
                extra: { open: b.demOpen, attention: Extra.attention, today: Extra.today, marks: Extra.marks, warn: Extra.warn },
                lanes: { open: b.lanesOpen, attention: Lanes.attention, ready: Lanes.ready.length, commits: Lanes.commits },
                dnd: Notif.dnd, dndMode: Notif.dndMode, dndNote: Notif.dndNote, popups: Notif.popups.length });
        }
    }

    // top bar: `qs ipc -c bottom call top refresh` (power-cycle after a quiet-mode
    // flip), `top left|right` toggles a drawer, `top clock` the date form
    IpcHandler {
        target: "top"
        function refresh(): void { Power.refresh(); }
        function left(): void { for (const t of tops.instances) t.toggleLeft(); }
        function right(): void { for (const t of tops.instances) t.toggleRight(); }
        function clock(): void { for (const t of tops.instances) t.toggleClock(); }
        // edge-to-edge auto-hide on/off (TopBar.edgeHidden); returns the new state
        function autohide(): string { let on = false; for (const t of tops.instances) { t.autoHide = !t.autoHide; on = t.autoHide; } return on ? "on" : "off"; }
    }

    // `qs ipc -c bottom call night set 3000` / `night auto` / `night get`
    IpcHandler {
        target: "night"
        function set(k: int): void { Night.setManual(k); }
        function auto(): void { Night.auto(); }
        function get(): string { return Night.label + " " + Night.currentPhase + " " + Night.mode; }
    }

    // niri's XF86 binds: `qs ipc -c bottom call osd volume raise|lower|mute-toggle`,
    // `mic …`, `brightness raise|lower`, `kbd raise|lower`, `media toggle|next|prev|stop`
    IpcHandler {
        target: "osd"
        function volume(op: string): void { Osd.volume(op); }
        function mic(op: string): void { Osd.mic(op); }
        function brightness(op: string): void { Osd.screenBrightness(op); }
        function kbd(op: string): void { Osd.kbdBrightness(op); }
        function media(op: string): void { Osd.media(op); }
        function pop(kind: string): void { Osd.show(kind); }
    }

    // `qs ipc -c bottom call touchid set waiting|scanning|matched|retry|failed|idle` fakes a prompt
    IpcHandler {
        target: "touchid"
        function set(s: string): void { TouchId.set(s); }
        function get(): string { return TouchId.state; }
    }
}
