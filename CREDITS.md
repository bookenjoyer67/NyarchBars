# Credits

NyarchBars is licensed under the GNU General Public License v3.0 or later (see `LICENSE`).

It bundles the following tools from the same workspace:

- **PoM Anchor** 0.1.15 — original author PomAnchor.
- **Full Health Fade** 1.0.0 — original author FullHealthFade.
- **Mana Regen FCT** 1.2.0 — original author Argus.

## PathPack

The client-drawn Prayer of Mending overlay approach, the per-unit `AuraContainer` stacking pattern,
and the hover/secure-unit overlay idea in PoM Anchor were adapted from **PathPack** by PathPlays
(https://github.com/jcahnProgramming/PathPack), which is also GPL-3.0. No click-casting or spell
configuration from PathPack is included.

## EllesmereUI

PoM Anchor's frame discovery includes a read-only fast path for EllesmereUI's named raid/party
headers (`ERFGroupHeader1..8`, `ERFFlatHeader`, `ERFPartyHeader`, `ERFPartySelfButton`). Full Health
Fade layers onto EllesmereUI party/raid/pet frames and reuses EllesmereUI's Lightspark border asset.
Mana Regen FCT anchors beside EllesmereUI raid/party frames. NyarchBars registers one section through
EllesmereUI's public plugin API (`EllesmereUI.RegisterPlugin`).

EllesmereUI's public header names, plugin API documentation and frame/aura behaviour were consulted
as compatibility references; no EllesmereUI source code is copied, modified or hooked.
