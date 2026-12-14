# Dynamic Terrain Degradation guide

[Overview](README.md) · [Multiplayer test plan](TESTING.md)

## Install

1. Back up your save. Terrain and foliage changes can remain on the map after you remove the mod.
2. Download [the development ZIP](./FS25_DynamicTerrainDegradation.zip?raw=true) for this guide or get the [latest release](https://github.com/Lemmiwinkzzzz/FS25_DynamicTerrainDegradation/releases/latest). Leave it zipped and put the same file in each player's `Documents\My Games\FarmingSimulator2025\mods` folder. GitHub's **Code → Download ZIP** contains the source repository.
3. Select **Dynamic Terrain Degradation** for the save. For consistent results, enable only one mod that changes vegetation under tires.
4. Check each player's `log.txt` for `[DTD] Dynamic Terrain Degradation 0.2.0.2 ready`. The host and guests must use the same ZIP.

## Updates and existing saves

Silo can use the [GitHub repository link](https://github.com/Lemmiwinkzzzz/FS25_DynamicTerrainDegradation) in the ZIP to check for releases. If you install updates manually, replace the ZIP on every PC.

Back up the save before upgrading. The host loads the existing pass counts, vegetation changes and dirt stages. The same wear rules apply across the map. The next save discards old settings and area exclusions. Version 0.2.0.2 uses the same save format as 0.2.0.1. Restore the backup if you return to an earlier format.

If you used `FS25_DynamicFarmTrails.zip`, remove that ZIP before you start. The host reads the previous history file only if the current file is absent.

## Automatic wear and recovery

One vehicle and its attachments count as one pass over a spot in six seconds. Other vehicles can add passes during that time. The following values apply to wild grass and decorative vegetation on suitable ground.

| Passes | Effect | Time to full recovery |
| --- | --- | --- |
| 1–3 | No visible damage | The count expires after 1 in-game month |
| 4–9 | Vegetation wears away | 1 in-game month |
| 10–14 | Light dirt | 2 in-game months |
| 15–19 | Moderate dirt | 3 in-game months |
| 20 or more | Established dirt path | 4 in-game months |

Each dirt stage increases the strength of the same dirt layer. A map needs a compatible layer for dirt to appear.

### Recovery on wild ground

Each full in-game month without traffic reverses one stage of wear. Tire marks weaken with each stage if the game displays tire tracks.

| Months since the last pass on an established path | Ground condition | Stored passes |
| --- | --- | --- |
| 1 | Moderate dirt | 15 |
| 2 | Light dirt | 10 |
| 3 | Bare ground | 4 |
| 4 | Original vegetation returns where conditions permit | 0 |

A new pass adds to the reduced count and restarts the monthly timer. For example, a path that fades to light dirt needs five more passes to reach moderate dirt. Saving and loading the game preserves the time left until the next stage.

### Field protection

- AI workers and their attachments can wear down wild ground cover. On fields, FS25 handles tire impressions. AI wheels do not add crop damage or change the recovery timer for crops and planted grass.
- If FS25 permits crop destruction, a player using ordinary tires can damage eligible crops or planted grass on the fourth pass. Care tires do not count toward this damage. Field ground retains its original type.
- Damaged standing crops can recover after three in-game months. Planted grass can recover after one. New field work or a change of crop can cancel restoration.
- The mod does not change harvesting, mowing or contract requirements. Normal implement work still changes crops.

## Implementation and limits

- The host samples tire positions on vehicles and attached equipment. Each sample covers half-metre cells. When control changes, the host starts a new path segment.
- The host checks the surface and field boundary before making a change. It records the plant layer, original state and changed pixel count for each recoverable patch. New crops, altered field ground or incompatible layer layouts can cancel restoration. Mixed pixels and uncertain edges are intentionally skipped.
- On joining, a guest receives visible tread marks and still-valid vegetation changes in batches. Current terrain paint on join relies on FS25's map transfer. Live vegetation, paint, recovery and visibility changes are sent by the host. Clients cannot submit map edits.
- The host saves wear and recovery to `savegameN/modSettings/DynamicTerrainDegradation.xml`. An unknown save format pauses changes instead of overwriting it.
- The grid, wheel sampling and gradual recovery produce a distinct path shape. Maps need recognizable vegetation, terrain depth and a dirt layer for every effect.
- Automated tests simulate a host and guests. Live sessions with multiple players, different maps and long-running saves still need field testing. See [the checklist](TESTING.md).

## Build and verify

From the repository root with Python 3.10+ and Lua 5.3+ installed, run

```sh
lua tests/simulation.lua
python3 tools/build.py
python3 tools/build.py --check
```

The simulation runs the same modules as the mod with mock game interfaces and separate host and guest state. The build check validates the descriptor, absence of custom controls, icon, file list and packaged bytes. Only the files needed by FS25 go into the ZIP.

## Preparing a release

Update the version in `modDesc.xml`, `scripts/Model.lua` and this guide. Commit the verified ZIP with its source. Create a draft titled **Dynamic Terrain Degradation** with a matching tag such as `v0.2.0.2`. Under **Actions**, run **Attach Dynamic Terrain Degradation ZIP to a draft release** on `main`. It checks that the draft target contains the same ZIP and attaches it to an empty draft. Publishing remains a separate step.
