# Player-hosted tests for 0.4.0.1

Use a backup save on a base game map. Install the same mod ZIP on both PCs. Disable other mods. Allow at least seven seconds between passes by the same tractor. Move the tractor away before you compare the ground on both PCs.

**Use a copy of the complete save folder.** The host writes terrain format 9, Wear Track format 2 and Fleeting Track format 1. Restore the backup before you return to an earlier build. Enable tire marks on both PCs. Check both logs for `[DTD] Dynamic Terrain Degradation 0.4.0.1 ready`.

Unless a test specifies another condition, use a map without snow cover, dry ground at 0.000 wetness and fresh grass with 0.60 softness. The host log reports the wetness when it enters a new range and when it reaches 0 or 1. A wet range entry alone does not mean the ground has reached 1.000.

## Recovery delay

1. Make two heavy paths on fresh grass. Use the same tire lines for each pass. Record the game time when you stop.
2. Leave one path unused. Drive on the other path once each month. Compare both paths just before each pass. Both should still have their full width and Wear Tracks at month one.
3. On the unused path, check for medium wear at month two and light wear at month three. The original ground texture should return and the Wear Tracks should disappear at month four. Plants should return at month five.
4. The path with monthly traffic should stay at heavy wear. Stop driving on it. Save and reload halfway through its first idle month. Check that the shoulders recover exactly two snow-free months after the last pass.
5. Check both paths with a guest. Verify the [snow pause](#snow-and-recovery) and [field recovery](GUIDE.md#field-protection) separately.

## Fleeting Tracks

1. Check the log for `[DTD] Fleeting Tracks. Connected to FS25.` Make one short S-turn on fresh dry grass. Use a tractor with a clear tread pattern. Reverse a short distance on a separate strip. Photograph the marks. A single pass should leave no Wear Tracks on fresh ground.
2. Park. Wait a second for any remote marks to reach the host. Save and quit. Check the host log for `[DTD] Fleeting Tracks saved.` The segment count should be above zero. The file `savegameN/modSettings/DynamicTerrainDegradation.xml` should contain a `fleeting` section.
3. Reload at the same location. Keep the camera still and close the menus. Allow at least five seconds of play. Wait for `[DTD] Fleeting Track replay complete.` Compare the curves, direction, width and tread with the photograph. Look for gaps, straight lines between separate passes and extra dark marks. Save and reload again without driving. The count should stay the same.
4. Hire an AI worker with a wheeled implement. Stay near the vehicle. Check both sets of marks on a surface that shows ordinary tire marks. Stop the job, save and reload. Check that the AI tires did not destroy crops or planted grass. No change to wheel physics is expected.
5. Join the host after the host makes a new pass. Check that the guest sees the earlier marks after replay. Drive once on the guest PC near the host, then once well outside the host's view. Stop and wait a second before saving. Reload and compare the two routes. Test a second guest if possible. Check for repeated pauses. Report missing sections with the driver, location and both logs.
6. Drive elsewhere until FS25 replaces the first marks. Return to the first route. Expired marks should not come back when the camera returns. Save and reload. Check for major differences from the marks visible before saving. FS25 can keep a different set on each PC.
7. On a worn path, paint a different surface across part of the path. Save and reload. Check that old lines do not cross the new surface. Repeat after normal recovery. Confirm that a separate worn path still has Wear Tracks after ordinary marks expire.
8. Load a copy of a 0.3.1.0 or 0.3.0.21 save. Verify existing Wear Tracks and recovery progress. Make a fresh single pass, save and reload. Only marks recorded by the new build can appear as Fleeting Tracks.

## Snow and recovery

1. Load a copy of a farm with snow enabled. Before snowfall, make two short paths at light wear. Note the time of the last pass and photograph the paths. If the ground already has snow, make both paths now and allow two full snow-free months for the first change.
2. Check the host log for `[DTD] Snow cover. Recovery paused across the map.` Note how much of the first idle month has elapsed. Use a blade from the side to clear one path. Keep all wheels off both paths to avoid resetting their timers. Leave the other path covered.
3. Sleep through at least one month with continuous global snow cover. Save, reload and connect a guest. Check for the pause message on reload. The cleared path should still have its dirt and Wear Tracks. Snow can hide marks on the other path. Check both paths just after the thaw.
4. While recovery is paused, drive repeatedly on a separate strip. Confirm that traffic still causes wear. Mud can dry to dirt if ground wetness drops. Paint gravel across part of this strip and check that it stays after recovery.
5. Check the host log for `[DTD] Snow cover gone. Recovery resumed across the map.` Both idle paths should resume from their previous progress. If half a month elapsed before snowfall, the original texture should return and the Wear Tracks should disappear after another 1.5 snow-free months. Check for plant regrowth one month later. Compare the host and guest.
6. Repeat a normal recovery cycle on a save without snow. Use the [recovery table](GUIDE.md#recovery-on-wild-ground). Confirm that the host and guest see the same changes.

If the pause ends early, keep the host log and the save file `modSettings/DynamicTerrainDegradation.xml`. Record the time of each pause and thaw. Each interval with zero global snow height counts toward recovery.

## Diagonal Wear Tracks

Use fresh ground for this test. An old save can have gaps where an earlier version did not record a section. The mod cannot recreate that missing part.

1. Use a tractor with wide tires. The simulation used 700 mm tires at 32 degrees to a map axis. A similar diagonal route across level grass is sufficient for the visual test.
2. Follow the same line until heavy wear appears. On the dry grass specified above, this takes 20 passes. Make a second path with a slight bend. Vary the speed and wheel position a little on that path.
3. Save and reload. Stay near the paths. After the treads appear, take a screenshot from above. Check both edges of each tire line for repeated steps and short gaps.
4. Keep vehicles off both paths. Sleep until one full game month has elapsed since the last pass. Compare the same view before you move away. Check for unchanged wear at month one and fewer lines at month two. At month three the last pair on the straight path should follow the original wheel positions.
5. Move at least 110 m away and return. Compare the tracks after a reload and on a guest PC. Check that the tread width, direction and curve stay the same.
6. Paint a different surface across part of the second path. Check that no line crosses the edit. After four full idle months on the heavy path, check that the original surface has returned and the Wear Tracks have gone.

**Pass condition** — A continuous pass on uniformly worn ground should stay continuous during recovery. On a path with unequal wear, a square can keep one additional original section to join matching ends. Gaps can remain where the soil has fully recovered. If steps appear on worn ground, keep the screenshots, `log.txt` and `savegameN/modSettings/DynamicTerrainDegradation.xml`.

## Wear Track reload test

**Pass condition for 0.4.0.1** — Saved tire patterns appear while the camera stays still. No drive or camera jump is necessary.

1. Use the same save and camera position that showed the problem. Confirm that the road has saved `wearTracks` entries in `savegameN/modSettings/DynamicTerrainDegradation.xml`. Keep vehicles off the road.
2. Load the farm. Close the menus. Stay near the road and keep the camera still for 10 seconds. For a guest, start the check after the initial transfer. Busy areas can take longer to draw.
3. Check the tread pattern and contrast. On neutral grass a saved opacity of 0.50 now gives 0.65 for replay. Keep the same lighting and graphics settings when comparing builds. Wait another 20 seconds and check for repeated darkening.
4. Check `log.txt` on each PC. Expect `segments 16384`, `Automatic refresh` and `Refresh finished` when the camera stays near saved lines. The refresh starts after five seconds of active play following the initial replay delay. A submitted point count alone cannot confirm that the marks appeared.
5. After the stationary test, walk 110 m away and return once. Compare the same treads. Check that this return does not trigger another automatic startup refresh. Check a fresh Fleeting Track for normal opacity.
6. Repeat on a guest PC and a wet save if available. If the marks remain absent, keep the log and record the camera position. Note whether the marks appeared only after the camera moved.

## Performance comparison for 0.3.0.16

Use separate copies of the same save for 0.3.0.12 and 0.3.0.16. Match the map, weather, game speed, camera, route and vehicle. The network format changed in 0.3.0.15. Install the same build on all PCs for each run.

1. Record frame times on the host and a guest separately. Start with the vehicles stationary. Record when the guest joins and when the host logs `[DTD] Guest sync complete`.
2. Drive more than 88 m away from a busy yard. Return to within 64 m. Repeat in both directions. Record the longest frame and the time until the last visible tire line appears. Preparation now takes several updates. Check curves and intersections for gaps.
3. Drive the same route over an established road. Repeat with AI workers. Confirm that a new field edge stops road expansion. Check that AI wheels leave crops intact.
4. With a guest connected, drive a new path from light to heavy wear. Have a second guest join during the passes. Compare the lines on all PCs after traffic stops. Check again after two idle months.
5. Save twice without traffic and record both save times. Paint part of the road with gravel and save immediately. Reload. The gravel must remain. Check that the unedited sections still show their tire patterns.
6. Advance through five idle months. Check that the oldest crossings disappear first. Compare a single time jump with separate monthly steps. Repeat the wet reload test.

Record the mod version, map, log files and time of each pause. Check both frame times and the delay before all tracks appear.

## Wet reload test

Use a copy of a wet save that contains recorded Wear Tracks. Keep the map, tire mark settings and camera angle the same. The height check was introduced in 0.3.0.12.

1. Select a muddy path with recorded tire lines. Check the host file `savegameN/modSettings/DynamicTerrainDegradation.xml` for `wearTracks` on the test section. An old heavy road can have no saved lines. In that case use fresh grass and drive through light, medium and heavy wear while the ground is wet. Save with the camera near the road.
2. Reload while it is still raining. Approach on foot. Keep traffic off the path. Compare the tire grooves at a low camera angle when the road first appears and again after the height check. The second check starts at least two seconds after the first replay of that section. Busy areas can take longer.
3. In `log.txt`, check the host entry `Wear Tracks loaded` and the local entries `Wear Tracks. Private ID`, `First nearby replay finished` and `[DTD] Wear height.`. Keep any `Wear Track display paused` message. The log reports only the first occurrences of key height results.
4. Move the camera at least 110 m away and return on foot. Check for missing sections, lines above the mud and repeated darkening. Repeat on a dry road. In multiplayer, compare the same road on the host and a guest.
5. If a path is still missing, keep the host XML, the affected PC's log and the map coordinates. Note whether the tracks appeared after the recheck or after leaving and returning.

| Log field | Meaning |
| --- | --- |
| `Session hits` | Number of valid displacement readings on this PC since the map loaded |
| `fallback` | Number of readings that used normal terrain height |
| `offset` | Lowest and highest differences from normal terrain in metres. Negative values indicate depressions. |
| `recheck change` | Largest height change in the reported square between the first draw and the second check |
| `redraw true` | The mod scheduled a new draw for that square because the change exceeded 1 cm. |

A stable rut can have a negative offset and `redraw false`. The first draw already used the measured height. Zero hits means the game supplied no usable displacement reading. The number of submitted points alone cannot confirm that the player saw the treads.

## Wear Tracks in 0.4.0.1

1. Drive a shallow S curve over fresh grass. Follow the same line each time. Save and reload after pass 9. Walk to the strip. There should be no saved lines. Repeat after pass 10. Check for one pair of curved treads.
2. Check each PC near the path. Look in `log.txt` for `[DTD] Wear Tracks. Private ID` and `First nearby replay finished`. The private ID must differ from the game ID if both appear. If the log shows `(assumed)`, check that the tread pattern and scale match the tires. Record any `Wear Track display paused` message or Lua error.
3. Use one tread pattern for passes 10 to 14, a second for 15 to 19 and a third for 20. Keep the wheel spacing the same. Try a fourth pattern after pass 20. Save and reload at medium and heavy wear. Wait for replay. The fourth pattern should disappear on reload. Compare width, direction and bends. Check for artificial lines in the center or along the shoulders.
4. Overlapping treads can hide the count. On the host, open a copy of `savegameN/modSettings/DynamicTerrainDegradation.xml`. Check `trackFormat="2"`. For a tire cell that received each pass, count the rows in `wearTracks`. Each vertical bar separates two rows. The second number in each row is the tread pattern index. The log reports the number of cells.

| Dry grass test | Expected rows per tire cell | Original passes |
| --- | ---: | --- |
| Light | 1 | 10 |
| Medium | 6 | 10 through 15 |
| Heavy and further traffic | 11 | 10 through 20 |
| After one idle month | 11 | 10 through 20 |
| After two idle months | 6 | 15 through 20 |
| After three idle months | 1 | 20 |
| After four idle months | 0 | Original surface |

5. Move at least 110 m away. Drive elsewhere until ordinary tracks disappear. Return on foot. Check that the saved treads return only once. Stand still to check for extra darkening. Join with a guest and compare both PCs after sync. Drive with the guest and reconnect.
6. Leave the heavy strip unused. Check the table after each full month. Reload between months. The oldest pattern should disappear first. Check plant recovery after five months. In a separate copy, resume driving after two idle months. Five dry passes should bring the count from six back to eleven.
7. On fresh grass at constant 1.000 wetness, check for the first pair at pass 8, five pairs at 12 and nine at 16. Let the ground dry. Recovery should leave five pairs, then one, then none. Use the local wear stages on other surfaces.
8. Have an AI worker wear a separate strip outside a field with all players away. Return on foot and reload. Compare the result with a player run. Check that AI wheels leave field crops intact. If available, repeat on a dedicated server.
9. Paint a different texture across part of the strip. Check for gaps in the saved lines after reload. Load a copy of an older farm. Check the host log for `Wear Tracks loaded` with zero invalid records. Old paths should retain only the lines that the earlier build saved.

## Wet ground and darker tire marks

1. Start a player-hosted session on Pfälzerwald. Check the host log for `[DTD] Map mud` and `[DTD] Ground wetness`. Record the selected layer. Use one tractor with the same tires, speed and camera angle throughout the comparison.
2. Choose a level area outside fields. In dry conditions, paint two adjacent strips with the same dirt texture. Make **one pass** on the first strip. Take a screenshot with untouched soil beside the track. Leave the second strip unused. Make a separate established dirt path on grass. Leave another dry path as a control.
3. Wait for the host log to report at least 0.650 wetness. Make one pass on the second strip. Compare the new tread with the untouched dirt beside it. Look for darker grooves and more relief. Check for orange color, solid black bands and loss of tread detail. Rain changes the lighting, so compare contrast within each screenshot.
4. Drive along only one of the existing paths. Check for mud under traffic and look for `[DTD] Verified mud layer` after a material change. The unused control should keep its dirt texture. The game can make the whole scene look wet.
5. Drive on fresh grass. Use the same two tire lines. At constant 1.000 wetness and 0.60 softness, expect plants to clear at pass 4, mud in the tire lines at 8, a filled center at 12 and shoulders at 16. At 0.000 wetness, expect the same sequence at 4, 10, 15 and 20 with dirt. If wetness changes, use the [wear table](GUIDE.md#wet-ground-and-mud) as a guide.
6. Have a guest drive a new strip. Compare the path width and material on both PCs. Reconnect the guest while it is still wet. Check for the same ground after `[DTD] Guest sync complete`. Compare **new** marks after reconnecting. Fleeting Tracks can differ between PCs. Check both PCs for repeated pauses.
7. Paint a short section of the muddy road with gravel. Save and reload while wet. Check that mud remains elsewhere. Stop traffic and wait for wetness to reach 0.350 or lower. The active path should return to dirt in small batches. Check that the gravel remains. If two full months pass first, allow for normal recovery.
8. Leave the heavy path idle. Check the shoulders at month 2 and the center at month 3. At month 4, check for the original ground and removal of tire marks. At month 5, check for plant recovery. Use the last crossing as the start date.
9. Repeat on a map without suitable mud if available. Look for `[DTD] No suitable map mud`. Check for dirt paths and darker wet impressions. On each map, compare steering and wheel slip on natural and painted ground. Check that wet traffic does not paint fields, pavement or standing crops. Include an AI worker on a crop contract.

For a failure, keep both logs and the host wear XML. Record the map, wetness messages, pass count and who drove. Include screenshots of a single pass and the surrounding ground.

## Guest synchronization and frame times

1. Use copies of the same large farm for v0.3.0.0 and v0.3.0.16. Keep the same map, other mods, game speed, camera and graphics settings. Use the same ZIP on both PCs for each run.
2. Park all vehicles and stop AI workers. Record host frame times for one minute before the guest joins. Have the guest join near a worn path. Check frame times on both PCs during the join and for one minute after the last batch.
3. For v0.3.0.16, keep the host log entries `[DTD] Guest sync started` and `[DTD] Guest sync complete`. Record the time and PC for each visible pause. Check that the initial transfer ends and does not restart while the same guest stays connected.
4. Compare nearby vegetation and dirt on both PCs. After the transfer, check a distant road and drive across it. Compare the new tire marks. Repeat the join while the host drives and paints a different texture on part of an old road. Check that the replacement texture stays in place.
5. Disconnect during the transfer and reconnect. Check that the new transfer completes. If a third PC is available, have both guests join at the same time. Check that both receive changes.
6. Save, reload and advance five idle months. Verify plant and texture recovery, tire mark removal and preservation of the new landscaping.

## Ground cover and softness

1. Check each log for `[DTD] Registered ground cover`. Find a forest strip with decorative plants and a bush. Include one layer with a custom name on a second map. Cross the plant bases three times. Check that the fourth pass clears the plants under the tires. Nearby branches can still cover the path.
2. Compare fresh strips with known softness values. Use the [wear table](GUIDE.md#automatic-wear-and-recovery) for the dirt stages. At 0.40 expect 12, 18 and 24 passes. At 0.80 expect 8, 12 and 16. At zero on natural dirt expect 20, 30 and 40. Save after pass 26 on that strip. Reload and reconnect before you continue.
3. Compare new marks in the same light. Softer ground should show deeper marks. The opacity factor stays within 5% of the FS25 value. Check that grass at 0.60 matches v0.2.0.12. FS25 can suppress a mark.
4. Find decorative plants on a paved edge. The fourth pass can clear the plants. Check that the pavement stays intact and the tire marks retain the standard FS25 appearance. Leave the area idle for two months and check that the plants return.
5. Let an established forest path recover. Compare both PCs after each full month. Check the original texture and cleared marks at month four and the original plant types at month five.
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
4. Stop traffic for two months. Check that the shoulders and approximately half of the center plants recover. The remaining center plants should return at month three. Check the plants under the tire lines at month five.
5. Load a copy of a v0.2.0.14 save with an existing heavy road. Check that the load alone leaves plants intact. Cross the road along the old tire lines and check both PCs.
6. Repeat on firm natural soil at 0.00. Check the center at passes 30 and 40. Save after pass 45. Reload and check full shoulder clearance at pass 50.

## Decorative vegetation and upgrades

1. Back up the farm before the first save in format 9. Load a copy of a v0.2.0.13 save with a partially removed bush. Cross a worn square next to the remaining plant. Check both PCs. Repeat with a new bush for four passes.
2. Check a matching plant one square away, a diagonal plant, a second row, a different plant state and adjacent grass. Only the directly hit plant and matching edge neighbors should clear. Check recovery after two full idle months on a vegetation-only path.
3. Check plants before and after a guest reconnects. Check vehicle bending and visible foliage in FS25. Automated tests only check saved vegetation data.
4. Revisit old dirt paths with no traffic. Check their original textures after recovery. New road widths require actual axle traffic after the upgrade.

## Cleared ground and landscaping

1. Remove the plants from a strip of soft ground outside a field. Paint an adjacent strip with the same grass texture at 0.60. Leave a third strip untouched. Drive the same tire line across all three. Check for light dirt at ten passes on both PCs.
2. Stop traffic for two full months. Check that each strip returns to its previous surface. Check plant recovery after the third month. The cleared strip must remain free of plants.
3. Make separate paths with 3, 9, 10 and 20 passes. Paint half of each path with a different texture at 0.60. Save immediately and reload. Reconnect the guest. Check that the other halves still recover normally.
4. Drive nine times over the repainted halves. Check that the old dirt and vegetation do not return. The tenth new pass should apply light dirt. After recovery, verify the replacement texture on both PCs.
5. Repeat without saving. Repaint part of an established path with a hard surface and leave the game running for five months. Check that old plants and dirt do not return there. Compare frame rate and save time on a large farm with the previous build.

## Ground texture recovery

1. Use a fresh strip of wild grass. Include an edge where two ground textures meet. Record the original surface from a fixed camera position. If vegetation hides it, remove the plants on a separate copy of the save for the reference image.
2. Make 20 passes and stop. Compare the ground on the host and guest PCs after each full in-game month. Save and reload after month one. Have a guest reconnect during month two.
3. Check for recovered shoulders after two months and a recovered center after three. At month four the original texture should be visible under the tire lines with no plants on those lines. At month five verify vegetation recovery.
4. On a copy of the recovered save, remove only the plants. Compare the ground with the reference image. Check for a residual dirt stripe, lost natural dirt and damage to texture boundaries.
5. Repeat with a newly painted path. Replace part of it with gravel and cultivate another part. Check that recovery leaves those edits intact. Confirm that the log contains no texture verification warnings.

## Tire mark visibility

1. Use separate copies of the same save for v0.2.0.17 and v0.3.0.16. Use the same tires, camera position and lighting. Enable tire marks on both PCs. Install the same version on both PCs for each test.
2. Paint a fresh strip of dirt outside a field. Drive across it once before any other traffic. Compare the new marks on both PCs. Compare the dry tint and depth with the previous build. They should look similar. Compare the ground beside the tire lines. Repeat with a guest driving, then with an AI worker. Look for a subtle soil tint from the first pass. Report any strong orange cast or sudden color changes. Check each log for `[DTD] Tread colors loaded` or `[DTD] No map dirt RGB`.
3. Compare separate strips after 1, 2, 3, 4, 10, 15 and 20 passes. Use low side lighting to inspect the tread relief. Check that dry tread depth follows the same progression as v0.2.0.17. Overlapping marks can affect visibility. At 0.60 the mod preserves FS25 opacity.
4. Check whether new impressions follow the soil as dirt appears. Record separately whether old marks change color. Repeat on a custom map and after a guest reconnects. Check that roads and crop fields retain their usual tire marks.
5. Leave a strip with only one pass idle for two months. Confirm that the marks clear without changes to the plants or texture. Repaint another strip, then drive over it again. Check for first-pass depth on the new soft surface.
6. Compare frame rate and network delay with the previous build while several vehicles cross fresh grass. The host sends softness with tread counts. Check both logs for errors.

## Tire mark removal

1. Enable tire tracks on both PCs. Make two adjacent paths with 20 passes each. Confirm that old impressions are visible on both PCs. Park away from the paths. Keep the session open without driving or reloading.
2. Advance one month at a time. Inspect the same section after each month. At month four, check for the original ground texture with no old tire impressions. Vegetation should return one month later. Check both logs for `[DTD] Tire track removal unavailable`.
3. Repeat with new traffic on only one path just before month four. Check that the active path keeps its new marks. Inspect the boundary for gaps and remaining segments. Check for unintended changes on a nearby field.
4. Repeat with a single time skip past month five. Check that the original texture and vegetation return and that no old impressions remain.

## Wear, recovery and multiplayer

| Test | Procedure | Expected result |
| --- | --- | --- |
| Controls | Check game settings and key bindings on both PCs. | The mod adds no settings or controls. |
| Ground | Cross hard surfaces, bare tilled soil, a wooded verge and a field edge. | Eligible natural ground can develop paths. Pavement and fields retain their textures. |
| Field protection | Cross mature wheat and planted grass with care tires. Repeat with ordinary tires and crop destruction disabled. | Neither test adds crop damage. |
| Recovery | Stop at 4, 10, 15 and 20 passes on separate strips of wild grass. Advance time. | Each strip stays unchanged for one month, then loses one stage each month. On the busiest strip, verify shoulder, center, tire line and plant recovery on both PCs. |
| Partial recovery | Save an established path after 2.5 idle months. Reload and wait half a month. Drive over the same path five times. | The center recovers at three months. Five passes fill the center and restart the timer. |
| Field recovery | Damage planted grass and wheat manually. Send AI over both. Replant part of the wheat with another crop. | Unchanged grass and wheat recover after one and three months respectively. AI passes do not delay recovery. The new crop remains intact. |
| Guest and late join | Have a guest drive far from the host. Change farms and tractors. Reconnect after more driving. | Compare vegetation, dirt and tire marks on both PCs. |
| Save and load | Save after three passes on wild grass. Restart and make one more pass. | The fourth pass clears the grass. |
| Upgrade | Load backup saves from earlier versions with different settings. Save and reload. | Wear history persists. Paths without saved softness keep the baseline rate. New paths use the original surface softness. |

Repeat on the intended map. For each failure, record the map, FS25 version, driver, vehicle, tires and first failed step. Keep both logs and a save from before the failure.
