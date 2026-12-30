# Changelog

## 1.0.8

- Reverted 1.0.6/1.0.7 lazy per-unit container creation, out-of-combat pruning and the backdrop-border rewrite. In-combat Prayer of Mending tracking requires the per-unit client AuraContainer frames to exist before combat starts (the client cannot create or retarget them in combat), so pruning non-holders broke PoM tracking in combat and the extra unit-aura refresh churn raised combat memory. Container creation is back to prebuilt per group unit as in 1.0.5.

## 1.0.7

- Out-of-combat pruning now retires every PoM container that is no longer held by a current holder, keeping only the live holders' containers: with one own-PoM holder in a 40-man raid there are exactly 3 live AuraContainers (that holder's own badge, gold outline and Mirror); an other-priest PoM holder adds 1 other-priest container (4 live total), and there are still 0 other-priest containers when no other priest is in the group. When the holder changes out of combat the old holder's containers are hidden, disabled, unparented and dropped, and the new holder's 3 containers are created.
- Combat safety is unchanged: a refresh while `InCombatLockdown()` is true neither creates nor retires containers; the pending refresh runs after `PLAYER_REGEN_ENABLED` and applies the prune then. Leaving the group still retires that unit's containers, and the Mirror uses the same holder-only pruning.
- Badge, outline and Mirror borders now use `BackdropTemplate` borders with the client's white `Interface\Buttons\WHITE8X8` edge texture (with the old edge-texture fallback kept if the client's AuraButton does not provide `BackdropTemplate`). A single badge slot drops from 8 to 4 created regions (background, icon, cooldown, count); a single outline slot drops from 8 border edge textures to two backdrop borders (1 extra glow frame, <=4 non-sparkle regions), keeping the same colours, alphas, accent recolouring, soft glow band, crisp border and sparkles.

## 1.0.6

- Lazy per-unit PoM container creation: Raid Badges only creates a unit's own badge, gold outline and other-priest badge containers after that unit has actually been observed holding the relevant Prayer of Mending out of combat (and no other-priest containers exist when no other priest is in the group). The Mirror likewise creates a display container only for the current own-PoM holder or a unit already observed as a holder this session, keeping earlier holders available for in-combat holder switches. Idle raid members no longer carry eager containers; containers still persist while a unit stays in the group and are retired when it leaves.
- Trade-off: frame/container creation still never happens in combat. A unit that has never been observed holding the PoM out of combat will start showing its badge (and Mirror display) only after combat ends, when the deferred refresh runs.

## 1.0.5

- last one


## 1.0.4

- optimization


## 1.0.3

- optimization


## 1.0.2

- testing pipeline<!-- release.sh: Edit these release notes, save, and close the editor. -->


## 1.0.1

- Added ActionHouse-style CI/CD: `ci.yml` runs Lua 5.1 syntax checks, the full NyarchBars test suite, version stamping for tag builds, a no-upload BigWigs packager build and zip verification.
- Added `release.yml` to publish annotated version tags to both CurseForge and GitHub Releases through BigWigs packager, with `workflow_dispatch` / `skip_curseforge` recovery.
- Added CurseForge project metadata to `NyarchBars.toc` (project `1896112`) and a `pack.VERSION` constant used by release stamping and package verification.
- Added `prepare-release.sh`, `stamp-version.sh`, `verify-package.sh`, `.pkgmeta` and the `release.sh` helper.
- Bumped the pack version to 1.0.1; 1.0.0 was the initial manual CurseForge upload.

## 1.0.0

- Initial **NyarchBars** release: one addon folder bundling PoM Anchor (0.1.15), Full Health Fade (1.0.0) and Mana Regen FCT (1.2.0).
- Registers a single EllesmereUI plugin section **NyarchBars** with modules for PoM Anchor, Full Health Fade and Mana Regen FCT.
- Added EllesmereUI settings pages for PoM Anchor (Raid Badges, Priest, Layout & Diagnostics) and Mana Regen FCT (General, Display, Layout), using EUI widgets and module reset handlers.
- Moved Full Health Fade from its own EUI plugin registration into the shared NyarchBars section; `/fhf` opens its module page.
- Added `/nyarchbars` (`/nb`) pack command; `/pom`, `/fhf` and `/mrfct` open their EUI pages when available while keeping all existing subcommands and standalone fallbacks.
- Isolated each tool's private namespace (`PomAnchor`, `FullHealthFade`, `ManaRegenFCT`) so all files can load under one TOC without collisions; kept the legacy saved-variable globals.
- Removed Mana Regen FCT's reads of EllesmereUI private `_ModuleNS` fields; anchor detection now uses public frame globals and the QoL power-FCT setting is read from the saved profile.
- Updated PoM Anchor memory diagnostics to report the `NyarchBars` addon.
- Added `install.sh` (legacy addon backup + SavedVariables migration), `package.sh`, GitHub Actions test/release workflow, and adapted/added Lua 5.1 test suites including pack-level EUI registration, page builders and slash routing checks.
