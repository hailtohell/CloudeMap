-- CloudeMap | Questie's NPC walking paths (Pins → Questie: NPC walking paths).

local ADDON, ns = ...
local P, B = ns.pins, ns.bridge
if not (P and B) then return end
local floor, max, min, abs = math.floor, math.max, math.min, math.abs

---------------------------------------------------------------------------
-- Questie (12.16 on) keeps the patrol of an NPC that walks about as a path on that NPC's icon
-- (icon.data.waypointPaths: the map, and the points in percent of it) and draws it on the game's
-- map. The Questie read in Bridge.lua hands over the paths of the icons it takes; here they are
-- drawn as lines on the map, under the pins, while the switch is on: all of them, not only the
-- one pointed at. Its colours are Questie's own (its path and hostile path colours). Lines are
-- placed again on zoom only (a pan moves them with the pin layer). Pointing at a path lights it
-- (Questie's highlight colour) and shows its NPC's tooltip, as the NPC's icon does: a check a dozen
-- times a second, only while the switch is on, paths are drawn and the pointer is over the map.
---------------------------------------------------------------------------
local CAT = "questie_paths"
local MAX_LINES, STEP = 1500, 3          -- at most this many pieces; points closer than STEP pixels are joined
local s = { paths = {}, pins = {}, polys = {}, lines = {}, shown = 0, n = 0, sig = "" }
local HIT = 6                             -- pixels from a line that count as pointing at it

local function Map() return P.Map end

local function Colour(path)
    local prof = _G.Questie and type(_G.Questie.db) == "table" and type(_G.Questie.db.profile) == "table" and _G.Questie.db.profile
    local c = prof and (path.hostile and prof.waypointHostileColor or prof.waypointColor)
    if type(c) == "table" and type(c[1]) == "number" then
        local op = prof and tonumber(prof.waypointOpacity) or 1
        return c[1], c[2], c[3], min(1, (c[4] or 1) * op + 0.35)      -- (a little stronger: drawn thinner than Questie's)
    end
    if path.hostile then return 1, 0.2, 0, 0.9 end
    return 1, 0.72, 0, 0.85
end

-- the paths as polylines in canvas units: { r, g, b, a, x1, y1, x2, y2, ... }
local function Build()
    s.polys = {}
    local M = Map()
    if not (M and P.IsEnabled(CAT)) then return end
    for _, path in pairs(s.paths) do
        local map, pts = tonumber(path.uiMapId), path.points
        if map and type(pts) == "table" and #pts >= 2 then
            local r, g, b, a = Colour(path)
            local p = { r, g, b, a }
            local pin = s.pins[path.route]
            p.route, p.map, p.cat = path.route, pin and pin.map or map, pin and pin.qcat
            for _, pt in ipairs(pts) do
                local x, y = tonumber(pt.x), tonumber(pt.y)
                local cx, cy = nil, nil
                if x and y then cx, cy = M.ToCanvas(map, x / 100, y / 100) end
                if cx then p[#p + 1] = cx; p[#p + 1] = cy end
            end
            if #p >= 8 then
                local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
                for i = 5, #p, 2 do
                    x1, x2 = min(x1, p[i]), max(x2, p[i])
                    y1, y2 = min(y1, p[i + 1]), max(y2, p[i + 1])
                end
                p.box = { x1, y1, x2, y2 }
                s.polys[#s.polys + 1] = p
            end
        end
    end
end

local Hover, Unlight                  -- (below: the hover frame made in Draw calls them)

local function Line(i)
    local l = s.lines[i]
    if not l then
        l = { o = s.frame:CreateLine(nil, "ARTWORK", nil, 1), c = s.frame:CreateLine(nil, "ARTWORK", nil, 2) }
        l.o:SetThickness(4)
        l.c:SetThickness(2)
        s.lines[i] = l
    end
    return l
end

local function Draw()
    local M = Map()
    if not M then return end
    local view, layer, sc, level = M.View()
    if not view then return end
    if not s.frame then
        s.frame = CreateFrame("Frame", nil, view)
        s.frame:SetAllPoints(view)
        s.frame:EnableMouse(false)
        -- (runs only while shown: the switch on and paths drawn)
        s.hover = CreateFrame("Frame", nil, s.frame)
        s.hover:Hide()
        local acc = 0
        s.hover:SetScript("OnUpdate", function(_, dt)
            acc = acc + (dt or 0)
            if acc < 0.08 then return end
            acc = 0
            pcall(Hover)
        end)
        s.hover:SetScript("OnHide", function() pcall(Unlight) end)
    end
    s.frame:SetFrameLevel(level)            -- under the pins
    local used = 0
    local lit = s.lit
    for _, p in ipairs(s.polys) do
      -- the same rules as its NPC's icon: its Questie category on and zoomed in far enough, and its
      -- zone one whose pins show (the hero's, the pointer's, the one in detail, or uncovered)
      local c = p.cat and P.cats[p.cat]
      p.drawn = (not p.cat or (P.IsEnabled(p.cat) and sc >= ((c and c.minScale) or 0)))
          and (not ns.ZonePinsShown or ns.ZonePinsShown(p.map))
      if p.drawn then
        p.from = used + 1
        local r, g, b, a = p[1], p[2], p[3], p[4]
        if lit and p.route == lit then r, g, b, a = s.hl[1], s.hl[2], s.hl[3], s.hl[4] end
        local ax, ay = p[5], p[6]
        local n = #p
        for i = 7, n, 2 do
            local bx, by = p[i], p[i + 1]
            local dx, dy = (bx - ax) * sc, (by - ay) * sc
            if i + 1 == n or dx * dx + dy * dy >= STEP * STEP then
                if used >= MAX_LINES then break end
                used = used + 1
                local l = Line(used)
                l.o:SetStartPoint("TOPLEFT", layer, ax * sc, -ay * sc); l.o:SetEndPoint("TOPLEFT", layer, bx * sc, -by * sc)
                l.c:SetStartPoint("TOPLEFT", layer, ax * sc, -ay * sc); l.c:SetEndPoint("TOPLEFT", layer, bx * sc, -by * sc)
                l.o:SetColorTexture(0, 0, 0, 0.55 * a)
                l.c:SetColorTexture(r, g, b, a)
                l.o:Show(); l.c:Show()
                ax, ay = bx, by
            end
        end
      end
    end
    for i = used + 1, s.shown do s.lines[i].o:Hide(); s.lines[i].c:Hide() end
    s.shown, s.scale = used, sc
    if s.hover then s.hover:SetShown(used > 0 and P.IsEnabled(CAT)) end
end

-- the path under the pointer (canvas units at zoom sc), or nil
local function PathAt(px, py, sc)
    local r = HIT / sc
    local best, bestD
    for _, p in ipairs(s.polys) do
        local b = p.box
        if p.drawn and px >= b[1] - r and px <= b[3] + r and py >= b[2] - r and py <= b[4] + r then
            for i = 5, #p - 3, 2 do
                local ax, ay, bx, by = p[i], p[i + 1], p[i + 2], p[i + 3]
                local dx, dy = bx - ax, by - ay
                local len = dx * dx + dy * dy
                local t = len > 0 and ((px - ax) * dx + (py - ay) * dy) / len or 0
                t = t < 0 and 0 or (t > 1 and 1 or t)
                local qx, qy = ax + t * dx - px, ay + t * dy - py
                local d = qx * qx + qy * qy
                if d <= r * r and (not bestD or d < bestD) then best, bestD = p, d end
            end
        end
    end
    return best
end

Unlight = function()
    if s.lit then s.lit = nil; Draw() end
    if s.tip and GameTooltip and GameTooltip:GetOwner() == s.frame then GameTooltip:Hide() end
    s.tip = nil
end

Hover = function()
    local M = Map()
    if not M then return end
    local view, _, sc = M.View()          -- (not "M and M.View()": that keeps only the first value)
    if not (view and sc and view:IsMouseOver()) then Unlight() return end
    -- a pin's tooltip (or another's) has the say
    local owner = GameTooltip and GameTooltip:IsShown() and GameTooltip:GetOwner()
    if owner and owner ~= s.frame and owner ~= view then Unlight() return end
    local v = ns.bridge.viewState
    if not (v and v.ox) then return end
    local cx, cy = GetCursorPosition()
    local es = view:GetEffectiveScale()
    cx, cy = cx / es - view:GetLeft(), view:GetTop() - cy / es
    local p = PathAt((cx - v.ox) / sc, (cy - v.oy) / sc, sc)
    if not p then Unlight() return end
    if s.lit ~= p.route then
        s.lit = p.route
        local prof = _G.Questie and type(_G.Questie.db) == "table" and _G.Questie.db.profile
        local c = type(prof) == "table" and type(prof.waypointHighlightColor) == "table" and prof.waypointHighlightColor
        s.hl = c and { c[1], c[2], c[3], 1 } or { 0.93, 0.46, 0.13, 1 }
        Draw()
        -- the NPC's tooltip, as its icon gives it
        local pin = s.pins[p.route]
        if GameTooltip and pin then
            GameTooltip:SetOwner(s.frame, "ANCHOR_CURSOR")
            if B.QuestieLines then pcall(B.QuestieLines, pin) end
            local first = true
            for _, l in ipairs(pin.lines or {}) do
                if first then GameTooltip:SetText(l[1]) first = false else GameTooltip:AddLine(l[1], 1, 1, 1, true) end
            end
            if first then GameTooltip:SetText(pin.name or "Questie") end
            GameTooltip:Show()
            s.tip = true
        end
    end
end

local function Refresh()
    Build()
    Draw()
end

-- the Questie read (Bridge.lua) ends: its paths, redrawn only when they changed
function B.QuestiePathsRead(paths, n, pins)
    s.pins = pins or {}
    local keys = {}
    for route in pairs(paths) do keys[#keys + 1] = route end
    table.sort(keys)
    local sig = table.concat(keys, ";")
    s.n = n or #keys
    if sig == s.sig then return end
    s.sig, s.paths = sig, paths
    Refresh()
end

do
    P.RegisterCategory(CAT, { name = "Questie: NPC walking paths", addon = "Questie", order = 103, default = false, noCount = true,
        minScale = 0, size = 1, color = { 1, 0.72, 0, 1 } })
    local M = Map()
    if M then
        M.OnRedraw(function() if P.IsEnabled(CAT) or s.shown > 0 then Draw() end end)
        M.OnToggle(function(id) if id == CAT then Refresh() end end)
        M.Status(function()
            return ("Questie paths: %s, %d known, %d pieces drawn"):format(P.IsEnabled(CAT) and "on" or "off", s.n, s.shown)
        end)
    end
end
