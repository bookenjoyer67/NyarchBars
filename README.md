# NyarchBars

A single **EllesmereUI plugin addon** for priest players on **World of Warcraft: Forever**, bundling three tools in one addon folder:

| Module | What it does |
|---|---|
| **PoM Anchor** | Click-through Prayer of Mending badges on party/raid frames (own PoM in gold, other priests in teal), a gold holder outline with sparkles, the fallback PoM Board, and the personal **Priest PoM Mirror** with out-of-combat `@mouseover` support. |
| **Full Health Fade** | Dims EllesmereUI party, raid and pet frames at exactly 100% health and pulses a Lightspark border around the frame you are casting on. |
| **Mana Regen FCT** | Floating combat text for mana regeneration and mana gains beside the active EllesmereUI raid/party frames. |

Everything registers as **one** plugin section named **NyarchBars** in the EllesmereUI options panel, with a sidebar row for each module and its own tabs.

## Requirements

- **World of Warcraft: Forever** (Interface `16001`).
- **EllesmereUI** for the plugin settings section and Full Health Fade. PoM Anchor still works with other secure-unit-button frame addons when EUI is absent, and Mana Regen FCT falls back to its default screen anchor.
- Lua 5.1 and `zip` only if you want to run the test suite or build a release zip.

## Installation

### From a release zip

1. Download `NyarchBars-<version>.zip` from the GitHub Releases page.
2. Extract it into `World of Warcraft/_forever_/Interface/AddOns` so the `.toc` sits at `AddOns/NyarchBars/NyarchBars.toc`.
3. **Remove or disable the old standalone addons** (`PomAnchor`, `PomAnchorRaid`, `PomAnchorPriest`, `FullHealthFade`, `ManaRegenFCT`). Running both copies duplicates badges, overlays and FCT text.
4. Restart the game fully, then open the EllesmereUI options panel and look for the **NyarchBars** section.

### Local installer

```bash
bash install.sh          # copy into the default WoW Forever AddOns folder
bash install.sh --link   # symlink for development
```

`WOW_FOREVER_ADDONS=/path/to/_forever_/Interface/AddOns` overrides the target.

The installer:

- backs up and moves the old standalone folders out of `AddOns` into `../NyarchBars-legacy-backup-<timestamp>`;
- merges legacy account SavedVariables (`PomAnchor.lua`, `FullHealthFade.lua`, `ManaRegenFCT.lua`) into `WTF/Account/<account>/SavedVariables/NyarchBars.lua` when that file does not exist yet;
- copies the pack into `AddOns/NyarchBars` (or links it with `--link`).

**SavedVariables note:** WoW stores saved variables per addon folder, so the new pack keeps the legacy globals `PomAnchorDB`, `FullHealthFadeDB` and `ManaRegenFCTDB` inside `NyarchBars.lua`. If you install manually without the installer, your old settings will not load automatically and you will start with fresh defaults.

## EllesmereUI settings pages

Open `/nyarchbars`, or any of the individual commands below, and use the **NyarchBars** sidebar section:

- **PoM Anchor**
  - *Raid Badges* — enable module, own/other badges, pet tracking, gold outline/sparkle, board mode, badge/board scale.
  - *Priest* — enable Priest module, personal PoM Mirror, placeholder, Mirror scale. Dormant on non-priests.
  - *Layout & Diagnostics* — unlock layout, reset positions, rescan frames, print status.
- **Full Health Fade**
  - *General* — all full-health fade and cast-glow settings.
- **Mana Regen FCT**
  - *General* — enabled, custom text, prediction, token, icons, 5-second-rule glow, native FCT, debug logging.
  - *Display* — font size, outline, fade duration.
  - *Layout* — side, gap, vertical offset, rise distance, test message, anchor description, layout reset.

Each module also has a **Reset** action in the EUI footer.

## Slash commands

| Command | Action |
|---|---|
| `/nyarchbars` or `/nb` | Open the NyarchBars section. Also accepts `pom`, `fhf`, `mrfct`, `status`. |
| `/pom` | Open the PoM Anchor EUI page (or the legacy `/pom` window if EllesmereUI is unavailable). Subcommands unchanged: `unlock`, `lock`, `rescan`, `board`, `status`, `reset`, `hover`, `hoverdump`, `mem`, `othertest`, `debug`. |
| `/fhf` | Open the Full Health Fade EUI page. Also `on`, `off`, `<opacity>`, `preview`. |
| `/mrfct` | Open the Mana Regen FCT EUI page. All existing subcommands remain: `on/off`, `native`, `custom`, `predict`, `token`, `icons`, `5sr`, `size`, `outline`, `duration`, `side`, `gap`, `y`, `rise`, `pos`, `resetpos`, `test`, `debug`, `status`, `reset`, `help`. |

## Development

```bash
bash tests/run-all.sh   # syntax checks + PoM Anchor, Full Health Fade and pack tests
bash package.sh         # builds dist/NyarchBars-<version>.zip
```

The test suite uses Lua 5.1 mocks and covers:

- PoM Anchor: priest, non-priest and generic party scenarios, frame discovery, badges/outline/sparkle lifetimes, Mirror hover, Board fallback, options, slash commands and memory cleanup.
- Full Health Fade: EUI party/raid/pet frames, secret values, predicted health, cast glow, player-frame testing, options page and slash command.
- Pack: single EllesmereUI registration, isolated sub-namespaces, all EUI pages under normal and search-prebuild modes, settings setters and slash routing.

Source layout:

```text
NyarchBars/
  NyarchBars.toc
  EUI.lua                 single RegisterPlugin + pack slash command
  PomAnchor/              PoM Anchor core and modules + EUI pages
  FullHealthFade/         Full Health Fade core + EUI page + slash command
  ManaRegenFCT/           Mana Regen FCT core + EUI pages
  tests/                  Lua 5.1 mock tests
  .github/                CI/release workflows and release scripts
  .pkgmeta                packager ignore manifest
```

CI runs on pull requests and pushes to `main`: Lua 5.1 syntax checks, the full NyarchBars test suite, a no-upload BigWigs packager build and zip verification (TOC entries exist, every Lua file is listed in the TOC, the pack version and CurseForge project match, and no dev files ship). The verified zip is kept as a short-lived CI artifact. `.pkgmeta` lists what is kept out of the release zip.

### Releasing

Commit and push the code you want to ship, then release from a clean `main` with:

```bash
./release.sh 1.0.2
```

`release.sh` requires `git`, Lua 5.1 (`lua5.1`), and an authenticated `gh` CLI. It checks that `main` is clean and synced with `origin`, verifies the version and GitHub setup, and then:

1. Uses an existing `## x.y.z` section in `CHANGELOG.md`, or drafts one from commits since the previous release and opens it in your editor.
2. Updates the version metadata in `NyarchBars.toc` and `EUI.lua` (`pack.VERSION`), then runs `tests/run-all.sh` locally with that version before committing.
3. Commits the changelog and version metadata as `Release x.y.z`, then pushes `main`.
4. Waits for CI on that commit. If CI fails, no tag is pushed; fix the issue, push, and rerun the same command.
5. Creates and pushes the annotated `x.y.z` tag after CI passes.
6. Watches the **Release** workflow and prints the GitHub and CurseForge URLs when it finishes.

Preview without changing anything with `./release.sh 1.0.2 --dry-run`, or supply prewritten notes with `./release.sh 1.0.2 --notes-file notes.md`. The script only commits release metadata; uncommitted code is rejected and never included.

The Release workflow checks that the tag is annotated, reachable from `main`, and documented in `CHANGELOG.md`. It stamps the version into the build workspace (the tag remains the version source of truth), preflights the package without uploading, and requires `CF_API_TOKEN`. One packager run then builds the zip, uploads it to CurseForge and the GitHub Release, and uses that version's `CHANGELOG.md` section as the release notes. A missing or rejected CurseForge token fails the release; the packager does not create a GitHub-only release by accident.

`workflow_dispatch` can re-run the workflow against a tag. Use its `skip_curseforge` input only when CurseForge already accepted the file and the GitHub upload failed — otherwise a rerun uploads a duplicate CurseForge file.

One-time GitHub setup:

- Create an Actions environment named `release`. Restrict it to version tags, optionally require a reviewer, and add the CurseForge Author API token as its `CF_API_TOKEN` secret. Rotate the secret there when the token changes; never commit it.
- Protect `main` and require the CI `Test and package` check before merging.
- Restrict who can create or push version tags so only maintainers can start a release.

## Credits and licence

GPL-3.0-or-later. See `LICENSE` and `CREDITS.md`. PoM Anchor's aura-container approach is adapted from PathPack; EllesmereUI's public frame names and plugin API are used as compatibility references. No EllesmereUI source code is copied or modified.

## Links

- CurseForge: https://www.curseforge.com/wow/addons/nyarchbars
- GitHub: https://github.com/bookenjoyer67/NyarchBars
