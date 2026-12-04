# Builds CloudeMap's CaveData.lua from the game's own files: every cave, mine and other underground
# place on the two continents as the game's minimap draws it inside, the underground cities
# (Ironforge, the Undercity), and with --basements the underground rooms of other buildings.
#
# It uses OpenMap's reader (github.com/openmap-world/openmap, MIT: tools/map-caves/wmo.py and
# tools/casc/casc.py) and its way of placing the pictures (tools/map-caves/minimap.py). Unlike
# OpenMap's own list it keeps the caves Blizzard drew a cave map for (OpenMap shows those maps
# instead; CloudeMap's satellite view wants the minimap's pictures for them too).
#
# usage (from anywhere; the game's files are read from its install, its tables from wago.tools):
#   OPENMAP_WOW="<the WoW Forever folder: the one with .build.info and Data/>" \
#   python3 -P gen_caves.py <OpenMap clone> [--basements] [--interiors]
#   --interiors: every other building's inside too (houses, inns, the cities' buildings), as the
#   minimap draws it while you're in it; CloudeMap shows those only while you are inside
# It writes next to itself: CaveData.lua, and cave-cache/ (downloads kept for the next run; can go).
#
# needs: python3 with numpy and pillow (pip install numpy pillow)
import math, os, sys

if len(sys.argv) < 2:
    sys.exit("usage: OPENMAP_WOW=<WoW Forever folder> python3 -P gen_caves.py <OpenMap clone> [--basements]")
HERE = os.path.dirname(os.path.abspath(__file__))
OM = os.path.expanduser(sys.argv[1])
CACHE = os.path.join(HERE, "cave-cache")
OUT = os.path.join(HERE, "CaveData.lua")
BASEMENTS = "--basements" in sys.argv[2:]
INTERIORS = "--interiors" in sys.argv[2:]
sys.path.insert(0, os.path.join(OM, "tools", "map-caves"))
from wmo import World, BUILD, cave_kind, chunks, INTERIOR      # noqa: E402
import struct                                                  # noqa: E402

GRID = 16                         # a picture's floor mask: GRID x GRID cells
ALPHA = 0.25                      # a pixel this opaque is floor
SHARE = 0.3                       # a cell is floor when this much of it is
SPLIT = 150                       # yards: a building bigger than this has its insides apart (a city's WMO)
MEND = {215101}                   # pictures CloudeMap draws from its own mended copy (Gfx/CaveMend)
CITIES = ("1453", "1454", "1455", "1456", "1457", "1458")
UNDERGROUND = {"1455": "Ironforge", "1458": "Undercity"}
CITY_SHARE = 2 / 3                # how much of a WMO's box lies in an underground city's box for it to be the city

if not os.environ.get("OPENMAP_WOW"):
    print("OPENMAP_WOW is not set: the game's files will be fetched from wago.tools instead (thousands, slowly)")
world = World(CACHE)
print(len(world.placed), "WMOs placed,", len(world.roots), "kinds")


def buildings(p, groups):
    """a WMO's inside groups (with pictures) in sets that are one building: the inside groups joined
    through portals (doorways between rooms; a portal to an outside group doesn't join)"""
    root = world.roots.get(p["fid"])
    rows = root["groups"] if root else []
    # (a group bigger than SPLIT is a street or a cavern, not a room: Orgrimmar's valley is inside
    # groups, and through it every building in the city would be one; such a group joins nothing)
    inside = {g for g, (f, b) in enumerate(rows)
              if f & INTERIOR and max(b[3] - b[0], b[4] - b[1]) * p["scale"] <= SPLIT}
    parent = {g: g for g in inside}

    def find(g):
        while parent[g] != g:
            parent[g] = parent[parent[g]]
            g = parent[g]
        return g
    try:
        rc = dict(chunks(world.read(p["fid"]) or b""))
    except Exception:
        rc = {}
    mopr = rc.get("MOPR", b"")
    # each portal is listed once from each side, naming the group across it
    by_portal = {}
    for k in range(len(mopr) // 8):
        portal, group, _side = struct.unpack_from("<HHh", mopr, k * 8)
        by_portal.setdefault(portal, set()).add(group)
    for gs in by_portal.values():
        gs = [g for g in gs if g in inside]
        for g in gs[1:]:
            a, b = find(gs[0]), find(g)
            if a != b:
                parent[b] = a
    sets = {}
    for g, box in groups:
        # (a group bigger than SPLIT is left out: a street, a district's square or a valley flagged
        # inside, whose picture showed a whole district at once - Stormwind's Trade District)
        if g in parent:
            sets.setdefault(find(g), []).append((g, box))
    return list(sets.values())


# Room names: the game names some WMO groups (WMOAreaTable: an inn's taproom, a keep's hall, a mine's
# shaft), and the minimap's zone text shows that name while you're in it (GetMinimapZoneText). Each
# place keeps the names of its groups, so Caves.lua can tell which of two places on the same spot
# you're in (a building's inside or its cellar under it). A name is the table's own text or, without
# one, an AreaTable ID (Caves.lua asks the game for its name, in the player's language).
AREAS = {}
for r in world.table("WMOAreaTable"):
    name = (r.get("AreaName_lang") or "").strip()
    try:
        at = int(r.get("AreaTableID") or 0)
        key = (int(r["WMOID"]), int(r["WMOGroupID"]))
        nset = int(r.get("NameSetID") or 0)
    except ValueError:
        continue
    val = name or at or None
    if val:
        AREAS.setdefault(key, {})[nset] = val
_gids = {}


def group_ids(fid):
    """a WMO's groups' own IDs (each group file's MOGP uniqueID, what WMOAreaTable names), by group"""
    if fid in _gids:
        return _gids[fid]
    ids = []
    try:
        rc = dict(chunks(world.read(fid) or b""))
        ng = struct.unpack_from("<I", rc["MOHD"], 4)[0]
        gfid = rc.get("GFID", b"")
        for g in range(min(ng, len(gfid) // 4)):
            gid = None
            try:
                gc = dict(chunks(world.read(struct.unpack_from("<I", gfid, g * 4)[0]) or b""))
                if "MOGP" in gc and len(gc["MOGP"]) >= 60:
                    gid = struct.unpack_from("<i", gc["MOGP"], 56)[0]
            except Exception:
                pass
            ids.append(gid)
    except Exception:
        pass
    _gids[fid] = ids
    return ids


def pick(names):
    return names.get(0, next(iter(names.values()))) if names else None


def room_names(p, groups):
    """the names of a placed WMO's groups, as a set"""
    root = world.roots.get(p["fid"])
    if not root or not AREAS:
        return set()
    wid, ids, out = root["wid"], group_ids(p["fid"]), set()
    for g, _ in groups:
        gid = ids[g] if g < len(ids) else None
        v = gid is not None and pick(AREAS.get((wid, gid)))
        if v:
            out.add(v)
    # (not the whole WMO's name, group -1: a building's inside and its cellar would share it)
    return out


def overlap(a, b):
    return max(0, min(a[2], b[2]) - max(a[0], b[0])) * max(0, min(a[3], b[3]) - max(a[1], b[1]))


def pictures(p, groups):
    """a placed WMO's groups' minimap pictures and the box round them (as OpenMap's minimap.py)"""
    out, xs, ys = [], [], []
    for g, box in groups:
        for fid, w, h, lx0, ly0 in world.pictures(p, g, box):
            side = max(w, h)
            cx, cy = world.world(p, lx0 + side / 4, ly0 + side / 4)
            out.append((p["pos"][1] + box[2] * p["scale"], fid, cx, cy, side / 2 * p["scale"],
                        math.radians(p["yaw"] - 90), side / w, 1 - side / h))
        for lx in (box[0], box[3]):
            for ly in (box[1], box[4]):
                X, Y = world.world(p, lx, ly)
                xs.append(X); ys.append(Y)
    return out, xs and [min(xs), min(ys), max(xs), max(ys)]


# the cities' boxes (what a city's own map shows is left out), the underground ones kept apart
boxes, under = [], {}
for r in world.table("UiMapAssignment"):
    if r["UiMapID"] in CITIES and r["OrderIndex"] == "0":
        b = (int(r["MapID"]), float(r["Region_0"]), float(r["Region_1"]), float(r["Region_3"]), float(r["Region_4"]))
        boxes.append(b)
        if r["UiMapID"] in UNDERGROUND:
            under[int(r["UiMapID"])] = b


def in_city(cont, b):
    area = max(1, (b[2] - b[0]) * (b[3] - b[1]))
    return any(c == cont and overlap(b, (x0, y0, x1, y1)) >= area / 3 for c, x0, y0, x1, y1 in boxes)


# the underground cities: the WMO in the city's box whose inside lies under the terrain
cities, city_wmo = {}, set()
for mid, (cont, *cb) in sorted(under.items()):
    for (c, uid), p in sorted(world.placed.items()):
        if c != cont or cave_kind(world.paths.get(p["fid"])):
            continue
        groups = world.inside(p)
        if not any(world.underground(p, box) for _, box in groups):
            continue
        out, b = pictures(p, groups)
        if not out or overlap(b, cb) < CITY_SHARE * (b[2] - b[0]) * (b[3] - b[1]):
            continue
        cities[mid] = dict(cont=cont, box=b, out=out, path=world.paths.get(p["fid"], str(p["fid"])))
        city_wmo.add((c, uid))
    print(UNDERGROUND[str(mid)], "found" if mid in cities else "NOT FOUND")

# every cave (all of them, Blizzard's cave maps or not), and with --basements the underground
# inside rooms of the other buildings
pieces, inners = [], []
for (cont, uid), p in sorted(world.placed.items()):
    path = world.paths.get(p["fid"], str(p["fid"]))
    if (cont, uid) in city_wmo or "gmdungeon" in path:
        continue
    kind, taken = None, set()
    if cave_kind(path):
        groups, kind = world.cave_groups(p), "cave"
    elif BASEMENTS:
        groups = [(g, box) for g, box in world.inside(p) if world.underground(p, box)]
        if groups:
            kind = "basement"
    if kind:
        out, b = pictures(p, groups) if groups else ([], None)
        if out and not in_city(cont, b):
            pieces.append(dict(cont=cont, box=b, out=out, path=path, kind=kind, names=room_names(p, groups)))
            if kind == "cave":
                continue
            # (a building with a cellar: the cellar is its basement, the rest still its inside -
            # Lakeshire's inn had only its cellar)
            taken = {g for g, _ in groups}
    # (a building's inside, a city's ones too: each building its own, never joined to another)
    if INTERIORS and not cave_kind(path):
        groups = [(g, box) for g, box in world.inside(p) if g not in taken]
        out, b = pictures(p, groups)
        if not out:
            continue
        if max(b[2] - b[0], b[3] - b[1]) <= SPLIT:
            inners.append(dict(cont=cont, box=list(b), out=out, paths={path}, kind="interior", names=room_names(p, groups)))
        else:
            # a whole city in one WMO (Stormwind, Orgrimmar, Darnassus): each building on its own,
            # its rooms together (the ones joined through doorways), as the minimap shows them
            for part in buildings(p, groups):
                o, gb = pictures(p, part)
                if o:
                    inners.append(dict(cont=cont, box=list(gb), out=o, paths={path}, kind="interior", names=room_names(p, part)))

# pieces next to each other are one place (a tunnel's segments, a mine and its shaft); a cave and a
# basement stay apart
# each placed WMO its own place, never joined with its neighbours: the minimap shows only the one
# you're in, and joined ones drew a cave over another at another height (Uldaman's entrance with
# the mushroom caves beside it)
caves = [dict(cont=pc["cont"], box=list(pc["box"]), out=list(pc["out"]), paths={pc["path"]}, kind=pc["kind"],
              names=set(pc["names"])) for pc in pieces]
caves.sort(key=lambda c: (c["kind"] != "cave", c["cont"], -c["box"][2], -c["box"][3]))
n_cave = sum(1 for c in caves if c["kind"] == "cave")
inners.sort(key=lambda c: (c["cont"], -c["box"][2], -c["box"][3]))
caves += inners
print(n_cave, "caves,", len(caves) - n_cave - len(inners), "basements,", len(inners), "building insides,",
      sum(len(c["out"]) for c in caves), "pictures")
print(sum(1 for c in caves if c.get("names")), "places with room names (" + str(len(AREAS)), "named WMO groups in the game)")


def mask(fid):
    """a picture's floor mask (hex), or None when it's floor everywhere"""
    import numpy as np
    try:
        img = world.picture(fid)
    except Exception:
        return None
    a = np.asarray(img.getchannel("A"), dtype=np.float32) / 255.0
    h, w = a.shape
    rows, every = [], True
    for r in range(GRID):
        bits = 0
        for c in range(GRID):
            cell = a[r * h // GRID:max(r * h // GRID + 1, (r + 1) * h // GRID),
                     c * w // GRID:max(c * w // GRID + 1, (c + 1) * w // GRID)]
            on = (cell > ALPHA).mean() >= SHARE
            every = every and on
            bits = bits * 2 + (1 if on else 0)
        rows.append("%0*x" % (GRID // 4, bits))
    return None if every else "".join(rows)


def entry(cv):
    cv["out"].sort(key=lambda o: o[0])
    flat = ", ".join("%s, %.1f, %.1f, %.1f, %.3f, %.3f, %.3f" % ('M .. "%d"' % o[1] if o[1] in MEND else "%d" % o[1], *o[2:])
                     for o in cv["out"])
    e = "{ %d, %.0f, %.0f, %.0f, %.0f, { %s }" % (cv["cont"], *cv["box"], flat)
    kind = cv.get("kind")
    names = sorted(cv.get("names") or (), key=lambda v: (isinstance(v, str), str(v)))
    if names or kind not in (None, "cave"):
        e += ", " + ('"%s"' % kind if kind not in (None, "cave") else "false")
    if names:
        e += ", { " + ", ".join(lua_str(v) if isinstance(v, str) else "%d" % v for v in names) + " }"
    return e + " }"


def lua_str(v):
    return '"' + v.replace("\\", "\\\\").replace('"', '\\"') + '"'


with open(OUT, "w", encoding="utf-8", newline="\n") as f:
    f.write("""-- Caves, mines and other underground places as the game's minimap draws them inside (their WMOs'
-- minimap pictures), for the satellite view (Caves.lua).
--   { continent (0 Eastern Kingdoms, 1 Kalimdor), minX, minY, maxX, maxY (world yards),
--     { per picture, lowest floor first: file, centre X, Y, side (yards), rotation (radians),
--       u1, v0 (texcoords 0..u1, v0..1 of the square) ... },
--     "basement" for a building's cellar, "interior" for a building's inside (shown only from in it)
--     or false for a cave, { room names: the game's names of its rooms, a text or an AreaTable ID } }
-- caveCities: [city uiMapID] = the same, for Ironforge's and the Undercity's own buildings.
--
-- Made by gen_caves.py (build %s) with OpenMap's reader (github.com/openmap-world/openmap,
-- tools/map-caves), MIT licence: CaveData.LICENSE.txt. The pictures are Blizzard's;
-- Gfx\\CaveMend\\215101.tga is OpenMap's mend of one with a fault baked in. Don't edit by hand.

local _, ns = ...

local M = "Interface\\\\AddOns\\\\CloudeMap\\\\Gfx\\\\CaveMend\\\\"

ns.caveData = {
""" % BUILD)
    for cv in caves:
        name = ", ".join(sorted(p.rsplit("/", 1)[-1].replace(".wmo", "") for p in cv["paths"]))
        e = entry(cv)
        f.write("\t%s,   -- %s\n" % (e, name))
    f.write("}\n\nns.caveCities = {\n")
    for mid, cv in sorted(cities.items()):
        f.write("\t[%d] = %s,   -- %s\n" % (mid, entry(cv), UNDERGROUND[str(mid)]))
    f.write("}\n")
    # each picture's floor: a GRID x GRID mask of where it isn't transparent, rows top to bottom, each
    # row GRID bits (leftmost first) in hex; a picture with floor everywhere has none (all of it counts)
    f.write("\n-- caveMasks[file] = each picture's floor, %d rows of %d bits (hex, top row first): Caves.lua's\n" % (GRID, GRID))
    f.write("-- inside test uses it; a file without one is floor all over.\nns.caveMasks = {\n")
    fids = sorted({o[1] for cv in caves + list(cities.values()) for o in cv["out"]})
    full = 0
    for fid in fids:
        m = mask(fid)
        if m is None:
            full += 1
            continue
        f.write('\t[%d] = "%s",\n' % (fid, m))
    f.write("}\n")
print(len(fids), "pictures' floors,", full, "floor all over")
print("written:", OUT)
