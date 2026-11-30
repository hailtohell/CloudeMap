-- CloudeMap | GatherMate2: its gathering nodes.

local ADDON, ns = ...
local P, B = ns.pins, ns.bridge
if not (P and B) then return end
local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local Spread, clamp, Now, Secret = B.Spread, B.clamp, B.Now, B.Secret

---------------------------------------------------------------------------
-- GatherMate2: its nodes for the zones drawn in detail (a zone can hold thousands, so never
-- the whole world at once). One category per kind of node.
---------------------------------------------------------------------------
---------------------------------------------------------------------------
-- A right-click on a node: GatherMate's own menu for its world map pins, made here (its menu is
-- its own frame, not to be touched): delete each node under the pointer, put the spot in
-- TomTom, close. Deleting goes through GatherMate's RemoveNodeByID (its database lock holds) and
-- GatherMate redraws its maps, as after its own menu.
---------------------------------------------------------------------------
local pinMenu
local function GL(key)
    local AL = _G.LibStub and _G.LibStub("AceLocale-3.0", true)
    local L = AL and AL:GetLocale("GatherMate2", true)
    return L and rawget(L, key) or key
end
local function Redraw(GM)
    local D = type(GM.GetModule) == "function" and select(2, pcall(GM.GetModule, GM, "Display", true))
    if type(D) == "table" then
        if D.UpdateWorldMap then pcall(D.UpdateWorldMap, D, true) end
        if D.UpdateMiniMap then pcall(D.UpdateMiniMap, D, true) end
    end
    B.gmRev = (B.gmRev or 0) + 1
    if P.onChange then P.onChange() end
end
function B.GatherClick(pin, button, btn)
    if button ~= "RightButton" or not btn then return end
    local GM = _G.GatherMate2
    if type(GM) ~= "table" then return end
    -- (every GatherMate node under the pointer, as its menu lists them)
    local here, seen = {}, {}
    for _, b in ipairs(ns.pinBtns or {}) do
        local p = b.pin
        if b:IsShown() and p and p.gmType and not seen[p] and (b == btn or b:IsMouseOver()) then
            seen[p] = true
            here[#here + 1] = p
        end
    end
    if not seen[pin] then here[#here + 1] = pin end
    if not pinMenu then
        local toggle, get = ns.ButtonMenu(function() end)
        pinMenu = { toggle = toggle, get = get }
    end
    local m = pinMenu.get()
    if m and m:IsShown() then m:Hide() end
    pinMenu.toggle(btn)
    m = pinMenu.get()
    if not m then return end
    local items = { { kind = "head", text = GL("GatherMate Pin Options") } }
    for _, p in ipairs(here) do
        local icon = p.texture and ("|T" .. tostring(p.texture) .. ":14:14|t ") or ""
        items[#items + 1] = { kind = "action", text = icon .. GL("Delete") .. " :" .. tostring(p.name), click = function()
            if type(GM.RemoveNodeByID) == "function" then pcall(GM.RemoveNodeByID, GM, p.map, p.gmType, p.gmCoord) end
            m:Hide()
            Redraw(GM)
        end }
    end
    if type(_G.TomTom) == "table" and type(_G.TomTom.AddWaypoint) == "function" then
        items[#items + 1] = { kind = "action", text = GL("Add this location to TomTom waypoints"), click = function()
            pcall(_G.TomTom.AddWaypoint, _G.TomTom, pin.map, pin.x, pin.y, { title = pin.name, persistent = nil, minimap = true, world = true })
            m:Hide()
        end }
    end
    items[#items + 1] = { kind = "action", text = CLOSE or "Close", click = function() m:Hide() end }
    ns.FillMenu(m, items)
end

local gmKey
local function GatherPins(shown)
    local GM = _G.GatherMate2
    if not (type(GM) == "table" and type(GM.GetNodesForZone) == "function" and type(GM.db_types) == "table") then return end
    local parts = { tostring(floor(Now() / 20)), tostring(B.gmRev or 0) }
    for _, n in ipairs(shown) do parts[#parts + 1] = n.mapID end
    for _, t in ipairs(GM.db_types) do
        local id = "gm:" .. t
        if not P.cats[id] then
            P.RegisterCategory(id, { name = "GatherMate: " .. t, addon = "GatherMate", bulk = true, order = 400, minScale = 2.0, size = 13, scaleKey = "gmSize" })
        end
        parts[#parts + 1] = P.IsEnabled(id) and "1" or "0"
    end
    local key = table.concat(parts, ":")
    if key == gmKey then return end
    gmKey = key
    local filter = GM.db and GM.db.profile and GM.db.profile.filter
    local hideAll = ns.db and ns.db.gmHide or {}       -- (the resources switched off in our list)
    local steps = {}
    for _, t in ipairs(GM.db_types) do
        local id = "gm:" .. t
        if P.IsEnabled(id) then steps[#steps + 1] = function()        -- one kind of node per frame
            local list = {}
            local tex = type(GM.nodeTextures) == "table" and GM.nodeTextures[t]
            local f = type(filter) == "table" and filter[t]
            local hide = hideAll[t] or {}
            for _, n in ipairs(shown) do
                pcall(function()
                    for coord, nodeID in GM:GetNodesForZone(n.mapID, t, true) do
                        if #list >= 1500 then break end
                        if not (type(f) == "table" and f[nodeID] == false) and not hide[nodeID] then
                            local x, y
                            if GM.DecodeLoc then x, y = GM:DecodeLoc(coord)
                            else x, y = floor(coord / 1000000) / 10000, floor(coord % 1000000 / 100) / 10000 end
                            if type(x) == "number" and type(y) == "number" then
                                local name = GM.GetNameForNode and GM:GetNameForNode(t, nodeID)
                                list[#list + 1] = { map = n.mapID, x = x, y = y, texture = type(tex) == "table" and tex[nodeID] or nil,
                                    name = type(name) == "string" and name or t, color = (type(tex) ~= "table" or not tex[nodeID]) and { 0.4, 1, 0.4, 1 } or nil,
                                    gmType = t, gmCoord = coord, onClick = B.GatherClick }
                            end
                        end
                    end
                end)
            end
            local c = P.cats[id]
            if #list > 0 or (c and #c.pins > 0) then P.SetPins(id, list) end
        end end
    end
    Spread("gm", steps)
    B.gm = true
    return true         -- (read again: the caller spreads what else is heavy over the next frames)
end
B.GatherPins = GatherPins

---------------------------------------------------------------------------
-- The resources button (on the map's button row, while GatherMate2 is loaded): a list of each
-- kind of resource of the GatherMate types switched on in the Pins list (Herb Gathering: every
-- herb), each with its own tick; "All" ticks or clears a type at once. Off is ns.db.gmHide[type][nodeID].
---------------------------------------------------------------------------
local function Nodes(GM, t)
    -- [nodeID] = name, from GatherMate's own lists
    local out = {}
    local rev = type(GM.reverseNodeIDs) == "table" and GM.reverseNodeIDs[t]
    if type(rev) == "table" then
        for id, name in pairs(rev) do out[#out + 1] = { id = id, name = tostring(name) } end
    elseif type(GM.nodeIDs) == "table" and type(GM.nodeIDs[t]) == "table" then
        for name, id in pairs(GM.nodeIDs[t]) do out[#out + 1] = { id = id, name = tostring(name) } end
    elseif type(GM.nodeTextures) == "table" and type(GM.nodeTextures[t]) == "table" then
        for id in pairs(GM.nodeTextures[t]) do
            local name = GM.GetNameForNode and GM:GetNameForNode(t, id)
            out[#out + 1] = { id = id, name = tostring(name or id) }
        end
    end
    -- one entry per name (GatherMate lists some herbs and ores many times, one ID per look or
    -- expansion): its IDs together, ticked and unticked at once
    local byName, list = {}, {}
    for _, n in ipairs(out) do
        local e = byName[n.name]
        if not e then e = { name = n.name, ids = {} }; byName[n.name] = e; list[#list + 1] = e end
        e.ids[#e.ids + 1] = n.id
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

local function Changed()
    B.gmRev = (B.gmRev or 0) + 1
    if P.onChange then P.onChange() end
end

local function Hidden(t)
    local db = ns.db
    db.gmHide = db.gmHide or {}
    db.gmHide[t] = db.gmHide[t] or {}
    return db.gmHide[t]
end

local function Fill(menu)
    local GM = _G.GatherMate2
    local items = {}
    if type(GM) == "table" and type(GM.db_types) == "table" then
        for _, t in ipairs(GM.db_types) do
            if P.cats["gm:" .. t] and P.IsEnabled("gm:" .. t) then
                local nodes = Nodes(GM, t)
                if #nodes > 0 then
                    local tex = type(GM.nodeTextures) == "table" and GM.nodeTextures[t] or {}
                    items[#items + 1] = { kind = "head", text = t }
                    items[#items + 1] = { kind = "check", text = "All",
                        on = function() return next(Hidden(t)) == nil end,
                        click = function()
                            local h = Hidden(t)
                            if next(h) == nil then
                                for _, n in ipairs(nodes) do for _, id in ipairs(n.ids) do h[id] = true end end
                            else wipe(h) end
                            Changed()
                        end }
                    for _, n in ipairs(nodes) do
                        local icon = ""
                        for _, id in ipairs(n.ids) do
                            if tex[id] then icon = "|T" .. tostring(tex[id]) .. ":14:14|t "; break end
                        end
                        items[#items + 1] = { kind = "check", text = icon .. n.name,
                            on = function()
                                local h = Hidden(t)
                                for _, id in ipairs(n.ids) do if h[id] then return false end end
                                return true
                            end,
                            click = function()
                                local h = Hidden(t)
                                local show = false
                                for _, id in ipairs(n.ids) do if h[id] then show = true end end
                                for _, id in ipairs(n.ids) do h[id] = (not show) or nil end
                                Changed()
                            end }
                    end
                end
            end
        end
    end
    if #items == 0 then
        items[1] = { kind = "head", text = "No GatherMate type is shown.\nSwitch one on in Options -> Pins -> Addons." }
    end
    menu.columns = true                                 -- (side by side, not one tall list)
    ns.FillMenu(menu, items)
end

ns.uiHooks = ns.uiHooks or {}
ns.uiHooks[#ns.uiHooks + 1] = function(ui)
    if type(_G.GatherMate2) ~= "table" or not (ui.MakeButton and ui.tools and ns.ButtonMenu) then return end
    local toggle = ns.ButtonMenu(Fill)
    local btn
    btn = ui.MakeButton(ui.tools, "", 22, function() toggle(btn) end,
        "Gathering: which resources to show, for each GatherMate type switched on in the Pins list.",
        "Interface\\Icons\\INV_Misc_Flower_02")
    btn.SetOn(true)
    if ns.ToolAdd then ns.ToolAdd(btn, "gathering")
    else ui.tools.list[#ui.tools.list + 1] = btn; ui.tools.Layout() end
end
