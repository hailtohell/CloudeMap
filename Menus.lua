local ADDON, ns = ...

---------------------------------------------------------------------------
-- The lists beside the Options menu: scrolling when taller than the screen, and the Pins list
-- (one entry per pin type, each with a size and an opacity slider under it when opened).
-- (CloudeMap.lua is at Lua's limit of locals; this lives here)
---------------------------------------------------------------------------

local floor, min, max, abs = math.floor, math.min, math.max, math.abs
local function clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end

local WHEEL = 40                     -- pixels a wheel step scrolls
local ROOM = 0.85                    -- of the screen's height: the tallest a list gets

---------------------------------------------------------------------------
-- Scrolling. ns.ScrollBody(panel) gives the panel a body to put its rows on (inside a scroll
-- frame filling it); ns.FitScroll(panel, w, h) sizes it for a body of w x h: as tall as that,
-- or the screen's ROOM with the wheel scrolling it and a thin bar at its right edge.
---------------------------------------------------------------------------
local function Bar(f)
    local sf, bar = f.scroll, f.bar
    local range = f.range or 0          -- (ours: the scroll frame's own is only known a frame later)
    if range <= 0 then bar:Hide() return end
    local h = f:GetHeight()
    local bh = max(20, h * h / (h + range))
    bar:SetHeight(bh)
    bar:ClearAllPoints()
    bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -((h - bh) * (sf:GetVerticalScroll() or 0) / range))
    bar:Show()
end

function ns.ScrollBody(f)
    if f.body then return f.body end
    local sf = CreateFrame("ScrollFrame", nil, f)
    sf:SetPoint("TOPLEFT")
    sf:SetPoint("BOTTOMRIGHT")
    local body = CreateFrame("Frame", nil, sf)
    body:SetSize(1, 1)
    sf:SetScrollChild(body)
    local bar = f:CreateTexture(nil, "OVERLAY")
    bar:SetWidth(3)
    bar:SetColorTexture(1, 0.82, 0, 0.6)
    bar:Hide()
    f.scroll, f.body, f.bar = sf, body, bar
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, d)
        local range = f.range or 0
        self:SetVerticalScroll(clamp((self:GetVerticalScroll() or 0) - d * WHEEL, 0, range))
        Bar(f)
    end)
    return body
end

function ns.FitScroll(f, w, h)
    local body = ns.ScrollBody(f)
    local room = floor((UIParent:GetHeight() or 768) * ROOM)
    local over = h > room
    body:SetSize(w, h)
    f:SetSize(w + (over and 6 or 0), over and room or h)
    local sf = f.scroll
    if sf.UpdateScrollChildRect then sf:UpdateScrollChildRect() end
    local range = over and (h - room) or 0
    f.range = range
    sf:SetVerticalScroll(clamp(sf:GetVerticalScroll() or 0, 0, range))
    Bar(f)
end

---------------------------------------------------------------------------
-- A small slider on one line: its name and value on the left, the bar on the right.
-- Right-click puts it back to 100%.
---------------------------------------------------------------------------
local function MiniSlider(parent, lo, hi, step, get, set, text)
    local s = CreateFrame("Slider", nil, parent)
    s:SetOrientation("HORIZONTAL")
    s:SetSize(110, 14)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetJustifyH("LEFT")
    s.label = label
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT"); track:SetPoint("RIGHT"); track:SetHeight(4)
    track:SetColorTexture(1, 1, 1, 0.2)
    local thumb = s:CreateTexture(nil, "ARTWORK")
    s:SetThumbTexture(thumb)
    local vb = ns.VanillaBackdrop and ns.VanillaBackdrop(s, "slider", s:GetFrameLevel())
    local function Look(v)
        s:SetHeight(v and 17 or 14)
        track:SetShown(not v)
        if vb then vb:SetShown(v) end
        if v then
            thumb:SetTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
            thumb:SetTexCoord(0, 1, 0, 1)
            thumb:SetSize(32, 32)
        else
            thumb:SetColorTexture(1, 0.82, 0, 1)
            thumb:SetSize(10, 14)
        end
    end
    if ns.Skin then ns.Skin(Look) else Look(false) end
    s:SetMinMaxValues(lo, hi)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    s:EnableMouse(true)
    s:SetScript("OnValueChanged", function(_, v)
        if s.quiet then return end
        -- (the right button only resets: held and moved, it must not move the bar)
        if s.rightHeld then
            if v ~= s.rightKeep then s.quiet = true; s:SetValue(s.rightKeep); s.quiet = nil end
            return
        end
        v = clamp(floor(v / step + 0.5) * step, lo, hi)
        set(v)
        label:SetText(text(v))
    end)
    s:SetScript("OnMouseDown", function(_, button)
        if button == "RightButton" then s.rightHeld, s.rightKeep = true, s:GetValue() end
    end)
    s:SetScript("OnMouseUp", function(_, button)
        if button ~= "RightButton" then return end
        s.rightHeld = nil
        s:SetValue(1)
    end)
    function s.Sync()
        local v = get()
        s.quiet = true
        s:SetValue(clamp(v, lo, hi))
        s.quiet = nil
        label:SetText(text(v))
    end
    return s
end

---------------------------------------------------------------------------
-- A pin type's own size and opacity (Options -> Pins, the + by its entry): db.pinLook[id] =
-- { s = size, a = opacity }, both 1 unless changed. CloudeMap.lua's DrawPins reads ns.PinLook.
---------------------------------------------------------------------------
function ns.PinLook(id)
    local t = ns.db and ns.db.pinLook
    t = t and t[id]
    if not t then return 1, 1 end
    return t.s or 1, t.a or 1
end

local function SetLook(id, key, v)
    local db = ns.db
    db.pinLook = db.pinLook or {}
    local t = db.pinLook[id] or {}
    if v == 1 then v = nil end
    t[key] = v
    db.pinLook[id] = (t.s or t.a) and t or nil
    if ns.pins and ns.pins.onChange then ns.pins.onChange() end
end

local function Pct(name) return function(v) return ("%s: %d%%"):format(name, floor(v * 100 + 0.5)) end end

---------------------------------------------------------------------------
-- The Pins list: one checkbox per category in the registry. Categories drawn for other addons go
-- in a list of their own, opened from the "Addons" entry at the bottom: one checkbox each,
-- under the addon's name when it has more than one. Pins read from the HereBeDragons library (one
-- entry per addon, "Unknown addon N" where it can't be told) go in a third list, opened from
-- "Other addons" at the bottom of that one. Each checkbox has a + at its right: open, the
-- entry grows to hold the type's size and opacity sliders (in the same list).
-- rows: CloudeMap.lua's menuRows (rows kept between refreshes; rows.panel: the addons list,
-- rows.panel2: the library's ones);
-- refresh: this list's refresh, called again after a click.
---------------------------------------------------------------------------
local LOOK_H = 46                    -- the height the sliders add to an open entry

-- Which entries are open (shared: a pin type open in the Pins list is open in Favorites too),
-- and each list's sliders, by its body and the pin type
ns.openLook = ns.openLook or {}
local lookCache = {}
ns.lookCache = lookCache              -- (tests)

local function LookFor(id, parent)
    local byId = lookCache[parent]
    if not byId then byId = {}; lookCache[parent] = byId end
    local l = byId[id]
    if l then return l end
    l = {}
    l.s = MiniSlider(parent, 0.5, 2, 0.05, function() return (ns.PinLook(id)) end,
        function(v) SetLook(id, "s", v) end, Pct("Size"))
    l.a = MiniSlider(parent, 0.1, 1, 0.05, function() local _, a = ns.PinLook(id); return a end,
        function(v) SetLook(id, "a", v) end, Pct("Opacity"))
    byId[id] = l
    return l
end
local function HideLook(l) l.s:Hide(); l.s.label:Hide(); l.a:Hide(); l.a.label:Hide() end

-- the + (or -) at a row's right that opens its pin type's sliders; row.lookId is the type,
-- row.lookRefresh lays its list out again
local function AddMore(row)
    if row.more then return row.more end
    local x = CreateFrame("Button", nil, row)
    x:SetSize(14, 14)
    x:SetPoint("RIGHT", -4, 0)
    x:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
    x:SetScript("OnClick", function()
        local id = row.lookId
        if not id then return end
        ns.openLook[id] = not ns.openLook[id] or nil
        if row.lookRefresh then row.lookRefresh() end
    end)
    x:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(ns.openLook[row.lookId or ""] and "Hide its size and opacity" or "Size and opacity of these pins", 1, 1, 1)
        GameTooltip:Show()
    end)
    x:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    row.more = x
    return x
end

-- a row of pin type id: its + set, and (open) its sliders laid under it, from yBelow down, x0 in;
-- placed[] notes the sliders in use. Returns the height they add and the width they need.
function ns.LookRow(row, parent, id, yBelow, x0, placed, refresh)
    local x = AddMore(row)
    row.lookId, row.lookRefresh = id, refresh
    local open = ns.openLook[id]
    x:SetNormalTexture(open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
    x:SetPushedTexture(open and "Interface\\Buttons\\UI-MinusButton-Down" or "Interface\\Buttons\\UI-PlusButton-Down")
    x:Show()
    if not open then return 0, 0 end
    local l = LookFor(id, parent)
    placed[l] = true
    for k, sl in ipairs({ l.s, l.a }) do
        local sy = yBelow - 4 - (k - 1) * 21
        sl.label:ClearAllPoints()
        sl.label:SetPoint("TOPLEFT", parent, "TOPLEFT", x0, sy - 2)
        sl:ClearAllPoints()
        sl:SetPoint("TOPLEFT", parent, "TOPLEFT", x0 + 84, sy)
        sl.Sync()
        sl:Show(); sl.label:Show()
    end
    return LOOK_H, x0 + 84 + 110 + 12
end

-- a row that is not a pin type: no +
function ns.NoLookRow(row)
    if row.more then row.more:Hide() end
    row.lookId = nil
end

-- the sliders of a list's entries not open now, hidden
function ns.LookDone(parent, placed)
    for _, l in pairs(lookCache[parent] or {}) do if not placed[l] then HideLook(l) end end
end

-- A slider entry in a FillMenu list (a Looks slider starred into Favorites): one per item and
-- list, its name and value at x, the bar at the row's right. Returns the width it needs.
local sliderCache = {}
function ns.SliderRow(row, parent, it, x, placed)
    local byItem = sliderCache[parent]
    if not byItem then byItem = {}; sliderCache[parent] = byItem end
    local sl = byItem[it]
    if not sl then
        sl = MiniSlider(parent, it.lo, it.hi, it.step, it.get, it.set, it.text)
        byItem[it] = sl
    end
    placed[sl] = true
    sl.label:ClearAllPoints()
    sl.label:SetPoint("LEFT", row, "LEFT", x, 0)
    sl:ClearAllPoints()
    sl:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    sl:SetFrameLevel(row:GetFrameLevel() + 2)
    sl.Sync()
    sl:Show(); sl.label:Show()
    return x + (sl.label:GetStringWidth() or 0) + 16 + 110 + 10
end

function ns.SliderDone(parent, placed)
    for _, sl in pairs(sliderCache[parent] or {}) do
        if not placed[sl] then sl:Hide(); sl.label:Hide() end
    end
end

local function B_HasLib() return ns.bridge and ns.bridge.HasPinLib and ns.bridge.HasPinLib() or false end

function ns.PinMenuFill(pinMenu, rows, refresh)
    local P = ns.pins
    if not (pinMenu and P) then return end
    rows.sub, rows.sub2 = rows.sub or {}, rows.sub2 or {}
    local main = ns.ScrollBody(pinMenu)
    local subBody
    local function Row(list, i, parent)
        local row = list[i]
        if row then return row end
        row = CreateFrame("Button", nil, parent)
        row:SetHeight(20)
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetPoint("TOPLEFT"); hl:SetPoint("BOTTOMRIGHT")
        hl:SetColorTexture(1, 1, 1, 0.08)
        row.box = row:CreateTexture(nil, "ARTWORK")
        row.box:SetSize(18, 18)
        row.box:SetPoint("LEFT", 6, 0)
        row.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
        row.check = row:CreateTexture(nil, "OVERLAY")
        row.check:SetSize(18, 18)
        row.check:SetPoint("CENTER", row.box, "CENTER", 0, 0)
        row.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        AddMore(row)
        row:SetScript("OnClick", function(self)
            if self.open then self.open() return end
            if self.all then P.SetAllOff(not P.AllOff()); refresh() return end
            if not self.id then return end
            if P.AllOff() then P.SetTemp(self.id, not P.IsTemp(self.id))     -- shown for now, the saved choice untouched
            else P.SetEnabled(self.id, not P.IsChecked(self.id)) end
            refresh()
        end)
        row:SetScript("OnEnter", function(self)
            if self.open then self.open() return end
            local sub, sub2 = rows.panel, rows.panel2
            if self.main then
                if sub then sub:Hide() end
            elseif sub2 and self.inSub then sub2:Hide() end
        end)
        list[i] = row
        return row
    end
    local placed = {}
    -- kind: "pin" (a checkbox), "all" (the switch for every pin), "head" (an addon's name),
    -- "more" (opens the addons list). With every pin off, the ticks are the ones shown for now
    -- (the saved choices wait, untouched, for all to be switched back on).
    -- Returns the width it needs and the height it takes.
    local allOff = P.AllOff()
    local function Put(row, parent, y, kind, id, text, indent)
        row.id, row.open, row.all = kind == "pin" and id or nil, nil, kind == "all" or nil
        row.main = parent == main or nil
        row.inSub = parent == subBody or nil
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, y)
        row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -4, y)
        local h = kind == "head" and 16 or (kind == "all" and allOff) and 30 or 18
        row:SetHeight(h)
        row.label:ClearAllPoints()
        row:EnableMouse(kind ~= "head")
        -- (a pin type's star, left of its checkbox: Favorites)
        ns.SetStar(row, kind == "pin" and ("pin:" .. id) or nil, 4 + (indent or 0))
        local starPad = kind == "pin" and 18 or 0
        if kind == "pin" or kind == "all" then
            row.box:ClearAllPoints()
            row.box:SetPoint("LEFT", 6 + (indent or 0) + starPad, 0)
            row.box:Show()
            row.label:SetPoint("LEFT", row.box, "RIGHT", 4, 0)
            local on = kind == "all" and not allOff or (kind == "pin" and (allOff and P.IsTemp(id) or not allOff and P.IsChecked(id)))
            if on then row.check:Show() else row.check:Hide() end
            if kind == "pin" and allOff and on then row.label:SetTextColor(0.6, 0.85, 1)       -- shown for now
            else row.label:SetTextColor(on and 1 or 0.6, on and 1 or 0.6, on and 1 or 0.6) end
        else
            row.box:Hide(); row.check:Hide()
            row.label:SetPoint("LEFT", 8, 0)
            if kind == "head" then row.label:SetTextColor(1, 0.82, 0) else row.label:SetTextColor(1, 1, 1) end
        end
        row.label:SetText(text)
        row.label:SetJustifyH("LEFT")
        row:Show()
        local w = (row.label:GetStringWidth() or 0) + (kind == "pin" and 58 + starPad + (indent or 0) or 24)
        if kind == "pin" then
            local eh, ew = ns.LookRow(row, parent, id, y - h, 48 + (indent or 0), placed, refresh)
            h, w = h + eh, max(w, ew)
        else
            ns.NoLookRow(row)
        end
        return w, h
    end
    local function Label(c, short)
        local name = c.name
        if short and c.addon and name:sub(1, #c.addon + 2) == c.addon .. ": " then name = name:sub(#c.addon + 3) end
        return c.noCount and name or ("%s |cff888888(%d)|r"):format(name, #c.pins)
    end

    -- the main list, under the switch for every pin
    local y, widest, n = -4, 120, 1
    local w, h = Put(Row(rows, 1, main), main, y, "all", nil,
        allOff and "All pins |cff888888(off: tick any to show just those for now;\nyour saved choices come back when this is on)|r" or "All pins")
    widest = max(widest, w)
    y = y - h - 2
    local addons, byAddon = {}, {}
    for _, id in ipairs(P.order) do
        local c = P.cats[id]
        if c.addon then
            if not byAddon[c.addon] then byAddon[c.addon] = {}; addons[#addons + 1] = c.addon end
            local t = byAddon[c.addon]
            t[#t + 1] = id
        else
            n = n + 1
            w, h = Put(Row(rows, n, main), main, y, "pin", id, Label(c))
            widest = max(widest, w)
            y = y - h
        end
    end
    local more
    if #addons > 0 then
        n = n + 1
        more = Row(rows, n, main)
        widest = max(widest, (Put(more, main, y - 2, "more", nil, "Addons   >")))
        y = y - 20
    end
    for i = n + 1, #rows do rows[i]:Hide() end
    ns.FitScroll(pinMenu, widest + 4, -y + 4)

    -- a list beside its entry (in the list "from"): to the right if the screen has room, else to the left
    local function Panel(key, owner)
        local f = rows[key]
        if f then return f end
        f = CreateFrame("Frame", nil, owner)
        ns.Strata(f, "menu")
        f:SetFrameLevel(owner:GetFrameLevel() + 10)
        f:SetClampedToScreen(true)
        f:EnableMouse(true)
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.05, 0.05, 0.07, 0.95)
        if ns.SkinPanel then ns.SkinPanel(f, bg) end
        f:Hide()
        rows[key] = f
        return f
    end
    local function Opener(entry, from, f, also)
        return function()
            if also then also:Hide() end
            local es = from:GetEffectiveScale()
            local room = (UIParent:GetRight() or 0) * UIParent:GetEffectiveScale() - (from:GetRight() or 0) * es
            f:ClearAllPoints()
            -- (against the list's edge, no gap, its top level with the entry's)
            local dy = ((entry:GetTop() or 0) - (from:GetTop() or 0)) + 4
            if room >= f:GetWidth() * es then
                f:SetPoint("TOPLEFT", from, "TOPRIGHT", 0, dy)
            else
                f:SetPoint("TOPRIGHT", from, "TOPLEFT", 0, dy)
            end
            f:Show()
        end
    end
    -- one list's addons: a name over its types when it has more than one
    local function Fill(list, body, names, startY)
        local sy, sw, k = startY, 120, 0
        for _, name in ipairs(names) do
            local ids = byAddon[name]
            if #ids > 1 then
                k = k + 1
                sw = max(sw, (Put(Row(list, k, body), body, sy, "head", nil, name)))
                sy = sy - 16
            end
            for _, id in ipairs(ids) do
                k = k + 1
                w, h = Put(Row(list, k, body), body, sy, "pin", id, Label(P.cats[id], #ids > 1), #ids > 1 and 10 or 0)
                sw = max(sw, w)
                sy = sy - h
            end
            sy = sy - 2
        end
        return sy, sw, k
    end

    local sub, sub2 = rows.panel, rows.panel2
    if not more then
        if sub then sub:Hide() end
    else
        sub = Panel("panel", pinMenu)
        subBody = ns.ScrollBody(sub)
        -- (pins read from the HereBeDragons library, one entry per addon found there: a list of
        -- their own, "Other addons" at the bottom)
        local known, unknown = {}, nil
        for _, name in ipairs(addons) do
            local ids = byAddon[name]
            if #ids == 1 and ids[1]:find("^addon:") then
                unknown = unknown or {}
                unknown[#unknown + 1] = ids[1]
            else
                known[#known + 1] = name
            end
        end
        table.sort(known)
        local sy, sw, k = Fill(rows.sub, subBody, known, -4)
        local entry
        local lib = B_HasLib()
        if unknown or lib then
            k = k + 1
            entry = Row(rows.sub, k, subBody)
            sw = max(sw, (Put(entry, subBody, sy, "more", nil, "Other addons   >")))
            sy = sy - 20
        end
        for i = k + 1, #rows.sub do rows.sub[i]:Hide() end
        ns.FitScroll(sub, sw + 4, -sy + 2)

        if entry then
            sub2 = Panel("panel2", sub)
            local body2 = ns.ScrollBody(sub2)
            unknown = unknown or {}
            -- (named ones by name, then the unknown ones in the order they turned up)
            table.sort(unknown, function(a, b)
                local ua, ub = a:find("^addon:Unknown addon %d+$"), b:find("^addon:Unknown addon %d+$")
                if ua and ub then return (tonumber(a:match("(%d+)$")) or 0) < (tonumber(b:match("(%d+)$")) or 0) end
                if ua or ub then return ub ~= nil end
                return a:lower() < b:lower()
            end)
            local y2, w2, k2 = -4, 120, 0
            for _, id in ipairs(unknown) do
                k2 = k2 + 1
                w, h = Put(Row(rows.sub2, k2, body2), body2, y2, "pin", id, Label(P.cats[id]))
                w2 = max(w2, w)
                y2 = y2 - h
            end
            if #unknown == 0 then
                -- (the library is there, nothing in it yet)
                k2 = 1
                w2 = max(w2, (Put(Row(rows.sub2, 1, body2), body2, y2, "head", nil,
                    "No pins from other addons right now.\n|cffaaaaaaSome put theirs on the map only\nwhile the game's world map is open.|r")))
                y2 = y2 - 40
                rows.sub2[1]:SetHeight(40)
            end
            for i = k2 + 1, #rows.sub2 do rows.sub2[i]:Hide() end
            ns.FitScroll(sub2, w2 + 4, -y2 + 2)
            entry.open = Opener(entry, sub, sub2)
        elseif sub2 then
            sub2:Hide()
        end
        more.open = Opener(more, pinMenu, sub, rows.panel2)
    end
    -- the sliders of entries now closed
    ns.LookDone(main, placed)
    if rows.panel and rows.panel.body then ns.LookDone(rows.panel.body, placed) end
    if rows.panel2 and rows.panel2.body then ns.LookDone(rows.panel2.body, placed) end
end

---------------------------------------------------------------------------
-- Favorites: a star left of an entry's name (off until clicked) puts the entry in the
-- Favorites list, opened from its own button on the map. db.favs = { key, ... } in the order
-- they were starred. Keys: "pin:<category>", "look:<name>", "opt:<name>".
-- An entry is a FillMenu item ({ kind, text, on, click, tip, fav = key }); the lists register
-- theirs (ns.Fav.Register), pin types are made from the registry when asked for.
---------------------------------------------------------------------------
local Fav = { reg = {}, pin = {}, stars = setmetatable({}, { __mode = "k" }) }
ns.Fav = Fav
local STAR = "Interface\\Common\\ReputationStar"

local function Favs()
    local db = ns.db
    if not db then return {} end
    db.favs = db.favs or {}
    return db.favs
end

function Fav.Is(key)
    for _, k in ipairs(Favs()) do if k == key then return true end end
    return false
end

function Fav.Toggle(key)
    local list = Favs()
    for i, k in ipairs(list) do
        if k == key then table.remove(list, i); Fav.Changed() return end
    end
    list[#list + 1] = key
    Fav.Changed()
end

function Fav.Register(key, item)
    item.fav = key
    Fav.reg[key] = item
end

-- a pin type's entry, as the Pins list has it (with every pin off: shown for now)
local function PinItem(id)
    local it = Fav.pin[id]
    if it then return it end
    it = { kind = "check", fav = "pin:" .. id, look = id,
        text = function()
            local c = ns.pins and ns.pins.cats[id]
            return c and c.name or id
        end,
        on = function()
            local P = ns.pins
            if not P then return false end
            if P.AllOff() then return P.IsTemp(id) end
            return P.IsChecked(id)
        end,
        click = function()
            local P = ns.pins
            if not P then return end
            if P.AllOff() then P.SetTemp(id, not P.IsTemp(id)) else P.SetEnabled(id, not P.IsChecked(id)) end
        end }
    Fav.pin[id] = it
    return it
end

function Fav.Item(key)
    local id = key:match("^pin:(.+)$")
    if id then
        if ns.pins and ns.pins.cats[id] then return PinItem(id) end
        return nil                          -- (its addon is not loaded now: kept, not shown)
    end
    return Fav.reg[key]
end

-- the star on a row: row.star, shown for rows that have a key (SetStar(row, key) or nil)
function ns.AddStar(row)
    if row.star then return row.star end
    local s = CreateFrame("Button", nil, row)
    s:SetSize(16, 16)
    local t = s:CreateTexture(nil, "ARTWORK")
    t:SetAllPoints()
    t:SetTexture(STAR)
    s.tex = t
    local hl = s:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture(STAR)
    hl:SetTexCoord(0, 0.5, 0.5, 1)
    hl:SetBlendMode("ADD")
    s:SetScript("OnClick", function(self)
        if self.key then Fav.Toggle(self.key) end
    end)
    s:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(Fav.Is(self.key or "") and "Take it out of the favorites" or "Add to the favorites", 1, 1, 1)
        GameTooltip:Show()
    end)
    s:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    row.star = s
    Fav.stars[s] = true
    return s
end

function ns.PaintStar(s)
    local on = s.key and Fav.Is(s.key)
    if on then
        s.tex:SetTexCoord(0, 0.5, 0, 0.5)              -- the gold star
        s.tex:SetVertexColor(1, 1, 1, 1)
    else
        s.tex:SetTexCoord(0.5, 1, 0, 0.5)              -- the empty one
        s.tex:SetVertexColor(0.8, 0.8, 0.8, 0.7)
    end
end

-- set (or take away) a row's star; it sits at x from the row's left edge
function ns.SetStar(row, key, x)
    if not key then
        if row.star then row.star:Hide() end
        return
    end
    local s = ns.AddStar(row)
    s.key = key
    s:ClearAllPoints()
    s:SetPoint("LEFT", row, "LEFT", x or 4, 0)
    ns.PaintStar(s)
    s:Show()
end

-- every star on show painted again, and the favorites list made again if it is open
function Fav.Changed()
    for st in pairs(Fav.stars) do if st:IsShown() then ns.PaintStar(st) end end
    if Fav.onChange then pcall(Fav.onChange) end
    if Fav.menu and Fav.menu:IsShown() then Fav.Fill() end
end

-- the Favorites list, above its button
function Fav.Fill()
    local m = Fav.menu
    local items = {}
    for _, key in ipairs(Favs()) do
        local it = Fav.Item(key)
        if it then items[#items + 1] = it end
    end
    if #items == 0 then
        items[1] = Fav.empty or { kind = "head", text = "Nothing here yet: click the star by\nan entry in Options to add it." }
        Fav.empty = items[1]
    end
    ns.FillMenu(m, items)
    Fav.Wire(m)
end

-- Right-drag an entry up or down the Favorites list: it takes the place of the one under the
-- pointer (db.favs in that order). Runs only while an entry is dragged.
function Fav.Wire(m)
    for _, row in ipairs(m.rows) do
        if not row.favWired then
            row.favWired = true
            row:RegisterForDrag("RightButton")
            row:SetScript("OnDragStart", function(self)
                if not (self.item and self.item.fav) then return end
                Fav.drag = self.item.fav
                if GameTooltip then GameTooltip:Hide() end
                Fav.mover:Show()
            end)
            row:SetScript("OnDragStop", function()
                Fav.drag = nil
                Fav.mover:Hide()
                for _, r in ipairs(m.rows) do r:SetAlpha(1) end
            end)
        end
        -- (the one dragged, dimmed)
        row:SetAlpha((Fav.drag and row.item and row.item.fav == Fav.drag) and 0.6 or 1)
    end
    if not Fav.mover then
        local mover = CreateFrame("Frame", nil, m)
        mover:Hide()
        mover:SetScript("OnUpdate", function()
            local key = Fav.drag
            if not key or not m:IsShown() then mover:Hide() return end
            local _, cy = GetCursorPosition()
            cy = cy / m:GetEffectiveScale()
            local over
            for _, r in ipairs(m.rows) do
                if r:IsShown() and r.item and r.item.fav then
                    local t, b = r:GetTop(), r:GetBottom()
                    if t and b and cy <= t and cy >= b then over = r.item.fav end
                end
            end
            if not over or over == key then return end
            local list = Favs()
            local from, to
            for i, k in ipairs(list) do
                if k == key then from = i end
                if k == over then to = i end
            end
            if not (from and to) then return end
            table.remove(list, from)
            table.insert(list, to, key)
            Fav.Fill()
        end)
        Fav.mover = mover
    end
end

function Fav.Toggle_(btn)
    local m = Fav.menu
    if not m then
        m = ns.MenuPanel()
        Fav.menu = m
        -- a click anywhere else closes it (the game reports mouse presses only while it listens)
        local watch = CreateFrame("Frame")
        watch:SetScript("OnEvent", function()
            if not m:IsShown() then return end
            if m:IsMouseOver() or (Fav.btn and Fav.btn:IsMouseOver()) then return end
            m:Hide()
        end)
        m:HookScript("OnShow", function() pcall(watch.RegisterEvent, watch, "GLOBAL_MOUSE_DOWN") end)
        m:HookScript("OnHide", function() watch:UnregisterAllEvents() end)
    end
    if m:IsShown() then m:Hide() return end
    Fav.btn = btn
    Fav.Fill()
    m:ClearAllPoints()
    m:SetPoint("BOTTOMRIGHT", btn, "TOPRIGHT", 0, 6)
    m:Show()
end

-- A list that opens above a map button (another list of the button row, like Favorites):
-- ns.ButtonMenu(fill) returns toggle(btn); fill(menu) fills it (ns.FillMenu). A click elsewhere
-- closes it. ns.buttonMenus: those made, so the row stays shown while one is open.
ns.buttonMenus = {}
function ns.ButtonMenu(fill)
    local m, owner
    local function Toggle(btn)
        if not m then
            m = ns.MenuPanel()
            ns.buttonMenus[#ns.buttonMenus + 1] = m
            local watch = CreateFrame("Frame")
            watch:SetScript("OnEvent", function()
                if not m:IsShown() then return end
                if m:IsMouseOver() or (owner and owner:IsMouseOver()) then return end
                m:Hide()
            end)
            m:HookScript("OnShow", function() pcall(watch.RegisterEvent, watch, "GLOBAL_MOUSE_DOWN") end)
            m:HookScript("OnHide", function() watch:UnregisterAllEvents() end)
        end
        if m:IsShown() then m:Hide() return end
        owner = btn
        fill(m)
        m:ClearAllPoints()
        m:SetPoint("BOTTOMRIGHT", btn, "TOPRIGHT", 0, 6)
        m:Show()
    end
    return Toggle, function() return m end
end

---------------------------------------------------------------------------
-- The map's buttons in another order: drag one with the right mouse button along the row; the
-- order is kept (db.toolOrder, by the buttons' names). Runs only while a button is dragged.
-- ns.ToolOrder(tools, names): the row (tools.list, tools.Layout), names[button] = its name;
-- ns.ToolAdd(button, name): one more, joined later (the Dungeon Journal's).
-- ns.ToolMode(mode): the order in use; the Dungeon Journal's or a battleground's map in the window
-- ("journal") keeps an order of its own (db.toolOrderJournal), as it has other buttons shown.
---------------------------------------------------------------------------
local TO = { names = {} }
ns.toolOrderState = TO                -- (tests)

local function Key() return TO.mode == "journal" and "toolOrderJournal" or "toolOrder" end

-- tools.list in the saved order (buttons it doesn't name keep theirs, after the named ones)
local function Sort()
    local tools, names = TO.tools, TO.names
    local order = ns.db and (ns.db[Key()] or ns.db.toolOrder)
    if type(order) ~= "table" then return end
    local rank = {}
    for i, n in ipairs(order) do rank[n] = i end
    local start = {}
    for i, b in ipairs(tools.list) do start[b] = i end
    table.sort(tools.list, function(a, b)
        local ra, rb = rank[names[a] or ""] or (100 + start[a]), rank[names[b] or ""] or (100 + start[b])
        return ra < rb
    end)
end

local function Save()
    local t = {}
    for _, b in ipairs(TO.tools.list) do
        local n = TO.names[b]
        if n then t[#t + 1] = n end
    end
    -- (names saved before but not here now, as a plugin's button not made this time: kept, at the end)
    local seen = {}
    for _, n in ipairs(t) do seen[n] = true end
    local key = Key()
    for _, n in ipairs(type(ns.db[key]) == "table" and ns.db[key] or {}) do
        if not seen[n] then t[#t + 1] = n end
    end
    ns.db[key] = t
end

local function Wire(b)
    b:RegisterForDrag("RightButton")
    b:SetScript("OnDragStart", function(self)
        TO.drag = self
        self:SetAlpha(0.6)
        if GameTooltip then GameTooltip:Hide() end
        TO.mover:Show()
    end)
    b:SetScript("OnDragStop", function(self)
        self:SetAlpha(1)
        TO.drag = nil
        TO.mover:Hide()
        Save()
    end)
end

function ns.ToolOrder(tools, names)
    TO.tools = tools
    local mover = CreateFrame("Frame", nil, tools)
    TO.mover = mover
    mover:Hide()
    mover:SetScript("OnUpdate", function()
        local drag = TO.drag
        if not drag then mover:Hide() return end
        local x = GetCursorPosition() / tools:GetEffectiveScale()
        -- the slot whose middle is nearest the pointer
        local list, at = tools.list, nil
        for i, b in ipairs(list) do if b == drag then at = i end end
        local best, bd
        for i, b in ipairs(list) do
            if b:IsShown() then
                local l, r = b:GetLeft(), b:GetRight()
                if l and r then
                    local d = abs(x - (l + r) / 2)
                    if not bd or d < bd then best, bd = i, d end
                end
            end
        end
        if at and best and best ~= at then
            table.remove(list, at)
            table.insert(list, best, drag)
            tools.Layout()
        end
    end)
    for b, n in pairs(names) do TO.names[b] = n; Wire(b) end
    Sort()
    tools.Layout()
end

function ns.ToolMode(mode)
    mode = mode or nil
    if TO.mode == mode then return end
    TO.mode = mode
    if TO.tools then Sort(); TO.tools.Layout() end
end

function ns.ToolAdd(b, name)
    local tools = TO.tools
    if not tools then return end
    local have
    for _, x in ipairs(tools.list) do if x == b then have = true end end
    if not have then tools.list[#tools.list + 1] = b end
    TO.names[b] = name
    Wire(b)
    Sort()
    tools.Layout()
    -- a style switch resizes every button through ns.Skin, in the order they were made: the row's own
    -- layout runs before these later buttons are resized, so lay it out again after them (else the
    -- row keeps their old size: gaps and overlaps)
    if not TO.skinLate and ns.Skin then
        TO.skinLate = true
        ns.Skin(function() if TO.tools then TO.tools.Layout() end end)
    end
end

-- whether the pointer is near the map's buttons (within NEAR of their row), or one of their
-- lists is open: CloudeMap.lua's fader shows them then (Looks: Always show the map's buttons)
local NEAR = 48
function ns.ToolsNear(tools)
    if Fav.menu and Fav.menu:IsShown() then return true end
    if ns.drawOpen and ns.drawOpen() then return true end      -- (Draw.lua's row is open)
    for _, m in ipairs(ns.buttonMenus) do if m:IsShown() then return true end end
    local l, r, b, t = tools:GetLeft(), tools:GetRight(), tools:GetBottom(), tools:GetTop()
    if not (l and r and b and t) then return true end
    local x, y = GetCursorPosition()
    local es = tools:GetEffectiveScale()
    x, y = x / es, y / es
    return x >= l - NEAR and x <= r + NEAR and y >= b - NEAR and y <= t + NEAR
end

---------------------------------------------------------------------------
-- Layers: the map window sits among the game's windows (MEDIUM), its menus over them (DIALOG).
-- The big window goes over everything (FULLSCREEN_DIALOG), and then its menus over it (TOOLTIP,
-- with the tooltips). ns.Strata(frame, "map" or "menu") puts a frame on its layer and keeps it
-- there when the size switches (ns.ApplyStrata, from ToggleBig).
---------------------------------------------------------------------------
ns.strataOf = setmetatable({}, { __mode = "k" })
function ns.StrataFor(kind)
    local big = ns.db and ns.db.big
    if kind == "map" then return big and "FULLSCREEN_DIALOG" or "MEDIUM" end
    return big and "TOOLTIP" or "DIALOG"
end
function ns.Strata(f, kind)
    ns.strataOf[f] = kind
    f:SetFrameStrata(ns.StrataFor(kind))
end
function ns.ApplyStrata()
    for f, kind in pairs(ns.strataOf) do f:SetFrameStrata(ns.StrataFor(kind)) end
end

---------------------------------------------------------------------------
-- Subzones beside the zone's name: the hero's from the game (GetSubZoneText: always known), the
-- pointer's from the game's explored areas at that point (as its own map labels them on hover:
-- an area not explored yet has no name here): the name in a lighter grey after the zone, or "".
---------------------------------------------------------------------------
local SUB_FMT = "  |cffd8d8d8%s|r"
function ns.HeroSubzone(n)
    local ok, sub = pcall(GetSubZoneText)
    if not ok or type(sub) ~= "string" or sub == "" or sub == n.name then return "" end
    return SUB_FMT:format(sub)
end
local subCache = {}
function ns.SubzoneAt(n, x, y)
    local E = C_MapExplorationInfo
    if not (n and n.mapID and E and E.GetExploredAreaIDsAtPosition and CreateVector2D) then return "" end
    if x < 0 or x > 1 or y < 0 or y > 1 then return "" end
    -- (asked again only when the pointer moved a little: the readout runs 20 times a second)
    local key = n.mapID * 1e6 + floor(x * 500) * 1000 + floor(y * 500)
    if subCache.key == key then return subCache.text end
    local text = ""
    local ok, ids = pcall(E.GetExploredAreaIDsAtPosition, n.mapID, CreateVector2D(x, y))
    if ok and type(ids) == "table" then
        for _, id in ipairs(ids) do
            local okN, name = pcall(C_Map.GetAreaInfo, id)
            if okN and type(name) == "string" and name ~= "" and name ~= n.name then text = SUB_FMT:format(name); break end
        end
    end
    subCache.key, subCache.text = key, text
    return text
end
