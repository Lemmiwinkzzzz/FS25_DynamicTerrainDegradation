# Player-hosted tests for 0.2.0.0

Use a backup save on a base game map. Install the same mod ZIP on both PCs. Disable other mods. Allow at least seven seconds between passes by the same tractor. Move the tractor away before you compare the ground on both PCs.

## AI workers and contract safety

1. Select a harvest contract. Enable crop destruction. Save before the first pass. Run the same route with and without the mod from separate copies of this save. Let AI wheels and a trailer cross standing crops during turns. Check that only the header removes crops. Compare the delivered quantities and contract completion.
2. Drive an AI mower over planted grass with the mower raised. Check the grass after repeated passes. Lower the mower and verify that it still cuts. Repeat with and without a player in the cab.
3. Drive over standing wheat three times with ordinary tires. Let an AI worker drive over the same strip. Take control as soon as the wheels clear it. The crop must remain intact until the fourth manual pass. Repeat with a guest driver, a trailer and planted grass.
4. Route AI and player vehicles across the same wild grass. Check for vegetation loss at four passes and dirt at 10, 15 and 20 passes. Check that FS25 tire impressions still appear on suitable field soil with tire tracks enabled.

## Wear, recovery and multiplayer

| Test | Procedure | Expected result |
| --- | --- | --- |
| Controls | Open game settings on both PCs. Press Ctrl + Shift + M on foot. | No mod settings appear. Only the host can open the area editor. |
| Protection | Draw, name, edit and save a boundary. Drive across it with a guest and an AI worker. | No new mod changes occur inside the boundary. Check camera controls and vehicle entry after closing the editor. |
| Ground | Cross hard surfaces, bare tilled soil, a wooded verge and a field edge. | Only suitable soft surfaces develop dirt paths. |
| Field protection | Cross mature wheat and planted grass with care tires. Repeat with ordinary tires and crop destruction disabled. | Neither test adds crop damage. |
| Recovery | Stop at 4, 10, 15 and 20 passes on separate strips of wild grass. Advance time. | Each strip recovers after 1, 2, 3 and 4 in-game months respectively. Further traffic resets that strip's timer. |
| Field recovery | Damage planted grass and wheat manually. Send AI over both. Replant part of the wheat with another crop. | Unchanged grass and wheat recover after one and three months respectively. AI passes do not delay recovery. The new crop remains intact. |
| Guest and late join | Have a guest drive far from the host. Change farms and tractors. Reconnect after more driving. | Compare vegetation, dirt and tire marks on both PCs. |
| Save and load | Save after three passes on wild grass. Restart and make one more pass. | The fourth pass clears the grass. Protected areas remain in place. |
| Upgrade | Load backup saves from earlier versions with different settings. Save and reload. | Wear history and protected areas persist. The fixed wear and recovery values apply. |

Repeat on the intended map. For each failure, record the map, FS25 version, driver, vehicle, tires and first failed step. Keep both logs and a save from before the failure.
