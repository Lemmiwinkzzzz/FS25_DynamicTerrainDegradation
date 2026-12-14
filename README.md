# Dynamic Terrain Degradation

**Lemmiwinkzzzz · Farming Simulator 25 · Test build 0.1.3.1**

[Download FS25_DynamicTerrainDegradation.zip](./FS25_DynamicTerrainDegradation.zip?raw=true) · [Host and guest test plan](TESTING.md)

Drive a tractor along the same grassy route and the vegetation gradually gives way to dirt. Leave the route unused to let it grow back. The same traffic also wears planted grass and damages eligible standing crops. These effects are active together from the first drive.

Dynamic Terrain Degradation is a standalone PC mod for single-player and player-hosted multiplayer. The host tracks wheel passes, saves the wear history and sends changes to joining players.

## Install

1. Back up your save. Terrain and foliage changes can remain on the map after you remove the mod.
2. Download **FS25_DynamicTerrainDegradation.zip** above. Leave it zipped and put the same file in each player's `Documents\My Games\FarmingSimulator2025\mods` folder. GitHub's **Code → Download ZIP** contains the source repository.
3. Select **Dynamic Terrain Degradation** for the save. For consistent results, enable only one mod that changes vegetation under tires.
4. Check for `[DTD] Dynamic Terrain Degradation 0.1.3.1 ready` in each player's `log.txt`. For a quick test, set **Wear Passes** to **1** and have a guest drive through wild grass while the host watches on foot.

## Upgrading from an earlier build

Back up your save. Remove `FS25_DynamicFarmTrails.zip` from each player's mods folder and install `FS25_DynamicTerrainDegradation.zip`. Select **Dynamic Terrain Degradation** when loading the save. FS25 may report the old mod as missing because the filename changed.

On the first load, the host imports existing wear, protected areas and settings. The next save writes `DynamicTerrainDegradation.xml` in the save's `modSettings` folder and leaves the previous file untouched. If both files exist, the new one takes priority. Builds with separate pass counts use the old off-field value for **Wear Passes**.

## Host options

| Setting | Default | Behavior |
| --- | --- | --- |
| Wear Passes | 4 | Choose 1–5 passes for wild grass, decorative foliage, planted grass and eligible crops. At 4, vegetation wears on pass 4 and dirt deepens on suitable ground at 10, 15 and 20 passes. |
| Trail Recovery Time | 3 months | Off, 1 day, or 1–3 in-game months. Recovery is spread across cells. Damaged standing crops have their own three-month schedule. |

Worn paths automatically enhance tire marks. Each player needs tire tracks enabled in the game's graphics settings to see them. For crop damage, enable FS25 crop destruction and use ordinary tires.

Wear applies automatically on supported terrain, including other farms. Grass fields keep their original field ground. Bare cultivated soil, generic empty ground, asphalt and concrete are excluded. Guests can see the host’s settings but cannot change them.

### Protected areas

On foot as the host, press **Ctrl + Shift + M**. Choose **Draw a new area**. Left-click the ground for each corner, drag a square to adjust it and press **Enter** to close the polygon. Enter a name or accept the default. Right-click undoes an edit. Hold the middle mouse button to rotate and move the pointer to an edge to pan. Use the standard top-down camera zoom controls.

Select an area to edit, rename, locate or delete it. Each save supports 64 zones of 128 vertices. Crossed boundaries and areas under 1 m² are rejected. **Save and close** applies the zones to the running session. Save the game to keep them. Protection stops new mod changes and pending restoration. Existing damage remains. Farming tools and ordinary FS25 tire tracks still work.

## Implementation and limits

- The host samples the actual tire nodes of player-controlled vehicles and attached equipment. It counts a root vehicle once per half-metre cell per six seconds. AI work is excluded. Distinct vehicles can each contribute a pass.
- The host checks the surface and field boundary before making a change. It records the plant layer, original state and changed pixel count for each recoverable patch. New crops, altered field ground or incompatible layer layouts can cancel restoration. Mixed pixels and uncertain edges are intentionally skipped.
- On joining, a guest receives settings, visible tread marks and still-valid vegetation changes in batches. Current terrain paint on join relies on FS25's map transfer. Live vegetation, paint, recovery and visibility changes are sent by the host. Clients cannot submit map edits.
- The host saves wear, recovery, settings and zones to `savegameN/modSettings/DynamicTerrainDegradation.xml`. An unknown save format pauses changes instead of overwriting it.
- The grid, wheel sampling and gradual recovery produce a distinct path shape. Maps need recognizable vegetation, terrain depth and a dirt layer for every effect. The two settings and editor support English, German, French, Russian and Ukrainian.
- This is a test build. Live FS25 loading, camera controls, map-specific foliage, network behavior under latency and performance on long saves still require field testing. See [the checklist](TESTING.md).

## Build and verify

From the repository root with Python 3.10+ and Lua 5.3+ installed, run

```sh
lua tests/simulation.lua
python3 tools/build.py
python3 tools/build.py --check
```

The simulation runs the same modules as the mod with mock game interfaces and separate host and guest state. The build check validates the descriptor, controls, translations, icon, file list and packaged bytes. Only the files needed by FS25 go into the ZIP.

## Preparing a release

Update the version in `modDesc.xml`, `scripts/Model.lua` and this README. Commit the verified ZIP with its source. Create a draft titled **Dynamic Terrain Degradation** with a matching tag such as `v0.1.3.1`. Under **Actions**, run **Attach Dynamic Terrain Degradation ZIP to a draft release** on `main`. It checks that the draft target contains the same ZIP and attaches it to an empty draft. Publishing remains a separate step.
