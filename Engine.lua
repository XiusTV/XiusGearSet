--[[
    Xius Gear Set — Engine
    C_EquipmentSet wrappers, combat queue, bag/slot equip, item tooltips.
]]

local addonName, ns = ...

local pairs = pairs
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
local match = string.match
local find = string.find
local gsub = string.gsub
local lower = string.lower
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
Engine._tooltipBusy = false
Engine._itemSetIndex = Engine._itemSetIndex or {} -- [itemID] = "Tank, PvP"
Engine._scratchWanted = Engine._scratchWanted or {}
Engine._scratchSeen = Engine._scratchSeen or {}
Engine._scratchResults = Engine._scratchResults or {}
Engine._nameBuf = Engine._nameBuf or {}
Engine.EQUIP_WINDOW = 1.75 -- seconds: gear-update cascade after addon EquipSet
Engine.equipInProgress = false
Engine.isAutoEquipping = false
Engine.equipUntil = 0

---------------------------------------------------------------------------
-- Addon equip pass vs manual player swaps
---------------------------------------------------------------------------

function Engine.BeginEquipPass()
    Engine.equipInProgress = true
    Engine.isAutoEquipping = true
    Engine.equipUntil = (GetTime and GetTime() or 0) + (Engine.EQUIP_WINDOW or 1.75)
    -- Addon-driven equip is not a manual edit; dirty * clears when SetActiveSetName runs.
    State.manualOverride = false
end

function Engine.EndEquipPass()
    Engine.equipInProgress = false
    -- Keep isAutoEquipping true until equipUntil so XIUS_GEAR_UPDATED echoes
    -- from UseEquipmentSet are not treated as manual overrides.
    Engine.equipUntil = (GetTime and GetTime() or 0) + (Engine.EQUIP_WINDOW or 1.75)
end

function Engine.IsAddonEquipping()
    if Engine.equipInProgress or Engine.isAutoEquipping then
        if Engine.equipUntil and GetTime and GetTime() > Engine.equipUntil then
            Engine.equipInProgress = false
            Engine.isAutoEquipping = false
            return false
        end
        return true
    end
    if Engine.equipUntil and GetTime and GetTime() <= Engine.equipUntil then
        return true
    end
    return false
end

function Engine.ClearManualOverride()
    State.manualOverride = false
    State.isDirty = false
end

-- Last set chosen in the dropdown / EquipSet. Survives manual item swaps.
function Engine.GetActiveSetName()
    local name = State.activeSetName or State.currentSet
    if type(name) == "string" and name ~= "" then
        return name
    end
    return nil
end

-- opts.dirty = mark modified (*); opts.keepDirty / opts.keepOverride preserve flags.
function Engine.SetActiveSetName(name, opts)
    opts = type(opts) == "table" and opts or nil
    if type(name) == "string" and name ~= "" then
        State.activeSetName = name
        State.currentSet = name
    else
        State.activeSetName = nil
        State.currentSet = nil
    end
    if opts and opts.dirty then
        State.isDirty = true
        State.manualOverride = true
    elseif not (opts and opts.keepDirty) then
        State.isDirty = false
        if not (opts and opts.keepOverride) then
            State.manualOverride = false
        end
    end
end

function Engine.IsSetDirty()
    return State.isDirty and true or false
end

---------------------------------------------------------------------------
-- Pre-mount snapshot (partial Mount sets restore exact prior gear)
---------------------------------------------------------------------------

Engine.preMountItems = Engine.preMountItems or {}
Engine.preMountSetName = Engine.preMountSetName
Engine.pendingEquip = Engine.pendingEquip

function Engine.HasPreMountSnapshot()
    if type(Engine.preMountSetName) == "string" and Engine.preMountSetName ~= "" then
        return true
    end
    return Engine.preMountItems and next(Engine.preMountItems) ~= nil
end

-- Snapshot active set name + only slots the Mounted Set will touch.
-- Returns false if a snapshot already exists (duplicate mount aura while mounted).
function Engine.CapturePreMountSnapshot(mountSetName)
    if Engine.HasPreMountSnapshot() then
        return false
    end
    Engine.preMountSetName = Engine.GetActiveSetName()
    local items = Engine.preMountItems
    wipe(items)
    local ignored = {}
    if mountSetName and Engine.GetIgnoredSlots then
        ignored = Engine.GetIgnoredSlots(mountSetName) or {}
    end
    for slot = 1, 19 do
        if not ignored[slot] then
            local saved
            if GetInventoryItemLink then
                local okL, link = pcall(GetInventoryItemLink, "player", slot)
                if okL and type(link) == "string" and not Fn.IsSecret(link) then
                    saved = link
                end
            end
            if not saved and GetInventoryItemID then
                local okI, id = pcall(GetInventoryItemID, "player", slot)
                if okI and id and not Fn.IsSecret(id) then
                    saved = id
                end
            end
            items[slot] = saved or 0
        end
    end
    return true
end

function Engine.ClearPreMountSnapshot()
    Engine.preMountSetName = nil
    if Engine.preMountItems then
        wipe(Engine.preMountItems)
    end
end

local function RestoreOneSlot(slot, value)
    slot = tonumber(slot)
    if not slot then
        return
    end
    if value == nil or value == false or Fn.IsSecret(value) then
        return
    end
    if value == 0 then
        Engine.EquipItemByID(0, slot, nil, nil, { fromAddon = true })
        return
    end
    if type(value) == "string" then
        local id = tonumber(match(value, "item:(%d+)"))
        if id and Engine.FindItem(id) == nil then
            return
        end
        if ItemAPI and ItemAPI.EquipItemByName then
            pcall(ItemAPI.EquipItemByName, value, slot)
            return
        end
        if id then
            Engine.EquipItemByID(id, slot, nil, nil, { fromAddon = true })
        end
        return
    end
    if type(value) == "number" and value > 0 then
        Engine.EquipItemByID(value, slot, nil, nil, { fromAddon = true })
    end
end

-- Re-equip prior set (if any) and patch slots the prior set ignores from the snapshot.
function Engine.RestorePreMountSnapshot()
    if not Engine.HasPreMountSnapshot() then
        return false
    end
    if Fn.InCombat() then
        Engine.QueuePendingEquip(Engine.RestorePreMountSnapshot)
        return false
    end
    local savedName = Engine.preMountSetName
    local copy = {}
    for slot, value in pairs(Engine.preMountItems) do
        copy[slot] = value
    end
    Engine.ClearPreMountSnapshot()

    if savedName and Engine.GetSetID(savedName) then
        Engine.EquipSet(savedName)
        -- Slots the prior set ignores must come back from the pre-mount snapshot.
        Engine.BeginEquipPass()
        for slot, value in pairs(copy) do
            if Engine.IsSlotIgnored(savedName, slot) then
                RestoreOneSlot(slot, value)
            end
        end
        Engine.EndEquipPass()
        Engine.SetActiveSetName(savedName)
    else
        Engine.BeginEquipPass()
        for slot, value in pairs(copy) do
            RestoreOneSlot(slot, value)
        end
        Engine.EndEquipPass()
    end
    Fn.ApplyLive()
    return true
end

-- Queue a one-shot equip/restore for the next combat leave.
function Engine.QueuePendingEquip(fn)
    if type(fn) ~= "function" then
        return false
    end
    Engine.pendingEquip = fn
    if Fn.DeferCombat then
        Fn.DeferCombat("XiusGearSet.PendingEquip", function()
            local run = Engine.pendingEquip
            Engine.pendingEquip = nil
            if run then
                pcall(run)
            end
        end)
    end
    Engine.StartCombatWatcher()
    return true
end

-- Manual bag/slot swap: keep activeSetName, mark dirty, block automation.
function Engine.MarkDirty()
    if Engine.IsAddonEquipping() then
        return false
    end
    local active = Engine.GetActiveSetName()
    if active then
        State.activeSetName = active
        State.currentSet = active
    end
    State.isDirty = true
    State.manualOverride = true
    return true
end

function Engine.MarkManualOverride()
    if not Engine.MarkDirty() then
        return false
    end
    if ns.Events and ns.Events.OnManualGearChange then
        ns.Events.OnManualGearChange()
    end
    return true
end

function Engine.HasManualOverride()
    return State.manualOverride and true or false
end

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

-- Keep db.setOrder in sync with live Blizzard equipment sets.
function Engine.SyncSetOrder(names)
    local db = State.db
    if not db then
        return
    end
    if type(db.setOrder) ~= "table" then
        db.setOrder = {}
    end
    local order = db.setOrder
    local present = {}
    if type(names) == "table" then
        for i = 1, #names do
            local n = names[i]
            if type(n) == "string" and n ~= "" then
                present[n] = true
            end
        end
    end
    for i = #order, 1, -1 do
        if not present[order[i]] then
            table.remove(order, i)
        end
    end
    local inOrder = {}
    for i = 1, #order do
        inOrder[order[i]] = true
    end
    if type(names) == "table" then
        for i = 1, #names do
            local n = names[i]
            if type(n) == "string" and n ~= "" and not inOrder[n] then
                order[#order + 1] = n
                inOrder[n] = true
            end
        end
    end
end

-- Move a set one step in the custom order. delta = -1 (up) or 1 (down).
function Engine.MoveSet(name, delta)
    if type(name) ~= "string" or name == "" then
        return false
    end
    delta = tonumber(delta) or 0
    if delta ~= 1 and delta ~= -1 then
        return false
    end
    local db = State.db
    if not db then
        return false
    end
    -- Ensure order includes every current set before swapping.
    Engine.ListSets()
    local order = db.setOrder
    if type(order) ~= "table" then
        return false
    end
    local idx
    for i = 1, #order do
        if order[i] == name then
            idx = i
            break
        end
    end
    if not idx then
        return false
    end
    local newIdx = idx + delta
    if newIdx < 1 or newIdx > #order then
        return false
    end
    order[idx], order[newIdx] = order[newIdx], order[idx]
    Fn.ApplyLive()
    return true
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
    local names = {}
    for i = 1, #list do
        names[i] = list[i].name
    end
    Engine.SyncSetOrder(names)
    local orderIndex = {}
    local order = State.db and State.db.setOrder
    if type(order) == "table" then
        for i = 1, #order do
            orderIndex[order[i]] = i
        end
    end
    sort(list, function(a, b)
        local ia = orderIndex[a.name] or 9999
        local ib = orderIndex[b.name] or 9999
        if ia ~= ib then
            return ia < ib
        end
        return (a.name or "") < (b.name or "")
    end)
    return list
end

-- Canonical per-set ignore map (slotID → true). Migrates legacy meta.ignored.
function Engine.GetIgnoredSlots(name)
    local meta = Fn.GetMeta(name)
    if not meta then
        return {}
    end
    if type(meta.ignoredSlots) ~= "table" then
        meta.ignoredSlots = type(meta.ignored) == "table" and meta.ignored or {}
    end
    -- Keep legacy mirror for older readers.
    meta.ignored = meta.ignoredSlots
    return meta.ignoredSlots
end

function Engine.SetIgnoredSlots(name, ignoredSlots)
    local meta = Fn.GetMeta(name)
    if not meta then
        return false
    end
    local out = {}
    if type(ignoredSlots) == "table" then
        for slot, v in pairs(ignoredSlots) do
            local id = tonumber(slot)
            if id and v then
                out[id] = true
            end
        end
    end
    meta.ignoredSlots = out
    meta.ignored = out
    return true
end

function Engine.IsSlotIgnored(name, slot)
    local ignored = Engine.GetIgnoredSlots(name)
    return ignored and ignored[slot] and true or false
end

-- Returns (items, ignoredAll):
--   items[slot]  = itemID (> 0) or 0 (empty) for every non-ignored slot Blizzard reports
--   ignoredAll   = { [slot] = true } merge of the addon ignore map + Blizzard ignore flags
function Engine.GetSetItemIDs(name)
    local out = {}
    local ignoredAll = {}
    local id = Engine.GetSetID(name)
    if not id or not ES then
        return out, ignoredAll
    end
    local okI, ids = pcall(ES.GetItemIDs, id)
    local okG, blizzardIgnored = pcall(ES.GetIgnoredSlots, id)
    if not okI or type(ids) ~= "table" then
        return out, ignoredAll
    end
    local ignored = Engine.GetIgnoredSlots(name)
    for slot = 1, 19 do
        local forceIgnore = ignored and ignored[slot]
        local blizzardIgnore = okG and type(blizzardIgnored) == "table" and blizzardIgnored[slot]
        if forceIgnore or blizzardIgnore then
            ignoredAll[slot] = true
        else
            local item = ids[slot]
            if item ~= nil and not Fn.IsSecret(item) then
                if type(item) == "number" and item > 1 then
                    out[slot] = item
                elseif item == 1 then
                    -- Blizzard's "ignored slot" marker (no real item has ID 1).
                    ignoredAll[slot] = true
                elseif item == -1 then
                    -- Blizzard's "missing/deleted item" marker: never collapse to 0 (empty).
                    out[slot] = -1
                elseif item == 0 then
                    out[slot] = 0
                end
            end
        end
    end
    return out, ignoredAll
end

-- IgnoreSlotForSave(slot) ALWAYS ignores that slot (no boolean arg).
-- Clear first, then ignore only unchecked slots — never ignore everything.
function Engine.ClearIgnoreMask()
    if not ES then
        return
    end
    if ES.ClearIgnoredSlotsForSave then
        pcall(ES.ClearIgnoredSlotsForSave)
        return
    end
    for slot = 0, 19 do
        if ES.UnignoreSlotForSave then
            pcall(ES.UnignoreSlotForSave, slot)
        elseif EquipmentManagerUnignoreSlotForSave then
            pcall(EquipmentManagerUnignoreSlotForSave, slot)
        end
    end
end

function Engine.ApplyIgnoreMask(name, ignoredSlots)
    if not ES then
        return
    end
    Engine.ClearIgnoreMask()
    local ignored = ignoredSlots
    if type(ignored) ~= "table" then
        ignored = Engine.GetIgnoredSlots(name)
    end
    if type(ignored) ~= "table" then
        return
    end
    for slot = 0, 19 do
        if ignored[slot] then
            if ES.IgnoreSlotForSave then
                pcall(ES.IgnoreSlotForSave, slot)
            elseif EquipmentManagerIgnoreSlotForSave then
                pcall(EquipmentManagerIgnoreSlotForSave, slot)
            end
        end
    end
end

function Engine.InvalidateItemSetIndex()
    wipe(Engine._itemSetIndex)
    Engine._itemSetIndexReady = false
end

function Engine.RebuildItemSetIndex()
    wipe(Engine._itemSetIndex)
    local sets = Engine.ListSets()
    for i = 1, #sets do
        local setName = sets[i].name
        local items = Engine.GetSetItemIDs(setName)
        for _, itemID in pairs(items) do
            if type(itemID) == "number" and itemID > 0 and not Fn.IsSecret(itemID) then
                local prev = Engine._itemSetIndex[itemID]
                if prev then
                    Engine._itemSetIndex[itemID] = prev .. ", " .. setName
                else
                    Engine._itemSetIndex[itemID] = setName
                end
            end
        end
    end
    Engine._itemSetIndexReady = true
end

-- Snapshot currently equipped items for included (non-ignored) slots only.
--
-- Also writes meta.slots[slot], one record per saved slot:
--   intentionally empty : { isEmpty = true,  slot, slotName, slotLabel }
--   holds an item       : { isEmpty = false, itemID, itemLink, itemName, slot, slotName, slotLabel }
-- Ignored slots get no record. A slot that cannot be read right now keeps its old record.
function Engine.SnapshotEquipped(name)
    local meta = Fn.GetMeta(name)
    if not meta then
        return {}
    end
    local items = {}
    local slots = {}
    local oldSlots = type(meta.slots) == "table" and meta.slots or {}
    local ignored = Engine.GetIgnoredSlots(name)
    for i = 1, #Const.SLOTS do
        local info = Const.SLOTS[i]
        local slot = info.id
        if not ignored[slot] then
            local id
            local readable = true
            if GetInventoryItemID then
                local ok, v = pcall(GetInventoryItemID, "player", slot)
                if ok and not Fn.IsSecret(v) then
                    id = v
                else
                    readable = false
                end
            end
            if not readable then
                if oldSlots[slot] then
                    slots[slot] = oldSlots[slot]
                    items[slot] = oldSlots[slot].itemID or 0
                end
            elseif id and id > 0 then
                items[slot] = id
                local link
                if GetInventoryItemLink then
                    local okL, l = pcall(GetInventoryItemLink, "player", slot)
                    if okL and type(l) == "string" and not Fn.IsSecret(l) then
                        link = l
                    end
                end
                local itemName = link and match(link, "%[(.-)%]") or nil
                if not itemName and ItemAPI and ItemAPI.GetItemNameByID then
                    local okN, n = pcall(ItemAPI.GetItemNameByID, id)
                    if okN and type(n) == "string" and not Fn.IsSecret(n) then
                        itemName = n
                    end
                end
                slots[slot] = {
                    isEmpty = false,
                    itemID = id,
                    itemLink = link,
                    itemName = itemName,
                    slot = slot,
                    slotName = info.name,
                    slotLabel = info.label,
                }
            else
                items[slot] = 0
                slots[slot] = {
                    isEmpty = true,
                    slot = slot,
                    slotName = info.name,
                    slotLabel = info.label,
                }
            end
        end
    end
    meta.items = items
    meta.slots = slots
    Engine.InvalidateItemSetIndex()
    return items
end

---------------------------------------------------------------------------
-- Item lookup + equip planning (intentionally empty vs. missing items)
---------------------------------------------------------------------------

-- Bank / warband bank container IDs for this client (falls back to classic layout).
function Engine.GetBankBagIDs()
    local ids, seen = {}, {}
    local function add(bagID)
        if type(bagID) == "number" and not seen[bagID] then
            seen[bagID] = true
            ids[#ids + 1] = bagID
        end
    end
    local bagEnum = Enum and Enum.BagIndex
    if type(bagEnum) == "table" then
        for key, bagID in pairs(bagEnum) do
            if type(key) == "string" and string.find(string.lower(key), "bank", 1, true) then
                add(bagID)
            end
        end
    end
    if #ids == 0 then
        add(-1)
        add(-3)
        local first = (tonumber(NUM_BAG_SLOTS) or 4) + 1
        for bagID = first, first + (tonumber(NUM_BANKBAGSLOTS) or 7) - 1 do
            add(bagID)
        end
    end
    return ids
end

function Engine.IsItemInBank(itemID)
    itemID = tonumber(itemID)
    if not itemID or itemID <= 0 or Fn.IsSecret(itemID) then
        return false
    end
    if ItemAPI and ItemAPI.GetItemCount then
        local okT, total = pcall(ItemAPI.GetItemCount, itemID, true, false, true, true)
        local okC, carried = pcall(ItemAPI.GetItemCount, itemID, false, false, false, false)
        if okT and okC and type(total) == "number" and type(carried) == "number"
            and not Fn.IsSecret(total) and not Fn.IsSecret(carried) and total > carried then
            return true
        end
    end
    if Container then
        local ids = Engine.GetBankBagIDs()
        for i = 1, #ids do
            local bag = ids[i]
            local okN, n = pcall(Container.GetContainerNumSlots, bag)
            n = okN and not Fn.IsSecret(n) and tonumber(n) or 0
            for slot = 1, n do
                local ok, id = pcall(Container.GetContainerItemID, bag, slot)
                if ok and not Fn.IsSecret(id) and id == itemID then
                    return true
                end
            end
        end
    end
    return false
end

-- Where is this item right now?  "equip" | "bag" | "bank" | nil (nowhere).
function Engine.LocateItem(itemID)
    local bag = Engine.FindItem(itemID)
    if bag ~= nil then
        return (bag == -1) and "equip" or "bag"
    end
    if Engine.IsItemInBank(itemID) then
        return "bank"
    end
    return nil
end

-- Printable item text: real link if known, else [Name], else [Item 12345].
function Engine.DescribeItem(itemID, itemLink, itemName)
    if type(itemLink) == "string" and itemLink ~= "" and not Fn.IsSecret(itemLink) then
        return itemLink
    end
    itemID = tonumber(itemID)
    if itemID and itemID > 0 and ItemAPI then
        if ItemAPI.GetItemInfo then
            local okI, n, l = pcall(ItemAPI.GetItemInfo, itemID)
            if okI and type(l) == "string" and not Fn.IsSecret(l) then
                return l
            end
            if okI and (type(itemName) ~= "string" or itemName == "") and type(n) == "string" and not Fn.IsSecret(n) then
                itemName = n
            end
        end
        if (type(itemName) ~= "string" or itemName == "") and ItemAPI.GetItemNameByID then
            local okN, n = pcall(ItemAPI.GetItemNameByID, itemID)
            if okN and type(n) == "string" and not Fn.IsSecret(n) then
                itemName = n
            end
        end
    end
    if type(itemName) == "string" and itemName ~= "" then
        return "[" .. itemName .. "]"
    end
    return "[Item " .. tostring(itemID or "?") .. "]"
end

local function WornItemID(slot)
    if not GetInventoryItemID then
        return 0
    end
    local ok, w = pcall(GetInventoryItemID, "player", slot)
    if ok and not Fn.IsSecret(w) and w then
        return w
    end
    return 0
end

-- Decide what to do per slot. Each entry: { slot, label, action, itemID, text }
--   action "equip"   : saved item is available - equip it
--   action "empty"   : slot was intentionally saved empty - unequip what is worn
--   action "missing" : saved item exists nowhere (deleted/sold/disenchanted) - leave slot alone
--   action "bank"    : saved item is only in the bank - leave slot alone
function Engine.BuildEquipPlan(name, items, ignoredAll)
    local plan = {}
    if type(items) ~= "table" or type(ignoredAll) ~= "table" then
        items, ignoredAll = Engine.GetSetItemIDs(name)
    end
    local meta = Fn.GetMeta(name)
    local rec = meta and type(meta.slots) == "table" and meta.slots or {}
    local legacyItems = meta and type(meta.items) == "table" and meta.items or {}
    local isUnequipAllSet = meta and meta.unequipAll == true or false
    for slot = 1, 19 do
        if not ignoredAll[slot] then
            local info = Const.SLOT_BY_ID[slot]
            local label = (info and info.label) or ("Slot " .. slot)
            local id = items[slot]
            local r = rec[slot]
            local savedID = (r and not r.isEmpty and type(r.itemID) == "number" and r.itemID > 0 and r.itemID)
                or (type(legacyItems[slot]) == "number" and legacyItems[slot] > 0 and legacyItems[slot])
                or nil
            local entry
            if id == -1 then
                -- Blizzard explicitly flagged this slot's item as deleted/missing: NEVER unequip.
                local missID = savedID or 0
                local text = (missID > 0)
                    and Engine.DescribeItem(missID, r and r.itemLink or nil, r and r.itemName or nil)
                    or "saved item"
                entry = { action = "missing", itemID = missID, text = text }
            elseif type(id) == "number" and id > 0 then
                local where = Engine.LocateItem(id)
                local sameRec = r and not r.isEmpty and r.itemID == id
                local text = Engine.DescribeItem(id, sameRec and r.itemLink or nil, sameRec and r.itemName or nil)
                if where == nil then
                    entry = { action = "missing", itemID = id, text = text }
                elseif where == "bank" then
                    entry = { action = "bank", itemID = id, text = text }
                else
                    entry = { action = "equip", itemID = id, text = text }
                end
            elseif id == 0 or id == nil then
                if (r and r.isEmpty == true) or isUnequipAllSet then
                    -- Slot was explicitly saved empty or belongs to an intentional unequip-all set.
                    entry = { action = "empty", itemID = 0, explicitEmpty = true }
                elseif savedID then
                    -- We have a saved item record for this slot: equip if present, otherwise skip.
                    local where = Engine.LocateItem(savedID)
                    local text = Engine.DescribeItem(savedID, r and r.itemLink or nil, r and r.itemName or nil)
                    if where == nil then
                        entry = { action = "missing", itemID = savedID, text = text }
                    elseif where == "bank" then
                        entry = { action = "bank", itemID = savedID, text = text }
                    else
                        entry = { action = "equip", itemID = savedID, text = text }
                    end
                end
                -- Otherwise (no explicit empty record and no item ID): skip slot completely and
                -- keep the currently equipped item untouched.
            end
            if entry then
                entry.slot = slot
                entry.label = label
                plan[#plan + 1] = entry
            end
        end
    end
    return plan
end

-- Chat callout for every saved piece that could not be equipped.
function Engine.ReportPlanProblems(setName, plan)
    local count = 0
    for i = 1, #plan do
        local e = plan[i]
        if e.action == "missing" or e.action == "bank" then
            count = count + 1
            local keep = (WornItemID(e.slot) ~= 0) and "keeping current item equipped." or "leaving the slot unchanged."
            if e.action == "missing" then
                Fn.Print("Missing " .. e.text .. " on " .. e.label .. " \226\128\148 " .. keep)
            else
                Fn.Print(e.text .. " is only in your bank (" .. e.label .. ") \226\128\148 " .. keep)
            end
        end
    end
    return count
end

function Engine.CreateSet(name, icon, ignoredSlots)
    if not ES or not name or name == "" then
        return false, "Invalid name"
    end
    if Engine.GetSetID(name) then
        return false, "Set already exists"
    end
    if type(ignoredSlots) == "table" then
        Engine.SetIgnoredSlots(name, ignoredSlots)
    elseif not next(Engine.GetIgnoredSlots(name)) then
        -- Default new-set ignores: Shirt + Tabard.
        Engine.SetIgnoredSlots(name, { [4] = true, [19] = true })
    end
    Engine.ApplyIgnoreMask(name)
    local tex = icon or Const.SET_ICONS[1]
    local ok, err = pcall(ES.CreateEquipmentSet, name, tex)
    if not ok then
        Engine.ClearIgnoreMask()
        return false, tostring(err)
    end
    -- CreateEquipmentSet snapshots gear; SaveEquipmentSet reinforces the snapshot
    -- after ignore flags (Forever / Retail both honor this).
    local id = Engine.GetSetID(name)
    if id and ES.SaveEquipmentSet then
        Engine.ApplyIgnoreMask(name)
        pcall(ES.SaveEquipmentSet, id, tex)
    end
    Engine.ClearIgnoreMask()
    local meta = Fn.GetMeta(name)
    meta.icon = tex
    Engine.SnapshotEquipped(name)
    Engine.SetActiveSetName(name)
    Engine.InvalidateItemSetIndex()
    Fn.ApplyLive()
    return true
end

-- icon optional; ignoredSlots optional table (slotID → true = do not save/equip).
function Engine.SaveSet(name, icon, ignoredSlots)
    if not ES or not name then
        return false, "Invalid name"
    end
    if type(ignoredSlots) == "table" then
        Engine.SetIgnoredSlots(name, ignoredSlots)
    end
    local id = Engine.GetSetID(name)
    if not id then
        return Engine.CreateSet(name, icon, ignoredSlots)
    end
    Engine.ApplyIgnoreMask(name)
    local ok, err = pcall(ES.SaveEquipmentSet, id, icon)
    Engine.ClearIgnoreMask()
    if not ok then
        return false, tostring(err)
    end
    local meta = Fn.GetMeta(name)
    if icon then
        meta.icon = icon
    end
    Engine.SnapshotEquipped(name)
    Engine.SetActiveSetName(name)
    Engine.InvalidateItemSetIndex()
    Fn.ApplyLive()
    return true
end

local function MigrateSetNameRefs(oldName, newName)
    local db = State.db
    if not db or oldName == newName then
        return
    end
    if db.setMeta then
        if db.setMeta[oldName] and not db.setMeta[newName] then
            db.setMeta[newName] = db.setMeta[oldName]
        elseif db.setMeta[oldName] and db.setMeta[newName] then
            -- Keep destination meta; copy missing fields from old.
            local src, dst = db.setMeta[oldName], db.setMeta[newName]
            if src.ignoredSlots and not dst.ignoredSlots then
                dst.ignoredSlots = src.ignoredSlots
            elseif src.ignored and not dst.ignoredSlots then
                dst.ignoredSlots = src.ignored
            end
            dst.ignored = dst.ignoredSlots or dst.ignored
            if src.items and not dst.items then
                dst.items = src.items
            end
            if src.slots and not dst.slots then
                dst.slots = src.slots
            end
            if src.events and not dst.events then
                dst.events = src.events
            end
            if src.note and (not dst.note or dst.note == "") then
                dst.note = src.note
            end
        end
        db.setMeta[oldName] = nil
    end
    if db.eventRules then
        for trigger, setName in pairs(db.eventRules) do
            if setName == oldName then
                db.eventRules[trigger] = newName
            end
        end
    end
    if db.auto then
        local keys = { "mounted", "swimming", "dungeon", "battleground", "world" }
        for i = 1, #keys do
            local k = keys[i]
            if db.auto[k] == oldName then
                db.auto[k] = newName
            end
        end
        if type(db.auto.specByIndex) == "table" then
            for k, v in pairs(db.auto.specByIndex) do
                if v == oldName then
                    db.auto.specByIndex[k] = newName
                end
            end
        end
    end
    if db.quickBarSets then
        for i = 1, #db.quickBarSets do
            if db.quickBarSets[i] == oldName then
                db.quickBarSets[i] = newName
            end
        end
    end
    if db.quickBarDefaultSet == oldName then
        db.quickBarDefaultSet = newName
    end
    if type(db.setOrder) == "table" then
        for i = 1, #db.setOrder do
            if db.setOrder[i] == oldName then
                db.setOrder[i] = newName
            end
        end
    end
    if State.activeSetName == oldName or State.currentSet == oldName then
        local dirty, over = State.isDirty, State.manualOverride
        State.activeSetName = newName
        State.currentSet = newName
        State.isDirty = dirty
        State.manualOverride = over
    end
end

-- Rename and/or re-icon a set without wiping gear slots / automation bindings.
function Engine.RenameSet(oldName, newName, icon)
    if not ES or type(oldName) ~= "string" or oldName == "" then
        return false, "Invalid set"
    end
    newName = type(newName) == "string" and newName:match("^%s*(.-)%s*$") or ""
    if newName == "" then
        return false, "Enter a set name."
    end
    local id = Engine.GetSetID(oldName)
    if not id then
        return false, "Unknown set"
    end
    if newName ~= oldName and Engine.GetSetID(newName) then
        return false, "A set named \"" .. newName .. "\" already exists."
    end
    if not ES.ModifyEquipmentSet then
        return false, "ModifyEquipmentSet unavailable"
    end
    local ok, err = pcall(ES.ModifyEquipmentSet, id, newName, icon)
    if not ok then
        return false, tostring(err)
    end
    MigrateSetNameRefs(oldName, newName)
    local meta = Fn.GetMeta(newName)
    -- Persist picker icon into SavedVariables (string path or fileID).
    if icon ~= nil and not Fn.IsSecret(icon) then
        meta.icon = icon
    end
    Engine.InvalidateItemSetIndex()
    Fn.ApplyLive()
    return true, newName
end

function Engine.SetSetIcon(name, icon)
    if not name or icon == nil then
        return false, "Invalid"
    end
    return Engine.RenameSet(name, name, icon)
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
    if db and type(db.setOrder) == "table" then
        for i = #db.setOrder, 1, -1 do
            if db.setOrder[i] == name then
                table.remove(db.setOrder, i)
            end
        end
    end
    if db and db.quickBarDefaultSet == name then
        db.quickBarDefaultSet = ""
    end
    if db and db.eventRules then
        for trigger, setName in pairs(db.eventRules) do
            if setName == name then
                db.eventRules[trigger] = nil
            end
        end
    end
    if db and type(db.auto) == "table" then
        for _, key in ipairs({ "mounted", "swimming", "dungeon", "battleground", "world" }) do
            if db.auto[key] == name then
                db.auto[key] = ""
            end
        end
        if type(db.auto.specByIndex) == "table" then
            for idx, setName in pairs(db.auto.specByIndex) do
                if setName == name then
                    db.auto.specByIndex[idx] = nil
                end
            end
        end
    end
    if Engine.preMountSetName == name then
        Engine.preMountSetName = nil
    end
    if Engine.GetActiveSetName and Engine.GetActiveSetName() == name then
        Engine.SetActiveSetName(nil, { keepOverride = true })
        State.isDirty = false
    end
    Engine.InvalidateItemSetIndex()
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

-- Exact physical item signature (GUID + enchantID + suffixID + bonusIDs)
local function ParseLinkSignature(link)
    if type(link) ~= "string" or Fn.IsSecret(link) then
        return nil
    end
    local body = match(link, "item:([^|]+)")
    if not body then
        return nil
    end
    local parts = {}
    local idx = 1
    local start = 1
    while true do
        local pos = find(body, ":", start, true)
        if not pos then
            parts[idx] = string.sub(body, start)
            break
        end
        parts[idx] = string.sub(body, start, pos - 1)
        idx = idx + 1
        start = pos + 1
    end
    local itemID = tonumber(parts[1]) or 0
    local enchantID = tonumber(parts[2]) or 0
    local suffixID = tonumber(parts[7]) or 0
    local numBonuses = tonumber(parts[13]) or 0
    local bonusSig = ""
    if numBonuses > 0 then
        local b = {}
        for i = 1, numBonuses do
            b[i] = parts[13 + i] or ""
        end
        bonusSig = table.concat(b, ",")
    end
    return {
        itemID = itemID,
        enchantID = enchantID,
        suffixID = suffixID,
        bonusSig = bonusSig,
    }
end

local function BagItemGUID(bag, slot)
    if not (ItemAPI and ItemAPI.GetItemGUID) then
        return nil
    end
    local loc = { bagID = bag, slotIndex = slot }
    local ok, guid = pcall(ItemAPI.GetItemGUID, loc)
    if ok and type(guid) == "string" and not Fn.IsSecret(guid) then
        return guid
    end
    return nil
end

local function EquipSlotGUID(slot)
    if not (ItemAPI and ItemAPI.GetItemGUID and _G.ItemLocation and _G.ItemLocation.CreateFromEquipmentSlot) then
        return nil
    end
    local okL, loc = pcall(_G.ItemLocation.CreateFromEquipmentSlot, _G.ItemLocation, slot)
    if not okL or not loc or type(loc) == "string" then
        return nil
    end
    local ok, guid = pcall(ItemAPI.GetItemGUID, loc)
    if ok and type(guid) == "string" and not Fn.IsSecret(guid) then
        return guid
    end
    return nil
end

local function ScoreLinkMatch(candLink, targetSig, candGUID, targetGUID)
    if targetGUID and candGUID and candGUID == targetGUID then
        return 1000
    end
    if not targetSig then
        return 1
    end
    local cSig = ParseLinkSignature(candLink)
    if not cSig or cSig.itemID ~= targetSig.itemID then
        return 0
    end
    local score = 10
    if cSig.suffixID == targetSig.suffixID then
        score = score + 25
    end
    if cSig.bonusSig == targetSig.bonusSig then
        score = score + 25
    end
    if cSig.enchantID == targetSig.enchantID then
        score = score + 40
    end
    return score
end

function Engine.FindItem(itemID, preferBag, preferSlot, matchLink, matchGUID)
    itemID = tonumber(itemID)
    if not itemID or itemID <= 0 or Fn.IsSecret(itemID) then
        return nil
    end
    local targetSig = matchLink and ParseLinkSignature(matchLink) or nil
    if not targetSig and not matchGUID then
        if preferBag and preferSlot and Container then
            local ok, id = pcall(Container.GetContainerItemID, preferBag, preferSlot)
            if ok and not Fn.IsSecret(id) and id == itemID then
                return preferBag, preferSlot
            end
        end
        local inv = Fn.Inventory and Fn.Inventory()
        if inv and inv.Find then
            local rows = inv:Find(itemID)
            if type(rows) == "table" then
                local bagHit, bagSlot
                for i = 1, #rows do
                    local row = rows[i]
                    if type(row) == "table" and not Fn.IsSecret(row.itemID) then
                        if row.where == "equip" and row.slot then
                            return -1, row.slot
                        end
                        if row.where == "bag" and row.bag ~= nil and row.slot and not bagHit then
                            bagHit, bagSlot = row.bag, row.slot
                        end
                    end
                end
                if bagHit ~= nil then
                    return bagHit, bagSlot
                end
            end
        end
    end

    local bestBag, bestSlot, bestScore = nil, nil, -1
    if GetInventoryItemID then
        for slot = 0, 19 do
            local ok, worn = pcall(GetInventoryItemID, "player", slot)
            if ok and not Fn.IsSecret(worn) and worn == itemID then
                local wLink = GetInventoryItemLink and select(2, pcall(GetInventoryItemLink, "player", slot)) or nil
                local wGuid = matchGUID and EquipSlotGUID(slot) or nil
                local sc = ScoreLinkMatch(wLink, targetSig, wGuid, matchGUID)
                if sc >= 1000 then
                    return -1, slot
                end
                if sc > bestScore then
                    bestBag, bestSlot, bestScore = -1, slot, sc
                end
            end
        end
    end
    if Container then
        for bag = 0, BagSlotCount() do
            local okN, n = pcall(Container.GetContainerNumSlots, bag)
            n = okN and not Fn.IsSecret(n) and tonumber(n) or 0
            for slot = 1, n do
                local ok, id = pcall(Container.GetContainerItemID, bag, slot)
                if ok and not Fn.IsSecret(id) and id == itemID then
                    local bLink = Container.GetContainerItemLink and select(2, pcall(Container.GetContainerItemLink, bag, slot)) or nil
                    local bGuid = matchGUID and BagItemGUID(bag, slot) or nil
                    local sc = ScoreLinkMatch(bLink, targetSig, bGuid, matchGUID)
                    if sc >= 1000 then
                        return bag, slot
                    end
                    if sc > bestScore then
                        bestBag, bestSlot, bestScore = bag, slot, sc
                    end
                end
            end
        end
    end
    return bestBag, bestSlot
end

function Engine.FindEmptyBagSlot()
    if not Container then
        return nil
    end
    for bag = 0, BagSlotCount() do
        local okN, n = pcall(Container.GetContainerNumSlots, bag)
        n = (okN and not Fn.IsSecret(n) and tonumber(n)) or 0
        for slot = 1, n do
            local ok, id = pcall(Container.GetContainerItemID, bag, slot)
            if ok and not Fn.IsSecret(id) and not id then
                return bag, slot
            end
        end
    end
    return nil
end

function Engine.GetSlotItems(invSlot)
    local results = Engine._scratchResults
    wipe(results)
    local info = Const.SLOT_BY_ID[invSlot]
    if not info or not Container then
        return results
    end
    local wanted = Engine._scratchWanted
    wipe(wanted)
    for invType, slots in pairs(Const.INV_TO_SLOTS) do
        for i = 1, #slots do
            if slots[i] == invSlot then
                wanted[invType] = true
            end
        end
    end
    if invSlot == 5 then
        wanted.INVTYPE_ROBE = true
    end
    local seen = Engine._scratchSeen
    wipe(seen)
    if GetInventoryItemID then
        local okW, wornID = pcall(GetInventoryItemID, "player", invSlot)
        if okW and wornID and not Fn.IsSecret(wornID) then
            seen[wornID] = true
        end
    end
    for bag = 0, BagSlotCount() do
        local okN, n = pcall(Container.GetContainerNumSlots, bag)
        n = (okN and not Fn.IsSecret(n) and tonumber(n)) or 0
        for slot = 1, n do
            local ok, id = pcall(Container.GetContainerItemID, bag, slot)
            if ok and id and not Fn.IsSecret(id) and not seen[id] then
                local equipLoc, icon, quality
                if ItemAPI and ItemAPI.GetItemInfoInstant then
                    local okI, _, _, _, loc, tex = pcall(ItemAPI.GetItemInfoInstant, id)
                    if okI then
                        if not Fn.IsSecret(loc) and type(loc) == "string" then
                            equipLoc = loc
                        end
                        if not Fn.IsSecret(tex) then
                            icon = tex
                        end
                    end
                end
                if equipLoc and wanted[equipLoc] then
                    seen[id] = true
                    local name
                    if ItemAPI and ItemAPI.GetItemNameByID then
                        local okNm, nm = pcall(ItemAPI.GetItemNameByID, id)
                        if okNm and not Fn.IsSecret(nm) and type(nm) == "string" then
                            name = nm
                        end
                    end
                    if ItemAPI and ItemAPI.GetItemQualityByID then
                        local okQ, q = pcall(ItemAPI.GetItemQualityByID, id)
                        if okQ and not Fn.IsSecret(q) and type(q) == "number" then
                            quality = q
                        end
                    end
                    local link
                    if Container.GetContainerItemLink then
                        local okL, l = pcall(Container.GetContainerItemLink, bag, slot)
                        if okL and not Fn.IsSecret(l) then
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

function Engine.EquipItemByID(itemID, invSlot, fromBag, fromSlot, opts)
    itemID = tonumber(itemID) or 0
    invSlot = tonumber(invSlot)
    if not invSlot then
        return false
    end
    opts = type(opts) == "table" and opts or nil
    local fromAddon = (opts and opts.fromAddon) or Engine.IsAddonEquipping()

    -- Forever / Classic: PickupInventoryItem / PutItemInSlot / EquipCursorItem are
    -- protected under lockdown for EVERY slot (including weapons). Never call them
    -- while locked — queue and finish after PLAYER_REGEN_ENABLED.
    if Fn.InCombat() or (Fn.InLockdown and Fn.InLockdown()) then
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
        local bag, slot = fromBag, fromSlot
        if not (bag and slot) then
            bag, slot = Engine.FindEmptyBagSlot()
        end
        if bag and slot and not (IsInventoryItemLocked and IsInventoryItemLocked(invSlot)) then
            pcall(PickupInventoryItem, invSlot)
            if Container and Container.PickupContainerItem then
                pcall(Container.PickupContainerItem, bag, slot)
            end
            ClearCursorSafe()
            if not fromAddon then
                Engine.MarkManualOverride()
            end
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
        if not fromAddon then
            Engine.MarkManualOverride()
        end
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
        local okLoc, _, _, _, loc = pcall(ItemAPI.GetItemInfoInstant, itemID)
        if okLoc and loc and not Fn.IsSecret(loc) then
            equipLoc = loc
        end
    end
    if equipLoc == "INVTYPE_2HWEAPON" and GetInventoryItemID then
        local okOH, ohID = pcall(GetInventoryItemID, "player", 17)
        if okOH and ohID and not Fn.IsSecret(ohID) then
            local emptyBag, emptySlot = Engine.FindEmptyBagSlot()
            if emptyBag then
                pcall(PickupInventoryItem, 17)
                pcall(Container.PickupContainerItem, emptyBag, emptySlot)
            end
        end
    end

    -- Exact-slot cursor put first (trinket1 vs trinket2 must not guess).
    if Container and Container.PickupContainerItem then
        pcall(Container.PickupContainerItem, bag, slot)
        if PutItemInSlot then
            pcall(PutItemInSlot, invSlot)
        elseif EquipCursorItem then
            pcall(EquipCursorItem, invSlot)
        else
            pcall(PickupInventoryItem, invSlot)
        end
        ClearCursorSafe()
        if not fromAddon then
            Engine.MarkManualOverride()
        end
        return true
    end

    -- Fallback: C_Item.EquipItemByName into the requested slot.
    local linkOrName
    if Container and Container.GetContainerItemLink then
        local okL, l = pcall(Container.GetContainerItemLink, bag, slot)
        if okL and type(l) == "string" and not Fn.IsSecret(l) then
            linkOrName = l
        end
    end
    if not linkOrName and ItemAPI and ItemAPI.GetItemNameByID then
        local okN, n = pcall(ItemAPI.GetItemNameByID, itemID)
        if okN and type(n) == "string" and not Fn.IsSecret(n) then
            linkOrName = n
        end
    end
    if linkOrName and ItemAPI and ItemAPI.EquipItemByName then
        local okE = pcall(ItemAPI.EquipItemByName, linkOrName, invSlot)
        if okE then
            ClearCursorSafe()
            if not fromAddon then
                Engine.MarkManualOverride()
            end
            return true
        end
    end
    return false
end

---------------------------------------------------------------------------
-- Set equip + combat queue
---------------------------------------------------------------------------

-- Out-of-combat retries (locked slots / busy cursor) must NEVER flush
-- synchronously — DeferCombat runs immediately when not locked down, which
-- re-entered EquipItemByID → StartCombatWatcher → Flush → stack overflow.
function Engine.ScheduleDelayedFlush(delay)
    if Engine._flushScheduled then
        return
    end
    Engine._flushScheduled = true
    delay = tonumber(delay) or 0.1
    local function run()
        Engine._flushScheduled = false
        Engine.FlushCombatQueue()
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(delay, run)
        return
    end
    local f = Engine._flushTicker
    if not f then
        f = CreateFrame("Frame")
        Engine._flushTicker = f
    end
    f.elapsed = 0
    f.delay = delay
    f.run = run
    f:SetScript("OnUpdate", function(self, elapsed)
        self.elapsed = (self.elapsed or 0) + (elapsed or 0)
        if self.elapsed < (self.delay or 0.1) then
            return
        end
        self:SetScript("OnUpdate", nil)
        self.elapsed = 0
        if self.run then
            self.run()
        end
    end)
end

function Engine.StartCombatWatcher()
    -- Always schedule via timer — never FlushCombatQueue on this call stack.
    -- CombatGate:Defer can run immediately when lockdown is already clear,
    -- which re-entered EquipItemByID → StartCombatWatcher → stack overflow.
    if Fn.InCombat() or (Fn.InLockdown and Fn.InLockdown()) then
        if Fn.DeferCombat then
            Fn.DeferCombat("XiusGearSet.Flush", function()
                Engine.ScheduleDelayedFlush(0.05)
            end)
        end
        -- Belt-and-suspenders: also arm a delayed flush so a missed regen still drains.
        Engine.ScheduleDelayedFlush(0.25)
    else
        -- Slot locked / targeting / mid-swap: retry after locks clear.
        Engine.ScheduleDelayedFlush(0.1)
    end
    if Engine._aliveWatcher then
        return
    end
    -- Resurrection can clear lockdown without a regen event on some builds.
    -- Combat leave is handled via Fn.DeferCombat (CombatGate) above; register
    -- PLAYER_REGEN_ENABLED here only if DeferCombat is unavailable.
    local f = CreateFrame("Frame")
    Engine._aliveWatcher = f
    f:RegisterEvent("PLAYER_UNGHOST")
    f:RegisterEvent("PLAYER_ALIVE")
    if not Fn.DeferCombat then
        f:RegisterEvent("PLAYER_REGEN_ENABLED")
    end
    f:SetScript("OnEvent", function()
        Engine.ScheduleDelayedFlush(0.1)
    end)
end

function Engine.FlushCombatQueue()
    -- UseEquipmentSet is #nocombat — never call it under lockdown.
    if Engine._flushingQueue then
        return
    end
    if Fn.InCombat() then
        return
    end
    Engine._flushingQueue = true
    local ok, err = pcall(function()
        -- Pending mount/dismount restore runs before set/item combat queues.
        if Engine.pendingEquip then
            local run = Engine.pendingEquip
            Engine.pendingEquip = nil
            pcall(run)
        end
        Engine.BeginEquipPass()
        if Engine.pendingSet then
            local name = Engine.pendingSet
            Engine.pendingSet = nil
            wipe(Engine.combatQueue)
            Engine.EndEquipPass()
            if Engine.EquipSet(name) then
                Fn.Print("Equipped set: " .. name)
            end
            return
        end
        -- Drain a bounded number of slots per flush so locked items reschedule
        -- instead of looping forever in this call stack.
        local guard = 0
        local slot, item = next(Engine.combatQueue)
        while slot and guard < 40 do
            guard = guard + 1
            Engine.combatQueue[slot] = nil
            local did = Engine.EquipItemByID(item, slot, nil, nil, { fromAddon = true })
            -- EquipItemByID may re-queue this slot when locked; stop this pass
            -- and let ScheduleDelayedFlush retry so locks can clear.
            if did == false and Engine.combatQueue[slot] ~= nil then
                break
            end
            slot, item = next(Engine.combatQueue)
            if Fn.InCombat() then
                break
            end
        end
        Engine.EndEquipPass()
        if next(Engine.combatQueue) then
            Engine.ScheduleDelayedFlush(0.15)
        else
            Fn.ApplyLive()
        end
    end)
    Engine._flushingQueue = false
    if not ok and Fn.Print then
        Fn.Print("Flush error: " .. tostring(err))
    end
end

-- Unequip every gear slot except Shirt (4) and Tabard (19).
function Engine.UnequipAll()
    local KEEP = { [4] = true, [19] = true }
    local toStrip = {}
    for slot = 1, 19 do
        if not KEEP[slot] and WornItemID(slot) ~= 0 then
            toStrip[#toStrip + 1] = slot
        end
    end
    if #toStrip == 0 then
        Fn.Print("Already unequipped (shirt and tabard kept).")
        if Engine.SetActiveSetName then
            Engine.SetActiveSetName(nil, { keepOverride = true })
        end
        State.isDirty = false
        State.manualOverride = true
        Fn.ApplyLive()
        return true
    end

    local emptyNeeded = #toStrip
    local emptySlots = {}
    if Container then
        for bag = 0, BagSlotCount() do
            local bagType = 0
            if bag > 0 and Container.GetContainerNumFreeSlots then
                local okF, _, bt = pcall(Container.GetContainerNumFreeSlots, bag)
                if okF and not Fn.IsSecret(bt) and tonumber(bt) then
                    bagType = tonumber(bt)
                end
            end
            if bagType == 0 then
                local okN, n = pcall(Container.GetContainerNumSlots, bag)
                n = (okN and not Fn.IsSecret(n) and tonumber(n)) or 0
                for slot = 1, n do
                    local ok, id = pcall(Container.GetContainerItemID, bag, slot)
                    if ok and not Fn.IsSecret(id) and not id then
                        emptySlots[#emptySlots + 1] = { bag = bag, slot = slot }
                    end
                end
            end
        end
    end
    if #emptySlots < emptyNeeded then
        Fn.Print("Not enough bag space to unequip all (" .. #emptySlots .. " free, need " .. emptyNeeded .. ").")
        return false
    end

    Engine.BeginEquipPass()
    local stripped = 0
    local queued = 0
    for i = 1, #toStrip do
        local slot = toStrip[i]
        local dst = emptySlots[i]
        if Fn.InCombat() and not Const.COMBAT_SLOTS[slot] then
            Engine.combatQueue[slot] = 0
            queued = queued + 1
        else
            if Engine.EquipItemByID(0, slot, dst and dst.bag, dst and dst.slot, { fromAddon = true }) then
                stripped = stripped + 1
            elseif Fn.InCombat() then
                Engine.combatQueue[slot] = 0
                queued = queued + 1
            end
        end
    end
    if queued > 0 then
        Engine.StartCombatWatcher()
    end
    Engine.EndEquipPass()
    if Engine.SetActiveSetName then
        Engine.SetActiveSetName(nil, { keepOverride = true })
    else
        State.activeSetName = nil
        State.currentSet = nil
    end
    State.isDirty = false
    State.manualOverride = true
    Fn.ApplyLive()
    if queued > 0 then
        Fn.Print("Unequipped " .. stripped .. " slot(s); " .. queued .. " queued until combat ends (shirt/tabard kept).")
    else
        Fn.Print("Unequipped all gear (shirt and tabard kept).")
    end
    return true
end

-- Phased conflict-free multi-pass gear swapper driven by ITEM_UNLOCKED
local phasedSwap = {
    active = false,
    setName = nil,
    plan = nil,
    phases = nil,
    phaseIdx = 1,
    retries = 0,
    frame = nil,
}

local function AnySlotLocked()
    if type(_G.IsInventoryItemLocked) == "function" then
        for s = 1, 19 do
            local ok, locked = pcall(_G.IsInventoryItemLocked, s)
            if ok and locked and not Fn.IsSecret(locked) then
                return true
            end
        end
    end
    return false
end

local function BuildPhasedBatches(plan)
    local pBlanks, pWeapons, pRings, pTrinkets, pArmor = {}, {}, {}, {}, {}
    for i = 1, #plan do
        local entry = plan[i]
        local slot = entry.slot
        if entry.action == "empty" and entry.explicitEmpty == true then
            pBlanks[#pBlanks + 1] = entry
        elseif entry.action == "equip" then
            if slot == 16 or slot == 17 or slot == 18 then
                pWeapons[#pWeapons + 1] = entry
            elseif slot == 11 or slot == 12 then
                pRings[#pRings + 1] = entry
            elseif slot == 13 or slot == 14 then
                pTrinkets[#pTrinkets + 1] = entry
            else
                pArmor[#pArmor + 1] = entry
            end
        end
    end
    local batches = {}
    if #pBlanks > 0 then batches[#batches + 1] = pBlanks end
    if #pWeapons > 0 then batches[#batches + 1] = pWeapons end
    if #pRings > 0 then batches[#batches + 1] = pRings end
    if #pTrinkets > 0 then batches[#batches + 1] = pTrinkets end
    if #pArmor > 0 then batches[#batches + 1] = pArmor end
    return batches
end

local function FinishPhasedSwap()
    local setName = phasedSwap.setName
    local plan = phasedSwap.plan
    phasedSwap.active = false
    phasedSwap.setName = nil
    phasedSwap.plan = nil
    phasedSwap.phases = nil
    phasedSwap.phaseIdx = 1
    phasedSwap.retries = 0
    if phasedSwap.frame then
        phasedSwap.frame:UnregisterEvent("ITEM_UNLOCKED")
    end
    Engine.EndEquipPass()
    if setName and plan then
        Engine.ReportPlanProblems(setName, plan)
        Engine.SetActiveSetName(setName)
    end
    if Fn.ApplyLive then
        Fn.ApplyLive()
    end
end

local function StepPhasedSwap()
    if not phasedSwap.active then
        return
    end
    if Fn.InCombat() or (Fn.InLockdown and Fn.InLockdown()) then
        local resumeName = phasedSwap.setName
        FinishPhasedSwap()
        if resumeName then
            Engine.EquipSet(resumeName)
        end
        return
    end
    if AnySlotLocked() then
        phasedSwap.retries = phasedSwap.retries + 1
        if phasedSwap.retries <= 5 then
            return
        end
    end
    local batches = phasedSwap.phases
    while batches and phasedSwap.phaseIdx <= #batches do
        local batch = batches[phasedSwap.phaseIdx]
        phasedSwap.phaseIdx = phasedSwap.phaseIdx + 1
        local didSwap = false
        for i = 1, #batch do
            local entry = batch[i]
            if entry.action == "equip" then
                if WornItemID(entry.slot) ~= entry.itemID then
                    Engine.EquipItemByID(entry.itemID, entry.slot, nil, nil, { fromAddon = true })
                    didSwap = true
                end
            elseif entry.action == "empty" and entry.explicitEmpty == true then
                if WornItemID(entry.slot) ~= 0 then
                    Engine.EquipItemByID(0, entry.slot, nil, nil, { fromAddon = true })
                    didSwap = true
                end
            end
        end
        if didSwap and phasedSwap.phaseIdx <= #batches and AnySlotLocked() then
            -- Wait for ITEM_UNLOCKED before running the next dependent phase (e.g. DW/rings/trinkets)
            if not phasedSwap.frame then
                local f = CreateFrame("Frame")
                f:SetScript("OnEvent", function()
                    if phasedSwap.active then
                        StepPhasedSwap()
                    end
                end)
                phasedSwap.frame = f
            end
            phasedSwap.frame:RegisterEvent("ITEM_UNLOCKED")
            if C_Timer and C_Timer.After then
                local snapSet = phasedSwap.setName
                C_Timer.After(0.4, function()
                    if phasedSwap.active and phasedSwap.setName == snapSet then
                        StepPhasedSwap()
                    end
                end)
            end
            return
        end
    end
    FinishPhasedSwap()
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

    Engine.BeginEquipPass()

    -- C_EquipmentSet.UseEquipmentSet and cursor equip APIs are #nocombat /
    -- protected under lockdown (including weapons on Forever). Queue the whole
    -- set and apply once combat ends — never call Pickup*/PutItemInSlot here.
    if Fn.InCombat() or (Fn.InLockdown and Fn.InLockdown()) then
        local plan = Engine.BuildEquipPlan(name)
        local queued = 0
        for p = 1, #plan do
            local entry = plan[p]
            local slot = entry.slot
            local itemID = entry.itemID or 0
            local worn = WornItemID(slot)
            if (entry.action == "equip" or (entry.action == "empty" and entry.explicitEmpty == true)) and worn ~= itemID then
                Engine.combatQueue[slot] = itemID
                queued = queued + 1
            end
        end
        Engine.pendingSet = name
        Engine.StartCombatWatcher()
        Engine.SetActiveSetName(name)
        Engine.EndEquipPass()
        -- Soft UI only — never SyncCharacterSlotChecks (secure parents) mid-lockdown.
        if Fn.ApplyLive then
            Fn.ApplyLive()
        end
        if queued > 0 then
            Fn.Print("Set queued until combat ends: " .. name)
        else
            Fn.Print("Already wearing " .. name .. " (will re-check when combat ends).")
        end
        return true
    end

    wipe(Engine.combatQueue)
    Engine.pendingSet = nil
    local items, ignoredAll = Engine.GetSetItemIDs(name)
    local plan = Engine.BuildEquipPlan(name, items, ignoredAll)
    phasedSwap.active = true
    phasedSwap.setName = name
    phasedSwap.plan = plan
    phasedSwap.phases = BuildPhasedBatches(plan)
    phasedSwap.phaseIdx = 1
    phasedSwap.retries = 0
    StepPhasedSwap()
    return true
end

-- Returns a comma-joined set-name string (cached), or nil.
function Engine.SetsContainingItem(itemID)
    itemID = tonumber(itemID)
    if not itemID or itemID <= 0 or Fn.IsSecret(itemID) then
        return nil
    end
    if not Engine._itemSetIndexReady then
        Engine.RebuildItemSetIndex()
    end
    return Engine._itemSetIndex[itemID]
end

---------------------------------------------------------------------------
-- Cooldown / durability helpers
---------------------------------------------------------------------------

function Engine.GetInventoryCooldown(invSlot)
    if not GetInventoryItemCooldown then
        return 0, 0, 0
    end
    local ok, start, duration, enable = pcall(GetInventoryItemCooldown, "player", invSlot)
    if not ok or Fn.IsSecret(start) or Fn.IsSecret(duration) then
        return 0, 0, 0
    end
    return start or 0, duration or 0, enable or 0
end

function Engine.GetItemCooldownByID(itemID)
    if Fn.IsSecret(itemID) then
        return 0, 0, 0
    end
    if ItemAPI and ItemAPI.GetItemCooldown then
        local ok, start, duration, enable = pcall(ItemAPI.GetItemCooldown, itemID)
        if ok and not Fn.IsSecret(start) and not Fn.IsSecret(duration) then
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
-- Tooltip integration via XiusCore TooltipBus (priority 50 = below upgrade line)
---------------------------------------------------------------------------

local function FormatSetLine(text)
    return "|cffffd100Gear Sets:|r |cffaaaaaa" .. text .. "|r"
end

local function TooltipName(tooltip)
    if type(tooltip) ~= "table" or type(tooltip.GetName) ~= "function" then
        return nil
    end
    local ok, name = pcall(tooltip.GetName, tooltip)
    if ok and type(name) == "string" and name ~= "" and not Fn.IsSecret(name) then
        return name
    end
    return nil
end

local function TooltipNumLines(tooltip)
    if type(tooltip) ~= "table" or type(tooltip.NumLines) ~= "function" then
        return 0
    end
    local ok, n = pcall(tooltip.NumLines, tooltip)
    if ok and type(n) == "number" and not Fn.IsSecret(n) then
        return n
    end
    return 0
end

local function TooltipSideLine(tooltip, side, index)
    local getter = (side == "Right") and tooltip.GetRightLine or tooltip.GetLeftLine
    if type(getter) == "function" then
        local ok, line = pcall(getter, tooltip, index)
        if ok and type(line) == "table" and not Fn.IsSecret(line) then
            return line
        end
    end
    local name = TooltipName(tooltip)
    if name then
        local line = _G[name .. "Text" .. side .. index]
        if type(line) == "table" and not Fn.IsSecret(line) then
            return line
        end
    end
    return nil
end

local function FontStringText(fs)
    if type(fs) ~= "table" or type(fs.GetText) ~= "function" then
        return nil
    end
    local ok, text = pcall(fs.GetText, fs)
    if not ok or Fn.IsSecret(text) then
        return nil
    end
    if type(text) ~= "string" then
        return ""
    end
    return text
end

local function FontStringColor(fs)
    if type(fs) ~= "table" or type(fs.GetTextColor) ~= "function" then
        return 1, 1, 1
    end
    local ok, r, g, b = pcall(fs.GetTextColor, fs)
    if ok and not Fn.IsSecret(r) and not Fn.IsSecret(g) and not Fn.IsSecret(b) then
        return r or 1, g or 1, b or 1
    end
    return 1, 1, 1
end

local function StripTooltipColors(text)
    if type(text) ~= "string" then
        return ""
    end
    text = gsub(text, "|c%x%x%x%x%x%x%x%x", "")
    text = gsub(text, "|r", "")
    return text
end

local function IsSetMembershipLine(text)
    local plain = lower(StripTooltipColors(text or ""))
    if find(plain, "^equipment sets:", 1) or find(plain, "^gear sets:", 1) then
        return true
    end
    return false
end

local function ReadTooltipLine(tooltip, index)
    local left = TooltipSideLine(tooltip, "Left", index)
    local right = TooltipSideLine(tooltip, "Right", index)
    local lr, lg, lb = FontStringColor(left)
    local rr, rg, rb = FontStringColor(right)
    return {
        left = left,
        right = right,
        leftText = FontStringText(left),
        rightText = FontStringText(right),
        lr = lr,
        lg = lg,
        lb = lb,
        rr = rr,
        rg = rg,
        rb = rb,
    }
end

local function WriteTooltipLine(info, leftText, rightText, lr, lg, lb, rr, rg, rb)
    if info.left then
        if type(info.left.SetText) == "function" then
            pcall(info.left.SetText, info.left, leftText or "")
        end
        if type(info.left.SetTextColor) == "function" then
            pcall(info.left.SetTextColor, info.left, lr or 1, lg or 1, lb or 1)
        end
        if type(info.left.SetWidth) == "function" then
            pcall(info.left.SetWidth, info.left, 0)
        end
        if type(info.left.Show) == "function" then
            pcall(info.left.Show, info.left)
        end
    end
    if info.right then
        if type(info.right.SetText) == "function" then
            pcall(info.right.SetText, info.right, rightText or "")
        end
        if rightText and rightText ~= "" and type(info.right.SetTextColor) == "function" then
            pcall(info.right.SetTextColor, info.right, rr or 1, rg or 1, rb or 1)
        end
        if type(info.right.Show) == "function" then
            pcall(info.right.Show, info.right)
        end
    end
end

local function CopyTooltipLine(tooltip, fromIndex, toIndex)
    local src = ReadTooltipLine(tooltip, fromIndex)
    if src.left and src.leftText == nil then
        return false
    end
    local dst = ReadTooltipLine(tooltip, toIndex)
    WriteTooltipLine(dst, src.leftText, src.rightText, src.lr, src.lg, src.lb, src.rr, src.rg, src.rb)
    return true
end

local function MoveTooltipLine(tooltip, fromIndex, toIndex)
    if fromIndex == toIndex then
        return true
    end
    if fromIndex < toIndex or toIndex < 1 then
        return false
    end
    local saved = ReadTooltipLine(tooltip, fromIndex)
    if saved.leftText == nil then
        return false
    end
    for i = fromIndex, toIndex + 1, -1 do
        if not CopyTooltipLine(tooltip, i - 1, i) then
            return false
        end
    end
    local dest = ReadTooltipLine(tooltip, toIndex)
    WriteTooltipLine(dest, saved.leftText, saved.rightText, saved.lr, saved.lg, saved.lb, saved.rr, saved.rg, saved.rb)
    return true
end

local function FindSetMembershipLine(tooltip)
    local n = TooltipNumLines(tooltip)
    for i = 1, n do
        local left = TooltipSideLine(tooltip, "Left", i)
        local text = FontStringText(left)
        if text and IsSetMembershipLine(text) then
            return i
        end
    end
    return nil
end

local function PlaceSetLineUnderName(tooltip, formatted)
    -- Never call SetHyperlink / SetBagItem / C_TooltipInfo here.
    local nameLine = ReadTooltipLine(tooltip, 1)
    if nameLine.left and nameLine.leftText == nil then
        tooltip:AddLine(formatted)
        return
    end

    local existing = FindSetMembershipLine(tooltip)
    if existing and existing ~= 2 then
        if not MoveTooltipLine(tooltip, existing, 2) then
            tooltip:AddLine(formatted)
            return
        end
    elseif not existing then
        tooltip:AddLine(formatted)
        local n = TooltipNumLines(tooltip)
        if n >= 2 and not MoveTooltipLine(tooltip, n, 2) then
            return
        end
    end

    local dest = ReadTooltipLine(tooltip, 2)
    WriteTooltipLine(dest, formatted, "", 1, 1, 1)

    if type(tooltip.Show) == "function" then
        pcall(tooltip.Show, tooltip)
    end
end

local function WriteSetTooltipLine(tooltip, text)
    PlaceSetLineUnderName(tooltip, FormatSetLine(text))
end

local function AppendSetLine(tooltip, itemID)
    if Engine._tooltipBusy then
        return
    end
    local db = State.db
    if not db or db.enabled == false or db.showItemTooltips == false then
        return
    end
    itemID = tonumber(itemID)
    if not itemID or Fn.IsSecret(itemID) then
        return
    end

    local text = Engine.SetsContainingItem(itemID)
    if not text then
        return
    end

    Engine._tooltipBusy = true
    pcall(WriteSetTooltipLine, tooltip, text)
    Engine._tooltipBusy = false
end

local function OnItemTooltip(tooltip, data)
    local db = State.db
    if not db or db.enabled == false or db.showItemTooltips == false then return end
    if Engine._tooltipBusy or not tooltip or Fn.IsSecret(data) or type(data) ~= "table" then
        return
    end
    local itemID = data.id
    if Fn.IsSecret(itemID) then
        return
    end
    if not itemID and not Fn.IsSecret(data.guid) and data.guid and ItemAPI and ItemAPI.GetItemIDByGUID then
        local okG, gid = pcall(ItemAPI.GetItemIDByGUID, data.guid)
        if okG and not Fn.IsSecret(gid) then
            itemID = gid
        end
    end
    if not itemID and not Fn.IsSecret(data.hyperlink) then
        local link = data.hyperlink
        if type(link) == "string" and not Fn.IsSecret(link) then
            itemID = tonumber(match(link, "item:(%d+)"))
        end
    end
    if itemID then
        AppendSetLine(tooltip, itemID)
    end
end

local function HookTooltips()
    if Engine.tooltipHooked then
        return
    end
    local core = Fn.Core and Fn.Core()
    if core and core.AddItemTooltipHandler then
        if core:AddItemTooltipHandler("XiusGearSet", 50, OnItemTooltip) then
            Engine.tooltipHooked = true
            return
        end
    end
    -- Core TooltipBus unavailable — skip duplicate AddTooltipPostCall hooks.
end

function Engine.OnLoaded()
    HookTooltips()
    if Engine.HookHitScore then
        Engine.HookHitScore()
    end
    Engine.StartCombatWatcher()
end

function Engine.OnLogin()
    HookTooltips()
    if Engine.HookHitScore then
        Engine.HookHitScore()
    end
    Engine.InvalidateItemSetIndex()
    if not Engine._eqSetsFrame then
        local f = CreateFrame("Frame")
        Engine._eqSetsFrame = f
        f:RegisterEvent("EQUIPMENT_SETS_CHANGED")
        f:SetScript("OnEvent", function()
            Engine.InvalidateItemSetIndex()
            Fn.ApplyLive()
        end)
    end
    local sets = Engine.ListSets()
    for i = 1, #sets do
        if sets[i].equipped then
            Engine.SetActiveSetName(sets[i].name)
            break
        end
    end
    if not Engine.GetActiveSetName() and State.currentSet then
        State.activeSetName = State.currentSet
    end
end
