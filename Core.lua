-- Button Drawer - one minimap button that holds every addon's minimap button.
--
-- Addon minimap buttons are taken off the minimap and parked in a drawer. Clicking the
-- drawer button folds them out in a grid; clicking it again folds them back in.
-- The first cell of the drawer is the Lua error button (Errors.lua).
--
--   left-click   open or close the drawer          drag   move around the minimap
--   right-click  Lua error window
--   the "Set" cell in the drawer, or /bd config: the manage window (Manage.lua)
--   /bd  |  /bd config  |  /bd columns N  |  /bd ignore NAME  |  /bd list  |  /bd reset

local ADDON, ns = ...

local BASE_CELL, PAD = 34, 6
local defaults = { angle = 215, columns = 6, ignore = {}, order = {}, size = 32, hover = false, keepOpen = false }
local db
ns.SIZE_MIN, ns.SIZE_MAX = 20, 48

local main, drawer, errorButton, settingsButton, barsButton
local adopted = {}             -- frame -> its original parent, points and drag scripts
local laying = false           -- true while this addon itself moves a button
local layoutQueued = false

-- ------------------------------------------------------------------ which frames are addon buttons

-- Blizzard's own things around the minimap. Never collected.
local BLIZZARD = {
    "^Minimap", "^MiniMap", "^GameTime", "^QueueStatus", "^ExpansionLanding", "^AddonCompartment",
    "^TimeManager", "^Garrison", "^ButtonDrawer",
}

-- Things addons put on the minimap that are not launcher buttons: map pins and arrows.
local PINS = { "Pin", "Questie", "GatherMate", "HandyNotes", "TomTom", "Node", "POI", "Blip", "Waypoint" }

-- Blizzard builds its minimap pieces as fields of their parent (Minimap.ZoomIn, ...).
local function isParentField(frame, parent)
    for _, value in pairs(parent) do
        if value == frame then return true end
    end
    return false
end

-- A button sitting on the minimap's rim rather than on the map itself.
local function isOnRim(frame)
    local x, y = frame:GetCenter()
    local mx, my = Minimap:GetCenter()
    if not (x and y and mx and my) then return false end
    local scale = frame:GetEffectiveScale() / Minimap:GetEffectiveScale()
    local dx, dy = x * scale - mx, y * scale - my
    return math.sqrt(dx * dx + dy * dy) >= Minimap:GetWidth() / 2 * 0.75
end

local function isAddonButton(frame, parent)
    local ok, forbidden = pcall(frame.IsForbidden, frame)
    if not ok or forbidden then return false end
    local name = frame:GetName()
    if type(name) ~= "string" then name = nil end
    if adopted[frame] or (name and db.ignore[name]) then return false end
    local kind = frame:GetObjectType()
    if kind ~= "Button" and kind ~= "Frame" then return false end
    -- Reparenting a protected frame is blocked in combat; such a button is left where it is.
    if frame:IsProtected() then return false end
    if name then
        if name:find("^LibDBIcon10_") then return true end
        for _, pattern in ipairs(BLIZZARD) do
            if name:find(pattern) then return false end
        end
        if name:find("MinimapButton") or name:find("MiniMapButton") or name:find("MinimapIcon") then
            return true
        end
        -- "...Minimap" is a button name for some addons and a whole minimap for others
        -- (Deno Map's own map frame): only something button-sized counts.
        if name:find("Minimap$") then
            local width, height = frame:GetSize()
            return width >= 12 and height >= 12 and width <= 48 and height <= 48
        end
        for _, pattern in ipairs(PINS) do
            if name:find(pattern) then return false end
        end
    end
    -- Everything else: any small clickable button an addon hung on the minimap, whatever it
    -- is called. Blizzard's own pieces and map pins are kept out.
    if kind ~= "Button" or isParentField(frame, parent) then return false end
    if not (frame:GetScript("OnClick") or frame:GetScript("OnMouseUp") or frame:GetScript("OnMouseDown")) then
        return false
    end
    local width, height = frame:GetSize()
    if width < 12 or height < 12 or width > 48 or height > 48 then return false end
    -- A button without a name cannot be told from a map pin by name, so it has to sit on the rim.
    return name ~= nil or isOnRim(frame)
end

-- ------------------------------------------------------------------ layout

-- Addons fade their minimap button out until the mouse is over the minimap (LibDBIcon's
-- show on enter, fade on leave), and some dim it themselves. In the drawer a button is
-- there to be seen and pressed: fades are stopped and it stays at full strength.
local function fullAlpha(frame)
    -- Stop even a group that has finished: one that ended with "keep the final alpha" goes on
    -- holding the button down until it is stopped, whatever SetAlpha says.
    for _, group in ipairs({ frame:GetAnimationGroups() }) do group:Stop() end
    -- LibDBIcon's own switch for "only visible while the mouse is on the minimap" (Leatrix Plus
    -- turns it on for every button with "Hide addon buttons"). Off while the button is ours.
    if frame.showOnMouseover then
        adopted[frame].showOnMouseover = true
        frame.showOnMouseover = false
    end
    frame:SetAlpha(1)
end

-- The place of a button in the drawer: the order set in the manage window, then by name.
local function orderOf(name)
    for index, listed in ipairs(db.order) do
        if listed == name then return index end
    end
    return 1000
end

local function byOrder(a, b)
    local an, bn = a:GetName() or "", b:GetName() or ""
    local ao, bo = orderOf(an), orderOf(bn)
    if ao ~= bo then return ao < bo end
    return an < bn
end

local function shownButtons()
    local list = {}
    for frame in pairs(adopted) do
        if frame:IsShown() then list[#list + 1] = frame end
    end
    table.sort(list, byOrder)
    return list
end

-- The drawer folds out away from the nearest screen edges: left of a minimap on the right
-- side of the screen, down from one at the top, and the other way round.
local function placeDrawer()
    local x, y = main:GetCenter()
    if not x then return end
    local scale = main:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local right = x * scale > UIParent:GetWidth() / 2
    local top = y * scale > UIParent:GetHeight() / 2
    drawer:ClearAllPoints()
    drawer:SetPoint((top and "TOP" or "BOTTOM") .. (right and "RIGHT" or "LEFT"), main,
                    (top and "BOTTOM" or "TOP") .. (right and "LEFT" or "RIGHT"), 0, 0)
end

local function layout()
    layoutQueued = false
    if not drawer then return end
    laying = true
    local factor = db.size / 32
    local cell = math.floor(BASE_CELL * factor + 0.5)
    local buttons = shownButtons()
    local cells = { errorButton }
    for _, frame in ipairs(buttons) do cells[#cells + 1] = frame end
    cells[#cells + 1] = settingsButton
    cells[#cells + 1] = barsButton
    local columns = math.max(1, math.min(db.columns, #cells))
    local rows = math.ceil(#cells / columns)
    drawer:SetSize(columns * cell + PAD * 2, rows * cell + PAD * 2)
    for i, frame in ipairs(cells) do
        local col, row = (i - 1) % columns, math.floor((i - 1) / columns)
        if frame:GetParent() ~= drawer then frame:SetParent(drawer) end
        -- a collected button keeps its own size and is scaled; the offsets are in its own scale
        local saved = adopted[frame]
        local own = saved and saved.scale * factor or factor
        if saved then
            fullAlpha(frame)
            -- A library button keeps its own strata and level (fixed, MEDIUM); left there it is
            -- drawn underneath the drawer's dark panel and looks greyed out. Lift it onto the panel.
            -- (LibDBIcon locks both with SetFixedFrameStrata/Level; a locked frame ignores the set.)
            if frame.SetFixedFrameStrata then
                frame:SetFixedFrameStrata(false)
                frame:SetFixedFrameLevel(false)
            end
            frame:SetFrameStrata(drawer:GetFrameStrata())
            frame:SetFrameLevel(drawer:GetFrameLevel() + 5)
        end
        frame:SetScale(own)
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", drawer, "TOPLEFT",
                       (PAD + col * cell + cell / 2) / own, -(PAD + row * cell + cell / 2) / own)
    end
    laying = false
    if main then
        main.count:SetText(#buttons > 0 and tostring(#buttons) or "")
        placeDrawer()
    end
    if ns.RefreshManage then ns.RefreshManage() end
end

local function queueLayout()
    if layoutQueued then return end
    layoutQueued = true
    C_Timer.After(0, layout)
end

-- ------------------------------------------------------------------ taking buttons in, giving them back

local function adopt(frame)
    local points = {}
    for i = 1, frame:GetNumPoints() do points[i] = { frame:GetPoint(i) } end
    adopted[frame] = { parent = frame:GetParent(), points = points, scale = frame:GetScale(),
                       strata = frame:GetFrameStrata(), level = frame:GetFrameLevel(),
                       -- the lock cannot be asked for on every client; library buttons always have it
                       fixed = (frame:GetName() or ""):find("^LibDBIcon10_") ~= nil and frame.fadeOut ~= nil,
                       dragStart = frame:GetScript("OnDragStart"),
                       dragStop = frame:GetScript("OnDragStop") }
    -- inside the drawer a button has a fixed cell; dragging it around the minimap makes no sense
    frame:SetScript("OnDragStart", nil)
    frame:SetScript("OnDragStop", nil)
    -- The owning addon keeps re-anchoring its button (on login, on profile change). Each
    -- time it does, put the button back in its cell.
    hooksecurefunc(frame, "SetPoint", function() if not laying and adopted[frame] then queueLayout() end end)
    hooksecurefunc(frame, "SetParent", function() if not laying and adopted[frame] then queueLayout() end end)
    frame:HookScript("OnShow", queueLayout)
    frame:HookScript("OnHide", queueLayout)
    hooksecurefunc(frame, "SetAlpha", function(self, alpha)
        if adopted[self] and alpha < 1 then self:SetAlpha(1) end
    end)
    for _, group in ipairs({ frame:GetAnimationGroups() }) do
        hooksecurefunc(group, "Play", function(self)
            if adopted[frame] then self:Stop() frame:SetAlpha(1) end
        end)
    end
    fullAlpha(frame)
end

local function release(frame)
    local saved = adopted[frame]
    if not saved then return end
    adopted[frame] = nil
    laying = true
    frame:SetParent(saved.parent)
    if saved.showOnMouseover then frame.showOnMouseover = true end
    frame:SetFrameStrata(saved.strata)
    frame:SetFrameLevel(saved.level)
    if saved.fixed and frame.SetFixedFrameStrata then
        frame:SetFixedFrameStrata(true)
        frame:SetFixedFrameLevel(true)
    end
    frame:SetScale(saved.scale)
    frame:ClearAllPoints()
    for _, p in ipairs(saved.points) do frame:SetPoint(unpack(p)) end
    frame:SetScript("OnDragStart", saved.dragStart)
    frame:SetScript("OnDragStop", saved.dragStop)
    -- our own button for an add-on menu entry has no place on the minimap
    if frame.bdMenuEntry then frame:Hide() end
    laying = false
end

-- Addons that keep their minimap button hidden by default (they sit in the game's add-on menu
-- instead). Button Drawer switches their own "minimap button" setting on once per session, so
-- the button exists and can be collected. Runs from the scans after login, when the addon's own
-- login code has already made (or skipped) its button; a second create would make a duplicate.
local WAKE = {
    { global = "Goldwright", button = "GoldwrightMinimapButton", show = "SetMinimapShown" },
}
local woken = false

local function wakeHiddenButtons()
    if woken then return end
    woken = true
    for _, entry in ipairs(WAKE) do
        local addon = _G[entry.global]
        local button = _G[entry.button]
        if type(addon) == "table" and type(addon[entry.show]) == "function"
            and not (button and button:IsShown()) then
            pcall(addon[entry.show], true)
        end
    end
end

-- ------------------------------------------------------------------ add-ons with no minimap button

-- Some add-ons put no button on the minimap at all, or only for some classes (Hunter's Field
-- Guide makes its button only for hunters), and are reached only through the game's add-on
-- menu by the minimap (AddonCompartmentFrame). Button Drawer makes its own drawer button for
-- each such entry, so every add-on with a launcher is in the drawer. Its click runs the same
-- function the add-on menu runs. An add-on that has a minimap button of its own (collected
-- above) gets no second one.

-- "LibDBIcon10_Leatrix_Plus" -> "leatrixplus", "GearQuestMinimapButton" -> "gearquest"
local function core(text)
    text = string.lower(tostring(text or ""))
    text = string.gsub(text, "|c%x%x%x%x%x%x%x%x", "")
    text = string.gsub(text, "|r", "")
    text = string.gsub(text, "^libdbicon10_", "")
    for _, tail in ipairs({ "minimapbutton", "minimapicon", "mapicon", "minimap", "button", "icon" }) do
        text = string.gsub(text, tail .. "$", "")
    end
    return (string.gsub(text, "[^%w]", ""))
end

-- Does one of the collected (shown) or kept-on-the-minimap buttons belong to this add-on?
local function hasOwnButton(folder, title)
    local keys = { core(folder), core(title) }
    local names = {}
    for frame in pairs(adopted) do
        -- only a button that is really there counts: an add-on may keep its own hidden (Hunter's
        -- Field Guide hides its LibDBIcon button for every class but hunters)
        if not frame.bdMenuEntry and frame:IsShown() then names[#names + 1] = frame:GetName() end
    end
    for name in pairs(db.ignore) do names[#names + 1] = name end
    for _, name in ipairs(names) do
        local c = type(name) == "string" and not name:find("^ButtonDrawerAddon_") and core(name) or ""
        for _, k in ipairs(keys) do
            -- the same name ("DBM"), or one inside the other when both are long enough to be safe
            if k ~= "" and (k == c or (#c >= 4 and #k >= 4
                and (string.find(k, c, 1, true) or string.find(c, k, 1, true)))) then return true end
        end
    end
    return false
end

local menuButtons = {}         -- add-on folder (or menu text) -> our button

-- Add-on menu entries: the ones the game builds from "## AddonCompartmentFunc" in a TOC, and
-- the ones an add-on registers itself (AddonCompartmentFrame:RegisterAddon).
local function menuEntries()
    local list, byTitle = {}, {}
    local getMeta = C_AddOns and C_AddOns.GetAddOnMetadata
    if getMeta then
        for index = 1, C_AddOns.GetNumAddOns() do
            local folder, title = C_AddOns.GetAddOnInfo(index)
            local fn = getMeta(index, "AddonCompartmentFunc")
            if fn and folder and folder ~= ADDON and C_AddOns.IsAddOnLoaded(folder)
                and type(_G[fn]) == "function" then
                local entry = { key = folder, folder = folder, title = title or folder,
                                icon = getMeta(index, "IconTexture") or getMeta(index, "IconAtlas"),
                                onEnter = getMeta(index, "AddonCompartmentFuncOnEnter"),
                                onLeave = getMeta(index, "AddonCompartmentFuncOnLeave") }
                entry.click = function(mouse) _G[fn](folder, mouse) end
                list[#list + 1] = entry
                byTitle[title or folder] = true
            end
        end
    end
    local frame = _G.AddonCompartmentFrame
    if frame and type(frame.registeredAddons) == "table" then
        for _, data in ipairs(frame.registeredAddons) do
            if type(data) == "table" and type(data.text) == "string" and not byTitle[data.text]
                and type(data.func) == "function" then
                local entry = { key = data.text, title = data.text, icon = data.icon,
                                funcOnEnter = data.funcOnEnter, funcOnLeave = data.funcOnLeave }
                -- the game's menu calls func(data, menuInputData, menu)
                entry.click = function(mouse) data.func(data, { buttonName = mouse }, nil) end
                list[#list + 1] = entry
            end
        end
    end
    return list
end

local function menuButton(entry)
    local name = "ButtonDrawerAddon_" .. string.gsub(entry.key, "[^%w_]", "")
    local b = CreateFrame("Button", name, Minimap)
    b.bdMenuEntry = true
    b:SetSize(31, 31)
    b:RegisterForClicks("LeftButtonUp")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -6)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(18, 18)
    b.icon:SetPoint("TOPLEFT", 7, -6)
    local icon = entry.icon
    if type(icon) == "string" and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(icon) then
        b.icon:SetAtlas(icon)
    elseif icon then
        b.icon:SetTexture(icon)
    else
        b.icon:SetTexture(134400)
    end
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    b:SetScript("OnClick", function(_, mouse)
        local ok, err = pcall(entry.click, mouse or "LeftButton")
        if not ok then geterrorhandler()(err) end
    end)
    b:SetScript("OnEnter", function(self)
        if entry.onEnter and type(_G[entry.onEnter]) == "function" then
            pcall(_G[entry.onEnter], entry.folder, self)
        elseif entry.funcOnEnter then
            pcall(entry.funcOnEnter, self)
        else
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText(entry.title)
            GameTooltip:AddLine("Click: open (as in the game's add-on menu)", 1, 1, 1)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        if entry.onLeave and type(_G[entry.onLeave]) == "function" then
            pcall(_G[entry.onLeave], entry.folder, self)
        elseif entry.funcOnLeave then
            pcall(entry.funcOnLeave, self)
        end
        GameTooltip:Hide()
    end)
    b:SetPoint("CENTER", Minimap, "CENTER", 0, 0)
    b:Hide()            -- shown once it is in the drawer; never left lying on the minimap
    return b
end

local function scanMenuEntries()
    local found = 0
    for _, entry in ipairs(menuEntries()) do
        local b = menuButtons[entry.key]
        local own = hasOwnButton(entry.folder or entry.key, entry.title)
        if not b and not own then
            b = menuButton(entry)
            menuButtons[entry.key] = b
        end
        if b then
            local name = b:GetName()
            if own or db.ignore[name] then
                -- its add-on brought its own button after all, or it is switched off in the manage window
                if adopted[b] then release(b) end
                b:Hide()
            elseif not adopted[b] then
                adopt(b)
                b:Show()
                found = found + 1
            end
        end
    end
    return found
end

local function scan()
    if not drawer then return end
    wakeHiddenButtons()
    local found = 0
    for _, parent in ipairs({ Minimap, MinimapBackdrop, MinimapCluster }) do
        if parent then
            for _, child in ipairs({ parent:GetChildren() }) do
                if child ~= main and not child.bdMenuEntry and isAddonButton(child, parent) then
                    adopt(child)
                    found = found + 1
                end
            end
        end
    end
    found = found + scanMenuEntries()
    if found > 0 then queueLayout() end
end

-- Opening the drawer looks for buttons first, so one created late is never left outside.
local function toggleDrawer()
    if not drawer:IsShown() then
        scan()
        placeDrawer()
    end
    drawer:SetShown(not drawer:IsShown())
end

-- ------------------------------------------------------------------ for the manage window

-- Every button this addon knows: the ones in the drawer and the ones told to stay on the
-- minimap. name, frame (nil when not found this session), on (in the drawer).
function ns.Buttons()
    local list, seen = {}, {}
    local frames = {}
    for frame in pairs(adopted) do frames[#frames + 1] = frame end
    table.sort(frames, byOrder)
    for _, frame in ipairs(frames) do
        local name = frame:GetName()
        if type(name) == "string" then
            list[#list + 1] = { name = name, frame = frame, on = true }
            seen[name] = true
        end
    end
    local off = {}
    for name in pairs(db.ignore) do
        if not seen[name] then off[#off + 1] = name end
    end
    table.sort(off)
    for _, name in ipairs(off) do list[#list + 1] = { name = name, frame = _G[name], on = false } end
    return list
end

-- on: into the drawer. off: back onto the minimap, and left there from now on.
function ns.SetInDrawer(name, on)
    if on then
        db.ignore[name] = nil
        scan()
    else
        db.ignore[name] = true
        for frame in pairs(adopted) do
            if frame:GetName() == name then release(frame) end
        end
    end
    layout()
end

-- Move a button one place earlier (-1) or later (1) in the drawer.
function ns.MoveButton(name, step)
    local names = {}
    for _, frame in ipairs(shownButtons()) do names[#names + 1] = frame:GetName() or "" end
    for index, listed in ipairs(names) do
        local other = index + step
        if listed == name and names[other] then
            names[index], names[other] = names[other], names[index]
            break
        end
    end
    db.order = names
    layout()
end

function ns.Settings() return db end
function ns.Relayout() layout() end

-- ------------------------------------------------------------------ the pieces

local function square(parent, size, r, g, b)
    local f = CreateFrame("Button", nil, parent)
    f:SetSize(size, size)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    f.bg:SetColorTexture(r, g, b, 1)
    f.edge = f:CreateTexture(nil, "BORDER")
    f.edge:SetPoint("TOPLEFT", 1, -1)
    f.edge:SetPoint("BOTTOMRIGHT", -1, 1)
    f.edge:SetColorTexture(0.08, 0.08, 0.1, 1)
    f.hover = f:CreateTexture(nil, "HIGHLIGHT")
    f.hover:SetAllPoints()
    f.hover:SetColorTexture(1, 1, 1, 0.15)
    return f
end

local function tooltip(frame, title, ...)
    local lines = { ... }
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(type(title) == "function" and title() or title)
        for _, line in ipairs(lines) do GameTooltip:AddLine(line, 1, 1, 1) end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function placeMain()
    local radius = Minimap:GetWidth() / 2 + 8
    local a = math.rad(db.angle)
    local x, y = math.cos(a), math.sin(a)
    -- On a square minimap (an addon that made it square says so through GetMinimapShape) the
    -- button goes outside the square: along the same direction, out to the edge and past it.
    local shape = _G.GetMinimapShape
    if shape and shape() == "SQUARE" then
        radius = (Minimap:GetWidth() / 2 + main:GetWidth() / 2 + 4) / math.max(math.abs(x), math.abs(y))
    end
    main:ClearAllPoints()
    main:SetPoint("CENTER", Minimap, "CENTER", x * radius, y * radius)
end

local function refreshErrors()
    local n = ns.ErrorCount()
    if errorButton then
        errorButton.bg:SetColorTexture(n > 0 and 0.85 or 0.35, n > 0 and 0.15 or 0.35, n > 0 and 0.15 or 0.38, 1)
        errorButton.label:SetText(n > 0 and tostring(n) or "!")
    end
    if main then
        main.badge:SetText(n > 0 and tostring(n) or "")
        -- the drawer button itself turns red while there are errors
        main.bg:SetColorTexture(n > 0 and 0.9 or 0.75, n > 0 and 0.2 or 0.6, 0.2, 1)
    end
end

local function build()
    -- the one button on the minimap: a dark tile with three bars, like a drawer handle
    main = square(Minimap, 26, 0.75, 0.6, 0.2)
    main:SetFrameStrata("MEDIUM")
    main:SetFrameLevel(8)
    for i = 1, 3 do
        local bar = main:CreateTexture(nil, "ARTWORK")
        bar:SetSize(14, 2)
        bar:SetPoint("CENTER", 0, 8 - i * 4)
        bar:SetColorTexture(0.9, 0.8, 0.5, 1)
    end
    main.count = main:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    main.count:SetPoint("BOTTOMRIGHT", 2, -3)
    main.badge = main:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    main.badge:SetPoint("TOPRIGHT", 4, 4)
    main.badge:SetTextColor(1, 0.2, 0.2)
    main:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    main:RegisterForDrag("LeftButton")
    main:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then ns.ToggleErrorWindow() else toggleDrawer() end
    end)
    main:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            -- OnDragStop does not always come (button let go over another frame, alt-tab):
            -- without this the button kept following the mouse around the minimap (1.2.3)
            if not IsMouseButtonDown("LeftButton") then
                self:SetScript("OnUpdate", nil)
                return
            end
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            db.angle = math.deg(math.atan2(py / scale - my, px / scale - mx))
            placeMain()
        end)
    end)
    main:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    main:HookScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
    tooltip(main, "Button Drawer", "Left-click: open the drawer", "Right-click: Lua errors",
            "Drag: move around the minimap", "Settings: the Set button in the drawer")
    -- optional: the drawer opens when the mouse comes onto the button
    main:HookScript("OnEnter", function()
        if db.hover and not drawer:IsShown() then toggleDrawer() end
    end)
    placeMain()

    drawer = CreateFrame("Frame", "ButtonDrawerFrame", UIParent)
    drawer:SetFrameStrata("DIALOG")
    drawer:SetClampedToScreen(true)
    drawer:SetPoint("TOPRIGHT", main, "BOTTOMLEFT", 0, 0)
    -- opened by mouse-over, it closes again shortly after the mouse has left it
    drawer.away = 0
    drawer:SetScript("OnUpdate", function(self, elapsed)
        if not db.hover or db.keepOpen then return end
        if self:IsMouseOver(8, -8, -8, 8) or main:IsMouseOver(8, -8, -8, 8) then
            self.away = 0
        else
            self.away = self.away + elapsed
            if self.away > 0.6 then
                self.away = 0
                self:Hide()
            end
        end
    end)
    drawer.bg = drawer:CreateTexture(nil, "BACKGROUND")
    drawer.bg:SetAllPoints()
    drawer.bg:SetColorTexture(0.05, 0.05, 0.06, 0.9)
    -- a thin outline, so the drawer also reads on a dark background
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
                            { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
        local edge = drawer:CreateTexture(nil, "BORDER")
        edge:SetColorTexture(0.38, 0.38, 0.40, 1)
        edge:SetPoint(side[1])
        edge:SetPoint(side[2])
        if side[3] then edge:SetHeight(1) else edge:SetWidth(1) end
    end
    -- A plain toggle: the drawer stays open until its button is clicked again.
    drawer:Hide()

    errorButton = square(drawer, 28, 0.35, 0.35, 0.38)
    errorButton.label = errorButton:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    errorButton.label:SetPoint("CENTER")
    errorButton:SetScript("OnClick", ns.ToggleErrorWindow)
    tooltip(errorButton, function() return "Lua errors: " .. ns.ErrorCount() end,
            "Click: show them, copy them, clear them")
    settingsButton = square(drawer, 28, 0.35, 0.35, 0.38)
    settingsButton.label = settingsButton:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    settingsButton.label:SetPoint("CENTER")
    settingsButton.label:SetText("Set")
    settingsButton:SetScript("OnClick", function() ns.ToggleManage() end)
    tooltip(settingsButton, "Settings", "Which buttons are in the drawer, their order, size and columns")
    if ns.ToggleBars then
        barsButton = square(drawer, 28, 0.35, 0.35, 0.38)
        barsButton.label = barsButton:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        barsButton.label:SetPoint("CENTER")
        barsButton.label:SetText("Bar")
        barsButton:SetScript("OnClick", function() ns.ToggleBars() end)
        tooltip(barsButton, "Bar drawers", "A button for your action bar that folds out everything you put in it:",
                "spells, items, macros, mounts, toys, pets")
    end
    ns.OnErrorsChanged(refreshErrors)
    refreshErrors()
    layout()
end

-- ------------------------------------------------------------------ wiring

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(_, event, name)
    if event == "ADDON_LOADED" then
        if name == ADDON then
            ButtonDrawerDB = ButtonDrawerDB or {}
            db = ButtonDrawerDB
            for key, value in pairs(defaults) do
                if db[key] == nil then db[key] = type(value) == "table" and {} or value end
            end
            if ns.StartBars then ns.StartBars() end      -- a new file is there after a game restart only
        elseif drawer then
            C_Timer.After(1, scan)          -- an addon that loads later brings its button later
        end
    elseif event == "PLAYER_LOGIN" then
        build()
        -- addons create their buttons at different moments during login
        for _, delay in ipairs({ 1, 4, 10 }) do C_Timer.After(delay, scan) end
        -- after the last scan, so every addon button a "/click" macro names exists
        C_Timer.After(12, function()
            if ns.RepairMacros then ns.RepairMacros() end
            if ns.PaintActionButtons then ns.PaintActionButtons() end
        end)
    end
end)

SLASH_BUTTONDRAWER1 = "/bd"
SLASH_BUTTONDRAWER2 = "/buttondrawer"
SlashCmdList.BUTTONDRAWER = function(msg)
    if not drawer then return end
    local cmd, arg = strtrim(msg or ""):match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    if cmd == "columns" and tonumber(arg) then
        db.columns = math.max(1, math.min(12, math.floor(tonumber(arg))))
        layout()
    elseif cmd == "ignore" and arg ~= "" then
        db.ignore[arg] = true
        for f in pairs(adopted) do if f:GetName() == arg then release(f) end end
        layout()
        print("|cffffcc66Button Drawer|r: " .. arg .. " stays on the minimap.")
    elseif cmd == "list" then
        for _, f in ipairs(shownButtons()) do print("|cffffcc66Button Drawer|r: " .. (f:GetName() or "(unnamed button)")) end
    elseif cmd == "reset" then
        db.angle, db.columns, db.size = defaults.angle, defaults.columns, defaults.size
        wipe(db.ignore)
        wipe(db.order)
        placeMain()
        scan()
        layout()
    elseif cmd == "errors" then
        ns.ToggleErrorWindow()
    elseif cmd == "config" or cmd == "settings" or cmd == "options" then
        ns.ToggleManage()
    elseif (cmd == "bar" or cmd == "bars") and ns.ToggleBars then
        ns.ToggleBars()
    else
        toggleDrawer()
    end
end
