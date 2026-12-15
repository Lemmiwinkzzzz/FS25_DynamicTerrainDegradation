# Dynamic Terrain Degradation guide

[Overview](README.md) · [Multiplayer test plan](TESTING.md)

## Install

1. Back up your save. Terrain and foliage changes can remain on the map after you remove the mod.
2. Download [the development ZIP](./FS25_DynamicTerrainDegradation.zip?raw=true) for this guide or get the [latest release](https://github.com/Lemmiwinkzzzz/FS25_DynamicTerrainDegradation/releases/latest). Leave it zipped and put the same file in each player's `Documents\My Games\FarmingSimulator2025\mods` folder. GitHub's **Code → Download ZIP** contains the source repository.
3. Select **Dynamic Terrain Degradation** for the save. For consistent results, enable only one mod that changes vegetation under tires.
4. Check each player's `log.txt` for `[DTD] Dynamic Terrain Degradation 0.2.0.13 ready`. The host and guests must use the same ZIP.

## Updates and existing saves

Silo can use the [GitHub repository link](https://github.com/Lemmiwinkzzzz/FS25_DynamicTerrainDegradation) in the ZIP to check for releases. If you install updates manually, replace the ZIP on every PC.

Back up the save before upgrading. The host loads the existing pass counts, vegetation changes and dirt stages. Earlier versions did not save ground softness. Existing paths keep the previous grass wear rate until they recover fully or you repaint them. New paths use the original softness of each surface. Version 0.2.0.13 keeps the texture records introduced in 0.2.0.3. Restore the backup if you return to an older save format.

Versions before 0.2.0.3 did not record the original texture. For paths from those versions, the mod lets vegetation recover and leaves the old texture in place. Use a backup from before the damage if you need the exact original surface.

If you used `FS25_DynamicFarmTrails.zip`, remove that ZIP before you start. The host reads the previous history file only if the current file is absent.

## Automatic wear and recovery

One vehicle and its attachments count as one pass over a spot in six seconds. Other vehicles can add passes during that time. Outside fields, the same rules apply to map textures and player textures. Bare soil can wear even after you remove all the plants.

**Pass four clears eligible ground cover at every softness.** This includes wild grass, meadow and plants that the map registers as decorative or paintable foliage. Check the layer names in the log after `[DTD] Registered ground cover`. The mod uses the plant position under the tire. Branches can extend into the track. Trees and static objects stay in place. Field rules are separate.

The host records the original softness of each half-metre square on the first pass. Painting dirt as the path develops does not change its wear rate. Grass at 0.60 keeps the previous behavior.

| Original softness | Wear and depth factor | Light dirt | Moderate dirt | Established path | Opacity factor |
| --- | --- | --- | --- | --- | --- |
| 0.00 | 0.50 | 20 | 30 | 40 | 0.95 |
| 0.20 | 2/3 | 15 | 23 | 30 | 29/30 |
| 0.40 | 5/6 | 12 | 18 | 24 | 59/60 |
| 0.60 | 1.00 | 10 | 15 | 20 | 1.00 |
| 0.80 | 1.25 | 8 | 12 | 16 | 1.025 |
| 1.00 | 1.50 | 7 | 10 | 14 | 1.05 |

The dirt columns show the first pass at each stage. The mod interpolates the factors between rows and rounds each required pass count up. It uses the map material to distinguish firm natural ground from pavement. At zero softness, only dirt, grass, sand and leaves qualify for soil wear. On pavement, plants can clear but the mod does not paint dirt or change tire marks.

### Grass example at 0.60 softness

| Passes | Effect | Time to full recovery |
| --- | --- | --- |
| 1–3 | Tire impressions only, if FS25 draws them | 1 in-game month |
| 4–9 | Vegetation wears away where present | 1 in-game month |
| 10–14 | Light dirt | 2 in-game months |
| 15–19 | Moderate dirt | 3 in-game months |
| 20 or more | Established dirt path | 4 in-game months |

On the first pass, the host records the terrain layers at four points in each half-metre square. Each stage uses that original mix, including any existing dirt. If the mod cannot read the ground texture, it skips dirt painting.

### Tire marks

From the first pass on eligible ground outside fields, new tire marks use **80% terrain color and 20% soil color**. The mod multiplies the FS25 opacity by the factor above and limits it to 100%. A mark that FS25 suppresses stays invisible.

The mod uses the soil mixture for the first dirt stage before paint appears. When dirt first appears, it uses the mixture for the current paint stage. The tint comes from the color attributes of those layers in the map file. The visible texture can differ from its assigned color.

- With local soil, the usual mix is 80% terrain, 15% local soil and 5% map dirt.
- If local soil is absent or its color is unavailable, map dirt supplies the full 20% tint.
- If the map dirt color is also unavailable, the standard FS25 wheel color supplies the 20% tint.

These percentages control the color of new impressions. Existing marks may still be visible. Check changes to old marks in the game.

Repeated traffic reduces the visual depth of new impressions. The table shows the baseline for grass. The mod multiplies each depth by the wear factor. It places the last three depth values at the actual dirt stages for that square and interpolates between stages. The values have no physical units. They do not change vehicle handling or soil height.

| Pass | Visual depth |
| --- | --- |
| 1 | 0.045 |
| 2 | 0.043 |
| 3 | 0.040 |
| 4 | 0.035 |
| 10 | 0.028 |
| 15 | 0.020 |
| 20 and later | 0.012 |

Each PC reads the map palette once for impressions drawn before the first host update. The host records wear and sends the pass count (up to 40), original softness and selected color to each guest. A square with different soil mixtures can have up to four colors. The host recalculates these colors from the original texture records after loading a save.

### Landscaping

When the host detects a new terrain texture, it discards the previous pass count, tread depth and recovery history in that square. The next pass starts at one. Later wear recovers to the new texture. Bare ground stays bare unless plants are added.

The host compares layer weights during traffic, in small background checks and before saving. A brush stroke that leaves the same layer mix within rounding tolerance cannot be distinguished from an unchanged surface. Earlier builds did not record the texture before the first dirt application, so edits made before upgrading may be undetectable.

### How the mod selects soil

The host looks up the map's dirt layer. For a combined layer, it uses the first suitable component as a consistent base. If the map has no explicit mapping, the mod can also use a layer named exactly `dirt`. If no suitable base is available, vegetation wear continues without new terrain paint.

Where eligible soil is present, 75% of the added wear comes from the original soil directly under the tire. The map's dirt layer supplies the remaining 25%. Each eligible layer must account for at least 5% of the original surface. Multiple soils contribute in proportion to their original weights. With no eligible soil, all added wear uses the map's dirt. The mod does not sample neighboring paths or install textures.

Look for `[DTD] Map dirt` in the host log. After the first confirmed change, `[DTD] Verified dirt stage` shows the measured weights. A verification warning gives the reason for a retry.

### Recovery on wild ground

Each full in-game month without traffic reverses one stage of wear. When the original ground texture returns, the mod asks FS25 to remove tire marks from the recovered area. No vehicle movement is necessary.

| Months since the last pass on an established path | Ground condition | Stored passes at 0.60 |
| --- | --- | --- |
| 1 | Moderate dirt | 15 |
| 2 | Light dirt | 10 |
| 3 | Original ground texture returns and tire marks clear | 4 |
| 4 | Original vegetation returns where conditions permit | 0 |

Light dirt reaches the original texture after one idle month. Moderate dirt takes two. If traffic stops before light dirt appears, the mod clears the marks after one idle month. FS25 removes marks by area. Other tire marks inside the same half-metre square can also disappear.

The host checks the texture after painting and again before vegetation returns. Small differences can result from rounding. If the game cannot confirm the change, the mod retains the record for another attempt. If the ground differs from the last recorded blend, the mod leaves the new surface alone.

A new pass adds to the reduced count and restarts the monthly timer. For example, on grass at 0.60, a path that fades to light dirt needs five more passes to reach moderate dirt. Saving and loading the game preserves the time left until the next stage.

### Field protection

- AI workers and their attachments can wear down wild ground cover. On fields, FS25 handles tire impressions. AI wheels do not add crop damage or change the recovery timer for crops and planted grass.
- If FS25 permits crop destruction, a player using ordinary tires can damage eligible crops or planted grass on the fourth pass. Care tires do not count toward this damage. Field ground retains its original type.
- Damaged standing crops can recover after three in-game months. Planted grass can recover after one. New field work or a change of crop can cancel restoration.
- The mod does not change harvesting, mowing or contract requirements. Normal implement work still changes crops.

## Implementation and limits

- The host samples tire positions on vehicles and attached equipment. Each sample covers half-metre cells. When control changes, the host starts a new path segment.
- The host checks the surface and field boundary before making a change. It records the plant layer, original state and changed pixel count for each recoverable patch. New crops, altered field ground or incompatible layer layouts can cancel restoration. Mixed pixels and uncertain edges are intentionally skipped.
- On joining, a guest receives tread counts, current ground blends and still-valid vegetation changes in batches. The host sends live changes to vegetation, paint, recovery and tread counts. Clients cannot submit map edits.
- The host saves wear and recovery to `savegameN/modSettings/DynamicTerrainDegradation.xml`. An unknown save format or a different terrain layer list pauses edits to protect the save.
- The grid, wheel sampling and gradual recovery produce a distinct path shape. Maps need registered vegetation, terrain attributes and a dirt layer for every effect.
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

Update the version in `modDesc.xml`, `scripts/Model.lua` and this guide. Commit the verified ZIP with its source. Create a draft titled **Dynamic Terrain Degradation** with a matching tag such as `v0.2.0.13`. Under **Actions**, run **Attach Dynamic Terrain Degradation ZIP to a draft release** on `main`. It checks that the draft target contains the same ZIP and attaches it to an empty draft. Publishing remains a separate step.
