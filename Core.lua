--[[
    Xius Gear Set â€” Core
    Namespace, defaults, per-character DB, slash commands, boot.
    Modern / Forever API.
]]

local addonName, ns = ...

local pairs = pairs
local type = type
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local lower = string.lower
local format = string.format
local gsub = string.gsub
local CreateFrame = CreateFrame

ns.State = ns.State or {}
ns.UI = ns.UI or {}
ns.Const = ns.Const or {}
ns.Fn = ns.Fn or {}
ns.Engine = ns.Engine or {}
ns.Options = ns.Options or {}
ns.Events = ns.Events or {}
ns.QuickBar = ns.QuickBar or {}
ns.SlotFlyout = ns.SlotFlyout or {}
ns.Svc = ns.Svc or {}

local State = ns.State
local Const = ns.Const
local Fn = ns.Fn
local Svc = ns.Svc

Const.ADDON = addonName
Const.TITLE = "Xius Gear Set"
Const.VERSION = "1.4.0"
Const.DB_VERSION = 1
Const.WHITE = "Interface\\Buttons\\WHITE8X8"
Const.GOLD = { 1, 209 / 255, 0 }
Const.MUTED = { 0.55, 0.56, 0.60 }
Const.CHARCOAL = { 0.07, 0.06, 0.06 }
Const.BORDER = { 0.55, 0.42, 0.12 }
Const.QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

-- Inventory slot map (Retail / Forever equipment manager indices).
Const.SLOTS = {
    { id = 1,  name = "HeadSlot",         label = "Head",        inv = "INVTYPE_HEAD" },
    { id = 2,  name = "NeckSlot",         label = "Neck",        inv = "INVTYPE_NECK" },
    { id = 3,  name = "ShoulderSlot",     label = "Shoulder",    inv = "INVTYPE_SHOULDER" },
    { id = 4,  name = "ShirtSlot",        label = "Shirt",       inv = "INVTYPE_BODY" },
    { id = 5,  name = "ChestSlot",        label = "Chest",       inv = "INVTYPE_CHEST" },
    { id = 6,  name = "WaistSlot",        label = "Waist",       inv = "INVTYPE_WAIST" },
    { id = 7,  name = "LegsSlot",         label = "Legs",        inv = "INVTYPE_LEGS" },
    { id = 8,  name = "FeetSlot",         label = "Feet",        inv = "INVTYPE_FEET" },
    { id = 9,  name = "WristSlot",        label = "Wrist",       inv = "INVTYPE_WRIST" },
    { id = 10, name = "HandsSlot",        label = "Hands",       inv = "INVTYPE_HAND" },
    { id = 11, name = "Finger0Slot",      label = "Finger 1",    inv = "INVTYPE_FINGER" },
    { id = 12, name = "Finger1Slot",      label = "Finger 2",    inv = "INVTYPE_FINGER" },
    { id = 13, name = "Trinket0Slot",     label = "Trinket 1",   inv = "INVTYPE_TRINKET" },
    { id = 14, name = "Trinket1Slot",     label = "Trinket 2",   inv = "INVTYPE_TRINKET" },
    { id = 15, name = "BackSlot",         label = "Back",        inv = "INVTYPE_CLOAK" },
    { id = 16, name = "MainHandSlot",     label = "Main Hand",   inv = "INVTYPE_WEAPONMAINHAND", combat = true },
    { id = 17, name = "SecondaryHandSlot",label = "Off Hand",    inv = "INVTYPE_WEAPONOFFHAND", combat = true },
    { id = 18, name = "RangedSlot",       label = "Ranged",      inv = "INVTYPE_RANGED", combat = true },
    { id = 19, name = "TabardSlot",       label = "Tabard",      inv = "INVTYPE_TABARD" },
}

Const.SLOT_BY_ID = {}
Const.COMBAT_SLOTS = {}
for i = 1, #Const.SLOTS do
    local s = Const.SLOTS[i]
    Const.SLOT_BY_ID[s.id] = s
    if s.combat then
        Const.COMBAT_SLOTS[s.id] = true
    end
end

Const.INV_TO_SLOTS = {
    INVTYPE_HEAD = { 1 },
    INVTYPE_NECK = { 2 },
    INVTYPE_SHOULDER = { 3 },
    INVTYPE_BODY = { 4 },
    INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 },
    INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 },
    INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 },
    INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_SHIELD = { 17 },
    INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 18 },
    INVTYPE_THROWN = { 18 },
    INVTYPE_RANGEDRIGHT = { 18 },
    INVTYPE_RELIC = { 18 },
    INVTYPE_TABARD = { 19 },
}

Const.SET_ICONS = {
    "Interface\\Icons\\INV_Chest_Plate06",
    "Interface\\Icons\\INV_Misc_Gear_08",
    "Interface\\Icons\\Ability_Warrior_DefensiveStance",
    "Interface\\Icons\\Ability_Warrior_OffensiveStance",
    "Interface\\Icons\\Ability_Racial_Avatar",
    "Interface\\Icons\\Ability_DualWield",
    "Interface\\Icons\\Spell_Nature_Swiftness",
    "Interface\\Icons\\Ability_Mount_RidingHorse",
    "Interface\\Icons\\Ability_Hunter_Pet_Bear",
    "Interface\\Icons\\Ability_Druid_CatForm",
    "Interface\\Icons\\Spell_Nature_Regeneration",
    "Interface\\Icons\\INV_Misc_Bag_10",
    "Interface\\Icons\\Spell_Holy_SealOfMight",
    "Interface\\Icons\\Ability_ThunderBolt",
    "Interface\\Icons\\INV_Jewelry_TrinketPVP_01",
    "Interface\\Icons\\INV_Jewelry_TrinketPVP_02",
    "Interface\\Icons\\Spell_Shadow_ShadowWordPain",
    "Interface\\Icons\\Spell_Fire_Fireball02",
    "Interface\\Icons\\Spell_Frost_FrostBolt02",
    "Interface\\Icons\\Spell_Nature_StarFall",
    "Interface\\Icons\\INV_Sword_27",
    "Interface\\Icons\\INV_Shield_06",
    "Interface\\Icons\\INV_Weapon_Bow_07",
    "Interface\\Icons\\INV_Misc_QuestionMark",
}

Const.DEFAULTS = {
    dbVersion = 1,
    enabled = true,
    showSetStrip = true,
    flyoutEnabled = true,
    flyoutOnAlt = false, -- plain hover opens flyout; Alt required only when enabled
    flyoutOrient = "HORIZONTAL",
    allowUnequip = true,
    showItemTooltips = true,
    showHitScore = true,
    quickBarEnabled = false,
    barLocked = false,
    quickBarScale = 1,
    quickBarAlpha = 1,
    quickBarSets = {}, -- legacy; unused (kept for migration only)
    quickBarDefaultSet = "", -- "" = follow Active Set; else pinned fallback when no set active
    quickBarShowTrinkets = true, -- legacy master toggle (migrates into per-slot flags)
    quickBarSlotTrinket1 = true,
    quickBarSlotTrinket2 = true,
    quickBarSlotMainHand = true,
    quickBarSlotOffHand = true,
    quickBarShowSpec = true,
    specs = {
        [1] = { name = nil, icon = nil },
        [2] = { name = nil, icon = nil },
    },
    eventsEnabled = true,
    eventRules = {},
    -- Compact automation rules (per-character). Empty string = <None>.
    auto = {
        mounted = "",
        swimming = "",
        dungeon = "",
        battleground = "",
        world = "",
        specByIndex = {},
    },
    trinketQueueEnabled = true,
    trinketQueue = { [13] = {}, [14] = {} },
    trinketQueueEnabledSlots = { [13] = true, [14] = true },
    setMeta = {},
    setOrder = {}, -- custom display order for equipment set names
    stripPoint = nil,
    quickBarPoint = nil,
}

---------------------------------------------------------------------------
-- XiusCore lazy services (SecretValue, CombatGate, InventoryCache, ZoneBus)
---------------------------------------------------------------------------

function Fn.Core()
    return _G.XiusCore
end

function Fn.EnsureService(key, name)
    if Svc[key] ~= nil then
        return Svc[key] ~= false and Svc[key] or nil
    end
    local core = Fn.Core()
    if core and core.UseService then
        local ok, svc = pcall(core.UseService, core, name)
        if ok and type(svc) == "table" then
            Svc[key] = svc
            return svc
        end
    end
    Svc[key] = false
    return nil
end

function Fn.SafeNum(v, fallback)
    if Fn.IsSecret(v) or type(v) ~= "number" then
        return fallback
    end
    return v
end

function Fn.Secrets()
    return Fn.EnsureService("secrets", "SecretValue")
end

function Fn.Combat()
    return Fn.EnsureService("combat", "CombatGate")
end

function Fn.Inventory()
    return Fn.EnsureService("inventory", "InventoryCache")
end

function Fn.Zone()
    return Fn.EnsureService("zone", "ZoneBus")
end

function Fn.Spec()
    return Fn.EnsureService("spec", "SpecTracker")
end

---@secret-guard value is-secret
function Fn.IsSecret(value)
    local secrets = Fn.Secrets()
    if secrets and secrets.IsSecret then
        return secrets:IsSecret(value) and true or false
    end
    if value == nil then
        return false
    end
    if type(issecretvalue) == "function" then
        local ok, secret = pcall(issecretvalue, value)
        if not ok or secret == true then
            return true
        end
    end
    if type(issecrettable) == "function" then
        local ok, secret = pcall(issecrettable, value)
        if ok and secret == true then
            return true
        end
    end
    if type(canaccessvalue) == "function" then
        local ok, access = pcall(canaccessvalue, value)
        if not ok or access == false then
            return true
        end
    end
    return false
end

function Fn.CopyTable(src, dst)
    if type(dst) ~= "table" then
        dst = {}
    end
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = Fn.CopyTable(v, type(dst[k]) == "table" and dst[k] or {})
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

Const.CHAT_PREFIX = "|cffFFD100[Xius Gear Set]|r"

-- Re-entrancy guard: AddMessage during a deep equip/UI stack caused C stack
-- overflow via CircularBuffer PushFront. Drop nested prints instead.
local printBusy = false
function Fn.Print(msg)
    if printBusy then
        return
    end
    if not DEFAULT_CHAT_FRAME then
        return
    end
    printBusy = true
    pcall(DEFAULT_CHAT_FRAME.AddMessage, DEFAULT_CHAT_FRAME, Const.CHAT_PREFIX .. " " .. tostring(msg))
    printBusy = false
end

-- Cooldown swipes (and any other decorative overlay) must never take the mouse,
-- or they block / clear the tooltip of the button underneath.
-- Keep only EnableMouse(false) â€” no EnableMouseMotion / SetPropagateMouseMotion (taint).
function Fn.MakeClickThrough(frame)
    if not frame then
        return
    end
    if frame.EnableMouse then
        frame:EnableMouse(false)
    end
end

function Fn.InCombat()
    -- Protected APIs key off lockdown; treat either lockdown or combat as blocked.
    if type(InCombatLockdown) == "function" then
        local ok, locked = pcall(InCombatLockdown)
        if not ok or locked then
            return true
        end
    end
    local gate = Fn.Combat()
    if gate and gate.InCombat then
        return gate:InCombat() and true or false
    end
    if UnitAffectingCombat then
        local ok, fighting = pcall(UnitAffectingCombat, "player")
        if not ok or fighting then
            return true
        end
    end
    return false
end

function Fn.InLockdown()
    if type(InCombatLockdown) == "function" then
        local ok, locked = pcall(InCombatLockdown)
        if not ok or locked then
            return true
        end
    end
    local gate = Fn.Combat()
    if gate and gate.InLockdown then
        return gate:InLockdown() and true or false
    end
    return false
end

function Fn.DeferCombat(key, fn)
    local gate = Fn.Combat()
    if gate and gate.Defer then
        return gate:Defer(key, fn)
    end
    if type(fn) == "function" and not Fn.InCombat() then
        pcall(fn)
        return true
    end
    return false
end

function Fn.RegisterCoreCallback(eventKey, owner, fn)
    local core = Fn.Core()
    if not core or not core.RegisterCallback or not core.Callback then
        return false
    end
    local event = core.Callback[eventKey] or eventKey
    return core:RegisterCallback(event, owner, fn)
end

function Fn.LegacyCharKey()
    local name, realm
    if UnitFullName then
        local ok, n, r = pcall(UnitFullName, "player")
        if ok and canaccessvalue(n) and canaccessvalue(r) then
            name, realm = n, r
        end
    end
    if not name and UnitName then
        local ok, n = pcall(UnitName, "player")
        if ok and canaccessvalue(n) then
            name = n
        end
    end
    if not realm and GetRealmName then
        local ok, r = pcall(GetRealmName)
        if ok and canaccessvalue(r) then
            realm = r
        end
    end
    if type(name) ~= "string" or name == "" then
        name = "Unknown"
    end
    if type(realm) ~= "string" or realm == "" then
        realm = "Realm"
    end
    realm = gsub(realm or "Realm", "%s+", "")
    return format("%s-%s", name, realm)
end

function Fn.GetDB()
    return State.db
end

---------------------------------------------------------------------------
-- Dual Spec helpers (WoW: Forever / Classic talent groups)
---------------------------------------------------------------------------

Const.SPEC_DEFAULT_NAMES = {
    [1] = "Primary Spec",
    [2] = "Secondary Spec",
}
Const.SPEC_DEFAULT_ICONS = {
    [1] = "Interface\\Icons\\Ability_Marksmanship",
    [2] = "Interface\\Icons\\Ability_DualWield",
}

function Fn.GetClassAccent()
    if UnitClass then
        local ok, _, classFile = pcall(UnitClass, "player")
        if ok and canaccessvalue(classFile) and type(classFile) == "string" then
            local tbl = _G.CUSTOM_CLASS_COLORS or _G.RAID_CLASS_COLORS
            local c = tbl and tbl[classFile]
            if c and type(c.r) == "number" then
                return c.r, c.g, c.b
            end
        end
    end
    return Const.GOLD[1], Const.GOLD[2], Const.GOLD[3]
end

function Fn.GetNumTalentGroups()
    local fn = _G.GetNumTalentGroups
        or (C_SpecializationInfo and C_SpecializationInfo.GetNumSpecGroups)
        or _G.GetNumSpecGroups
    if type(fn) ~= "function" then
        return 1
    end
    local ok, n = pcall(fn, false, false)
    if ok and not Fn.IsSecret(n) and type(n) == "number" and n >= 1 then
        return n
    end
    return 1
end

function Fn.GetActiveTalentGroup()
    local fn = (C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup)
        or _G.GetActiveTalentGroup
        or _G.GetActiveSpecGroup
    if type(fn) ~= "function" then
        return 1
    end
    local ok, g = pcall(fn, false, false)
    if ok and not Fn.IsSecret(g) and type(g) == "number" and g >= 1 then
        return g
    end
    return 1
end

function Fn.SwitchTalentGroup(groupIndex)
    groupIndex = tonumber(groupIndex)
    if groupIndex ~= 1 and groupIndex ~= 2 then
        return false
    end
    if Fn.InCombat() then
        Fn.Print("Cannot switch specialization while in combat.")
        return false
    end
    if Fn.GetNumTalentGroups() < 2 then
        Fn.Print("Dual Specialization is not unlocked on this character.")
        return false
    end
    if Fn.GetActiveTalentGroup() == groupIndex then
        return true
    end
    local fn = (C_SpecializationInfo and C_SpecializationInfo.SetActiveSpecGroup)
        or _G.SetActiveTalentGroup
        or _G.SetActiveSpecGroup
    if type(fn) ~= "function" then
        Fn.Print("Specialization switching is not available on this client.")
        return false
    end
    local ok = pcall(fn, groupIndex)
    return ok and true or false
end

function Fn.ResolveSpecIcon(raw)
    if Fn.IsSecret(raw) or raw == nil then
        return nil
    end
    if type(raw) == "number" then
        if raw <= 0 then
            return nil
        end
        if C_Spell and C_Spell.GetSpellTexture then
            local ok, tex = pcall(C_Spell.GetSpellTexture, raw)
            if ok and tex and not Fn.IsSecret(tex) then
                return tex
            end
        end
        return raw
    end
    if type(raw) ~= "string" then
        return nil
    end
    local trimmed = gsub(raw, "^%s*(.-)%s*$", "%1")
    if trimmed == "" then
        return nil
    end
    local asNum = tonumber(trimmed)
    if asNum and asNum > 0 then
        return Fn.ResolveSpecIcon(asNum)
    end
    if trimmed:find("\\", 1, true) or trimmed:find("/", 1, true) then
        return trimmed
    end
    if C_Spell and C_Spell.GetSpellTexture then
        local ok, tex = pcall(C_Spell.GetSpellTexture, trimmed)
        if ok and tex and not Fn.IsSecret(tex) then
            return tex
        end
    end
    return "Interface\\Icons\\" .. trimmed
end

function Fn.GetDefaultSpecIcon(groupIndex)
    groupIndex = (groupIndex == 2) and 2 or 1
    local numTabsFn = _G.GetNumTalentTabs
    local tabInfoFn = _G.GetTalentTabInfo
    if type(numTabsFn) == "function" and type(tabInfoFn) == "function" then
        local okTabs, numTabs = pcall(numTabsFn, false, false)
        numTabs = (okTabs and not Fn.IsSecret(numTabs) and type(numTabs) == "number") and numTabs or 0
        local bestPoints, bestIcon, firstIcon = -1, nil, nil
        for i = 1, numTabs do
            local ok, a, b, c, d, e = pcall(tabInfoFn, i, false, false, groupIndex)
            if ok and not Fn.IsSecret(a) then
                local icon, points
                if type(c) == "number" then
                    icon, points = b, c
                elseif type(e) == "number" then
                    icon, points = d, e
                end
                if not Fn.IsSecret(icon) and (type(icon) == "string" or type(icon) == "number") and icon ~= "" then
                    if not firstIcon then
                        firstIcon = icon
                    end
                    points = (not Fn.IsSecret(points) and type(points) == "number") and points or 0
                    if points > bestPoints then
                        bestPoints = points
                        bestIcon = icon
                    end
                end
            end
        end
        if bestIcon and bestPoints > 0 then
            return bestIcon
        end
        if firstIcon then
            return firstIcon
        end
    end
    if C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo then
        local ok, _, _, _, icon = pcall(C_SpecializationInfo.GetSpecializationInfo, groupIndex)
        if ok and icon and not Fn.IsSecret(icon) then
            return icon
        end
    end
    return Const.SPEC_DEFAULT_ICONS[groupIndex] or Const.QUESTION
end

function Fn.GetSpecConfig(groupIndex)
    groupIndex = (groupIndex == 2) and 2 or 1
    local db = State.db
    local entry = db and type(db.specs) == "table" and db.specs[groupIndex]
    local customName = (entry and type(entry.name) == "string" and entry.name ~= "") and entry.name or nil
    local customIconRaw = entry and entry.icon or nil
    local defaultName = Const.SPEC_DEFAULT_NAMES[groupIndex]
    local defaultIcon = Fn.GetDefaultSpecIcon(groupIndex)
    local resolvedIcon = Fn.ResolveSpecIcon(customIconRaw) or defaultIcon
    return {
        index = groupIndex,
        name = customName or defaultName,
        customName = customName,
        icon = resolvedIcon,
        customIcon = customIconRaw,
        defaultName = defaultName,
        defaultIcon = defaultIcon,
    }
end

function Fn.SetSpecConfig(groupIndex, name, icon)
    groupIndex = (groupIndex == 2) and 2 or 1
    local db = State.db
    if not db then
        return
    end
    db.specs = db.specs or {}
    db.specs[groupIndex] = db.specs[groupIndex] or {}
    if type(name) == "string" then
        name = gsub(name, "^%s*(.-)%s*$", "%1")
        db.specs[groupIndex].name = (name ~= "") and name or nil
    elseif name == nil then
        db.specs[groupIndex].name = nil
    end
    if type(icon) == "string" then
        icon = gsub(icon, "^%s*(.-)%s*$", "%1")
        db.specs[groupIndex].icon = (icon ~= "") and icon or nil
    elseif type(icon) == "number" and icon > 0 then
        db.specs[groupIndex].icon = icon
    elseif icon == nil then
        db.specs[groupIndex].icon = nil
    end
    Fn.ApplyLive()
end

function Fn.ResetSpecConfig(groupIndex)
    local db = State.db
    if not db then
        return
    end
    db.specs = db.specs or {}
    if groupIndex == 1 or groupIndex == 2 then
        db.specs[groupIndex] = { name = nil, icon = nil }
    else
        db.specs[1] = { name = nil, icon = nil }
        db.specs[2] = { name = nil, icon = nil }
    end
    Fn.ApplyLive()
end

-- Build the full searchable icon pool (talent tree icons + curated quick-access
-- icons + GetMacroIcons / GetMacroItemIcons), reusing scratch tables.
function Fn.BuildSpecIconPool(filter)
    local list = ns._specIconList or {}
    local seen = ns._specIconSeen or {}
    local macroBuf = ns._specMacroBuf or {}
    ns._specIconList = list
    ns._specIconSeen = seen
    ns._specMacroBuf = macroBuf
    wipe(list)
    wipe(seen)

    local needle = (type(filter) == "string") and lower(gsub(filter, "^%s*(.-)%s*$", "%1")) or ""

    local function Add(tex)
        if tex == nil or Fn.IsSecret(tex) then
            return
        end
        local key = tostring(tex)
        if key == "" or seen[key] then
            return
        end
        if needle ~= "" and not lower(key):find(needle, 1, true) then
            return
        end
        seen[key] = true
        list[#list + 1] = tex
    end

    -- 1. Character's own talent tree icons (quick-access at very top)
    local numTabsFn = _G.GetNumTalentTabs
    local tabInfoFn = _G.GetTalentTabInfo
    if type(numTabsFn) == "function" and type(tabInfoFn) == "function" then
        local okTabs, numTabs = pcall(numTabsFn, false, false)
        numTabs = (okTabs and not Fn.IsSecret(numTabs) and type(numTabs) == "number") and numTabs or 0
        for i = 1, numTabs do
            local ok, a, b, c, d, e = pcall(tabInfoFn, i, false, false, 1)
            if ok and not Fn.IsSecret(a) then
                local icon = (type(c) == "number" and b) or (type(e) == "number" and d) or nil
                if icon and not Fn.IsSecret(icon) and icon ~= "" then
                    Add(icon)
                end
            end
        end
    end

    -- 2. Quick-access curated spec/role icons (shared with Gear Set picker)
    local curated = ns.SlotFlyout and ns.SlotFlyout.GetCuratedIcons and ns.SlotFlyout.GetCuratedIcons()
    if type(curated) == "table" then
        for i = 1, #curated do
            Add(curated[i])
        end
    end
    for i = 1, #Const.SET_ICONS do
        Add(Const.SET_ICONS[i])
    end

    -- 3. Full WoW macro & item icon pool
    wipe(macroBuf)
    if GetMacroIcons then
        pcall(GetMacroIcons, macroBuf)
    end
    if GetMacroItemIcons then
        pcall(GetMacroItemIcons, macroBuf)
    end
    for i = 1, #macroBuf do
        Add(macroBuf[i])
    end

    return list
end

function Fn.GetMeta(setName)
    local db = State.db
    if not db then
        return nil
    end
    db.setMeta = db.setMeta or {}
    if not db.setMeta[setName] then
        db.setMeta[setName] = {
            icon = nil,
            ignored = {},
            ignoredSlots = {},
            events = {},
            note = "",
        }
    end
    -- Legacy meta.ignored â†’ ignoredSlots (canonical).
    local meta = db.setMeta[setName]
    if type(meta.ignoredSlots) ~= "table" then
        meta.ignoredSlots = type(meta.ignored) == "table" and meta.ignored or {}
    end
    if type(meta.ignored) ~= "table" then
        meta.ignored = meta.ignoredSlots
    end
    return meta
end

function Fn.ApplyLive()
    if ns.QuickBar and ns.QuickBar.Refresh then
        ns.QuickBar.Refresh()
    end
    if ns.SlotFlyout and ns.SlotFlyout.Refresh then
        ns.SlotFlyout.Refresh()
    elseif ns.SlotFlyout and ns.SlotFlyout.RefreshStrip then
        ns.SlotFlyout.RefreshStrip()
    end
    if ns.SlotFlyout and ns.SlotFlyout.RefreshAutoPopover then
        ns.SlotFlyout.RefreshAutoPopover()
    end
    if ns.Events and ns.Events.Refresh then
        ns.Events.Refresh()
    end
    if ns.Options and ns.Options.RefreshIfOpen then
        ns.Options.RefreshIfOpen()
    end
end

function Fn.ResetAll()
    local db = State.db
    if not db then
        return
    end
    local keepPoint = db.quickBarPoint
    local keepStrip = db.stripPoint
    for k in pairs(db) do
        db[k] = nil
    end
    Fn.CopyTable(Const.DEFAULTS, db)
    db.quickBarPoint = keepPoint
    db.stripPoint = keepStrip
    db.dbVersion = Const.DB_VERSION
    Fn.ApplyLive()
    Fn.Print("Settings reset.")
end

function Fn.CharKey()
    local core = Fn.Core()
    return core and core.GetCharacterKey and core:GetCharacterKey(true)
end

local function InitDB()
    if type(XiusGearSetDB) ~= "table" then
        XiusGearSetDB = {}
    end
    local root = XiusGearSetDB
    root.chars = root.chars or {}
    local key = Fn.CharKey()
    local legacy = Fn.LegacyCharKey()
    State.charKey = key
    local saved = key and root.chars[key]
    local db = {}
    if type(saved) == "table" then
        db = saved
    elseif type(root.chars[legacy]) == "table" then
        Fn.CopyTable(root.chars[legacy], db)
    end
    if key then root.chars[key] = db end
    -- Preserve legacy choices before defaults fill missing keys.
    if db.barLocked == nil and db.quickBarLocked ~= nil then
        db.barLocked = db.quickBarLocked and true or false
    end
    db.quickBarLocked = nil
    if db.showHitScore == nil then
        db.showHitScore = db.showItemTooltips ~= false
    end
    Fn.CopyTable(Const.DEFAULTS, db)
    db.dbVersion = Const.DB_VERSION
    db.eventRules = db.eventRules or {}
    db.setMeta = db.setMeta or {}
    if type(db.setOrder) ~= "table" then
        db.setOrder = {}
    end
    db.quickBarSets = db.quickBarSets or {}
    if type(db.quickBarDefaultSet) ~= "string" then
        -- Migrate first pinned Quick slot into the single default fallback.
        local pinned = db.quickBarSets[1]
        db.quickBarDefaultSet = (type(pinned) == "string" and pinned) or ""
    end
    if db.quickBarSlotTrinket1 == nil and db.quickBarShowTrinkets ~= nil then
        local on = db.quickBarShowTrinkets ~= false
        db.quickBarSlotTrinket1 = on
        db.quickBarSlotTrinket2 = on
        db.quickBarSlotMainHand = on
        db.quickBarSlotOffHand = on
    end
    if db.quickBarSlotTrinket1 == nil then
        db.quickBarSlotTrinket1 = true
    end
    if db.quickBarSlotTrinket2 == nil then
        db.quickBarSlotTrinket2 = true
    end
    if db.quickBarSlotMainHand == nil then
        db.quickBarSlotMainHand = true
    end
    if db.quickBarSlotOffHand == nil then
        db.quickBarSlotOffHand = true
    end
    if db.quickBarShowSpec == nil then
        db.quickBarShowSpec = true
    end
    if type(db.specs) ~= "table" then
        db.specs = {}
    end
    for i = 1, 2 do
        if type(db.specs[i]) ~= "table" then
            db.specs[i] = { name = nil, icon = nil }
        end
    end
    db.trinketQueue = db.trinketQueue or { [13] = {}, [14] = {} }
    db.trinketQueueEnabledSlots = db.trinketQueueEnabledSlots or { [13] = true, [14] = true }
    db.auto = db.auto or {}
    local auto = db.auto
    if type(auto.mounted) ~= "string" then
        auto.mounted = ""
    end
    if type(auto.swimming) ~= "string" then
        auto.swimming = ""
    end
    if type(auto.dungeon) ~= "string" then
        auto.dungeon = ""
    end
    if type(auto.battleground) ~= "string" then
        auto.battleground = ""
    end
    if type(auto.world) ~= "string" then
        auto.world = ""
    end
    if type(auto.specByIndex) ~= "table" then
        auto.specByIndex = {}
    end
    -- Migrate legacy eventRules into auto.* once.
    if not db._autoMigratedV1 then
        local rules = db.eventRules or {}
        if auto.mounted == "" and type(rules.mount_on) == "string" then
            auto.mounted = rules.mount_on
        end
        if auto.swimming == "" and type(rules.swimming) == "string" then
            auto.swimming = rules.swimming
        end
        if auto.dungeon == "" and type(rules.instance) == "string" then
            auto.dungeon = rules.instance
        end
        if auto.battleground == "" then
            auto.battleground = (type(rules.battleground) == "string" and rules.battleground)
                or (type(rules.arena) == "string" and rules.arena)
                or ""
        end
        db._autoMigratedV1 = true
    end
    -- Corner tabs removed; plain hover opens flyouts (Alt optional).
    if not db._flyoutHoverV2 then
        db.flyoutOnAlt = false
        db.flyoutOnTab = nil
        db._flyoutHoverV2 = true
    end
    db.flyoutOnTab = nil
    State.db = db
    ns.db = db
    return db
end

function Fn.OpenOptions(subTab)
    if ns.Options and ns.Options.Open then
        ns.Options.Open(subTab)
        return
    end
    Fn.Print("Options are still loading. Try /xgear again in a moment.")
end

local function Trim(s)
    return (gsub(s or "", "^%s*(.-)%s*$", "%1"))
end

local function RegisterSlash()
    SLASH_XIUSGEARSET1 = "/xgear"
    -- Legacy aliases stay bound silently so old macros keep working.
    SLASH_XIUSGEARSET2 = "/xgs"
    SLASH_XIUSGEARSET3 = "/xiusgearset"
    SlashCmdList.XIUSGEARSET = function(msg)
        msg = Trim(msg or "")
        local cmd, rest = msg:match("^(%S+)%s*(.-)$")
        cmd = lower(cmd or "")
        if cmd == "equip" and rest and rest ~= "" then
            if ns.Engine and ns.Engine.EquipSet then
                ns.Engine.EquipSet(rest)
            end
            return
        end
        if cmd == "unequip" or cmd == "naked" then
            if ns.Engine and ns.Engine.UnequipAll then
                ns.Engine.UnequipAll()
            end
            return
        end
        if cmd == "reset" then
            Fn.ResetAll()
            return
        end
        if cmd == "lock" then
            if ns.QuickBar and ns.QuickBar.SetLocked then
                ns.QuickBar.SetLocked(true)
            end
            return
        end
        if cmd == "unlock" then
            if ns.QuickBar and ns.QuickBar.SetLocked then
                ns.QuickBar.SetLocked(false)
            end
            return
        end
        Fn.OpenOptions()
    end
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == addonName then
        InitDB()
        RegisterSlash()
        State.loaded = true
        if ns.Engine and ns.Engine.OnLoaded then
            ns.Engine.OnLoaded()
        end
        if ns.Options and ns.Options.OnLoaded then
            ns.Options.OnLoaded()
        end
        self:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        if not State.charKey and Fn.CharKey() then InitDB() end
        if ns.Engine and ns.Engine.OnLogin then
            ns.Engine.OnLogin()
        end
        if ns.SlotFlyout and ns.SlotFlyout.OnLogin then
            ns.SlotFlyout.OnLogin()
        end
        if ns.QuickBar and ns.QuickBar.OnLogin then
            ns.QuickBar.OnLogin()
        end
        if ns.Events and ns.Events.OnLogin then
            ns.Events.OnLogin()
        end
        if ns.Options and ns.Options.Setup then
            ns.Options.Setup()
        end
        self:UnregisterEvent("PLAYER_LOGIN")
    end
end)

ns.InitDB = InitDB
ns.DEFAULTS = Const.DEFAULTS

_G.XiusGearSet = _G.XiusGearSet or {}
_G.XiusGearSet.SetsContainingItem = function(itemID)
    if ns.Engine and ns.Engine.SetsContainingItem then
        return ns.Engine.SetsContainingItem(itemID)
    end
    return nil
end
