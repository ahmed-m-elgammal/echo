# Echo Worlds

A consequence-simulation game. This repository currently holds the **pipeline
proof**: a Godot 4.7.2 project that builds, runs, exports to the web and deploys
itself, plus the seam where the simulation will live.

It is deliberately not a game yet. No gameplay systems are written here.

## What is in the repo

```
project.godot            Godot 4.7.2 project, GL Compatibility renderer (needed for WebGL2)
scenes/main.tscn         one screen: renders, takes a tap or a click, shows text
scripts/main.gd          presentation only; forwards taps into the world state
sim/world_state.gd       pure simulation state: no Node, no scene, no rendering
tests/run_tests.gd       headless test runner for the simulation
export_presets.cfg       the "Web" export preset (threads off - see below)
.github/workflows/deploy.yml   export + deploy to GitHub Pages on every push to main
```

`sim/` is the important part for the team. It has no dependency on a scene, so
the world can be built, stepped and tested with no window open, which is what
section 22 of the design document asks for. `scripts/main.gd` only reads a world
state and draws it.

## Run it locally

Install Godot 4.7.2 (standard build, not .NET) and its export templates, then:

```bash
godot --path .            # run the game
godot -e --path .         # open the editor
```

Tap or click anywhere: the tap count, the world tick and the checksum change,
and the background colour follows the tick.

## Test the simulation headless

```bash
godot --headless --path . --script res://tests/run_tests.gd
```

After adding a file that declares a `class_name`, run the import once before the
tests, or every script that uses the class fails to compile with
`Parse Error: Identifier "<Class>" not declared in the current scope`. Godot's
global class cache only learns the name when it scans the project:

```bash
godot --headless --path . --import
```

Prints one line per check and exits 0 on pass, 1 on failure. It covers
determinism for a fixed seed, the save round trip, and the save-version guard.
This runs in CI before the export, so a broken simulation blocks the deploy.

## The gates CI enforces

Every push runs these, in this order, and any one of them fails the build:

- `python3 tests/schema_contract_check.py` and `python3 data/validate_data.py`,
  `python3 data/validate_network.py`: the data and the interface contract.
- `./tools/check_code_rules.sh`: the module and style rules from `AGENTS.md`.
- `godot --headless --path . --script res://tests/run_tests.gd`: the suite. It
  prints the count of checks passed, the count skipped, and every skip by name
  with what it is waiting for, so a green run never hides work that is not built.
  A skip whose reason does not say what it waits for counts as a failure.
- `godot --headless --path . --script res://tests/perf/run_bench.gd`: the
  performance budget. It measures encode cost, retrieval cost, a belief update, a
  decay pass, the heaviest single second of a simulated day and the authored
  timeline, compares each against `tests/perf/budgets.json`, and fails when one is
  exceeded. Each metric also has a work guard: a measurement that did no work is a
  failure, because a check that cannot fail is not a check. The budgets are data,
  so tightening one is an edit to that file, not to code. Two of the numbers are
  worth reading before they turn red. The day is gated as a cost per thousand ticks,
  not as a cost per day, because the ceiling was first calibrated on an 18,000-tick
  day and a day that grows would silently tighten it; the absolute cost of the whole
  day is printed beside it and deliberately not gated, since it moves with the content
  by design. The heaviest second is kept beside that because a mean divides a hitch
  away: a decay pass costs milliseconds and lands in one second, so an averaged
  per-tick number cannot see it. It also watches the ceilings themselves: a metric
  that comes in at more than six times its ceiling is printed as a NOTE naming the
  ceiling, because a ceiling that far from the code cannot catch a regression and a
  green run says nothing about it. A run that stops short of the declared day also prints
  how many seconds it never simulated, so the gap is visible on every run instead of
  passing quietly.

## Export and deploy

CI (`.github/workflows/deploy.yml`, workflow name **Deploy web build to GitHub
Pages**) runs on every push to `main` and on demand. It installs Godot 4.7.2 and
the export templates, imports the project, runs the headless tests, exports the
web build, and deploys `build/web` to Pages.

Reproduce the deploy locally with one command:

```bash
godot --headless --path . --export-release "Web" build/web/index.html
```

That writes the exact bundle CI uploads to `build/web/`. Serve it to check it
(web builds must be served over HTTP, not opened as a file):

```bash
python3 -m http.server 8099 --directory build/web
```

To re-run the deploy in CI without a new commit:

```bash
gh workflow run "Deploy web build to GitHub Pages"
```

### One-time repository setting

Pages must be switched on once for this repo: **Settings > Pages > Build and
deployment > Source = "GitHub Actions"**. Without it the `deploy` job fails with
`Get Pages site failed`.

## Web export limits, and what this project does about them

- **Threads.** The threaded web build needs `SharedArrayBuffer`, which needs the
  `Cross-Origin-Opener-Policy` and `Cross-Origin-Embedder-Policy` headers. GitHub
  Pages cannot send custom headers, so this project exports with
  `variant/thread_support=false` in `export_presets.cfg`. The result is a
  single-threaded build that runs on Pages with no header tricks. The console
  says `Build configuration: ... single-threaded`. If you ever turn threads on,
  you must host on something that can send COOP/COEP headers.
- **Renderer.** GL Compatibility only; Forward+ needs a graphics API the browser
  does not have.
- **Audio.** Browsers block audio until a user gesture. Anything that plays sound
  must start after the first tap.
- **Payload.** The release wasm is about 39 MB uncompressed. Expect a slow first
  load on mobile data; it is cached afterwards.
- **Save data.** `user://` in a web build lives in the browser's IndexedDB, per
  browser and per origin. Clearing site data wipes the save.

## Game-dev skills

`npx skills add gamedev-skills/awesome-gamedev-agent-skills` installs 80 agent
skills (79 skills plus a router) from
[awesome-gamedev-agent-skills](https://github.com/gamedev-skills/awesome-gamedev-agent-skills).
They are vendored here in `.agents/skills/` (Apache-2.0, licence and notice
alongside) so every agent working on this repo gets the same set. The installer
also writes a second copy to `.claude/skills/`, which is git-ignored; re-run the
command to refresh both.

The ones that matter for this project: `godot-export` (templates, presets, the
web COOP/COEP rule), `godot-gdscript-headless-testing` (the SceneTree runner and
its real exit code), `godot-resources` and `godot-signals-groups` (data-driven
content and the event bus the simulation will need), `save-systems`,
`performance-optimization`, and `game-docs`.
