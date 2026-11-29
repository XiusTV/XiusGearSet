--[[
    Xius Gear Set — Engine
    C_EquipmentSet wrappers, combat queue, bag/slot equip, item tooltips.
]]

local addonName, ns = ...

local pairs = pairs
local ipairs = ipairs
local type = type
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local next = next
local wipe = wipe or function(t)
    for k in pairs(t) do
        t[k] = nil
    end
    return t
end
local sort = table.sort
local insert = table.insert
local concat = table.concat
local format = string.format
local match = string.match
local CreateFrame = CreateFrame
local GetTime = GetTime

local State = ns.State
local Const = ns.Const
local Fn = ns.Fn
local Engine = ns.Engine

local ES = C_EquipmentSet
local Container = C_Container
local ItemAPI = C_Item

Engine.combatQueue = Engine.combatQueue or {}
Engine.pendingSet = nil
Engine.tooltipHooked = false

---------------------------------------------------------------------------
-- Equipment set access
---------------------------------------------------------------------------

function Engine.GetSetID(name)
    if not ES or not name or name == "" then
        return nil
    end
    local ok, id = pcall(ES.GetEquipmentSetID, name)
    if ok then
        return id
    end
    return nil
end

function Engine.GetSetInfo(nameOrID)
    if not ES then
        return nil
    end
    local id = nameOrID
    if type(nameOrID) == "string" then
        id = Engine.GetSetID(nameOrID)
    end
    if not id then
        return nil
    end
    local ok, name, icon, setID, equipped, numItems, numEquipped, numInv, numLost, numIgnored =
        pcall(ES.GetEquipmentSetInfo, id)
    if not ok or not name then
        return nil
    end
    local meta = Fn.GetMeta(name)
    return {
        name = name,
        icon = (meta and meta.icon) or icon or Const.QUESTION,
        id = setID or id,
        equipped = equipped and true or false,
        numItems = numItems or 0,
        numEquipped = numEquipped or 0,
        numInInventory = numInv or 0,
        numLost = numLost or 0,
        numIgnored = numIgnored or 0,
    }
end

function Engine.ListSets()
    local list = {}
    if not ES then
        return list
    end
    local ok, ids = pcall(ES.GetEquipmentSetIDs)
    if not ok or type(ids) ~= "table" then
        return list
    end
    for i = 1, #ids do
        local info = Engine.GetSetInfo(ids[i])
        if info then
            list[#list + 1] = info
        end
    end
    sort(list, function(a, b)
        return (a.name or "") < (b.name or "")
    end)
    return list
end

function Engine.GetSetItemIDs(name)
    local out = {}
    local id = Engine.GetSetID(name)
    if not id or not ES then
        return out
    end
    local okI, ids = pcall(ES.GetItemIDs, id)
    local okG, ignored = pcall(ES.GetIgnoredSlots, id)
    if not okI or type(ids) ~= "table" then
        return out
    end
    local meta = Fn.GetMeta(name)
    for slot = 0, 19 do
        local forceIgnore = meta and meta.ignored and meta.ignored[slot]
        local blizzardIgnore = okG and type(ignored) == "table" and ignored[slot]
        if not forceIgnore and not blizzardIgnore then
            local item = ids[slot]
            if item and item > 0 then
                out[slot] = item
            elseif item == 0 or item == -1 then
                out[slot] = 0
            end
        end
    end
    return out
end

function Engine.ApplyIgnoreMask(name)
    if not ES then
        return
    end
    local meta = Fn.GetMeta(name)
    if not meta then
        return
    end
    for slot = 0, 19 do
        local ignore = meta.ignored and meta.ignored[slot]
        if ES.IgnoreSlotForSave then
            pcall(ES.IgnoreSlotForSave, slot, ignore and true or false)
        elseif EquipmentManagerIgnoreSlotForSave then
            if ignore then
                pcall(EquipmentManagerIgnoreSlotForSave, slot)
            elseif EquipmentManagerUnignoreSlotForSave then
                pcall(EquipmentManagerUnignoreSlotForSave, slot)
            end
        end
    end
end

function Engine.ClearIgnoreMask()
    if not ES then
        return
    end
    for slot = 0, 19 do
        if ES.IgnoreSlotForSave then
            pcall(ES.IgnoreSlotForSave, slot, false)
        elseif EquipmentManagerUnignoreSlotForSave then
            pcall(EquipmentManagerUnignoreSlotForSave, slot)
        end
    end
end

function Engine.CreateSet(name, icon)
    if not ES or not name or name == "" then
        return false, "Invalid name"
    end
    if Engine.GetSetID(name) then
        return false, "Set already exists"
    end
    Engine.ApplyIgnoreMask(name)
    local tex = icon or Const.SET_ICONS[1]
    local ok, err = pcall(ES.CreateEquipmentSet, name, tex)
    Engine.ClearIgnoreMask()
    if not ok then
        return false, tostring(err)
    end
    local meta = Fn.GetMeta(name)
    meta.icon = tex
    Fn.ApplyLive()
    return true
end

function Engine.SaveSet(name, icon)
    if not ES or not name then
        return false, "Invalid name"
    end
    local id = Engine.GetSetID(name)
    if not id then
        return Engine.CreateSet(name, icon)
    end
    Engine.ApplyIgnoreMask(name)
    local ok, err = pcall(ES.SaveEquipmentSet, id, icon)
    Engine.ClearIgnoreMask()
    if not ok then
        return false, tostring(err)
    end
    if icon then
        local meta = Fn.GetMeta(name)
        meta.icon = icon
    end
    Fn.ApplyLive()
    return true
end

function Engine.DeleteSet(name)
    if not ES or not name then
        return false
    end
    local id = Engine.GetSetID(name)
    if not id then
        return false
    end
    local ok = pcall(ES.DeleteEquipmentSet, id)
    local db = State.db
    if db and db.setMeta then
        db.setMeta[name] = nil
    end
    if db and db.quickBarSets then
        for i = #db.quickBarSets, 1, -1 do
            if db.quickBarSets[i] == name then
                table.remove(db.quickBarSets, i)
            end
        end
    end
    if db and db.eventRules then
        for trigger, setName in pairs(db.eventRules) do
            if setName == name then
                db.eventRules[trigger] = nil
            end
        end
    end
    Fn.ApplyLive()
    return ok and true or false
end

---------------------------------------------------------------------------
-- Bag / inventory helpers
---------------------------------------------------------------------------

local function BagSlotCount()
    local last = tonumber(NUM_TOTAL_EQUIPPED_BAG_SLOTS) or tonumber(NUM_BAG_SLOTS) or 4
    return last
end

function Engine.FindItem(itemID, preferBag, preferSlot)
    itemID = tonumber(itemID)
    if not itemID or itemID <= 0 then
        return nil
    end
    if preferBag and preferSlot and Container then
        local ok, id = pcall(Container.GetContainerItemID, preferBag, preferSlot)
        if ok and id == itemID then
            return preferBag, preferSlot
        end
    end
    for slot = 0, 19 do
        local worn = GetInventoryItemID and GetInventoryItemID("player", slot)
        if worn == itemID then
            return -1, slot
        end
    end
    if not Container then
        return nil
    end
    for bag = 0, BagSlotCount() do
        local okN, n = pcall(Container.GetContainerNumSlots, bag)
        n = okN and tonumber(n) or 0
        for slot = 1, n do
            local ok, id = pcall(Container.GetContainerItemID, bag, slot)
            if ok and id == itemID then
                return bag, slot
            end
        end
    end
    return nil
end

function Engine.FindEmptyBagSlot()
    if not Container then
        return nil
    end
    for bag = 0, BagSlotCount() do
        local okN, n = pcall(Container.GetContainerNumSlots, bag)
        n = okN and tonumber(n) or 0
        for slot = 1, n do
            local ok, id = pcall(Container.GetContainerItemID, bag, slot)
            if ok and not id then
                return bag, slot
            end
        end
    end
    return nil
end

function Engine.GetSlotItems(invSlot)
    local results = {}
    local info = Const.SLOT_BY_ID[invSlot]
    if not info or not Container then
        return results
    end
    local wanted = {}
    for invType, slots in pairs(Const.INV_TO_SLOTS) do
        for i = 1, #slots do
            if slots[i] == invSlot then
                wanted[invType] = true
            end
        end
    end
    -- Chest also accepts robes.
    if invSlot == 5 then
        wanted.INVTYPE_ROBE = true
    end
    local seen = {}
    local wornID = GetInventoryItemID and GetInventoryItemID("player", invSlot)
    if wornID then
        seen[wornID] = true
    end
    for bag = 0, BagSlotCount() do
        local okN, n = pcall(Container.GetContainerNumSlots, bag)
        n = okN and tonumber(n) or 0
        for slot = 1, n do
            local ok, id = pcall(Container.GetContainerItemID, bag, slot)
            if ok and id and not seen[id] then
                local equipLoc, icon, quality
                if ItemAPI and ItemAPI.GetItemInfoInstant then
                    local _, _, _, loc, tex = ItemAPI.GetItemInfoInstant(id)
                    equipLoc, icon = loc, tex
                end
                if equipLoc and wanted[equipLoc] then
                    seen[id] = true
                    local name
                    if ItemAPI and ItemAPI.GetItemNameByID then
                        name = ItemAPI.GetItemNameByID(id)
                    end
                    if ItemAPI and ItemAPI.GetItemQualityByID then
                        quality = ItemAPI.GetItemQualityByID(id)
                    end
                    local link
                    if Container.GetContainerItemLink then
                        local okL, l = pcall(Container.GetContainerItemLink, bag, slot)
                        if okL then
                            link = l
                        end
                    end
                    results[#results + 1] = {
                        id = id,
                        bag = bag,
                        slot = slot,
                        name = name or ("Item " .. id),
                        icon = icon or Const.QUESTION,
                        quality = quality or 1,
                        link = link,
                        equipLoc = equipLoc,
                    }
                end
            end
        end
    end
    sort(results, function(a, b)
        return (a.name or "") < (b.name or "")
    end)
    return results
end

local function ClearCursorSafe()
    if CursorHasItem and CursorHasItem() and ClearCursor then
        pcall(ClearCursor)
    end
end

function Engine.EquipItemByID(itemID, invSlot, fromBag, fromSlot)
    itemID = tonumber(itemID) or 0
    invSlot = tonumber(invSlot)
    if not invSlot then
        return false
    end

    if Fn.InCombat() and not Const.COMBAT_SLOTS[invSlot] then
        Engine.combatQueue[invSlot] = itemID
        Engine.StartCombatWatcher()
        return false
    end

    if SpellIsTargeting and SpellIsTargeting() then
        Engine.combatQueue[invSlot] = itemID
        Engine.StartCombatWatcher()
        return false
    end
    if GetCursorInfo and GetCursorInfo() then
        return false
    end

    if itemID == 0 then
        local bag, slot = Engine.FindEmptyBagSlot()
        if bag and not (IsInventoryItemLocked and IsInventoryItemLocked(invSlot)) then
            pcall(PickupInventoryItem, invSlot)
            if Container and Container.PickupContainerItem then
                pcall(Container.PickupContainerItem, bag, slot)
            end
            ClearCursorSafe()
            return true
        end
        Fn.Print("Not enough bag space to unequip.")
        return false
    end

    local bag, slot = fromBag, fromSlot
    if not (bag and slot) then
        bag, slot = Engine.FindItem(itemID)
    end
    if not bag then
        return false
    end
    if bag == -1 then
        -- Already worn in some slot; pick it up from inventory.
        if slot == invSlot then
            return true
        end
        if Fn.InCombat() and not Const.COMBAT_SLOTS[slot] then
            Engine.combatQueue[invSlot] = itemID
            Engine.StartCombatWatcher()
            return false
        end
        pcall(PickupInventoryItem, slot)
        pcall(PickupInventoryItem, invSlot)
        ClearCursorSafe()
        return true
    end

    if IsInventoryItemLocked and IsInventoryItemLocked(invSlot) then
        Engine.combatQueue[invSlot] = itemID
        Engine.StartCombatWatcher()
        return false
    end

    -- Two-hander: clear off-hand first when needed.
    local equipLoc
    if ItemAPI and ItemAPI.GetItemInfoInstant then
        local _, _, _, loc = ItemAPI.GetItemInfoInstant(itemID)
        equipLoc = loc
    end
    if equipLoc == "INVTYPE_2HWEAPON" and GetInventoryItemID and GetInventoryItemID("player", 17) then
        local emptyBag, emptySlot = Engine.FindEmptyBagSlot()
        if emptyBag then
            pcall(PickupInventoryItem, 17)
            pcall(Container.PickupContainerItem, emptyBag, emptySlot)
        end
    end

    if Container and Container.PickupContainerItem then
        pcall(Container.PickupContainerItem, bag, slot)
        pcall(PickupInventoryItem, invSlot)
        ClearCursorSafe()
        return true
    end
    return false
end

---------------------------------------------------------------------------
-- Set equip + combat queue
---------------------------------------------------------------------------

function Engine.StartCombatWatcher()
    if Engine._watcher then
        return
    end
    local f = CreateFrame("Frame")
    Engine._watcher = f
    f:RegisterEvent("PLAYER_REGEN_ENABLED")
    f:RegisterEvent("PLAYER_UNGHOST")
    f:RegisterEvent("PLAYER_ALIVE")
    f:SetScript("OnEvent", function()
        Engine.FlushCombatQueue()
    end)
end

function Engine.FlushCombatQueue()
    if Fn.InCombat() then
        return
    end
    if Engine.pendingSet then
        local name = Engine.pendingSet
        Engine.pendingSet = nil
        wipe(Engine.combatQueue)
        local id = Engine.GetSetID(name)
        if id and ES then
            local ok, err = pcall(ES.UseEquipmentSet, id)
            if ok then
                State.currentSet = name
                Fn.ApplyLive()
                Fn.Print("Equipped set: " .. name)
                return
            else
                Fn.Print("Could not equip set: " .. tostring(err))
            end
        end
    end
    local slot, item = next(Engine.combatQueue)
    while slot do
        Engine.combatQueue[slot] = nil
        Engine.EquipItemByID(item, slot)
        slot, item = next(Engine.combatQueue)
        if Fn.InCombat() then
            break
        end
    end
    Fn.ApplyLive()
end

function Engine.EquipSet(name)
    if not name or name == "" then
        return false
    end
    local id = Engine.GetSetID(name)
    if not id then
        Fn.Print("Unknown set: " .. tostring(name))
        return false
    end

    if Fn.InCombat() then
        -- Swap combat-legal weapon slots now; queue the rest.
        local items = Engine.GetSetItemIDs(name)
        local queued = false
        for slot, itemID in pairs(items) do
            local worn = GetInventoryItemID and (GetInventoryItemID("player", slot) or 0) or 0
            if worn ~= itemID then
                if Const.COMBAT_SLOTS[slot] then
                    Engine.EquipItemByID(itemID, slot)
                else
                    Engine.combatQueue[slot] = itemID
                    queued = true
                end
            end
        end
        Engine.pendingSet = name
        Engine.StartCombatWatcher()
        State.currentSet = name
        Fn.ApplyLive()
        if queued then
            Fn.Print("Weapons swapped; armor queued until combat ends (" .. name .. ").")
        else
            Fn.Print("Set queued / weapons updated: " .. name)
        end
        return true
    end

    wipe(Engine.combatQueue)
    Engine.pendingSet = nil
    local ok, err = pcall(ES.UseEquipmentSet, id)
    if not ok then
        Fn.Print("Set could not be equipped: " .. tostring(err))
        return false
    end
    State.currentSet = name
    Fn.ApplyLive()
    return true
end

function Engine.SetsContainingItem(itemID)
    itemID = tonumber(itemID)
    local names = {}
    if not itemID or itemID <= 0 then
        return names
    end
    local sets = Engine.ListSets()
    for i = 1, #sets do
        local items = Engine.GetSetItemIDs(sets[i].name)
        for _, id in pairs(items) do
            if id == itemID then
                names[#names + 1] = sets[i].name
                break
            end
        end
    end
    return names
end

---------------------------------------------------------------------------
-- Cooldown / durability helpers
---------------------------------------------------------------------------

function Engine.GetInventoryCooldown(invSlot)
    if not GetInventoryItemCooldown then
        return 0, 0, 0
    end
    local ok, start, duration, enable = pcall(GetInventoryItemCooldown, "player", invSlot)
    if ok then
        return start or 0, duration or 0, enable or 0
    end
    return 0, 0, 0
end

function Engine.GetItemCooldownByID(itemID)
    if ItemAPI and ItemAPI.GetItemCooldown then
        local ok, start, duration, enable = pcall(ItemAPI.GetItemCooldown, itemID)
        if ok then
            return start or 0, duration or 0, enable or 0
        end
    end
    if GetItemCooldown then
        local ok, start, duration, enable = pcall(GetItemCooldown, itemID)
        if ok then
            return start or 0, duration or 0, enable or 0
        end
    end
    return 0, 0, 0
end

function Engine.IsTrinketReady(itemID)
    local start, duration = Engine.GetItemCooldownByID(itemID)
    if not start or not duration or duration <= 0 then
        return true
    end
    return (GetTime() - start) >= duration
end

---------------------------------------------------------------------------
-- Tooltip integration (Retail TooltipDataProcessor)
---------------------------------------------------------------------------

local function AppendSetLine(tooltip, itemID)
    local db = State.db
    if not db or db.showItemTooltips == false then
        return
    end
    local names = Engine.SetsContainingItem(itemID)
    if #names == 0 then
        return
    end
    tooltip:AddLine(" ")
    tooltip:AddLine("|cffffd100Gear Sets:|r |cffaaaaaa" .. concat(names, ", ") .. "|r")
end

local function HookTooltips()
    if Engine.tooltipHooked then
        return
    end
    Engine.tooltipHooked = true

    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
            if not tooltip or not data then
                return
            end
            local itemID = data.id
            if not itemID and data.guid and ItemAPI and ItemAPI.GetItemIDByGUID then
                itemID = ItemAPI.GetItemIDByGUID(data.guid)
            end
            if itemID then
                AppendSetLine(tooltip, itemID)
            end
        end)
        return
    end

    -- Fallback: classic GameTooltip hook.
    if GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipSetItem", function(self)
            local _, link = self:GetItem()
            if type(link) == "string" then
                local id = tonumber(match(link, "item:(%d+)"))
                if id then
                    AppendSetLine(self, id)
                end
            end
        end)
    end
end

function Engine.OnLoaded()
    HookTooltips()
    Engine.StartCombatWatcher()
end

function Engine.OnLogin()
    HookTooltips()
    local sets = Engine.ListSets()
    for i = 1, #sets do
        if sets[i].equipped then
            State.currentSet = sets[i].name
            break
        end
    end
end
