# Three-body scene: performance notes

These are findings and ideas collected while building the lock screen, the satellite view and the living world
(November 2026). Nothing here has been acted on: the user is doing the optimization. Every number was measured
on nixos (Intel Iris Plus 655, 2560×1600, the 3D at 0.75 render scale) unless it says otherwise.

## What was measured

| What | Number | Notes |
|---|---|---|
| Orbit view as the lock draws it (scene, HUD, post) | 13.0 ms GPU per frame | 10.2 ms without the post pass |
| Lock picture redraw rate | **62 Hz**, while the simulation steps at 30 | about 78 % GPU busy while locked on mains |
| Satellite view (a), along the horizon | 15.5 ms per step | 10.1 ms with the post pass off |
| Satellite view (d), looking steeply down | 19.3 ms per step | 14.2 ms with post off; 14.9 ms at 0.6 render scale |
| Satellite: sky, suns and glow alone | about 4.75 ms | the world comes on top of this |
| World shader, whole planet, state (a) | 5.7–6.4 ms | the shared code alone is 3.61 ms (phase 0b) |
| World shader, looking down (d) | about 11 ms | |
| Terrain relief (screen-derivative bump) | 0.25 ms on its own | 0.6–1.0 ms in (a) and +1.8 ms in (d) once the four versions are in: register pressure |
| One noise fetch over the planet in (a) | 0.15–0.25 ms | more when unresolved, because it misses the texture cache |
| HUD logic, leaderboard | 12.2 s → 1.5 s for 2×1500 ticks with 3000 records | fixed: cached in `state.leaderboard` |

**Thermal.** Under sustained load the CPU package sits at 100 °C and the GPU clock (`gt_act_freq_mhz`) hops
between 300 and 850 MHz about three times a second. Timings taken then are not comparable with timings taken
cool. Interleaved A/B runs against an untouched copy hold up better.

## Ideas, biggest expected win first

### 1. Redraw at 30 Hz, not 60
The 3D only changes 30 times a second, so half the frames repeat the last one at full cost. Bisected with a
`frameSwapped` counter:

| Probe | Redraws per second |
|---|---|
| empty window | 0 |
| `Scene.qml` | 62 |
| Scene with the dust's `running: false` | 62 |
| Scene without the depth aids, dust stopped | 62 |
| Scene without the depth aids, dust particle system **removed** | 30.2 |
| Picture (HUD, post), dust removed | 62: the depth aids redraw too |
| Satellite view with the post pass on | 61, though the 3D renders only 30 times |
| Satellite view with the post pass off | 30.8, with even 33 ms gaps |
| A `FrameAnimation` stepping the scene | 62, with 62 View3D renders a second |

- **Dust** (`ParticleSystem3D` in Scene.qml): it keeps asking for frames even when stopped. Things to try:
  - `paused: true` with `time` driven by hand from the simulation tick (Qt's docs say to set `running` false
    when driving `time`)
  - instanced points moved in a vertex shader by a time uniform that is set once per tick
- **Depth aids** (grid, ribbon, tube, dots): something there animates per frame and was not narrowed down.
  Remove them one at a time with the counter running.
- **Post pass** (`layer.effect` ShaderEffect over the whole picture in Picture.qml): it costs one extra swap
  per step (+160 ms of GPU per second). Things to try:
  - a Qt Quick 3D `Effect` in `SceneEnvironment.effects` for the lens pass, with the HUD drawn outside it
  - otherwise, find why the layer updates a frame after the View3D
- **Stepping:** step the simulation, the camera and anything else from ONE 33 ms `Timer` handler. A
  `FrameAnimation`, or a second timer, forces extra renders.
- **Expected:** about half the GPU load in every view.

### 2. Bake the planet's static terrain once per seed
- The terrain (height octaves, the coast warp `bend`, land, basins) depends only on the seed, and it is most of
  world.frag's noise fetches. Only climate, light and the close-range octaves change over time.
- Render it once on `reset()` into a cubemap, e.g. 6 × 1024² RGBA16F: height, bend, basin, and one slope term.
  The shader then reads one texel instead of several octaves, and computes only the close-range octaves
  (`detail()`, `g.fine`) live.
- This should also relieve register pressure (§3).

### 3. Register pressure in world.frag
- Mesa's statistics (`INTEL_DEBUG=fs`) show the SIMD16 build "scheduled with mode none", meaning out of
  registers. The shader was 1099 instructions at phase 0, 1224 with the relief, and about 1399 with the new
  cities. Every addition costs more than its size.
- Ideas:
  - **Shader variants per regime.** FROZEN and BURNING never apply at once. A uniform `if` does not shrink
    register allocation (it is sized for the worst path), but separate CustomMaterial shader files per regime,
    swapped in LivingWorld.qml on a regime change, do.
  - **Fewer live values.** Read the WGeo fields instead of recomputing them; keep each version's function short
    and return early where it does not apply. One shared change that kept fewer values alive saved a fifth of
    the world's time.
  - **Relief as a scalar.** It is already only `g.lean` and `g.slope`; the bumped normal was dropped to save
    registers.

### 4. Render scale per view
- (d) at 0.6 instead of 0.75: 19.3 → 14.9 ms per step (−36 % pixels).
- A scale that follows the camera's pitch or altitude in the satellite view would spend pixels only where they
  show.

### 5. Texture filtering staircase
- The GPU's bilinear weights are 8-bit, so a noise cell magnified past about 200 px turns into stairs. The relief
  showed it as diagonal stripes.
- Current workaround: an exact read (`n3p`, two gathers) for the coast warp, and octaves enter the relief only
  while a cell spans 2–150 px.
- Cheaper in general: never magnify a noise texture that far; add an octave instead.

### 6. Sky and suns
- The creator's sky is a 4096-wide panorama. That is about 11 texels per degree where the screen needs about
  24, so its stars are blobs.
- The 8K copy is 128 MB as RGBA8 (about 170 MB with mips). If you use it, compress it: KTX2 with BC1 is about
  16 MB.
- Procedural stars cost per sky pixel. A band read at a blurrier mip is nearly free.
- In the satellite view, sky, suns and glow are 4.75 ms before the world. Look at the overdraw of the suns'
  glow and halo quads (star.frag), which are large on screen.

### 7. Simulation and HUD (CPU)
- **At 16× the look-ahead is starved.** Cap the budget against the nominal interval, stop retrying a starved
  look-ahead, or lower RATE_MAX to 8 or 4 (sim.js).
- **First-use hitches:** shaders compile when first shown. Warm them up, or look into Qt's pipeline cache.
- **Reuse:** `getTrails(true)` hands out shared records, which saves copying but means callers must not keep
  them.

### 8. Thermal and power
- Battery already skips the scene: the panel alone, on black.
- On mains, a lower fps cap while locked (24 or 30) would cut heat on this machine, which already runs at its
  thermal limit under load.

## Added after the merge (same day): mark = lossless (allowed as is) / lossy (the user's call)

- **The merged world shader is SIMD8 only.** Base 1224 instructions with SIMD16; each version alone went to 1400-1630, and the merged
  shader is around 2000. Clean runs tracked cost at roughly 0.005 ms per instruction. Lossless: shader variants per regime (FROZEN
  and BURNING never apply together; keep the full shader for overlaps) may win SIMD16 back. Lossy: FROZEN's own order to drop
  things is thaw and ponds, then the night sheen, then the leads (a lean FROZEN alone kept SIMD16).
- **Satellite view**, GPU per step at 2560x1600, 0.75 scale: (a) 15.5 ms with the post pass, 10.1 without; (d) 19.3 / 14.2;
  (d) at 0.6 scale 14.9. The post pass makes a second swap per step (61 Hz), with no extra 3D render (lossless to remove if the
  frame is identical). Unmeasured since: the HUD halo layer (SatelliteShade.qml), the photographed suns (satsun.frag).
- **Cosmos sky:** about 1.1-1.9 ms in the orbit view (phase-1 versions, rough) against about 1.7 ms for the old shell plus its
  tint pass; 122,400 stars generated on the GPU from their index (no JS stall).
- **Round-2 look work added:** HABITABLE's four close-range cloud octaves plus shadows, CIVILIZATION's two hashed point-light
  lattices, BURNING's one extra fetch for steam shading. None measured (the user tunes performance).
- **Lossless, done:** unused uniforms removed (`burnt`, `lava`, `lMain` off the material); output identical.

## How to measure (recipes)
- **Run it hidden.** Use a headless sway (`WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 sway -c <conf>`) and
  run quickshell in it, never on the real session. The full setup is in Claude's memory note
  "hidden-compositor-lock-testing".
- **Redraw rate.** Count `frameSwapped` on the window in QML over about 5 s:
  `Connections { target: win; function onFrameSwapped() { n++ } }`.
- **GPU time.** Run with `INTEL_MEASURE=rt,file=gpu.csv quickshell -p …`. Each CSV row is one run of draws into
  one render target, with the GPU's own timestamps. Add up `time_us` over a window of a few seconds and divide
  by the frames.
- **Shader statistics.** Run with `INTEL_DEBUG=fs MESA_SHADER_CACHE_DISABLE=true quickshell -p …`, then find the
  largest fragment shader's "SIMD16 shader: N instructions … cycles … spills … fills" line. A missing SIMD16, or
  any spills, is what makes it slow.
- **GPU clock and heat.** Check `/sys/class/drm/card*/gt_act_freq_mhz` and `sensors`. Measure cool, or
  interleave A/B runs against an unchanged copy. Pinning the clock (gt_min = gt_max) needs root.
