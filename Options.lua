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
    { id = "events", text = "Automation", width = 100 },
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

function Options.RefreshIfOpen()
    local Lib = SettingsLib()
    if not Lib or not Lib.frame or not Lib.frame:IsShown() then
        return
    end
    if Lib.page ~= "GearSet" then
        return
    end
    RefreshPage()
end

local function SetNamesItems()
    local items = { { value = "", text = "<None>" } }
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
    end, "Compact set dropdown + Save / New / Delete / Auto bar flush under CharacterFrame.")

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
        Apply()
    end, "Shows an Unequip button at the end of each flyout when the slot is filled.")

    api:AddCheckbox("Show gear sets on item tooltips", function()
        return db.showItemTooltips ~= false
    end, function(value)
        db.showItemTooltips = value and true or false
        Apply()
    end, "Shows a gold/grey \"Gear Sets: ...\" line directly under the item name.")

    api:AddSection("Quick Bar")
    api:AddCheckbox("Show floating quick bar", function()
        return db.quickBarEnabled and true or false
    end, function(value)
        db.quickBarEnabled = value and true or false
        Apply()
    end, "Shows the movable mini bar: one Set Selector flyout plus optional trinket/weapon swap buttons. Off by default.")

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
    api:AddButtonGroup({
        {
            text = "New Set",
            width = 100,
            onClick = function()
                if Fn.InCombat() then
                    Fn.Print("Leave combat before creating a set.")
                    return
                end
                local charShown = CharacterFrame and CharacterFrame:IsShown()
                if not charShown then
                    if ToggleCharacter then
                        pcall(ToggleCharacter, "PaperDollFrame")
                    elseif CharacterFrame then
                        CharacterFrame:Show()
                    end
                end
                local open = function()
                    if ns.SlotFlyout and ns.SlotFlyout.ShowNewSetDialog then
                        ns.SlotFlyout.ShowNewSetDialog()
                    elseif ns.SlotFlyout and ns.SlotFlyout.OpenEditor then
                        ns.SlotFlyout.OpenEditor("new")
                    end
                end
                if C_Timer and C_Timer.After then
                    C_Timer.After(0.05, open)
                else
                    open()
                end
            end,
        },
        {
            text = "Edit Active",
            width = 100,
            onClick = function()
                local name = (Engine.GetActiveSetName and Engine.GetActiveSetName())
                    or (State and State.activeSetName)
                    or (State and State.currentSet)
                if not name or name == "" then
                    local sets = Engine.ListSets and Engine.ListSets() or {}
                    for i = 1, #sets do
                        if sets[i].equipped then
                            name = sets[i].name
                            break
                        end
                    end
                end
                if name and ns.SlotFlyout and ns.SlotFlyout.OpenSetIconPicker then
                    ns.SlotFlyout.OpenSetIconPicker(name)
                elseif name and ns.SlotFlyout and ns.SlotFlyout.OpenEditor then
                    ns.SlotFlyout.OpenEditor("update", name)
                else
                    Fn.Print("Select or equip a set first.")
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
        api:AddNote("No equipment sets yet. Open your character panel and click New on the Gear Set bar.")
    else
        api:AddNote("Order matches the Character panel set dropdown. Use the up/down arrows there to rearrange.")
        api:AddNote(function()
            local lines = {}
            local activeName = (Engine.GetActiveSetName and Engine.GetActiveSetName())
                or (State and (State.activeSetName or State.currentSet))
            for i = 1, #sets do
                local s = sets[i]
                local isActive = s.equipped or (activeName and activeName == s.name)
                local mark = isActive and " |cff66ff66(Active)|r" or ""
                local icon = ""
                if s.icon then
                    icon = "|T" .. tostring(s.icon) .. ":14:14:0:0|t "
                end
                lines[#lines + 1] = icon .. "|cffffd100" .. s.name .. "|r" .. mark
            end
            return table.concat(lines, "  ·  ")
        end)
    end
    api:AddNote("Unequip All (shirt + tabard kept) is in the Gear Set dropdown, or type /xgear unequip.")

    api:AddSection("Quick Bar")
    local defaultItems = { { value = "", text = "<Active Set>" } }
    do
        local sets = Engine.ListSets and Engine.ListSets() or {}
        for i = 1, #sets do
            defaultItems[#defaultItems + 1] = { value = sets[i].name, text = sets[i].name }
        end
    end
    api:AddDropdown("Default QuickBar Set", defaultItems, function()
        return db.quickBarDefaultSet or ""
    end, function(value)
        db.quickBarDefaultSet = (value and value ~= "") and value or ""
        Apply()
    end, "Shown on the Set Selector when no set is active. <Active Set> follows whatever you last equipped.")

    api:AddCheckbox("Show Trinket 1", function()
        return db.quickBarSlotTrinket1 ~= false
    end, function(value)
        db.quickBarSlotTrinket1 = value and true or false
        db.quickBarShowTrinkets = nil
        Apply()
    end, "Quick-swap button for Trinket slot 1 beside the Set Selector.")

    api:AddCheckbox("Show Trinket 2", function()
        return db.quickBarSlotTrinket2 ~= false
    end, function(value)
        db.quickBarSlotTrinket2 = value and true or false
        db.quickBarShowTrinkets = nil
        Apply()
    end, "Quick-swap button for Trinket slot 2 beside the Set Selector.")

    api:AddCheckbox("Show Main Hand", function()
        return db.quickBarSlotMainHand ~= false
    end, function(value)
        db.quickBarSlotMainHand = value and true or false
        db.quickBarShowTrinkets = nil
        Apply()
    end, "Quick-swap button for Main Hand beside the Set Selector.")

    api:AddCheckbox("Show Off Hand", function()
        return db.quickBarSlotOffHand ~= false
    end, function(value)
        db.quickBarSlotOffHand = value and true or false
        db.quickBarShowTrinkets = nil
        Apply()
    end, "Quick-swap button for Off Hand beside the Set Selector.")

    api:AddSection("Dual Spec Switcher")
    api:AddCheckbox("Show Dual Spec button on Quick Bar", function()
        return db.quickBarShowSpec ~= false
    end, function(value)
        db.quickBarShowSpec = value and true or false
        Apply()
    end, "Shows a spec switcher button with a hover flyout on the Quick Bar when Dual Specialization is unlocked.")

    db.specs = db.specs or { [1] = {}, [2] = {} }
    for idx = 1, 2 do
        local labelPrefix = (idx == 1) and "Primary Spec" or "Secondary Spec"
        api:AddEditBox(labelPrefix .. " Name", function()
            local entry = db.specs and db.specs[idx]
            return (entry and type(entry.name) == "string") and entry.name or ""
        end, function(value)
            local curIcon = db.specs and db.specs[idx] and db.specs[idx].icon or nil
            Fn.SetSpecConfig(idx, value, curIcon)
        end, "Custom display name for " .. labelPrefix .. ". Leave blank to use the default name.")

        api:AddEditBox(labelPrefix .. " Icon", function()
            local entry = db.specs and db.specs[idx]
            return (entry and entry.icon ~= nil) and tostring(entry.icon) or ""
        end, function(value)
            local curName = db.specs and db.specs[idx] and db.specs[idx].name or nil
            Fn.SetSpecConfig(idx, curName, value)
        end, "Texture path, icon name, or spell ID for " .. labelPrefix .. ". Leave blank to use your primary talent tree icon.")
    end

    api:AddButtonGroup({
        {
            text = "Pick Primary Icon",
            width = 124,
            onClick = function()
                if ns.QuickBar and ns.QuickBar.OpenSpecEditor then
                    ns.QuickBar.OpenSpecEditor(1)
                end
            end,
        },
        {
            text = "Pick Secondary Icon",
            width = 136,
            onClick = function()
                if ns.QuickBar and ns.QuickBar.OpenSpecEditor then
                    ns.QuickBar.OpenSpecEditor(2)
                end
            end,
        },
        {
            text = "Reset Specs",
            width = 96,
            onClick = function()
                Fn.ResetSpecConfig()
                RefreshPage()
            end,
        },
    })
end

local function BuildEvents(api, db)
    api:AddSection("Automation")
    api:AddCheckbox("Enable Automation", function()
        if Events.IsEnabled then
            return Events.IsEnabled()
        end
        return db.eventsEnabled ~= false
    end, function(value)
        if Events.SetEnabled then
            Events.SetEnabled(value and true or false)
        else
            db.eventsEnabled = value and true or false
        end
        Apply()
    end, "Master Auto-Swap toggle. Same control as the Auto button on the character Gear Set bar.")

    db.auto = db.auto or {}
    local setItems = SetNamesItems()
    local keys = Events.AUTO_KEYS or {
        { id = "mounted", label = "Mounted Set", tip = "Swap when mounting; restore previous set on dismount." },
        { id = "swimming", label = "Swimming Set", tip = "Swap in water; restore when leaving water." },
        { id = "dungeon", label = "Dungeon / Raid Set", tip = "Equip in dungeons and raids." },
        { id = "battleground", label = "Battleground / PvP Set", tip = "Equip in battlegrounds and arenas." },
        { id = "world", label = "Open World / City Set", tip = "Equip in open world and cities." },
    }
    for i = 1, #keys do
        local row = keys[i]
        api:AddDropdown(row.label, setItems, function()
            return Events.GetAuto and Events.GetAuto(row.id) or db.auto[row.id] or ""
        end, function(value)
            if Events.SetAuto then
                Events.SetAuto(row.id, value)
            else
                db.auto[row.id] = value or ""
            end
            Apply()
        end, row.tip)
    end

    api:AddSection("Combat & Stance (optional)")
    db.eventRules = db.eventRules or {}
    for i = 1, #(Events.TRIGGERS or {}) do
        local t = Events.TRIGGERS[i]
        api:AddDropdown(t.label, setItems, function()
            return db.eventRules[t.id] or ""
        end, function(value)
            Events.SetRule(t.id, value)
            Apply()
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
        Apply()
    end, "Auto-rotate Trinket0Slot.")

    api:AddCheckbox("Queue Trinket slot 2 (bottom)", function()
        return db.trinketQueueEnabledSlots[14] ~= false
    end, function(value)
        db.trinketQueueEnabledSlots[14] = value and true or false
        Apply()
    end, "Auto-rotate Trinket1Slot.")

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
                local okNm, nm = pcall(C_Item.GetItemNameByID, id)
                if okNm and not Fn.IsSecret(nm) and type(nm) == "string" and nm ~= "" then
                    name = nm
                end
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
                local id
                if GetInventoryItemID then
                    local ok, v = pcall(GetInventoryItemID, "player", 13)
                    if ok and v and not Fn.IsSecret(v) then
                        id = v
                    end
                end
                if id then
                    db.trinketQueue[13] = db.trinketQueue[13] or {}
                    for i = 1, #db.trinketQueue[13] do
                        if db.trinketQueue[13][i] == id then
                            Fn.Print("Already in Trinket 1 queue.")
                            Apply()
                            RefreshPage()
                            return
                        end
                    end
                    db.trinketQueue[13][#db.trinketQueue[13] + 1] = id
                    Fn.Print("Added to Trinket 1 queue.")
                    Apply()
                    RefreshPage()
                end
            end,
        },
        {
            text = "Clear T1",
            width = 80,
            onClick = function()
                db.trinketQueue[13] = {}
                Apply()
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
                local id
                if GetInventoryItemID then
                    local ok, v = pcall(GetInventoryItemID, "player", 14)
                    if ok and v and not Fn.IsSecret(v) then
                        id = v
                    end
                end
                if id then
                    db.trinketQueue[14] = db.trinketQueue[14] or {}
                    for i = 1, #db.trinketQueue[14] do
                        if db.trinketQueue[14][i] == id then
                            Fn.Print("Already in Trinket 2 queue.")
                            Apply()
                            RefreshPage()
                            return
                        end
                    end
                    db.trinketQueue[14][#db.trinketQueue[14] + 1] = id
                    Fn.Print("Added to Trinket 2 queue.")
                    Apply()
                    RefreshPage()
                end
            end,
        },
        {
            text = "Clear T2",
            width = 80,
            onClick = function()
                db.trinketQueue[14] = {}
                Apply()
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
        if _G.XiusCore and _G.XiusCore.GuardBackdrop then
            _G.XiusCore:GuardBackdrop(f)
        end
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 14,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(0.10, 0.09, 0.08, 0.95)
        f:SetBackdropBorderColor(0.55, 0.45, 0.30, 1)
    end
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -14)
    title:SetTextColor(1, 0.82, 0)
    title:SetText("Xius Gear Set")
    local note = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    note:SetPoint("TOP", 0, -48)
    note:SetWidth(300)
    note:SetWordWrap(true)
    note:SetText("Enable XiusCore for the full settings panel.\n\nSlash: /xgear   Macro: /xgear equip SetName")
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
        local core = _G.XiusCore or _G.XiusUI
        if core and core.OpenOptions then
            core:OpenOptions("GearSet", subTab)
            return
        end
        local Lib = SettingsLib()
        if Lib and Lib.OpenModule then
            Lib:OpenModule("GearSet", subTab)
            return
        end
    end
    if Fn.InCombat and Fn.InCombat() then
        Fn.Print("Options open after combat.")
        return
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
waiter:SetScript("OnEvent", function(self, _, name)
    if name == "XiusCore" or name == addonName then
        if CoreLoaded() then
            Options.Setup()
            if Options.ready then
                self:UnregisterEvent("ADDON_LOADED")
            end
        end
    end
end)
