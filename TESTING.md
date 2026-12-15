# Player-hosted tests for 0.2.0.13

Use a backup save on a base game map. Install the same mod ZIP on both PCs. Disable other mods. Allow at least seven seconds between passes by the same tractor. Move the tractor away before you compare the ground on both PCs.

Unless a test specifies another surface, use fresh grass with 0.60 softness for the listed pass counts. Older paths retain their previous wear rate.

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

## Dirt visibility and local soil

1. Start on untouched wild grass. Use the same tire line on each pass. Check for vegetation loss on pass four, then visible dirt on passes 10, 15 and 20. Check the host log for the selected layer and the first verified change.
2. Cross from plain grass to a patch with exposed natural soil. Compare the two ends at equal pass counts. Wear should favor the soil under each tire. Where no soil qualifies, check that wear uses the map's dirt. Check for abrupt changes and square patches with the plants hidden on a copy of the save.
3. Repeat on a custom map with a combined dirt layer. Check the guest view before and after reconnecting. A road or gravel verge beside the path must not supply the wear texture.
4. If no dirt appears after 10 passes, record the map name, route and all `[DTD]` log lines from the host. Check whether the mod selected a base and whether the game returned the requested weights.

## Cleared ground and landscaping

1. Remove the plants from a strip of soft ground outside a field. Paint an adjacent strip with the same grass texture at 0.60. Leave a third strip untouched. Drive the same tire line across all three. Check for light dirt at ten passes on both PCs.
2. Stop traffic for two full months. Check that each strip returns to its previous surface. The cleared strip must remain free of plants.
3. Make separate paths with 3, 9, 10 and 20 passes. Paint half of each path with a different texture at 0.60. Save immediately and reload. Reconnect the guest. Check that the other halves still recover normally.
4. Drive nine times over the repainted halves. Check that the old dirt and vegetation do not return. The tenth new pass should apply light dirt. After recovery, verify the replacement texture on both PCs.
5. Repeat without saving. Repaint part of an established path with a hard surface and leave the game running for four months. Check that old plants and dirt do not return there. Compare frame rate and save time on a large farm with the previous build.

## Ground texture recovery

1. Use a fresh strip of wild grass. Include an edge where two ground textures meet. Record the original surface from a fixed camera position. If vegetation hides it, remove the plants on a separate copy of the save for the reference image.
2. Make 20 passes and stop. Compare the ground on the host and guest PCs after each full in-game month. Save and reload after month one. Have a guest reconnect during month two.
3. Check for moderate dirt after one month and light dirt after two. At month three the original texture should be visible without vegetation. At month four verify vegetation recovery.
4. On a copy of the recovered save, remove only the plants. Compare the ground with the reference image. Check for a residual dirt stripe, lost natural dirt and damage to texture boundaries.
5. Repeat with a newly painted path. Replace part of it with gravel and cultivate another part. Check that recovery leaves those edits intact. Confirm that the log contains no texture verification warnings.

## First-pass tire marks

1. Use separate copies of the same save for v0.2.0.12 and v0.2.0.13. Use the same tires, camera position and lighting. Enable tire marks on both PCs. Install the same version on both PCs for each test.
2. Drive once across fresh grass and onto bare soft soil. Compare the first impressions on both PCs. Repeat with a guest driving, then with an AI worker. Look for a subtle soil tint from the first pass. Report any strong orange cast or sudden color changes. Check each log for `[DTD] Tread colors loaded` or `[DTD] No map dirt RGB`.
3. Compare separate strips after 1, 2, 3, 4, 10, 15 and 20 passes. Use low side lighting to inspect the tread relief. New impressions should become shallower. Overlapping marks can affect visibility. At 0.60 the mod preserves FS25 opacity.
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
| Recovery | Stop at 4, 10, 15 and 20 passes on separate strips of wild grass. Advance time. | Each strip loses one stage per month. On the busiest strip, verify moderate dirt, light dirt, bare ground and then vegetation on both PCs. |
| Partial recovery | Save an established path after 1.5 idle months. Reload and wait half a month. Drive over the same path five times. | The path fades to light dirt at two months. Five passes restore moderate dirt and restart the timer. |
| Field recovery | Damage planted grass and wheat manually. Send AI over both. Replant part of the wheat with another crop. | Unchanged grass and wheat recover after one and three months respectively. AI passes do not delay recovery. The new crop remains intact. |
| Guest and late join | Have a guest drive far from the host. Change farms and tractors. Reconnect after more driving. | Compare vegetation, dirt and tire marks on both PCs. |
| Save and load | Save after three passes on wild grass. Restart and make one more pass. | The fourth pass clears the grass. |
| Upgrade | Load backup saves from earlier versions with different settings. Save and reload. | Wear history persists. Old paths keep the baseline rate. New paths use the original surface softness. |

Repeat on the intended map. For each failure, record the map, FS25 version, driver, vehicle, tires and first failed step. Keep both logs and a save from before the failure.
