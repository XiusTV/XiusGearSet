--[[
    Xius Gear Set — Events
    Automation rule engine (Mounted > Swimming > Zone / Spec) plus trinket queue.
    Uses XiusCore CombatGate, ZoneBus, SpecTracker, and InventoryCache.
]]

local addonName, ns = ...

local pairs = pairs
local type = type
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local CreateFrame = CreateFrame
local GetTime = GetTime

local State = ns.State
local Fn = ns.Fn
local Engine = ns.Engine
local Events = ns.Events

-- Runtime state on ns to stay under the 140 file-scope local budget.
local EV = ns._events or {}
ns._events = EV
EV.TRINKET_SLOTS = EV.TRINKET_SLOTS or { 13, 14 }
EV.TRINKET_TICK = 1.5
EV.SWIM_TICK = 0.75
EV.wasMounted = EV.wasMounted or false
EV.wasSwimming = EV.wasSwimming or false
EV.lastStance = EV.lastStance
EV.lastSpecIndex = EV.lastSpecIndex
EV.busyUntil = EV.busyUntil or 0
EV.restoreSet = EV.restoreSet
EV.autoReason = EV.autoReason
EV.lastZoneKind = EV.lastZoneKind
EV.cooldownEventsRegistered = EV.cooldownEventsRegistered or false
EV.autoEventsRegistered = EV.autoEventsRegistered or false
EV.coreBound = EV.coreBound or false

-- Legacy combat / stance triggers (still configurable in Options).
Events.TRIGGERS = {
    { id = "combat_enter", label = "Enter Combat", tip = "Equip this set when combat starts." },
    { id = "combat_leave", label = "Leave Combat", tip = "Equip this set when combat ends." },
    { id = "stance", label = "Stance / Form Change", tip = "Equip on shapeshift or stance change." },
}

Events.AUTO_KEYS = {
    { id = "mounted", label = "Mounted Set", tip = "Swap to this set when you mount; restore previous set on dismount." },
    { id = "swimming", label = "Swimming Set", tip = "Swap to this set in water; restore previous set when you leave." },
    { id = "dungeon", label = "Dungeon / Raid Set", tip = "Equip when entering a dungeon, raid, or scenario." },
    { id = "battleground", label = "Battleground / PvP Set", tip = "Equip when entering a battleground or arena." },
    { id = "world", label = "Open World / City Set", tip = "Equip when returning to open world or a city." },
    { id = "spec1", label = "Primary Spec", tip = "Equip this set when you activate talent group 1 (primary)." },
    { id = "spec2", label = "Secondary Spec", tip = "Equip this set when you activate talent group 2 (offspec)." },
}

-- Map UI auto keys → dual-talent index (TBC / Forever has two talent groups).
local function SpecKeyIndex(key)
    if key == "spec1" or key == "primary" then
        return 1
    end
    if key == "spec2" or key == "secondary" then
        return 2
    end
    if type(key) == "string" then
        local n = key:match("^spec(%d+)$")
        if n then
            return tonumber(n)
        end
    end
    return nil
end

local function DB()
    return State.db
end

local function Auto()
    local db = DB()
    if not db then
        return nil
    end
    db.auto = db.auto or {}
    return db.auto
end

local function Rules()
    local db = DB()
    return db and db.eventRules or {}
end

local function AutomationOn()
    local db = DB()
    return db and db.enabled ~= false and db.eventsEnabled ~= false
end

local function CanFireLegacy()
    if not AutomationOn() then
        return false
    end
    if GetTime() < (EV.busyUntil or 0) then
        return false
    end
    return true
end

local function FireLegacy(trigger)
    if not CanFireLegacy() then
        return
    end
    -- Manual gear edits win until the next real state transition.
    if State.manualOverride then
        return
    end
    local setName = Rules()[trigger]
    if type(setName) ~= "string" or setName == "" then
        return
    end
    if not Engine.GetSetID(setName) then
        return
    end
    EV.busyUntil = GetTime() + 0.35
    Engine.EquipSet(setName)
end

---------------------------------------------------------------------------
-- Safe environment reads
---------------------------------------------------------------------------

local function SafeMounted()
    if IsMounted then
        local ok, m = pcall(IsMounted)
        if ok and not Fn.IsSecret(m) then
            return m and true or false
        end
    end
    return EV.wasMounted and true or false
end

local function SafeSwimming()
    if IsSwimming then
        local ok, s = pcall(IsSwimming)
        if ok and not Fn.IsSecret(s) then
            return s and true or false
        end
    end
    return EV.wasSwimming and true or false
end

local function SafeStance()
    if not GetShapeshiftForm then
        return 0
    end
    local ok, form = pcall(GetShapeshiftForm)
    if not ok or Fn.IsSecret(form) then
        return EV.lastStance or 0
    end
    return form or 0
end

-- Primary / Secondary automation keys map to dual-talent GROUPS (1 / 2),
-- never talent-tree tabs (Balance / Feral / Resto). SpecTracker reports tree
-- index, so Prefer GetActiveTalentGroup first.
local function SpecIndex()
    if GetActiveTalentGroup then
        local ok, g = pcall(GetActiveTalentGroup)
        if ok and not Fn.IsSecret(g) then
            local n = tonumber(g)
            if n and n >= 1 then
                return n
            end
        end
    end
    if C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup then
        local ok, g = pcall(C_SpecializationInfo.GetActiveSpecGroup)
        if ok and not Fn.IsSecret(g) then
            local n = tonumber(g)
            if n and n >= 1 then
                return n
            end
        end
    end
    if GetActiveSpecGroup then
        local ok, g = pcall(GetActiveSpecGroup)
        if ok and not Fn.IsSecret(g) then
            local n = tonumber(g)
            if n and n >= 1 then
                return n
            end
        end
    end
    -- Last resort: only trust SpecTracker when the index is a dual-spec group (1–2).
    local spec = Fn.Spec and Fn.Spec()
    if spec and spec.Get then
        local snap = spec:Get()
        if type(snap) == "table" and type(snap.spec) == "table" then
            local idx = tonumber(snap.spec.index)
            if idx and idx >= 1 and idx <= 2 then
                return idx
            end
        end
    end
    return nil
end

local function ApplyTalentGroupSwap(forceRecheck)
    if not EV.eventsOn then
        return
    end
    local idx = SpecIndex()
    if idx and idx ~= EV.lastSpecIndex then
        EV.lastSpecIndex = idx
        Events.EvaluateContext("spec", true)
        return
    end
    -- ACTIVE_TALENT_GROUP_CHANGED can fire before GetActiveTalentGroup updates.
    if forceRecheck and C_Timer and C_Timer.After and not EV.specRecheckPending then
        EV.specRecheckPending = true
        C_Timer.After(0.2, function()
            EV.specRecheckPending = false
            ApplyTalentGroupSwap(false)
        end)
    end
end

local function ZoneKindFromSnap(snap)
    if type(snap) ~= "table" or not snap.inInstance then
        return "world"
    end
    local instanceType = snap.instanceType or ""
    if instanceType == "pvp" or instanceType == "arena" then
        return "battleground"
    end
    if instanceType == "party" or instanceType == "raid" or instanceType == "scenario" then
        return "dungeon"
    end
    return "world"
end

local function ZoneKind()
    local zone = Fn.Zone and Fn.Zone()
    if zone and zone.Get then
        local snap = zone:Get()
        if type(snap) == "table" then
            return ZoneKindFromSnap(snap)
        end
    end
    local inInstance, instanceType
    if IsInInstance then
        local ok, a, b = pcall(IsInInstance)
        if ok and not Fn.IsSecret(a) and not Fn.IsSecret(b) then
            inInstance, instanceType = a, b
        end
    end
    return ZoneKindFromSnap({
        inInstance = inInstance and true or false,
        instanceType = instanceType or "",
    })
end

local function FindEquippedSetName()
    if State.currentSet and Engine.GetSetID(State.currentSet) then
        return State.currentSet
    end
    local sets = Engine.ListSets and Engine.ListSets() or {}
    for i = 1, #sets do
        if sets[i].equipped then
            return sets[i].name
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Priority auto-swap (Mounted > Swimming > Zone / Spec)
---------------------------------------------------------------------------

local function CleanSetName(name)
    if type(name) ~= "string" or name == "" or name == "None" or name == "<None>" then
        return nil
    end
    if not Engine.GetSetID(name) then
        return nil
    end
    return name
end

function Events.GetAuto(key)
    local auto = Auto()
    if not auto then
        return ""
    end
    auto.specByIndex = auto.specByIndex or {}
    -- Explicit primary / secondary (or legacy "spec" = currently active group).
    local fixed = SpecKeyIndex(key)
    if fixed then
        return auto.specByIndex[tostring(fixed)] or auto.specByIndex[fixed] or ""
    end
    if key == "spec" then
        local idx = SpecIndex()
        if not idx then
            return ""
        end
        return auto.specByIndex[tostring(idx)] or auto.specByIndex[idx] or ""
    end
    local value = auto[key]
    return type(value) == "string" and value or ""
end

function Events.SetAuto(key, setName)
    local auto = Auto()
    if not auto then
        return
    end
    if setName == "" or setName == "None" or setName == "<None>" or setName == nil then
        setName = ""
    end
    auto.specByIndex = auto.specByIndex or {}
    local fixed = SpecKeyIndex(key)
    if fixed then
        local id = tostring(fixed)
        if setName == "" then
            auto.specByIndex[id] = nil
            auto.specByIndex[fixed] = nil
        else
            auto.specByIndex[id] = setName
        end
    elseif key == "spec" then
        local idx = SpecIndex()
        if idx then
            local id = tostring(idx)
            if setName == "" then
                auto.specByIndex[id] = nil
                auto.specByIndex[idx] = nil
            else
                auto.specByIndex[id] = setName
            end
        end
    else
        auto[key] = setName
    end
    if Events.NotifyUI then
        Events.NotifyUI()
    end
end

function Events.IsEnabled()
    return AutomationOn() and true or false
end

function Events.SetEnabled(on)
    local db = DB()
    if not db then
        return
    end
    db.eventsEnabled = on and true or false
    Events.Refresh()
    if Events.NotifyUI then
        Events.NotifyUI()
    end
end

local function CaptureRestore(reason)
    if EV.restoreSet then
        return
    end
    -- Do not capture the set we are about to leave if it was already an auto swap.
    if EV.autoReason and EV.autoReason ~= "restore" then
        return
    end
    EV.restoreSet = FindEquippedSetName()
    EV.pendingRestoreReason = reason
end

local function ClearAutoState()
    EV.restoreSet = nil
    EV.autoReason = nil
    EV.pendingRestoreReason = nil
end

local function DoEquip(setName, reason)
    setName = CleanSetName(setName)
    if not setName then
        return false
    end
    if Fn.InCombat() then
        Fn.DeferCombat("xgs-auto-swap", function()
            if AutomationOn() and not State.manualOverride then
                DoEquip(setName, reason)
            end
        end)
        return false
    end
    if State.currentSet == setName and EV.autoReason == reason and not State.manualOverride then
        return true
    end
    EV.busyUntil = GetTime() + 0.35
    if Engine.ClearManualOverride then
        Engine.ClearManualOverride()
    else
        State.manualOverride = false
        State.isDirty = false
    end
    Engine.EquipSet(setName)
    -- Keep the strip / dropdown Active marker on the set we just auto-equipped.
    if Engine.SetActiveSetName then
        Engine.SetActiveSetName(setName)
    else
        State.activeSetName = setName
        State.currentSet = setName
    end
    if reason == "restore" then
        ClearAutoState()
    else
        EV.autoReason = reason
    end
    if ns.SlotFlyout and ns.SlotFlyout.RefreshStrip then
        ns.SlotFlyout.RefreshStrip()
    end
    if Fn.ApplyLive then
        Fn.ApplyLive()
    end
    return true
end

local function RestorePrevious(fromReason)
    local name = EV.restoreSet
    ClearAutoState()
    if name and CleanSetName(name) then
        DoEquip(name, "restore")
        return true
    end
    EV.autoReason = nil
    return false
end

-- Forward-declared: assigned below after zone helpers exist.
local ZoneOrSpecSet

-- Swimming / dungeon / BG beat a mount restore when already in those states.
local function HigherPriorityBlocksMountRestore()
    if SafeSwimming() and CleanSetName(Events.GetAuto("swimming")) then
        return true
    end
    if not ZoneOrSpecSet then
        return false
    end
    local setName, _, kind = ZoneOrSpecSet()
    if setName and (kind == "dungeon" or kind == "battleground") then
        return true
    end
    return false
end

local function DoMountEquip(setName)
    if not SafeMounted() or not AutomationOn() then
        return
    end
    -- Snapshot once; duplicate mount auras must not overwrite pre-mount gear.
    if Engine.CapturePreMountSnapshot then
        Engine.CapturePreMountSnapshot(setName)
    end
    CaptureRestore("mounted")
    DoEquip(setName, "mounted")
end

-- Returns: restored (bool), deferredToContext (bool — swim/dungeon/BG should EvaluateContext).
local function DoDismountRestore()
    if SafeMounted() then
        return false, false
    end
    if HigherPriorityBlocksMountRestore() then
        if Engine.ClearPreMountSnapshot then
            Engine.ClearPreMountSnapshot()
        end
        ClearAutoState()
        return false, true
    end
    if Engine.HasPreMountSnapshot and Engine.HasPreMountSnapshot() then
        Engine.RestorePreMountSnapshot()
        ClearAutoState()
        -- Exact pre-mount gear; do not let world/spec automation clobber it.
        return true, false
    end
    if EV.restoreSet or EV.autoReason == "mounted" or EV.pendingRestoreReason == "mounted" then
        RestorePrevious("mounted")
        return true, true
    end
    ClearAutoState()
    return false, true
end

local function ApplyMounted(nowMounted)
    if not AutomationOn() then
        return
    end
    -- Genuine mount/dismount transition clears manual override / dirty *.
    if Engine.ClearManualOverride then
        Engine.ClearManualOverride()
    else
        State.manualOverride = false
        State.isDirty = false
    end
    local setName = CleanSetName(Events.GetAuto("mounted"))
    if nowMounted then
        if not setName then
            return
        end
        if Fn.InCombat() then
            if Engine.QueuePendingEquip then
                Engine.QueuePendingEquip(function()
                    DoMountEquip(setName)
                end)
            else
                Fn.DeferCombat("xgs-auto-swap", function()
                    DoMountEquip(setName)
                end)
            end
            return
        end
        DoMountEquip(setName)
        return
    end
    -- Dismount: restore pre-mount set/items (queue if combat lockdown).
    local function FinishDismount()
        if not AutomationOn() then
            return
        end
        local _, needContext = DoDismountRestore()
        if needContext then
            Events.EvaluateContext("dismount", true)
        end
    end
    if Fn.InCombat() then
        if Engine.QueuePendingEquip then
            Engine.QueuePendingEquip(FinishDismount)
        else
            Fn.DeferCombat("xgs-auto-swap", FinishDismount)
        end
        return
    end
    FinishDismount()
end

local function ApplySwimming(nowSwim)
    if not AutomationOn() then
        return
    end
    -- Mounted always wins.
    if SafeMounted() or EV.autoReason == "mounted" then
        return
    end
    -- Genuine swim enter/leave clears manual override / dirty *.
    if Engine.ClearManualOverride then
        Engine.ClearManualOverride()
    else
        State.manualOverride = false
        State.isDirty = false
    end
    local setName = CleanSetName(Events.GetAuto("swimming"))
    if nowSwim then
        if not setName then
            return
        end
        if Fn.InCombat() then
            Fn.DeferCombat("xgs-auto-swap", function()
                if SafeSwimming() and not SafeMounted() and AutomationOn() then
                    CaptureRestore("swimming")
                    DoEquip(setName, "swimming")
                end
            end)
            return
        end
        CaptureRestore("swimming")
        DoEquip(setName, "swimming")
        return
    end
    if EV.autoReason == "swimming" or EV.pendingRestoreReason == "swimming" then
        if Fn.InCombat() then
            Fn.DeferCombat("xgs-auto-swap", function()
                if not SafeSwimming() and not SafeMounted() and AutomationOn() then
                    RestorePrevious("swimming")
                    Events.EvaluateContext("leave-water", true)
                end
            end)
        else
            RestorePrevious("swimming")
        end
    end
end

ZoneOrSpecSet = function()
    local auto = Auto()
    if not auto then
        return nil, nil
    end
    local kind = ZoneKind()
    local key = (kind == "dungeon" and "dungeon")
        or (kind == "battleground" and "battleground")
        or "world"
    local zoneSet = CleanSetName(auto[key])
    if zoneSet then
        return zoneSet, "zone:" .. key, kind
    end
    local idx = SpecIndex()
    if idx then
        auto.specByIndex = auto.specByIndex or {}
        local specSet = CleanSetName(auto.specByIndex[tostring(idx)] or auto.specByIndex[idx])
        if specSet then
            return specSet, "spec:" .. tostring(idx), kind
        end
    end
    return nil, nil, kind
end

-- why: mount|dismount|swim|leave-water|zone|spec|login — never gear/aura ticks.
-- forceTransition: caller already verified a real edge; still skip if manual unless force.
function Events.EvaluateContext(why, forceTransition)
    if not AutomationOn() then
        return
    end
    -- Combat leave only finishes deferred CombatGate work; never re-asserts sets.
    if why == "combat-leave" then
        return
    end
    -- Respect manual overrides until a genuine state transition.
    if State.manualOverride and not forceTransition
        and why ~= "mount" and why ~= "dismount" and why ~= "swim"
        and why ~= "leave-water" and why ~= "zone" and why ~= "spec" and why ~= "login" then
        return
    end
    if why == "zone" then
        local kind = ZoneKind()
        if kind == EV.lastZoneKind and not forceTransition then
            return
        end
        EV.lastZoneKind = kind
    end
    if why == "mount" or why == "dismount" or why == "swim" or why == "leave-water"
        or why == "zone" or why == "spec" or why == "login" then
        if Engine.ClearManualOverride then
            Engine.ClearManualOverride()
        else
            State.manualOverride = false
            State.isDirty = false
        end
    end
    if SafeMounted() then
        local setName = CleanSetName(Events.GetAuto("mounted"))
        if setName and (EV.autoReason ~= "mounted" or forceTransition) then
            ApplyMounted(true)
        end
        return
    end
    if SafeSwimming() then
        local setName = CleanSetName(Events.GetAuto("swimming"))
        if setName and (EV.autoReason ~= "swimming" or forceTransition) then
            ApplySwimming(true)
        end
        return
    end
    -- Zone / Spec only when not mounted and not swimming.
    if EV.autoReason == "mounted" or EV.autoReason == "swimming" then
        return
    end
    -- Talent-group swaps always honor Primary/Secondary bindings (zone sets do not block them).
    if why == "spec" then
        local idx = SpecIndex()
        if idx then
            local auto = Auto()
            if auto then
                auto.specByIndex = auto.specByIndex or {}
                local specSet = CleanSetName(auto.specByIndex[tostring(idx)] or auto.specByIndex[idx])
                if specSet then
                    DoEquip(specSet, "spec:" .. tostring(idx))
                end
            end
        end
        return
    end
    if why ~= "zone" and why ~= "login" and why ~= "dismount" and why ~= "leave-water" then
        return
    end
    local setName, reason, kind = ZoneOrSpecSet()
    if kind then
        EV.lastZoneKind = kind
    end
    if setName then
        DoEquip(setName, reason)
    end
end

function Events.OnManualGearChange()
    -- Keep activeSetName selected; mark dirty so Save updates in-place (*).
    if Engine.MarkDirty then
        Engine.MarkDirty()
    else
        State.manualOverride = true
        State.isDirty = true
    end
    -- Drop "currently applying mounted/swim set" claims so restore logic
    -- does not yank the player back mid-edit.
    if EV.autoReason == "mounted" or EV.autoReason == "swimming" then
        EV.autoReason = nil
    end
    if ns.SlotFlyout and ns.SlotFlyout.RefreshStrip then
        ns.SlotFlyout.RefreshStrip()
    end
end

function Events.ClearManualOverride()
    if Engine.ClearManualOverride then
        Engine.ClearManualOverride()
    else
        State.manualOverride = false
        State.isDirty = false
    end
end

---------------------------------------------------------------------------
-- Trinket auto-queue
---------------------------------------------------------------------------

local function QueueList(slot)
    local db = DB()
    if not db or not db.trinketQueue then
        return nil
    end
    return db.trinketQueue[slot]
end

local function SlotQueueEnabled(slot)
    local db = DB()
    if not db or db.trinketQueueEnabled == false then
        return false
    end
    local map = db.trinketQueueEnabledSlots
    if map and map[slot] == false then
        return false
    end
    return true
end

local function QueueHasItems()
    local db = DB()
    if not db or db.trinketQueueEnabled == false or db.enabled == false then
        return false
    end
    local tq = db.trinketQueue
    if type(tq) ~= "table" then
        return false
    end
    local slots = EV.TRINKET_SLOTS
    for i = 1, #slots do
        local slot = slots[i]
        if SlotQueueEnabled(slot) then
            local list = tq[slot]
            if type(list) == "table" and #list > 0 then
                return true
            end
        end
    end
    return false
end

local function NextReadyTrinket(slot, excludeID)
    local list = QueueList(slot)
    if type(list) ~= "table" then
        return nil
    end
    for i = 1, #list do
        local id = tonumber(list[i])
        if id and id > 0 and id ~= excludeID and not Fn.IsSecret(id) and Engine.IsTrinketReady(id) then
            local bag = Engine.FindItem(id)
            if bag then
                return id
            end
        end
    end
    return nil
end

function Events.ProcessTrinketQueue()
    local db = DB()
    if not db or db.enabled == false or db.trinketQueueEnabled == false then
        return
    end
    if Fn.InCombat() then
        return
    end
    local slots = EV.TRINKET_SLOTS
    for i = 1, #slots do
        local slot = slots[i]
        if SlotQueueEnabled(slot) then
            local worn
            if GetInventoryItemID then
                local ok, v = pcall(GetInventoryItemID, "player", slot)
                if ok and not Fn.IsSecret(v) then
                    worn = v
                end
            end
            local start, duration = Engine.GetInventoryCooldown(slot)
            local onCD = start and duration and duration > 1.5 and (GetTime() - start) < duration
            if onCD and worn then
                local nextID = NextReadyTrinket(slot, worn)
                if nextID then
                    Engine.EquipItemByID(nextID, slot, nil, nil, { fromAddon = true })
                end
            end
        end
    end
end

local function StopTrinketTicker()
    if EV.trinketTicker then
        EV.trinketTicker:Cancel()
        EV.trinketTicker = nil
    end
end

local function StartTrinketTicker()
    if EV.trinketTicker or not C_Timer or not C_Timer.NewTicker then
        return
    end
    if not QueueHasItems() then
        return
    end
    EV.trinketTicker = C_Timer.NewTicker(EV.TRINKET_TICK, function()
        if not QueueHasItems() then
            StopTrinketTicker()
            return
        end
        if Fn.InCombat() then
            return
        end
        Events.ProcessTrinketQueue()
    end)
end

local function StopSwimTicker()
    if EV.swimTicker then
        EV.swimTicker:Cancel()
        EV.swimTicker = nil
    end
end

local function StartSwimTicker()
    if EV.swimTicker or not C_Timer or not C_Timer.NewTicker then
        return
    end
    if not AutomationOn() then
        return
    end
    if not CleanSetName(Events.GetAuto("swimming")) then
        return
    end
    EV.swimTicker = C_Timer.NewTicker(EV.SWIM_TICK, function()
        if not AutomationOn() or not CleanSetName(Events.GetAuto("swimming")) then
            StopSwimTicker()
            return
        end
        local swimming = SafeSwimming()
        if swimming ~= EV.wasSwimming then
            local was = EV.wasSwimming
            EV.wasSwimming = swimming
            ApplySwimming(swimming)
            if was and not swimming then
                Events.EvaluateContext("leave-water", true)
            end
        end
    end)
end

local function RegisterCooldownEvents()
    if not EV.frame or EV.cooldownEventsRegistered then
        return
    end
    EV.frame:RegisterEvent("SPELL_UPDATE_COOLDOWN")
    EV.frame:RegisterEvent("BAG_UPDATE_COOLDOWN")
    EV.cooldownEventsRegistered = true
end

local function UnregisterCooldownEvents()
    if not EV.frame or not EV.cooldownEventsRegistered then
        return
    end
    EV.frame:UnregisterEvent("SPELL_UPDATE_COOLDOWN")
    EV.frame:UnregisterEvent("BAG_UPDATE_COOLDOWN")
    EV.cooldownEventsRegistered = false
end


---------------------------------------------------------------------------
-- Event frame
---------------------------------------------------------------------------

local function ApplyMountState(mounted)
    if mounted == EV.wasMounted then
        return
    end
    local was = EV.wasMounted
    EV.wasMounted = mounted
    if mounted and not was then
        ApplyMounted(true)
    elseif (not mounted) and was then
        -- ApplyMounted(false) restores pre-mount gear and evaluates context.
        ApplyMounted(false)
    end
end

local function RunDeferredMountCheck()
    EV.mountCheckPending = false
    ApplyMountState(SafeMounted())
end

local function OnMountEdge()
    -- Evaluate immediately, then coalesce one settled check so IsMounted() is up to date.
    ApplyMountState(SafeMounted())
    if not EV.mountCheckPending and C_Timer and C_Timer.After then
        EV.mountCheckPending = true
        C_Timer.After(0.05, RunDeferredMountCheck)
    end
end

local function OnEvent(_, event, ...)
    -- Mount / aura transitions only — never continuous gear echoes.
    if event == "PLAYER_MOUNT_DISPLAY_CHANGED" then
        OnMountEdge()
        return
    end
    if event == "UNIT_AURA" then
        -- Registered via RegisterUnitEvent(..., "player") — edge-only mount check.
        OnMountEdge()
        return
    end
    if event == "UPDATE_SHAPESHIFT_FORM" then
        local form = SafeStance()
        if form ~= EV.lastStance then
            EV.lastStance = form
            FireLegacy("stance")
        end
        -- Some Forever builds only signal mount via shapeshift; still edge-only.
        OnMountEdge()
        return
    end
    if event == "ACTIVE_TALENT_GROUP_CHANGED" then
        -- Args are usually (newGroup, oldGroup); prefer the event payload over a lagged API read.
        local curr = ...
        local n = not Fn.IsSecret(curr) and tonumber(curr) or nil
        if n and n >= 1 and n ~= EV.lastSpecIndex then
            EV.lastSpecIndex = n
            Events.EvaluateContext("spec", true)
            return
        end
        ApplyTalentGroupSwap(true)
        return
    end
    if event == "PLAYER_TALENT_UPDATE" then
        ApplyTalentGroupSwap(true)
        return
    end
    if event == "MIRROR_TIMER_START" then
        local timer = ...
        if not Fn.IsSecret(timer) and timer == "BREATH" then
            local swimming = true
            if swimming ~= EV.wasSwimming then
                EV.wasSwimming = swimming
                ApplySwimming(true)
            end
        end
        return
    end
    if event == "SPELL_UPDATE_COOLDOWN" or event == "BAG_UPDATE_COOLDOWN" then
        if not Fn.InCombat() then
            Events.ProcessTrinketQueue()
        end
        return
    end
end

local function RegisterAutoEvents()
    if not EV.frame or EV.autoEventsRegistered then
        return
    end
    EV.frame:RegisterEvent("PLAYER_MOUNT_DISPLAY_CHANGED")
    EV.frame:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
    EV.frame:RegisterEvent("MIRROR_TIMER_START")
    EV.frame:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED")
    EV.frame:RegisterEvent("PLAYER_TALENT_UPDATE")
    -- Player auras are UNIT_AURA via RegisterUnitEvent.
    -- Never RegisterEvent("UPDATE_AURA") — that Classic Era event does not exist here.
    pcall(EV.frame.RegisterUnitEvent, EV.frame, "UNIT_AURA", "player")
    EV.autoEventsRegistered = true
end

local function UnregisterAutoEvents()
    if not EV.frame or not EV.autoEventsRegistered then
        return
    end
    EV.frame:UnregisterEvent("PLAYER_MOUNT_DISPLAY_CHANGED")
    EV.frame:UnregisterEvent("UPDATE_SHAPESHIFT_FORM")
    EV.frame:UnregisterEvent("MIRROR_TIMER_START")
    EV.frame:UnregisterEvent("ACTIVE_TALENT_GROUP_CHANGED")
    EV.frame:UnregisterEvent("PLAYER_TALENT_UPDATE")
    EV.frame:UnregisterEvent("UNIT_AURA")
    EV.autoEventsRegistered = false
end

local function BindCoreBuses()
    if EV.coreBound then
        return
    end
    if Fn.Combat then
        Fn.Combat()
    end
    if Fn.Zone then
        Fn.Zone()
    end
    if Fn.Inventory then
        Fn.Inventory()
    end
    if Fn.Spec then
        Fn.Spec()
    end
    if not Fn.RegisterCoreCallback then
        return
    end
    Fn.RegisterCoreCallback("CombatEnter", "XiusGearSet.Events", function()
        if EV.eventsOn then
            FireLegacy("combat_enter")
        end
    end)
    Fn.RegisterCoreCallback("CombatLeave", "XiusGearSet.Events", function()
        if EV.eventsOn then
            FireLegacy("combat_leave")
        end
        -- Delayed flush: DeferCombat runs immediately when lockdown is already
        -- clear, which re-entered equip mid-stack. Schedule past this event.
        if Engine.ScheduleDelayedFlush then
            Engine.ScheduleDelayedFlush(0.1)
        elseif Engine.FlushCombatQueue then
            Engine.FlushCombatQueue()
        end
        Events.ProcessTrinketQueue()
        -- Do not EvaluateContext here — that re-equipped sets after every fight.
    end)
    Fn.RegisterCoreCallback("Zone", "XiusGearSet.Events", function()
        if EV.eventsOn then
            Events.EvaluateContext("zone")
        end
    end)
    Fn.RegisterCoreCallback("Spec", "XiusGearSet.Events", function()
        -- SpecTracker also fires on tree/rating changes; only act on talent-group edges.
        ApplyTalentGroupSwap(false)
    end)
    -- Gear updates never trigger set automation — only manual-override detection
    -- and the optional trinket cooldown queue.
    Fn.RegisterCoreCallback("Gear", "XiusGearSet.Events", function()
        if Engine.IsAddonEquipping and Engine.IsAddonEquipping() then
            if EV.wantTrinket and not Fn.InCombat() then
                Engine.BeginEquipPass()
                Events.ProcessTrinketQueue()
                Engine.EndEquipPass()
            end
            return
        end
        Events.OnManualGearChange()
        if EV.wantTrinket and not Fn.InCombat() then
            Events.ProcessTrinketQueue()
        end
    end)
    EV.coreBound = true
end

function Events.NotifyUI()
    if ns.SlotFlyout and ns.SlotFlyout.RefreshAutoPopover then
        ns.SlotFlyout.RefreshAutoPopover()
    end
    if ns.Options and ns.Options.RefreshIfOpen then
        ns.Options.RefreshIfOpen()
    end
end

function Events.Refresh()
    local db = DB()
    local masterOn = db and db.enabled ~= false
    local eventsOn = masterOn and db.eventsEnabled ~= false
    EV.eventsOn = eventsOn and true or false
    BindCoreBuses()
    if eventsOn then
        RegisterAutoEvents()
        if CleanSetName(Events.GetAuto("swimming")) then
            StartSwimTicker()
        else
            StopSwimTicker()
        end
    else
        UnregisterAutoEvents()
        StopSwimTicker()
        ClearAutoState()
    end

    local wantTrinket = masterOn and db and db.trinketQueueEnabled ~= false and QueueHasItems()
    EV.wantTrinket = wantTrinket and true or false
    if wantTrinket then
        RegisterCooldownEvents()
        if not EV.trinketTicker then
            StartTrinketTicker()
        end
    else
        UnregisterCooldownEvents()
        StopTrinketTicker()
    end
end

function Events.OnLogin()
    EV.wasMounted = SafeMounted()
    EV.wasSwimming = SafeSwimming()
    EV.lastStance = SafeStance()
    EV.lastSpecIndex = SpecIndex()
    EV.lastZoneKind = ZoneKind()
    if Engine.ClearManualOverride then
        Engine.ClearManualOverride()
    else
        State.manualOverride = false
        State.isDirty = false
    end

    EV.frame = CreateFrame("Frame")
    EV.frame:SetScript("OnEvent", OnEvent)

    Events.Refresh()
    if EV.eventsOn then
        Events.EvaluateContext("login", true)
    end
end

function Events.SetRule(trigger, setName)
    local db = DB()
    if not db then
        return
    end
    db.eventRules = db.eventRules or {}
    if not setName or setName == "" or setName == "None" then
        db.eventRules[trigger] = nil
    else
        db.eventRules[trigger] = setName
    end
end

function Events.GetRule(trigger)
    local rules = Rules()
    return rules[trigger]
end
