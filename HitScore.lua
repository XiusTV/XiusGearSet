--[[
    Xius Gear Set — hit-cap-aware upgrade comparison on item tooltips.
    Scores the hovered item against the equipped piece in the same slot.
]]

local _, ns = ...

local Engine = ns.Engine
local Fn = ns.Fn

local type = type
local pcall = pcall
local pairs = pairs
local tonumber = tonumber
local format = string.format
local match = string.match

local WEIGHTS = {
    melee = {
        ITEM_MOD_STRENGTH_SHORT = 2.0, ITEM_MOD_AGILITY_SHORT = 1.7, ITEM_MOD_STAMINA_SHORT = 0.8,
        ITEM_MOD_ATTACK_POWER_SHORT = 1.0, ITEM_MOD_CRIT_RATING_SHORT = 1.2, ITEM_MOD_HIT_RATING_SHORT = 1.4,
        ARMOR = 0.05, DPS = 8.0,
    },
    hunter = {
        ITEM_MOD_AGILITY_SHORT = 2.2, ITEM_MOD_STAMINA_SHORT = 0.7, ITEM_MOD_INTELLECT_SHORT = 0.4,
        ITEM_MOD_RANGED_ATTACK_POWER_SHORT = 1.2, ITEM_MOD_HIT_RATING_SHORT = 1.5, ITEM_MOD_CRIT_RATING_SHORT = 1.3,
        ARMOR = 0.05, DPS = 7.0,
    },
    caster = {
        ITEM_MOD_INTELLECT_SHORT = 1.8, ITEM_MOD_SPIRIT_SHORT = 1.1, ITEM_MOD_STAMINA_SHORT = 0.6,
        ITEM_MOD_SPELL_POWER_SHORT = 1.5, ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 1.4,
        ITEM_MOD_HIT_SPELL_RATING_SHORT = 1.4, ITEM_MOD_CRIT_SPELL_RATING_SHORT = 1.1,
        ARMOR = 0.03, DPS = 1.2,
    },
    healer = {
        ITEM_MOD_INTELLECT_SHORT = 1.6, ITEM_MOD_SPIRIT_SHORT = 1.8, ITEM_MOD_STAMINA_SHORT = 0.7,
        ITEM_MOD_SPELL_HEALING_DONE_SHORT = 1.6, ITEM_MOD_SPELL_POWER_SHORT = 0.7,
        ITEM_MOD_HIT_SPELL_RATING_SHORT = 0.4, ARMOR = 0.03, DPS = 0.6,
    },
}

local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 },
    INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 },
}

local hooked = false

local function Core()
    return Fn.Core and Fn.Core()
end

local function Role()
    local class
    if UnitClass then
        local ok, _, eng = pcall(UnitClass, "player")
        if ok and Fn.Str then
            class = Fn.Str(eng, nil)
        elseif ok and type(eng) == "string" and not (Fn.IsSecret and Fn.IsSecret(eng)) then
            class = eng
        end
    end
    if class == "HUNTER" then
        return "hunter"
    end
    if class == "MAGE" or class == "WARLOCK" or class == "PRIEST" then
        return "caster"
    end
    return "melee"
end

local ONE_HAND_LOCS = {
    INVTYPE_WEAPON = true,
    INVTYPE_WEAPONMAINHAND = true,
    INVTYPE_WEAPONOFFHAND = true,
    INVTYPE_SHIELD = true,
    INVTYPE_HOLDABLE = true,
}

-- Strip enchantId (2nd field after item:itemID:) so enchant stats don't distort upgrade comparisons
local function UnenchantItemLink(link)
    if type(link) ~= "string" then
        return link
    end
    return (link:gsub("(item:%d+:)%d*", "%10", 1))
end

local function Stats(link)
    local out = {}
    local cleanLink = UnenchantItemLink(link)
    if cleanLink and C_Item and C_Item.GetItemStats then
        local ok, raw = pcall(C_Item.GetItemStats, cleanLink)
        if ok and type(raw) == "table" and not (Fn.IsSecret and Fn.IsSecret(raw)) then
            for k, v in pairs(raw) do
                if type(k) == "string" and not (Fn.IsSecret and Fn.IsSecret(k)) then
                    local n = tonumber(v)
                    if n and not (Fn.IsSecret and Fn.IsSecret(v)) then
                        out[k] = n
                    end
                end
            end
        end
    end
    return out
end

local function HitAmount(stats, role)
    if role == "caster" or role == "healer" then
        return (stats.ITEM_MOD_HIT_SPELL_RATING_SHORT or 0) + (stats.ITEM_MOD_HIT_RATING_SHORT or 0)
    end
    if role == "hunter" then
        return (stats.ITEM_MOD_HIT_RANGED_RATING_SHORT or 0) + (stats.ITEM_MOD_HIT_RATING_SHORT or 0)
    end
    return (stats.ITEM_MOD_HIT_MELEE_RATING_SHORT or 0) + (stats.ITEM_MOD_HIT_RATING_SHORT or 0)
end

local function Score(link, equippedLink, role)
    local weights = WEIGHTS[role] or WEIGHTS.melee
    local stats = Stats(link)
    local ep = 0
    for key, amount in pairs(stats) do
        local w = weights[key]
        if w and key ~= "ITEM_MOD_HIT_RATING_SHORT" and key ~= "ITEM_MOD_HIT_SPELL_RATING_SHORT"
            and key ~= "ITEM_MOD_HIT_MELEE_RATING_SHORT" and key ~= "ITEM_MOD_HIT_RANGED_RATING_SHORT" then
            ep = ep + amount * w
        end
    end
    ep = ep + (stats.RESISTANCE0_NAME or 0) * (weights.ARMOR or 0.04)
    ep = ep + (stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT or 0) * (weights.DPS or 4)
    local hit = HitAmount(stats, role)
    local hitWeight = weights.ITEM_MOD_HIT_RATING_SHORT or weights.ITEM_MOD_HIT_SPELL_RATING_SHORT or 0
    local core = Core()
    if hit > 0 and hitWeight > 0 and core and core.ReadHitPercents and core.UsefulHitAmount then
        local melee, ranged, spell, ok = core:ReadHitPercents()
        local kind, cap = core:HitCapForRole(role)
        local live = melee
        if kind == "ranged" then
            live = ranged
        elseif kind == "spell" then
            live = spell
        end
        local eqHit = 0
        if equippedLink then
            eqHit = HitAmount(Stats(equippedLink), role)
        end
        local useful = hit
        if ok then
            useful = core:UsefulHitAmount(hit, eqHit, live, cap, core:HitRatingPerPercent(kind))
        end
        ep = ep + (useful or 0) * hitWeight
    elseif hit > 0 then
        ep = ep + hit * hitWeight
    end
    return ep
end

local function EquipLoc(link)
    if link and C_Item and C_Item.GetItemInfoInstant then
        local ok, _, _, _, loc = pcall(C_Item.GetItemInfoInstant, link)
        if ok and type(loc) == "string" and not (Fn.IsSecret and Fn.IsSecret(loc)) then
            return loc
        end
    end
    return nil
end

local function EquippedLink(slot)
    if GetInventoryItemLink then
        local ok, link = pcall(GetInventoryItemLink, "player", slot)
        if ok and type(link) == "string" and not (Fn.IsSecret and Fn.IsSecret(link)) then
            return link
        end
    end
    return nil
end

function Engine.CompareHitAware(link)
    local loc = EquipLoc(link)
    -- Skip pure-stat upgrade arrows on trinkets (value is mostly procs/on-use)
    if not loc or loc == "INVTYPE_TRINKET" then
        return nil
    end
    local slots = SLOTS[loc]
    if not slots then
        return nil
    end
    local mhLink = EquippedLink(16)
    local mhLoc = mhLink and EquipLoc(mhLink) or nil
    -- Handedness guard: do not compare 1H/OH/Shield against a currently wielded 2H weapon
    if ONE_HAND_LOCS[loc] and mhLoc == "INVTYPE_2HWEAPON" then
        return nil
    end

    local role = Role()
    if loc == "INVTYPE_2HWEAPON" then
        local ohLink = EquippedLink(17)
        if ohLink then
            local eqEP = (mhLink and Score(mhLink, mhLink, role) or 0) + Score(ohLink, ohLink, role)
            local newEP = Score(link, mhLink, role)
            local pct = (eqEP <= 0) and ((newEP > 0) and 100 or 0) or (((newEP - eqEP) / eqEP) * 100)
            return pct, newEP - eqEP, role
        end
    end

    local worstEP, worstLink
    for i = 1, #slots do
        local eq = EquippedLink(slots[i])
        local ep = 0
        if eq then
            ep = Score(eq, eq, role)
        end
        if worstEP == nil or ep < worstEP then
            worstEP = ep
            worstLink = eq
        end
    end
    if worstEP == nil then
        return nil
    end
    local newEP = Score(link, worstLink, role)
    if worstLink then
        worstEP = Score(worstLink, worstLink, role)
    end
    local pct = 0
    if worstEP <= 0 then
        pct = (newEP > 0) and 100 or 0
    else
        pct = ((newEP - worstEP) / worstEP) * 100
    end
    return pct, newEP - worstEP, role
end

local function OnTooltip(tooltip, data)
    local db = ns.State and ns.State.db
    if not db or db.enabled == false or db.showHitScore == false or not tooltip
        or Fn.IsSecret(data) or type(data) ~= "table" then
        return
    end
    local link = data.hyperlink
    if Fn.IsSecret(link) or type(link) ~= "string" then
        return
    end
    local pct, delta = Engine.CompareHitAware(link)
    if not pct then
        return
    end
    local core = Core()
    local role = Role()
    if pct >= 1 then
        tooltip:AddLine(format("Xius Gear: +%.2f%% / +%.2f EP vs equipped", pct, delta or 0), 0.2, 1, 0.3)
    else
        tooltip:AddLine(format("Xius Gear: %.2f%% / %.2f EP vs equipped", pct, delta or 0), 0.75, 0.75, 0.75)
    end
    if core and core.ReadHitPercents and core.HitCapForRole then
        local melee, ranged, spell, ok = core:ReadHitPercents()
        local kind, cap = core:HitCapForRole(role)
        local live = melee
        if kind == "ranged" then
            live = ranged
        elseif kind == "spell" then
            live = spell
        end
        if ok then
            tooltip:AddLine(format("Hit %.1f%% / %d%% cap. Hit past the cap scores 0.", live or 0, cap or 8), 0.7, 0.7, 0.7)
        end
    end
end

function Engine.HookHitScore()
    if hooked then
        return
    end
    local core = Core()
    if core and core.AddItemTooltipHandler then
        if core:AddItemTooltipHandler("XiusGearSetHit", 60, OnTooltip) then
            hooked = true
        end
    end
end
