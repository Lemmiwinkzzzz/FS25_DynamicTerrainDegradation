# Player-hosted tests for 0.3.0.10

Use a backup save on a base game map. Install the same mod ZIP on both PCs. Disable other mods. Allow at least seven seconds between passes by the same tractor. Move the tractor away before you compare the ground on both PCs.

**Use a copy of the complete save folder.** The host writes format 9. Restore the backup before you return to 0.2.0.17. Enable tire marks on both PCs. Check both logs for `[DTD] Dynamic Terrain Degradation 0.3.0.10 ready`.

Unless a test specifies another condition, use dry ground at 0.000 wetness and fresh grass with 0.60 softness. The host log reports the wetness when it enters a new range and when it reaches 0 or 1. A wet range entry alone does not mean the ground has reached 1.000.

## 10× visibility and independent segment limits

Use two identical copies of a farm with Wear Tracks saved by [0.3.0.1](https://raw.githubusercontent.com/Lemmiwinkzzzz/FS25_DynamicTerrainDegradation/4f655a9200d39acb348052aa460a00bfb56fca84/FS25_DynamicTerrainDegradation.zip). If the log shows zero saved cells, use the procedure below to make a new test road. Use the same graphics settings, weather, camera angle and time of day. Keep other tire mods off.

1. Load the control copy with 0.3.0.1. Walk to a curve without driving over it. Take a screenshot after the marks appear. Record frame time or FPS.
2. Replace the ZIP on each PC with the 0.3.0.10 test ZIP. Load the second copy. Look for `[DTD] Wear Tracks 10x. Private ID` in each client log. Record both IDs and the atlas size. If the game ID is unknown, the log alone cannot confirm separation. If the log shows `Wear Track display paused`, keep the reason. The test skips Wear Track replay on that PC.
3. Stay still while the layers build up. Look for `First nearby replay finished` in the log. On a busy farm, allow time for joining guests to receive the remaining data. Compare the same curve on foot. Check the tread pattern, contrast, edges, direction and bends. Look for solid dark bands where the tread detail disappears.
4. To check the two limits, keep a saved road in view. Have a guest drive nearby on a different strip until earlier ordinary marks disappear. Check that the saved road stays visible without moving the camera. Then make one fresh mark outside the worn area. Approach a dense saved road on foot. Check whether the fresh mark survives while the saved road appears.
5. Move more than 110 m away. Return on foot twice. Check for extra darkening and measure the delay on return. Repeat the test after a guest reconnects. Check for changes in frame time.
6. Check recovery on a heavy path. Expect 30 pairs drawn initially, 20 after one idle month, 10 after two and zero after three. The layers follow the same lines and can look like one pair. Compare screenshots after each stage. Restore the original ZIP after the test.

### Simulation reference

A curved route of approximately 104 m used identical wheel positions for each crossing. The simulator recorded 834 line segments per saved pair. Each client could submit at most 40 points per update. These results count calls to simulated engine functions. The actual decal capacity and appearance require FS25.

| Stage | Segments submitted | Updates to complete | Estimated time at 60 updates per second |
| --- | ---: | ---: | ---: |
| Light | 8,340 | 350 | 5.8 s |
| Medium | 16,680 | 600 | 10 s |
| Heavy | 25,020 | 840 | 14 s |

### Create the reference road

1. Start on a fresh strip of grass. Drive a shallow S curve. Use the same route for each pass. On dry grass at 0.60 softness, check for light dirt at pass 10. Use the visible stage as the reference on other surfaces.
2. Save and reload. Check the host log for `[DTD] Wear Tracks saved` and `[DTD] Wear Tracks loaded`. The counts should agree with zero invalid records. Walk to the path without driving over it. Check for one pair of curved treads. A neighboring strip below light wear should have no saved pair.
3. Use a second tread pattern with similar wheel spacing for passes 11 to 15. Use a third for passes 16 to 20. Save and reload at each stage. Look for up to two pairs at medium and three at heavy. The lines can overlap. Look for reversed treads, gaps on bends or new lines in the center and on the shoulders.
4. Leave the area by at least 110 m. Drive elsewhere until ordinary marks disappear. Return on foot. Check the curves and widths again. Stand still and check for repeated darkening. Cross the same area with a guest. Reconnect the guest and compare the saved patterns.
5. On a second strip, let an AI worker cross the same eligible headland until it wears. Keep all players away during the qualifying crossing. Check the result on return and after a save and reload. If available, repeat on a dedicated server. Compare with a nearby player run. Verify that AI wheels leave field crops intact.
6. Paint a different texture across part of the road. Save and reload. Check that no old lines cross the edit. Leave the remaining heavy road unused. Check for two pairs after one month, one after two and none after three. Check plant recovery after four months.
7. Compare frame times and guest join times with 0.3.0.0 on copies of the same save. Keep the tire mark setting the same. Check for `Wear Track display paused` or Lua errors. Test a farm from 0.3.0.0. Old dirt should remain intact without invented treads.

## Wet ground and darker tire marks

1. Start a player-hosted session on Pfälzerwald. Check the host log for `[DTD] Map mud` and `[DTD] Ground wetness`. Record the selected layer. Use one tractor with the same tires, speed and camera angle throughout the comparison.
2. Choose a level area outside fields. In dry conditions, paint two adjacent strips with the same dirt texture. Make **one pass** on the first strip. Take a screenshot with untouched soil beside the track. Leave the second strip unused. Make a separate established dirt path on grass. Leave another dry path as a control.
3. Wait for the host log to report at least 0.650 wetness. Make one pass on the second strip. Compare the new tread with the untouched dirt beside it. Look for darker grooves and more relief. Check for orange color, solid black bands and loss of tread detail. Rain changes the lighting, so compare contrast within each screenshot.
4. Drive along only one of the existing paths. Check for mud under traffic and look for `[DTD] Verified mud layer` after a material change. The unused control should keep its dirt texture. The game can make the whole scene look wet.
5. Drive on fresh grass. Use the same two tire lines. At constant 1.000 wetness and 0.60 softness, expect plants to clear at pass 4, mud in the tire lines at 8, a filled center at 12 and shoulders at 16. At 0.000 wetness, expect the same sequence at 4, 10, 15 and 20 with dirt. If wetness changes, use the [wear table](GUIDE.md#wet-ground-and-mud) as a guide.
6. Have a guest drive a new strip. Compare the path width and material on both PCs. Reconnect the guest while it is still wet. Check for the same ground after `[DTD] Guest sync complete`. Compare **new** marks after reconnecting. Fleeting Tracks can differ between PCs. Check both PCs for repeated pauses.
7. Paint a short section of the muddy road with gravel. Save and reload while wet. Check that mud remains elsewhere. Stop traffic and wait for wetness to reach 0.350 or lower. The active path should return to dirt in small batches. Check that the gravel remains. If a full month passes first, allow for normal recovery.
8. Leave the heavy path idle. Check the shoulders at month 1 and the center at month 2. At month 3, check for the original ground and removal of tire marks. At month 4, check for plant recovery. Use the last crossing as the start date.
9. Repeat on a map without suitable mud if available. Look for `[DTD] No suitable map mud`. Check for dirt paths and darker wet impressions. On each map, compare steering and wheel slip on natural and painted ground. Check that wet traffic does not paint fields, pavement or standing crops. Include an AI worker on a crop contract.

For a failure, keep both logs and the host wear XML. Record the map, wetness messages, pass count and who drove. Include screenshots of a single pass and the surrounding ground.

## Guest synchronization and frame times

1. Use copies of the same large farm for v0.3.0.0 and v0.3.0.10. Keep the same map, other mods, game speed, camera and graphics settings. Use the same ZIP on both PCs for each run.
2. Park all vehicles and stop AI workers. Record host frame times for one minute before the guest joins. Have the guest join near a worn path. Check frame times on both PCs during the join and for one minute after the last batch.
3. For v0.3.0.10, keep the host log entries `[DTD] Guest sync started` and `[DTD] Guest sync complete`. Record the time and PC for each visible pause. Check that the initial transfer ends and does not restart while the same guest stays connected.
4. Compare nearby vegetation and dirt on both PCs. After the transfer, check a distant road and drive across it. Compare the new tire marks. Repeat the join while the host drives and paints a different texture on part of an old road. Check that the replacement texture stays in place.
5. Disconnect during the transfer and reconnect. Check that the new transfer completes. If a third PC is available, have both guests join at the same time. Check that both receive changes.
6. Save, reload and advance four idle months. Verify plant and texture recovery, tire mark removal and preservation of the new landscaping.

## Ground cover and softness

1. Check each log for `[DTD] Registered ground cover`. Find a forest strip with decorative plants and a bush. Include one layer with a custom name on a second map. Cross the plant bases three times. Check that the fourth pass clears the plants under the tires. Nearby branches can still cover the path.
2. Compare fresh strips with known softness values. Use the [wear table](GUIDE.md#automatic-wear-and-recovery) for the dirt stages. At 0.40 expect 12, 18 and 24 passes. At 0.80 expect 8, 12 and 16. At zero on natural dirt expect 20, 30 and 40. Save after pass 26 on that strip. Reload and reconnect before you continue.
3. Compare new marks in the same light. Softer ground should show deeper marks. The opacity factor stays within 5% of the FS25 value. Check that grass at 0.60 matches v0.2.0.12. FS25 can suppress a mark.
4. Find decorative plants on a paved edge. The fourth pass can clear the plants. Check that the pavement stays intact and the tire marks retain the standard FS25 appearance. Leave the area idle for one month and check that the plants return.
5. Let an established forest path recover. Compare both PCs after each full month. Check the original texture and cleared marks at month three and the original plant types at month four.
6. Paint a different soil across part of the path. Confirm that new traffic uses the replacement softness. Check that the earlier surface and plants do not return.

## AI workers and contract safety

1. Select a harvest contract. Enable crop destruction. Save before the first pass. Run the same route with and without the mod from separate copies of this save. Let AI wheels and a trailer cross standing crops during turns. Check that only the header removes crops. Compare the delivered quantities and contract completion.
2. Drive an AI mower over planted grass with the mower raised. Check the grass after repeated passes. Lower the mower and verify that it still cuts. Repeat with and without a player in the cab.
3. Drive over standing wheat three times with ordinary tires. Let an AI worker drive over the same strip. Take control as soon as the wheels clear it. The crop must remain intact until the fourth manual pass. Repeat with a guest driver, a trailer and planted grass.
4. Route AI and player vehicles across the same wild grass. Check for vegetation loss at four passes and dirt at 10, 15 and 20 passes. Check that FS25 tire impressions still appear on suitable field soil with tire tracks enabled.

## Road formation and soil memory

1. Use a tractor with two grounded wheels on each axle and less than 4 m between the left and right wheels. Repeat a straight route over bare ground. Compare the two PCs at 9, 10, 15 and 20 passes. Expect no dirt, two dirt lines, a filled center and one additional paint position on each side. Repeat on a bend and in reverse.
2. Repeat on grass. Check the plant changes in the next test. Check that a wide implement does not create a full-width road. Check the edges of pavement and fields.
3. Cross a patch of distinct natural soil. Continue onto fresh grass. Compare the soil selected inside and outside the 50 m radius. Keep other natural soils out of the route. Drive a second tractor across the worn path. Check that the original selection persists. Verify that crossing a mod-painted path does not extend the memory.
4. Test an attached trailer, a guest driver and an AI worker. Save and reload. Existing paths should keep their selection. The vehicle should have no stored soil sample for a new path after a restart.
5. Check the host log for `[DTD] Verified dirt layer`. Report any `Cannot verify terrain texture` warnings. A road that already has the selected soil can have no visible color change.

## Progressive vegetation removal

1. Select a long, straight strip of wild grass at 0.60 softness. Use the same tire lines on each pass. At pass 4, check the plants under the tires. At pass 14, check that the grass between the tires is intact.
2. At pass 15, approximately half of the center squares should clear. Compare the same section on both PCs after each pass. The cleared area should increase until the center is clear at pass 20.
3. At pass 20, approximately half of the shoulder squares should clear. Save and reload at pass 22. Reconnect the guest. Check the same plant gaps before the next pass. At pass 25, check that both shoulders are clear. Check for intact grass beyond the shoulders.
4. Stop traffic for one month. Check that the shoulders and approximately half of the center plants recover. The remaining center plants should return at month two. Check the tire lines at month four.
5. Load a copy of a v0.2.0.14 save with an existing heavy road. Check that the load alone leaves plants intact. Cross the road along the old tire lines and check both PCs.
6. Repeat on firm natural soil at 0.00. Check the center at passes 30 and 40. Save after pass 45. Reload and check full shoulder clearance at pass 50.

## Decorative vegetation and upgrades

1. Back up the farm before the first save in format 9. Load a copy of a v0.2.0.13 save with a partially removed bush. Cross a worn square next to the remaining plant. Check both PCs. Repeat with a new bush for four passes.
2. Check a matching plant one square away, a diagonal plant, a second row, a different plant state and adjacent grass. Only the directly hit plant and matching edge neighbors should clear. Check recovery after a full idle month on a vegetation-only path.
3. Check plants before and after a guest reconnects. Check vehicle bending and visible foliage in FS25. Automated tests only check saved vegetation data.
4. Revisit old dirt paths with no traffic. Check their original textures after recovery. New road widths require actual axle traffic after the upgrade.

## Cleared ground and landscaping

1. Remove the plants from a strip of soft ground outside a field. Paint an adjacent strip with the same grass texture at 0.60. Leave a third strip untouched. Drive the same tire line across all three. Check for light dirt at ten passes on both PCs.
2. Stop traffic for two full months. Check that each strip returns to its previous surface. The cleared strip must remain free of plants.
3. Make separate paths with 3, 9, 10 and 20 passes. Paint half of each path with a different texture at 0.60. Save immediately and reload. Reconnect the guest. Check that the other halves still recover normally.
4. Drive nine times over the repainted halves. Check that the old dirt and vegetation do not return. The tenth new pass should apply light dirt. After recovery, verify the replacement texture on both PCs.
5. Repeat without saving. Repaint part of an established path with a hard surface and leave the game running for four months. Check that old plants and dirt do not return there. Compare frame rate and save time on a large farm with the previous build.

## Ground texture recovery

1. Use a fresh strip of wild grass. Include an edge where two ground textures meet. Record the original surface from a fixed camera position. If vegetation hides it, remove the plants on a separate copy of the save for the reference image.
2. Make 20 passes and stop. Compare the ground on the host and guest PCs after each full in-game month. Save and reload after month one. Have a guest reconnect during month two.
3. Check for recovered shoulders after one month and a recovered center after two. At month three the original texture should be visible under the tire lines with no plants on those lines. At month four verify vegetation recovery.
4. On a copy of the recovered save, remove only the plants. Compare the ground with the reference image. Check for a residual dirt stripe, lost natural dirt and damage to texture boundaries.
5. Repeat with a newly painted path. Replace part of it with gravel and cultivate another part. Check that recovery leaves those edits intact. Confirm that the log contains no texture verification warnings.

## Tire mark visibility

1. Use separate copies of the same save for v0.2.0.17 and v0.3.0.10. Use the same tires, camera position and lighting. Enable tire marks on both PCs. Install the same version on both PCs for each test.
2. Paint a fresh strip of dirt outside a field. Drive across it once before any other traffic. Compare the new marks on both PCs. Compare the dry tint and depth with the previous build. They should look similar. Compare the ground beside the tire lines. Repeat with a guest driving, then with an AI worker. Look for a subtle soil tint from the first pass. Report any strong orange cast or sudden color changes. Check each log for `[DTD] Tread colors loaded` or `[DTD] No map dirt RGB`.
3. Compare separate strips after 1, 2, 3, 4, 10, 15 and 20 passes. Use low side lighting to inspect the tread relief. Check that dry tread depth follows the same progression as v0.2.0.17. Overlapping marks can affect visibility. At 0.60 the mod preserves FS25 opacity.
4. Check whether new impressions follow the soil as dirt appears. Record separately whether old marks change color. Repeat on a custom map and after a guest reconnects. Check that roads and crop fields retain their usual tire marks.
5. Leave a strip with only one pass idle for one month. Confirm that the marks clear without changes to the plants or texture. Repaint another strip, then drive over it again. Check for first-pass depth on the new soft surface.
6. Compare frame rate and network delay with the previous build while several vehicles cross fresh grass. The host sends softness with tread counts. Check both logs for errors.

## Tire mark removal

1. Enable tire tracks on both PCs. Make two adjacent paths with 20 passes each. Confirm that old impressions are visible on both PCs. Park away from the paths. Keep the session open without driving or reloading.
2. Advance one month at a time. Inspect the same section after each month. At month three, check for the original ground texture with no old tire impressions. Vegetation should return one month later. Check both logs for `[DTD] Tire track removal unavailable`.
3. Repeat with new traffic on only one path just before month three. Check that the active path keeps its new marks. Inspect the boundary for gaps and remaining segments. Check for unintended changes on a nearby field.
4. Repeat with a single time skip past month four. Check that the original texture and vegetation return and that no old impressions remain.

## Wear, recovery and multiplayer

| Test | Procedure | Expected result |
| --- | --- | --- |
| Controls | Check game settings and key bindings on both PCs. | The mod adds no settings or controls. |
| Ground | Cross hard surfaces, bare tilled soil, a wooded verge and a field edge. | Eligible natural ground can develop paths. Pavement and fields retain their textures. |
| Field protection | Cross mature wheat and planted grass with care tires. Repeat with ordinary tires and crop destruction disabled. | Neither test adds crop damage. |
| Recovery | Stop at 4, 10, 15 and 20 passes on separate strips of wild grass. Advance time. | Each strip loses one stage per month. On the busiest strip, verify shoulder, center, tire line and plant recovery on both PCs. |
| Partial recovery | Save an established path after 1.5 idle months. Reload and wait half a month. Drive over the same path five times. | The center recovers at two months. Five passes fill the center and restart the timer. |
| Field recovery | Damage planted grass and wheat manually. Send AI over both. Replant part of the wheat with another crop. | Unchanged grass and wheat recover after one and three months respectively. AI passes do not delay recovery. The new crop remains intact. |
| Guest and late join | Have a guest drive far from the host. Change farms and tractors. Reconnect after more driving. | Compare vegetation, dirt and tire marks on both PCs. |
| Save and load | Save after three passes on wild grass. Restart and make one more pass. | The fourth pass clears the grass. |
| Upgrade | Load backup saves from earlier versions with different settings. Save and reload. | Wear history persists. Paths without saved softness keep the baseline rate. New paths use the original surface softness. |

Repeat on the intended map. For each failure, record the map, FS25 version, driver, vehicle, tires and first failed step. Keep both logs and a save from before the failure.
