# CloudeMap

> **AI disclaimer:** CloudeMap's code, its icon and this README were written with an AI
> assistant (Claude, by Anthropic), directed, tested and reviewed in game by a human. Expect the
> occasional rough edge; use it at your own risk.

A lightweight, seamless world map for WoW Forever (Interface 16001). One window, every zone of a
continent stitched together, zoomable from the whole world down to street level.

CloudeMap started as a personal addon, made to fit the way I like to play. It has grown into
something I'm happy to share with the WoW community, so here it is. It's still mainly my own
project: features and fixes follow what I need in game, but feedback is welcome.

**Inspired by Carbonite.** Thanks to its developers. No Carbonite code was reused; CloudeMap is
written from scratch.

Version 0.23.1 · SavedVariables: CloudeMapCharDB (per character; CloudeMapDB is the account-wide
starting point for characters that have none yet)

---

## Features

### Map
- Whole continents as one seamless map; pan and zoom across zone borders.
- Two modes: **parchment** (zone art) and **satellite** (minimap terrain, including Zephras Isle and
  WoW Forever's new areas). Both show the pins of the same zones.
- Settings are saved per character.
- Map art is smoothed when zoomed out and not snapped to screen pixels, so it doesn't shimmer
  while you pan and zoom.
- Zone names show from zoom x2.5 to x10.
- The zone under the pointer and your own zone are shown in full detail.
- Cities take priority over the surrounding zone. The Undercity, under Tirisfal's ground, shows only
  while you're in it or the pointer is on it.
- Unexplored areas shown dimmed.
- **Caves and insides** (satellite view): caves, mines, crypts, basements and buildings' insides
  are drawn as the game's minimap draws them, over the satellite terrain with the surface dimmed.
  A cave or basement shows while you're in it or the pointer is over it; a building's inside
  (Stormwind's, Orgrimmar's and every town's, each building whole, all its rooms joined through
  their doorways, as the minimap shows it) only while you're in it. You count as inside only
  where its floor is actually drawn. Where places overlap (a building over its cellar, a dungeon's
  halls beside a cave), the game's room name in the minimap's zone text picks the one you're in;
  without one, a building's inside comes before its cellar. Ironforge and the Undercity show their
  halls while you're on the city's map or the pointer rests on one of them. Switch: Options → Looks.

### Window
- Move, resize, set opacity; position and size are remembered. Below full opacity the window is
  drawn as one image and then made see-through, so the map's layers don't show through each other.
- The map itself stops at the screen's edges; the thin bezel and the title bar may go past them.
- Big window button (or double-click the title bar): switches between normal and big size, each
  remembering its own size and position. Big starts centred at about 88% of the screen and is drawn
  on top of everything else (its menus above it).
- **Click through** (the pointer button in the title bar): clicks and the mouse wheel go through the
  map to the game world, so a target behind it can be clicked; the title bar and the map's buttons
  still work. Saved per character.
- Frame fades out when the pointer leaves, like Carbonite; map and text stay (can be switched off).
- Two looks: flat and dark, or **vanilla style** (the game's own border, buttons, menus and
  sliders, drawn small to fit the window).
- Title bar: your zone, its level range, your subzone and your position.
- Pointer readout: zone, level range, the subzone there (explored areas, as the game's map names
  them), position and distance from you in yards.
- Level ranges coloured by faction: green yours, orange contested, red enemy.
- Zoom level shown while zooming: x1 is the whole world, the wheel steps through round figures (x1.5, x2, x3 … x24, x32 …),
  up to about x650 in the normal-size window, close to the minimap's nearest zoom (the closest
  zoom is the same detail at any window size, so a bigger window shows a lower figure for it).
- Toolbar: Options, Favorites, all pins on/off, parchment/satellite, Follow, plus Gathering,
  Dungeon Journal and BG when available. The buttons show when the pointer comes near them (or always:
  Options → Looks). **Right-drag** a button to move it; the order is kept, with an order of its
  own while the Dungeon Journal's or a battleground's map is shown.
- Options: **Looks** (window opacity, pin, party pin, player marker and GatherMate pin sizes,
  vanilla style with round minimap-style toolbar buttons, frame fade, parchment "reveal all"
  from zoom x2.5 with "zones and cities" for the cities' maps too, caves and insides, always show the buttons) and **Pins** each open their own
  list right beside the menu (one at a time, a second click closes it), plus **Quests: all /
  tracked** (a click steps between them), the update cap, Dungeon Journal sync and, last, a
  **Shortcut** to open and close the map and a **Big map shortcut** (left click, then press a key;
  right click clears it; they don't change your game key bindings). The big map shortcut switches
  an open small map to the big one and back, or opens the big map when none is open and closes it
  again. A click anywhere else closes the menu.
- **Favorites:** the star left of an entry (pin types, Looks switches and sliders, Quests, update
  cap, Dungeon Journal sync) puts it in the Favorites list, its own button on the map, where it
  works the same, sliders included. Right-drag an entry in the list to change the order.
- A list taller than the screen scrolls with the mouse wheel.
- Where zones overlap, the one under the pointer (or yours) is drawn on top, and WoW Forever's new
  zones go under the original ones.
- Minimap button to show/hide the map.

### You and your group
- Player arrow, always on top, with its own size slider.
- Follow mode keeps the map centred on you.
- Party and raid members in class colours, the same size at every zoom (own size slider in Options).
- Death marker at your corpse.

### Pins
- Flight masters, dungeons and raids (shown at every zoom), battleground entrances (your
  faction's: Warsong Gulch, Arathi Basin, Alterac Valley), trainers, innkeepers, mailboxes,
  auctioneers, bankers, anvils and forges, zone links.
- The game's map pin: Ctrl+right click to set or remove. It stays the same size at every zoom,
  like party members.
- Quest markers and quest areas (all quests with others dimmed, or tracked only). The markers are
  CloudeMap's own buttons drawn with the game's art; a click tracks the quest.
- Ley lines (Alliance) and elemental convergences (Horde) for the Skyborne racial: about 700 of
  each, from Skyborne Leyline & Convergence Marker's list (places seen in play by its users, and
  Wowhead's).
- Every category has its own toggle; one switch (and the eye button on the map) turns all pins off
  and back on.
- Pin size adjustable overall, and each type (other addons' too) has its own **size and opacity**:
  the + by its entry in the Pins list opens its sliders right there. Pins grow as you zoom in,
  up to 40 px (times the size sliders).

### Drawing
- The pencil button opens a row of drawing tools above the map's buttons: **freehand** (hold the
  left button), **straight lines** (a click per corner, Shift for 45° steps, right click or the
  first corner ends it), an **eraser** that cuts strokes where it passes, a **colour picker**
  (saturation/brightness square, hue and opacity bars, hex, a palette and the last 8 colours),
  **width**, **undo**, **clear** (two clicks), **show/hide**.
- **Saved drawings:** keep what is on the map under a name; load it in place of the drawing (Shift:
  added to it), Ctrl+click deletes a save.
- While a tool is on, the right button held pans the map and the wheel zooms. Each character has its
  own drawing, each stroke against its continent; saved drawings, colour and width are shared by
  all your characters. Drawings cost nothing while nothing is drawn.

### Group pings
- **Left Alt + left click** pings a spot for your party or raid; group members with CloudeMap see
  it, with the map ping sound. **Left Alt + right click** also posts a chat line with who pinged
  where.
- Drawn like the minimap ping (the game's own ping pictures), at the minimap's size at any zoom.
- A ping outside the part of the map in view shows at the window's edge, pointing towards it.
- A ping within your minimap is also placed on your minimap. Minimap pings are not shown on this
  map: the game doesn't let addons listen for them.
- Pings have no settings. Known issue: with Chattynator installed, pings may not arrive.

### Battlegrounds
- BG button appears inside a battleground and shows its map with landmarks and your team.

### Performance
- Redraws only what changed; panning is cheap.
- Large pin sets load over several frames.
- Optional update cap (Options): 60 or 30 map updates per second.
- Group members' pins move on their own without redrawing the map; reads of other addons that find
  nothing new cost no redraw.
- Self-contained: no other addon's or Blizzard's functions are hooked or changed; other addons are
  only read.

## Addon compatibility

All of these are optional and detected automatically. Their pins are listed under
**Options → Pins → Addons**, each with its own toggle.

| Addon | What CloudeMap does with it |
|---|---|
| **Questie** | Quest giver, available quest and objective pins, and NPCs' walking paths (own toggle, the NPC's tooltip on hover, drawn for the same zones and zooms as the pins). |
| **HandyNotes** | Pins from every plugin, one toggle per plugin. |
| **GatherMate2** | Gathering nodes, one toggle per node type, own size slider. The **Gathering** button lists every resource of the types switched on (each herb, each ore), one tick each (several IDs of one name together), in columns. Right-click a node for GatherMate's menu: delete it, or add it to TomTom. |
| **RareScanner** | Rares, their possible spots (sized like RareScanner's own) and guide steps, each with its own toggle; its tooltip stays while hovered. Its icon styles too (the newer one-sheet icons). |
| **Spy** | Nearby enemy players as red dots at your exact position when last seen (kill on sight brighter, inactive dimmed), its fight markers, and enemies reported by other Spy users. Follows Spy's own timeouts and options. |
| **ForeverDungeonJournal** | Its dungeon maps drawn by CloudeMap itself (both windows can show them at once): floors, bosses with portraits, entrances, ladders between floors, quest spots; fitted to the window, wheel zoom and drag, dungeon picker; switched on automatically inside a dungeon (in Dire Maul's corridors: the wing picked last on the journal's map, else East). Optional sync (Options): a dungeon or floor picked in one window is shown in the other. Its "Show on Map" X marker (left click targets and marks, right click removes) and dungeon entrance pins on the world map. |
| **HereBeDragons-Pins** | World map icons from any addon that uses this library, one entry per addon (told by its name, its files or its frames' names) in **Addons → Other addons**; ones that can't be told are "Unknown addon 1, 2 …". Layered icons (ring, disc, picture, a count) are drawn as the addon draws them, with its opacity and tooltip. Some addons put their pins there only while the game's world map is open. |
| **Other addons' map pins** | Waypoints set through the game's map pin show up too. |

Other addons can add their own pin categories through `_G.CloudeMap`, and plugins can draw on
the map itself through `CloudeMap.Map` (map position, conversions, redraw, click and status
callbacks, and a queue for what the game refuses during a fight; documented in Plugins.lua). A
plugin can take over an addon's HereBeDragons pins and draw them itself (`Map.Claim`), and place
its pins by the zoom just before they're drawn. Categories can set a minimum and a
maximum on-screen size, so their pins stay visible zoomed right out and don't swell up close.

## Slash commands

`/cmap` or `/cloudemap`

| Command | What it does |
|---|---|
| *(none)* | show / hide the window |
| `help` | list the commands in chat |
| `show`, `hide` | show or hide the window |
| `me` | back to the hero, Follow on |
| `follow` | toggle Follow |
| `map`, `sat`, `mode` | parchment map, satellite, or toggle |
| `quests dim` / `quests tracked` | quest area mode |
| `reset` | reset the window position and size |
| `status`, `debug` | status report in a copy window |
| `pins` | the pins near the pointer: their type and the picture they were given |
| `where` | what is under the middle of the view |
| `prof` | start / stop the profiler (report in a copy window) |
| `fade` | 3 s log of zone uncovering (diagnostics) |

## Credits

- Unexplored-area data: OpenMap contributors (MIT, see `Reveal.LICENSE.txt`).
- Caves and insides: made with OpenMap's tools for reading the game's files (MIT, see
  `CaveData.LICENSE.txt`); the pictures are the game's own minimap art.
- Ley line and convergence positions: Skyborne Leyline & Convergence Marker by tr0tsky
  (MIT, curseforge.com/wow/addons/sllcm, see `Leylines.LICENSE.txt`).

## Copyleft

CloudeMap is free software: you can redistribute it and/or modify it under the terms of the
GNU General Public License as published by the Free Software Foundation, either version 3 of
the License, or (at your option) any later version. Any copy or modified version you
distribute must stay under the same license, with its source available.

CloudeMap is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without
even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the GNU
General Public License for more details: <https://www.gnu.org/licenses/gpl-3.0.html>.

Bundled third-party data keeps its own license (see Credits). World of Warcraft and its art are
trademarks and property of Blizzard Entertainment; CloudeMap is not affiliated with or endorsed
by Blizzard.
