--[[
    Xius Gear Set — SlotFlyout
    Bottom CharacterFrame set bar + hover slot flyouts (no corner tabs).
    Modern / Forever API.
]]

local addonName, ns = ...

local pairs = pairs
local type = type
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local max = math.max
local min = math.min
local CreateFrame = CreateFrame
local UIParent = UIParent
local GetTime = GetTime
local wipe = wipe or function(t)
    for k in pairs(t) do
        t[k] = nil
    end
    return t
end

local State = ns.State
local Const = ns.Const
local Fn = ns.Fn
local Engine = ns.Engine
local Events = ns.Events
local UI = ns.UI
local SlotFlyout = ns.SlotFlyout

-- Runtime tables on ns to stay under the 140 file-scope local budget.
local SF = ns._slotFlyout or {}
ns._slotFlyout = SF
SF.FLYOUT_BTN = 34
SF.FLYOUT_GAP = 4
SF.FLYOUT_PAD = 4
SF.FLYOUT_ROW_H = 42 -- pad + btn + pad (horizontal)
SF.FLYOUT_COL_W = 42 -- pad + btn + pad (vertical weapons)
SF.STRIP_H = 30
SF.BG = { 18 / 255, 18 / 255, 20 / 255, 0.95 } -- #121214 @ 0.95
SF.BRONZE = { 0.55, 0.45, 0.30, 1 } -- muted stone/bronze (never bright yellow)
SF.LABEL_GOLD = { 1, 0.82, 0 }
SF.UNEQUIP_ICON = "Interface\\Buttons\\UI-GroupLoot-Pass-Up"
SF.EMPTY_SLOT_ICON = "Interface\\PaperDoll\\UI-Backpack-EmptySlot"
SF.hookedSlots = SF.hookedSlots or {}
SF.slotFrames = SF.slotFrames or {}
-- PaperDoll columns: left expands right, right expands left, weapons expand up.
SF.FLYOUT_LEFT = {
    [1] = true, [2] = true, [3] = true, [4] = true, [5] = true,
    [9] = true, [15] = true, [19] = true,
}
SF.FLYOUT_RIGHT = {
    [6] = true, [7] = true, [8] = true, [10] = true,
    [11] = true, [12] = true, [13] = true, [14] = true,
}
SF.FLYOUT_WEAPON = {
    [0] = true, [16] = true, [17] = true, [18] = true,
}
SF.STRIP_BACKDROP = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

-- Forward-safe helpers on SF so early callers never hit a nil local.
function SF.HideDropMenu()
    if SF.dropMenu then
        SF.dropMenu:Hide()
    end
end

local FLYOUT_BTN = SF.FLYOUT_BTN
local FLYOUT_GAP = SF.FLYOUT_GAP
local FLYOUT_PAD = SF.FLYOUT_PAD

---------------------------------------------------------------------------
-- Chrome
---------------------------------------------------------------------------

local function Paint(tex, r, g, b, a)
    if tex.SetColorTexture then
        tex:SetColorTexture(r, g, b, a)
    else
        tex:SetTexture(Const.WHITE)
        tex:SetVertexColor(r, g, b, a)
    end
end

-- Dark DialogBox chrome only — never paint gold/yellow as a full-frame fill.
local function StyleXiusPanel(frame)
    if not frame then
        return
    end
    if frame.SetBackdrop then
        frame:SetBackdrop(SF.STRIP_BACKDROP)
        frame:SetBackdropColor(0.08, 0.08, 0.09, 0.96)
        frame:SetBackdropBorderColor(SF.BRONZE[1], SF.BRONZE[2], SF.BRONZE[3], SF.BRONZE[4])
        return
    end
    if not frame._xgsInset then
        local inset = frame:CreateTexture(nil, "BACKGROUND")
        inset:SetAllPoints()
        frame._xgsInset = inset
    end
    Paint(frame._xgsInset, SF.BG[1], SF.BG[2], SF.BG[3], SF.BG[4])
end

local function QualityRGB(quality)
    quality = tonumber(quality) or 1
    local colors = ITEM_QUALITY_COLORS
    if colors and colors[quality] then
        local c = colors[quality]
        return c.r or 1, c.g or 1, c.b or 1
    end
    return Const.BORDER[1], Const.BORDER[2], Const.BORDER[3]
end

local function CooldownSweep(parent, start, duration)
    if not parent._cd then
        local cd = CreateFrame("Cooldown", nil, parent, "CooldownFrameTemplate")
        cd:SetAllPoints()
        cd:SetDrawEdge(false)
        cd:EnableMouse(false)
        parent._cd = cd
    end
    if start and duration and duration > 0 and (start + duration) > GetTime() then
        parent._cd:SetCooldown(start, duration)
        parent._cd:Show()
    else
        parent._cd:Clear()
        parent._cd:Hide()
    end
    Fn.MakeClickThrough(parent._cd)
end

local function ParentFrame()
    return _G.CharacterFrame or _G.PaperDollFrame or UIParent
end

---------------------------------------------------------------------------
-- Flyout
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Tooltip beside QuickBar flyout (never covers the icon column)
---------------------------------------------------------------------------

local function HideShoppingTooltips()
    local names = SF.SHOP_TIPS or { "ShoppingTooltip1", "ShoppingTooltip2", "ShoppingTooltip3" }
    SF.SHOP_TIPS = names
    for i = 1, #names do
        local tip = _G[names[i]]
        if tip and tip.Hide then
            tip:Hide()
        end
    end
    if GameTooltip_HideShoppingTooltips and GameTooltip then
        pcall(GameTooltip_HideShoppingTooltips, GameTooltip)
    end
end

local function HideGameTooltipClean()
    if not GameTooltip then
        return
    end
    if GameTooltip.ClearAllPoints then
        pcall(GameTooltip.ClearAllPoints, GameTooltip)
    end
    GameTooltip:Hide()
end

-- Move an already-filled tooltip beside the flyout. SetOwner is NOT called here:
-- SetOwner wipes the lines that were just added.
function SlotFlyout.PlaceTooltipBesideFlyout()
    local flyout = SF.flyout
    if not GameTooltip or not flyout or not flyout:IsShown() then
        return false
    end
    GameTooltip:ClearAllPoints()
    local cx = Fn.SafeNum(flyout.GetCenter and flyout:GetCenter())
    local ux = Fn.SafeNum(UIParent.GetCenter and UIParent:GetCenter())
    if cx and ux and cx >= ux then
        GameTooltip:SetPoint("BOTTOMRIGHT", flyout, "BOTTOMLEFT", -6, 0)
    else
        GameTooltip:SetPoint("BOTTOMLEFT", flyout, "BOTTOMRIGHT", 6, 0)
    end
    return true
end

-- Anchor GameTooltip beside flyoutFrame. Call this BEFORE adding lines.
function SlotFlyout.AnchorTooltipBesideFlyout()
    local flyout = SF.flyout
    if not GameTooltip or not flyout or not flyout:IsShown() then
        return false
    end
    GameTooltip:SetOwner(flyout, "ANCHOR_NONE")
    return SlotFlyout.PlaceTooltipBesideFlyout()
end

function SlotFlyout.SuppressCompareUnlessShift()
    if IsShiftKeyDown and IsShiftKeyDown() then
        if GameTooltip_ShowCompareItem then
            pcall(GameTooltip_ShowCompareItem, GameTooltip)
        end
        return
    end
    HideShoppingTooltips()
end

function SlotFlyout.FinishTooltipBesideFlyout()
    if not GameTooltip then
        return
    end
    -- Re-assert side-by-side after SetHyperlink / SetInventoryItem (they can reset points).
    -- Place, do not SetOwner: SetOwner would clear the item text just written.
    SlotFlyout.PlaceTooltipBesideFlyout()
    GameTooltip:Show()
    SlotFlyout.SuppressCompareUnlessShift()
end

function SlotFlyout.IsQuickBarFlyoutOpen()
    local f = SF.flyout
    return f and f:IsShown() and f.fromQuickBar and true or false
end

function SlotFlyout.GetFlyoutFrame()
    return SF.flyout
end

local function EnsureCompareWatcher()
    if SF.compareWatcher then
        return SF.compareWatcher
    end
    local w = CreateFrame("Frame")
    SF.compareWatcher = w
    w:SetScript("OnEvent", function()
        if not SlotFlyout.IsQuickBarFlyoutOpen() then
            return
        end
        if not GameTooltip or not GameTooltip:IsShown() then
            return
        end
        -- Hold Shift to peek comparisons; release to clear ShoppingTooltip clutter.
        SlotFlyout.SuppressCompareUnlessShift()
        SlotFlyout.PlaceTooltipBesideFlyout()
        GameTooltip:Show()
    end)
    return w
end

local function SetCompareWatcherActive(active)
    local w = EnsureCompareWatcher()
    if active then
        w:RegisterEvent("MODIFIER_STATE_CHANGED")
        -- Blizzard may spawn compare tips a tick after SetInventoryItem / SetHyperlink.
        if C_Timer and C_Timer.After then
            C_Timer.After(0, function()
                if SlotFlyout.IsQuickBarFlyoutOpen() and GameTooltip then
                    SlotFlyout.SuppressCompareUnlessShift()
                    SlotFlyout.PlaceTooltipBesideFlyout()
                    GameTooltip:Show()
                end
            end)
        end
    else
        w:UnregisterEvent("MODIFIER_STATE_CHANGED")
    end
end

local function HideFlyout()
    local f = SF.flyout
    if f then
        f:Hide()
        f.slot = nil
        f.anchor = nil
        f.fromQuickBar = nil
        f.stackDir = nil
    end
    SF.hideToken = (SF.hideToken or 0) + 1
    SetCompareWatcherActive(false)
    HideShoppingTooltips()
end

local function ScheduleHide()
    local token = (SF.hideToken or 0) + 1
    SF.hideToken = token
    if not C_Timer or not C_Timer.After then
        return
    end
    C_Timer.After(0.15, function()
        if SF.hideToken ~= token then
            return
        end
        local f = SF.flyout
        if not f or not f:IsShown() then
            return
        end
        if f:IsMouseOver() then
            return
        end
        local anchor = f.anchor
        if anchor and anchor.IsMouseOver and anchor:IsMouseOver() then
            return
        end
        HideFlyout()
    end)
end

local function FlyoutSide(invSlot)
    if SF.FLYOUT_WEAPON[invSlot] then
        return "weapon"
    end
    if SF.FLYOUT_RIGHT[invSlot] then
        return "right"
    end
    return "left"
end

local function EnsureFlyout()
    if SF.flyout then
        if SF.flyout.header then
            SF.flyout.header:Hide()
            SF.flyout.header:SetText("")
        end
        return SF.flyout
    end
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local parent = _G.PaperDollFrame or _G.CharacterFrame or UIParent
    local f = CreateFrame("Frame", "XiusGearSetFlyout", parent, template)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:Hide()
    StyleXiusPanel(f)
    f.buttons = {}

    f:SetScript("OnEnter", function()
        SF.hideToken = (SF.hideToken or 0) + 1
    end)
    f:SetScript("OnLeave", function()
        ScheduleHide()
    end)

    SF.flyout = f
    return f
end

local function AfterFlyoutEquip()
    -- Keep activeSetName selected; mark dirty (*) so Save updates in-place.
    if Engine.MarkManualOverride then
        Engine.MarkManualOverride()
    end
    local active = Engine.GetActiveSetName and Engine.GetActiveSetName()
    if SF.strip and active then
        SF.strip.selected = active
    end
    HideFlyout()
    SlotFlyout.RefreshStrip()
    local function RefreshQB()
        if ns.QuickBar and ns.QuickBar.Refresh then
            ns.QuickBar.Refresh()
        end
    end
    RefreshQB()
    if C_Timer and C_Timer.After then
        C_Timer.After(0.1, RefreshQB)
    end
end

local function EquipFromFlyout(entry, invSlot)
    if not entry then
        return
    end
    local function DoSwap()
        if entry.unequip then
            Engine.EquipItemByID(0, invSlot)
        else
            Engine.EquipItemByID(entry.id, invSlot, entry.bag, entry.slot)
        end
        AfterFlyoutEquip()
    end
    -- Out of combat: swap now. In combat: mark override + CombatGate:Defer.
    if Fn.InCombat and Fn.InCombat() then
        if Engine.MarkManualOverride then
            Engine.MarkManualOverride()
        end
        if Fn.DeferCombat then
            Fn.DeferCombat("xgs-flyout-" .. tostring(invSlot), DoSwap)
            if Fn.Print then
                Fn.Print("Queued equip until combat ends.")
            end
            HideFlyout()
            return
        end
    end
    DoSwap()
end

local function MakeFlyoutButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(FLYOUT_BTN, FLYOUT_BTN)

    local border = b:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    Paint(border, Const.BORDER[1], Const.BORDER[2], Const.BORDER[3], 0.95)
    b.border = border

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.icon = icon

    b:SetScript("OnEnter", function(self)
        SF.hideToken = (SF.hideToken or 0) + 1
        if not GameTooltip then
            return
        end
        local beside = parent.fromQuickBar and SlotFlyout.AnchorTooltipBesideFlyout()
        if not beside then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        end
        local entry = self.entry
        local filled = false
        if entry and entry.unequip then
            GameTooltip:ClearLines()
            GameTooltip:AddLine("Unequip", SF.LABEL_GOLD[1], SF.LABEL_GOLD[2], SF.LABEL_GOLD[3])
            GameTooltip:AddLine("Remove the item from this slot.", 0.7, 0.7, 0.72)
            filled = true
        elseif entry and entry.link and not Fn.IsSecret(entry.link) then
            filled = pcall(GameTooltip.SetHyperlink, GameTooltip, entry.link) and true or false
        end
        if not filled and entry and entry.id and not Fn.IsSecret(entry.id) and GameTooltip.SetItemByID then
            filled = pcall(GameTooltip.SetItemByID, GameTooltip, entry.id) and true or false
        end
        if not filled then
            GameTooltip:ClearLines()
            GameTooltip:AddLine((entry and entry.name) or "Item", SF.LABEL_GOLD[1], SF.LABEL_GOLD[2], SF.LABEL_GOLD[3])
            GameTooltip:AddLine("Click to equip", 0.7, 0.7, 0.72)
        end
        if beside then
            SlotFlyout.FinishTooltipBesideFlyout()
        else
            GameTooltip:Show()
            SlotFlyout.SuppressCompareUnlessShift()
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function()
        if GameTooltip then
            HideGameTooltipClean()
        end
        HideShoppingTooltips()
        ScheduleHide()
    end)
    b:SetScript("OnClick", function(self)
        EquipFromFlyout(self.entry, parent.slot)
    end)
    return b
end

local function PlaceFlyoutIcon(b, side, index, stackDir)
    local step = FLYOUT_BTN + FLYOUT_GAP
    local pad = FLYOUT_PAD
    b:ClearAllPoints()
    b:SetSize(FLYOUT_BTN, FLYOUT_BTN)
    if side == "weapon" then
        if stackDir == "down" then
            -- Stack below slot; index 1 closest to the slot (top of column).
            b:SetPoint("TOP", 0, -pad - (index - 1) * step)
        else
            -- Stack above; index 1 closest to the slot (bottom of column).
            b:SetPoint("BOTTOM", 0, pad + (index - 1) * step)
        end
    elseif side == "right" then
        -- Grow left from the slot; index 1 closest to the slot (right edge).
        b:SetPoint("TOPRIGHT", -pad - (index - 1) * step, -pad)
    else
        -- Left column: grow right; index 1 closest to the slot.
        b:SetPoint("TOPLEFT", pad + (index - 1) * step, -pad)
    end
end

local function RelayoutFlyoutIcons(f)
    if not f or not f.buttons then
        return
    end
    local side = f.side or "left"
    local stackDir = f.stackDir
    local n = 0
    for i = 1, #f.buttons do
        local b = f.buttons[i]
        if b and b:IsShown() and b.entry then
            n = n + 1
            PlaceFlyoutIcon(b, side, n, stackDir)
        end
    end
end

local function SafeWornID(invSlot)
    if not GetInventoryItemID then
        return nil
    end
    local ok, worn = pcall(GetInventoryItemID, "player", invSlot)
    if not ok or Fn.IsSecret(worn) then
        return nil
    end
    return worn
end

local function BuildFlyoutButtons(invSlot, opts)
    local f = EnsureFlyout()
    local db = State.db
    local items = Engine.GetSlotItems(invSlot)
    local worn = SafeWornID(invSlot)
    local list = {}
    opts = type(opts) == "table" and opts or nil
    local fromQuickBar = opts and opts.quickBar and true or false

    -- Unequip first, same size/alignment as bag icons, next to the hovered slot.
    local allowUnequip = (not db or db.allowUnequip ~= false) and worn
    if allowUnequip then
        list[1] = {
            unequip = true,
            name = "Unequip",
            icon = SF.UNEQUIP_ICON,
            quality = 0,
        }
    end
    for i = 1, #items do
        list[#list + 1] = items[i]
    end

    if #list == 0 then
        HideFlyout()
        return nil
    end

    if f.header then
        f.header:Hide()
        f.header:SetText("")
    end

    local vertical = db and db.flyoutOrient == "VERTICAL"
    local anchorSide = FlyoutSide(invSlot)
    local side = vertical and "weapon" or (anchorSide == "right" and "right" or "left")
    f.stackDir = vertical and not fromQuickBar and anchorSide ~= "weapon" and "down" or "up"
    local count = #list
    local pad = FLYOUT_PAD

    for i = 1, max(#f.buttons, count) do
        local b = f.buttons[i]
        if not b then
            b = MakeFlyoutButton(f)
            f.buttons[i] = b
        end
        if i <= count then
            local entry = list[i]
            b.entry = entry
            b:SetSize(FLYOUT_BTN, FLYOUT_BTN)
            if entry.unequip then
                b.icon:SetTexture(SF.UNEQUIP_ICON)
                b.icon:SetVertexColor(0.85, 0.35, 0.35)
                local r, g, bl = QualityRGB(0)
                Paint(b.border, r, g, bl, 0.95)
            else
                b.icon:SetTexture(entry.icon or Const.QUESTION)
                b.icon:SetVertexColor(1, 1, 1)
                local r, g, bl = QualityRGB(entry.quality)
                Paint(b.border, r, g, bl, 0.95)
            end
            PlaceFlyoutIcon(b, side, i, f.stackDir)
            b:Show()
            if entry.id then
                local start, duration = Engine.GetItemCooldownByID(entry.id)
                CooldownSweep(b, start, duration)
            else
                CooldownSweep(b, 0, 0)
            end
        else
            b:Hide()
            b.entry = nil
        end
    end

    if side == "weapon" then
        f:SetSize(SF.FLYOUT_COL_W, pad * 2 + count * FLYOUT_BTN + (count - 1) * FLYOUT_GAP)
    else
        f:SetSize(pad * 2 + count * FLYOUT_BTN + (count - 1) * FLYOUT_GAP, SF.FLYOUT_ROW_H)
    end
    f.slot = invSlot
    f.side = side
    f.fromQuickBar = fromQuickBar
    StyleXiusPanel(f)
    return f
end

local function AnchorFlyout(f, anchor, invSlot)
    f:ClearAllPoints()
    if not anchor then
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        return
    end
    local side = invSlot and FlyoutSide(invSlot) or f.side or "left"
    local parent = _G.PaperDollFrame or _G.CharacterFrame
    if parent then
        f:SetParent(parent)
    end
    if side == "weapon" then
        f:SetPoint("BOTTOM", anchor, "TOP", 0, 4)
    elseif f.side == "weapon" then
        if side == "right" then
            f:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -4, 0)
        else
            f:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 4, 0)
        end
    elseif side == "right" then
        f:SetPoint("RIGHT", anchor, "LEFT", -4, 0)
    else
        f:SetPoint("LEFT", anchor, "RIGHT", 4, 0)
    end
end

local function ApplyFlyoutChrome(f, quickBar)
    if not f then
        return
    end
    if quickBar then
        f:SetParent(UIParent)
        -- Sit under TOOLTIP strata so side-by-side GameTooltip stays readable,
        -- but above the QuickBar (MEDIUM) so icons remain clickable.
        f:SetFrameStrata("DIALOG")
        f:SetFrameLevel(150)
        local Lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
        if Lib and Lib.ApplyDarkBackdrop then
            pcall(Lib.ApplyDarkBackdrop, Lib, f, true)
            if f.SetBackdropColor then
                f:SetBackdropColor(0.07, 0.06, 0.06, 1)
            end
        else
            StyleXiusPanel(f)
            if f.SetBackdropColor then
                f:SetBackdropColor(0.07, 0.06, 0.06, 1)
            end
        end
    else
        local parent = _G.PaperDollFrame or _G.CharacterFrame or UIParent
        f:SetParent(parent)
        f:SetFrameStrata("DIALOG")
        StyleXiusPanel(f)
    end
end

local function AnchorQuickBarFlyout(f, anchor)
    f:ClearAllPoints()
    if not anchor then
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        f.stackDir = "up"
        return
    end
    local fh = Fn.SafeNum(f:GetHeight(), 100)
    local _, rawAy = anchor:GetCenter()
    local ay = Fn.SafeNum(rawAy)
    local topRoom = true
    if ay and UIParent.GetTop then
        local uiTop = Fn.SafeNum(UIParent:GetTop(), 768)
        -- Not enough room above → expand cleanly below the slot.
        if (ay + 6 + fh) > (uiTop - 12) then
            topRoom = false
        end
    end
    if topRoom then
        f:SetPoint("BOTTOM", anchor, "TOP", 0, 6)
        f.stackDir = "up"
    else
        f:SetPoint("TOP", anchor, "BOTTOM", 0, -6)
        f.stackDir = "down"
    end
    RelayoutFlyoutIcons(f)
end

local function ShowFlyoutForSlot(invSlot, anchor, opts)
    if Fn.InCombat() then return end
    local db = State.db
    opts = type(opts) == "table" and opts or nil
    local fromQuickBar = opts and opts.quickBar and true or false
    if not db or db.enabled == false then
        return
    end
    -- Character-sheet hover respects the flyout toggle; QuickBar always may open.
    if not fromQuickBar and db.flyoutEnabled == false then
        return
    end
    local f = BuildFlyoutButtons(invSlot, opts)
    if not f then
        if fromQuickBar and opts and opts.notifyEmpty and Fn.Print then
            Fn.Print("No matching bag items for that slot.")
        end
        return
    end
    f.anchor = anchor
    ApplyFlyoutChrome(f, fromQuickBar)
    if fromQuickBar and anchor then
        AnchorQuickBarFlyout(f, anchor)
    else
        AnchorFlyout(f, anchor, invSlot)
    end
    SF.hideToken = (SF.hideToken or 0) + 1
    f:Show()
    f:Raise()
    SetCompareWatcherActive(fromQuickBar)
    -- Opening the flyout must never leave the slot tooltip hidden or cleared:
    -- re-assert it once the flyout is up (QuickBar re-owns it right after).
    if GameTooltip and GameTooltip:IsShown() then
        GameTooltip:Show()
    end
end

function SlotFlyout.OpenSlot(invSlot, anchor)
    ShowFlyoutForSlot(invSlot, anchor)
end

SF._qbOpts = SF._qbOpts or { quickBar = true, notifyEmpty = false }

function SlotFlyout.OpenQuickBarSlot(invSlot, anchor, notifyEmpty)
    SF._qbOpts.quickBar = true
    SF._qbOpts.notifyEmpty = notifyEmpty and true or false
    ShowFlyoutForSlot(invSlot, anchor, SF._qbOpts)
end

function SlotFlyout.HideFlyout()
    HideFlyout()
end

function SlotFlyout.ScheduleHide()
    ScheduleHide()
end

---------------------------------------------------------------------------
-- New Gear Set modal (FULLSCREEN_DIALOG) + inline update editor
---------------------------------------------------------------------------

SF.slotChecks = SF.slotChecks or {}
SF.editIncluded = SF.editIncluded or {}

local function DestroyLegacyEditor()
    -- Floating New/Edit popups from older builds — tear down completely.
    SF.editor = nil
    local names = {
        "XiusGearSetEditor",
        "XiusGearSetEditor2",
        "XiusGearSetEditorFrame",
        "XiusGearSetNewSetPopup",
    }
    for i = 1, #names do
        local orphan = _G[names[i]]
        if orphan then
            orphan:Hide()
            orphan:EnableMouse(false)
            orphan:SetParent(nil)
            pcall(orphan.UnregisterAllEvents, orphan)
            pcall(orphan.SetScript, orphan, "OnUpdate", nil)
            _G[names[i]] = nil
        end
    end
end

local function SettingsLib()
    return _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
end

local function ApplyDarkDialog(frame, withGoldBorder)
    if not frame then
        return false
    end
    local Lib = SettingsLib()
    if Lib and Lib.ApplyDarkBackdrop then
        local ok = Lib:ApplyDarkBackdrop(frame, withGoldBorder and true or false)
        if ok then
            return true
        end
    end
    if not frame.SetBackdrop then
        return false
    end
    -- Charcoal / gold fallback when Core settings lib is missing.
    if withGoldBorder then
        frame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = false,
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        frame:SetBackdropColor(0.07, 0.06, 0.06, 0.96)
        frame:SetBackdropBorderColor(1, 209 / 255, 0, 0.85)
    else
        frame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            tile = false,
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        frame:SetBackdropColor(0.06, 0.06, 0.08, 0.98)
        frame:SetBackdropBorderColor(0.45, 0.35, 0.16, 0.9)
    end
    return true
end

local function TrimName(text)
    if type(text) ~= "string" then
        return ""
    end
    return (text:match("^%s*(.-)%s*$")) or ""
end

-- Curated role/activity icons for the picker (stored on SF to spare file locals).
SF.CURATED_ICONS = SF.CURATED_ICONS or {
    "Interface\\Icons\\INV_Shield_06",
    "Interface\\Icons\\Ability_Warrior_DefensiveStance",
    "Interface\\Icons\\Ability_Racial_BearForm",
    "Interface\\Icons\\Ability_Druid_CatForm",
    "Interface\\Icons\\Spell_Nature_ForceOfNature",
    "Interface\\Icons\\Spell_Nature_Regeneration",
    "Interface\\Icons\\INV_Sword_27",
    "Interface\\Icons\\INV_Axe_09",
    "Interface\\Icons\\INV_Weapon_Shortblade_05",
    "Interface\\Icons\\Spell_Holy_SealOfMight",
    "Interface\\Icons\\Spell_Holy_FlashHeal",
    "Interface\\Icons\\Ability_Mount_RidingHorse",
    "Interface\\Icons\\Ability_Mount_BlackDireWolf",
    "Interface\\Icons\\INV_Misc_Key_03",
    "Interface\\Icons\\Spell_Frost_SummonWaterElemental",
    "Interface\\Icons\\Spell_Frost_IceStorm",
    "Interface\\Icons\\INV_Jewelry_TrinketPVP_01",
    "Interface\\Icons\\INV_Jewelry_TrinketPVP_02",
    "Interface\\Icons\\INV_Misc_Gear_08",
    "Interface\\Icons\\Trade_Engineering",
    "Interface\\Icons\\INV_Misc_Bag_10",
    "Interface\\Icons\\Ability_DualWield",
    "Interface\\Icons\\INV_Chest_Plate06",
    "Interface\\Icons\\Spell_Nature_StarFall",
}

local function HideNewSetDialog()
    local dlg = SF.newDialog
    if not dlg then
        return
    end
    if dlg.editBox then
        dlg.editBox:ClearFocus()
    end
    if dlg.searchBox then
        dlg.searchBox:ClearFocus()
        dlg.searchBox:SetText("")
    end
    dlg.mode = nil
    dlg.editSetName = nil
    dlg:Hide()
end

local function SafeInvTexture(slot)
    if not GetInventoryItemTexture then
        return nil
    end
    local ok, tex = pcall(GetInventoryItemTexture, "player", slot)
    if not ok or Fn.IsSecret(tex) then
        return nil
    end
    local t = type(tex)
    if t == "string" or t == "number" then
        return tex
    end
    return nil
end

local function DefaultIconFromGear()
    local prefer = { 5, 16, 17, 1, 3, 10, 13, 14 }
    for i = 1, #prefer do
        local tex = SafeInvTexture(prefer[i])
        if tex then
            return tex
        end
    end
    return Const.SET_ICONS[1]
end

local function CollectEquippedIcons()
    local list, seen = {}, {}
    for slot = 1, 19 do
        local tex = SafeInvTexture(slot)
        if tex and not seen[tostring(tex)] then
            seen[tostring(tex)] = true
            list[#list + 1] = tex
        end
    end
    return list
end

local function BuildPickerIconList(filter)
    local list, seen = {}, {}
    filter = type(filter) == "string" and filter:lower() or ""
    local function Add(tex)
        if tex == nil or Fn.IsSecret(tex) then
            return
        end
        local key = tostring(tex)
        if seen[key] then
            return
        end
        if filter ~= "" then
            if not key:lower():find(filter, 1, true) then
                return
            end
        end
        seen[key] = true
        list[#list + 1] = tex
    end
    local worn = CollectEquippedIcons()
    for i = 1, #worn do
        Add(worn[i])
    end
    local curated = SF.CURATED_ICONS
    for i = 1, #curated do
        Add(curated[i])
    end
    for i = 1, #Const.SET_ICONS do
        Add(Const.SET_ICONS[i])
    end
    local macros = SF._macroIconBuf or {}
    wipe(macros)
    SF._macroIconBuf = macros
    if GetMacroIcons then
        pcall(GetMacroIcons, macros)
    end
    if GetMacroItemIcons then
        pcall(GetMacroItemIcons, macros)
    end
    for i = 1, #macros do
        if #list >= 280 then
            break
        end
        Add(macros[i])
    end
    return list
end

local function SetPickerPreview(tex)
    local dlg = SF.newDialog
    if not dlg then
        return
    end
    dlg.selectedIcon = tex
    if dlg.preview then
        dlg.preview:SetTexture(tex or Const.QUESTION)
    end
end

local function RefreshPickerGrid()
    local dlg = SF.newDialog
    if not dlg or not dlg.scrollChild then
        return
    end
    local filter = dlg.searchBox and TrimName(dlg.searchBox:GetText()) or ""
    local icons = BuildPickerIconList(filter)
    dlg.iconList = icons
    local cols = dlg.cols or 7
    local size = dlg.cell or 30
    local gap = 3
    local buttons = dlg.iconButtons
    for i = 1, max(#buttons, #icons) do
        local b = buttons[i]
        if not b then
            b = CreateFrame("Button", nil, dlg.scrollChild)
            b:SetSize(size, size)
            local tex = b:CreateTexture(nil, "ARTWORK")
            tex:SetAllPoints()
            tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            b.icon = tex
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
            hl:SetBlendMode("ADD")
            b:SetScript("OnClick", function(self)
                if self.texPath then
                    SetPickerPreview(self.texPath)
                end
            end)
            buttons[i] = b
        end
        if i <= #icons then
            local tex = icons[i]
            b.texPath = tex
            b.icon:SetTexture(tex)
            local col = (i - 1) % cols
            local row = math.floor((i - 1) / cols)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", dlg.scrollChild, "TOPLEFT", col * (size + gap), -row * (size + gap))
            b:Show()
        else
            b.texPath = nil
            b:Hide()
        end
    end
    local rows = math.ceil(#icons / cols)
    dlg.scrollChild:SetSize(cols * (size + gap), max(1, rows) * (size + gap))
end

-- dlg.included[slot] = true means the slot is saved/equipped (not ignored).
local function CollectDialogIgnoredSlots()
    local dlg = SF.newDialog
    local ignored = {}
    local included = dlg and dlg.included
    for i = 1, #Const.SLOTS do
        local slot = Const.SLOTS[i].id
        local on = included and included[slot]
        if on == nil then
            on = true
        end
        if not on then
            ignored[slot] = true
        end
    end
    return ignored
end

local function RefreshDialogSlotButton(btn)
    if not btn or not btn.slotId then
        return
    end
    local dlg = SF.newDialog
    local included = dlg and dlg.included and dlg.included[btn.slotId]
    if included == nil then
        included = true
    end
    local tex = SafeInvTexture(btn.slotId)
    if btn.icon then
        btn.icon:SetTexture(tex or Const.QUESTION)
        if included then
            btn.icon:SetVertexColor(1, 1, 1)
            btn.icon:SetDesaturated(false)
        else
            btn.icon:SetVertexColor(0.45, 0.45, 0.45)
            if btn.icon.SetDesaturated then
                btn.icon:SetDesaturated(true)
            end
        end
    end
    if btn.badge then
        if included then
            btn.badge:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            btn.badge:SetVertexColor(0.4, 1.0, 0.4, 1)
        else
            btn.badge:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
            btn.badge:SetVertexColor(0.9, 0.35, 0.35, 1)
        end
        btn.badge:Show()
    end
end

local function SetDialogSlotIncluded(slot, included)
    local dlg = SF.newDialog
    if not dlg then
        return
    end
    dlg.included = dlg.included or {}
    dlg.included[slot] = included and true or false
    if dlg.slotButtons and dlg.slotButtons[slot] then
        RefreshDialogSlotButton(dlg.slotButtons[slot])
    end
end

local function ApplyDialogSlotPreset(kind)
    local dlg = SF.newDialog
    if not dlg then
        return
    end
    dlg.included = dlg.included or {}
    if kind == "all" then
        for i = 1, #Const.SLOTS do
            dlg.included[Const.SLOTS[i].id] = true
        end
    elseif kind == "none" then
        for i = 1, #Const.SLOTS do
            dlg.included[Const.SLOTS[i].id] = false
        end
    elseif kind == "mount" then
        -- Feet + both trinkets included; everything else ignored.
        for i = 1, #Const.SLOTS do
            local slot = Const.SLOTS[i].id
            dlg.included[slot] = (slot == 8 or slot == 13 or slot == 14)
        end
    end
    if dlg.slotButtons then
        for slot, btn in pairs(dlg.slotButtons) do
            RefreshDialogSlotButton(btn)
        end
    end
end

local function InitDialogIncluded(mode, setName)
    local dlg = SF.newDialog
    if not dlg then
        return
    end
    dlg.included = wipe(dlg.included or {})
    if mode == "edit" and setName and Engine.GetIgnoredSlots then
        local ignored = Engine.GetIgnoredSlots(setName)
        for i = 1, #Const.SLOTS do
            local slot = Const.SLOTS[i].id
            dlg.included[slot] = not (ignored and ignored[slot])
        end
    else
        for i = 1, #Const.SLOTS do
            local slot = Const.SLOTS[i].id
            -- New set defaults: Shirt + Tabard ignored.
            dlg.included[slot] = not (slot == 4 or slot == 19)
        end
    end
    if dlg.slotButtons then
        for slot, btn in pairs(dlg.slotButtons) do
            RefreshDialogSlotButton(btn)
        end
    end
end

local function SaveNewSetDialog()
    local dlg = SF.newDialog
    if not dlg or not dlg.editBox then
        return
    end
    if Fn.InCombat() then
        Fn.Print("Leave combat before saving a gear set.")
        return
    end
    local name = TrimName(dlg.editBox:GetText())
    if name == "" then
        Fn.Print("Enter a set name.")
        dlg.editBox:SetFocus()
        dlg.editBox:HighlightText()
        return
    end
    local icon = dlg.selectedIcon or DefaultIconFromGear()
    local ignoredSlots = CollectDialogIgnoredSlots()
    local ok, errOrName
    if dlg.mode == "edit" and dlg.editSetName then
        ok, errOrName = Engine.RenameSet(dlg.editSetName, name, icon)
        if not ok then
            Fn.Print("Failed: " .. tostring(errOrName))
            return
        end
        name = (type(errOrName) == "string" and errOrName ~= "") and errOrName or name
        ok, errOrName = Engine.SaveSet(name, icon, ignoredSlots)
        if not ok then
            Fn.Print("Failed: " .. tostring(errOrName))
            return
        end
        if SF.strip then
            SF.strip.selected = name
        end
        if Engine.SetActiveSetName then
            Engine.SetActiveSetName(name)
        end
        Fn.Print("Updated: " .. name)
    else
        if Engine.GetSetID(name) then
            Fn.Print("A set named \"" .. name .. "\" already exists.")
            dlg.editBox:SetFocus()
            dlg.editBox:HighlightText()
            return
        end
        local meta = Fn.GetMeta(name)
        meta.icon = icon
        ok, errOrName = Engine.CreateSet(name, icon, ignoredSlots)
        if not ok then
            Fn.Print("Failed: " .. tostring(errOrName))
            return
        end
        if SF.strip then
            SF.strip.selected = name
        end
        if Engine.SetActiveSetName then
            Engine.SetActiveSetName(name)
        end
        Fn.Print("Created: " .. name)
    end
    if SlotFlyout.SyncCharacterSlotChecks then
        SlotFlyout.SyncCharacterSlotChecks(name)
    end
    HideNewSetDialog()
    SlotFlyout.RefreshStrip()
    if ns.QuickBar and ns.QuickBar.Refresh then
        ns.QuickBar.Refresh()
    end
    if ns.Options and ns.Options.RefreshIfOpen then
        ns.Options.RefreshIfOpen()
    end
end

local function EnsureNewSetDialog()
    if SF.newDialog then
        return SF.newDialog
    end
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Frame", "XiusGearSetNewSetDialog", UIParent, template)
    f:SetSize(460, 640)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(220)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        if not Fn.InCombat() then
            self:StartMoving()
        end
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
    end)
    f:Hide()
    ApplyDarkDialog(f, true)
    if f.SetBackdropColor then
        f:SetBackdropColor(0.07, 0.06, 0.06, 1)
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", f, "TOP", 0, -12)
    title:SetTextColor(SF.LABEL_GOLD[1], SF.LABEL_GOLD[2], SF.LABEL_GOLD[3])
    title:SetText("New Gear Set")
    f.title = title

    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOP", title, "BOTTOM", 0, -3)
    hint:SetTextColor(0.75, 0.75, 0.78)
    hint:SetText("Name, icon, and which slots this set should change.")
    f.hint = hint

    local preview = f:CreateTexture(nil, "ARTWORK")
    preview:SetSize(36, 36)
    preview:SetPoint("TOPLEFT", f, "TOPLEFT", 18, -52)
    preview:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    preview:SetTexture(Const.QUESTION)
    f.preview = preview

    local edit = CreateFrame("EditBox", "XiusGearSetNewSetDialogEdit", f, "InputBoxTemplate")
    edit:SetSize(320, 24)
    edit:SetPoint("LEFT", preview, "RIGHT", 10, 0)
    edit:SetAutoFocus(true)
    edit:SetMaxLetters(24)
    edit:SetTextInsets(6, 6, 0, 0)
    edit:SetScript("OnEscapePressed", HideNewSetDialog)
    edit:SetScript("OnEnterPressed", SaveNewSetDialog)
    f.editBox = edit

    local slotLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    slotLabel:SetPoint("TOPLEFT", preview, "BOTTOMLEFT", 0, -10)
    slotLabel:SetTextColor(SF.LABEL_GOLD[1], SF.LABEL_GOLD[2], SF.LABEL_GOLD[3])
    slotLabel:SetText("Equipment slots  |cffaaaaaa(|cff66ff66Included|r / |cffcc5555Ignored|r)|r")
    f.slotLabel = slotLabel

    local function MakePreset(text, kind, x)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(58, 18)
        b:SetPoint("TOPRIGHT", f, "TOPRIGHT", x, -98)
        b:SetText(text)
        b:SetScript("OnClick", function()
            ApplyDialogSlotPreset(kind)
        end)
        return b
    end
    f.btnAll = MakePreset("All", "all", -140)
    f.btnNone = MakePreset("None", "none", -78)
    f.btnMount = MakePreset("Mount", "mount", -16)

    f.slotButtons = {}
    f.included = {}
    local slotSize, slotGap, slotCols = 36, 4, 7
    for i = 1, #Const.SLOTS do
        local info = Const.SLOTS[i]
        local btn = CreateFrame("Button", nil, f)
        btn:SetSize(slotSize, slotSize)
        local col = (i - 1) % slotCols
        local row = math.floor((i - 1) / slotCols)
        btn:SetPoint("TOPLEFT", slotLabel, "BOTTOMLEFT", col * (slotSize + slotGap), -8 - row * (slotSize + slotGap))
        local icon = btn:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints()
        icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        btn.icon = icon
        local badge = btn:CreateTexture(nil, "OVERLAY")
        badge:SetSize(14, 14)
        badge:SetPoint("BOTTOMRIGHT", 2, -2)
        btn.badge = badge
        btn.slotId = info.id
        btn.slotLabel = info.label
        btn:SetScript("OnClick", function(self)
            local cur = f.included[self.slotId]
            if cur == nil then
                cur = true
            end
            SetDialogSlotIncluded(self.slotId, not cur)
        end)
        btn:SetScript("OnEnter", function(self)
            if not GameTooltip then
                return
            end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            local on = f.included[self.slotId]
            if on == nil then
                on = true
            end
            GameTooltip:SetText(self.slotLabel or ("Slot " .. self.slotId))
            GameTooltip:AddLine(on and "Included in this set" or "Ignored — will not change", 0.7, 0.7, 0.72)
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function()
            if GameTooltip then
                HideGameTooltipClean()
            end
        end)
        f.slotButtons[info.id] = btn
    end
    local slotRows = math.ceil(#Const.SLOTS / slotCols)
    local slotsBottom = 8 + slotRows * (slotSize + slotGap)

    local searchLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    searchLabel:SetPoint("TOPLEFT", slotLabel, "BOTTOMLEFT", 0, -(slotsBottom + 8))
    searchLabel:SetTextColor(0.7, 0.7, 0.72)
    searchLabel:SetText("Filter icons")

    local search = CreateFrame("EditBox", "XiusGearSetIconSearch", f, "InputBoxTemplate")
    search:SetSize(360, 20)
    search:SetPoint("TOPLEFT", searchLabel, "BOTTOMLEFT", 0, -4)
    search:SetAutoFocus(false)
    search:SetMaxLetters(40)
    search:SetTextInsets(6, 6, 0, 0)
    search:SetScript("OnTextChanged", function()
        RefreshPickerGrid()
    end)
    search:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    f.searchBox = search

    local scroll = CreateFrame("ScrollFrame", "XiusGearSetIconScroll", f, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -8)
    scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -36, 52)
    f.scroll = scroll

    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(380, 240)
    scroll:SetScrollChild(child)
    f.scrollChild = child
    f.iconButtons = {}
    f.cols = 7
    f.cell = 30

    local saveBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    saveBtn:SetSize(100, 24)
    saveBtn:SetPoint("BOTTOMLEFT", f, "BOTTOM", -110, 16)
    saveBtn:SetText("Save")
    saveBtn:SetScript("OnClick", SaveNewSetDialog)
    f.saveBtn = saveBtn

    local cancelBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    cancelBtn:SetSize(100, 24)
    cancelBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOM", 110, 16)
    cancelBtn:SetText("Cancel")
    cancelBtn:SetScript("OnClick", HideNewSetDialog)
    f.cancelBtn = cancelBtn

    f:SetScript("OnShow", function(self)
        ApplyDarkDialog(self, true)
        if self.SetBackdropColor then
            self:SetBackdropColor(0.07, 0.06, 0.06, 1)
        end
    end)
    f:SetScript("OnHide", function(self)
        if self.editBox then
            self.editBox:ClearFocus()
        end
        if self.searchBox then
            self.searchBox:ClearFocus()
        end
    end)

    if UISpecialFrames then
        local listed = false
        for i = 1, #UISpecialFrames do
            if UISpecialFrames[i] == "XiusGearSetNewSetDialog" then
                listed = true
                break
            end
        end
        if not listed then
            UISpecialFrames[#UISpecialFrames + 1] = "XiusGearSetNewSetDialog"
        end
    end

    SF.newDialog = f
    return f
end

local function OpenSetIconPicker(mode, setName)
    DestroyLegacyEditor()
    if SlotFlyout.CancelEdit then
        SlotFlyout.CancelEdit()
    end
    HideFlyout()
    if SlotFlyout.HideAutoPopover then
        SlotFlyout.HideAutoPopover()
    end
    -- SF.HideDropMenu is defined at file top (local HideDropMenu lives later).
    SF.HideDropMenu()
    local f = EnsureNewSetDialog()
    f.mode = mode == "edit" and "edit" or "new"
    f.editSetName = (mode == "edit" and setName) or nil
    f:ClearAllPoints()
    local anchor = _G.CharacterFrame
    if anchor and anchor.IsShown and anchor:IsShown() then
        f:SetPoint("CENTER", anchor, "CENTER", 0, 10)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    end
    if f.mode == "edit" and setName then
        f.title:SetText("Edit Gear Set")
        f.hint:SetText("Rename, icon, and which slots this set changes. Automation rules stay.")
        f.editBox:SetText(setName)
        local info = Engine.GetSetInfo and Engine.GetSetInfo(setName)
        local meta = Fn.GetMeta(setName)
        SetPickerPreview((info and info.icon) or (meta and meta.icon) or DefaultIconFromGear())
        f.saveBtn:SetText("Apply")
        InitDialogIncluded("edit", setName)
    else
        f.title:SetText("New Gear Set")
        f.hint:SetText("Name, icon, and slots. Shirt/Tabard start ignored.")
        f.editBox:SetText("")
        SetPickerPreview(DefaultIconFromGear())
        f.saveBtn:SetText("Save")
        InitDialogIncluded("new")
    end
    if f.searchBox then
        f.searchBox:SetText("")
    end
    RefreshPickerGrid()
    f:Show()
    f:Raise()
    f.editBox:SetFocus()
    if f.mode == "new" then
        f.editBox:HighlightText()
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            if SF.newDialog and SF.newDialog:IsShown() and SF.newDialog.editBox then
                SF.newDialog.editBox:SetFocus()
            end
        end)
    end
end

function SlotFlyout.ShowNewSetDialog()
    OpenSetIconPicker("new")
end

function SlotFlyout.OpenSetIconPicker(setName)
    if type(setName) == "string" and setName ~= "" and Engine.GetSetID(setName) then
        OpenSetIconPicker("edit", setName)
    else
        OpenSetIconPicker("new")
    end
end

SlotFlyout.HideNewSetDialog = HideNewSetDialog

function SlotFlyout.GetCuratedIcons()
    return SF.CURATED_ICONS
end

local function LevelHeaderAnchor()
    return _G.CharacterLevelText
        or _G.CharacterNameText
        or _G.PaperDollFrame
        or _G.CharacterFrame
        or UIParent
end

local function SetSlotChecksVisible(show)
    -- Character slot frames are secure — Show/Hide taints under lockdown.
    if Fn.InCombat and Fn.InCombat() then
        return
    end
    for _, cb in pairs(SF.slotChecks) do
        if show then
            pcall(cb.Show, cb)
        else
            pcall(cb.Hide, cb)
        end
    end
end

local function PlaceSlotCheck(cb, slotInfo, slotFrame)
    cb:ClearAllPoints()
    -- Sit on the inward top corner so we never cover bottom durability bars
    -- or the weapon-row durability overlays.
    local id = slotInfo.id
    if SF.FLYOUT_RIGHT[id] then
        cb:SetPoint("TOPLEFT", slotFrame, "TOPLEFT", -1, 1)
    else
        -- Left column + shirt/tabard/weapons: top-right, inset slightly.
        cb:SetPoint("TOPRIGHT", slotFrame, "TOPRIGHT", 1, 1)
    end
end

local function EnsureSlotCheck(slotInfo)
    local existing = SF.slotChecks[slotInfo.id]
    if existing then
        local slotFrame = _G["Character" .. slotInfo.name]
        if slotFrame then
            PlaceSlotCheck(existing, slotInfo, slotFrame)
        end
        return existing
    end
    local slotFrame = _G["Character" .. slotInfo.name]
    if not slotFrame then
        return nil
    end
    local cb = CreateFrame("CheckButton", nil, slotFrame, "UICheckButtonTemplate")
    cb:SetSize(16, 16)
    PlaceSlotCheck(cb, slotInfo, slotFrame)
    cb:SetFrameLevel((slotFrame:GetFrameLevel() or 1) + 12)
    if cb.Text then
        cb.Text:SetText("")
        cb.Text:Hide()
    end
    -- Hit only the box — no leftover template label that could cover durability %.
    cb:SetHitRectInsets(0, 0, 0, 0)
    cb.slotId = slotInfo.id
    cb:SetScript("OnClick", function(self)
        -- Programmatic sync / strip refresh must never behave like a user click.
        if SF.isSyncingChecks or SF.isRefreshingStrip then
            return
        end
        local okC, chk = pcall(self.GetChecked, self)
        local included = (okC and not Fn.IsSecret(chk) and chk) and true or false
        SF.editIncluded[self.slotId] = included
        local name = (Engine.GetActiveSetName and Engine.GetActiveSetName())
            or (SF.strip and SF.strip.selected)
            or State.activeSetName
        if name and Engine.GetSetID(name) and Engine.SetIgnoredSlots then
            local cur = Engine.GetIgnoredSlots(name) or {}
            local nextMap = {}
            for slot, v in pairs(cur) do
                if v then
                    nextMap[slot] = true
                end
            end
            if included then
                nextMap[self.slotId] = nil
            else
                nextMap[self.slotId] = true
            end
            Engine.SetIgnoredSlots(name, nextMap)
            if State then
                State.isDirty = true
                State.manualOverride = true
            end
            -- Debounced (0.05s) - never re-enters the strip refresh from a click.
            if SF.RequestStripRefresh then
                SF.RequestStripRefresh()
            end
        end
    end)
    cb:Hide()
    SF.slotChecks[slotInfo.id] = cb
    return cb
end

local function EnsureAllSlotChecks()
    for i = 1, #Const.SLOTS do
        EnsureSlotCheck(Const.SLOTS[i])
    end
end

-- Visual state only: SetChecked / Show / Hide. Never calls Click() or any
-- OnClick handler, and never calls RefreshStrip.
function SF.SyncChecksBody(setName)
    -- Secure Character*Slot parents: do not touch checkboxes under lockdown.
    if Fn.InCombat and Fn.InCombat() then
        return
    end
    EnsureAllSlotChecks()
    if not setName or setName == "" or not Engine.GetSetID(setName) then
        SetSlotChecksVisible(false)
        return
    end
    local ignored = Engine.GetIgnoredSlots and Engine.GetIgnoredSlots(setName) or {}
    for i = 1, #Const.SLOTS do
        local slot = Const.SLOTS[i].id
        local cb = SF.slotChecks[slot]
        if cb then
            local included = not ignored[slot]
            -- Forever secret-value safe: never compare GetChecked() raw.
            local checked
            local okGet, raw = pcall(cb.GetChecked, cb)
            if okGet and not (Fn.IsSecret and Fn.IsSecret(raw)) then
                checked = raw and true or false
            end
            if checked == nil or checked ~= included then
                pcall(cb.SetChecked, cb, included)
            end
            SF.editIncluded[slot] = included
            if not cb:IsShown() then
                pcall(cb.Show, cb)
            end
        end
    end
end

-- Re-entrancy guarded (isSyncingChecks) + pcall'd so nested OnShow / OnClick
-- callbacks can never recurse back into this function.
function SlotFlyout.SyncCharacterSlotChecks(setName)
    if SF.isSyncingChecks then
        return
    end
    -- Secure Character*Slot parents: Show/SetChecked is forbidden under lockdown.
    -- Out of combat, still sync even during the post-equip IsAddonEquipping window.
    if Fn.InCombat and Fn.InCombat() then
        return
    end
    if Engine.equipInProgress then
        return
    end
    SF.isSyncingChecks = true
    pcall(SF.SyncChecksBody, setName)
    SF.isSyncingChecks = false
end

local function ExitInlineEdit()
    SF.editMode = false
    SF.editModeKind = nil
    SF.editSetName = nil
    if SF.inline then
        SF.inline:Hide()
        if SF.inline.nameBox then
            SF.inline.nameBox:ClearFocus()
        end
    end
    SetSlotChecksVisible(false)
end

local function SaveInlineEdit()
    local inline = SF.inline
    if not inline then
        return
    end
    if Fn.InCombat() then
        Fn.Print("Leave combat before saving a gear set.")
        return
    end
    local name = inline.nameBox:GetText()
    name = name and name:match("^%s*(.-)%s*$") or ""
    if name == "" or name == "Set Name..." then
        Fn.Print("Enter a set name.")
        return
    end
    local meta = Fn.GetMeta(name)
    local ignoredSlots = {}
    for i = 1, #Const.SLOTS do
        local slot = Const.SLOTS[i].id
        local included = SF.editIncluded[slot]
        if included == nil then
            included = true
        end
        if not included then
            ignoredSlots[slot] = true
        end
    end
    meta.icon = inline.selectedIcon or DefaultIconFromGear()
    local saved, err
    if SF.editModeKind == "update" and Engine.GetSetID(name) then
        saved, err = Engine.SaveSet(name, meta.icon, ignoredSlots)
    else
        if Engine.GetSetID(name) and SF.editModeKind == "new" then
            Fn.Print("A set named \"" .. name .. "\" already exists.")
            return
        end
        saved, err = Engine.CreateSet(name, meta.icon, ignoredSlots)
    end
    if not saved then
        Fn.Print("Failed: " .. tostring(err))
        return
    end
    if SF.strip then
        SF.strip.selected = name
    end
    if Engine.SetActiveSetName then
        Engine.SetActiveSetName(name)
    else
        State.currentSet = name
        State.activeSetName = name
        State.isDirty = false
    end
    Fn.Print((SF.editModeKind == "update" and "Updated: " or "Created: ") .. name)
    ExitInlineEdit()
    SlotFlyout.RefreshStrip()
    if ns.QuickBar and ns.QuickBar.Refresh then
        ns.QuickBar.Refresh()
    end
end

local function EnsureInlineEditor()
    if SF.inline then
        return SF.inline
    end
    DestroyLegacyEditor()

    local parent = _G.PaperDollFrame or _G.CharacterFrame or UIParent
    local f = CreateFrame("Frame", "XiusGearSetInlineEdit", parent)
    f:SetSize(300, 26)
    f:EnableMouse(true)
    f:Hide()

    -- Compact dark chip under the name/level line — never a floating popup,
    -- and never parented to the bottom Gear Set: strip.
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    Paint(bg, 0.08, 0.07, 0.07, 0.88)
    f.bg = bg

    local iconBtn = CreateFrame("Button", nil, f)
    iconBtn:SetSize(20, 20)
    iconBtn:SetPoint("LEFT", f, "LEFT", 4, 0)
    local iconTex = iconBtn:CreateTexture(nil, "ARTWORK")
    iconTex:SetAllPoints()
    iconTex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    iconBtn.tex = iconTex
    iconBtn:SetScript("OnClick", function()
        local icons = CollectEquippedIcons()
        local cur = f.iconIndex or 1
        cur = cur + 1
        if cur > #icons then
            cur = 1
        end
        f.iconIndex = cur
        f.selectedIcon = icons[cur]
        iconTex:SetTexture(f.selectedIcon)
    end)
    iconBtn:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Click to cycle set icon")
            GameTooltip:Show()
        end
    end)
    iconBtn:SetScript("OnLeave", function()
        if GameTooltip then
            HideGameTooltipClean()
        end
    end)
    f.iconBtn = iconBtn

    local nameBox = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    nameBox:SetSize(140, 20)
    nameBox:SetPoint("LEFT", iconBtn, "RIGHT", 6, 0)
    nameBox:SetAutoFocus(false)
    nameBox:SetMaxLetters(24)
    nameBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        ExitInlineEdit()
    end)
    nameBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        SaveInlineEdit()
    end)
    nameBox:SetScript("OnEditFocusGained", function(self)
        local text = self:GetText()
        if text == "Set Name..." then
            self:SetText("")
            self:SetTextColor(1, 1, 1)
        end
    end)
    nameBox:SetScript("OnEditFocusLost", function(self)
        local text = self:GetText()
        if not text or text == "" then
            self:SetText("Set Name...")
            self:SetTextColor(0.55, 0.55, 0.58)
        end
    end)
    f.nameBox = nameBox

    local saveBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    saveBtn:SetSize(48, 20)
    saveBtn:SetPoint("LEFT", nameBox, "RIGHT", 6, 0)
    saveBtn:SetText("Save")
    saveBtn:SetScript("OnClick", SaveInlineEdit)

    local cancelBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    cancelBtn:SetSize(54, 20)
    cancelBtn:SetPoint("LEFT", saveBtn, "RIGHT", 4, 0)
    cancelBtn:SetText("Cancel")
    cancelBtn:SetScript("OnClick", ExitInlineEdit)

    SF.inline = f
    return f
end

local function PlaceInlineEditor()
    local f = EnsureInlineEditor()
    local parent = _G.PaperDollFrame or _G.CharacterFrame or UIParent
    f:SetParent(parent)
    f:SetFrameStrata(parent.GetFrameStrata and parent:GetFrameStrata() or "MEDIUM")
    f:SetFrameLevel((parent.GetFrameLevel and parent:GetFrameLevel() or 1) + 30)
    f:ClearAllPoints()

    -- Anchor under name/level so we stay clear of side-slot durability text
    -- and the bottom CharacterFrame "Gear Set:" strip (parented outside).
    local anchor = LevelHeaderAnchor()
    if anchor and anchor ~= parent then
        f:SetPoint("TOP", anchor, "BOTTOM", 0, -8)
    else
        f:SetPoint("TOP", parent, "TOP", 0, -52)
    end
    f:Show()
    return f
end

function SlotFlyout.OpenEditor(mode, setName)
    DestroyLegacyEditor()
    mode = mode or "new"
    -- New / update both use the opaque icon & rename picker modal.
    if mode == "update" and setName and setName ~= "" then
        OpenSetIconPicker("edit", setName)
        return
    end
    OpenSetIconPicker("new")
end

function SlotFlyout.IsEditing()
    return SF.editMode and true or false
end

function SlotFlyout.CancelEdit()
    ExitInlineEdit()
    HideNewSetDialog()
end

---------------------------------------------------------------------------
-- Bottom CharacterFrame set bar (Blizzard DialogBox chrome — no yellow)
---------------------------------------------------------------------------

local function StyleStripBar(frame)
    if not frame or not frame.SetBackdrop then
        return
    end
    frame:SetBackdrop(SF.STRIP_BACKDROP)
    -- Dark fill on DialogBox texture — never bright yellow (1,1,0).
    frame:SetBackdropColor(0.12, 0.11, 0.10, 1)
    frame:SetBackdropBorderColor(SF.BRONZE[1], SF.BRONZE[2], SF.BRONZE[3], SF.BRONZE[4])
end

local function IsEquipmentTabShown()
    local cf = _G.CharacterFrame
    if not cf or not cf:IsShown() then
        return false
    end
    local pdf = _G.PaperDollFrame
    if pdf then
        if pdf.IsVisible and pdf:IsVisible() then
            return true
        end
        if pdf.IsShown and pdf:IsShown() then
            return true
        end
    end
    -- Forever / Retail CharacterFrame panel id when available.
    if cf.GetName and type(cf.selectedTab) == "number" and cf.selectedTab == 1 then
        return true
    end
    return false
end

local function HideDropMenu()
    SF.HideDropMenu()
end
SlotFlyout.HideDropMenu = SF.HideDropMenu

local function EnsureDropMenu()
    if SF.dropMenu then
        return SF.dropMenu
    end
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local menu = CreateFrame("Frame", "XiusGearSetDropMenu", UIParent, template)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu:Hide()
    StyleStripBar(menu)
    menu.buttons = {}
    SF.dropMenu = menu
    return menu
end

local function SetSelected(name, equipNow)
    local strip = SF.strip
    if name and name ~= "" then
        if strip then
            strip.selected = name
        end
        if Engine.SetActiveSetName then
            Engine.SetActiveSetName(name)
        else
            State.activeSetName = name
            State.currentSet = name
            State.isDirty = false
            State.manualOverride = false
        end
        if equipNow then
            Engine.EquipSet(name)
        end
        if SlotFlyout.SyncCharacterSlotChecks then
            SlotFlyout.SyncCharacterSlotChecks(name)
        end
    else
        -- Explicit <No Set> — only path that clears activeSetName (besides delete).
        if strip then
            strip.selected = nil
        end
        if Engine.SetActiveSetName then
            Engine.SetActiveSetName(nil, { keepOverride = true })
        else
            State.activeSetName = nil
            State.currentSet = nil
        end
        State.isDirty = false
        State.manualOverride = true
        if SlotFlyout.SyncCharacterSlotChecks then
            SlotFlyout.SyncCharacterSlotChecks(nil)
        end
    end
    HideDropMenu()
    SlotFlyout.RefreshStrip()
end

local function OpenDropMenu()
    local strip = SF.strip
    if not strip then
        return
    end
    local menu = EnsureDropMenu()
    StyleStripBar(menu)
    local sets = Engine.ListSets()
    local rows = {
        { name = "", label = "<No Set>", icon = nil, kind = "clear" },
        { name = "__UNEQUIP_ALL__", label = "<Unequip All>", icon = SF.UNEQUIP_ICON, kind = "unequip" },
    }
    local activeName = (Engine.GetActiveSetName and Engine.GetActiveSetName())
        or State.activeSetName
        or State.currentSet
    for i = 1, #sets do
        local isActive = sets[i].equipped
            or (activeName and activeName == sets[i].name)
        local mark = isActive and " |cff66ff66(Active)|r" or ""
        rows[#rows + 1] = {
            name = sets[i].name,
            label = sets[i].name .. mark,
            icon = sets[i].icon,
            kind = "set",
            orderIndex = i,
            orderTotal = #sets,
        }
    end

    local width = max(220, (Fn.SafeNum(strip.drop:GetWidth(), 156) or 156) + 64)
    local rowH = 22
    for i = 1, max(#menu.buttons, #rows) do
        local b = menu.buttons[i]
        if not b then
            b = CreateFrame("Button", nil, menu)
            b:SetHeight(rowH)
            b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            local icon = b:CreateTexture(nil, "ARTWORK")
            icon:SetSize(16, 16)
            icon:SetPoint("LEFT", 6, 0)
            icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            b.icon = icon
            local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetPoint("LEFT", icon, "RIGHT", 6, 0)
            fs:SetPoint("RIGHT", -58, 0)
            fs:SetJustifyH("LEFT")
            b.label = fs

            local edit = CreateFrame("Button", nil, b)
            edit:SetSize(16, 16)
            edit:SetPoint("RIGHT", -4, 0)
            edit:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
            edit:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
            edit:SetScript("OnClick", function(self)
                local row = self:GetParent()
                if row and row.kind == "set" and row.setName and row.setName ~= "" then
                    HideDropMenu()
                    OpenSetIconPicker("edit", row.setName)
                end
            end)
            edit:SetScript("OnEnter", function(self)
                if GameTooltip then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText("Edit name & icon")
                    GameTooltip:Show()
                end
            end)
            edit:SetScript("OnLeave", function()
                if GameTooltip then
                    HideGameTooltipClean()
                end
            end)
            b.editBtn = edit

            local down = CreateFrame("Button", nil, b)
            down:SetSize(14, 14)
            down:SetPoint("RIGHT", edit, "LEFT", -2, 0)
            down:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
            down:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Down")
            down:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
            down:SetScript("OnClick", function(self)
                local row = self:GetParent()
                if row and row.kind == "set" and row.setName and Engine.MoveSet then
                    if Engine.MoveSet(row.setName, 1) then
                        OpenDropMenu()
                    end
                end
            end)
            down:SetScript("OnEnter", function(self)
                if GameTooltip then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText("Move set down")
                    GameTooltip:Show()
                end
            end)
            down:SetScript("OnLeave", function()
                if GameTooltip then
                    HideGameTooltipClean()
                end
            end)
            b.downBtn = down

            local up = CreateFrame("Button", nil, b)
            up:SetSize(14, 14)
            up:SetPoint("RIGHT", down, "LEFT", -1, 0)
            up:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollUp-Up")
            up:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollUp-Down")
            up:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
            up:SetScript("OnClick", function(self)
                local row = self:GetParent()
                if row and row.kind == "set" and row.setName and Engine.MoveSet then
                    if Engine.MoveSet(row.setName, -1) then
                        OpenDropMenu()
                    end
                end
            end)
            up:SetScript("OnEnter", function(self)
                if GameTooltip then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText("Move set up")
                    GameTooltip:Show()
                end
            end)
            up:SetScript("OnLeave", function()
                if GameTooltip then
                    HideGameTooltipClean()
                end
            end)
            b.upBtn = up

            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            Paint(hl, SF.BRONZE[1], SF.BRONZE[2], SF.BRONZE[3], 0.25)
            b:SetScript("OnClick", function(self, button)
                if self.kind == "clear" or self.setName == "" then
                    SetSelected(nil, false)
                    return
                end
                if self.kind == "unequip" then
                    HideDropMenu()
                    if Engine.UnequipAll then
                        Engine.UnequipAll()
                    end
                    local stripFrame = SF.strip
                    if stripFrame then
                        stripFrame.selected = nil
                    end
                    SlotFlyout.RefreshStrip()
                    return
                end
                if button == "RightButton" then
                    HideDropMenu()
                    OpenSetIconPicker("edit", self.setName)
                    return
                end
                SetSelected(self.setName, true)
            end)
            b:SetScript("OnEnter", function(self)
                if not GameTooltip then
                    return
                end
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:ClearLines()
                if self.kind == "clear" then
                    GameTooltip:AddLine("No Set", SF.LABEL_GOLD[1], SF.LABEL_GOLD[2], SF.LABEL_GOLD[3])
                    GameTooltip:AddLine("Clear the selected set.", 0.7, 0.7, 0.72)
                elseif self.kind == "unequip" then
                    GameTooltip:AddLine("Unequip All", SF.LABEL_GOLD[1], SF.LABEL_GOLD[2], SF.LABEL_GOLD[3])
                    GameTooltip:AddLine("Remove all equipped gear.", 0.7, 0.7, 0.72)
                    GameTooltip:AddLine("Shirt and Tabard stay on.", 0.7, 0.7, 0.72)
                else
                    GameTooltip:AddLine(self.setName or "Set", SF.LABEL_GOLD[1], SF.LABEL_GOLD[2], SF.LABEL_GOLD[3])
                    GameTooltip:AddLine("Left-Click to equip", 0.7, 0.7, 0.72)
                    GameTooltip:AddLine("Right-Click to edit name & icon", 0.7, 0.7, 0.72)
                    GameTooltip:AddLine("Use arrows to reorder the list", 0.7, 0.7, 0.72)
                end
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave", function()
                if GameTooltip then
                    HideGameTooltipClean()
                end
            end)
            menu.buttons[i] = b
        end
        if i <= #rows then
            local row = rows[i]
            b.setName = row.name
            b.kind = row.kind or "set"
            b.label:SetText(row.label)
            if row.kind == "clear" then
                b.icon:SetTexture(SF.EMPTY_SLOT_ICON)
                b.icon:SetVertexColor(0.55, 0.55, 0.55)
                if b.editBtn then
                    b.editBtn:Hide()
                end
                if b.upBtn then
                    b.upBtn:Hide()
                end
                if b.downBtn then
                    b.downBtn:Hide()
                end
                b.label:SetPoint("RIGHT", -8, 0)
            elseif row.kind == "unequip" then
                b.icon:SetTexture(row.icon or SF.UNEQUIP_ICON)
                b.icon:SetVertexColor(1, 0.55, 0.45)
                if b.editBtn then
                    b.editBtn:Hide()
                end
                if b.upBtn then
                    b.upBtn:Hide()
                end
                if b.downBtn then
                    b.downBtn:Hide()
                end
                b.label:SetPoint("RIGHT", -8, 0)
            else
                b.icon:SetTexture(row.icon or Const.QUESTION)
                b.icon:SetVertexColor(1, 1, 1)
                if b.editBtn then
                    b.editBtn:Show()
                end
                if b.upBtn then
                    b.upBtn:Show()
                    if row.orderIndex and row.orderIndex <= 1 then
                        b.upBtn:Disable()
                        b.upBtn:SetAlpha(0.35)
                    else
                        b.upBtn:Enable()
                        b.upBtn:SetAlpha(1)
                    end
                end
                if b.downBtn then
                    b.downBtn:Show()
                    if row.orderIndex and row.orderTotal and row.orderIndex >= row.orderTotal then
                        b.downBtn:Disable()
                        b.downBtn:SetAlpha(0.35)
                    else
                        b.downBtn:Enable()
                        b.downBtn:SetAlpha(1)
                    end
                end
                b.label:SetPoint("RIGHT", -58, 0)
            end
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 4, -4 - (i - 1) * rowH)
            b:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * rowH)
            b:Show()
        else
            b:Hide()
        end
    end
    menu:SetSize(width, 8 + #rows * rowH)
    menu:ClearAllPoints()
    menu:SetPoint("BOTTOMLEFT", strip.drop, "TOPLEFT", 0, 2)
    menu:Show()
end

local function MakeStripButton(parent, text, tip, onClick, width)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 46, 20)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(tip)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function()
        if GameTooltip then
            HideGameTooltipClean()
        end
    end)
    return b
end

---------------------------------------------------------------------------
-- Automation popover (opaque FULLSCREEN_DIALOG above the Gear Set bar)
---------------------------------------------------------------------------

local function HideAutoMenus()
    if SF.autoMenu then
        SF.autoMenu:Hide()
    end
    SF.autoMenuKey = nil
end

local function HideAutoPopover()
    HideAutoMenus()
    if SF.autoPopover then
        SF.autoPopover:Hide()
    end
end

-- Close every floating Gear Set popup when CharacterFrame / PaperDoll hides.
local function HideAllTransientUI()
    HideFlyout()
    SF.HideDropMenu()
    HideAutoPopover()
    if SlotFlyout.HideNewSetDialog then
        SlotFlyout.HideNewSetDialog()
    end
    if SlotFlyout.CancelEdit then
        SlotFlyout.CancelEdit()
    end
end
SF.HideAllTransientUI = HideAllTransientUI

local function AutoSetItems()
    local items = { { value = "", text = "<None>" } }
    local sets = Engine.ListSets()
    for i = 1, #sets do
        items[#items + 1] = { value = sets[i].name, text = sets[i].name }
    end
    return items
end

local function EnsureAutoMenu()
    if SF.autoMenu then
        return SF.autoMenu
    end
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local menu = CreateFrame("Frame", "XiusGearSetAutoMenu", UIParent, template)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetFrameLevel(220)
    menu:EnableMouse(true)
    menu:Hide()
    ApplyDarkDialog(menu, true)
    -- Fully opaque so CharacterFrame text never bleeds through.
    if menu.SetBackdropColor then
        menu:SetBackdropColor(0.07, 0.06, 0.06, 1)
    end
    menu.buttons = {}
    SF.autoMenu = menu
    return menu
end

local function OpenAutoMenu(anchor, key, labelFs)
    local menu = EnsureAutoMenu()
    ApplyDarkDialog(menu, true)
    if menu.SetBackdropColor then
        menu:SetBackdropColor(0.07, 0.06, 0.06, 1)
    end
    local items = AutoSetItems()
    local width = max(140, (anchor and Fn.SafeNum(anchor:GetWidth(), 140)) or 140)
    for i = 1, max(#menu.buttons, #items) do
        local b = menu.buttons[i]
        if not b then
            b = CreateFrame("Button", nil, menu)
            b:SetHeight(18)
            local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetPoint("LEFT", 8, 0)
            fs:SetPoint("RIGHT", -8, 0)
            fs:SetJustifyH("LEFT")
            b.label = fs
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            Paint(hl, SF.BRONZE[1], SF.BRONZE[2], SF.BRONZE[3], 0.25)
            b:SetScript("OnClick", function(self)
                if Events and Events.SetAuto then
                    Events.SetAuto(self.autoKey, self.setValue)
                end
                if self.ownerLabel then
                    self.ownerLabel:SetText(self.setValue ~= "" and self.setValue or "<None>")
                end
                HideAutoMenus()
                if Fn.ApplyLive then
                    Fn.ApplyLive()
                end
            end)
            menu.buttons[i] = b
        end
        if i <= #items then
            b.autoKey = key
            b.setValue = items[i].value
            b.ownerLabel = labelFs
            b.label:SetText(items[i].text)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 18)
            b:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * 18)
            b:Show()
        else
            b:Hide()
        end
    end
    menu:SetSize(width, 8 + #items * 18)
    menu:ClearAllPoints()
    menu:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 2)
    menu:Show()
end

local function MakeAutoRow(parent, y, labelText, key)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", 12, y)
    label:SetWidth(128)
    label:SetJustifyH("LEFT")
    label:SetWordWrap(false)
    label:SetTextColor(0.85, 0.85, 0.88)
    label:SetText(labelText)

    local drop = CreateFrame("Button", nil, parent)
    drop:SetSize(148, 20)
    -- Sit to the right of the fixed-width label so long titles never clip <None>.
    drop:SetPoint("TOPLEFT", parent, "TOPLEFT", 148, y + 2)
    drop:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -12, y + 2)
    local bg = drop:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture("Interface\\ChatFrame\\ChatFrameBackground")
    bg:SetVertexColor(0.10, 0.09, 0.08, 1)
    local text = drop:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", 6, 0)
    text:SetPoint("RIGHT", -14, 0)
    text:SetJustifyH("LEFT")
    text:SetText("<None>")
    drop.text = text
    local arrow = drop:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(10, 10)
    arrow:SetPoint("RIGHT", -3, 0)
    arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    drop:SetScript("OnClick", function(self)
        if SF.autoMenu and SF.autoMenu:IsShown() and SF.autoMenuKey == key then
            HideAutoMenus()
            SF.autoMenuKey = nil
        else
            SF.autoMenuKey = key
            OpenAutoMenu(self, key, text)
        end
    end)
    return drop
end

local function EnsureAutoPopover()
    -- Rebuild older popovers missing Primary/Secondary Spec rows (or too short/narrow).
    local old = SF.autoPopover
    if old and (not old.dropPrimary or (Fn.SafeNum(old:GetWidth(), 0) or 0) < 300
        or (Fn.SafeNum(old:GetHeight(), 0) or 0) < 210) then
        old:Hide()
        SF.autoPopover = nil
        local orphan = _G.XiusGearSetAutoPopover
        if orphan then
            orphan:Hide()
            orphan:SetParent(nil)
            _G.XiusGearSetAutoPopover = nil
        end
    end
    if SF.autoPopover then
        return SF.autoPopover
    end
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Frame", "XiusGearSetAutoPopover", UIParent, template)
    f:SetSize(310, 220)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(200)
    f:EnableMouse(true)
    f:Hide()
    ApplyDarkDialog(f, true)
    if f.SetBackdropColor then
        f:SetBackdropColor(0.07, 0.06, 0.06, 1)
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetTextColor(SF.LABEL_GOLD[1], SF.LABEL_GOLD[2], SF.LABEL_GOLD[3])
    title:SetText("Automation")
    f.title = title

    local check = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    check:SetSize(22, 22)
    check:SetPoint("TOPLEFT", 8, -30)
    check:SetScript("OnClick", function(self)
        if Events and Events.SetEnabled then
            Events.SetEnabled(self:GetChecked() and true or false)
        elseif State.db then
            State.db.eventsEnabled = self:GetChecked() and true or false
            if Events and Events.Refresh then
                Events.Refresh()
            end
        end
        if Fn.ApplyLive then
            Fn.ApplyLive()
        end
    end)
    if check.Text then
        check.Text:SetPoint("LEFT", check, "RIGHT", 2, 0)
        check.Text:SetText("Enable Automation")
        check.Text:SetTextColor(0.92, 0.92, 0.94)
    end
    f.enable = check

    f.dropMounted = MakeAutoRow(f, -58, "Mounted Set", "mounted")
    f.dropSwimming = MakeAutoRow(f, -84, "Swimming Set", "swimming")
    f.dropDungeon = MakeAutoRow(f, -110, "Dungeon / Raid", "dungeon")
    f.dropBattleground = MakeAutoRow(f, -136, "Battleground / PvP", "battleground")
    f.dropPrimary = MakeAutoRow(f, -162, "Primary Spec", "spec1")
    f.dropSecondary = MakeAutoRow(f, -188, "Secondary Spec", "spec2")

    f:SetScript("OnHide", function()
        HideAutoMenus()
    end)

    if UISpecialFrames then
        local listed = false
        for i = 1, #UISpecialFrames do
            if UISpecialFrames[i] == "XiusGearSetAutoPopover" then
                listed = true
                break
            end
        end
        if not listed then
            UISpecialFrames[#UISpecialFrames + 1] = "XiusGearSetAutoPopover"
        end
    end

    SF.autoPopover = f
    return f
end

function SlotFlyout.RefreshAutoPopover()
    local f = SF.autoPopover
    if not f or not f:IsShown() then
        return
    end
    if f.enable then
        local on = true
        if Events and Events.IsEnabled then
            on = Events.IsEnabled()
        elseif State.db then
            on = State.db.eventsEnabled ~= false
        end
        f.enable:SetChecked(on)
    end
    local function Fill(drop, key)
        if not drop or not drop.text then
            return
        end
        local value = Events and Events.GetAuto and Events.GetAuto(key) or ""
        drop.text:SetText(value ~= "" and value or "<None>")
    end
    Fill(f.dropMounted, "mounted")
    Fill(f.dropSwimming, "swimming")
    Fill(f.dropDungeon, "dungeon")
    Fill(f.dropBattleground, "battleground")
    Fill(f.dropPrimary, "spec1")
    Fill(f.dropSecondary, "spec2")
end

function SlotFlyout.ToggleAutoPopover()
    local f = EnsureAutoPopover()
    if f:IsShown() then
        HideAutoPopover()
        return
    end
    HideDropMenu()
    if SlotFlyout.HideNewSetDialog then
        SlotFlyout.HideNewSetDialog()
    end
    local strip = SF.strip
    f:ClearAllPoints()
    if strip then
        f:SetPoint("BOTTOMLEFT", strip, "TOPLEFT", 8, 4)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    end
    f:SetSize(310, 220)
    ApplyDarkDialog(f, true)
    if f.SetBackdropColor then
        f:SetBackdropColor(0.07, 0.06, 0.06, 1)
    end
    f:Show()
    f:Raise()
    SlotFlyout.RefreshAutoPopover()
end

SlotFlyout.HideAutoPopover = HideAutoPopover

local function MakeRecessedDrop(parent)
    local drop = CreateFrame("Button", nil, parent)
    drop:SetSize(150, 20)
    drop:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local bg = drop:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT", 0, 0)
    bg:SetPoint("BOTTOMRIGHT", 0, 0)
    bg:SetTexture("Interface\\ChatFrame\\ChatFrameBackground")
    bg:SetVertexColor(0.12, 0.11, 0.10, 0.95)

    local border = drop:CreateTexture(nil, "BORDER")
    border:SetPoint("TOPLEFT", -1, 1)
    border:SetPoint("BOTTOMRIGHT", 1, -1)
    Paint(border, SF.BRONZE[1], SF.BRONZE[2], SF.BRONZE[3], 0.95)

    local inset = drop:CreateTexture(nil, "ARTWORK")
    inset:SetPoint("TOPLEFT", 1, -1)
    inset:SetPoint("BOTTOMRIGHT", -1, 1)
    inset:SetTexture("Interface\\ChatFrame\\ChatFrameBackground")
    inset:SetVertexColor(0.10, 0.09, 0.08, 0.98)

    local icon = drop:CreateTexture(nil, "OVERLAY")
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", 4, 0)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    icon:Hide()
    drop.icon = icon

    local text = drop:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", 6, 0)
    text:SetPoint("RIGHT", -16, 0)
    text:SetJustifyH("LEFT")
    text:SetText("<No Set>")
    drop.text = text

    local arrow = drop:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(10, 10)
    arrow:SetPoint("RIGHT", -4, 0)
    arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    arrow:SetVertexColor(SF.BRONZE[1], SF.BRONZE[2], SF.BRONZE[3])

    drop:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            local name = (Engine.GetActiveSetName and Engine.GetActiveSetName())
                or (SF.strip and SF.strip.selected)
                or State.activeSetName
            if name and name ~= "" and Engine.GetSetID(name) then
                OpenSetIconPicker("edit", name)
            else
                OpenSetIconPicker("new")
            end
            return
        end
        if SF.dropMenu and SF.dropMenu:IsShown() then
            HideDropMenu()
        else
            OpenDropMenu()
        end
    end)
    return drop
end

local function EnsureStrip()
    if SF.strip then
        return SF.strip
    end
    -- Destroy any leftover bright-yellow strip from an older build.
    local orphan = _G.XiusGearSetStrip
    if orphan and orphan ~= SF.strip then
        orphan:Hide()
        orphan:SetParent(nil)
    end

    local parent = _G.CharacterFrame or ParentFrame()
    local f = CreateFrame("Frame", "XiusGearSetStrip", parent)
    f:SetHeight(SF.STRIP_H)
    f:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", 0, 2)
    f:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", 0, 2)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(true)

    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    Paint(bg, 0.08, 0.08, 0.09, 0.96)
    local topEdge = f:CreateTexture(nil, "BORDER")
    topEdge:SetPoint("TOPLEFT")
    topEdge:SetPoint("TOPRIGHT")
    topEdge:SetHeight(1)
    Paint(topEdge, SF.BRONZE[1], SF.BRONZE[2], SF.BRONZE[3], SF.BRONZE[4])
    local botEdge = f:CreateTexture(nil, "BORDER")
    botEdge:SetPoint("BOTTOMLEFT")
    botEdge:SetPoint("BOTTOMRIGHT")
    botEdge:SetHeight(1)
    Paint(botEdge, SF.BRONZE[1], SF.BRONZE[2], SF.BRONZE[3], SF.BRONZE[4])
    local leftEdge = f:CreateTexture(nil, "BORDER")
    leftEdge:SetPoint("TOPLEFT")
    leftEdge:SetPoint("BOTTOMLEFT")
    leftEdge:SetWidth(1)
    Paint(leftEdge, SF.BRONZE[1], SF.BRONZE[2], SF.BRONZE[3], SF.BRONZE[4])
    local rightEdge = f:CreateTexture(nil, "BORDER")
    rightEdge:SetPoint("TOPRIGHT")
    rightEdge:SetPoint("BOTTOMRIGHT")
    rightEdge:SetWidth(1)
    Paint(rightEdge, SF.BRONZE[1], SF.BRONZE[2], SF.BRONZE[3], SF.BRONZE[4])

    -- Generous left inset so "Gear Set:" never clips the DialogBox edge.
    local label = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("LEFT", f, "LEFT", 14, 0)
    label:SetTextColor(SF.LABEL_GOLD[1], SF.LABEL_GOLD[2], SF.LABEL_GOLD[3])
    label:SetText("Gear Set:")
    f.label = label

    local drop = MakeRecessedDrop(f)
    drop:SetSize(120, 20)
    drop:SetPoint("LEFT", label, "RIGHT", 4, 0)
    f.drop = drop

    f.btnSave = MakeStripButton(f, "Save", "Left-Click: overwrite equipped gear into the set. Right-Click: edit name & icon.", function(_, button)
        local name = (Engine.GetActiveSetName and Engine.GetActiveSetName()) or f.selected or State.activeSetName
        if button == "RightButton" then
            if name and name ~= "" and Engine.GetSetID(name) then
                OpenSetIconPicker("edit", name)
            else
                Fn.Print("Select a set first, or click New.")
            end
            return
        end
        if SF.editMode then
            SaveInlineEdit()
            return
        end
        if not name or name == "" or not Engine.GetSetID(name) then
            Fn.Print("Select a set first, or click New.")
            return
        end
        if Fn.InCombat and Fn.InCombat() then
            Fn.Print("Leave combat before saving a gear set.")
            return
        end
        local ignoredSlots = {}
        for i = 1, #Const.SLOTS do
            local slot = Const.SLOTS[i].id
            local included = SF.editIncluded[slot]
            if included == nil then
                -- Fall back to stored ignores when CharacterFrame checks were not shown.
                included = not (Engine.IsSlotIgnored and Engine.IsSlotIgnored(name, slot))
            end
            if not included then
                ignoredSlots[slot] = true
            end
        end
        local ok, err = Engine.SaveSet(name, nil, ignoredSlots)
        if not ok then
            Fn.Print("Save failed: " .. tostring(err))
            return
        end
        if Engine.SetActiveSetName then
            Engine.SetActiveSetName(name)
        else
            State.activeSetName = name
            State.currentSet = name
            State.isDirty = false
            State.manualOverride = false
        end
        f.selected = name
        Fn.Print("Saved set: " .. name)
        if SlotFlyout.SyncCharacterSlotChecks then
            SlotFlyout.SyncCharacterSlotChecks(name)
        end
        SlotFlyout.RefreshStrip()
        if ns.QuickBar and ns.QuickBar.Refresh then
            ns.QuickBar.Refresh()
        end
        if ns.Options and ns.Options.RefreshIfOpen then
            ns.Options.RefreshIfOpen()
        end
    end, 44)
    f.btnSave:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f.btnNew = MakeStripButton(f, "New", "Create a new gear set from currently equipped gear", function()
        SlotFlyout.ShowNewSetDialog()
    end, 40)
    f.btnDelete = MakeStripButton(f, "Delete", "Delete selected set", function()
        local name = (Engine.GetActiveSetName and Engine.GetActiveSetName()) or f.selected or State.activeSetName
        if not name or name == "" then
            Fn.Print("Select a set first.")
            return
        end
        StaticPopupDialogs["XIUSGEARSET_DELETE"] = {
            text = "Delete gear set \"%s\"?",
            button1 = YES or "Yes",
            button2 = NO or "No",
            OnAccept = function()
                Engine.DeleteSet(name)
                f.selected = nil
                if Engine.SetActiveSetName then
                    Engine.SetActiveSetName(nil, { keepOverride = true })
                else
                    State.activeSetName = nil
                    State.currentSet = nil
                end
                State.isDirty = false
                SlotFlyout.RefreshStrip()
            end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
        }
        StaticPopup_Show("XIUSGEARSET_DELETE", name)
    end, 48)
    f.btnAuto = MakeStripButton(f, "Auto", "Gear set automation rules (mount, swim, zone)", function()
        SlotFlyout.ToggleAutoPopover()
    end, 42)

    f.btnSave:SetPoint("LEFT", drop, "RIGHT", 4, 0)
    f.btnNew:SetPoint("LEFT", f.btnSave, "RIGHT", 2, 0)
    f.btnDelete:SetPoint("LEFT", f.btnNew, "RIGHT", 2, 0)
    f.btnAuto:SetPoint("LEFT", f.btnDelete, "RIGHT", 2, 0)

    SF.strip = f
    return f
end

function SF.RefreshStripBody()
    local db = State.db
    local f = EnsureStrip()
    if not db or db.enabled == false or db.showSetStrip == false then
        f:Hide()
        HideDropMenu()
        HideAutoPopover()
        return
    end
    local parent = _G.CharacterFrame or ParentFrame()
    if not (parent and parent:IsShown() and IsEquipmentTabShown()) then
        f:Hide()
        HideDropMenu()
        HideAutoPopover()
        return
    end

    if Fn.InCombat and Fn.InCombat() then
        return
    end
    f:SetParent(parent)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", 0, 2)
    f:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", 0, 2)

    -- Prefer explicit activeSetName; never wipe it just because gear was edited.
    local selected = (Engine.GetActiveSetName and Engine.GetActiveSetName())
        or State.activeSetName
        or f.selected
        or State.currentSet
    if (not selected or selected == "") and not State.isDirty then
        local sets = Engine.ListSets()
        for i = 1, #sets do
            if sets[i].equipped then
                selected = sets[i].name
                break
            end
        end
        if selected and Engine.SetActiveSetName then
            Engine.SetActiveSetName(selected, { keepDirty = true, keepOverride = true })
        end
    end

    local canSave = selected and selected ~= "" and Engine.GetSetID(selected)
    if canSave then
        f.selected = selected
        State.activeSetName = selected
        local dirty = State.isDirty and true or false
        local info = Engine.GetSetInfo and Engine.GetSetInfo(selected)
        local icon = info and info.icon
        if f.drop.icon then
            if icon then
                f.drop.icon:SetTexture(icon)
                f.drop.icon:Show()
                f.drop.text:SetPoint("LEFT", f.drop.icon, "RIGHT", 4, 0)
            else
                f.drop.icon:Hide()
                f.drop.text:SetPoint("LEFT", 6, 0)
            end
        end
        if dirty then
            f.drop.text:SetText(selected .. " *")
            f.drop.text:SetTextColor(1.0, 0.82, 0.35)
        else
            f.drop.text:SetText(selected)
            f.drop.text:SetTextColor(SF.LABEL_GOLD[1], SF.LABEL_GOLD[2], SF.LABEL_GOLD[3])
        end
        if f.btnSave then
            f.btnSave:Enable()
            if dirty then
                f.btnSave:SetText("|cffffd100Save|r")
            else
                f.btnSave:SetText("Save")
            end
        end
        if SlotFlyout.SyncCharacterSlotChecks then
            SlotFlyout.SyncCharacterSlotChecks(selected)
        end
    else
        f.selected = nil
        if f.drop.icon then
            f.drop.icon:Hide()
            f.drop.text:SetPoint("LEFT", 6, 0)
        end
        f.drop.text:SetText("<No Set>")
        f.drop.text:SetTextColor(0.65, 0.65, 0.68)
        if f.btnSave then
            f.btnSave:Disable()
            f.btnSave:SetText("Save")
        end
        if SlotFlyout.SyncCharacterSlotChecks then
            SlotFlyout.SyncCharacterSlotChecks(nil)
        end
    end
    f:Show()
end

-- Re-entrancy guarded (isRefreshingStrip) + pcall'd: nested OnShow / OnClick /
-- bag-update callbacks that reach RefreshStrip while it is already running are
-- dropped instead of recursing ("script ran too long").
function SlotFlyout.RefreshStrip()
    if SF.isRefreshingStrip then
        return
    end
    SF.isRefreshingStrip = true
    pcall(SF.RefreshStripBody)
    SF.isRefreshingStrip = false
    -- Do not Print here — AddMessage during equip/UI refresh stacks overflowed chat.
end

-- Debounce: any number of requests inside 0.05s run RefreshStrip exactly once
-- (bulk gear swaps fire dozens of BAG_UPDATE / UNIT_INVENTORY_CHANGED events).
function SF.RequestStripRefresh()
    if SF.stripTimerPending then
        return
    end
    if not (C_Timer and C_Timer.After) then
        SlotFlyout.RefreshStrip()
        return
    end
    SF.stripTimerPending = true
    C_Timer.After(0.05, function()
        SF.stripTimerPending = false
        SlotFlyout.RefreshStrip()
    end)
end

---------------------------------------------------------------------------
-- PaperDoll slot hover + slot hooks (defined before CharacterFrame OnShow)
---------------------------------------------------------------------------

local function SlotFrameName(slotInfo)
    return "Character" .. slotInfo.name
end

local function CanOpenOnHover()
    local db = State.db
    if not db or db.enabled == false or db.flyoutEnabled == false then
        return false
    end
    if SF.editMode then
        return false
    end
    -- Require Alt only when the option is on (default OFF = plain hover).
    if db.flyoutOnAlt then
        if not (IsAltKeyDown and IsAltKeyDown()) then
            return false
        end
    end
    return true
end

local function HookSlot(slotInfo)
    if SF.hookedSlots[slotInfo.id] then
        return
    end
    local frame = _G[SlotFrameName(slotInfo)]
    if not frame then
        return
    end
    SF.hookedSlots[slotInfo.id] = true
    SF.slotFrames[slotInfo.id] = frame

    frame:HookScript("OnEnter", function(self)
        if not CanOpenOnHover() then
            return
        end
        ShowFlyoutForSlot(slotInfo.id, self)
    end)
    frame:HookScript("OnLeave", function()
        ScheduleHide()
    end)
end

-- Attach hover flyouts + inline inclusion checkmarks once per slot.
local function HookAllSlots()
    if Fn.InCombat and Fn.InCombat() then
        return
    end
    for i = 1, #Const.SLOTS do
        HookSlot(Const.SLOTS[i])
    end
    EnsureAllSlotChecks()
    if SF.editMode then
        SetSlotChecksVisible(true)
    end
end

-- Public aliases so OnShow hooks never resolve a nil global upvalue.
Fn.HookAllSlots = HookAllSlots
SlotFlyout.HookAllSlots = HookAllSlots

SF._hookedFrames = SF._hookedFrames or {}

local function HookCharacterSheetVisibility()
    local RefreshSoon = SF.RequestStripRefresh

    local function OnCharacterShow()
        local hook = SlotFlyout.HookAllSlots or Fn.HookAllSlots
        if hook then
            hook()
        end
        RefreshSoon()
    end

    local function OnCharacterHide()
        HideAllTransientUI()
        ExitInlineEdit()
        if SF.strip then
            SF.strip:Hide()
        end
    end

    local hooked = SF._hookedFrames
    local cf = _G.CharacterFrame
    if cf and not hooked[cf] then
        hooked[cf] = true
        cf:HookScript("OnShow", OnCharacterShow)
        cf:HookScript("OnHide", OnCharacterHide)
    end

    local pdf = _G.PaperDollFrame
    if pdf and not hooked[pdf] then
        hooked[pdf] = true
        pdf:HookScript("OnShow", RefreshSoon)
        pdf:HookScript("OnHide", OnCharacterHide)
    end

    -- CharacterFrameTab1..N — hide on Reputation / Currency / etc.
    for i = 1, 8 do
        local tab = _G["CharacterFrameTab" .. i]
        if tab and not hooked[tab] then
            hooked[tab] = true
            tab:HookScript("OnClick", RefreshSoon)
        end
    end
end

local function ThrottledStripRefresh()
    SF.RequestStripRefresh()
end

function SlotFlyout.OnLogin()
    DestroyLegacyEditor()
    HookAllSlots()
    HookCharacterSheetVisibility()

    -- InventoryCache gear bus replaces PLAYER_EQUIPMENT_CHANGED.
    if Fn.Inventory then
        Fn.Inventory()
    end
    if Fn.RegisterCoreCallback and not SF._gearBound then
        Fn.RegisterCoreCallback("Gear", "XiusGearSet.SlotFlyout", function()
            ThrottledStripRefresh()
        end)
        SF._gearBound = true
    end

    local watcher = CreateFrame("Frame")
    SF.watcher = watcher
    watcher:RegisterEvent("ADDON_LOADED")
    watcher:RegisterEvent("EQUIPMENT_SETS_CHANGED")
    -- Bulk gear swaps spam these; ThrottledStripRefresh coalesces them (0.05s).
    if Fn.RegisterCoreCallback then
        Fn.RegisterCoreCallback("Inventory", "XiusGearSet.SlotFlyoutInv", function()
            if _G.CharacterFrame and _G.CharacterFrame.IsShown and _G.CharacterFrame:IsShown() then
                ThrottledStripRefresh()
            end
        end)
    else
        watcher:RegisterEvent("BAG_UPDATE_DELAYED")
        if watcher.RegisterUnitEvent then
            pcall(watcher.RegisterUnitEvent, watcher, "UNIT_INVENTORY_CHANGED", "player")
        else
            watcher:RegisterEvent("UNIT_INVENTORY_CHANGED")
        end
    end
    watcher:SetScript("OnEvent", function(self, event, name)
        if event == "ADDON_LOADED" then
            if not Fn.IsSecret(name) and (name == "Blizzard_CharacterUI" or name == "Blizzard_UIPanels_Game") then
                local hook = SlotFlyout.HookAllSlots or Fn.HookAllSlots
                if hook then
                    hook()
                end
                HookCharacterSheetVisibility()
                SlotFlyout.RefreshStrip()
                if _G.CharacterFrame and _G.PaperDollFrame then
                    self:UnregisterEvent("ADDON_LOADED")
                end
            end
            return
        end
        if State.db and State.db.enabled == false then
            return
        end
        if (event == "BAG_UPDATE_DELAYED" or event == "UNIT_INVENTORY_CHANGED")
            and not (_G.CharacterFrame and _G.CharacterFrame.IsShown and _G.CharacterFrame:IsShown()) then
            return
        end
        if event == "UNIT_INVENTORY_CHANGED" and name ~= nil and (Fn.IsSecret(name) or name ~= "player") then
            return
        end
        ThrottledStripRefresh()
    end)

    if CharacterFrame and CharacterFrame:IsShown() then
        SlotFlyout.RefreshStrip()
    end
end

function SlotFlyout.Refresh()
    SlotFlyout.RefreshStrip()
    local f = SF.flyout
    if not f or not f:IsShown() or not f.slot or Fn.InCombat() then return end
    local db = State.db
    if not db or db.enabled == false or (not f.fromQuickBar and db.flyoutEnabled == false) then
        HideFlyout()
    else
        ShowFlyoutForSlot(f.slot, f.anchor, f.fromQuickBar and SF._qbOpts or nil)
    end
end

UI.RefreshStrip = SlotFlyout.RefreshStrip
