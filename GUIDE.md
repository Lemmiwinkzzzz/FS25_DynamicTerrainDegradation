<img src="art/icon.png" alt="Dynamic Terrain Degradation" width="96" align="right">

# Dynamic Terrain Degradation guide

[Overview](README.md) · [Multiplayer test plan](TESTING.md) · [Fleeting Track tests](TESTING.md#fleeting-tracks)

## Install

1. Back up your save. Terrain and foliage changes can remain on the map after you remove the mod.
2. Download [the development ZIP](./FS25_DynamicTerrainDegradation.zip?raw=true) for this guide or get the [latest release](https://github.com/Lemmiwinkzzzz/FS25_DynamicTerrainDegradation/releases/latest). Leave it zipped and put the same file in each player's `Documents\My Games\FarmingSimulator2025\mods` folder. GitHub's **Code → Download ZIP** contains the source repository.
3. Select **Dynamic Terrain Degradation** for the save. For consistent results, enable only one mod that changes vegetation under tires.
4. Check each player's `log.txt` for `[DTD] Dynamic Terrain Degradation 0.4.0.1 ready`. The host and guests must use the same ZIP.

## Updates and existing saves

Silo can use the [GitHub repository link](https://github.com/Lemmiwinkzzzz/FS25_DynamicTerrainDegradation) in the ZIP to check for releases. If you install updates manually, replace the ZIP on every PC.

**Back up the save before you upgrade.** Version 0.4.0.1 keeps terrain format 9. It reads Wear Track formats 1 and 2 and writes format 2. It keeps Fleeting Track format 1. Saves from before 0.4.0.0 start with no Fleeting Tracks. The host keeps the original lines from older saves. It cannot reconstruct missing crossings. If an old road is already at heavy wear, let it recover one stage before you drive on it to add new lines. Earlier builds can discard the new track records. Restore the backup before you return to an earlier build. Install only one copy of the mod.

Paths from earlier versions keep their saved recovery dates until traffic returns. The first new pass starts the one-month delay on that section. Loading the same save again does not restart the delay.

The host imports earlier pass counts, vegetation records and ground textures. If an older record shows a change to eligible soil but the stage is zero, the host calculates the stage from the saved count and softness. Records without softness use the previous 0.60 baseline. Loading a save does not widen roads or clear more plants. The next qualifying axle crossing supplies the wheel positions. A new pass over a previously worn decorative plant can also clear a remaining matching neighbor.

Versions before 0.2.0.3 did not record the original texture. For paths from those versions, the mod lets vegetation recover and leaves the old texture in place. Use a backup from before the damage if you need the exact original surface.

If you used `FS25_DynamicFarmTrails.zip`, remove that ZIP before you start. The host reads the previous history file only if the current file is absent.

## Automatic wear and recovery

One vehicle and its attachments count as one pass over a spot in six seconds. Other vehicles can add passes during that time. Outside fields, the same rules apply to map textures and player textures. Bare soil can wear even after you remove all the plants.

**Pass four clears eligible ground cover under the tires at every softness.** This includes wild grass, meadow and plants that the map registers as decorative or paintable foliage. Check the layer names in the log after `[DTD] Registered ground cover`. When a tire hits a registered decorative plant, the mod checks the four squares that share an edge with the worn square. It clears only matching layers and plant states. This check stops after one step. Two separate plants with the same state can both clear. Branches from plants outside this area can still extend into the track. Trees, static objects and field rules remain unchanged.

The host records the original softness of each half-metre square on the first pass. The original softness stays fixed when the mod paints dirt or mud. The following tables assume dry ground and no snow cover. Grass at 0.60 sets the baseline.

| Original softness | Wear and depth factor | Light dirt | Moderate dirt | Established path | Opacity factor |
| --- | --- | --- | --- | --- | --- |
| 0.00 | 0.50 | 20 | 30 | 40 | 0.95 |
| 0.20 | 2/3 | 15 | 23 | 30 | 29/30 |
| 0.40 | 5/6 | 12 | 18 | 24 | 59/60 |
| 0.60 | 1.00 | 10 | 15 | 20 | 1.00 |
| 0.80 | 1.25 | 8 | 12 | 16 | 1.025 |
| 1.00 | 1.50 | 7 | 10 | 14 | 1.05 |

The dirt columns show the first pass at each stage. The mod interpolates the factors between rows and rounds each required pass count up. It uses the map material to distinguish firm natural ground from pavement. At zero softness, only dirt, grass, sand and leaves qualify for soil wear. On pavement, plants can clear but the mod does not paint dirt or change tire marks.

### Dry grass example at 0.60 softness

| Passes | Effect | Snow-free time to full recovery |
| --- | --- | --- |
| 1–3 | Tire impressions only, if FS25 draws them | 2 in-game months |
| 4–9 | Vegetation wears away where present | 2 in-game months |
| 10–14 | Light wear paints the two tire lines | 3 in-game months |
| 15–19 | Medium wear fills the center between the tires | 4 in-game months |
| 20 or more | Heavy wear adds one paint position on each side | 5 in-game months |

### Road width

The host records the original material before wear. Each paint position receives a single map material. Several half-metre foliage squares can share a paint position. The mod groups four such squares on the standard one-metre grid. Maps with different paint and height grids need in-game checks.

To widen a road, both tires must reach the required stage. The slower side sets the width. The mod pairs grounded wheels on opposite sides of one vehicle, up to 4 m apart and within 0.65 m along the direction of travel. Unpaired wheels and wider axles still wear their own tire lines. An implement can form its own path. The mod does not fill the gap from the tractor to the implement.

### Vegetation between the tires and on the shoulders

At medium wear, the mod starts to clear plants between the tires. At heavy wear, it starts to clear the shoulders. Each area goes from 50% to 100% over the same number of passes. The interval equals the difference between the medium and heavy pass counts. The tire with less progress sets the rate for both sides.

| Dry pass on grass at 0.60 | Center cleared | Shoulders cleared |
| --- | --- | --- |
| 14 | 0% | 0% |
| 15 | 50% | 0% |
| 16–19 | 60% to 90% | 0% |
| 20 | 100% | 50% |
| 21–24 | 100% | 60% to 90% |
| 25 and later | 100% | 100% |

These percentages are targets for eligible half-metre squares along a path. A short section can differ. The host uses each square's position to set its place in the sequence. A change in driving direction or a reload keeps the same pattern. On firm natural ground at 0.00, the center starts to clear at pass 30. The shoulders start at 40 and finish at 50.

This change applies to wild grass, meadow and registered decorative plants on the road. It adds no tire marks or direct passes. Only a direct hit can start a check for matching plants in adjacent squares. When paths overlap, the original material returns after the last active use of the paint position expires.

### Wet ground and mud

The host reads FS25 ground wetness every half second. The same reading applies to the whole map. The mod uses a range from 0 to 1. These values are design targets for testing. Local puddles and the rain animation do not control the effect.

| Ground wetness | Wear per pass | Visual depth factor | Terrain / tint | Tint RGB factor | Light / medium / heavy passes on grass at 0.60 |
| --- | --- | --- | --- | --- | --- |
| 0.00 | 1.00 | 1.00 | 80% / 20% | 0.75 | 10 / 15 / 20 |
| 0.50 | 1.15 | 1.15 | 70% / 30% | 0.55 | 9 / 14 / 18 |
| 1.00 | 1.30 | 1.35 | 60% / 40% | 0.40 | 8 / 12 / 16 |

The mod interpolates between rows. The counts assume constant wetness. Each pass adds wear at the current rate. The host saves fractional progress. Every full unit of wear advances the path and the clearing of plants between the wheels and on the shoulders. Vegetation directly under tires still clears on the fourth actual pass.

- At 0.65 or higher, traffic can paint mud once the path reaches light wear. Driving over an existing dirt path can also turn it to mud. Rain alone does not paint the map.
- The mod first checks for an eligible mud layer on the original ground. Otherwise it uses a map mud mapping or a recognized mud layer. For a combined brush, the mod uses the first suitable member. Without a suitable mud layer, the selected dirt stays in use. The mod adds no textures.
- Between 0.35 and 0.65, existing mud stays in place until recovery or drying. New dirt paths can form.
- At 0.35 or lower, the host processes up to two muddy cells per update. An active path returns to its selected dry soil. Drying preserves the width, wear and recovery date. Large areas can take time to dry. The original ground returns during normal recovery.
- If a wetness reading is missing or outside the supported range, the host uses dry tread and wear values. Automatic drying waits for a valid reading. Snow cover still controls recovery.

These changes apply to eligible ground outside fields. The mod does not set tire friction, vehicle mass or ground height. Map materials can have different physical properties. Check vehicle behavior on each map.

### Tire marks

From the first pass, the mod adjusts the color and visual depth of new impressions. Wetness does not change the opacity multiplier. The mod applies the original softness factor to FS25 opacity and limits the result to 100%. These rules apply to fresh marks that FS25 draws.

The tint starts with the selected soil color. Above 0.50 wetness it shifts toward the map mud color if available. The RGB factor in the table darkens only this tint. The terrain portion retains the game color. If the soil has no RGB values, the mod uses the map dirt color. If both are missing, the mod uses the original wheel color at dry brightness and scales it down as wetness increases.

FS25 draws the marks. The mod does not redraw existing marks when the weather changes. Overlapping marks and lighting can affect the result.

Repeated traffic reduces the visual depth of new marks. The table below gives the dry baseline for grass. The mod multiplies these values by the softness and wetness factors. The last three values follow the actual wear stages. The mod interpolates between stages. The values have no physical units.

| Pass | Visual depth |
| --- | --- |
| 1 | 0.045 |
| 2 | 0.043 |
| 3 | 0.040 |
| 4 | 0.037 |
| 10 | 0.032 |
| 15 | 0.026 |
| 20 and later | 0.020 |

Each PC uses the map palette for the first impression. Before the host update arrives, a guest can briefly see the local preview color. The host sends the tread stage, original softness and available soil and mud colors. A change of wetness requires only one weather update for the map. The host saves the soil layer and uses its color again after a reload.

### Wear Tracks and Fleeting Tracks

**Wear Tracks** preserve real tire paths outside fields. The host starts with the pass that makes light wear. It saves each qualifying pass through the first pass that makes heavy wear. Further traffic can keep the path in use. Recording starts again if the path recovers below heavy wear.

The table assumes that both tires follow the same route on grass with 0.60 softness. Each tire must have a usable tread pattern. The pass numbers start at one on fresh ground.

| Ground condition | First saved pass | Pairs at medium | Pairs at heavy | Last saved pass |
| --- | ---: | ---: | ---: | ---: |
| Dry | 10 | 6 | 11 | 20 |
| Fully wet | 8 | 5 | 9 | 16 |

The host counts real crossings. A pass on wet ground can add more wear but still adds only one pair. Softer ground can require fewer passes. Changes in ground wetness during recovery do not change the recorded counts.

A wide tire can use more than one half-metre square during the same crossing. The host records each section of the tire path once. When two squares qualify, the host prefers the more worn square. If the tire moves off that square, the other square can continue the line while it remains under the tire. This does not add wear or move the tire path.

In the dry example, all 11 pairs remain after one idle month. After two months, the host keeps passes 15 through 20. After three months, only pass 20 remains. The original surface returns after four months and the last pair disappears. Recovery removes complete lines at each stage. A new ground texture clears the old history in the edited area.

If adjacent squares recover at different rates, a worn square can keep one extra section until the next recovery check. Both ends must match the same tire pass in adjacent squares that still have wear. The mod cannot fill a gap where no section was recorded. Fully restored ground and player edits can still interrupt the path. See the [diagonal track test](TESTING.md#diagonal-wear-tracks).

The host uses the same rules for players and AI. It saves the pattern, width, direction and path of each eligible tire. A tire can reach light wear before its partner. The other tire can supply the second line if it touches eligible ground in the same update. Two passes can overlap exactly. The mod adds no artificial copies or lines between the wheels.

**Fleeting Tracks** are ordinary FS25 tire marks. A single pass can leave a mark before a road forms. This also applies to AI tractors and attached equipment when FS25 supplies tire marks. The mod keeps the FS25 distance, wheel contact and graphics checks. It does not enable AI ground deformation or change crop damage rules.

The host saves recent marks with the farm. After you load or join, replay starts after five seconds of active play and receipt of the saved marks. A large set can take longer to draw. The mod uses the recorded tire pattern, width, points, direction, color, depth and opacity. A mark can look different if the ground height or lighting changes.

FS25 controls which ordinary marks stay visible. The mod has no list of visible decals. It estimates the available space from the tire mark setting and keeps the newest segments first when space runs out. It uses a base estimate of 4,096 segments if the game does not supply one. The maximum is 16,384. The saved set can differ from the screen at the time of the save. Returning to a road does not reload old Fleeting Tracks. The game can replace them as traffic continues.

Each PC draws live traffic. The host sends recent marks once when a player joins. If a player drives outside the host's drawing range, the host can request marks from that driver's PC. The host checks vehicle ownership, distance and the amount of data it receives. A server without a display can use this method for player vehicles. A change of driver, a busy connection or an immediate save can leave gaps. AI marks outside the host's drawing range can be missing from the save. AI wear and Wear Tracks still use the original host rules.

Use only one mod that saves ordinary tire marks during testing. Two mods can replay the same marks. See the [Fleeting Track tests](TESTING.md#fleeting-tracks).

The experimental display for Wear Tracks uses a separate tire track system on each PC. It draws nearby saved paths on loading, joining or returning to a road. If this system is unavailable, the host can still record paths. The mod skips replay to keep the normal FS25 track capacity available.

Version 0.3.0.20 increased the opacity of Wear Tracks by 30% after the ground softness adjustment. The maximum opacity is 1.00. On grass with neutral softness, a saved value of 0.50 gives a replay value of 0.65. The saved value stays at 0.50. The change does not affect Fleeting Tracks, tread color or depth.

### Landscaping

When the host detects a new terrain texture, it discards the previous pass count, tread depth and recovery history in that square. The next pass starts at one. Later wear recovers to the new texture. Bare ground stays bare unless plants are added.

The host compares layer weights during traffic, in small background checks and before saving. A brush stroke that leaves the same layer mix within rounding tolerance cannot be distinguished from an unchanged surface. Earlier builds did not record the texture before the first dirt application, so edits made before upgrading may be undetectable.

### How the mod selects dry soil

The host selects a material in this order.

1. Keep the soil already selected for the position until full recovery or a change in Landscaping mode.
2. Use eligible soil under the tire. If that tire has no eligible soil, check the opposite tire on the same axle.
3. Use the last eligible soil the vehicle encountered within 50 m of its source. The tractor and its attachments share this memory. Travel beyond this radius or a session restart clears the memory. Dirt applied by the mod cannot refresh the source.
4. Use the map's dirt layer. For a combined brush, use the first eligible member. Without a mapping, a layer named exactly `dirt` can supply the default. If no safe selection is available, vegetation wear can continue without paint.

The mod does not search the surrounding area or add textures. It checks the result of each paint operation. Look for `[DTD] Map dirt` and `[DTD] Verified dirt layer` in the host log.

### Snow and recovery

Snow cover pauses recovery across the entire map. Plowing or salting a road does not restart recovery there. When the global snow height returns to zero, recovery resumes even if isolated snow piles remain.

The host preserves the time left until the next stage. If a path had half a month left before snowfall, it still needs half a month after the thaw. Sleeping, saving and loading during snow cover do not consume that time. The pause applies to ground textures, vegetation, Wear Tracks and the mod's field restoration timers. FS25 continues to manage normal crop growth and Fleeting Tracks.

Players and AI can still wear down the ground. A new pass restarts the timer for that spot. Ground wetness still controls wear, mud and tread appearance. Mud can dry to dirt during the pause. Landscaping still replaces previous wear.

The host reads the global snow height once per update. A positive value pauses recovery. A zero reading sets the starting time for the next clear interval. If the reading is missing or invalid, the host keeps the last valid state for this session. Recovery runs normally on maps that never report a height. See the [snow test](TESTING.md#snow-and-recovery).

### Recovery on wild ground

The first full month without traffic leaves the current wear, road width and Wear Tracks in place. The first recovery step occurs at the end of the second month. Each additional month reverses one more stage. Only time without global snow cover counts. When the original ground texture returns, the mod asks FS25 to remove tire marks from the recovered area. No vehicle movement is necessary.

| Idle months after heavy wear | Ground condition | Stored passes at 0.60 |
| --- | --- | --- |
| 1 | The road stays at heavy wear | 20 or more |
| 2 | The shoulders recover and approximately half the center plants return | 15 |
| 3 | The rest of the center recovers, leaving two tire lines | 10 |
| 4 | Original ground texture returns and tire marks clear | 4 |
| 5 | Plants under the tires return where conditions permit | 0 |

If traffic stops at medium wear, the center plants return after two idle months. The original ground texture returns after two idle months for light wear and three for medium wear. If traffic stops before dirt appears, DTD clears the wear record after two idle months. FS25 can replace ordinary tire marks earlier. FS25 removes marks by area. Other tire marks inside the same half-metre square can also disappear.

The host checks the texture after painting and again before vegetation returns. If the game cannot confirm the change, the mod retains the record for another attempt. If the ground differs from the last recorded material, the mod leaves the new surface alone.

Each new pass adds wear and restarts the delay on that section. A road used every month can stay at heavy wear. For example, on grass at 0.60, a path that recovers to two tire lines needs five more passes to fill the center. Saving and loading the game preserves the time left until the next stage.

### Field protection

- AI workers and their attachments can wear down wild ground cover. On fields, FS25 handles tire impressions. AI wheels do not add crop damage or change the recovery timer for crops and planted grass.
- If FS25 permits crop destruction, a player using ordinary tires can damage eligible crops or planted grass on the fourth pass. Care tires do not count toward this damage. Field ground retains its original type.
- Planted grass needs one snow-free month to recover. Damaged standing crops need three. New field work or a change of crop can cancel restoration.
- The mod does not change harvesting, mowing or contract requirements. Normal implement work still changes crops.

## When a guest joins

The host sends saved wear in small batches while play continues. If the game supplies the guest position, the host gives priority to ground within 128 m of that position. Otherwise, it uses the order of the stored records. Guests who join together share the available work per frame.

Version 0.3.0.15 introduced a new network message. All players need the same ZIP. After the initial transfer, the host can send only the new tire lines for a position. If a guest misses an update, the guest can request a complete copy of that position. Recovery and landscaping can replace or clear a record.

The host log shows `[DTD] Guest sync started` and `[DTD] Guest sync complete`. The second entry gives the number of checks, full layer searches, updates, batches and elapsed game update time. A priority radius of 0 m means that the host used the stored order. Completion means the host sent the last batch. The guest may still need time to process it.

On unchanged ground, the mod checks the recorded material at four points. A different or uncertain result requires a full layer search. The host checks fewer positions in the background each frame. On a large farm, an idle area can take longer to reflect a landscaping edit in the wear records. Traffic, recovery and saving still check for edits.

## Performance and save compatibility

The host validates each distinct texture description once during import. It reuses saved tire line text until a crossing, endpoint change or recovery changes the record. A save still checks for landscaping edits at every recorded position. A large save can still cause a pause.

The host groups up to 128 wear cells for recovery checks. It skips groups until their earliest possible recovery time. Traffic and edits can change this time. Ground checks for road renewal apply only to the current wheel calculation.

Each PC prepares nearby tire lines over several updates. On a dense road, the last lines can take longer to appear. The mod retains the original lines in the save. See the [performance comparison](TESTING.md#performance-comparison-for-03016).

## Implementation and limits

- The host samples tire positions on vehicles and attached equipment. Each sample covers half-metre cells. When control changes, the host starts a new path segment.
- The host checks the surface and field boundary before making a change. It records the plant layer, original state and changed pixel count for each recoverable patch. New crops, altered field ground or incompatible layer layouts can cancel restoration. Mixed pixels and uncertain edges are intentionally skipped.
- On joining, a guest receives saved tire paths, tread counts, current ground textures and still-valid vegetation changes in batches. The host sends live changes to vegetation, paint, recovery and tread counts. Clients cannot submit map edits.
- The host saves wear and recovery to `savegameN/modSettings/DynamicTerrainDegradation.xml`. An unknown save format or a different terrain layer list pauses edits to protect the save.
- The grid, wheel sampling and gradual recovery produce a distinct path shape. Maps need registered vegetation, terrain attributes and a dirt layer for every effect.
- Automated tests simulate a host and guests. Live sessions with multiple players, different maps and long-running saves still need field testing. See [the checklist](TESTING.md).

Wear Track replay waits three seconds after the mod is active and the mission tire track system is available. The timer runs once per map load. Wear recording and guest synchronization continue during the wait.

Each PC checks the camera area when gameplay is active, the menus are closed and the initial farm data is available. After five seconds of active play, it clears and redraws the nearby Wear Tracks from that first view once. This lets a stationary player see tracks that FS25 may have cleared during loading. If the camera leaves a square and returns, the normal replay replaces that square's startup refresh. See the [reload test](TESTING.md#wear-track-reload-test).

The Wear Track system checks 16 m squares around the camera. It starts drawing when the center of a square is within 64 m. A visit ends beyond 88 m. Each update can submit up to 40 points. Replay uses the current surface height and moisture. If a wheel has no positive opacity sample, the saved line uses 0.35 before the softness adjustment. If there is no soil color during replay, it uses the terrain color. The private system requests 16,384 segments. A dense road network can exceed this limit. The host retains the saved paths even if the display runs out of space. If FS25 supplies no tire atlas size, this build assumes 32. Check the tire patterns in the game when the log shows `(assumed)`.

### Wear Track height test

Version 0.3.0.12 introduced the height check for saved tire lines. An existing road needs saved Wear Tracks for this test.

Each PC measures the ground near its camera. For each new position the mod checks the terrain displacement collision layer from 0.5 m above the normal terrain height to 0.5 m below it. It uses the normal height if the query is unavailable or has no valid hit. The mod can check up to 16 positions per update. Overlapping lines in the same square can share a reading.

Two seconds after a square finishes its first replay, the mod schedules one more check. If the measured height changes by more than 1 cm, it clears the private marks in that square and draws its saved lines again. It releases the readings after the check and any redraw. Leaving the area cancels pending checks. A return starts a new visit.

The visible mud surface can differ from the collision surface. The [wet reload test](TESTING.md#wet-reload-test) checks this in the game.

### GIANTS references

- [WheelPhysics](https://gdn.giants-software.com/documentation_scripting_fs25.php?version=script&category=93&class=909) uses the terrain displacement collision flag. [raycastClosest](https://gdn.giants-software.com/documentation_scripting_fs25.php?version=engine&category=19&function=516) gives the hit position for a collision mask. [getTerrainHeightAtWorldPos](https://gdn.giants-software.com/documentation_scripting_fs25.php?version=engine&category=28&function=811) supplies the normal height.
- [WheelDestruction](https://gdn.giants-software.com/documentation_scripting_fs25.php?version=script&category=93&class=906#destroySnowArea12288) shows the distinction between global snow height and the amount of snow under a wheel.
- [Wheels](https://gdn.giants-software.com/documentation_scripting_fs25.php?version=script&category=78&class=826) shows how FS25 reads ground wetness.
- [WheelEffects](https://gdn.giants-software.com/documentation_scripting_fs25.php?version=script&category=93&class=907) shows how FS25 loads the tire pattern and registers the tire node.
- [AIImplement](https://gdn.giants-software.com/documentation_scripting_fs25.php?version=script&category=78&class=621) shows the tire mark check for AI equipment.
- [TireTracks](https://gdn.giants-software.com/documentation_scripting_fs25.php?version=script&category=78&class=811) shows how the wheel supplies the renderer with the ground attributes.
- [createTyreTrackSystem](https://gdn.giants-software.com/documentation_scripting_fs25.php?version=engine&category=31&function=860) defines the inputs for a separate system. [eraseParallelogram](https://gdn.giants-software.com/documentation_scripting_fs25.php?version=engine&category=31&function=863) removes segments by area.
- [addTrackPoint](https://gdn.giants-software.com/documentation_scripting_fs25.php?version=engine&category=31&function=858) defines the terrain blend, color, alpha and bumpiness inputs. The mod selects the factors and thresholds above.

## Build and verify

From the repository root with Python 3.10+ and Lua 5.3+ installed, run

```sh
lua tests/simulation.lua
python3 tools/build.py
python3 tools/build.py --check
```

The simulation runs the same modules as the mod with mock game interfaces and separate host and guest state. The build check validates the descriptor, absence of custom controls, icon, file list and packaged bytes. Only the files needed by FS25 go into the ZIP.

Run `lua tests/simulation.lua --sweep` for the extended Wear Track test. It compares the recorded tire segments with the points sent for display at 36 angles and three tire widths. It also checks recovery, camera return, loading and guest synchronization. Check the visible result in FS25.

## Preparing a release

Review both mod descriptions before **every public release**, including a bug fix.

1. Compare the release candidate with the last public release. Check the overview and each feature against the behavior that players will see. Add new features, correct changed behavior and remove obsolete claims. Keep accurate wording when a fix does not change a feature.
2. Update the description between the markers in [README.md](README.md) and the English description in [modDesc.xml](modDesc.xml) together. Start with the purpose of the mod, then list the features. Use plain text in FS25. Keep the list of changes for this release in the patch notes.
3. Update the version in `modDesc.xml`, `scripts/Model.lua` and this guide. [Build and verify](#build-and-verify) the ZIP. The build checks that both descriptions match and that the ZIP contains the current descriptor. The release preparer must still check the accuracy of the text.
4. Commit the verified ZIP and its source. Create a draft with a tag that matches the version. Start the title with the tag, for example **v0.3.0.20 – Dynamic Terrain Degradation**. Write short patch notes with one change per bullet.
5. Run **Attach Dynamic Terrain Degradation ZIP to a draft release** on `main`. Enter the exact tag, including the initial `v`, in `reviewed_tag` to confirm the review. The workflow checks the tag, README and ZIP. It sets the title from the tag and attaches the ZIP to the empty draft. Publishing remains a separate step.
