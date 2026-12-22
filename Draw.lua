-- CloudeMap | drawing on the map: freehand, straight lines, an eraser, a colour picker.

local ADDON, ns = ...
local P = ns.pins
if not P then return end
local floor, max, min, abs, sqrt = math.floor, math.max, math.min, math.abs, math.sqrt
local tinsert, tremove, wipe = table.insert, table.remove, wipe

---------------------------------------------------------------------------
-- Drawing (the pencil button in the map's corner): a second row of buttons above the map's own -
-- freehand, straight lines, eraser, colour, width, undo, clear, hide, saved drawings. Drawings are
-- per character, saved ones for the account (Store). A stroke is kept against the continent it was started on, in that
-- continent's own 0..1 (so it stays put however CloudeMap lays the continents out):
--   { c = continent mapID, col = { r, g, b, a }, w = width in screen pixels, p = { x1, y1, ... } }
-- Strokes are lines (and round joints for thick freehand ones) on a frame under the pins, anchored
-- to the pin layer: a pan moves them for free, a zoom places them again (Map.OnRedraw). Nothing
-- runs while nothing is being drawn: the pointer is followed only while a button is held, or while
-- a straight line or the eraser waits over the map.
--   Freehand: hold the left button and draw. Straight lines: a click for each corner, Shift for
--   steps of 45 degrees, a right click (or a click on the first corner) ends it. Eraser: hold the
--   left button over the strokes, it cuts them where it passes. Meanwhile the right button held
--   pans the map (a right click that doesn't move ends a straight line) and the wheel zooms.
---------------------------------------------------------------------------
local ERASE_PX = 9              -- the eraser's radius on screen
local STEP_PX = 3               -- a freehand point at most every this many pixels
local SIMPLIFY_PX = 0.75        -- then thinned to what differs by more than this
local MAX_UNDO = 30
local WIDTHS = { 2, 3, 5, 8, 12 }
local PALETTE = {
    { 1, 1, 1 }, { 0.75, 0.75, 0.75 }, { 0.45, 0.45, 0.45 }, { 0, 0, 0 },
    { 0.9, 0.1, 0.1 }, { 1, 0.5, 0 }, { 1, 0.85, 0 }, { 0.6, 0.9, 0.1 },
    { 0.1, 0.7, 0.2 }, { 0, 0.6, 0.55 }, { 0, 0.85, 1 }, { 0.3, 0.55, 1 },
    { 0.1, 0.2, 0.85 }, { 0.55, 0.2, 0.85 }, { 0.9, 0.2, 0.8 }, { 1, 0.55, 0.7 },
}

local D = { tool = nil }        -- tool: "free", "line", "erase" or nil
ns.draw = D

-- Kept in two places: what is drawn on the map (strokes, hidden) per character
-- (CloudeMapCharDB.draw), the rest for the account (CloudeMapDB.draw: saved drawings, the colours
-- used last, colour, width) - so every alt sees the same saves but draws on a map of its own. The
-- character's table answers for both: what it hasn't (SHARED) it reads from and writes to the
-- account's (a metatable: not saved, only the data is).
local SHARED = { saved = true, recent = true, col = true, w = true }
local function Account()
    local a = _G.CloudeMapDB
    if type(a) ~= "table" then return nil end
    a.draw = type(a.draw) == "table" and a.draw or {}
    local s = a.draw
    s.recent = type(s.recent) == "table" and s.recent or {}
    s.col = type(s.col) == "table" and s.col or { 1, 0.2, 0.2, 1 }
    s.w = tonumber(s.w) or 3
    s.saved = type(s.saved) == "table" and s.saved or {}
    return s
end
local mt
local function Store()
    local a, db = Account(), ns.db
    if not (a and type(db) == "table") then return nil end
    local c = db.draw
    if type(c) ~= "table" then c = {}; db.draw = c end
    if getmetatable(c) ~= mt or not mt then
        -- (from 0.23.0, when drawings were for the account: they become this character's, and a
        -- save for the alts)
        if type(a.strokes) == "table" then
            if #a.strokes > 0 then
                a.saved["Drawing from before 0.23.1"] = { strokes = a.strokes, at = time and time() or 0 }
                if type(c.strokes) ~= "table" or #c.strokes == 0 then c.strokes = a.strokes end
            end
            a.strokes, a.hidden = nil, nil
        end
        for k in pairs(SHARED) do rawset(c, k, nil) end       -- (a copy from an older start)
        mt = mt or {
            __index = function(_, k) if SHARED[k] then local acc = Account(); return acc and acc[k] end end,
            __newindex = function(t, k, v)
                if SHARED[k] then local acc = Account(); if acc then acc[k] = v end else rawset(t, k, v) end
            end,
        }
        setmetatable(c, mt)
    end
    if type(rawget(c, "strokes")) ~= "table" then rawset(c, "strokes", {}) end
    return c
end

local function Map() return P.Map end
local function View()
    local M = Map()
    if not (M and M.View) then return end
    return M.View()
end

---------------------------------------------------------------------------
-- Continents: where a stroke is kept
---------------------------------------------------------------------------
local function Conts() return ns.ContNodes and ns.ContNodes() or {} end
local function ContAt(cx, cy)
    local best, bd
    for _, n in ipairs(Conts()) do
        if cx >= n.x and cx <= n.x + n.w and cy >= n.y and cy <= n.y + n.h then return n end
        local dx, dy = cx - (n.x + n.w / 2), cy - (n.y + n.h / 2)
        local d = dx * dx + dy * dy
        if not bd or d < bd then best, bd = n, d end
    end
    return best
end
local function R5(v) return floor(v * 100000 + 0.5) / 100000 end
-- a stroke's points on the canvas, or nil (its continent isn't on this map)
local function CanvasPts(st)
    local n = ns.NodeOf and ns.NodeOf(st.c)
    if not (n and n.w and n.w > 0) then return nil end
    local p, out = st.p, {}
    for i = 1, #p - 1, 2 do
        out[#out + 1] = n.x + p[i] * n.w
        out[#out + 1] = n.y + p[i + 1] * n.h
    end
    return out
end
local function NewStroke(cpts, col, w, n)
    n = n or ContAt(cpts[1], cpts[2])
    if not n then return nil end
    local p = {}
    for i = 1, #cpts - 1, 2 do
        p[#p + 1] = R5((cpts[i] - n.x) / n.w)
        p[#p + 1] = R5((cpts[i + 1] - n.y) / n.h)
    end
    return { c = n.mapID, col = { col[1], col[2], col[3], col[4] or 1 }, w = w, p = p }
end

---------------------------------------------------------------------------
-- Drawing the strokes: pooled lines and joints
---------------------------------------------------------------------------
local frame, lines, dots, usedL, usedD = nil, {}, {}, 0, 0
local function Frame()
    local view, layer, scale, level = View()
    if not view then return end
    if not frame then
        frame = CreateFrame("Frame", nil, view)
        frame:SetAllPoints(view)
        frame:EnableMouse(false)
    end
    frame:SetFrameLevel(max(1, (level or 2) - 1))       -- (under the pins, over the map)
    return frame, layer, scale
end
local function Line()
    usedL = usedL + 1
    local l = lines[usedL]
    if not l then
        l = frame:CreateLine(nil, "ARTWORK")
        lines[usedL] = l
    end
    l:Show()
    return l
end
local function Dot()
    usedD = usedD + 1
    local d = dots[usedD]
    if not d then
        d = frame:CreateTexture(nil, "ARTWORK", nil, 1)
        if not (d.SetAtlas and pcall(d.SetAtlas, d, "WhiteCircle-RaidBlips", false)) then
            d:SetTexture("Interface\\Buttons\\WHITE8X8")
        end
        dots[usedD] = d
    end
    d:Show()
    return d
end
local function Seg(layer, scale, x1, y1, x2, y2, col, w)
    local l = Line()
    l:SetThickness(w)
    l:SetColorTexture(col[1], col[2], col[3], col[4] or 1)
    l:SetStartPoint("TOPLEFT", layer, x1 * scale, -y1 * scale)
    l:SetEndPoint("TOPLEFT", layer, x2 * scale, -y2 * scale)
end
local function Joint(layer, scale, x, y, col, w)
    local d = Dot()
    d:SetSize(w, w)
    d:SetVertexColor(col[1], col[2], col[3], col[4] or 1)
    d:ClearAllPoints()
    d:SetPoint("CENTER", layer, "TOPLEFT", x * scale, -y * scale)
end
-- one stroke given in canvas points (joints where a thick line bends, and at its ends)
local function DrawPts(layer, scale, c, col, w)
    local n = #c
    if n < 4 then
        if n == 2 then Joint(layer, scale, c[1], c[2], col, w) end
        return
    end
    for i = 1, n - 3, 2 do Seg(layer, scale, c[i], c[i + 1], c[i + 2], c[i + 3], col, w) end
    if w >= 3 then
        for i = 1, n - 1, 2 do Joint(layer, scale, c[i], c[i + 1], col, w) end
    end
end

local live                      -- the stroke being drawn: { pts = canvas points, col, w }
local function Redraw()
    local f, layer, scale = Frame()
    usedL, usedD = 0, 0
    local s = Store()
    if f and s and not s.hidden then
        for _, st in ipairs(s.strokes) do
            local c = CanvasPts(st)
            if c then DrawPts(layer, scale, c, st.col, st.w or 3) end
        end
        if live and #live.pts >= 2 then DrawPts(layer, scale, live.pts, live.col, live.w) end
        if live and live.rubber then
            local c = live.pts
            Seg(layer, scale, c[#c - 1], c[#c], live.rubber[1], live.rubber[2], live.col, live.w)
        end
    end
    for i = usedL + 1, #lines do lines[i]:Hide() end
    for i = usedD + 1, #dots do dots[i]:Hide() end
end
D.Redraw = Redraw

---------------------------------------------------------------------------
-- Undo: the list of strokes as it was before each change (strokes are never changed in place,
-- only replaced, so a copy of the list is enough)
---------------------------------------------------------------------------
local undo = {}
local function Remember()
    local s = Store()
    if not s then return end
    local copy = {}
    for i, st in ipairs(s.strokes) do copy[i] = st end
    undo[#undo + 1] = copy
    if #undo > MAX_UNDO then tremove(undo, 1) end
end
function D.Undo()
    local s = Store()
    local last = tremove(undo)
    if s and last then s.strokes = last; Redraw() end
end
local function Recent(col)
    local s = Store()
    if not s then return end
    for i = #s.recent, 1, -1 do
        local r = s.recent[i]
        if abs(r[1] - col[1]) < 0.004 and abs(r[2] - col[2]) < 0.004 and abs(r[3] - col[3]) < 0.004 then tremove(s.recent, i) end
    end
    tinsert(s.recent, 1, { col[1], col[2], col[3] })
    while #s.recent > 8 do tremove(s.recent) end
    if D.picker and D.picker:IsShown() then D.picker.Fill() end
end

---------------------------------------------------------------------------
-- The pointer on the canvas
---------------------------------------------------------------------------
local function Cursor()
    local view, layer, scale = View()
    if not (layer and layer:GetLeft()) then return end
    local x, y = GetCursorPosition()
    local es = layer:GetEffectiveScale()
    return (x / es - layer:GetLeft()) / scale, (layer:GetTop() - y / es) / scale, scale
end

-- freehand: thinned (Douglas-Peucker) to what differs by more than SIMPLIFY_PX on screen
local function Simplify(c, eps)
    local n = #c / 2
    if n <= 2 then return c end
    local keep = { [1] = true, [n] = true }
    local stack = { 1, n }
    while #stack > 0 do
        local b = tremove(stack); local a = tremove(stack)
        local ax, ay, bx, by = c[2 * a - 1], c[2 * a], c[2 * b - 1], c[2 * b]
        local dx, dy = bx - ax, by - ay
        local len = sqrt(dx * dx + dy * dy)
        local far, fd = nil, eps
        for i = a + 1, b - 1 do
            local px, py = c[2 * i - 1], c[2 * i]
            local d
            if len < 1e-9 then d = sqrt((px - ax) ^ 2 + (py - ay) ^ 2)
            else d = abs(dx * (ay - py) - (ax - px) * dy) / len end
            if d > fd then far, fd = i, d end
        end
        if far then
            keep[far] = true
            stack[#stack + 1] = a; stack[#stack + 1] = far
            stack[#stack + 1] = far; stack[#stack + 1] = b
        end
    end
    local out = {}
    for i = 1, n do if keep[i] then out[#out + 1] = c[2 * i - 1]; out[#out + 1] = c[2 * i] end end
    return out
end

-- the eraser at (x, y), radius r (canvas units): every stroke cut where the disc passes. Returns
-- whether anything changed.
local function Cut(c, x, y, r)
    local runs, run, hit = {}, nil, false
    local function Close()
        if run and #run >= 4 then runs[#runs + 1] = run end
        run = nil
    end
    local n = #c
    if n == 2 then
        if (c[1] - x) ^ 2 + (c[2] - y) ^ 2 <= r * r then return {}, true end
        return { c }, false
    end
    for i = 1, n - 3, 2 do
        local ax, ay, bx, by = c[i], c[i + 1], c[i + 2], c[i + 3]
        local dx, dy = bx - ax, by - ay
        local fx, fy = ax - x, ay - y
        local A = dx * dx + dy * dy
        local B = 2 * (fx * dx + fy * dy)
        local C = fx * fx + fy * fy - r * r
        local t1, t2
        if A > 1e-12 then
            local disc = B * B - 4 * A * C
            if disc > 0 then
                local sq = sqrt(disc)
                t1, t2 = (-B - sq) / (2 * A), (-B + sq) / (2 * A)
                if t2 < 0 or t1 > 1 then t1, t2 = nil, nil end
            end
        elseif C <= 0 then
            t1, t2 = 0, 1
        end
        if not t1 then
            if not run then run = { ax, ay } end
            run[#run + 1] = bx; run[#run + 1] = by
        else
            hit = true
            if t1 > 0 then
                if not run then run = { ax, ay } end
                run[#run + 1] = ax + dx * t1; run[#run + 1] = ay + dy * t1
            end
            Close()
            if t2 < 1 then run = { ax + dx * t2, ay + dy * t2, bx, by } end
        end
    end
    Close()
    return runs, hit
end
local function Erase(x, y, scale)
    local s = Store()
    if not s then return false end
    local r = ERASE_PX / scale
    local out, changed = {}, false
    for _, st in ipairs(s.strokes) do
        local c = CanvasPts(st)
        local rr = r + (st.w or 3) / 2 / scale
        if c and c[1] then
            local runs, hit = Cut(c, x, y, rr)
            if hit then
                changed = true
                local n = ns.NodeOf(st.c)
                for _, run in ipairs(runs) do
                    local ns2 = NewStroke(run, st.col, st.w, n)
                    if ns2 then out[#out + 1] = ns2 end
                end
            else
                out[#out + 1] = st
            end
        else
            out[#out + 1] = st
        end
    end
    if changed then s.strokes = out end
    return changed
end

---------------------------------------------------------------------------
-- The catcher over the map while a tool is on: it takes the mouse (the wheel still zooms)
---------------------------------------------------------------------------
local catcher, ring
local function Snap(x0, y0, x, y)
    local dx, dy = x - x0, y - y0
    local a = math.atan2(dy, dx)
    local step = math.pi / 4
    a = floor(a / step + 0.5) * step
    local len = sqrt(dx * dx + dy * dy)
    return x0 + math.cos(a) * len, y0 + math.sin(a) * len
end
local function Finish()
    local s = Store()
    if not (live and s) then live = nil; return end
    local st
    if #live.pts >= 2 then
        local view, layer, scale = View()
        local pts = live.pts
        if live.free and scale then pts = Simplify(pts, SIMPLIFY_PX / scale) end
        st = NewStroke(pts, live.col, live.w)
    end
    live = nil
    if st then
        Remember()
        s.strokes[#s.strokes + 1] = st
        Recent(st.col)
    end
    Redraw()
end
D.Finish = Finish

local function Follow(self)
    local x, y, scale = Cursor()
    if not x then return end
    local s = Store()
    if D.tool == "free" and live and live.free then
        local c = live.pts
        local lx, ly = c[#c - 1], c[#c]
        if ((x - lx) ^ 2 + (y - ly) ^ 2) * scale * scale >= STEP_PX * STEP_PX then
            c[#c + 1] = x; c[#c + 1] = y
            local _, layer = View()
            DrawPts(layer, scale, { lx, ly, x, y }, live.col, live.w)     -- (just the new piece)
        end
    elseif D.tool == "line" and live then
        local c = live.pts
        local rx, ry = x, y
        if IsShiftKeyDown() then rx, ry = Snap(c[#c - 1], c[#c], x, y) end
        live.rubber = { rx, ry }
        Redraw()
    elseif D.tool == "erase" then
        if ring then
            local view, layer = View()
            ring:ClearAllPoints()
            ring:SetPoint("CENTER", layer, "TOPLEFT", x * scale, -y * scale)
        end
        if self.down and Erase(x, y, scale) then self.erased = true; Redraw() end
    end
end

local function Catcher()
    local view, layer, scale, level = View()
    if not view then return end
    if not catcher then
        catcher = CreateFrame("Frame", nil, view)
        catcher:SetAllPoints(view)
        ring = catcher:CreateTexture(nil, "OVERLAY")
        ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
        ring:SetTexCoord(0, 0.6, 0, 0.6)
        ring:Hide()
        catcher:EnableMouseWheel(true)
        catcher:SetScript("OnMouseWheel", function(_, d)         -- (the map's own zoom)
            local fn = view:GetScript("OnMouseWheel")
            if fn then fn(view, d) end
        end)
        catcher:SetScript("OnMouseDown", function(self, btn)
            local x, y = Cursor()
            if not x then return end
            local s = Store()
            if not s then return end
            -- the right button pans, as the left one does without a tool (CloudeMap.lua's drag)
            if btn == "RightButton" then
                if ns.PanStart then ns.PanStart(); self.panning = true end
                return
            end
            if D.tool == "free" and btn == "LeftButton" then
                live = { pts = { x, y }, col = s.col, w = s.w, free = true }
                self.down = true
            elseif D.tool == "line" then
                if btn == "LeftButton" then
                    if not live then
                        live = { pts = { x, y }, col = s.col, w = s.w }
                    else
                        local c = live.pts
                        local px, py = x, y
                        if IsShiftKeyDown() then px, py = Snap(c[#c - 1], c[#c], x, y) end
                        local _, _, scale = View()
                        -- a click on the first corner closes the shape and ends it
                        if #c >= 4 and ((px - c[1]) ^ 2 + (py - c[2]) ^ 2) * scale * scale <= 64 then
                            c[#c + 1] = c[1]; c[#c + 1] = c[2]
                            live.rubber = nil
                            Finish()
                            return
                        end
                        c[#c + 1] = px; c[#c + 1] = py
                    end
                end
            elseif D.tool == "erase" and btn == "LeftButton" then
                Remember()                                  -- (one undo for the whole stroke of the eraser)
                self.down = true
                local _, _, scale = View()
                self.erased = Erase(x, y, scale)
                if self.erased then Redraw() end
            end
        end)
        catcher:SetScript("OnMouseUp", function(self, btn)
            if btn == "RightButton" then
                local moved = self.panning and ns.PanStop and ns.PanStop()
                self.panning = nil
                -- (a right click that didn't pan: the end of a straight line)
                if not moved and D.tool == "line" and live then
                    live.rubber = nil
                    Finish()
                end
                return
            end
            if btn ~= "LeftButton" then return end
            if D.tool == "free" and live and live.free then Finish() end
            if D.tool == "erase" and self.down and not self.erased then tremove(undo) end
            if D.tool == "erase" and self.down and D.Paint then D.Paint() end
            self.down, self.erased = nil, nil
        end)
        catcher:SetScript("OnEnter", function(self)
            if D.tool == "erase" then ring:Show() end
            self:SetScript("OnUpdate", Follow)
        end)
        catcher:SetScript("OnLeave", function(self)
            ring:Hide()
            -- (still held outside: a freehand stroke ends where the pointer left)
            if D.tool == "free" and live and live.free then Finish(); self.down = nil end
            if not self.down then self:SetScript("OnUpdate", nil) end
            if live and live.rubber then live.rubber = nil; Redraw() end
        end)
    end
    catcher:SetFrameLevel((level or 2) + 34)                -- (over the pins, under the buttons)
    ring:SetSize(ERASE_PX * 2 + 6, ERASE_PX * 2 + 6)
    return catcher
end

local function SetTool(tool)
    if live then live.rubber = nil; Finish() end
    if catcher and catcher.panning then catcher.panning = nil; if ns.PanStop then ns.PanStop() end end
    -- (a tool picked with click through on: the map takes the mouse again)
    if tool and ns.db and ns.db.clickThrough and ns.SetClickThrough then ns.SetClickThrough(false) end
    D.tool = tool
    local c = Catcher()
    if not c then return end
    if tool then
        c:Show()
        c:EnableMouse(true)
        if c:IsMouseOver() then c:GetScript("OnEnter")(c) end
    else
        c:SetScript("OnUpdate", nil)
        c:EnableMouse(false)
        c:Hide()
        ring:Hide()
    end
    if D.Paint then D.Paint() end
end
D.SetTool = SetTool

---------------------------------------------------------------------------
-- Colour: HSV, as the picker works in it
---------------------------------------------------------------------------
local function HSV2RGB(h, s, v)
    h = (h % 1) * 6
    local i = floor(h)
    local f = h - i
    local p, q, t = v * (1 - s), v * (1 - s * f), v * (1 - s * (1 - f))
    if i == 0 then return v, t, p elseif i == 1 then return q, v, p elseif i == 2 then return p, v, t
    elseif i == 3 then return p, q, v elseif i == 4 then return t, p, v end
    return v, p, q
end
local function RGB2HSV(r, g, b)
    local mx, mn = max(r, g, b), min(r, g, b)
    local d = mx - mn
    local h = 0
    if d > 0 then
        if mx == r then h = ((g - b) / d) % 6
        elseif mx == g then h = (b - r) / d + 2
        else h = (r - g) / d + 4 end
        h = h / 6
    end
    return h, mx > 0 and d / mx or 0, mx
end
local function Hex(r, g, b) return ("%02X%02X%02X"):format(floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5)) end

---------------------------------------------------------------------------
-- The colour picker: a saturation/brightness square, a hue bar, an opacity bar, the new and the
-- old colour, a hex box, the palette and the colours used last
---------------------------------------------------------------------------
local function Grad(t, orient, a, b)
    t:SetTexture("Interface\\Buttons\\WHITE8X8")
    pcall(t.SetGradient, t, orient, CreateColor(a[1], a[2], a[3], a[4]), CreateColor(b[1], b[2], b[3], b[4]))
end
local function Picker(parent)
    if D.picker then return D.picker end
    local SQ, BAR = 128, 14
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(8 + SQ + 6 + BAR + 6 + BAR + 8 + 44 + 8, 8 + SQ + 6 + 18 + 6 + 2 * 15 + 4 + 15 + 8)
    f:EnableMouse(true)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.06, 0.06, 0.08, 0.96)
    if ns.SkinPanel then ns.SkinPanel(f, bg) end
    local h, sat, val, alpha = 0, 1, 1, 1

    -- the square: the hue, white to the left, black to the bottom
    local sq = CreateFrame("Frame", nil, f)
    sq:SetSize(SQ, SQ)
    sq:SetPoint("TOPLEFT", 8, -8)
    local base = sq:CreateTexture(nil, "ARTWORK", nil, 0); base:SetAllPoints()
    local white = sq:CreateTexture(nil, "ARTWORK", nil, 1); white:SetAllPoints()
    Grad(white, "HORIZONTAL", { 1, 1, 1, 1 }, { 1, 1, 1, 0 })
    local black = sq:CreateTexture(nil, "ARTWORK", nil, 2); black:SetAllPoints()
    Grad(black, "VERTICAL", { 0, 0, 0, 1 }, { 0, 0, 0, 0 })
    local mark = sq:CreateTexture(nil, "OVERLAY")
    mark:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder"); mark:SetTexCoord(0, 0.6, 0, 0.6)
    mark:SetSize(14, 14)

    -- the hue bar (red at the top, round the colours to red again) and the opacity bar
    local hue = CreateFrame("Frame", nil, f)
    hue:SetSize(BAR, SQ)
    hue:SetPoint("TOPLEFT", sq, "TOPRIGHT", 6, 0)
    local stops = { { 1, 0, 0 }, { 1, 1, 0 }, { 0, 1, 0 }, { 0, 1, 1 }, { 0, 0, 1 }, { 1, 0, 1 }, { 1, 0, 0 } }
    for i = 1, 6 do
        local t = hue:CreateTexture(nil, "ARTWORK")
        t:SetPoint("TOPLEFT", 0, -(i - 1) * SQ / 6)
        t:SetSize(BAR, SQ / 6)
        local a, b = stops[i], stops[i + 1]
        Grad(t, "VERTICAL", { b[1], b[2], b[3], 1 }, { a[1], a[2], a[3], 1 })      -- (bottom, top)
    end
    local hueMark = hue:CreateTexture(nil, "OVERLAY")
    hueMark:SetColorTexture(1, 1, 1, 1); hueMark:SetSize(BAR + 4, 2)
    local op = CreateFrame("Frame", nil, f)
    op:SetSize(BAR, SQ)
    op:SetPoint("TOPLEFT", hue, "TOPRIGHT", 6, 0)
    local opBack = op:CreateTexture(nil, "ARTWORK", nil, 0); opBack:SetAllPoints(); opBack:SetColorTexture(0.35, 0.35, 0.35, 1)
    local opCol = op:CreateTexture(nil, "ARTWORK", nil, 1); opCol:SetAllPoints()
    local opMark = op:CreateTexture(nil, "OVERLAY")
    opMark:SetColorTexture(1, 1, 1, 1); opMark:SetSize(BAR + 4, 2)

    -- the new colour over the old one
    local new = f:CreateTexture(nil, "ARTWORK"); new:SetSize(44, 30)
    new:SetPoint("TOPLEFT", op, "TOPRIGHT", 8, 0)
    local old = f:CreateTexture(nil, "ARTWORK"); old:SetSize(44, 30)
    old:SetPoint("TOPLEFT", new, "BOTTOMLEFT", 0, 0)
    local oldCol
    local oldBtn = CreateFrame("Button", nil, f); oldBtn:SetAllPoints(old)

    -- the hex box
    local hexBox = CreateFrame("EditBox", nil, f)
    hexBox:SetSize(64, 18)
    hexBox:SetPoint("TOPLEFT", sq, "BOTTOMLEFT", 0, -6)
    hexBox:SetFontObject("GameFontHighlightSmall")
    hexBox:SetAutoFocus(false)
    hexBox:SetMaxLetters(6)
    local hb = hexBox:CreateTexture(nil, "BACKGROUND"); hb:SetAllPoints(); hb:SetColorTexture(0, 0, 0, 0.6)
    local hexLabel = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hexLabel:SetPoint("RIGHT", hexBox, "LEFT", -2, 0); hexLabel:SetText("#")
    hexBox:SetTextInsets(4, 4, 0, 0)
    local alphaText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    alphaText:SetPoint("LEFT", hexBox, "RIGHT", 8, 0)

    local function Apply(skipHex)
        local r, g, b = HSV2RGB(h, sat, val)
        local s = Store()
        if s then s.col = { r, g, b, alpha } end
        base:SetColorTexture(HSV2RGB(h, 1, 1))
        mark:ClearAllPoints(); mark:SetPoint("CENTER", sq, "BOTTOMLEFT", sat * SQ, val * SQ)
        hueMark:ClearAllPoints(); hueMark:SetPoint("CENTER", hue, "TOPLEFT", BAR / 2, -h * SQ)
        opMark:ClearAllPoints(); opMark:SetPoint("CENTER", op, "TOPLEFT", BAR / 2, -(1 - alpha) * SQ)
        Grad(opCol, "VERTICAL", { r, g, b, 0 }, { r, g, b, 1 })
        new:SetColorTexture(r, g, b, alpha)
        if not skipHex then hexBox:SetText(Hex(r, g, b)) end
        alphaText:SetText(("%d%%"):format(floor(alpha * 100 + 0.5)))
        if D.Paint then D.Paint() end
    end
    local function SetRGB(r, g, b, a)
        h, sat, val = RGB2HSV(r, g, b)
        if a then alpha = a end
        Apply()
    end
    oldBtn:SetScript("OnClick", function() if oldCol then SetRGB(oldCol[1], oldCol[2], oldCol[3], oldCol[4]) end end)
    hexBox:SetScript("OnEnterPressed", function(self)
        local t = (self:GetText() or ""):gsub("[^%x]", "")
        if #t == 6 then
            SetRGB(tonumber(t:sub(1, 2), 16) / 255, tonumber(t:sub(3, 4), 16) / 255, tonumber(t:sub(5, 6), 16) / 255)
        end
        self:ClearFocus()
    end)
    hexBox:SetScript("OnEscapePressed", function(self) self:ClearFocus(); Apply() end)

    -- dragging in the square or along a bar (the pointer is followed only while held)
    local function Drag(area, fn)
        area:EnableMouse(true)
        local function At()
            local x, y = GetCursorPosition()
            local es = area:GetEffectiveScale()
            local l, b, w, ht = area:GetLeft(), area:GetBottom(), area:GetWidth(), area:GetHeight()
            fn(max(0, min(1, (x / es - l) / w)), max(0, min(1, (y / es - b) / ht)))
            Apply()
        end
        area:SetScript("OnMouseDown", function(self) At(); self:SetScript("OnUpdate", At) end)
        area:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
        area:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
    end
    Drag(sq, function(x, y) sat, val = x, y end)
    Drag(hue, function(_, y) h = 1 - y end)
    Drag(op, function(_, y) alpha = y end)

    -- the palette and the colours used last
    local swatches = {}
    local function Swatch(i, col, x, y)
        local b = swatches[i]
        if not b then
            b = CreateFrame("Button", nil, f)
            b:SetSize(13, 13)
            b.t = b:CreateTexture(nil, "ARTWORK"); b.t:SetPoint("TOPLEFT", 1, -1); b.t:SetPoint("BOTTOMRIGHT", -1, 1)
            local edge = b:CreateTexture(nil, "BACKGROUND"); edge:SetAllPoints(); edge:SetColorTexture(0, 0, 0, 1)
            b:SetScript("OnClick", function(self) SetRGB(self.col[1], self.col[2], self.col[3]) end)
            swatches[i] = b
        end
        b.col = col
        b.t:SetColorTexture(col[1], col[2], col[3], 1)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
        b:Show()
    end
    local recentLabel = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    function f.Fill()
        local y0 = -(8 + SQ + 6 + 18 + 6)
        for i, col in ipairs(PALETTE) do
            Swatch(i, col, 8 + ((i - 1) % 8) * 15, y0 - floor((i - 1) / 8) * 15)
        end
        local s = Store()
        local yR = y0 - 2 * 15 - 4
        recentLabel:ClearAllPoints(); recentLabel:SetPoint("TOPLEFT", f, "TOPLEFT", 8 + 8 * 15 + 4, yR - 1)
        recentLabel:SetText((s and #s.recent > 0) and "last used" or "")
        local k = #PALETTE
        for i, col in ipairs(s and s.recent or {}) do
            k = k + 1
            Swatch(k, col, 8 + (i - 1) * 15, yR)
        end
        for i = k + 1, #swatches do swatches[i]:Hide() end
    end
    f:SetScript("OnShow", function()
        local s = Store()
        local c = s and s.col or { 1, 1, 1, 1 }
        oldCol = { c[1], c[2], c[3], c[4] or 1 }
        old:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
        alpha = c[4] or 1
        SetRGB(c[1], c[2], c[3])
        f.Fill()
    end)
    f:Hide()
    D.picker = f
    return f
end

---------------------------------------------------------------------------
-- Saved drawings: what is on the map now, kept under a name; loaded back in place of what is
-- on the map (or added to it). Strokes are never changed in place, so a save is a list of the same
-- strokes (copied, so a later load can't be changed by drawing on).
---------------------------------------------------------------------------
local function CopyStroke(st)
    local p = {}
    for i, v in ipairs(st.p) do p[i] = v end
    return { c = st.c, col = { st.col[1], st.col[2], st.col[3], st.col[4] }, w = st.w, p = p }
end
function D.Save(name)
    local s = Store()
    if not (s and type(name) == "string") then return end
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" or #s.strokes == 0 then return end         -- (nothing on the map: nothing to keep)
    local list = {}
    for i, st in ipairs(s.strokes) do list[i] = CopyStroke(st) end
    s.saved[name] = { strokes = list, at = time and time() or 0 }
    return name
end
function D.Load(name, add)
    local s = Store()
    local sv = s and s.saved[name]
    if not sv then return end
    Remember()                                      -- (undo brings back what was there)
    local list = add and { unpack(s.strokes) } or {}
    for _, st in ipairs(sv.strokes) do list[#list + 1] = CopyStroke(st) end
    s.strokes = list
    if s.hidden then s.hidden = nil end
    Redraw()
    if D.Paint then D.Paint() end
end
function D.Delete(name)
    local s = Store()
    if s then s.saved[name] = nil end
end
local function SavedNames()
    local s = Store()
    local t = {}
    for name in pairs(s and s.saved or {}) do t[#t + 1] = name end
    table.sort(t, function(a, b) return a:lower() < b:lower() end)
    return t
end

-- the name box for a save: Enter saves, Esc closes
local nameBox
local function AskName(anchor)
    if not nameBox then
        local f = CreateFrame("Frame", nil, anchor)
        f:SetSize(220, 52)
        f:EnableMouse(true)
        local bg = f:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.06, 0.06, 0.08, 0.96)
        if ns.SkinPanel then ns.SkinPanel(f, bg) end
        local label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        label:SetPoint("TOPLEFT", 8, -6)
        label:SetText("Save the drawing as (Enter saves, Esc closes):")
        local eb = CreateFrame("EditBox", nil, f)
        eb:SetSize(204, 20)
        eb:SetPoint("TOPLEFT", 8, -24)
        eb:SetFontObject("GameFontHighlight")
        eb:SetAutoFocus(false)
        eb:SetMaxLetters(40)
        eb:SetTextInsets(4, 4, 0, 0)
        local eg = eb:CreateTexture(nil, "BACKGROUND"); eg:SetAllPoints(); eg:SetColorTexture(0, 0, 0, 0.6)
        eb:SetScript("OnEnterPressed", function(self)
            local saved = D.Save(self:GetText() or "")
            self:ClearFocus()
            f:Hide()
            print(saved and ("|cff33ccffCloudeMap:|r drawing saved as \"%s\"."):format(saved)
                or "|cff33ccffCloudeMap:|r nothing saved (no name, or nothing drawn on the map).")
        end)
        eb:SetScript("OnEscapePressed", function(self) self:ClearFocus(); f:Hide() end)
        f.eb = eb
        nameBox = f
    end
    nameBox:SetParent(anchor)
    nameBox:ClearAllPoints()
    nameBox:SetPoint("BOTTOMRIGHT", anchor, "TOPRIGHT", 0, 6)
    nameBox:SetFrameLevel(anchor:GetFrameLevel() + 10)
    local n = #SavedNames() + 1
    nameBox.eb:SetText(("Drawing %d"):format(n))
    nameBox:Show()
    nameBox.eb:SetFocus()
    nameBox.eb:HighlightText()
end

-- the list of saved drawings (a button's menu, as GatherMate's)
local function FillSaved(menu)
    local items = { { kind = "action", text = "Save what is on the map...", click = function()
        menu:Hide()
        if D.saveBtn then AskName(D.saveBtn) end
    end, tip = "Keep the drawings on the map now under a name." } }
    local names = SavedNames()
    if #names > 0 then
        items[#items + 1] = { kind = "head", text = "Saved drawings" }
        local s = Store()
        for _, name in ipairs(names) do
            local sv = s.saved[name]
            items[#items + 1] = { kind = "action", text = ("%s  |cff999999(%d)|r"):format(name, #sv.strokes),
                tip = "Click: load it in place of what is on the map (Undo brings that back).\nShift+click: add it to what is on the map.\nCtrl+click: delete it.",
                click = function()
                    if IsControlKeyDown() then
                        D.Delete(name)
                        FillSaved(menu)
                    else
                        D.Load(name, IsShiftKeyDown())
                        menu:Hide()
                    end
                end }
        end
    else
        items[#items + 1] = { kind = "head", text = "|cff999999No saved drawings yet.|r" }
    end
    ns.FillMenu(menu, items)
end

---------------------------------------------------------------------------
-- The row of buttons, above the map's own (the pencil button opens and closes it)
---------------------------------------------------------------------------
local function Count()
    local s = Store()
    local n, p = 0, 0
    for _, st in ipairs(s and s.strokes or {}) do n = n + 1; p = p + #st.p / 2 end
    return n, p
end

ns.uiHooks = ns.uiHooks or {}
ns.uiHooks[#ns.uiHooks + 1] = function(ui)
    if not (ui.MakeButton and ui.tools) then return end
    local tools = ui.tools
    local row = CreateFrame("Frame", nil, tools)
    row:SetPoint("BOTTOMRIGHT", tools, "TOPRIGHT", 0, 4)
    row:SetSize(1, 22)
    row:Hide()
    local btns = {}
    local function Add(icon, tip, fn)
        local b
        b = ui.MakeButton(row, "", 22, function() fn(b) end, tip, icon)
        btns[#btns + 1] = b
        return b
    end
    local function Layout()
        local x, h = 0, 22
        for _, b in ipairs(btns) do
            b:ClearAllPoints()
            b:SetPoint("RIGHT", row, "RIGHT", -x, 0)
            x = x + b:GetWidth() + 3
            h = max(h, b:GetHeight() or 22)
        end
        row:SetSize(max(x, 1), h)
    end

    local freeBtn = Add("Interface\\Icons\\INV_Feather_05",
        "Freehand: hold the left button and draw.\nThe right button held pans the map.\nA click here again: the tool off.",
        function() SetTool(D.tool ~= "free" and "free" or nil) end)
    local lineBtn = Add("Interface\\Icons\\INV_Spear_02",
        "Straight lines: a click for each corner, Shift for steps of 45 degrees.\nA right click, or a click on the first corner, ends it.\nThe right button held pans the map.\nA click here again: the tool off.",
        function() SetTool(D.tool ~= "line" and "line" or nil) end)
    local eraseBtn = Add("Interface\\Icons\\INV_Misc_Bandage_08",
        "Eraser: hold the left button over a drawing, it cuts it where it passes.\nThe right button held pans the map.\nA click here again: the tool off.",
        function() SetTool(D.tool ~= "erase" and "erase" or nil) end)
    local colBtn = Add("Interface\\Buttons\\WHITE8X8", "Colour: the picker, the palette and the colours used last.",
        function()
            local p = Picker(row)
            p:ClearAllPoints()
            p:SetPoint("BOTTOMRIGHT", row, "TOPRIGHT", 0, 4)
            p:SetFrameLevel(row:GetFrameLevel() + 10)
            p:SetShown(not p:IsShown())
        end)
    local widthBtn = Add("Interface\\Buttons\\WHITE8X8", "Width of the line: a click for the next one (right click: back).",
        function() end)
    widthBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    widthBtn:SetScript("OnClick", function(_, mb)
        local s = Store()
        if not s then return end
        local k = 1
        for i, w in ipairs(WIDTHS) do if w == s.w then k = i end end
        k = mb == "RightButton" and ((k - 2) % #WIDTHS + 1) or (k % #WIDTHS + 1)
        s.w = WIDTHS[k]
        D.Paint()
    end)
    local undoBtn = Add("Interface\\Icons\\INV_Misc_PocketWatch_01", "Undo the last change.",
        function() D.Undo() end)
    local clearBtn
    clearBtn = Add("Interface\\Icons\\INV_Misc_Bomb_02", "Clear every drawing: a click, then a second one within 3 seconds.\n(Undo brings them back.)",
        function()
            if clearBtn.armed and GetTime() - clearBtn.armed < 3 then
                clearBtn.armed = nil
                local s = Store()
                if s and #s.strokes > 0 then Remember(); s.strokes = {}; Redraw() end
            else
                clearBtn.armed = GetTime()
            end
            D.Paint()
        end)
    local hideBtn = Add("Interface\\Icons\\Spell_Shadow_DetectInvisibility", "Show or hide the drawings.",
        function()
            local s = Store()
            if not s then return end
            s.hidden = (not s.hidden) or nil
            if s.hidden then SetTool(nil) end
            Redraw(); D.Paint()
        end)
    local savedToggle = ns.ButtonMenu and ns.ButtonMenu(FillSaved)
    local saveBtn = Add("Interface\\Icons\\INV_Misc_Book_09", "Saved drawings: save what is on the map under a name, or load one.\nSaves are shared by all your characters.",
        function(b) if savedToggle then savedToggle(b) end end)
    D.saveBtn = saveBtn
    -- (the width's dot and the colour, over those two buttons' own picture)
    local wdot = widthBtn:CreateTexture(nil, "OVERLAY")
    if not pcall(wdot.SetAtlas, wdot, "WhiteCircle-RaidBlips", false) then wdot:SetTexture("Interface\\Buttons\\WHITE8X8") end
    wdot:SetPoint("CENTER")

    function D.Paint()
        local s = Store()
        if not s then return end
        freeBtn.SetOn(D.tool == "free")
        lineBtn.SetOn(D.tool == "line")
        eraseBtn.SetOn(D.tool == "erase")
        undoBtn.SetOn(#undo > 0)
        clearBtn.SetOn(clearBtn.armed and GetTime() - clearBtn.armed < 3)
        hideBtn.SetOn(not s.hidden)
        local c = s.col
        if colBtn.icon then colBtn.icon:SetDesaturated(false); colBtn.icon:SetVertexColor(c[1], c[2], c[3], 1) end
        if widthBtn.icon then widthBtn.icon:SetDesaturated(false); widthBtn.icon:SetVertexColor(0.12, 0.12, 0.12, 1) end
        wdot:SetSize(s.w + 2, s.w + 2)
        wdot:SetVertexColor(c[1], c[2], c[3], 1)
    end

    -- the pencil in the map's row: opens and closes the drawing row
    local drawBtn
    drawBtn = ui.MakeButton(tools, "", 22, function()
        D.open = not D.open
        row:SetShown(D.open)
        if not D.open then
            SetTool(nil)
            if D.picker then D.picker:Hide() end
            if nameBox then nameBox:Hide() end
        else
            -- (over the map's other layers, so the catcher under them never takes their clicks)
            local _, _, _, level = View()
            if level and tools:GetFrameLevel() <= level + 36 then
                tools:SetFrameLevel(level + 40)
                for _, b in ipairs(tools.list or {}) do b:SetFrameLevel(tools:GetFrameLevel() + 6) end
            end
            row:SetFrameLevel(tools:GetFrameLevel() + 2)
            for _, b in ipairs(btns) do b:SetFrameLevel(row:GetFrameLevel() + 2) end
        end
        drawBtn.SetOn(D.open)
        Layout()
        D.Paint()
    end, "Drawing: freehand, straight lines, eraser and colours, in a row above these buttons.\nEach character has its own drawing; saved drawings are shared by all of them.",
        "Interface\\Icons\\INV_Misc_Note_02")
    drawBtn.SetOn(false)
    ns.drawOpen = function() return D.open end
    if ns.ToolAdd then ns.ToolAdd(drawBtn, "draw")
    else tools.list[#tools.list + 1] = drawBtn; tools.Layout() end
    if ns.Skin then ns.Skin(function() Layout(); if D.Paint then D.Paint() end end) end
    Layout()
    D.Paint()

    -- placed again on every zoom; shown from the start
    local M = Map()
    if M and M.OnRedraw then M.OnRedraw(function() Redraw() end) end
    if M and M.Status then
        M.Status(function()
            local n, p = Count()
            return ("drawings: %d strokes, %d points%s, tool %s"):format(n, p, (Store() or {}).hidden and " (hidden)" or "", tostring(D.tool or "off"))
        end)
    end
    Redraw()
end
