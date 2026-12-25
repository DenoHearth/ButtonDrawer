-- Bar drawers: a button for an action bar that folds out a column of whatever was put in it
-- (spells, items, macros, mounts, toys, pets, equipment sets). Made and filled in the window
-- behind the "Bar" cell of the drawer, or by dropping things on the open column.
--
-- The button on the bar is an ordinary macro, "/click ButtonDrawerBar1". It clicks a secure
-- button of ours, and secure code shows the column: that is why it also opens in combat.
-- What is in a column can only change out of combat; changes made in a fight wait for its end.

local _, ns = ...

local ui = ns.ui
local C, Fill, Outline, Text, Heading, Tooltip = ui.C, ui.Fill, ui.Outline, ui.Text, ui.Heading, ui.Tooltip
local Paint, Flat, Switch, CopyArt = ui.Paint, ui.Flat, ui.Switch, ui.CopyArt

local DRAWERS = 8               -- how many bar drawers one character can have
local SLOTS = 36                -- how much fits in one
local COLUMN_MIN, COLUMN_MAX = 4, 12    -- things per column before a second one starts
local CELL, GAP, EDGE = 45, 3, 5        -- an action button's size, the space between two, the rim
local STRIP = 16                -- the "+" strip at the top of a column
local QUESTION_MARK = 134400

local PICTURES = {
    "INV_Box_01", "INV_Misc_Bag_08", "INV_Misc_Bag_10", "INV_Crate_01", "INV_Box_02", "INV_Potion_54",
    "INV_Misc_Food_15", "INV_Misc_Gear_01", "Ability_Mount_RidingHorse", "INV_Box_PetCarrier_01",
}

local hub                       -- the secure frame that opens and closes the columns
local toggles, pops = {}, {}    -- per drawer: what its macro clicks, and its column
local bars = {}                 -- every action button of the game's bars, in a fixed order
local arrows = {}               -- action button -> our small arrow on it
local waiting = false           -- something changed in combat; done when the fight ends
local dropOn                    -- the frame that takes what is on the mouse
local openTab = 1
local window, tabs, inside, adding, note, picture, closeSwitch, removeButton, addTab
local category, search = "Spells", ""
local RefreshWindow

local function Locked() return InCombatLockdown() end

local function Tell(text, bad)
    if note and window:IsShown() then
        note:SetText(text)
        local c = bad and { 1, 0.4, 0.4 } or C.accent
        note:SetTextColor(c[1], c[2], c[3])
    else
        print("|cff84ccffButton Drawer:|r " .. text)
    end
end

-- ------------------------------------------------------------------ what is saved

-- Contents are kept per character: a paladin's spells mean nothing to a hunter. The macros are
-- shared by the account, so on another character the same button opens that one's own column.
local function Mine()
    local db = ns.Settings()
    db.bars = db.bars or {}
    local key = (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
    db.bars[key] = db.bars[key] or {}
    return db.bars[key]
end

local function Drawer(n, create)
    local mine = Mine()
    if not mine[n] and create then mine[n] = { items = {} } end
    return mine[n]
end

local function Name(n) return "Drawer " .. n end
local function MacroName(n) return "BD Drawer " .. n end

-- ------------------------------------------------------------------ one thing in a drawer
-- { k = kind, id = ... } or { k = kind, name = ... }. A spell dropped at its highest rank follows
-- new ranks (top = true); a lower rank stays that rank for as long as the character has it.
-- Some ranks take the place of the one before: every profession, and the spells of a pet. The old
-- number then does nothing any more, so those always go on to the rank that is there now.

local function TopRank(id)
    local name = C_Spell.GetSpellName(id)
    local info = name and C_Spell.GetSpellInfo(name)
    return info and info.spellID or id, name
end

local PLAYER, PET = Enum.SpellBookSpellBank.Player, Enum.SpellBookSpellBank.Pet
local ranks = nil               -- what Ranks() read; nil: read again

-- The spells the character has now, name -> id: trade = professions, book = the highest rank of
-- everything else, the pet's too. Professions stand outside the skill lines of the spellbook, and
-- the game has a second set of spells with the same names, so a name alone may find the wrong one.
local function Ranks()
    if ranks then return ranks end
    ranks = { trade = {}, book = {} }
    local kinds, low = Enum.SpellBookItemType, {}
    local function Read(into, slot, bank, only)
        local item = C_SpellBook.GetSpellBookItemInfo(slot, bank)
        if not item or item.isPassive or not item.spellID or not item.name then return end
        if item.itemType ~= kinds.Spell and item.itemType ~= kinds.PetAction then return end
        if only and item.name ~= only then return end
        local lower = C_SpellBook.IsSpellBookItemLowRank(slot, bank)
        if into[item.name] and (lower or not low[into[item.name]]) then return end
        into[item.name], low[item.spellID] = item.spellID, lower
    end
    local trades = { GetProfessions() }
    for i = 1, 5 do                                        -- there are holes in it
        if trades[i] then
            local name, _, _, _, count, offset = GetProfessionInfo(trades[i])
            count, offset = count or 0, offset or 0
            for slot = offset + 1, offset + math.max(count, 1) do
                Read(ranks.trade, slot, PLAYER, count == 0 and name or nil)
            end
        end
    end
    for line = 1, C_SpellBook.GetNumSpellBookSkillLines() or 0 do
        local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
        if info and not info.offSpecID then
            for slot = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
                Read(ranks.book, slot, PLAYER)
            end
        end
    end
    for slot = 1, C_SpellBook.HasPetSpells() or 0 do Read(ranks.book, slot, PET) end
    return ranks
end

local function Known(id)
    return C_SpellBook.IsSpellKnown(id, PLAYER) or C_SpellBook.IsSpellInSpellBook(id, PLAYER, true)
        or C_SpellBook.IsSpellKnown(id, PET)
end

-- The spell this is now, and where that was read when its name would not do: "trade" or "book".
local function SpellNow(entry)
    local id, name = entry.id, C_Spell.GetSpellName(entry.id)
    if not name then return id end
    if Ranks().trade[name] then return Ranks().trade[name], "trade" end
    if entry.top then id = TopRank(id) end
    if not Known(id) and Ranks().book[name] then return Ranks().book[name], "book" end
    return id
end

local function MacroIndex(name)
    local index = name and GetMacroIndexByName(name)
    if index and index > 0 then return index end
end

-- spell id, item id that a macro would use now
local function MacroTarget(index)
    local spell = GetMacroSpell(index)
    if spell then return spell end
    local _, link = GetMacroItem(index)
    if link then return nil, (C_Item.GetItemInfoInstant(link)) end
end

local asked = {}                -- items whose name the game was asked for

-- How it looks and what it is: name, picture, texture object with the crop, spell, item, kind text.
-- gone = true when it no longer exists (a deleted macro, a released pet).
local function Look(entry)
    local k = entry.k
    if k == "spell" then
        local id, from = SpellNow(entry)
        local sub = not entry.top and C_Spell.GetSpellSubtext and C_Spell.GetSpellSubtext(id)
        return { name = C_Spell.GetSpellName(id), icon = C_Spell.GetSpellTexture(id), spell = id, exact = from ~= nil,
                 kind = sub and sub ~= "" and sub or "Spell" }
    elseif k == "item" or k == "toy" then
        local name = C_Item.GetItemNameByID(entry.id)
        if not name and not asked[entry.id] then
            asked[entry.id] = true
            C_Item.RequestLoadItemDataByID(entry.id)       -- GET_ITEM_INFO_RECEIVED when it is there
        end
        return { name = name, icon = C_Item.GetItemIconByID(entry.id),
                 item = entry.id, toy = k == "toy", kind = k == "toy" and "Toy" or "Item" }
    elseif k == "macro" then
        local index = MacroIndex(entry.name)
        if not index then return { name = entry.name, kind = "This macro is gone", gone = true } end
        local _, icon = GetMacroInfo(index)
        local spell, item = MacroTarget(index)
        if not icon or icon == QUESTION_MARK then
            icon = spell and C_Spell.GetSpellTexture(spell) or item and C_Item.GetItemIconByID(item) or icon
        end
        local art, from = ns.ArtForMacro(index)
        return { name = entry.name, icon = art or icon, from = from, spell = spell, item = item,
                 label = entry.name, kind = "Macro" }
    elseif k == "mount" then
        local name, spell, icon = C_MountJournal.GetMountInfoByID(entry.id)
        return { name = name, icon = icon, spell = spell, kind = "Mount", gone = not name }
    elseif k == "pet" then
        local species, custom, _, _, _, _, _, name, icon = C_PetJournal.GetPetInfoByPetID(entry.id)
        return { name = custom or name, icon = icon, kind = "Pet", gone = not species }
    elseif k == "set" then
        local id = C_EquipmentSet.GetEquipmentSetID(entry.name)
        local _, icon
        if id then _, icon = C_EquipmentSet.GetEquipmentSetInfo(id) end
        return { name = entry.name, icon = icon, kind = "Equipment set", gone = not id }
    end
    return { name = "?", kind = "?", gone = true }
end

local function SameThing(a, b)
    return a.k == b.k and a.id == b.id and a.name == b.name and (a.top or false) == (b.top or false)
end

local function SpellEntry(id)
    local now, from = SpellNow({ id = id })
    if from == "trade" then return { k = "spell", id = now, top = true } end
    return { k = "spell", id = id, top = TopRank(id) == id or nil }
end

-- What is on the mouse as a list of things, or nil and why it cannot go in.
local function FromCursor()
    local kind, a, b, c = GetCursorInfo()
    if not kind then return nil end
    if kind == "spell" then
        if type(c) ~= "number" then return nil, "That spell cannot go in a drawer." end
        if C_Spell.IsSpellPassive(c) then return nil, "That is a passive spell: there is nothing to press." end
        return { SpellEntry(c) }
    elseif kind == "petaction" and type(a) == "number" then
        return { SpellEntry(a) }
    elseif kind == "item" and tonumber(a) then
        return { { k = PlayerHasToy(tonumber(a)) and "toy" or "item", id = tonumber(a) } }
    elseif kind == "toy" and tonumber(a) then
        return { { k = "toy", id = tonumber(a) } }
    elseif kind == "macro" then
        local name = GetMacroInfo(a)
        if not name then return nil, "That macro cannot be read." end
        if string.find(name, "^BD Drawer %d+$") then return nil, "A drawer does not go in a drawer." end
        return { { k = "macro", name = name } }
    elseif kind == "mount" and tonumber(a) then
        return { { k = "mount", id = tonumber(a) } }
    elseif kind == "battlepet" and a then
        return { { k = "pet", id = a } }
    elseif kind == "equipmentset" and a then
        return { { k = "set", name = a } }
    elseif kind == "flyout" and tonumber(a) then
        -- a group of spells (portals, for one): every spell of it that is known goes in
        local list = {}
        local _, _, count = GetFlyoutInfo(tonumber(a))
        for i = 1, count or 0 do
            local id, _, known = GetFlyoutSlotInfo(tonumber(a), i)
            if id and known then list[#list + 1] = SpellEntry(id) end
        end
        if #list > 0 then return list end
    end
    return nil, "That cannot go in a drawer."
end

-- ------------------------------------------------------------------ the column

local function Secret(value) return issecretvalue and issecretvalue(value) end

-- Cooldown, count and "can it be used now". Runs in combat too; only pictures change here.
local function UpdateButton(button)
    local look = button.look
    if not look then return end
    local cooldown = button.cooldown
    if look.spell then
        local duration = C_Spell.GetSpellCooldownDuration(look.spell)
        if duration then cooldown:SetCooldownFromDurationObject(duration, true) else cooldown:Clear() end
    elseif look.item then
        local start, length = C_Item.GetItemCooldown(look.item)
        if start and length and not Secret(start) and not Secret(length) then
            cooldown:SetCooldown(start, length)
        else
            cooldown:Clear()
        end
    else
        cooldown:Clear()
    end

    local shade, count = 1, ""
    if look.gone then
        shade = 0.35
    elseif look.item and not look.toy then
        local have = C_Item.GetItemCount(look.item, false, true) or 0
        if have == 0 and not C_Item.IsEquippedItem(look.item) then shade = 0.35 end
        if have ~= 1 then count = tostring(have) end
        if have == 0 and C_Item.IsEquippedItem(look.item) then count = "" end
    end
    local r, g, b = shade, shade, shade
    if look.spell and not look.gone then
        local usable, noPower = C_Spell.IsSpellUsable(look.spell)
        if noPower then r, g, b = 0.4, 0.45, 1 elseif not usable then r, g, b = 0.4, 0.4, 0.4 end
    end
    button.icon:SetVertexColor(r, g, b)
    button.count:SetText(count)
end

local function UpdateColumn(pop)
    for i = 1, pop.used or 0 do UpdateButton(pop.buttons[i]) end
end

local function ShowTooltip(self)
    local look = self.look
    if not look then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if look.gone then
        GameTooltip:SetText(look.name or "Gone")
        GameTooltip:AddLine(look.kind or "", 1, 0.4, 0.4)
    elseif look.spell then
        GameTooltip:SetSpellByID(look.spell)
    elseif look.toy then
        GameTooltip:SetToyByItemID(look.item)
    elseif look.item then
        GameTooltip:SetItemByID(look.item)
    else
        GameTooltip:SetText(look.name or "?")
        GameTooltip:AddLine(look.kind, 1, 1, 1)
    end
    GameTooltip:Show()
end

-- The look of the game's own action buttons, drawn from the same pictures.
local function Dress(button)
    button.icon = button:CreateTexture(nil, "BACKGROUND", nil, 1)
    button.icon:SetAllPoints()
    local mask = button:CreateMaskTexture()
    mask:SetAtlas("UI-HUD-ActionBar-IconFrame-Mask", true)
    mask:SetPoint("CENTER", button.icon)
    button.icon:AddMaskTexture(mask)
    local frame = button:CreateTexture(nil, "ARTWORK")
    frame:SetAtlas("UI-HUD-ActionBar-IconFrame")
    frame:SetSize(46, 45)
    frame:SetPoint("TOPLEFT")
    button:SetHighlightAtlas("UI-HUD-ActionBar-IconFrame-Mouseover")
    button:SetPushedAtlas("UI-HUD-ActionBar-IconFrame-Down")
    button.cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    button.cooldown:SetPoint("TOPLEFT", 3, -3)
    button.cooldown:SetPoint("BOTTOMRIGHT", -3, 3)
    button.cooldown:SetDrawBling(false)
    button.cooldown:SetDrawEdge(false)
    local top = CreateFrame("Frame", nil, button)      -- texts stay above the cooldown
    top:SetAllPoints()
    top:SetFrameLevel(button:GetFrameLevel() + 5)
    button.count = top:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    button.count:SetPoint("BOTTOMRIGHT", -5, 5)
    button.label = top:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmallOutline")
    button.label:SetPoint("BOTTOM", 0, 2)
    button.label:SetSize(36, 10)
end

-- After a press the column closes, unless this drawer is told to stay open. "control" is the column.
local BEFORE_PRESS = [[ return nil, "used" ]]
local AFTER_PRESS = [[ if control:GetAttribute("closes") then control:Hide() end ]]

local function ButtonOf(pop, index)
    local button = pop.buttons[index]
    if not button then
        button = CreateFrame("Button", "ButtonDrawerBar" .. pop.number .. "Slot" .. index, pop, "SecureActionButtonTemplate")
        button:SetSize(CELL, CELL)
        -- one press, on the way up, whatever "cast on key down" is set to
        button:RegisterForClicks("LeftButtonUp")
        button:SetAttribute("useOnKeyDown", false)
        Dress(button)
        button:SetScript("OnEnter", ShowTooltip)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)
        SecureHandlerWrapScript(button, "OnClick", pop, BEFORE_PRESS, AFTER_PRESS)
        pop.buttons[index] = button
    end
    return button
end

-- What a press does, as the game's secure button understands it.
local function Arm(button, entry, look)
    local kind, value, attribute = nil, nil, nil
    if look.gone then
        kind = nil
    elseif entry.k == "spell" then
        -- by name the game casts the highest rank known, by number exactly this rank
        kind, attribute, value = "spell", "spell", entry.top and not look.exact and look.name or look.spell
    elseif entry.k == "mount" then
        kind, attribute, value = "spell", "spell", look.name
    elseif entry.k == "item" then
        kind, attribute, value = "item", "item", "item:" .. entry.id
    elseif entry.k == "toy" then
        kind, attribute, value = "toy", "toy", entry.id
    elseif entry.k == "macro" then
        kind, attribute, value = "macro", "macro", entry.name
    elseif entry.k == "set" then
        kind, attribute, value = "equipmentset", "equipmentset", entry.name
    elseif entry.k == "pet" then
        kind, attribute, value = "macro", "macrotext", (_G.SLASH_SUMMON_BATTLE_PET1 or "/summonpet") .. " " .. entry.id
    end
    for _, name in ipairs({ "spell", "item", "toy", "macro", "macrotext", "equipmentset" }) do
        button:SetAttribute(name, name == attribute and value or nil)
    end
    button:SetAttribute("type", kind)
end

local function PictureOf(n)
    local drawer = Drawer(n)
    local pick = drawer and drawer.picture
    if pick == "first" then
        local first = drawer.items[1] and Look(drawer.items[1])
        if first and first.icon then return first.icon, first.from end
    end
    return "Interface\\Icons\\" .. (type(pick) == "number" and PICTURES[pick] or PICTURES[(n - 1) % #PICTURES + 1])
end

-- Fill a column from what is saved. Out of combat only.
local function FillColumn(n)
    local pop, drawer = pops[n], Drawer(n)
    local items = drawer and drawer.items or {}
    local rows = pop.rows or COLUMN_MAX
    local count = math.min(#items, SLOTS)
    for i = 1, count do
        local entry, button = items[i], ButtonOf(pop, i)
        if entry.k == "spell" then
            -- a profession is kept as the rank it is now
            local now, from = SpellNow(entry)
            if from == "trade" then entry.id, entry.top = now, true end
        end
        local look = Look(entry)
        button.look = look
        CopyArt(button.icon, look.icon or QUESTION_MARK, look.from)
        button.label:SetText(look.label or "")
        Arm(button, entry, look)
        local column, row = math.floor((i - 1) / rows), (i - 1) % rows
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", EDGE + column * (CELL + GAP), -EDGE - STRIP - GAP - row * (CELL + GAP))
        button:Show()
        UpdateButton(button)
    end
    for i = count + 1, #pop.buttons do
        pop.buttons[i]:Hide()
        pop.buttons[i].look = nil
    end
    pop.used = count
    local columns = math.max(1, math.ceil(count / rows))
    local deep = math.min(count, rows)
    pop:SetSize(columns * (CELL + GAP) - GAP + 2 * EDGE, 2 * EDGE + STRIP + deep * (CELL + GAP))
    pop:SetAttribute("closes", not (drawer and drawer.stay) and true or nil)
    pop.plus.label:SetText(count == 0 and "+ Fill" or "+")
    CopyArt(toggles[n].icon, PictureOf(n))
end

-- ------------------------------------------------------------------ where a column opens

-- Secure code: n is the drawer. Closes it when open. Else closes the others and opens it at the
-- bar button that was pressed: the one under the mouse, or for a key press the one in sight.
-- Not on any of the game's bars (a bar of another addon): at the mouse.
local OPEN = [[
    local n = ...
    local pop = self:GetFrameRef("pop" .. n)
    if pop:IsShown() then pop:Hide() return end
    for i = 1, self:GetAttribute("drawers") do
        if i ~= n then self:GetFrameRef("pop" .. i):Hide() end
    end
    local at, sure
    for i = 1, self:GetAttribute("buttons") do
        local has = self:GetAttribute("has" .. n .. "-" .. i)
        if has then
            local button = self:GetFrameRef("bar" .. i)
            if button:IsVisible() then
                if button:IsUnderMouse() then at = i break end
                if not at or (has == "now" and not sure) then at = i end
                sure = sure or has == "now"
            end
        end
    end
    pop:ClearAllPoints()
    if at then
        pop:SetScale(self:GetAttribute("scale" .. at) or 1)
        pop:SetPoint(self:GetAttribute("point" .. at), self:GetFrameRef("bar" .. at), self:GetAttribute("to" .. at),
            self:GetAttribute("x" .. at), self:GetAttribute("y" .. at))
    else
        pop:SetPoint("BOTTOM", "$cursor", "BOTTOM", 0, 20)
    end
    pop:Show()
]]

-- The drawer whose macro is on this action slot, or nil.
local function DrawerOnSlot(slot)
    if not slot then return nil end
    local kind, id = GetActionInfo(slot)
    if kind ~= "macro" or not id or Secret(id) then return nil end
    local _, _, body = GetMacroInfo(id)
    return body and tonumber(string.match(body, "^/click ButtonDrawerBar(%d+)%s*$"))
end

-- Which way a column opens from a bar button: up from a bar low on the screen, down from a high
-- one, and beside a bar that itself stands upright, so the column never covers its own bar.
local function Direction(button, neighbour)
    local x, y = button:GetCenter()
    local nx, ny = nil, nil
    if neighbour then nx, ny = neighbour:GetCenter() end
    if not x or Secret(x) or Secret(y) then return "UP" end
    local scale = button:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local high = y * scale > UIParent:GetHeight() / 2
    if nx and ny and math.abs(nx - x) < math.abs(ny - y) then
        return x * scale > UIParent:GetWidth() / 2 and "LEFT" or "RIGHT", high
    end
    return high and "DOWN" or "UP", high
end

local ARROW_TURN = { UP = 0, RIGHT = -math.pi / 2, DOWN = math.pi, LEFT = math.pi / 2 }

local function Arrow(button, way)
    local arrow = arrows[button]
    if not arrow then
        if not way then return end
        arrow = button:CreateTexture(nil, "OVERLAY", nil, 4)
        arrow:SetAtlas("UI-HUD-ActionBar-Flyout")
        arrow:SetSize(18, 7)
        arrows[button] = arrow
    end
    arrow:SetShown(way ~= nil)
    if way then
        arrow:SetRotation(ARROW_TURN[way])
        arrow:ClearAllPoints()
        local side = way == "UP" and "TOP" or way == "DOWN" and "BOTTOM" or way
        arrow:SetPoint("CENTER", button, side, (way == "LEFT" and 1 or way == "RIGHT" and -1 or 0),
            (way == "UP" and -1 or way == "DOWN" and 1 or 0))
    end
end

-- The small arrows on the bar buttons that hold a drawer. Pictures only, so also in combat.
local function RefreshArrows()
    for _, bar in ipairs(bars) do
        Arrow(bar.button, DrawerOnSlot(bar.button.action) and (Direction(bar.button, bar.neighbour)) or nil)
    end
end

-- A setting for the secure code, written only when it is another than before.
local told = {}
local function TellHub(name, value)
    if told[name] ~= value then
        told[name] = value
        hub:SetAttribute(name, value)
    end
end

-- Finds the drawers on the bars and tells the secure code where each column goes. The main bar
-- shows another page at times: a drawer on any of its pages belongs to the same twelve buttons.
local function RefreshPlaces()
    if Locked() then waiting = true return end
    local onMain, room, elsewhere = {}, {}, {}
    for _, bar in ipairs(bars) do
        if not bar.main and bar.button.action and bar.button:IsVisible() then elsewhere[bar.button.action] = true end
    end
    for slot = 1, 180 do
        local n = not elsewhere[slot] and DrawerOnSlot(slot)
        if n then onMain[(slot - 1) % 12 + 1 .. "-" .. n] = true end
    end
    for i, bar in ipairs(bars) do
        local button = bar.button
        local way, high = Direction(button, bar.neighbour)
        local own = DrawerOnSlot(button.action)
        for n = 1, DRAWERS do
            local has = own == n or (bar.main and onMain[bar.index .. "-" .. n]) or false
            TellHub("has" .. n .. "-" .. i, has and (own == n and "now" or "page") or nil)
            if has and not room[n] and button:IsVisible() then room[n] = { button = button, way = way, high = high } end
        end
        local point, to, x, y = "BOTTOM", "TOP", 0, 6
        if way == "DOWN" then
            point, to, y = "TOP", "BOTTOM", -6
        elseif way ~= "UP" then
            local edge = high and "TOP" or "BOTTOM"
            point, to = edge .. (way == "LEFT" and "RIGHT" or "LEFT"), edge .. way
            x, y = way == "LEFT" and -6 or 6, 0
        end
        TellHub("point" .. i, point)
        TellHub("to" .. i, to)
        TellHub("x" .. i, x)
        TellHub("y" .. i, y)
        TellHub("scale" .. i, button:GetEffectiveScale() / UIParent:GetEffectiveScale())
    end
    -- as many in one column as the screen has room for on that side of the bar
    for n = 1, DRAWERS do
        local rows, place = COLUMN_MAX, room[n]
        if place then
            local scale = place.button:GetEffectiveScale() / UIParent:GetEffectiveScale()
            local _, y = place.button:GetCenter()
            if y and not Secret(y) then
                local space = UIParent:GetHeight() / scale - y
                if place.high then space = y end
                space = space - CELL / 2 - 6 - 2 * EDGE - STRIP
                rows = math.max(COLUMN_MIN, math.min(COLUMN_MAX, math.floor(space / (CELL + GAP))))
            end
        end
        pops[n].rows = rows
        pops[n].placed = place ~= nil
    end
end

local function Refresh()
    if not hub then return end
    ranks = nil
    RefreshArrows()
    if Locked() then
        waiting = true
    else
        waiting = false
        RefreshPlaces()
        for n = 1, DRAWERS do FillColumn(n) end
        ns.PaintActionButtons()
    end
    RefreshWindow()
end

local queued = false
local function QueueRefresh()
    if queued then return end
    queued = true
    C_Timer.After(0.2, function() queued = false Refresh() end)
end

-- ------------------------------------------------------------------ putting in, taking out

-- list: things to put in drawer n, at place `at` (nil: at the end).
local function PutIn(n, list, at)
    if Locked() then Tell("Not in combat. Try again after the fight.", true) return end
    local drawer = Drawer(n, true)
    local put, last = 0, nil
    for _, entry in ipairs(list) do
        local old
        for i, there in ipairs(drawer.items) do if SameThing(there, entry) then old = i end end
        last = Look(entry).name or "That"
        if old and at then
            -- dropped on another place: it moves there
            table.remove(drawer.items, old)
            if old < at then at = at - 1 end
        end
        if old and not at then
            Tell(last .. " is already in " .. Name(n) .. ".", true)
        elseif #drawer.items >= SLOTS then
            Tell(Name(n) .. " is full.", true)
            break
        else
            table.insert(drawer.items, math.min(at or math.huge, #drawer.items + 1), entry)
            put = put + 1
            if at then at = at + 1 end
        end
    end
    if put == 1 then Tell(last .. " is in " .. Name(n) .. ".") end
    if put > 1 then Tell(put .. " spells are in " .. Name(n) .. ".") end
    Refresh()
end

local function PutCursorIn(n, at)
    if Locked() then Tell("Not in combat. Try again after the fight.", true) return end
    local list, why = FromCursor()
    if not list then
        if why then Tell(why, true) end
        return
    end
    ClearCursor()
    PutIn(n, list, at)
end

-- ------------------------------------------------------------------ dropping on the screen
-- While something that fits is on the mouse, the open column and the drawer buttons on the bars
-- are covered by a "drop here" sheet: a drop on the bar button goes into the drawer instead of
-- taking the drawer's place on the bar. Out of combat only.

local sheets = {}

local function Sheet(index)
    local sheet = sheets[index]
    if not sheet then
        sheet = CreateFrame("Button", nil, UIParent)
        sheet:SetFrameStrata("FULLSCREEN")
        Fill(sheet, { C.accent[1], C.accent[2], C.accent[3], 0.22 })
        Outline(sheet, C.accent)
        sheet.line = sheet:CreateTexture(nil, "OVERLAY")
        sheet.line:SetColorTexture(1, 1, 1, 0.9)
        sheet.line:SetSize(CELL, 3)
        sheet:RegisterForClicks("LeftButtonUp")
        local function Place(self)
            if not self.pop then return nil end
            local rows, used = self.pop.rows or COLUMN_MAX, self.pop.used or 0
            local x, y = GetCursorPosition()
            local scale = self.pop:GetEffectiveScale()
            local left, top = self.pop:GetLeft(), self.pop:GetTop()
            if not left or not top or used == 0 then return nil end
            local column = math.floor((x / scale - left - EDGE) / (CELL + GAP))
            local row = math.floor((top - EDGE - STRIP - GAP - y / scale) / (CELL + GAP) + 0.5)
            column = math.max(0, math.min(math.ceil(used / rows) - 1, column))
            row = math.max(0, math.min(rows, row))
            return math.min(used + 1, column * rows + row + 1), column, row
        end
        local function Drop(self) PutCursorIn(self.number, (Place(self))) end
        sheet:SetScript("OnReceiveDrag", Drop)
        sheet:SetScript("OnClick", Drop)
        sheet:SetScript("OnUpdate", function(self)
            local at, column, row = nil, nil, nil
            if self:IsMouseOver() then at, column, row = Place(self) end
            self.line:SetShown(at ~= nil)
            if at then
                self.line:SetPoint("TOPLEFT", EDGE + column * (CELL + GAP), -EDGE - STRIP - row * (CELL + GAP))
            end
        end)
        sheets[index] = sheet
    end
    return sheet
end

local function HideSheets() for _, sheet in ipairs(sheets) do sheet:Hide() end end

local function ShowSheets()
    HideSheets()
    if not hub or Locked() or not GetCursorInfo() or not FromCursor() then return end
    local index = 0
    local function Cover(over, n, pop)
        index = index + 1
        local sheet = Sheet(index)
        sheet.number, sheet.pop = n, pop
        sheet:SetScale(over:GetEffectiveScale() / UIParent:GetEffectiveScale())
        sheet:ClearAllPoints()
        sheet:SetAllPoints(over)
        sheet.line:Hide()
        sheet:Show()
    end
    for n = 1, DRAWERS do
        if pops[n]:IsShown() then Cover(pops[n], n, pops[n]) end
    end
    for _, bar in ipairs(bars) do
        local n = DrawerOnSlot(bar.button.action)
        if n and pops[n] and bar.button:IsVisible() then Cover(bar.button, n) end
    end
end

-- ------------------------------------------------------------------ making it all

local function CreateColumn(n)
    local pop = CreateFrame("Frame", "ButtonDrawerBar" .. n .. "Column", UIParent, "SecureHandlerBaseTemplate")
    pop.number, pop.buttons, pop.used = n, {}, 0
    pop:SetFrameStrata("DIALOG")
    pop:SetClampedToScreen(true)
    pop:EnableMouse(true)
    pop:SetPoint("CENTER")
    pop:Hide()
    Fill(pop, { 0.05, 0.05, 0.06, 0.92 })
    Outline(pop, C.border)
    local plus = CreateFrame("Button", nil, pop)
    plus:SetPoint("TOPLEFT", EDGE, -EDGE)
    plus:SetPoint("TOPRIGHT", -EDGE, -EDGE)
    plus:SetHeight(STRIP)
    plus.fill = Fill(plus, C.button)
    plus.outline = Outline(plus, C.edge)
    plus.label = Text(plus, "+")
    plus.label:SetPoint("CENTER")
    plus:SetScript("OnEnter", function(self) self.hovered = true Paint(self) end)
    plus:SetScript("OnLeave", function(self) self.hovered = false Paint(self) end)
    plus:SetScript("OnClick", function() ns.OpenBars(n) end)
    Tooltip(plus, Name(n), "Opens the window where you put things in this drawer, take them out and change their order. " ..
        "You can also drop a spell, item, macro, mount or toy straight onto the open drawer.")
    pop.plus = plus
    pop:HookScript("OnShow", function(self)
        UpdateColumn(self)
        ShowSheets()
    end)
    pop:HookScript("OnHide", function()
        GameTooltip:Hide()
        ShowSheets()
    end)
    return pop
end

local function CreateAll()
    hub = CreateFrame("Frame", "ButtonDrawerBarHub", UIParent, "SecureHandlerBaseTemplate")
    hub:SetAttribute("drawers", DRAWERS)
    hub:SetAttribute("Open", OPEN)
    for _, prefix in ipairs(ns.BAR_PREFIXES) do
        for i = 1, 12 do
            local button = _G[prefix .. i]
            if button then
                bars[#bars + 1] = { button = button, index = i, main = prefix == "ActionButton",
                                    neighbour = _G[prefix .. (i < 12 and i + 1 or i - 1)] }
                SecureHandlerSetFrameRef(hub, "bar" .. #bars, button)
            end
        end
    end
    hub:SetAttribute("buttons", #bars)
    for n = 1, DRAWERS do
        pops[n] = CreateColumn(n)
        SecureHandlerSetFrameRef(hub, "pop" .. n, pops[n])
        local toggle = CreateFrame("Button", "ButtonDrawerBar" .. n, UIParent, "SecureHandlerClickTemplate")
        toggle:SetSize(1, 1)
        toggle:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -10, 10)
        toggle:SetAttribute("number", n)
        SecureHandlerSetFrameRef(toggle, "hub", hub)
        toggle:SetAttribute("_onclick", [[ self:GetFrameRef("hub"):RunAttribute("Open", self:GetAttribute("number")) ]])
        -- the picture the bar button gets (Manage.lua paints it there)
        toggle.icon = toggle:CreateTexture(nil, "ARTWORK")
        toggle.icon:SetAlpha(0)
        toggles[n] = toggle
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")

local REFRESH_ON = {
    "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR", "UPDATE_MACROS", "SPELLS_CHANGED",
    "LEARNED_SPELL_IN_SKILL_LINE", "SKILL_LINES_CHANGED",
    "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED", "EDIT_MODE_LAYOUTS_UPDATED", "EQUIPMENT_SETS_CHANGED",
    "PLAYER_ENTERING_WORLD",
}
local UPDATE_ON = {
    "SPELL_UPDATE_COOLDOWN", "BAG_UPDATE_COOLDOWN", "SPELL_UPDATE_USABLE", "BAG_UPDATE_DELAYED",
    "PLAYER_EQUIPMENT_CHANGED",
}
local updateOn = {}
for _, event in ipairs(UPDATE_ON) do updateOn[event] = true end

events:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        for _, name in ipairs(REFRESH_ON) do self:RegisterEvent(name) end
        for _, name in ipairs(UPDATE_ON) do self:RegisterEvent(name) end
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        self:RegisterEvent("PLAYER_REGEN_DISABLED")
        self:RegisterEvent("CURSOR_CHANGED")
        self:RegisterEvent("GET_ITEM_INFO_RECEIVED")
        self:RegisterUnitEvent("UNIT_PET", "player")
        Refresh()
    elseif updateOn[event] then
        for n = 1, DRAWERS do
            if pops[n]:IsShown() then UpdateColumn(pops[n]) end
        end
    elseif event == "CURSOR_CHANGED" then
        ShowSheets()
    elseif event == "PLAYER_REGEN_DISABLED" then
        HideSheets()
        RefreshWindow()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if waiting then Refresh() else RefreshWindow() end
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if window and window:IsShown() then RefreshWindow() end
    else
        ranks = nil
        QueueRefresh()
    end
end)

-- Called by Core.lua as soon as the saved settings are there: secure frames can still be made
-- then, also after a /reload in the middle of a fight.
function ns.StartBars()
    if hub then return end
    CreateAll()
    if not Locked() then
        RefreshPlaces()
        for n = 1, DRAWERS do FillColumn(n) end
    end
end

-- ------------------------------------------------------------------ onto the action bar

local function IsOnBar(n)
    for slot = 1, 180 do if DrawerOnSlot(slot) == n then return true end end
    return false
end

local function OnMouse(n)
    if Locked() then Tell("Not in combat. Try again after the fight.", true) return end
    Drawer(n, true)
    FillColumn(n)
    local icon = ns.MacroIcon(toggles[n].icon:GetTexture(), PICTURES[1])
    return ns.MakeMacro(MacroName(n), icon, "/click ButtonDrawerBar" .. n)
end

-- Puts the drawer in the first empty slot of the bars in sight.
local function OnFreeSlot(n)
    if Locked() then Tell("Not in combat. Try again after the fight.", true) return end
    for _, bar in ipairs(bars) do
        local slot = bar.button.action
        if slot and bar.button:IsVisible() and not HasAction(slot) then
            if OnMouse(n) then
                PlaceAction(slot)
                ClearCursor()
                Tell(Name(n) .. " is on your action bar. Click it there to open it.")
                QueueRefresh()
            end
            return
        end
    end
    Tell("There is no empty slot on the bars you see.", true)
end

-- ------------------------------------------------------------------ what can be added

local function AddSpell(list, seen, id, sub)
    if not id or seen[id] or C_Spell.IsSpellPassive(id) then return end
    seen[id] = true
    list[#list + 1] = { entry = SpellEntry(id), note = sub }
end

local SOURCES = {
    { "Spells", function(list)
        local seen, kinds = {}, Enum.SpellBookItemType
        for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
            local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
            if info and not info.shouldHide and not info.offSpecID then
                for slot = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
                    local item = C_SpellBook.GetSpellBookItemInfo(slot, Enum.SpellBookSpellBank.Player)
                    if item and item.itemType == kinds.Flyout then
                        local _, _, count = GetFlyoutInfo(item.actionID)
                        for i = 1, count or 0 do
                            local id, _, known = GetFlyoutSlotInfo(item.actionID, i)
                            if known then AddSpell(list, seen, id, item.name) end
                        end
                    elseif item and item.itemType == kinds.Spell and not item.isPassive and not item.isOffSpec then
                        AddSpell(list, seen, item.actionID, item.subName)
                    end
                end
            end
        end
    end },
    { "Bags", function(list)
        local seen = {}
        local function Add(id)
            if id and not seen[id] and (C_Item.GetItemSpell(id) or C_Item.IsEquippableItem(id)) then
                seen[id] = true
                list[#list + 1] = { entry = { k = PlayerHasToy(id) and "toy" or "item", id = id } }
            end
        end
        for bag = 0, (NUM_BAG_SLOTS or 4) + 1 do
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local info = C_Container.GetContainerItemInfo(bag, slot)
                if info then Add(info.itemID) end
            end
        end
        for slot = 1, 19 do
            local id = GetInventoryItemID("player", slot)
            if id and C_Item.GetItemSpell(id) then Add(id) end
        end
    end },
    { "Macros", function(list)
        local account, character = GetNumMacros()
        local consts = Constants and Constants.MacroConsts
        local accountMax = consts and consts.MAX_ACCOUNT_MACROS or 120
        for i = 1, (account or 0) + (character or 0) do
            local name = GetMacroInfo(i <= account and i or accountMax + i - account)
            if name and not string.find(name, "^BD Drawer %d+$") then
                list[#list + 1] = { entry = { k = "macro", name = name } }
            end
        end
    end },
    { "Mounts", function(list)
        for _, id in ipairs(C_MountJournal.GetMountIDs() or {}) do
            local _, _, _, _, _, _, _, _, _, hidden, collected = C_MountJournal.GetMountInfoByID(id)
            if collected and not hidden then list[#list + 1] = { entry = { k = "mount", id = id } } end
        end
    end },
    { "Toys", function(list)
        for i = 1, C_ToyBox.GetNumFilteredToys() or 0 do
            local id = C_ToyBox.GetToyFromIndex(i)
            if id and id > 0 and PlayerHasToy(id) then list[#list + 1] = { entry = { k = "toy", id = id } } end
        end
    end },
    { "Pets", function(list)
        for i = 1, (C_PetJournal.GetNumPets()) or 0 do
            local id, _, owned = C_PetJournal.GetPetInfoByIndex(i)
            if id and owned then list[#list + 1] = { entry = { k = "pet", id = id } } end
        end
    end },
    { "Sets", function(list)
        for _, id in ipairs(C_EquipmentSet.GetEquipmentSetIDs() or {}) do
            local name = C_EquipmentSet.GetEquipmentSetInfo(id)
            if name then list[#list + 1] = { entry = { k = "set", name = name } } end
        end
    end },
}

local function Choices()
    local list, found = {}, {}
    for _, source in ipairs(SOURCES) do
        if source[1] == category then source[2](list) end
    end
    local wanted = string.lower(search)
    for _, choice in ipairs(list) do
        choice.look = Look(choice.entry)
        if wanted == "" or string.find(string.lower(choice.look.name or ""), wanted, 1, true) then
            found[#found + 1] = choice
        end
    end
    table.sort(found, function(a, b)
        local an, bn = a.look.name or "~", b.look.name or "~"
        if an ~= bn then return an < bn end
        return (a.entry.id or 0) ~= (b.entry.id or 0) and tostring(a.entry.id) < tostring(b.entry.id)
    end)
    return found
end

-- ------------------------------------------------------------------ the window

local WIDTH, PAD, HALF = 740, 12, 352
local ROW = 30
local LEFT_TOP, LEFT_ROWS, RIGHT_TOP, RIGHT_ROWS = 144, 9, 204, 7

-- A list with a scroll bar and two scroll buttons. make(row) adds a row's own parts, show(row, thing, i)
-- fills it.
local function List(x, top, count, make, show)
    local list = { offset = 0, rows = {}, things = {} }
    for i = 1, count do
        local row = CreateFrame("Frame", nil, window)
        row:SetSize(HALF - 18, ROW - 2)
        row:SetPoint("TOPLEFT", x, -top - (i - 1) * ROW)
        row:EnableMouse(true)
        Fill(row, i % 2 == 1 and C.rowA or C.rowB)
        local glow = row:CreateTexture(nil, "HIGHLIGHT")
        glow:SetAllPoints()
        glow:SetColorTexture(C.rowHover[1], C.rowHover[2], C.rowHover[3], C.rowHover[4])
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(24, 24)
        row.icon:SetPoint("LEFT", 4, 0)
        row.name = Text(row, "", "GameFontHighlight")
        row.name:SetPoint("LEFT", 34, 0)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.kind = Text(row, "", "GameFontHighlightSmall", C.dim)
        row.kind:SetJustifyH("RIGHT")
        row.kind:SetWordWrap(false)
        row:SetScript("OnEnter", ShowTooltip)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        make(row)
        list.rows[i] = row
    end
    local bar = CreateFrame("Slider", nil, window)
    bar:SetOrientation("VERTICAL")
    bar:SetSize(12, count * ROW - 2)
    bar:SetPoint("TOPLEFT", x + HALF - 14, -top)
    Fill(bar, C.input)
    Outline(bar, C.edge)
    bar.thumb = bar:CreateTexture(nil, "ARTWORK")
    bar.thumb:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
    bar.thumb:SetSize(8, 40)
    bar:SetThumbTexture(bar.thumb)
    bar:SetValueStep(1)
    bar:SetObeyStepOnDrag(true)
    bar:SetMinMaxValues(0, 0)
    bar:SetValue(0)
    function list:Draw()
        local most = math.max(0, #self.things - count)
        self.offset = math.max(0, math.min(most, self.offset))
        for i, row in ipairs(self.rows) do
            local thing = self.things[i + self.offset]
            row:SetShown(thing ~= nil)
            row.look = thing and thing.look
            if thing then
                CopyArt(row.icon, thing.look.icon or QUESTION_MARK, thing.look.from)
                row.icon:SetDesaturated(thing.look.gone and true or false)
                row.name:SetText(thing.look.name or "...")
                local c = thing.look.gone and C.dim or C.text
                row.name:SetTextColor(c[1], c[2], c[3])
                row.kind:SetText(thing.note and thing.note ~= "" and thing.note or thing.look.kind)
                show(row, thing, i + self.offset)
            end
        end
        bar.setting = true
        bar:SetMinMaxValues(0, most)
        bar:SetValue(self.offset)
        bar.setting = false
        bar:SetEnabled(most > 0)
        bar.thumb:SetAlpha(most > 0 and 1 or 0.35)
        self.up:SetUsable(self.offset > 0)
        self.down:SetUsable(self.offset < most)
        self.up:SetShown(most > 0)
        self.down:SetShown(most > 0)
    end
    local function Step(by)
        list.offset = list.offset + by
        list:Draw()
    end
    bar:SetScript("OnValueChanged", function(self, value)
        if self.setting then return end
        list.offset = math.floor(value + 0.5)
        list:Draw()
    end)
    local wheel = CreateFrame("Frame", nil, window)
    wheel:SetPoint("TOPLEFT", x, -top)
    wheel:SetSize(HALF, count * ROW)
    wheel:EnableMouseWheel(true)
    wheel:SetScript("OnMouseWheel", function(_, delta) Step(-delta) end)
    list.down = Flat(window, "Scroll down", 78, function() Step(count - 1) end)
    list.up = Flat(window, "Scroll up", 66, function() Step(1 - count) end)
    list.up:SetPoint("RIGHT", list.down, "LEFT", -4, 0)
    return list
end

local function Change(fn)
    if Locked() then Tell("Not in combat. Try again after the fight.", true) return end
    fn(Drawer(openTab, true))
    Refresh()
end

local function CreateWindow()
    window = CreateFrame("Frame", "ButtonDrawerBarsWindow", UIParent)
    window:SetSize(WIDTH, 508)
    window:SetPoint("CENTER")
    window:SetFrameStrata("DIALOG")
    window:SetMovable(true)
    window:EnableMouse(true)
    window:SetClampedToScreen(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    tinsert(UISpecialFrames, "ButtonDrawerBarsWindow")
    Fill(window, C.panel)
    Outline(window, C.border)

    local title = Text(window, "Bar Drawers", "GameFontNormalLarge", { 1, 1, 1 })
    title:SetPoint("TOP", 0, -10)
    local subtitle = Text(window, "One button on your action bar that folds out everything you put in it",
        "GameFontHighlightSmall", C.dim)
    subtitle:SetPoint("TOP", title, "BOTTOM", 0, -2)
    local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    close:SetScript("OnClick", function() window:Hide() end)

    -- which drawer
    tabs = {}
    for n = 1, DRAWERS do
        tabs[n] = Flat(window, Name(n), 70, function()
            openTab = n
            inside.offset = 0
            note:SetText("")
            RefreshWindow()
        end)
    end
    addTab = Flat(window, "+ New", 56, function()
        for n = 1, DRAWERS do
            if not Drawer(n) then
                openTab = n
                Drawer(n, true)
                Tell(Name(n) .. " is new and empty. Add things to it, then put it on your action bar.")
                Refresh()
                return
            end
        end
    end)
    Tooltip(addTab, "Another drawer", "Up to " .. DRAWERS .. " for each character: one for mounts, one for potions, one for buffs...")

    -- this drawer
    picture = window:CreateTexture(nil, "ARTWORK")
    picture:SetSize(30, 30)
    picture:SetPoint("TOPLEFT", PAD, -80)
    local function Turn(step)
        Change(function(drawer)
            local now = drawer.picture == "first" and #PICTURES + 1 or drawer.picture or (openTab - 1) % #PICTURES + 1
            now = (now - 1 + step) % (#PICTURES + 1) + 1
            drawer.picture = now > #PICTURES and "first" or now
        end)
    end
    local before = Flat(window, "<", 22, function() Turn(-1) end)
    before:SetPoint("LEFT", picture, "RIGHT", 6, 0)
    local after = Flat(window, ">", 22, function() Turn(1) end)
    after:SetPoint("LEFT", before, "RIGHT", 4, 0)
    for _, button in ipairs({ before, after }) do
        Tooltip(button, "Picture", "The picture of this drawer on your action bar. One of them is the picture of the first thing in it.")
    end
    local free = Flat(window, "Put it in a free bar slot", 160, function() OnFreeSlot(openTab) RefreshWindow() end)
    free:SetPoint("LEFT", after, "RIGHT", 14, 0)
    Tooltip(free, "Put it in a free bar slot", "Puts this drawer in the first empty slot of the action bars you see.")
    local mouse = Flat(window, "Take it on the mouse", 140, function() OnMouse(openTab) end)
    mouse:SetPoint("LEFT", free, "RIGHT", 6, 0)
    Tooltip(mouse, "Take it on the mouse", "Then click the action bar slot where you want it.")
    closeSwitch = Switch(window, "Close after use", 118, function(on)
        Change(function(drawer) drawer.stay = not on or nil end)
    end)
    closeSwitch:SetPoint("LEFT", mouse, "RIGHT", 6, 0)
    Tooltip(closeSwitch, "Close after use", "On: the drawer folds back when you have used something in it. " ..
        "Off: it stays open until you click its button on the bar again.")
    removeButton = Flat(window, "Empty it", 76, function(self)
        if not self.sure then
            self.sure = true
            self.label:SetText("Sure?")
            C_Timer.After(4, function() self.sure = nil RefreshWindow() end)
            return
        end
        self.sure = nil
        if Locked() then Tell("Not in combat. Try again after the fight.", true) return end
        Mine()[openTab] = nil
        Tell(Name(openTab) .. " is empty. Its button stays on your bar until you take it off.")
        Refresh()
    end)
    removeButton:SetPoint("TOPRIGHT", -PAD, -85)
    Tooltip(removeButton, "Empty it", "Takes everything out of this drawer. Asks once more first.")

    -- what is in it
    local right = PAD + HALF + PAD
    local insideTitle = Heading(window, "IN THIS DRAWER")
    insideTitle:SetPoint("TOPLEFT", PAD, -122)
    inside = List(PAD, LEFT_TOP, LEFT_ROWS, function(row)
        row.name:SetWidth(134)
        row.remove = Flat(row, "Remove", 52, function()
            Change(function(drawer) table.remove(drawer.items, row.index) end)
        end)
        row.remove:SetPoint("RIGHT", -4, 0)
        row.down = Flat(row, "Down", 40, function()
            Change(function(drawer)
                local items, i = drawer.items, row.index
                if items[i + 1] then items[i], items[i + 1] = items[i + 1], items[i] end
            end)
        end)
        row.down:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
        row.up = Flat(row, "Up", 28, function()
            Change(function(drawer)
                local items, i = drawer.items, row.index
                if items[i - 1] then items[i], items[i - 1] = items[i - 1], items[i] end
            end)
        end)
        row.up:SetPoint("RIGHT", row.down, "LEFT", -4, 0)
        row.kind:Hide()
    end, function(row, _, index)
        row.index = index
        row.up:SetUsable(index > 1)
        row.down:SetUsable(index < #inside.things)
    end)
    inside.down:SetPoint("TOPRIGHT", window, "TOPLEFT", PAD + HALF, -118)
    window.empty = Text(window, "Nothing in it yet. Press Add on the right,\nor drop something in the box below.", "GameFontHighlight", C.dim)
    window.empty:SetPoint("TOP", window, "TOPLEFT", PAD + HALF / 2, -LEFT_TOP - 100)

    -- what can go in
    local addTitle = Heading(window, "ADD TO IT")
    addTitle:SetPoint("TOPLEFT", right, -122)
    window.kinds = {}
    for i, source in ipairs(SOURCES) do
        local button = Flat(window, source[1], 47, function()
            category = source[1]
            adding.offset = 0
            RefreshWindow()
        end)
        button:SetPoint("TOPLEFT", right + (i - 1) * 50, -144)
        window.kinds[source[1]] = button
    end
    local box = CreateFrame("EditBox", nil, window)
    box:SetSize(HALF - 2, 22)
    box:SetPoint("TOPLEFT", right, -172)
    box:SetFontObject("GameFontHighlight")
    box:SetTextInsets(6, 6, 0, 0)
    box:SetAutoFocus(false)
    box:SetMaxLetters(40)
    Fill(box, C.input)
    Outline(box, C.edge)
    local hint = Text(box, "Search", "GameFontHighlight", C.dim)
    hint:SetPoint("LEFT", 7, 0)
    box:SetScript("OnTextChanged", function(self)
        search = strtrim(self:GetText() or "")
        hint:SetShown((self:GetText() or "") == "")
        adding.offset = 0
        RefreshWindow()
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    adding = List(right, RIGHT_TOP, RIGHT_ROWS, function(row)
        row.name:SetWidth(150)
        row.add = Flat(row, "Add", 46, function()
            if row.entry then PutIn(openTab, { row.entry }) end
        end)
        row.add:SetPoint("RIGHT", -4, 0)
        row.kind:SetPoint("RIGHT", row.add, "LEFT", -8, 0)
        row.kind:SetWidth(84)
    end, function(row, thing)
        row.entry = thing.entry
        local there = false
        for _, entry in ipairs((Drawer(openTab) or { items = {} }).items) do
            there = there or SameThing(entry, thing.entry)
        end
        row.add.label:SetText(there and "In it" or "Add")
        row.add:SetUsable(not there and not Locked())
    end)
    adding.down:SetPoint("TOPRIGHT", window, "TOPLEFT", right + HALF, -118)
    window.none = Text(window, "", "GameFontHighlight", C.dim)
    window.none:SetPoint("TOP", window, "TOPLEFT", right + HALF / 2, -RIGHT_TOP - 80)

    -- or by the mouse
    dropOn = CreateFrame("Button", nil, window)
    dropOn:SetSize(WIDTH - 2 * PAD, 34)
    dropOn:SetPoint("TOPLEFT", PAD, -424)
    Fill(dropOn, C.input)
    dropOn.outline = Outline(dropOn, C.edge)
    dropOn.label = Text(dropOn, "Or drop it here: a spell, an item, a macro, a mount, a toy, a pet", "GameFontHighlightSmall", C.dim)
    dropOn.label:SetPoint("CENTER")
    local function Drop() PutCursorIn(openTab) end
    dropOn:SetScript("OnReceiveDrag", Drop)
    dropOn:SetScript("OnClick", Drop)
    note = Text(window, "", "GameFontHighlightSmall", C.accent)
    note:SetPoint("TOPLEFT", PAD, -468)
    note:SetWidth(WIDTH - 2 * PAD)
    note:SetJustifyH("LEFT")

    window:SetScript("OnShow", function() RefreshWindow() end)
    window:Hide()
end

RefreshWindow = function()
    if not window or not window:IsShown() then return end
    local drawer = Drawer(openTab)
    local x, used = PAD, 0
    for n = 1, DRAWERS do
        local there = Drawer(n) ~= nil or n == openTab
        tabs[n]:SetShown(there)
        if there then
            used = used + 1
            tabs[n].lit = n == openTab
            Paint(tabs[n])
            tabs[n]:ClearAllPoints()
            tabs[n]:SetPoint("TOPLEFT", x, -50)
            x = x + 74
        end
    end
    addTab:ClearAllPoints()
    addTab:SetPoint("TOPLEFT", x, -50)
    addTab:SetShown(used < DRAWERS)
    CopyArt(picture, PictureOf(openTab))
    closeSwitch:Set(not (drawer and drawer.stay))
    if not removeButton.sure then removeButton.label:SetText("Empty it") end
    removeButton:SetUsable(drawer ~= nil and #drawer.items > 0)

    inside.things = {}
    for i, entry in ipairs(drawer and drawer.items or {}) do inside.things[i] = { entry = entry, look = Look(entry) } end
    inside:Draw()
    window.empty:SetShown(#inside.things == 0)

    for name, button in pairs(window.kinds) do
        button.lit = name == category
        Paint(button)
    end
    adding.things = Choices()
    adding:Draw()
    window.none:SetText(search ~= "" and "Nothing found." or "You have none of these.")
    window.none:SetShown(#adding.things == 0)
end

-- Opens the window on drawer n (nil: the one shown last).
function ns.OpenBars(n)
    if not window then CreateWindow() end
    if n then openTab = n end
    window:Show()
    RefreshWindow()
end

-- The "Bar" cell. The first time, with no drawer on any bar yet, the new drawer is also on the mouse.
function ns.ToggleBars()
    if window and window:IsShown() then window:Hide() return end
    ns.OpenBars()
    if Locked() then return end
    for n = 1, DRAWERS do if IsOnBar(n) then return end end
    if not GetCursorInfo() and OnMouse(openTab) then
        Tell("Your drawer is on the mouse: click an empty action bar slot. Then add things to it here.")
    end
end

-- What the macro code in Manage.lua says goes into this window while it is open.
ns.TellBars = Tell
