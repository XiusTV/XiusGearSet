--[[
    Xius Gear Set — QuickBar
    Independently movable / right-click-lockable mini bar (no XiusCore Unlock
    Frames required). Modern / Forever API.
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

local State = ns.State
local Const = ns.Const
local Fn = ns.Fn
local Engine = ns.Engine
local QuickBar = ns.QuickBar

-- Hot helpers hang on ns so this chunk stays under the 140-local budget.
local QB = ns._quickBar or {}
ns._quickBar = QB
QB.BTN = 36
QB.GAP = 4
QB.LOCK_SIZE = 16
QB.TEX_LOCKED_UP = "Interface\\Buttons\\LockButton-Locked-Up"
QB.TEX_LOCKED_DOWN = "Interface\\Buttons\\LockButton-Locked-Down"
QB.TEX_UNLOCKED_UP = "Interface\\Buttons\\LockButton-Unlocked-Up"
QB.TEX_UNLOCKED_DOWN = "Interface\\Buttons\\LockButton-Unlocked-Down"
QB.TEX_HILIGHT = "Interface\\Buttons\\UI-Common-MouseHilight"
QB.setButtons = QB.setButtons or {}
QB.trinketButtons = QB.trinketButtons or {}
QB.flyoutOpensUp = QB.flyoutOpensUp ~= false

local BTN, GAP = QB.BTN, QB.GAP
local setButtons, trinketButtons = QB.setButtons, QB.trinketButtons

---------------------------------------------------------------------------
-- Lock state (db.barLocked; migrates legacy quickBarLocked)
---------------------------------------------------------------------------

function QuickBar.IsLocked()
    local db = State.db
    if not db then
        return false
    end
    if db.barLocked == nil and db.quickBarLocked ~= nil then
        db.barLocked = db.quickBarLocked and true or false
        db.quickBarLocked = nil
    end
    return db.barLocked and true or false
end

local function NotifyOptions()
    local Lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if not Lib or not Lib.frame or not Lib.frame:IsShown() then
        return
    end
    if Lib.page ~= "GearSet" then
        return
    end
    if Lib.RefreshPage then
        pcall(Lib.RefreshPage, Lib)
    elseif Lib.ShowPage then
        pcall(Lib.ShowPage, Lib, "GearSet", true)
    end
end

function QB.SmartTooltipAnchor(owner)
    local target = owner or QB.bar
    local cy
    if target and target.GetCenter then
        local _, y = target:GetCenter()
        cy = Fn.SafeNum(y)
    end
    local uiH = Fn.SafeNum(UIParent and UIParent.GetHeight and UIParent:GetHeight())
    if cy and uiH and cy >= (uiH * 0.5) then
        return "ANCHOR_BOTTOM"
    end
    return "ANCHOR_TOP"
end

function QB.AnchorRowTooltip(row, flyout)
    if not GameTooltip or not row or not flyout then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    local flyRight = Fn.SafeNum(flyout.GetRight and flyout:GetRight())
    local uiRight = Fn.SafeNum(UIParent and UIParent.GetRight and UIParent:GetRight())
    if flyRight and uiRight and (uiRight - flyRight) < 220 then
        GameTooltip:SetPoint("RIGHT", flyout, "LEFT", -6, 0)
    else
        GameTooltip:SetPoint("LEFT", flyout, "RIGHT", 6, 0)
    end
end

local function ShowBarTooltip(owner)
    if not GameTooltip then
        return
    end
    GameTooltip:SetOwner(owner, QB.SmartTooltipAnchor(owner))
    GameTooltip:AddLine("Xius Gear", Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
    if QuickBar.IsLocked() then
        GameTooltip:AddLine("Status: |cffffd100Locked|r", 0.75, 0.75, 0.78)
        GameTooltip:AddLine("Right-Click or click padlock to Unlock", 0.7, 0.7, 0.72)
    else
        GameTooltip:AddLine("Status: |cff66ff66Unlocked|r", 0.75, 0.75, 0.78)
        GameTooltip:AddLine("Left-Drag to Move | Right-Click or click padlock to Lock", 0.7, 0.7, 0.72)
    end
    GameTooltip:Show()
end

local function UpdateLockVisual()
    local bar = QB.bar
    if not bar then
        return
    end
    local locked = QuickBar.IsLocked()
    local btn = bar.lockButton
    if btn then
        if locked then
            btn:SetNormalTexture(QB.TEX_LOCKED_UP)
            btn:SetPushedTexture(QB.TEX_LOCKED_DOWN)
        else
            btn:SetNormalTexture(QB.TEX_UNLOCKED_UP)
            btn:SetPushedTexture(QB.TEX_UNLOCKED_DOWN)
        end
        btn:Show()
        if GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner() == btn then
            ShowBarTooltip(btn)
        elseif GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(btn) then
            ShowBarTooltip(btn)
        end
    end
    -- Theme-driven border (class-colored in Blizzard Modern, gold/bronze in Blizzard Classic); softer alpha while unlocked.
    if bar.SetBackdropBorderColor then
        local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
        local cr, cg, cb = 0.86, 0.72, 0.34
        if lib and lib.GetThemeAccent then
            cr, cg, cb = lib:GetThemeAccent()
        elseif _G.XiusUI and _G.XiusUI.Media and _G.XiusUI.Media.GetClassColor then
            cr, cg, cb = _G.XiusUI.Media:GetClassColor(cr, cg, cb)
        end
        if locked then
            bar:SetBackdropBorderColor(cr, cg, cb, 0.92)
        else
            bar:SetBackdropBorderColor(cr, cg, cb, 0.55)
        end
    end
    if bar.title then
        if locked then
            bar.title:SetText("Xius Gear")
        else
            bar.title:SetText("Xius Gear  |cffaaaaaa(Unlocked)|r")
        end
    end
end

local function ApplyLock()
    local bar = QB.bar
    if not bar then
        return
    end
    local locked = QuickBar.IsLocked()
    bar:EnableMouse(true)
    bar:SetMovable(true)
    bar:SetClampedToScreen(true)
    if locked then
        bar:RegisterForDrag()
    else
        bar:RegisterForDrag("LeftButton")
    end
    if bar.header then
        bar.header:EnableMouse(true)
        if locked then
            bar.header:RegisterForDrag()
        else
            bar.header:RegisterForDrag("LeftButton")
        end
    end
    UpdateLockVisual()
end

function QuickBar.SetLocked(locked, silent)
    local db = State.db
    if not db then
        return
    end
    db.barLocked = locked and true or false
    db.quickBarLocked = nil
    ApplyLock()
    if not silent then
        if DEFAULT_CHAT_FRAME then
            local status = db.barLocked and "Bar Locked" or "Bar Unlocked"
            DEFAULT_CHAT_FRAME:AddMessage(Const.CHAT_PREFIX .. " " .. status)
        end
    end
    NotifyOptions()
end

function QuickBar.ToggleLock()
    QuickBar.SetLocked(not QuickBar.IsLocked())
end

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

local function StyleBar(frame)
    if frame.SetBackdrop then
        local lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
        if lib and lib.ApplyFrameTheme then
            lib:ApplyFrameTheme(frame, "compact")
            return
        end
        frame:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        -- Dark translucent fill + class-colored edge (bronze/gold fallback).
        local cr, cg, cb = 0.72, 0.58, 0.28
        if _G.XiusUI and _G.XiusUI.Media and _G.XiusUI.Media.GetClassColor then
            cr, cg, cb = _G.XiusUI.Media:GetClassColor(cr, cg, cb)
        end
        frame:SetBackdropColor(0.07, 0.06, 0.06, 0.84)
        frame:SetBackdropBorderColor(cr, cg, cb, 0.92)
        return
    end
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    Paint(bg, Const.CHARCOAL[1], Const.CHARCOAL[2], Const.CHARCOAL[3], 0.92)
end

local function EnsureCooldown(btn)
    if btn.cd then
        return btn.cd
    end
    local cd = CreateFrame("Cooldown", nil, btn, "CooldownFrameTemplate")
    cd:SetAllPoints()
    cd:SetDrawEdge(false)
    cd:EnableMouse(false)
    btn.cd = cd
    return cd
end

local function SetCooldown(btn, start, duration)
    local cd = EnsureCooldown(btn)
    if start and duration and duration > 0 and (start + duration) > GetTime() then
        cd:SetCooldown(start, duration)
        cd:Show()
    else
        cd:Clear()
        cd:Hide()
    end
    Fn.MakeClickThrough(cd)
end

local function MakeIconButton(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    local glow = b:CreateTexture(nil, "BACKGROUND")
    glow:SetAllPoints()
    Paint(glow, Const.GOLD[1], Const.GOLD[2], Const.GOLD[3], 0.95)
    glow:Hide()
    b.glow = glow
    local border = b:CreateTexture(nil, "BACKGROUND")
    border:SetAllPoints()
    Paint(border, Const.BORDER[1], Const.BORDER[2], Const.BORDER[3], 0.9)
    b.border = border
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.icon = icon
    return b
end

---------------------------------------------------------------------------
-- Drag / position
---------------------------------------------------------------------------

local function SavePosition()
    local db = State.db
    local bar = QB.bar
    if not db or not bar then
        return
    end
    local point, _, relPoint, x, y = bar:GetPoint(1)
    db.quickBarPoint = { point = point, relPoint = relPoint, x = x, y = y }
    _G.XiusCore.Mover:SyncSavedPosition("GearSet", point, relPoint, x, y)
end

local function RestorePosition()
    local db = State.db
    local bar = QB.bar
    if _G.XiusCore.Mover:Defer("GearSetRestore", RestorePosition) then return end
    bar:ClearAllPoints()
    if db and db.quickBarPoint and db.quickBarPoint.point then
        local p = db.quickBarPoint
        bar:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
    else
        bar:SetPoint("CENTER", UIParent, "CENTER", 0, -180)
    end
end

local function BeginDrag(bar)
    if QuickBar.IsLocked() or Fn.InCombat() then
        return
    end
    bar:StartMoving()
    QB.dragging = true
end

local function EndDrag(bar)
    if _G.XiusCore.Mover:Defer("GearSetStop", function() EndDrag(bar) end) then return end
    if not QB.dragging then
        bar:StopMovingOrSizing()
        return
    end
    QB.dragging = false
    bar:StopMovingOrSizing()
    SavePosition()
end

local function WireIconDrag(btn)
    btn:RegisterForDrag("LeftButton")
    btn:SetScript("OnDragStart", function()
        local bar = QB.bar
        if bar then
            BeginDrag(bar)
        end
    end)
    btn:SetScript("OnDragStop", function()
        local bar = QB.bar
        if bar then
            EndDrag(bar)
        end
    end)
end

---------------------------------------------------------------------------
-- Bar construction
---------------------------------------------------------------------------

local function EnsureBar()
    if QB.bar then
        return QB.bar
    end
    local f = CreateFrame("Frame", "XiusGearSetQuickBar", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(200, BTN + 12)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self)
        BeginDrag(self)
    end)
    f:SetScript("OnDragStop", function(self)
        EndDrag(self)
    end)
    f:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            QuickBar.ToggleLock()
        end
    end)
    f:SetScript("OnEnter", function(self)
        ShowBarTooltip(self)
    end)
    f:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    StyleBar(f)

    -- Header hit region (title + drag). Padlock sits on the right.
    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", 4, -1)
    header:SetPoint("TOPRIGHT", -(QB.LOCK_SIZE + 6), -1)
    header:SetHeight(16)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function()
        BeginDrag(f)
    end)
    header:SetScript("OnDragStop", function()
        EndDrag(f)
    end)
    header:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            QuickBar.ToggleLock()
        end
    end)
    header:SetScript("OnEnter", function(self)
        ShowBarTooltip(self)
    end)
    header:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    f.header = header

    local title = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    title:SetPoint("LEFT", 2, 0)
    title:SetPoint("RIGHT", header, "RIGHT", -2, 0)
    title:SetJustifyH("LEFT")
    title:SetTextColor(Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
    title:SetText("Xius Gear")
    f.title = title

    -- Blizzard closed/open padlock button (LockButton-*).
    local lockBtn = CreateFrame("Button", nil, f)
    lockBtn:SetSize(QB.LOCK_SIZE, QB.LOCK_SIZE)
    lockBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -2)
    lockBtn:SetFrameLevel((f:GetFrameLevel() or 1) + 6)
    lockBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    lockBtn:SetNormalTexture(QB.TEX_UNLOCKED_UP)
    lockBtn:SetPushedTexture(QB.TEX_UNLOCKED_DOWN)
    lockBtn:SetHighlightTexture(QB.TEX_HILIGHT, "ADD")
    lockBtn:SetScript("OnClick", function()
        QuickBar.ToggleLock()
    end)
    lockBtn:SetScript("OnEnter", function(self)
        ShowBarTooltip(self)
        if GameTooltip then
            GameTooltip:Show()
        end
    end)
    lockBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    f.lockButton = lockBtn

    QB.bar = f
    RestorePosition()
    ApplyLock()

    -- XiusCore Unlock Frames still works alongside right-click lock.
    local Lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if Lib and Lib.RegisterMover then
        Lib:RegisterMover("GearSet", f, "Gear Set Quick Bar", nil, function()
            State.db.quickBarPoint = nil
            RestorePosition()
        end, SavePosition)
    end

    return f
end

---------------------------------------------------------------------------
-- Single Set Selector + flyout drawer (never expands to multiple set buttons)
---------------------------------------------------------------------------

local function HideLegacySetButtons()
    for i = 1, #setButtons do
        local b = setButtons[i]
        if b then
            b:Hide()
            b.setName = nil
        end
    end
end

local function GetSelectorSetName()
    local active = Engine.GetActiveSetName and Engine.GetActiveSetName()
    if active and Engine.GetSetID(active) then
        return active, true
    end
    if State.currentSet and Engine.GetSetID(State.currentSet) then
        return State.currentSet, true
    end
    local db = State.db
    local def = db and db.quickBarDefaultSet
    if type(def) == "string" and def ~= "" and Engine.GetSetID(def) then
        return def, false
    end
    return nil, false
end

-- Arrow points the same way the flyout opens: up (pi) above bar, down (0) below.
local function SetSelectorArrowDir(opensUp)
    local sel = QB.setSelector
    local arrow = sel and sel.arrow
    if not arrow or not arrow.SetRotation then
        return
    end
    if opensUp == nil then
        opensUp = QB.flyoutOpensUp ~= false
    end
    arrow:SetRotation(opensUp and math.pi or 0)
end

local function EnsureSelectorArrow(btn)
    local arrow = btn.arrow
    -- Migrate legacy Unicode FontString arrows (missing-glyph ▯ boxes).
    if arrow and not arrow.SetRotation then
        if arrow.Hide then
            arrow:Hide()
        end
        arrow = nil
        btn.arrow = nil
    end
    if arrow then
        return arrow
    end
    arrow = btn:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(10, 10)
    arrow:SetPoint("BOTTOMRIGHT", -2, 2)
    arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    arrow:SetVertexColor(1.0, 0.82, 0.0, 0.95)
    arrow:SetRotation(math.pi)
    btn.arrow = arrow
    return arrow
end

local function HideSelectorTooltip()
    if GameTooltip then
        GameTooltip:Hide()
    end
end

-- Tooltip for the Set Selector button. Only shown while the set flyout is closed
-- so it never covers the open set list.
local function ShowSelectorTooltip(sel)
    if not GameTooltip or not sel then
        return
    end
    if QB.setFlyout and QB.setFlyout:IsShown() then
        GameTooltip:Hide()
        return
    end
    GameTooltip:SetOwner(sel, QB.SmartTooltipAnchor(sel))
    GameTooltip:ClearLines()
    GameTooltip:AddLine("Set Selector", Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
    local name = sel.setName
    if name and name ~= "" then
        GameTooltip:AddLine("Current set: |cffffffff" .. name .. "|r", 0.75, 0.75, 0.78)
    else
        GameTooltip:AddLine("No gear set selected", 0.75, 0.75, 0.78)
    end
    GameTooltip:AddLine("Left-Click: open / close the set list", 0.7, 0.7, 0.72)
    GameTooltip:AddLine("Right-Click: lock / unlock the bar", 0.7, 0.7, 0.72)
    GameTooltip:Show()
end

local function ShowFlyoutRowTooltip(row)
    local f = QB.setFlyout
    if not GameTooltip or not row or not row.setName or not f then
        return
    end
    QB.AnchorRowTooltip(row, f)
    GameTooltip:ClearLines()
    GameTooltip:AddLine(row.setName, Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
    GameTooltip:AddLine("Left-Click to equip", 0.7, 0.7, 0.72)
    GameTooltip:AddLine("Right-Click to edit icon / slots", 0.7, 0.7, 0.72)
    GameTooltip:Show()
end

local function ShowFlyoutEditTooltip(btn)
    if not GameTooltip or not btn then
        return
    end
    GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()
    GameTooltip:AddLine("Edit set", Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
    GameTooltip:AddLine("Change the name, icon and slots of this set.", 0.7, 0.7, 0.72)
    GameTooltip:Show()
end

local function HideSetFlyout()
    if QB.setFlyout then
        QB.setFlyout:Hide()
    end
    HideSelectorTooltip()
    -- Keep pointing toward the last/default open side while closed.
    SetSelectorArrowDir(QB.flyoutOpensUp ~= false)
end

local function HideSpecFlyout()
    if QB.specFlyout then
        QB.specFlyout:Hide()
    end
    if GameTooltip then
        GameTooltip:Hide()
    end
    local sb = QB.specButton
    if sb and sb.arrow and sb.arrow.SetRotation then
        sb.arrow:SetRotation((QB.specFlyoutOpensUp ~= false) and math.pi or 0)
    end
end

local function EnsureSetFlyout()
    if QB.setFlyout then
        return QB.setFlyout
    end
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Frame", "XiusGearSetQuickSetFlyout", UIParent, template)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(210)
    f:EnableMouse(true)
    f:Hide()
    f.buttons = {}
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        local cr, cg, cb = 0.72, 0.58, 0.28
        if _G.XiusUI and _G.XiusUI.Media and _G.XiusUI.Media.GetClassColor then
            cr, cg, cb = _G.XiusUI.Media:GetClassColor(cr, cg, cb)
        end
        f:SetBackdropColor(0.07, 0.06, 0.06, 0.84)
        f:SetBackdropBorderColor(cr, cg, cb, 0.92)
    end
    local Lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if Lib and Lib.ApplyDarkBackdrop then
        pcall(Lib.ApplyDarkBackdrop, Lib, f, true)
        if f.SetBackdropColor then
            f:SetBackdropColor(0.07, 0.06, 0.06, 1)
        end
    end
    f:SetScript("OnLeave", function(self)
        if C_Timer and C_Timer.After then
            C_Timer.After(0.15, function()
                if not self:IsShown() then
                    return
                end
                if self:IsMouseOver() then
                    return
                end
                local sel = QB.setSelector
                if sel and sel.IsMouseOver and sel:IsMouseOver() then
                    return
                end
                HideSetFlyout()
            end)
        end
    end)
    QB.setFlyout = f
    return f
end

local function OpenSetFlyout()
    local sel = QB.setSelector
    if not sel then
        return
    end
    HideSpecFlyout()
    -- Flyout owns the screen — never let the selector tooltip cover rows.
    HideSelectorTooltip()
    local f = EnsureSetFlyout()
    local sets = Engine.ListSets()
    local rowH = 22
    local width = 200
    local active = Engine.GetActiveSetName and Engine.GetActiveSetName()
    for i = 1, max(#f.buttons, #sets) do
        local b = f.buttons[i]
        if not b then
            b = CreateFrame("Button", nil, f)
            b:SetHeight(rowH)
            b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            local accent = b:CreateTexture(nil, "BACKGROUND")
            accent:SetWidth(2)
            accent:SetPoint("TOPLEFT", 0, 0)
            accent:SetPoint("BOTTOMLEFT", 0, 0)
            Paint(accent, Const.GOLD[1], Const.GOLD[2], Const.GOLD[3], 1)
            accent:Hide()
            b.accent = accent
            local activeBg = b:CreateTexture(nil, "BACKGROUND")
            activeBg:SetPoint("TOPLEFT", 2, 0)
            activeBg:SetPoint("BOTTOMRIGHT", 0, 0)
            Paint(activeBg, Const.GOLD[1], Const.GOLD[2], Const.GOLD[3], 0.12)
            activeBg:Hide()
            b.activeBg = activeBg
            local icon = b:CreateTexture(nil, "ARTWORK")
            icon:SetSize(16, 16)
            icon:SetPoint("LEFT", 6, 0)
            icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            b.icon = icon
            local edit = CreateFrame("Button", nil, b)
            edit:SetSize(16, 16)
            edit:SetPoint("RIGHT", -4, 0)
            edit:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
            edit:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
            edit:SetScript("OnClick", function(self)
                local row = self:GetParent()
                if row and row.setName and ns.SlotFlyout and ns.SlotFlyout.OpenSetIconPicker then
                    HideSetFlyout()
                    ns.SlotFlyout.OpenSetIconPicker(row.setName)
                end
            end)
            edit:SetScript("OnEnter", function(self)
                ShowFlyoutEditTooltip(self)
                if GameTooltip then
                    GameTooltip:Show()
                end
            end)
            edit:SetScript("OnLeave", function()
                if GameTooltip then
                    GameTooltip:Hide()
                end
            end)
            b.editBtn = edit
            -- Real Blizzard check — never Unicode ✓ / ✔ / ● (missing-glyph ▯).
            local check = b:CreateTexture(nil, "OVERLAY")
            check:SetSize(14, 14)
            check:SetPoint("RIGHT", edit, "LEFT", -2, 0)
            check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            check:SetVertexColor(1.0, 0.82, 0.0, 1)
            check:Hide()
            b.check = check
            local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetPoint("LEFT", icon, "RIGHT", 6, 0)
            fs:SetPoint("RIGHT", check, "LEFT", -4, 0)
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(false)
            b.label = fs
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            Paint(hl, Const.GOLD[1], Const.GOLD[2], Const.GOLD[3], 0.22)
            b:SetScript("OnClick", function(self, button)
                if not self.setName then
                    return
                end
                if button == "RightButton" then
                    HideSetFlyout()
                    if ns.SlotFlyout and ns.SlotFlyout.OpenSetIconPicker then
                        ns.SlotFlyout.OpenSetIconPicker(self.setName)
                    end
                    return
                end
                Engine.EquipSet(self.setName)
                HideSetFlyout()
                QuickBar.Refresh()
            end)
            b:SetScript("OnEnter", function(self)
                ShowFlyoutRowTooltip(self)
                if GameTooltip then
                    GameTooltip:Show()
                end
            end)
            b:SetScript("OnLeave", function(self)
                if GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner() == f then
                    GameTooltip:Hide()
                elseif GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(f) then
                    GameTooltip:Hide()
                elseif GameTooltip then
                    GameTooltip:Hide()
                end
                if C_Timer and C_Timer.After then
                    C_Timer.After(0.15, function()
                        local fly = QB.setFlyout
                        if fly and fly:IsShown() and not fly:IsMouseOver() then
                            local sel = QB.setSelector
                            if not (sel and sel:IsMouseOver()) then
                                HideSetFlyout()
                            end
                        end
                    end)
                end
            end)
            f.buttons[i] = b
        end
        -- Migrate older rows that still use Unicode marks / lack check texture.
        if b and not b.check then
            local edit = b.editBtn
            local check = b:CreateTexture(nil, "OVERLAY")
            check:SetSize(14, 14)
            if edit then
                check:SetPoint("RIGHT", edit, "LEFT", -2, 0)
            else
                check:SetPoint("RIGHT", -22, 0)
            end
            check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            check:SetVertexColor(1.0, 0.82, 0.0, 1)
            check:Hide()
            b.check = check
            if b.label then
                b.label:ClearAllPoints()
                b.label:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
                b.label:SetPoint("RIGHT", check, "LEFT", -4, 0)
                b.label:SetJustifyH("LEFT")
            end
        end
        if not b.accent then
            local accent = b:CreateTexture(nil, "BACKGROUND")
            accent:SetWidth(2)
            accent:SetPoint("TOPLEFT", 0, 0)
            accent:SetPoint("BOTTOMLEFT", 0, 0)
            Paint(accent, Const.GOLD[1], Const.GOLD[2], Const.GOLD[3], 1)
            accent:Hide()
            b.accent = accent
        end
        if not b.activeBg then
            local activeBg = b:CreateTexture(nil, "BACKGROUND")
            activeBg:SetPoint("TOPLEFT", 2, 0)
            activeBg:SetPoint("BOTTOMRIGHT", 0, 0)
            Paint(activeBg, Const.GOLD[1], Const.GOLD[2], Const.GOLD[3], 0.12)
            activeBg:Hide()
            b.activeBg = activeBg
        end
        if i <= #sets then
            local s = sets[i]
            local isActive = s.equipped or active == s.name
            b.setName = s.name
            b.icon:SetTexture(s.icon or Const.QUESTION)
            b.label:SetText(s.name)
            if isActive then
                b.label:SetTextColor(Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
                if b.check then
                    b.check:Show()
                end
                if b.accent then
                    b.accent:Show()
                end
                if b.activeBg then
                    b.activeBg:Show()
                end
            else
                b.label:SetTextColor(0.92, 0.92, 0.94)
                if b.check then
                    b.check:Hide()
                end
                if b.accent then
                    b.accent:Hide()
                end
                if b.activeBg then
                    b.activeBg:Hide()
                end
            end
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 4, -4 - (i - 1) * rowH)
            b:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * rowH)
            b:Show()
        else
            b.setName = nil
            b:Hide()
        end
    end
    local flyH
    if #sets == 0 then
        flyH = 36
        f:SetSize(width, flyH)
        if not f.emptyFs then
            f.emptyFs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            f.emptyFs:SetPoint("CENTER")
            f.emptyFs:SetTextColor(0.7, 0.7, 0.72)
        end
        f.emptyFs:SetText("No gear sets yet")
        f.emptyFs:Show()
    else
        if f.emptyFs then
            f.emptyFs:Hide()
        end
        flyH = 8 + #sets * rowH
        f:SetSize(width, flyH)
    end
    -- Prefer opening above; flip below when there is not enough screen space.
    local opensUp = true
    local selTop = Fn.SafeNum(sel.GetTop and sel:GetTop())
    local uiTop = Fn.SafeNum(UIParent.GetTop and UIParent:GetTop())
    local selBot = Fn.SafeNum(sel.GetBottom and sel:GetBottom())
    local uiBot = Fn.SafeNum(UIParent.GetBottom and UIParent:GetBottom())
    if selTop and uiTop and (uiTop - selTop) < (flyH + 8) then
        local roomBelow = (selBot and uiBot) and (selBot - uiBot) or 0
        if roomBelow >= (flyH + 8) then
            opensUp = false
        end
    end
    QB.flyoutOpensUp = opensUp
    f:ClearAllPoints()
    if opensUp then
        f:SetPoint("BOTTOM", sel, "TOP", 0, 6)
    else
        f:SetPoint("TOP", sel, "BOTTOM", 0, -6)
    end
    f:Show()
    f:Raise()
    SetSelectorArrowDir(opensUp)
    -- Keep button tooltip hidden while the flyout list is open so it never overlaps rows.
    HideSelectorTooltip()
end

local function ToggleSetFlyout()
    local f = QB.setFlyout
    if f and f:IsShown() then
        HideSetFlyout()
    else
        OpenSetFlyout()
    end
end

local function RefreshSetSelector()
    HideLegacySetButtons()
    local bar = QB.bar
    if not bar then
        return 0
    end
    local b = QB.setSelector
    if not b then
        b = MakeIconButton(bar, BTN)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        WireIconDrag(b)
        EnsureSelectorArrow(b)
        b:SetScript("OnClick", function(_, button)
            if button == "RightButton" then
                QuickBar.ToggleLock()
                return
            end
            ToggleSetFlyout()
        end)
        b:SetScript("OnEnter", function(self)
            OpenSetFlyout()
            if not (QB.setFlyout and QB.setFlyout:IsShown()) then
                ShowSelectorTooltip(self)
            end
        end)
        b:SetScript("OnLeave", function(self)
            if self:IsMouseOver() then
                if not (QB.setFlyout and QB.setFlyout:IsShown()) then
                    ShowSelectorTooltip(self)
                end
                return
            end
            HideSelectorTooltip()
            if C_Timer and C_Timer.After then
                C_Timer.After(0.15, function()
                    local f = QB.setFlyout
                    if f and f:IsShown() and not f:IsMouseOver() then
                        local sel = QB.setSelector
                        if not (sel and sel:IsMouseOver()) then
                            HideSetFlyout()
                        end
                    end
                end)
            end
        end)
        QB.setSelector = b
    end
    local name = GetSelectorSetName()
    b.setName = name
    local info = name and Engine.GetSetInfo(name)
    local tex = (info and info.icon) or Const.SET_ICONS[1] or Const.QUESTION
    b.icon:SetTexture(tex)
    b.icon:SetVertexColor(1, 1, 1)
    if name and ((info and info.equipped) or State.currentSet == name or State.activeSetName == name) then
        b.glow:Show()
        if b.border then
            b.border:Hide()
        end
    else
        b.glow:Hide()
        if b.border then
            b.border:Show()
        end
    end
    EnsureSelectorArrow(b)
    SetSelectorArrowDir(QB.flyoutOpensUp ~= false)
    b:Show()
    return 1
end

-- Quick-swap equipment slots shown beside the single Set Selector.
QB._quickSlots = QB._quickSlots or {}
local QUICK_DEFAULTS = { 13, 14, 16, 17 }

local function BuildQuickEquipSlots()
    local db = State.db
    if not db then
        return QUICK_DEFAULTS
    end
    local slots = QB._quickSlots
    wipe(slots)
    -- Legacy master toggle still wins when explicitly false.
    if db.quickBarShowTrinkets == false then
        return slots
    end
    if db.quickBarSlotTrinket1 ~= false then
        slots[#slots + 1] = 13
    end
    if db.quickBarSlotTrinket2 ~= false then
        slots[#slots + 1] = 14
    end
    if db.quickBarSlotMainHand ~= false then
        slots[#slots + 1] = 16
    end
    if db.quickBarSlotOffHand ~= false then
        slots[#slots + 1] = 17
    end
    return slots
end

QB.TRINKET_SLOTS = QB.TRINKET_SLOTS or { 13, 14, 16, 17 }

local function SafeInvTexture(invSlot)
    if not GetInventoryItemTexture then
        return nil
    end
    local ok, tex = pcall(GetInventoryItemTexture, "player", invSlot)
    -- Retail returns a fileID (number) or path string; both are valid for SetTexture.
    if not ok or Fn.IsSecret(tex) then
        return nil
    end
    local t = type(tex)
    if t == "string" or t == "number" then
        return tex
    end
    return nil
end

local function SafeInvLink(invSlot)
    if not GetInventoryItemLink then
        return nil
    end
    local ok, link = pcall(GetInventoryItemLink, "player", invSlot)
    if not ok or Fn.IsSecret(link) or type(link) ~= "string" then
        return nil
    end
    return link
end

local function EmptySlotTexture(invSlot)
    local info = Const.SLOT_BY_ID[invSlot]
    local slotName = info and info.name
    if GetInventorySlotInfo and slotName then
        local ok, _, emptyTex = pcall(GetInventorySlotInfo, slotName)
        if ok and emptyTex and not Fn.IsSecret(emptyTex) then
            return emptyTex
        end
    end
    return Const.QUESTION
end

local function OpenQuickBarFlyout(btn, notifyEmpty)
    if not btn or not btn.invSlot then
        return
    end
    local SF = ns.SlotFlyout
    if SF and SF.OpenQuickBarSlot then
        SF.OpenQuickBarSlot(btn.invSlot, btn, notifyEmpty and true or false)
    elseif SF and SF.OpenSlot then
        SF.OpenSlot(btn.invSlot, btn)
    end
end

local function ShowSlotTooltip(btn)
    if not GameTooltip or not btn or not btn.invSlot then
        return
    end
    local SF = ns.SlotFlyout
    -- Prefer side-by-side beside the open flyout column (never covers icons).
    local beside = SF and SF.IsQuickBarFlyoutOpen and SF.IsQuickBarFlyoutOpen()
        and SF.AnchorTooltipBesideFlyout and SF.AnchorTooltipBesideFlyout()
    if not beside then
        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    end
    local shown = false
    if GameTooltip.SetInventoryItem then
        local ok, hasItem = pcall(GameTooltip.SetInventoryItem, GameTooltip, "player", btn.invSlot)
        shown = (ok and hasItem) and true or false
    end
    if not shown and btn.itemLink then
        local okLink = pcall(GameTooltip.SetHyperlink, GameTooltip, btn.itemLink)
        shown = okLink and true or false
    end
    if not shown then
        local info = Const.SLOT_BY_ID[btn.invSlot]
        GameTooltip:ClearLines()
        GameTooltip:AddLine((info and info.label) or ("Slot " .. tostring(btn.invSlot)),
            Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
        GameTooltip:AddLine("Empty - click or hover for bag items", 0.7, 0.7, 0.72)
    end
    if beside and SF.FinishTooltipBesideFlyout then
        SF.FinishTooltipBesideFlyout()
    else
        if SF and SF.SuppressCompareUnlessShift then
            SF.SuppressCompareUnlessShift()
        end
    end
    GameTooltip:Show()
end

local function RefreshTrinketButtons()
    local slots = BuildQuickEquipSlots()
    for i = 1, max(#trinketButtons, #slots) do
        local b = trinketButtons[i]
        if i > #slots then
            if b then
                b:Hide()
                b.invSlot = nil
            end
        else
            local invSlot = slots[i]
            if not b then
                b = MakeIconButton(QB.bar, BTN)
                b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                WireIconDrag(b)
                b:SetScript("OnClick", function(self, button)
                    if button == "RightButton" then
                        QuickBar.ToggleLock()
                        return
                    end
                    OpenQuickBarFlyout(self, true)
                end)
                b:SetScript("OnEnter", function(self)
                    OpenQuickBarFlyout(self, false)
                    ShowSlotTooltip(self)
                    if GameTooltip then
                        GameTooltip:Show()
                    end
                end)
                b:SetScript("OnLeave", function(self)
                    if self:IsMouseOver() then
                        ShowSlotTooltip(self)
                        if GameTooltip then
                            GameTooltip:Show()
                        end
                        return
                    end
                    if GameTooltip then
                        GameTooltip:Hide()
                    end
                    local tip = _G.ShoppingTooltip1
                    if tip then tip:Hide() end
                    tip = _G.ShoppingTooltip2
                    if tip then tip:Hide() end
                    local SF = ns.SlotFlyout
                    if SF and SF.ScheduleHide then
                        SF.ScheduleHide()
                    end
                end)
                trinketButtons[i] = b
            end
            b.invSlot = invSlot
            b.itemLink = SafeInvLink(invSlot)
            local tex = SafeInvTexture(invSlot)
            if tex then
                b.icon:SetTexture(tex)
                b.icon:SetVertexColor(1, 1, 1)
            else
                b.icon:SetTexture(EmptySlotTexture(invSlot))
                b.icon:SetVertexColor(0.55, 0.55, 0.55)
            end
            local start, duration = 0, 0
            if GetInventoryItemCooldown then
                local ok, s, d = pcall(GetInventoryItemCooldown, "player", invSlot)
                if ok and not Fn.IsSecret(s) and not Fn.IsSecret(d) then
                    start, duration = s or 0, d or 0
                end
            else
                start, duration = Engine.GetInventoryCooldown(invSlot)
            end
            SetCooldown(b, start, duration)
            b.glow:Hide()
            b:Show()
        end
    end
    return #slots
end

---------------------------------------------------------------------------
-- Dual Spec Switcher button, hover flyout, and quick name/icon editor
---------------------------------------------------------------------------

function QB.ShowSpecButtonTooltip(btn)
    if not GameTooltip or not btn then
        return
    end
    if QB.specFlyout and QB.specFlyout:IsShown() then
        GameTooltip:Hide()
        return
    end
    local active = Fn.GetActiveTalentGroup()
    local cfg = Fn.GetSpecConfig(active)
    GameTooltip:SetOwner(btn, QB.SmartTooltipAnchor(btn))
    GameTooltip:ClearLines()
    GameTooltip:AddLine("Dual Spec Switcher", Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
    GameTooltip:AddLine("Active: |cffffffff" .. cfg.name .. "|r", 0.75, 0.75, 0.78)
    GameTooltip:AddLine("Hover / Left-Click: switch specialization", 0.7, 0.7, 0.72)
    GameTooltip:AddLine("Right-Click: edit spec name & icon", 0.7, 0.7, 0.72)
    GameTooltip:Show()
end

function QB.RefreshSpecIconGrid()
    local f = QB.specEditor
    if not f or not f.scrollFrame then
        return
    end
    local icons = f.iconList or {}
    local cols = f.gridCols or 8
    local visRows = f.gridRows or 5
    local rowH = (f.tileSize or 32) + (f.tileGap or 4)
    local totalRows = math.ceil(#icons / cols)
    if FauxScrollFrame_Update then
        FauxScrollFrame_Update(f.scrollFrame, totalRows, visRows, rowH)
    end
    local offset = (FauxScrollFrame_GetOffset and FauxScrollFrame_GetOffset(f.scrollFrame)) or 0
    local selectedKey = f.selectedIconKey or ""
    local buttons = f.iconButtons
    for i = 1, #buttons do
        local idx = offset * cols + i
        local ib = buttons[i]
        if idx <= #icons then
            local tex = icons[idx]
            local key = tostring(tex)
            ib.iconVal = tex
            ib.iconKey = key
            ib.icon:SetTexture(tex)
            if selectedKey ~= "" and selectedKey == key then
                ib.glow:Show()
                ib.border:Hide()
            else
                ib.glow:Hide()
                ib.border:Show()
            end
            ib:Show()
        else
            ib.iconVal = nil
            ib.iconKey = nil
            ib:Hide()
        end
    end
end

function QB.RebuildSpecIconList(resetScroll)
    local f = QB.specEditor
    if not f then
        return
    end
    local q = f.searchBox and f.searchBox:GetText() or ""
    local icons = Fn.BuildSpecIconPool(q)
    f.iconList = icons
    if f.countLabel then
        if q ~= "" then
            f.countLabel:SetText(tostring(#icons) .. " matching")
        else
            f.countLabel:SetText(tostring(#icons) .. " icons")
        end
    end
    if resetScroll and f.scrollFrame and FauxScrollFrame_SetOffset then
        FauxScrollFrame_SetOffset(f.scrollFrame, 0)
        local sb = _G[f.scrollFrame:GetName() .. "ScrollBar"]
        if sb and sb.SetValue then
            sb:SetValue(0)
        end
    end
    QB.RefreshSpecIconGrid()
end

function QB.EnsureSpecEditor()
    if QB.specEditor then
        return QB.specEditor
    end
    local r, g, b = Fn.GetClassAccent()
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Frame", "XiusGearSetSpecEditor", UIParent, template)
    f:SetSize(344, 396)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 24)
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(240)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        f:SetBackdropColor(0.07, 0.06, 0.06, 0.84)
        f:SetBackdropBorderColor(r, g, b, 0.95)
    end
    local Lib = _G.XiusCoreSettingsLib or _G.XiusUISettingsLib
    if Lib and Lib.ApplyDarkBackdrop then
        pcall(Lib.ApplyDarkBackdrop, Lib, f, true)
        if f.SetBackdropColor then
            f:SetBackdropColor(0.07, 0.06, 0.06, 0.84)
        end
        if f.SetBackdropBorderColor then
            f:SetBackdropBorderColor(r, g, b, 0.95)
        end
    end

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 16, -12)
    title:SetTextColor(Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
    f.title = title

    local previewFrame = MakeIconButton(f, 28)
    previewFrame:EnableMouse(false)
    previewFrame:SetPoint("TOPRIGHT", -16, -10)
    Paint(previewFrame.glow, r, g, b, 0.95)
    previewFrame.glow:Show()
    previewFrame.border:Hide()
    f.preview = previewFrame.icon

    local nameLbl = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nameLbl:SetPoint("TOPLEFT", 16, -40)
    nameLbl:SetText("Custom Name (blank = default)")

    local nameBox = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    nameBox:SetSize(308, 22)
    nameBox:SetPoint("TOPLEFT", 18, -56)
    nameBox:SetAutoFocus(false)
    nameBox:SetMaxLetters(32)
    nameBox:SetScript("OnEscapePressed", function() f:Hide() end)
    f.nameBox = nameBox

    local iconLbl = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    iconLbl:SetPoint("TOPLEFT", 16, -84)
    iconLbl:SetText("Icon (Texture path, FileDataID, or Spell ID)")

    local iconBox = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    iconBox:SetSize(308, 22)
    iconBox:SetPoint("TOPLEFT", 18, -100)
    iconBox:SetAutoFocus(false)
    iconBox:SetMaxLetters(128)
    iconBox:SetScript("OnEscapePressed", function() f:Hide() end)
    iconBox:SetScript("OnTextChanged", function(self)
        local raw = self:GetText()
        local tex = Fn.ResolveSpecIcon(raw) or Fn.GetDefaultSpecIcon(f.specIndex or 1)
        f.preview:SetTexture(tex or Const.QUESTION)
        f.selectedIconKey = tex and tostring(tex) or ""
        if f.scrollFrame then
            QB.RefreshSpecIconGrid()
        end
    end)
    f.iconBox = iconBox

    local searchLbl = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    searchLbl:SetPoint("TOPLEFT", 16, -128)
    searchLbl:SetText("Search Icons")

    local countLabel = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    countLabel:SetPoint("TOPRIGHT", -16, -128)
    f.countLabel = countLabel

    local searchBox = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    searchBox:SetSize(308, 22)
    searchBox:SetPoint("TOPLEFT", 18, -144)
    searchBox:SetAutoFocus(false)
    searchBox:SetMaxLetters(64)
    searchBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    searchBox:SetScript("OnTextChanged", function()
        QB.RebuildSpecIconList(true)
    end)
    f.searchBox = searchBox

    -- Scrollable virtualized icon grid (8 cols x 5 rows = 40 pooled tiles)
    local cols, visRows, sz, gap = 8, 5, 32, 4
    f.gridCols, f.gridRows, f.tileSize, f.tileGap = cols, visRows, sz, gap
    local gridW = cols * (sz + gap) - gap
    local gridH = visRows * (sz + gap) - gap

    local scroll = CreateFrame("ScrollFrame", "XiusGearSetSpecIconScroll", f, "FauxScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, -174)
    scroll:SetSize(gridW, gridH)
    scroll:SetScript("OnVerticalScroll", function(self, offset)
        if FauxScrollFrame_OnVerticalScroll then
            FauxScrollFrame_OnVerticalScroll(self, offset, sz + gap, QB.RefreshSpecIconGrid)
        end
    end)
    f.scrollFrame = scroll

    f.iconButtons = {}
    for row = 0, visRows - 1 do
        for col = 0, cols - 1 do
            local ib = MakeIconButton(f, sz)
            ib:SetPoint("TOPLEFT", scroll, "TOPLEFT", col * (sz + gap), -row * (sz + gap))
            ib:SetFrameLevel((scroll:GetFrameLevel() or 1) + 2)
            Paint(ib.glow, r, g, b, 1)
            local hl = ib:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
            hl:SetBlendMode("ADD")
            ib:SetScript("OnClick", function(self)
                if self.iconVal ~= nil then
                    f.selectedIconKey = self.iconKey or tostring(self.iconVal)
                    f.iconBox:SetText(tostring(self.iconVal))
                    f.preview:SetTexture(self.iconVal)
                    QB.RefreshSpecIconGrid()
                end
            end)
            f.iconButtons[#f.iconButtons + 1] = ib
        end
    end

    local resetBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    resetBtn:SetSize(80, 22)
    resetBtn:SetPoint("BOTTOMLEFT", 16, 12)
    resetBtn:SetText("Reset")
    resetBtn:SetScript("OnClick", function()
        local idx = f.specIndex or 1
        Fn.ResetSpecConfig(idx)
        local cfg = Fn.GetSpecConfig(idx)
        f.nameBox:SetText("")
        f.iconBox:SetText("")
        f.selectedIconKey = cfg.icon and tostring(cfg.icon) or ""
        f.preview:SetTexture(cfg.icon)
        QB.RefreshSpecIconGrid()
        NotifyOptions()
    end)

    local cancelBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    cancelBtn:SetSize(72, 22)
    cancelBtn:SetPoint("BOTTOMRIGHT", -16, 12)
    cancelBtn:SetText("Cancel")
    cancelBtn:SetScript("OnClick", function() f:Hide() end)

    local saveBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    saveBtn:SetSize(72, 22)
    saveBtn:SetPoint("RIGHT", cancelBtn, "LEFT", -8, 0)
    saveBtn:SetText("Save")
    saveBtn:SetScript("OnClick", function()
        local idx = f.specIndex or 1
        Fn.SetSpecConfig(idx, f.nameBox:GetText(), f.iconBox:GetText())
        f:Hide()
        NotifyOptions()
    end)

    nameBox:SetScript("OnEnterPressed", function() saveBtn:Click() end)
    iconBox:SetScript("OnEnterPressed", function() saveBtn:Click() end)

    if UISpecialFrames then
        UISpecialFrames[#UISpecialFrames + 1] = "XiusGearSetSpecEditor"
    end
    QB.specEditor = f
    return f
end

function QuickBar.OpenSpecEditor(groupIndex)
    HideSpecFlyout()
    HideSetFlyout()
    local idx = (groupIndex == 2) and 2 or 1
    local f = QB.EnsureSpecEditor()
    f.specIndex = idx
    local cfg = Fn.GetSpecConfig(idx)
    f.title:SetText(idx == 2 and "Edit Secondary Spec" or "Edit Primary Spec")
    f.selectedIconKey = cfg.icon and tostring(cfg.icon) or ""
    f.nameBox:SetText(cfg.customName or "")
    f.iconBox:SetText(cfg.customIcon and tostring(cfg.customIcon) or "")
    f.preview:SetTexture(cfg.icon or Const.QUESTION)
    if f.searchBox then
        f.searchBox:SetText("")
    end
    QB.RebuildSpecIconList(true)
    f:Show()
    f:Raise()
    f.nameBox:SetFocus()
end

function QB.EnsureSpecFlyout()
    if QB.specFlyout then
        return QB.specFlyout
    end
    local r, g, b = Fn.GetClassAccent()
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Frame", "XiusGearSetQuickSpecFlyout", UIParent, template)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetFrameLevel(210)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:Hide()
    f.rows = {}
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        f:SetBackdropColor(0.07, 0.06, 0.06, 0.85)
        f:SetBackdropBorderColor(r, g, b, 0.95)
    end
    f:SetScript("OnLeave", function(self)
        if C_Timer and C_Timer.After then
            C_Timer.After(0.15, function()
                if not self:IsShown() or self:IsMouseOver() then
                    return
                end
                local sb = QB.specButton
                if sb and sb.IsMouseOver and sb:IsMouseOver() then
                    return
                end
                HideSpecFlyout()
            end)
        end
    end)
    QB.specFlyout = f
    return f
end

function QB.OpenSpecFlyout()
    local sb = QB.specButton
    if not sb or not sb:IsShown() then
        return
    end
    HideSetFlyout()
    local f = QB.EnsureSpecFlyout()
    local r, g, b = Fn.GetClassAccent()
    local active = Fn.GetActiveTalentGroup()
    local rowH = 24
    local width = 200
    for i = 1, 2 do
        local row = f.rows[i]
        if not row then
            row = CreateFrame("Button", nil, f)
            row:SetHeight(rowH)
            row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            local accent = row:CreateTexture(nil, "BACKGROUND")
            accent:SetWidth(2)
            accent:SetPoint("TOPLEFT", 0, 0)
            accent:SetPoint("BOTTOMLEFT", 0, 0)
            Paint(accent, r, g, b, 1)
            accent:Hide()
            row.accent = accent
            local activeBg = row:CreateTexture(nil, "BACKGROUND")
            activeBg:SetPoint("TOPLEFT", 2, 0)
            activeBg:SetPoint("BOTTOMRIGHT", 0, 0)
            Paint(activeBg, r, g, b, 0.16)
            activeBg:Hide()
            row.activeBg = activeBg
            local icon = row:CreateTexture(nil, "ARTWORK")
            icon:SetSize(16, 16)
            icon:SetPoint("LEFT", 6, 0)
            icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            row.icon = icon
            local edit = CreateFrame("Button", nil, row)
            edit:SetSize(16, 16)
            edit:SetPoint("RIGHT", -4, 0)
            edit:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
            edit:SetHighlightTexture(QB.TEX_HILIGHT, "ADD")
            edit:SetScript("OnClick", function(self)
                local p = self:GetParent()
                if p and p.specIndex then
                    QuickBar.OpenSpecEditor(p.specIndex)
                end
            end)
            edit:SetScript("OnEnter", function(self)
                if GameTooltip then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:ClearLines()
                    GameTooltip:AddLine("Edit Spec", Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
                    GameTooltip:AddLine("Customize name and icon.", 0.7, 0.7, 0.72)
                    GameTooltip:Show()
                end
            end)
            edit:SetScript("OnLeave", function()
                if GameTooltip then GameTooltip:Hide() end
            end)
            row.editBtn = edit
            local check = row:CreateTexture(nil, "OVERLAY")
            check:SetSize(14, 14)
            check:SetPoint("RIGHT", edit, "LEFT", -4, 0)
            check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            check:SetVertexColor(Const.GOLD[1], Const.GOLD[2], Const.GOLD[3], 1)
            check:Hide()
            row.check = check
            local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetPoint("LEFT", icon, "RIGHT", 6, 0)
            fs:SetPoint("RIGHT", check, "LEFT", -4, 0)
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(false)
            row.label = fs
            local hl = row:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            Paint(hl, r, g, b, 0.22)
            row:SetScript("OnClick", function(self, button)
                if button == "RightButton" then
                    QuickBar.OpenSpecEditor(self.specIndex)
                    return
                end
                Fn.SwitchTalentGroup(self.specIndex)
                HideSpecFlyout()
            end)
            row:SetScript("OnEnter", function(self)
                if GameTooltip then
                    QB.AnchorRowTooltip(self, f)
                    GameTooltip:ClearLines()
                    local cfg = Fn.GetSpecConfig(self.specIndex)
                    GameTooltip:AddLine(cfg.name, Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
                    if Fn.GetActiveTalentGroup() == self.specIndex then
                        GameTooltip:AddLine("Currently Active", 0.4, 1.0, 0.4)
                    else
                        GameTooltip:AddLine("Left-Click to activate", 0.7, 0.7, 0.72)
                    end
                    GameTooltip:AddLine("Right-Click to edit name / icon", 0.7, 0.7, 0.72)
                    GameTooltip:Show()
                end
            end)
            row:SetScript("OnLeave", function()
                if GameTooltip then GameTooltip:Hide() end
                if C_Timer and C_Timer.After then
                    C_Timer.After(0.15, function()
                        local fly = QB.specFlyout
                        if fly and fly:IsShown() and not fly:IsMouseOver() then
                            local btn = QB.specButton
                            if not (btn and btn:IsMouseOver()) then
                                HideSpecFlyout()
                            end
                        end
                    end)
                end
            end)
            f.rows[i] = row
        end
        local cfg = Fn.GetSpecConfig(i)
        local isActive = (active == i)
        row.specIndex = i
        row.icon:SetTexture(cfg.icon or Const.QUESTION)
        row.label:SetText(cfg.name)
        if isActive then
            row.label:SetTextColor(Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
            row.check:Show()
            row.accent:Show()
            row.activeBg:Show()
        else
            row.label:SetTextColor(0.92, 0.92, 0.94)
            row.check:Hide()
            row.accent:Hide()
            row.activeBg:Hide()
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * rowH)
        row:SetPoint("TOPRIGHT", -4, -4 - (i - 1) * rowH)
        row:Show()
    end

    local flyH = 8 + 2 * rowH
    f:SetSize(width, flyH)
    local opensUp = true
    local sbTop = Fn.SafeNum(sb.GetTop and sb:GetTop())
    local uiTop = Fn.SafeNum(UIParent.GetTop and UIParent:GetTop())
    local sbBot = Fn.SafeNum(sb.GetBottom and sb:GetBottom())
    local uiBot = Fn.SafeNum(UIParent.GetBottom and UIParent:GetBottom())
    if sbTop and uiTop and (uiTop - sbTop) < (flyH + 8) then
        local roomBelow = (sbBot and uiBot) and (sbBot - uiBot) or 0
        if roomBelow >= (flyH + 8) then
            opensUp = false
        end
    end
    QB.specFlyoutOpensUp = opensUp
    f:ClearAllPoints()
    if opensUp then
        f:SetPoint("BOTTOM", sb, "TOP", 0, 4)
    else
        f:SetPoint("TOP", sb, "BOTTOM", 0, -4)
    end
    f:Show()
    f:Raise()
    if sb.arrow and sb.arrow.SetRotation then
        sb.arrow:SetRotation(opensUp and math.pi or 0)
    end
    -- Keep button tooltip hidden while the spec flyout is open so it never overlaps rows.
    if GameTooltip then
        GameTooltip:Hide()
    end
end

function QB.RefreshSpecButton()
    local bar = QB.bar
    local db = State.db
    local show = bar and db and db.quickBarShowSpec ~= false and (Fn.GetNumTalentGroups() >= 2)
    if not show then
        HideSpecFlyout()
        if QB.specButton then
            QB.specButton:Hide()
        end
        return 0
    end
    local sb = QB.specButton
    if not sb then
        sb = MakeIconButton(bar, BTN)
        sb:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        WireIconDrag(sb)
        EnsureSelectorArrow(sb)
        local r, g, b = Fn.GetClassAccent()
        Paint(sb.glow, r, g, b, 0.95)
        sb:SetScript("OnClick", function(_, button)
            if button == "RightButton" then
                QuickBar.OpenSpecEditor(Fn.GetActiveTalentGroup())
                return
            end
            local fly = QB.specFlyout
            if fly and fly:IsShown() then
                HideSpecFlyout()
            else
                QB.OpenSpecFlyout()
            end
        end)
        sb:SetScript("OnEnter", function(self)
            QB.OpenSpecFlyout()
            if not (QB.specFlyout and QB.specFlyout:IsShown()) then
                QB.ShowSpecButtonTooltip(self)
            end
        end)
        sb:SetScript("OnLeave", function(self)
            if self:IsMouseOver() then
                return
            end
            if GameTooltip then
                GameTooltip:Hide()
            end
            if C_Timer and C_Timer.After then
                C_Timer.After(0.15, function()
                    local fly = QB.specFlyout
                    if fly and fly:IsShown() and not fly:IsMouseOver() then
                        local btn = QB.specButton
                        if not (btn and btn:IsMouseOver()) then
                            HideSpecFlyout()
                        end
                    end
                end)
            end
        end)
        QB.specButton = sb
    end
    local active = Fn.GetActiveTalentGroup()
    local cfg = Fn.GetSpecConfig(active)
    sb.icon:SetTexture(cfg.icon or Const.QUESTION)
    sb.icon:SetVertexColor(1, 1, 1)
    sb.glow:Show()
    if sb.border then
        sb.border:Hide()
    end
    EnsureSelectorArrow(sb)
    if sb.arrow and sb.arrow.SetRotation then
        sb.arrow:SetRotation((QB.specFlyoutOpensUp ~= false) and math.pi or 0)
    end
    sb:Show()
    if QB.specFlyout and QB.specFlyout:IsShown() then
        QB.OpenSpecFlyout()
    end
    return 1
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------

function QuickBar.IsEnabled()
    local db = State.db
    return db and db.enabled ~= false and db.quickBarEnabled and true or false
end

local function BindCoreBuses()
    if QB._coreBound or not Fn.RegisterCoreCallback then
        return
    end
    if Fn.Inventory then
        Fn.Inventory()
    end
    if Fn.Zone then
        Fn.Zone()
    end
    local function OnBusRefresh()
        if QuickBar.IsEnabled() then
            QuickBar.Refresh()
        end
    end
    Fn.RegisterCoreCallback("Gear", "XiusGearSet.QuickBar", OnBusRefresh)
    Fn.RegisterCoreCallback("Inventory", "XiusGearSet.QuickBar", OnBusRefresh)
    Fn.RegisterCoreCallback("Zone", "XiusGearSet.QuickBar", OnBusRefresh)
    Fn.RegisterCoreCallback("Spec", "XiusGearSet.QuickBar", OnBusRefresh)
    QB._coreBound = true
end

local function SyncBarEvents()
    local ev = QB.ev
    if not ev then
        return
    end
    BindCoreBuses()
    if QuickBar.IsEnabled() then
        if not QB.evRegistered then
            -- Icons after /reload / zoning; set + cooldown chrome; gear/inv from buses.
            ev:RegisterEvent("PLAYER_ENTERING_WORLD")
            ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
            ev:RegisterEvent("EQUIPMENT_SETS_CHANGED")
            ev:RegisterEvent("EQUIPMENT_SWAP_FINISHED")
            ev:RegisterEvent("BAG_UPDATE_COOLDOWN")
            ev:RegisterEvent("PLAYER_REGEN_ENABLED")
            ev:RegisterEvent("SPELL_UPDATE_COOLDOWN")
            ev:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED")
            ev:RegisterEvent("PLAYER_TALENT_UPDATE")
            QB.evRegistered = true
        end
    elseif QB.evRegistered then
        ev:UnregisterAllEvents()
        QB.evRegistered = false
    end
end

function QuickBar.Refresh()
    if _G.XiusCore.Mover:Defer("GearSetRefresh", QuickBar.Refresh) then return end
    local db = State.db
    -- Never create/show chrome while the bar is disabled (fresh installs stay clean).
    if not QuickBar.IsEnabled() then
        HideSetFlyout()
        HideSpecFlyout()
        if QB.bar then
            QB.bar:Hide()
        end
        SyncBarEvents()
        return
    end
    local f = EnsureBar()
    if not db then
        f:Hide()
        SyncBarEvents()
        return
    end

    f:SetScale(tonumber(db.quickBarScale) or 1)
    f:SetAlpha(tonumber(db.quickBarAlpha) or 1)
    ApplyLock()

    local nSets = RefreshSetSelector()
    local nSpec = QB.RefreshSpecButton()
    local nTrink = RefreshTrinketButtons()

    local y = -14
    local curX = 6
    local sel = QB.setSelector
    if sel and nSets > 0 then
        sel:ClearAllPoints()
        sel:SetPoint("TOPLEFT", f, "TOPLEFT", curX, y)
        curX = curX + BTN + GAP
    end
    local sb = QB.specButton
    if sb and nSpec > 0 then
        sb:ClearAllPoints()
        sb:SetPoint("TOPLEFT", f, "TOPLEFT", curX, y)
        curX = curX + BTN + GAP
    end
    local leftCount = nSets + nSpec
    if leftCount > 0 and nTrink > 0 then
        curX = curX + 4
    end
    for i = 1, nTrink do
        local b = trinketButtons[i]
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", f, "TOPLEFT", curX + (i - 1) * (BTN + GAP), y)
    end

    local total = leftCount + nTrink
    local sepPad = (leftCount > 0 and nTrink > 0) and 4 or 0
    f:SetWidth(max(90, 12 + total * (BTN + GAP) - GAP + sepPad))
    f:SetHeight(BTN + 20)
    f:Show()
    SyncBarEvents()
end

function QuickBar.OnLogin()
    -- Migrate legacy lock key before first ApplyLock.
    local db = State.db
    if db and db.barLocked == nil and db.quickBarLocked ~= nil then
        db.barLocked = db.quickBarLocked and true or false
        db.quickBarLocked = nil
    end

    local ev = CreateFrame("Frame")
    QB.ev = ev
    ev:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_ENABLED" then
            if QB._combatDirty then
                QB._combatDirty = nil
                QuickBar.Refresh()
            end
            return
        end
        if _G.InCombatLockdown then
            local ok, locked = pcall(_G.InCombatLockdown)
            if ok and locked then
                QB._combatDirty = true
                return
            end
        end
        local now = GetTime()
        if QB._refreshThrottle and (now - QB._refreshThrottle) < 0.05 then
            if not QB._refreshPending and C_Timer and C_Timer.After then
                QB._refreshPending = true
                C_Timer.After(0.05, function()
                    QB._refreshPending = false
                    QB._refreshThrottle = GetTime()
                    QuickBar.Refresh()
                end)
            end
            return
        end
        QB._refreshThrottle = now
        QuickBar.Refresh()
        -- Post-zone /reload: inventory textures can lag PEW by a tick.
        if event == "PLAYER_ENTERING_WORLD" and C_Timer and C_Timer.After then
            C_Timer.After(0.1, function()
                if QuickBar.IsEnabled() then
                    QuickBar.Refresh()
                end
            end)
        end
    end)

    -- Hidden by default: only build the bar when the option is on.
    QuickBar.Refresh()

    -- Post-login timer so equipped icons never stay blank grey after /reload.
    if C_Timer and C_Timer.After then
        C_Timer.After(0.1, function()
            if QuickBar.IsEnabled() then
                QuickBar.Refresh()
            end
        end)
    end
end

ns.UI.RefreshQuickBar = QuickBar.Refresh
