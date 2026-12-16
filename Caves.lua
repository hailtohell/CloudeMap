local ADDON, ns = ...

---------------------------------------------------------------------------
-- Caves and mines in the satellite view: the game's minimap of the place inside (CaveData.lua),
-- laid over the satellite tiles while you are inside one (the game says indoors, and you stand
-- in its box) or the pointer is over one; a building's inside ("interior" in CaveData.lua) only
-- while you are in it. Ironforge and the Undercity show their own buildings
-- while the game has you on the city's map, or while the pointer rests on one of their halls.
-- Nothing runs on its own: CloudeMap.lua asks when the pointer, the hero or the map moved
-- (ns.CaveUpdate), and redraws ask again (ns.CaveRefresh); going in or out of doors is an event.
---------------------------------------------------------------------------

local floor, min, max, abs = math.floor, math.min, math.max, math.abs

local TILE = 1600 / 3                -- yards a minimap tile
local HOVER_PX = 24                  -- a cave this small on screen (its longer side) is not hovered
local SHRINK = 0                     -- of a picture's size, each side: taken off before you count as on it
local GRID = 16                      -- a picture's floor mask (CaveData.lua's caveMasks): GRID x GRID cells
local BIT = {}                       -- BIT[c]: the value of column c's bit in a mask row (leftmost first)
for c = 0, GRID - 1 do BIT[c] = 2 ^ (GRID - 1 - c) end
local DIM = 0.45                     -- the surface darkened under a cave on show
local CONT = { [1415] = 0, [1414] = 1 }   -- continent map -> continent number in CaveData

local C = { places = {}, shown = {}, want = {} }
ns.caves = C
local frame, dim, canvasRef, viewRef
local last = {}                      -- the last CaveUpdate's arguments (CaveRefresh asks again)

-- a world position (yards, the game's X north, Y west) on the canvas, through a continent's
-- calibration, as the satellite tiles are placed (CloudeMap.lua's BuildMini)
local function ToCanvas(cn, X, Y)
    local cal = cn.cal
    local u = (cal.sH * Y - cal.H0) / (cal.H1 - cal.H0)
    local v = (cal.sV * X - cal.V0) / (cal.V1 - cal.V0)
    return cn.x + u * cn.w, cn.y + v * cn.h
end

local function Place(cn, c, city)
    local x1, y1 = ToCanvas(cn, c[2], c[3])
    local x2, y2 = ToCanvas(cn, c[4], c[5])
    return { cn = cn, c = c, city = city, inner = c[7] == "interior" or nil,
             x1 = min(x1, x2), y1 = min(y1, y2), x2 = max(x1, x2), y2 = max(y1, y2) }
end

-- (after the satellite tiles are laid out: the continents' calibrations are known)
function ns.CaveBuild(conts, canvas, view)
    canvasRef, viewRef = canvas, view
    for _, p in ipairs(C.places) do
        if p.tex then for _, t in ipairs(p.tex) do t:Hide() end end
    end
    wipe(C.places); wipe(C.shown)
    local data = ns.caveData
    if not data then return end
    for _, cn in ipairs(conts) do
        local k = CONT[cn.mapID]
        if k and cn.cal and cn.mini and not cn.mini.err then
            for _, c in ipairs(data) do
                if c[1] == k then C.places[#C.places + 1] = Place(cn, c) end
            end
            for id, c in pairs(ns.caveCities or {}) do
                if c[1] == k then C.places[#C.places + 1] = Place(cn, c, id) end
            end
        end
    end
    C.n = #C.places
end

-- its pictures, made the first time it shows: each a square round the picture, turned as the
-- place lies, lowest floor first (and under the floors above it)
local function Make(p)
    if not frame then
        frame = CreateFrame("Frame", nil, canvasRef)
        frame:SetAllPoints(canvasRef)
        frame:SetFrameLevel(canvasRef:GetFrameLevel() + 1)      -- (over all of the map's art)
        frame:EnableMouse(false)
        dim = frame:CreateTexture(nil, "BACKGROUND")
        dim:SetColorTexture(0.05, 0.035, 0.02, 1)
        dim:SetAllPoints(viewRef)
        dim:SetAlpha(DIM)
        dim:Hide()
    end
    local cn, list = p.cn, p.c[6]
    local cal = cn.cal
    local ku, kv = cn.w / abs(cal.H1 - cal.H0), cn.h / abs(cal.V1 - cal.V0)   -- canvas units a yard
    local n = floor(#list / 7)
    p.tex = {}
    for i = 1, n do
        local j = (i - 1) * 7
        local cx, cy = ToCanvas(cn, list[j + 2], list[j + 3])
        local t = frame:CreateTexture(nil, "ARTWORK", nil, min(7, floor((i - 1) * 16 / n) - 8))
        if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) end
        if t.SetTexelSnappingBias then t:SetTexelSnappingBias(0) end
        -- (the square past the picture: clamped to nothing)
        t:SetTexture(list[j + 1], "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
        t:SetTexCoord(0, list[j + 6], list[j + 7], 1)
        t:SetRotation(list[j + 5])
        t:SetSize(list[j + 4] * ku, list[j + 4] * kv)
        t:SetPoint("CENTER", canvasRef, "TOPLEFT", cx, -cy)
        p.tex[#p.tex + 1] = t
    end
end

-- the smallest place round a canvas point (m: margin, of its size); pointer: big enough on screen
-- a picture's floor mask: its rows as numbers (top row first), or false when it's floor all over.
-- Made once per file and shared (a cave's picture is used in many places).
local masks = {}
local function Mask(file)
    local id = tonumber(file) or tonumber(tostring(file):match("(%d+)$"))
    if not id then return false end
    local m = masks[id]
    if m ~= nil then return m end
    local hex = ns.caveMasks and ns.caveMasks[id]
    m = false
    if hex then
        m = {}
        local n = GRID / 4
        for r = 0, GRID - 1 do m[r] = tonumber(hex:sub(r * n + 1, r * n + n), 16) or 0 end
    end
    masks[id] = m
    return m
end

-- each of a place's pictures as it lies on the canvas: centre, turn, and the picture's own part of
-- its square (the rest of the square is empty), for Over
local function Parts(p)
    if p.parts then return p.parts end
    local cn, list = p.cn, p.c[6]
    local cal = cn.cal
    local k = (cn.w / abs(cal.H1 - cal.H0) + cn.h / abs(cal.V1 - cal.V0)) / 2   -- canvas units a yard
    local parts = {}
    for j = 0, #list - 7, 7 do
        local cx, cy = ToCanvas(cn, list[j + 2], list[j + 3])
        local side, r = list[j + 4] * k, list[j + 5]
        parts[#parts + 1] = { cx = cx, cy = cy, cos = math.cos(r), sin = math.sin(r), h = side / 2,
            w = side / list[j + 6], ht = side / (1 - list[j + 7]), mask = Mask(list[j + 1]) }
    end
    p.parts = parts
    return parts
end

-- whether a canvas point lies on one of a place's pictures (not just in the box round them):
-- the point turned back by the picture's turn, then inside the picture's part of its square
-- (from the square's left edge, and up from its bottom edge)
local function Over(p, x, y)
    for _, q in ipairs(Parts(p)) do
        local dx, dy = x - q.cx, q.cy - y                    -- (y up)
        local lx = dx * q.cos + dy * q.sin
        local ly = -dx * q.sin + dy * q.cos
        local mx, my = q.w * SHRINK, q.ht * SHRINK
        if lx >= -q.h + mx and lx <= -q.h + q.w - mx and ly >= -q.h + my and ly <= -q.h + q.ht - my then
            -- and on its floor (the mask: where the picture isn't transparent)
            local m = q.mask
            if not m then return true end
            local c = floor((lx + q.h) / q.w * GRID)
            local r = floor((-q.h + q.ht - ly) / q.ht * GRID)
            if c >= GRID then c = GRID - 1 end
            if r >= GRID then r = GRID - 1 end
            if c < 0 then c = 0 end
            if r < 0 then r = 0 end
            if floor(m[r] / BIT[c]) % 2 == 1 then return true end
        end
    end
    return false
end

-- the smallest place at a canvas point: on one of its pictures (sc: for the pointer, at least
-- HOVER_PX on screen); cities: Ironforge's and the Undercity's too
-- a place's rooms named as the minimap's zone text is now (the game names some rooms - an inn's
-- taproom, a mine's shaft - and shows that name while you're in them; CaveData's 8th field: texts,
-- or AreaTable IDs asked of the game in the player's language)
local areaName = {}
local function Named(p, zone)
    local names = p.c[8]
    if not (names and zone and zone ~= "") then return false end
    for _, n in ipairs(names) do
        if type(n) == "number" then
            if areaName[n] == nil then
                local ok, info = pcall(C_Map.GetAreaInfo, n)
                areaName[n] = ok and type(info) == "string" and info or false
            end
            n = areaName[n]
        end
        if n and n == zone then return true end
    end
    return false
end

-- zone: the minimap's zone text, for the hero. Of the places there, the smallest, but a building's
-- inside before its cellar under it (with no height to tell them apart, the rooms you walk in are the
-- likelier) - unless some of them have a room named as where you are and the others don't: then
-- those. (A name they all share says nothing: the game often names a building's every room, cellar
-- too, after the village.)
local cand = {}
local function At(x, y, sc, cities, zone)
    wipe(cand)
    local named = 0
    for _, p in ipairs(C.places) do
        -- (a building's inside: only for the hero, never the pointer, or every roof would open)
        if (cities or not p.city) and not (sc and p.inner) then
            local w, h = p.x2 - p.x1, p.y2 - p.y1
            if x >= p.x1 and x <= p.x2 and y >= p.y1 and y <= p.y2
               and (not sc or max(w, h) * sc >= HOVER_PX) and Over(p, x, y) then
                local hit = Named(p, zone)
                if hit then named = named + 1 end
                cand[#cand + 1] = p
                p.hit, p.area = hit, w * h
            end
        end
    end
    local useNames = named > 0 and named < #cand
    local best, bestR, bestA
    for _, p in ipairs(cand) do
        local r = (useNames and not p.hit and 2 or 0) + (p.inner and 0 or 1)
        if not best or r < bestR or (r == bestR and p.area < bestA) then best, bestR, bestA = p, r, p.area end
    end
    return best
end

local function Show(p, on)
    if on and not p.tex then Make(p) end
    if p.tex then for _, t in ipairs(p.tex) do t:SetShown(on) end end
end

-- hover: the pointer is over the map (hx, hy: its canvas point); px, py: the hero's; sc: the zoom
function ns.CaveUpdate(hover, hx, hy, px, py, sc)
    last[1], last[2], last[3], last[4], last[5], last[6] = hover, hx, hy, px, py, sc
    local db = ns.db
    local want = C.want
    wipe(want)
    if db and db.mode == "sat" and not db.noCaves and C.n and C.n > 0 and canvasRef then
        -- a city: while the game puts you on its map (Ironforge lets you ride inside, so the game
        -- doesn't call it indoors; the city's map is the one sure sign that you are under the mountain)
        local ok, here = pcall(C_Map.GetBestMapForUnit, "player")
        if ok and here then
            for _, p in ipairs(C.places) do
                if p.city == here then want[p] = true end
            end
        end
        -- a cave: indoors (the minimap shows its inside then) and in its box
        local inside = IsIndoors and IsIndoors()
        if inside and px then
            local okZ, zone = pcall(GetMinimapZoneText)
            local p = At(px, py, nil, false, okZ and zone or nil)
            if p then want[p] = true end
        end
        if hover and hx then
            -- (the cities too: the pointer resting on one of their halls shows them - the Undercity
            -- can't be entered by the other faction, so this is the only way to see it)
            local p = At(hx, hy, sc, true)
            if p then want[p] = true end
        end
    end
    local any = false
    for p in pairs(C.shown) do
        if not want[p] then Show(p, false); C.shown[p] = nil end
    end
    for p in pairs(want) do
        if not C.shown[p] then Show(p, true); C.shown[p] = true end
        any = true
    end
    if dim then dim:SetShown(any) end
end

function ns.CaveRefresh()
    if last[6] then ns.CaveUpdate(last[1], last[2], last[3], last[4], last[5], last[6]) end
end

-- /cmap status
function ns.CaveStatus()
    local n = 0
    for _ in pairs(C.shown) do n = n + 1 end
    return ("caves: %d known, %d showing%s"):format(C.n or 0, n, (ns.db and ns.db.noCaves) and " (switched off)" or "")
end

-- in or out of doors (the minimap switches between its inside and outside zoom then)
local ev = CreateFrame("Frame")
ev:RegisterEvent("MINIMAP_UPDATE_ZOOM")
ev:RegisterEvent("ZONE_CHANGED_INDOORS")
ev:RegisterEvent("ZONE_CHANGED")
ev:RegisterEvent("ZONE_CHANGED_NEW_AREA")
ev:SetScript("OnEvent", function() ns.CaveRefresh() end)
