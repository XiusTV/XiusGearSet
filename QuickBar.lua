--[[
    Xius Gear Set — QuickBar
    Independently movable / right-click-lockable mini bar (no XiusCore Unlock
    Frames required). Forever 16001 / Retail API.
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

local function ShowBarTooltip(owner)
    if not GameTooltip then
        return
    end
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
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
    -- Softer gold border while unlocked so drag affordance is clear.
    if bar.SetBackdropBorderColor then
        if locked then
            bar:SetBackdropBorderColor(Const.GOLD[1], Const.GOLD[2], Const.GOLD[3], 0.95)
        else
            bar:SetBackdropBorderColor(Const.GOLD[1], Const.GOLD[2], Const.GOLD[3], 0.55)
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
            DEFAULT_CHAT_FRAME:AddMessage("|cff00ccffXius|r |cffffd100Gear Set:|r " .. status)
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
        frame:SetBackdrop({
            bgFile = Const.WHITE,
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        frame:SetBackdropColor(Const.CHARCOAL[1], Const.CHARCOAL[2], Const.CHARCOAL[3], 0.92)
        frame:SetBackdropBorderColor(Const.GOLD[1], Const.GOLD[2], Const.GOLD[3], 0.95)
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
end

local function RestorePosition()
    local db = State.db
    local bar = QB.bar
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
        pcall(Lib.RegisterMover, Lib, "GearSet", f, "Gear Set Quick Bar", function(unlocked)
            QuickBar.SetLocked(not unlocked, true)
        end)
    end

    return f
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------

local function RefreshSetButtons()
    local db = State.db
    local pinned = (db and db.quickBarSets) or {}
    local names = {}
    for i = 1, 6 do
        if type(pinned[i]) == "string" and pinned[i] ~= "" then
            names[#names + 1] = pinned[i]
        end
    end
    if #names == 0 then
        local sets = Engine.ListSets()
        for i = 1, min(4, #sets) do
            names[i] = sets[i].name
        end
    end

    for i = 1, max(8, #setButtons, #names) do
        local b = setButtons[i]
        if not b then
            b = MakeIconButton(QB.bar, BTN)
            b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            WireIconDrag(b)
            b:SetScript("OnClick", function(self, button)
                if button == "RightButton" then
                    QuickBar.ToggleLock()
                    return
                end
                if self.setName then
                    Engine.EquipSet(self.setName)
                    QuickBar.Refresh()
                end
            end)
            b:SetScript("OnEnter", function(self)
                if not self.setName or not GameTooltip then
                    return
                end
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine(self.setName, Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
                local info = Engine.GetSetInfo(self.setName)
                if info and info.equipped then
                    GameTooltip:AddLine("Currently equipped", 0.4, 0.9, 0.4)
                end
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave", function()
                if GameTooltip then
                    GameTooltip:Hide()
                end
            end)
            setButtons[i] = b
        end
        if i <= #names and names[i] then
            local info = Engine.GetSetInfo(names[i])
            b.setName = names[i]
            b.icon:SetTexture((info and info.icon) or Const.QUESTION)
            if (info and info.equipped) or State.currentSet == names[i] then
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
            b:Show()
        else
            b.setName = nil
            b:Hide()
            b.glow:Hide()
        end
    end
    return min(#names, 8)
end

local function RefreshTrinketButtons()
    local db = State.db
    if not db or db.quickBarShowTrinkets == false then
        for i = 1, #trinketButtons do
            trinketButtons[i]:Hide()
        end
        return 0
    end
    local slots = { 13, 14, 16, 17 }
    for i = 1, #slots do
        local invSlot = slots[i]
        local b = trinketButtons[i]
        if not b then
            b = MakeIconButton(QB.bar, BTN)
            b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            WireIconDrag(b)
            b:SetScript("OnClick", function(self, button)
                if button == "RightButton" then
                    QuickBar.ToggleLock()
                    return
                end
                if ns.SlotFlyout and ns.SlotFlyout.OpenSlot then
                    ns.SlotFlyout.OpenSlot(self.invSlot, self)
                end
            end)
            b:SetScript("OnEnter", function(self)
                if GameTooltip then
                    GameTooltip:SetOwner(self, "ANCHOR_TOP")
                    if self.invSlot and GameTooltip.SetInventoryItem then
                        GameTooltip:SetInventoryItem("player", self.invSlot)
                    end
                    GameTooltip:Show()
                end
            end)
            b:SetScript("OnLeave", function()
                if GameTooltip then
                    GameTooltip:Hide()
                end
            end)
            trinketButtons[i] = b
        end
        b.invSlot = invSlot
        local tex = GetInventoryItemTexture and GetInventoryItemTexture("player", invSlot)
        local info = Const.SLOT_BY_ID[invSlot]
        b.icon:SetTexture(tex or (info and info.emptyTexture) or Const.QUESTION)
        if not tex then
            local ok, _, emptyTex = pcall(GetInventorySlotInfo, info and info.name or "Trinket0Slot")
            if ok and emptyTex then
                b.icon:SetTexture(emptyTex)
            end
        end
        local start, duration = Engine.GetInventoryCooldown(invSlot)
        SetCooldown(b, start, duration)
        b.glow:Hide()
        b:Show()
    end
    return #slots
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------

function QuickBar.Refresh()
    local db = State.db
    local f = EnsureBar()
    if not db or db.enabled == false or db.quickBarEnabled == false then
        f:Hide()
        return
    end

    f:SetScale(tonumber(db.quickBarScale) or 1)
    f:SetAlpha(tonumber(db.quickBarAlpha) or 1)
    ApplyLock()

    local nSets = RefreshSetButtons()
    local nTrink = RefreshTrinketButtons()

    local x = 6
    local y = -14
    for i = 1, nSets do
        local b = setButtons[i]
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", f, "TOPLEFT", x + (i - 1) * (BTN + GAP), y)
    end
    local startX = 6 + nSets * (BTN + GAP)
    if nSets > 0 and nTrink > 0 then
        startX = startX + 6
    end
    for i = 1, nTrink do
        local b = trinketButtons[i]
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", f, "TOPLEFT", startX + (i - 1) * (BTN + GAP), y)
    end

    local total = nSets + nTrink
    if nSets > 0 and nTrink > 0 then
        total = total + 0.4
    end
    f:SetWidth(max(120, 12 + total * (BTN + GAP)))
    f:SetHeight(BTN + 20)
    f:Show()
end

function QuickBar.OnLogin()
    -- Migrate legacy lock key before first ApplyLock.
    local db = State.db
    if db and db.barLocked == nil and db.quickBarLocked ~= nil then
        db.barLocked = db.quickBarLocked and true or false
        db.quickBarLocked = nil
    end
    EnsureBar()
    QuickBar.Refresh()

    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    ev:RegisterEvent("EQUIPMENT_SETS_CHANGED")
    ev:RegisterEvent("EQUIPMENT_SWAP_FINISHED")
    ev:RegisterEvent("BAG_UPDATE_COOLDOWN")
    ev:RegisterEvent("SPELL_UPDATE_COOLDOWN")
    ev:SetScript("OnEvent", function()
        QuickBar.Refresh()
    end)
end

ns.UI.RefreshQuickBar = QuickBar.Refresh
