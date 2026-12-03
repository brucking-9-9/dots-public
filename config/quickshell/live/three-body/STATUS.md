# Three-body scene: status and hand-over (2026-11-19, updated 2026-11-23)

Where the work on the lock-screen scene stands, what each agent was doing when it stopped, and how to pick it
up again. The lasting rules are in Claude's memory for this project (`three-body-*.md`); this file is the
snapshot.

S = `/tmp/claude-1000/-home-user-nixos/54d4a784-5da7-400f-a4de-f199aef6c513/scratchpad` (the session's
scratch folder: temporary, see "What is only in the scratch folder").

## On main (applied by switching)
| PR | What |
|---|---|
| #18–#19 | the scene as the lock; lock-in lines, tube switch-on, the dive on unlock |
| #20 | the living planet (four climates, city lights), the satellite view, the new sky (Cosmos) |
| #21 | the lock-in covers the loading; a fuller sky; gentler dimming; relief lit per sun |
| #22 | the satellite view on the lock (click the planet / Tab, Escape); the standby locker; the lid-close fix |
| #23 | the critique's look fixes; sun tracking as a hard solar lock; click a sun to track it |

The user's own commits since (caps tag, MAC privacy, Tailscale, wallpapers) are on main too.

## Ready for a PR, held by the user: `three-body-sat-next` (a7d1dc2 + this file)
- **Escape in two steps** in the satellite view: the panel, then the sun lock, then leaving the view.
- **Distance rows** (γ β α) are click targets: a click tracks that row's sun, a second click lets go.
- **Free look:** drag to look in every direction, straight up to straight down.
- **A Rayleigh-scattering air** as the satellite view's limb (the user picked B; A and C are behind
  `SatelliteView.limb`).
- **Checked:**
  - world.js 30/30 and satellite 56/56
  - the full lock suite on the controls branch
  - the build of the nixos toplevel
  - one independent end review: nothing critical, high or medium; its one low finding is fixed (a7d1dc2)
- **`t04-mains` (the mains unlock test):** on 2026-11-19 it failed four times on this tree while other agents
  loaded the machine (the first Return after typing was not submitted). On 2026-11-23, on a quiet machine, it
  passed on every step of the branch: main, +controls, +free look, +air (twice), and the final code (twice).
  So it is the test's key tool losing a Return when frames are slow, as on the earlier branch; no change in
  this branch touches Return. A check with a real keyboard after switching is still worth doing.
- **Not merged:** the user said to hold the merge (2026-11-19).
- **Then:** `~/.claude/reports/nixin/pr-link.sh nixos-config three-body-sat-next "<title>" <body file>`.

## Time strip on the lock (branch `three-body-time`, not committed; 2026-11-23)
Pause, slower, the speed (a click: normal), faster, bottom centre in the orbit view and the satellite view
(`TimeStrip.qml`; the surface view's look and names). Pointer only; one rate for every screen; a new lock starts at
1x and running. Tests: `$S/locktest/t80-time.sh`, `t81-time-two.sh`, `t82-time-previews.sh`; plan and notes in
`$S/coord/time/`. Waits for one independent review, then a PR.

## Quiet HUD, hidden buttons, held free look (branch `three-body-hud-quiet`, not committed; 2026-11-23)
On the lock's orbit and satellite views (and the previews with the strip). The design is `$S/coord/hudq/CONTRACT.md`.
- After 20 s without input the HUD fades to the time and the years (HudMode.qml; TB_HUD_IDLE overrides it).
- A HUD lock button and a hide button sit right of the time strip.
- All the buttons stay hidden until called: the pointer in the bottom band, a click on the clock or the years, or a
  right click (two-finger tap).
- In the satellite view a drag frees the look with a FREE chip whose ring drains (FreeChip.qml). A click on the chip
  holds the look free.
- Tests: `$S/locktest/t84-hud-quiet.sh`, `t85-hud-two.sh`, `t86-hud-free.sh`. Plan and notes are in `$S/coord/hudq/`.
- Waits for one independent review, then a PR (after the time strip's).

## Surface view (branch `three-body-surface`, d2572d6; preview only, not on the lock)
You stand on a premade place: a rocky knoll, the civilization on a plain to the north, an ocean to the east,
mountains west and south. The camera is a full hard lock on a sun. The contract is `$S/surface/CONTRACT.md`,
the coordinator's decisions `$S/surface/DECISIONS.md`, the briefs `$S/surface/briefs/`.

| Package | Agent id | State when stopped |
|---|---|---|
| foundation / integrator | a5763c1fd802b2090 | terrain + light integrated and committed (d2572d6). Next: integrate sky and marks, then wave 2 |
| terrain | a3d24b0ddc9223fad | DONE, integrated. 2.0 MB of meshes; asked whether to go to 4 MB (default: stay) |
| light | abec3907de37d4a94 | DONE, integrated. Three casting suns run at about 20 fps on mbp13, one at about 31 (`CAST` in `surface-light.js`): the user's call |
| sky | a90b78a8d284603da | DONE, NOT integrated: `$S/surface/pkg/sky/scene` (8 files). It changed the air's numbers (redder low sun, shorter twilight); light should re-check exposure after integration |
| marks | af3f25b3d1ac93bd0 | all code written and linted; end chunks part-way (tests passed on mbp13; the rig sheet seen and two faults fixed). Left: the second rig run, `VIEWS=all`, the live run, the report. Notes: `$S/surface/pkg/marks/notes.md` |
| ground | a661ad85517ca7321 | only just started (package copy made, no plan yet) |
| ocean | a118b68c4c5331bd2 | only just started (package copy made, no plan yet) |
| civilization | a1071fc13322546b3 | only just started (package copy made, no plan yet) |

**Still to do:**
1. integrate sky and marks
2. wave 2 (ground, ocean, civilization)
3. a review page for the user
4. wire into the lock under the satellite view (click the ground / Tab; Escape climbs one level), with a
   "> LANDING" cover for the loading
5. one end review, then the PR

**Questions waiting for the user** (defaults in brackets):
- **Spin:** fast, slow or none [undecided: show clips].
- **Where the locked sun sits** [a quarter of the half height above centre].
- **Whether the lock jumps to a brighter sun** [no].
- **Sky:**
  - stars visible by day [yes]
  - twilight as an adapting eye [yes]
  - a dim blue sky under far suns [yes]
  - spikes on far suns [as built]
- **Light:** the night's darkness [as is]; the shadow map sizes [as is].

## Agents
The agents of 2026-11-19 and before are gone (the session restarted); their ids no longer resume. On
2026-11-23 fresh agents were started from `$S/surface/RESUME.md`, the briefs and each package's `notes.md`:
marks (finish the end chunks), ground, ocean, civilization (from a plan), and an integrator (sky into the
surface branch). Any later restart does the same: brief a new agent from those files.

## Queued, not started
- **Crash effect** when bodies collide, then a simulation restart (the user's request; ask the design
  questions first).
- **The login greeter** version (needs `configuration.nix`: ask first).
- **An improved HUD when a planet is selected** (the user, 2026-11-23; ask what it should show first).
- **A low-power mode** (the user, 2026-11-23; ask what it may drop: frame rate, effects, the scene on battery).
- **Surface view, to revisit later** (the user, 2026-11-23): the woods on the lowland and the farmland plots
  stay as built for now; update them later.
- **Surface view: close-up foliage** (the user, 2026-11-23: "I also have suggestions for some close up foliage,
  add that to the todo"). Ask the user for their suggestions before designing it.
- **Surface view: full solid ice** (the user, 2026-11-23): a sea frozen solid (beyond the pack ice and the cracked
  sheet of the deep cold). Ask what it should look like before building.
- **Light graph:** built (branch three-body-light-graph, PR pending): a stacked LIGHT graph under the distance rows,
  last 3 minutes, and a `DIST · LIGHT` toggle.
- **Several HUD modes** (the user, 2026-11-23: "multiple HUD modes, e.g. a sun one, a planet one, a life one"). Ask
  what each mode shows before designing.
- **Antialiasing for the surface view** (the user, 2026-11-24: "yes, save for later and do a cost comparison"):
  MSAA does not fix the stepped ridge outlines (they come from the shaders, not polygon edges); SSAA Medium is the
  only option that works, at about -25 % frame rate on mbp13. Measure it on the laptop before deciding.
- **Surface view: grandness for the range** (the user, 2026-11-25: "add grandness for the range to the scale").
  Ask whether it means a height setting to adjust, or making the range read grander next to the town and the sundial.
- **t84 lock test:** it fails when the planet sits in the bottom band where the buttons appear (also on main); make
  the test allow for that.
- **Satellite air extras:** the same air on the orbit view's planet; air that follows the world's state.
- **Not checked on the real screen:** pinch, cursor hiding, scroll feel, suspend/resume.

## How the user wants the work run
- **Plan first, top-down** (goal → parts → components → concrete steps), in text; build; **test once at the
  end**, in chunks.
- **Look-only changes:** a render and one lock smoke test. **Lock-critical changes** (keys, clicks, auth, the
  launcher): the full lock suite once, and one independent review at the end.
- **Performance** is the user's to tune; only proven lossless speed-ups go in. Ideas are in `OPTIMIZATION.md`.
- **Realistic space art;** the picture never contradicts the HUD for more than about a second; loading hides
  behind the lock-in animation.
- **Heavy renders and tests** run on mbp13 through `$S/remote/r13.sh`. On the laptop: one heavy job at a
  time, under `nice -n 19`.
- **Pushes and fetches:** when GitHub SSH hangs, `GIT_SSH_COMMAND="ssh -o ConnectTimeout=8 -J mbp13"`.
- **Never test on the real session;** the test PAM service only (the hidden-compositor lock-testing memory).

## What is only in the scratch folder
`$S` is under `/tmp` and will not survive a cleanup. Committed branches are safe (all pushed). NOT in git:
- the surface packages' working copies and notes (`$S/surface/pkg/*`), the contract, briefs and tools
- the test rigs (`$S/locktest`, `$S/world/h`, `$S/sat`, `$S/remote`)
- the coordinator's log (`$S/coord/agents.md`)

A copy of those, without rendered pictures, is in `~/.claude/reports/three-body-scratch-2026-11-19.tar.zst`.
