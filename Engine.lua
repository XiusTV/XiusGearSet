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
        if ItemAPI and ItemAPI.EquipItemByName then
            pcall(ItemAPI.EquipItemByName, value, slot)
            return
        end
        local id = tonumber(match(value, "item:(%d+)"))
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

function Engine.GetSetItemIDs(name)
    local out = {}
    local id = Engine.GetSetID(name)
    if not id or not ES then
        return out
    end
    local okI, ids = pcall(ES.GetItemIDs, id)
    local okG, blizzardIgnored = pcall(ES.GetIgnoredSlots, id)
    if not okI or type(ids) ~= "table" then
        return out
    end
    local ignored = Engine.GetIgnoredSlots(name)
    for slot = 1, 19 do
        local forceIgnore = ignored and ignored[slot]
        local blizzardIgnore = okG and type(blizzardIgnored) == "table" and blizzardIgnored[slot]
        if not forceIgnore and not blizzardIgnore then
            local item = ids[slot]
            if item ~= nil and not Fn.IsSecret(item) then
                if type(item) == "number" and item > 0 then
                    out[slot] = item
                elseif item == 0 or item == -1 then
                    out[slot] = 0
                end
            end
        end
    end
    return out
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
function Engine.SnapshotEquipped(name)
    local meta = Fn.GetMeta(name)
    if not meta then
        return {}
    end
    local items = {}
    local ignored = Engine.GetIgnoredSlots(name)
    for i = 1, #Const.SLOTS do
        local slot = Const.SLOTS[i].id
        if not ignored[slot] then
            local id
            if GetInventoryItemID then
                local ok, v = pcall(GetInventoryItemID, "player", slot)
                if ok and not Fn.IsSecret(v) then
                    id = v
                end
            end
            if id and id > 0 then
                items[slot] = id
            else
                items[slot] = 0
            end
        end
    end
    meta.items = items
    Engine.InvalidateItemSetIndex()
    return items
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

function Engine.FindItem(itemID, preferBag, preferSlot)
    itemID = tonumber(itemID)
    if not itemID or itemID <= 0 or Fn.IsSecret(itemID) then
        return nil
    end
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
    if GetInventoryItemID then
        for slot = 0, 19 do
            local ok, worn = pcall(GetInventoryItemID, "player", slot)
            if ok and not Fn.IsSecret(worn) and worn == itemID then
                return -1, slot
            end
        end
    end
    if not Container then
        return nil
    end
    for bag = 0, BagSlotCount() do
        local okN, n = pcall(Container.GetContainerNumSlots, bag)
        n = okN and not Fn.IsSecret(n) and tonumber(n) or 0
        for slot = 1, n do
            local ok, id = pcall(Container.GetContainerItemID, bag, slot)
            if ok and not Fn.IsSecret(id) and id == itemID then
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
        n = okN and tonumber(n) or 0
        for slot = 1, n do
            local ok, id = pcall(Container.GetContainerItemID, bag, slot)
            if ok and id and not Fn.IsSecret(id) and not seen[id] then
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
        local _, _, _, loc = ItemAPI.GetItemInfoInstant(itemID)
        equipLoc = loc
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

function Engine.StartCombatWatcher()
    -- CombatGate drains the defer queue on PLAYER_REGEN_ENABLED.
    if Fn.DeferCombat then
        Fn.DeferCombat("XiusGearSet.Flush", function()
            Engine.FlushCombatQueue()
        end)
    end
    if Engine._aliveWatcher then
        return
    end
    -- Resurrection can clear lockdown without a regen event on some builds.
    local f = CreateFrame("Frame")
    Engine._aliveWatcher = f
    f:RegisterEvent("PLAYER_UNGHOST")
    f:RegisterEvent("PLAYER_ALIVE")
    f:SetScript("OnEvent", function()
        if Fn.DeferCombat then
            Fn.DeferCombat("XiusGearSet.Flush", function()
                Engine.FlushCombatQueue()
            end)
        else
            Engine.FlushCombatQueue()
        end
    end)
end

function Engine.FlushCombatQueue()
    -- UseEquipmentSet is #nocombat — never call it under lockdown.
    if Fn.InCombat() then
        return
    end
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
    local slot, item = next(Engine.combatQueue)
    while slot do
        Engine.combatQueue[slot] = nil
        Engine.EquipItemByID(item, slot, nil, nil, { fromAddon = true })
        slot, item = next(Engine.combatQueue)
        if Fn.InCombat() then
            break
        end
    end
    Engine.EndEquipPass()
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

    Engine.BeginEquipPass()

    -- C_EquipmentSet.UseEquipmentSet is restricted (#nocombat). In combat we
    -- only swap Main Hand / Off Hand / Ranged (slots 16–18), then finish the
    -- full set on PLAYER_REGEN_ENABLED.
    if Fn.InCombat() then
        local items = Engine.GetSetItemIDs(name)
        local weaponSwaps = 0
        local armorQueued = false
        for slot, itemID in pairs(items) do
            local worn = 0
            if GetInventoryItemID then
                local okW, w = pcall(GetInventoryItemID, "player", slot)
                if okW and not Fn.IsSecret(w) then
                    worn = w or 0
                end
            end
            if worn ~= itemID then
                if Const.COMBAT_SLOTS[slot] then
                    -- Weapons may be swapped while locked down.
                    if Engine.EquipItemByID(itemID, slot, nil, nil, { fromAddon = true }) ~= false then
                        weaponSwaps = weaponSwaps + 1
                    end
                else
                    -- Armor / jewelry: queue for out-of-combat completion.
                    Engine.combatQueue[slot] = itemID
                    armorQueued = true
                end
            end
        end
        -- Always re-apply the full set once combat ends so ignored-slot
        -- state and any failed weapon picks reconcile cleanly.
        Engine.pendingSet = name
        Engine.StartCombatWatcher()
        Engine.SetActiveSetName(name)
        Engine.EndEquipPass()
        Fn.ApplyLive()
        if armorQueued then
            Fn.Print("Weapons swapped; armor queued until combat ends (" .. name .. ").")
        elseif weaponSwaps > 0 then
            Fn.Print("Weapons updated in combat (" .. name .. "). Full set will confirm when combat ends.")
        else
            Fn.Print("Set queued until combat ends: " .. name)
        end
        return true
    end

    wipe(Engine.combatQueue)
    Engine.pendingSet = nil
    -- Slot-by-slot from GetSetItemIDs so meta.ignoredSlots are never swapped.
    local items = Engine.GetSetItemIDs(name)
    local ignored = Engine.GetIgnoredSlots(name)
    if next(items) == nil and not (ignored and next(ignored) ~= nil) then
        local ok, err = pcall(ES.UseEquipmentSet, id)
        Engine.EndEquipPass()
        if not ok then
            Fn.Print("Set could not be equipped: " .. tostring(err))
            return false
        end
    else
        for slot, itemID in pairs(items) do
            Engine.EquipItemByID(itemID, slot, nil, nil, { fromAddon = true })
        end
        Engine.EndEquipPass()
    end
    Engine.SetActiveSetName(name)
    Fn.ApplyLive()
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
    if GetItemCooldown then
        local ok, start, duration, enable = pcall(GetItemCooldown, itemID)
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

local function AppendSetLine(tooltip, itemID)
    if Engine._tooltipBusy then
        return
    end
    local db = State.db
    if not db or db.showItemTooltips == false then
        return
    end
    itemID = tonumber(itemID)
    if not itemID or Fn.IsSecret(itemID) then
        return
    end

    Engine._tooltipBusy = true
    pcall(function()
        local text = Engine.SetsContainingItem(itemID)
        if not text then
            return
        end
        -- Never call SetHyperlink / SetBagItem / C_TooltipInfo here.
        tooltip:AddLine(" ")
        tooltip:AddLine("|cffffd100Gear Sets:|r |cffaaaaaa" .. text .. "|r")
    end)
    Engine._tooltipBusy = false
end

local function OnItemTooltip(tooltip, data)
    if Engine._tooltipBusy or not tooltip or not data then
        return
    end
    local itemID = data.id
    if Fn.IsSecret(itemID) then
        return
    end
    if not itemID and data.guid and ItemAPI and ItemAPI.GetItemIDByGUID then
        local okG, gid = pcall(ItemAPI.GetItemIDByGUID, data.guid)
        if okG and not Fn.IsSecret(gid) then
            itemID = gid
        end
    end
    if not itemID and data.hyperlink then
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
    Engine.StartCombatWatcher()
end

function Engine.OnLogin()
    HookTooltips()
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
