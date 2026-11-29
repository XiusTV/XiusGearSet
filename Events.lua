--[[
    Xius Gear Set — Events
    Automatic set swaps on combat/mount/zone/stance + trinket cooldown queue.
    No idle OnUpdate polling.
]]

local addonName, ns = ...

local pairs = pairs
local ipairs = ipairs
local type = type
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local wipe = wipe or function(t)
    for k in pairs(t) do
        t[k] = nil
    end
    return t
end
local CreateFrame = CreateFrame
local GetTime = GetTime

local State = ns.State
local Const = ns.Const
local Fn = ns.Fn
local Engine = ns.Engine
local Events = ns.Events

Events.TRIGGERS = {
    { id = "combat_enter", label = "Enter Combat", tip = "Equip this set when combat starts." },
    { id = "combat_leave", label = "Leave Combat", tip = "Equip this set when combat ends." },
    { id = "mount_on", label = "Mount", tip = "Equip when you mount (e.g. riding trinket)." },
    { id = "mount_off", label = "Dismount", tip = "Equip when you dismount." },
    { id = "instance", label = "Enter Instance", tip = "Equip when entering a dungeon or raid." },
    { id = "battleground", label = "Enter Battleground", tip = "Equip when entering a battleground." },
    { id = "arena", label = "Enter Arena", tip = "Equip when entering an arena." },
    { id = "swimming", label = "Start Swimming", tip = "Equip when a swim timer begins." },
    { id = "stance", label = "Stance / Form Change", tip = "Equip on shapeshift or stance change." },
}

local wasMounted = false
local lastStance = nil
local busyUntil = 0
local trinketTicker

local function DB()
    return State.db
end

local function Rules()
    local db = DB()
    return db and db.eventRules or {}
end

local function CanFire()
    local db = DB()
    if not db or db.enabled == false or db.eventsEnabled == false then
        return false
    end
    if GetTime() < busyUntil then
        return false
    end
    return true
end

local function Fire(trigger)
    if not CanFire() then
        return
    end
    local setName = Rules()[trigger]
    if type(setName) ~= "string" or setName == "" then
        return
    end
    if not Engine.GetSetID(setName) then
        return
    end
    busyUntil = GetTime() + 0.35
    Engine.EquipSet(setName)
end

---------------------------------------------------------------------------
-- Zone helpers
---------------------------------------------------------------------------

local function ZoneKind()
    local inInstance, instanceType
    if IsInInstance then
        local ok, a, b = pcall(IsInInstance)
        if ok then
            inInstance, instanceType = a, b
        end
    end
    if not inInstance then
        return "world"
    end
    instanceType = instanceType or ""
    if instanceType == "pvp" then
        return "battleground"
    end
    if instanceType == "arena" then
        return "arena"
    end
    if instanceType == "party" or instanceType == "raid" or instanceType == "scenario" then
        return "instance"
    end
    return "world"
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

local function NextReadyTrinket(slot, excludeID)
    local list = QueueList(slot)
    if type(list) ~= "table" then
        return nil
    end
    for i = 1, #list do
        local id = tonumber(list[i])
        if id and id > 0 and id ~= excludeID and Engine.IsTrinketReady(id) then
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
    for _, slot in ipairs({ 13, 14 }) do
        if SlotQueueEnabled(slot) then
            local worn = GetInventoryItemID and GetInventoryItemID("player", slot)
            local start, duration = Engine.GetInventoryCooldown(slot)
            local onCD = start and duration and duration > 1.5 and (GetTime() - start) < duration
            if onCD and worn then
                local nextID = NextReadyTrinket(slot, worn)
                if nextID then
                    Engine.EquipItemByID(nextID, slot)
                end
            end
        end
    end
end

local function StartTrinketTicker()
    if trinketTicker or not C_Timer or not C_Timer.NewTicker then
        return
    end
    trinketTicker = C_Timer.NewTicker(0.75, function()
        local db = DB()
        if not db or db.trinketQueueEnabled == false or db.enabled == false then
            return
        end
        if Fn.InCombat() then
            return
        end
        Events.ProcessTrinketQueue()
    end)
end

local function StopTrinketTicker()
    if trinketTicker then
        trinketTicker:Cancel()
        trinketTicker = nil
    end
end

---------------------------------------------------------------------------
-- Event frame
---------------------------------------------------------------------------

local frame

local function OnEvent(_, event, ...)
    if event == "PLAYER_REGEN_DISABLED" then
        Fire("combat_enter")
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        Fire("combat_leave")
        if Engine.FlushCombatQueue then
            Engine.FlushCombatQueue()
        end
        Events.ProcessTrinketQueue()
        return
    end
    if event == "PLAYER_MOUNT_DISPLAY_CHANGED" or event == "UPDATE_SHAPESHIFT_FORM" then
        -- Mount check shared with form event for clients that only fire one.
        local mounted = false
        if IsMounted then
            local ok, m = pcall(IsMounted)
            mounted = ok and m and true or false
        end
        if event == "PLAYER_MOUNT_DISPLAY_CHANGED" or mounted ~= wasMounted then
            if mounted and not wasMounted then
                Fire("mount_on")
            elseif (not mounted) and wasMounted then
                Fire("mount_off")
            end
            wasMounted = mounted
        end
        if event == "UPDATE_SHAPESHIFT_FORM" then
            local form = GetShapeshiftForm and GetShapeshiftForm() or 0
            if form ~= lastStance then
                lastStance = form
                Fire("stance")
            end
        end
        return
    end
    if event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_ENTERING_WORLD" then
        local kind = ZoneKind()
        if kind == "battleground" then
            Fire("battleground")
        elseif kind == "arena" then
            Fire("arena")
        elseif kind == "instance" then
            Fire("instance")
        end
        return
    end
    if event == "MIRROR_TIMER_START" then
        local timer = ...
        if timer == "BREATH" then
            Fire("swimming")
        end
        return
    end
    if event == "SPELL_UPDATE_COOLDOWN" or event == "BAG_UPDATE_COOLDOWN" or event == "PLAYER_EQUIPMENT_CHANGED" then
        if not Fn.InCombat() then
            Events.ProcessTrinketQueue()
        end
        return
    end
end

function Events.Refresh()
    local db = DB()
    if db and db.trinketQueueEnabled ~= false and db.enabled ~= false then
        StartTrinketTicker()
    else
        StopTrinketTicker()
    end
end

function Events.OnLogin()
    if IsMounted then
        local ok, m = pcall(IsMounted)
        wasMounted = ok and m and true or false
    end
    if GetShapeshiftForm then
        lastStance = GetShapeshiftForm() or 0
    end

    frame = CreateFrame("Frame")
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:RegisterEvent("PLAYER_MOUNT_DISPLAY_CHANGED")
    frame:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
    frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("MIRROR_TIMER_START")
    frame:RegisterEvent("SPELL_UPDATE_COOLDOWN")
    frame:RegisterEvent("BAG_UPDATE_COOLDOWN")
    frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    frame:SetScript("OnEvent", OnEvent)

    Events.Refresh()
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
