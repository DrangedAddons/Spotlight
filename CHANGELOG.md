# Changelog

## 0.5.0

- **Several spotlights.** Up to 8, each with its own slots, name, lock, layouts and switches. The settings window lists them, with New, Copy and Delete.
- **Load conditions** per spotlight: group (solo, party, raid), place (open world, dungeon, raid instance, battleground) and combat (always, only in combat, only out of combat). They replace the three Show while... settings.
- Each spotlight has its own drag bar and hover tab, labelled with its name. The tab's click unlocks that spotlight only; right-click opens the settings on it.
- `/spotlight lock` and `/spotlight unlock` do all of them.
- The settings window has three columns: the spotlights, the selected one's switches and load conditions, and its layout.
- **NPC colours.** On frames built by EllesmereUI, an NPC's bar was the warrior colour, since the game gives nearly every NPC that class. It's now coloured by how the NPC stands to you: red for hostile, yellow for neutral, green for friendly, grey once another group has tagged it. The colours are the ones picked under Enemy Colors in EllesmereUI's Unit Frames, or the game's own. Players keep their class colour.
- **Boss** and **Boss's Target** on the slot menu, each listing 1 to 10. A slot that showed "Boss 1 Target" before is now "Boss 1's Target". The lists name who is in each one where the game says: "Boss 1 (Chillhowl)", "Tank 2 (Aldric)'s Target".
- **Unlock tab** setting per layout: above, below or beside the grid, at either corner or the centre.
- The drag bar of an unlocked spotlight is exactly as wide as its grid. On a narrow grid the Settings and Lock buttons move under the name.
- Your existing spotlight carries over as "Spotlight 1".

## 0.4.0

- **A layout for each group size.** Party, 10, 15, 20, 25, 30 and 40 Man each keep their own position, columns, rows, slot order, spacing and frame size. In a raid the size comes from EllesmereUI, so Spotlight switches when its raid frames do.
- A size you haven't used yet starts as a copy of the layout you were using, with the frame size EllesmereUI uses there.
- The **Layout** dropdown in the settings picks which size to set up. Picking one that isn't in use unlocks the grid and shows it.
- **Copy from** takes a frame size from EllesmereUI's party frames, its raid sizes, or its player, target and target of target frames, or a whole layout from another group size.
- Frame width and height now apply to frames built by EllesmereUI too.
- A tab above the grid's top-left corner shows when you hover it while the grid is locked. Click to unlock, right-click for settings. The unlocked bar has a Settings button.
- **Show while solo**, **in a party** and **in a raid**, each its own setting.

## 0.3.0

- **Columns** and **Rows** settings replace the frame count and frames per line.
- Up to 20 frames, from 15.
- "Grow" is now **Slot order**: across each row, or down each column.

## 0.2.0

- With EllesmereUI's Raid & Party Frames running, they build the frames: the same look, buffs and debuffs, click targeting, right-click menu, tooltips and HoverCast as a raid frame. Without them, or with "Use EllesmereUI's raid frames" off, Spotlight draws its own.
- The slot picker is a menu that opens under the frame, in place of a window.
- New menu rows: **Player**, **Player's Target** and **Player's Pet** list your group; **Tank** and **Healer** list three of each and their targets.
- A slot with nobody in it can show a labelled box.

## 0.1.0

- First version: a grid of frames for picked units, a picker and a settings window.
