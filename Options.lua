--[[
    Xius Gear Set — Options
    XiusCore (XiusUISettingsLib) registration with General / Sets & Slots / Auto-Events tabs.
]]

local addonName, ns = ...

local pairs = pairs
local ipairs = ipairs
local type = type
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local CreateFrame = CreateFrame
local UIParent = UIParent

local State = ns.State
local Const = ns.Const
local Fn = ns.Fn
local Engine = ns.Engine
local Events = ns.Events
local Options = ns.Options

local SUB_TABS = {
    { id = "general", text = "General", width = 90 },
    { id = "sets", text = "Sets & Slots", width = 110 },
    { id = "events", text = "Auto-Events & Trinkets", width = 160 },
}

local fallbackFrame

local function DB()
    return State.db or ns.db
end

local function SettingsLib()
    return _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
end

local function CoreLoaded()
    if _G.XiusCore and _G.XiusCore.isCore then
        return true
    end
    if SettingsLib() then
        return true
    end
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "XiusCore")
        if ok and loaded then
            return true
        end
    end
    return false
end

local function Apply()
    Fn.ApplyLive()
end

local function RefreshPage()
    local Lib = SettingsLib()
    local function Go()
        if Lib and Lib.ShowPage and Lib.page == "GearSet" and Lib.frame and Lib.frame:IsShown() then
            Lib:ShowPage("GearSet", true)
        elseif Lib and Lib.RefreshPage then
            Lib:RefreshPage()
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, Go)
    else
        Go()
    end
end

local function SetNamesItems()
    local items = { { value = "", text = "None" } }
    local sets = Engine.ListSets and Engine.ListSets() or {}
    for i = 1, #sets do
        items[#items + 1] = { value = sets[i].name, text = sets[i].name }
    end
    return items
end

---------------------------------------------------------------------------
-- Tabs
---------------------------------------------------------------------------

local function BuildGeneral(api, db)
    api:AddSection("Enable")
    api:AddCheckbox("Enable Xius Gear Set", function()
        return db.enabled ~= false
    end, function(value)
        db.enabled = value and true or false
        Apply()
    end, "Master switch for the set strip, flyouts, quick bar, and auto events.")

    api:AddSection("Character Sheet")
    api:AddCheckbox("Show set bar under character panel", function()
        return db.showSetStrip ~= false
    end, function(value)
        db.showSetStrip = value and true or false
        Apply()
    end, "Compact set dropdown + Save / New / Delete bar flush under CharacterFrame (no overlap with level text or model).")

    api:AddCheckbox("Enable slot flyouts", function()
        return db.flyoutEnabled ~= false
    end, function(value)
        db.flyoutEnabled = value and true or false
        Apply()
    end, "Hover an equipment slot on the character sheet to open a bag-item flyout.")

    api:AddCheckbox("Require Alt key on hover", function()
        return db.flyoutOnAlt and true or false
    end, function(value)
        db.flyoutOnAlt = value and true or false
        Apply()
    end, "When enabled, hold Alt while hovering a slot to open the flyout. Default is off (plain mouseover opens it).")

    api:AddDropdown("Flyout orientation", {
        { value = "HORIZONTAL", text = "Horizontal" },
        { value = "VERTICAL", text = "Vertical" },
    }, function()
        return db.flyoutOrient or "HORIZONTAL"
    end, function(value)
        db.flyoutOrient = value
        Apply()
    end, "Layout of bag items in the slot flyout.")

    api:AddCheckbox("Allow unequip option", function()
        return db.allowUnequip ~= false
    end, function(value)
        db.allowUnequip = value and true or false
    end, "Shows an Unequip button at the end of each flyout when the slot is filled.")

    api:AddCheckbox("Show gear sets on item tooltips", function()
        return db.showItemTooltips ~= false
    end, function(value)
        db.showItemTooltips = value and true or false
    end, "Appends a gold/grey \"Gear Sets: ...\" line to item tooltips.")

    api:AddSection("Quick Bar")
    api:AddCheckbox("Show floating quick bar", function()
        return db.quickBarEnabled ~= false
    end, function(value)
        db.quickBarEnabled = value and true or false
        Apply()
    end, "Movable mini bar with set and trinket/weapon swap buttons.")

    api:AddCheckbox("Lock quick bar", function()
        if ns.QuickBar and ns.QuickBar.IsLocked then
            return ns.QuickBar.IsLocked()
        end
        return db.barLocked and true or false
    end, function(value)
        if ns.QuickBar and ns.QuickBar.SetLocked then
            ns.QuickBar.SetLocked(value and true or false, true)
        else
            db.barLocked = value and true or false
            db.quickBarLocked = nil
            Apply()
        end
    end, "Prevents dragging. Right-click the bar to toggle, or use XiusCore Unlock Frames.")

    api:AddCheckbox("Show trinket & weapon buttons", function()
        return db.quickBarShowTrinkets ~= false
    end, function(value)
        db.quickBarShowTrinkets = value and true or false
        Apply()
    end, "Adds Trinket and weapon slots beside the set buttons.")

    api:AddSlider("Quick bar scale", 0.6, 1.6, 0.05, function()
        return tonumber(db.quickBarScale) or 1
    end, function(value)
        db.quickBarScale = value
        Apply()
    end, "Size of the floating quick bar.")

    api:AddSlider("Quick bar opacity", 0.3, 1, 0.05, function()
        return tonumber(db.quickBarAlpha) or 1
    end, function(value)
        db.quickBarAlpha = value
        Apply()
    end, "Transparency of the floating quick bar.")

    api:AddSection("Reset")
    api:AddButtonRow("Restore defaults", "Reset All", function()
        Fn.ResetAll()
        RefreshPage()
        Apply()
    end, "Restores all Xius Gear Set options for this character.")
end

local function BuildSets(api, db)
    api:AddSection("Equipment Sets")
    api:AddNote("Sets use Blizzard's C_EquipmentSet API and sync across the default equipment manager. Create or update sets from the character sheet strip, or here.")

    api:AddButtonGroup({
        {
            text = "New Set",
            width = 100,
            onClick = function()
                if ns.SlotFlyout and ns.SlotFlyout.OpenEditor then
                    ns.SlotFlyout.OpenEditor("new")
                end
            end,
        },
        {
            text = "Refresh",
            width = 90,
            onClick = function()
                Apply()
                RefreshPage()
            end,
        },
    })

    local sets = Engine.ListSets and Engine.ListSets() or {}
    if #sets == 0 then
        api:AddNote("No equipment sets yet. Open your character panel and click New, or use the button above.")
    else
        api:AddNote(function()
            local lines = {}
            for i = 1, #sets do
                local s = sets[i]
                local mark = s.equipped and " |cff66ff66(equipped)|r" or ""
                lines[#lines + 1] = "|cffffd100" .. s.name .. "|r" .. mark
            end
            return table.concat(lines, "  ·  ")
        end)
    end

    api:AddSection("Quick Bar Sets")
    api:AddNote("Pick up to 6 sets to pin on the floating quick bar. Leave empty to auto-show the first sets.")

    db.quickBarSets = db.quickBarSets or {}
    for slot = 1, 6 do
        api:AddDropdown("Quick slot " .. slot, SetNamesItems(), function()
            return db.quickBarSets[slot] or ""
        end, function(value)
            if not value or value == "" then
                db.quickBarSets[slot] = nil
            else
                db.quickBarSets[slot] = value
            end
            Apply()
        end, "Pinned set button " .. slot .. " on the quick bar.")
    end

    api:AddSection("Macros")
    api:AddNote("/xgs equip SetName — equip a set from a macro. /xgs — open these settings.")
end

local function BuildEvents(api, db)
    api:AddSection("Automatic Swaps")
    api:AddCheckbox("Enable event-triggered swaps", function()
        return db.eventsEnabled ~= false
    end, function(value)
        db.eventsEnabled = value and true or false
        Apply()
    end, "Switches gear sets on combat, mount, zone, swimming, and stance changes.")

    db.eventRules = db.eventRules or {}
    local setItems = SetNamesItems()
    for i = 1, #Events.TRIGGERS do
        local t = Events.TRIGGERS[i]
        api:AddDropdown(t.label, setItems, function()
            return db.eventRules[t.id] or ""
        end, function(value)
            Events.SetRule(t.id, value)
        end, t.tip)
    end

    api:AddSection("Trinket Auto-Queue")
    api:AddCheckbox("Enable trinket queue", function()
        return db.trinketQueueEnabled ~= false
    end, function(value)
        db.trinketQueueEnabled = value and true or false
        Apply()
    end, "Out of combat, rotate the next ready queued trinket into a slot when the equipped one goes on cooldown.")

    db.trinketQueueEnabledSlots = db.trinketQueueEnabledSlots or { [13] = true, [14] = true }
    api:AddCheckbox("Queue Trinket slot 1 (top)", function()
        return db.trinketQueueEnabledSlots[13] ~= false
    end, function(value)
        db.trinketQueueEnabledSlots[13] = value and true or false
    end, "Auto-rotate Trinket0Slot.")

    api:AddCheckbox("Queue Trinket slot 2 (bottom)", function()
        return db.trinketQueueEnabledSlots[14] ~= false
    end, function(value)
        db.trinketQueueEnabledSlots[14] = value and true or false
    end, "Auto-rotate Trinket1Slot.")

    api:AddNote("Build each slot's rotation from the character sheet flyout: equip candidates into the slot, then use Save on a dedicated \"queue\" note — or list item IDs below. Queues store item IDs found in your bags.")

    db.trinketQueue = db.trinketQueue or { [13] = {}, [14] = {} }

    local function QueueNote(slot)
        local list = db.trinketQueue[slot] or {}
        if #list == 0 then
            return "Slot " .. slot .. ": (empty — equip trinkets and click Add Worn below)"
        end
        local parts = {}
        for i = 1, #list do
            local id = list[i]
            local name = tostring(id)
            if C_Item and C_Item.GetItemNameByID then
                name = C_Item.GetItemNameByID(id) or name
            end
            parts[#parts + 1] = name
        end
        return "Slot " .. slot .. ": " .. table.concat(parts, ", ")
    end

    api:AddNote(function()
        return QueueNote(13)
    end)
    api:AddButtonGroup({
        {
            text = "Add Worn T1",
            width = 110,
            onClick = function()
                local id = GetInventoryItemID and GetInventoryItemID("player", 13)
                if id then
                    db.trinketQueue[13] = db.trinketQueue[13] or {}
                    for i = 1, #db.trinketQueue[13] do
                        if db.trinketQueue[13][i] == id then
                            Fn.Print("Already in Trinket 1 queue.")
                            RefreshPage()
                            return
                        end
                    end
                    db.trinketQueue[13][#db.trinketQueue[13] + 1] = id
                    Fn.Print("Added to Trinket 1 queue.")
                    RefreshPage()
                end
            end,
        },
        {
            text = "Clear T1",
            width = 80,
            onClick = function()
                db.trinketQueue[13] = {}
                RefreshPage()
            end,
        },
    })

    api:AddNote(function()
        return QueueNote(14)
    end)
    api:AddButtonGroup({
        {
            text = "Add Worn T2",
            width = 110,
            onClick = function()
                local id = GetInventoryItemID and GetInventoryItemID("player", 14)
                if id then
                    db.trinketQueue[14] = db.trinketQueue[14] or {}
                    for i = 1, #db.trinketQueue[14] do
                        if db.trinketQueue[14][i] == id then
                            Fn.Print("Already in Trinket 2 queue.")
                            RefreshPage()
                            return
                        end
                    end
                    db.trinketQueue[14][#db.trinketQueue[14] + 1] = id
                    Fn.Print("Added to Trinket 2 queue.")
                    RefreshPage()
                end
            end,
        },
        {
            text = "Clear T2",
            width = 80,
            onClick = function()
                db.trinketQueue[14] = {}
                RefreshPage()
            end,
        },
    })
end

---------------------------------------------------------------------------
-- Registration
---------------------------------------------------------------------------

function Options.Setup()
    if Options.ready then
        return
    end
    local Lib = SettingsLib()
    if not Lib or not Lib.RegisterModule then
        return
    end
    Lib:RegisterModule({
        id = "GearSet",
        title = "Xius Gear Set",
        menuTitle = "Gear Set",
        group = "Utilities & System",
        order = 55,
        hidePageTitle = true,
        activeSubTab = "general",
        subTabs = SUB_TABS,
        defaults = Const.DEFAULTS,
        getDB = function()
            return DB()
        end,
        onResetDefaults = function()
            Fn.ResetAll()
            Apply()
        end,
        onUnlock = function(unlocked)
            if ns.QuickBar and ns.QuickBar.SetLocked then
                ns.QuickBar.SetLocked(not unlocked, true)
            else
                local db = DB()
                if db then
                    db.barLocked = not unlocked
                    db.quickBarLocked = nil
                    Apply()
                end
            end
        end,
        onUnlockFrames = function()
            if ns.QuickBar and ns.QuickBar.SetLocked then
                ns.QuickBar.SetLocked(false, true)
            end
        end,
        buildContent = function(host, api, spec, subTab)
            local db = DB()
            if not db then
                api:AddNote("Xius Gear Set is still loading.")
                return
            end
            local tab = subTab or (spec and spec.activeSubTab) or "general"
            if tab == "sets" then
                BuildSets(api, db)
            elseif tab == "events" then
                BuildEvents(api, db)
            else
                BuildGeneral(api, db)
            end
        end,
    })
    Options.ready = true
end

local function EnsureFallback()
    if fallbackFrame then
        return fallbackFrame
    end
    local f = CreateFrame("Frame", "XiusGearSetFallbackOptions", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(360, 200)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = Const.WHITE,
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 14,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(0.07, 0.06, 0.06, 0.92)
        f:SetBackdropBorderColor(Const.GOLD[1], Const.GOLD[2], Const.GOLD[3], 1)
    end
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -14)
    title:SetTextColor(Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
    title:SetText("Xius Gear Set")
    local note = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    note:SetPoint("TOP", 0, -48)
    note:SetWidth(300)
    note:SetWordWrap(true)
    note:SetText("Enable XiusCore for the full settings panel.\n\nSlash: /xgs   Macro: /xgs equip SetName")
    local close = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    close:SetSize(80, 22)
    close:SetPoint("BOTTOM", 0, 16)
    close:SetText("Close")
    close:SetScript("OnClick", function()
        f:Hide()
    end)
    if UISpecialFrames then
        UISpecialFrames[#UISpecialFrames + 1] = "XiusGearSetFallbackOptions"
    end
    fallbackFrame = f
    return f
end

function Options.Open(subTab)
    if CoreLoaded() then
        if not Options.ready then
            Options.Setup()
        end
        local Lib = SettingsLib()
        if Lib and Lib.OpenModule then
            Lib:OpenModule("GearSet", subTab)
            return
        end
    end
    EnsureFallback():Show()
end

function Options.OnLoaded()
    if CoreLoaded() then
        Options.Setup()
    end
end

local waiter = CreateFrame("Frame")
waiter:RegisterEvent("ADDON_LOADED")
waiter:SetScript("OnEvent", function(_, _, name)
    if name == "XiusCore" or name == addonName then
        if CoreLoaded() then
            Options.Setup()
        end
    end
end)
