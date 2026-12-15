# Player-hosted tests for 0.2.0.3

Use a backup save on a base game map. Install the same mod ZIP on both PCs. Disable other mods. Allow at least seven seconds between passes by the same tractor. Move the tractor away before you compare the ground on both PCs.

## AI workers and contract safety

1. Select a harvest contract. Enable crop destruction. Save before the first pass. Run the same route with and without the mod from separate copies of this save. Let AI wheels and a trailer cross standing crops during turns. Check that only the header removes crops. Compare the delivered quantities and contract completion.
2. Drive an AI mower over planted grass with the mower raised. Check the grass after repeated passes. Lower the mower and verify that it still cuts. Repeat with and without a player in the cab.
3. Drive over standing wheat three times with ordinary tires. Let an AI worker drive over the same strip. Take control as soon as the wheels clear it. The crop must remain intact until the fourth manual pass. Repeat with a guest driver, a trailer and planted grass.
4. Route AI and player vehicles across the same wild grass. Check for vegetation loss at four passes and dirt at 10, 15 and 20 passes. Check that FS25 tire impressions still appear on suitable field soil with tire tracks enabled.

## Ground texture recovery

1. Use a fresh strip of wild grass. Include an edge where two ground textures meet. Record the original surface from a fixed camera position. If vegetation hides it, remove the plants on a separate copy of the save for the reference image.
2. Make 20 passes and stop. Compare the ground on the host and guest PCs after each full in-game month. Save and reload after month one. Have a guest reconnect during month two.
3. Check for moderate dirt after one month and light dirt after two. At month three the original texture should be visible without vegetation. At month four verify vegetation recovery.
4. On a copy of the recovered save, remove only the plants. Compare the ground with the reference image. Check for a residual dirt stripe, lost natural dirt and damage to texture boundaries.
5. Repeat with a newly painted path. Replace part of it with gravel and cultivate another part. Check that recovery leaves those edits intact. Confirm that the log contains no texture verification warnings.

## Wear, recovery and multiplayer

| Test | Procedure | Expected result |
| --- | --- | --- |
| Controls | Check game settings and key bindings on both PCs. | The mod adds no settings or controls. |
| Ground | Cross hard surfaces, bare tilled soil, a wooded verge and a field edge. | Only suitable soft surfaces develop dirt paths. |
| Field protection | Cross mature wheat and planted grass with care tires. Repeat with ordinary tires and crop destruction disabled. | Neither test adds crop damage. |
| Recovery | Stop at 4, 10, 15 and 20 passes on separate strips of wild grass. Advance time. | Each strip loses one stage per month. On the busiest strip, verify moderate dirt, light dirt, bare ground and then vegetation on both PCs. |
| Partial recovery | Save an established path after 1.5 idle months. Reload and wait half a month. Drive over the same path five times. | The path fades to light dirt at two months. Five passes restore moderate dirt and restart the timer. |
| Field recovery | Damage planted grass and wheat manually. Send AI over both. Replant part of the wheat with another crop. | Unchanged grass and wheat recover after one and three months respectively. AI passes do not delay recovery. The new crop remains intact. |
| Guest and late join | Have a guest drive far from the host. Change farms and tractors. Reconnect after more driving. | Compare vegetation, dirt and tire marks on both PCs. |
| Save and load | Save after three passes on wild grass. Restart and make one more pass. | The fourth pass clears the grass. |
| Upgrade | Load backup saves from earlier versions with different settings. Save and reload. | Wear history persists. The same wear and recovery rules apply on all eligible ground. |

Repeat on the intended map. For each failure, record the map, FS25 version, driver, vehicle, tires and first failed step. Keep both logs and a save from before the failure.
