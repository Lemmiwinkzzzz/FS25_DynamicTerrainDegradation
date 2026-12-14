# Player-hosted acceptance tests

Use an isolated save. Start with a base map, two ordinary tractors and only Dynamic Terrain Degradation enabled. Take screenshots from both PCs at matching locations. Distinguish short-lived tire graphics from vegetation actually being removed. Check the ground after moving the vehicle away.

| Test | Procedure | Expected result |
| --- | --- | --- |
| Guest driving | Host stays on foot. Set Wear Passes to 1. Guest crosses untouched wild grass. | Both PCs see the same vegetation clear. |
| Two farms | Drive simultaneously on different farms, then swap tractors. | Both drivers continue making trails. |
| Distance | Leave the host far from a guest, then drive to the guest's location. | The host sees changes made out of view. |
| Repeated traffic | Set Wear Passes to 4. Drive the same line with at least 7 seconds between passes. | Vegetation clears around 4 passes. On suitable ground, dirt progresses around 10, 15 and 20. |
| Ground safety | Cross asphalt, concrete, gravel, bare cultivated soil, a field edge and a wooded verge. | Hard surfaces stay intact. Supported decorative vegetation on soft ground wears. |
| Default settings | Open Game Settings on both PCs with a fresh save. Enable FS25 crop destruction. Drive the same line through grass and mature wheat four times with ordinary tires, waiting at least 7 seconds between passes. | Both menus show only Wear Passes (4) and Trail Recovery Time (3 months). Only the host can edit them. Both surfaces wear on the fourth pass without selecting a mode. |
| Mod rename | Replace the previous ZIP on both PCs. Open a backup from 0.1.2.1 with the renamed mod selected, change a setting, save and reload. | Existing wear and protected areas carry over. The new XML stores the changed setting. The previous XML stays untouched. |
| Upgrade | Load backups from both 0.1.0.0 modes and from 0.1.1.0 with different pass counts. Check settings, trails and protected areas. Save and rejoin. | Wear Passes matches the old off-field value. Recovery time, existing wear and zones persist. Tread enhancement follows the game’s graphics settings. |
| Gradual fields | Enable FS25 crop damage. Set Wear Passes to 3. Try mature wheat, cut stubble, planted grass, narrow care tires and another farm's crop. | Eligible standing crops and planted grass wear gradually. Stubble follows the game. Care tires spare standing crops. No dirt is painted over planted grass. |
| Protected area | As host draw, name, change, undo and save a boundary. Have a guest cross the line. | No new mod edits inside. Check rotation, zoom and that entering nearby vehicles still works after closing the editor. |
| Late join | Make a dirt path before inviting a guest. Disconnect and reconnect a second time after more driving. | Compare dirt, vegetation, tread visibility and read-only menu values. |
| Persistence | Save after two passes at a threshold of three. Restart FS25. Wait 7 seconds and make the third pass. | History, options and zones persist. The third pass clears grass. |
| Recovery | Set Trail Recovery Time to one day. Leave two worn paths unused, rework one into a field, and advance a full day. Replant a damaged crop with another type and advance three months. | Only unchanged patches recover. New field work and the replacement crop remain untouched. |
| Compatibility | Repeat on the intended mod map and with any decorative foliage and ground texture extensions. | Check the layer counts and dirt index in the log and compare the same routes. |

If anything differs, record the first failing row, whether the host or guest drove, vehicle and tire choice, game version, map, settings and the relevant sections of both logs. Keep the save before the failing step when possible.
