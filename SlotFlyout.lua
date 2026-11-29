--[[
    Xius Gear Set — SlotFlyout
    Bottom CharacterFrame set bar + hover slot flyouts (no corner tabs).
    Forever 16001 / Retail API.
]]

local addonName, ns = ...

local pairs = pairs
local type = type
local tostring = tostring
local tonumber = tonumber
local pcall = pcall
local floor = math.floor
local ceil = math.ceil
local max = math.max
local min = math.min
local CreateFrame = CreateFrame
local UIParent = UIParent
local GetTime = GetTime

local State = ns.State
local Const = ns.Const
local Fn = ns.Fn
local Engine = ns.Engine
local UI = ns.UI
local SlotFlyout = ns.SlotFlyout

-- Runtime tables on ns to stay under the 140 file-scope local budget.
local SF = ns._slotFlyout or {}
ns._slotFlyout = SF
SF.FLYOUT_BTN = 32
SF.STRIP_H = 30
SF.BG = { 18 / 255, 18 / 255, 20 / 255, 0.95 } -- #121214 @ 0.95
SF.UNEQUIP_ICON = "Interface\\Buttons\\UI-GroupLoot-Pass-Up"
SF.EMPTY_SLOT_ICON = "Interface\\PaperDoll\\UI-Backpack-EmptySlot"
SF.hookedSlots = SF.hookedSlots or {}
SF.slotFrames = SF.slotFrames or {}

local FLYOUT_BTN = SF.FLYOUT_BTN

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

local function StyleXiusPanel(frame)
    if not frame._xgsBG then
        local bg = frame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        frame._xgsBG = bg
        local border = frame:CreateTexture(nil, "BORDER")
        border:SetPoint("TOPLEFT", 0, 0)
        border:SetPoint("BOTTOMRIGHT", 0, 0)
        frame._xgsBorder = border
        local inset = frame:CreateTexture(nil, "BACKGROUND")
        inset:SetPoint("TOPLEFT", 1, -1)
        inset:SetPoint("BOTTOMRIGHT", -1, 1)
        frame._xgsInset = inset
    end
    Paint(frame._xgsBorder, Const.GOLD[1], Const.GOLD[2], Const.GOLD[3], 0.9)
    Paint(frame._xgsInset, SF.BG[1], SF.BG[2], SF.BG[3], SF.BG[4])
    -- Hide outer fill; inset is the charcoal face, border is 1px gold ring.
    Paint(frame._xgsBG, 0, 0, 0, 0)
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
        parent._cd = cd
    end
    if start and duration and duration > 0 and (start + duration) > GetTime() then
        parent._cd:SetCooldown(start, duration)
        parent._cd:Show()
    else
        parent._cd:Clear()
        parent._cd:Hide()
    end
end

local function ParentFrame()
    return _G.CharacterFrame or _G.PaperDollFrame or UIParent
end

---------------------------------------------------------------------------
-- Flyout
---------------------------------------------------------------------------

local function HideFlyout()
    local f = SF.flyout
    if f then
        f:Hide()
        f.slot = nil
        f.anchor = nil
    end
    SF.hideToken = (SF.hideToken or 0) + 1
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

local function EnsureFlyout()
    if SF.flyout then
        return SF.flyout
    end
    local f = CreateFrame("Frame", "XiusGearSetFlyout", UIParent)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:Hide()
    StyleXiusPanel(f)
    f.buttons = {}

    local header = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    header:SetPoint("TOPLEFT", 8, -6)
    header:SetPoint("TOPRIGHT", -8, -6)
    header:SetJustifyH("LEFT")
    header:SetTextColor(Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
    f.header = header

    f:SetScript("OnEnter", function()
        SF.hideToken = (SF.hideToken or 0) + 1
    end)
    f:SetScript("OnLeave", function()
        ScheduleHide()
    end)

    SF.flyout = f
    return f
end

local function EquipFromFlyout(entry, invSlot)
    if not entry then
        return
    end
    if entry.unequip then
        Engine.EquipItemByID(0, invSlot)
    else
        Engine.EquipItemByID(entry.id, invSlot, entry.bag, entry.slot)
    end
    HideFlyout()
    SlotFlyout.RefreshStrip()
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
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.entry and self.entry.unequip then
            GameTooltip:SetText("Unequip")
            GameTooltip:AddLine("Remove the item from this slot.", 0.7, 0.7, 0.72)
            GameTooltip:Show()
        elseif self.entry and self.entry.link then
            GameTooltip:SetHyperlink(self.entry.link)
            GameTooltip:Show()
        elseif self.entry and self.entry.id and GameTooltip.SetItemByID then
            GameTooltip:SetItemByID(self.entry.id)
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
        ScheduleHide()
    end)
    b:SetScript("OnClick", function(self)
        EquipFromFlyout(self.entry, parent.slot)
    end)
    return b
end

local function BuildFlyoutButtons(invSlot)
    local f = EnsureFlyout()
    local db = State.db
    local items = Engine.GetSlotItems(invSlot)
    local worn = GetInventoryItemID and GetInventoryItemID("player", invSlot)
    local list = {}
    for i = 1, #items do
        list[#list + 1] = items[i]
    end

    local allowUnequip = (not db or db.allowUnequip ~= false) and worn
    if allowUnequip then
        list[#list + 1] = {
            unequip = true,
            name = "Unequip",
            icon = SF.UNEQUIP_ICON,
            quality = 0,
        }
    end

    -- Nothing to swap and slot empty: do not show a blank flyout.
    if #list == 0 then
        HideFlyout()
        return nil
    end

    local info = Const.SLOT_BY_ID[invSlot]
    f.header:SetText((info and info.label) or ("Slot " .. tostring(invSlot)))

    local horizontal = not db or db.flyoutOrient ~= "VERTICAL"
    local count = #list
    local cols = horizontal and min(count, 8) or 1
    local rows = horizontal and ceil(count / cols) or count
    local headerH = 18
    local pad = 6

    for i = 1, max(#f.buttons, count) do
        local b = f.buttons[i]
        if not b then
            b = MakeFlyoutButton(f)
            f.buttons[i] = b
        end
        if i <= count then
            local entry = list[i]
            b.entry = entry
            if entry.unequip then
                b.icon:SetTexture(SF.UNEQUIP_ICON)
                b.icon:SetVertexColor(0.85, 0.35, 0.35)
                Paint(b.border, Const.GOLD[1], Const.GOLD[2], Const.GOLD[3], 0.85)
            else
                b.icon:SetTexture(entry.icon or Const.QUESTION)
                b.icon:SetVertexColor(1, 1, 1)
                local r, g, bl = QualityRGB(entry.quality)
                Paint(b.border, r, g, bl, 0.95)
            end
            local col = ((i - 1) % cols)
            local row = floor((i - 1) / cols)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", pad + col * (FLYOUT_BTN + 3), -(headerH + pad + row * (FLYOUT_BTN + 3)))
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

    f:SetSize(
        pad * 2 + cols * (FLYOUT_BTN + 3) - 3,
        headerH + pad * 2 + rows * (FLYOUT_BTN + 3) - 3
    )
    f.slot = invSlot
    StyleXiusPanel(f)
    return f
end

local function AnchorFlyout(f, anchor)
    f:ClearAllPoints()
    if not anchor then
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        return
    end
    -- Open beside the slot, inward toward the character model when possible.
    local ax = anchor.GetCenter and select(1, anchor:GetCenter())
    local ux = UIParent.GetCenter and select(1, UIParent:GetCenter())
    if ax and ux and ax > ux then
        f:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -4, 2)
    else
        f:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 4, 2)
    end
end

local function ShowFlyoutForSlot(invSlot, anchor)
    local db = State.db
    if not db or db.flyoutEnabled == false or db.enabled == false then
        return
    end
    local f = BuildFlyoutButtons(invSlot)
    if not f then
        return
    end
    f.anchor = anchor
    AnchorFlyout(f, anchor)
    SF.hideToken = (SF.hideToken or 0) + 1
    f:Show()
end

function SlotFlyout.OpenSlot(invSlot, anchor)
    ShowFlyoutForSlot(invSlot, anchor)
end

---------------------------------------------------------------------------
-- Set editor (New / Update)
---------------------------------------------------------------------------

local function EnsureEditor()
    if SF.editor then
        return SF.editor
    end
    local f = CreateFrame("Frame", "XiusGearSetEditor", UIParent)
    f:SetSize(360, 420)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    StyleXiusPanel(f)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -12)
    title:SetTextColor(Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
    title:SetText("New Gear Set")
    f.title = title

    local nameLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    nameLabel:SetPoint("TOPLEFT", 16, -42)
    nameLabel:SetText("Name")

    local nameBox = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    nameBox:SetSize(200, 20)
    nameBox:SetPoint("TOPLEFT", 60, -40)
    nameBox:SetAutoFocus(false)
    f.nameBox = nameBox

    local iconLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    iconLabel:SetPoint("TOPLEFT", 16, -70)
    iconLabel:SetText("Icon")

    f.iconButtons = {}
    f.selectedIcon = Const.SET_ICONS[1]
    for i = 1, #Const.SET_ICONS do
        local b = CreateFrame("Button", nil, f)
        b:SetSize(24, 24)
        local col = (i - 1) % 8
        local row = floor((i - 1) / 8)
        b:SetPoint("TOPLEFT", 60 + col * 28, -68 - row * 28)
        local tex = b:CreateTexture(nil, "ARTWORK")
        tex:SetAllPoints()
        tex:SetTexture(Const.SET_ICONS[i])
        tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        b.tex = tex
        b.path = Const.SET_ICONS[i]
        local hl = b:CreateTexture(nil, "OVERLAY")
        hl:SetAllPoints()
        Paint(hl, Const.GOLD[1], Const.GOLD[2], Const.GOLD[3], 0.35)
        hl:Hide()
        b.hl = hl
        b:SetScript("OnClick", function(self)
            f.selectedIcon = self.path
            for j = 1, #f.iconButtons do
                f.iconButtons[j].hl:Hide()
            end
            self.hl:Show()
        end)
        f.iconButtons[i] = b
    end
    f.iconButtons[1].hl:Show()

    local slotLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    slotLabel:SetPoint("TOPLEFT", 16, -180)
    slotLabel:SetText("Include slots")
    slotLabel:SetTextColor(Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])

    f.slotChecks = {}
    for i = 1, #Const.SLOTS do
        local s = Const.SLOTS[i]
        local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        cb:SetSize(22, 22)
        local col = (i - 1) % 2
        local row = floor((i - 1) / 2)
        cb:SetPoint("TOPLEFT", 16 + col * 170, -198 - row * 20)
        cb:SetChecked(true)
        if cb.Text then
            cb.Text:SetText(s.label)
            cb.Text:SetTextColor(0.85, 0.85, 0.88)
        end
        cb.slotId = s.id
        f.slotChecks[i] = cb
    end

    local saveBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    saveBtn:SetSize(90, 22)
    saveBtn:SetPoint("BOTTOMLEFT", 16, 14)
    saveBtn:SetText("Save")
    saveBtn:SetScript("OnClick", function()
        local name = nameBox:GetText()
        name = name and name:match("^%s*(.-)%s*$") or ""
        if name == "" then
            Fn.Print("Enter a set name.")
            return
        end
        local meta = Fn.GetMeta(name)
        meta.ignored = meta.ignored or {}
        for i = 1, #f.slotChecks do
            local cb = f.slotChecks[i]
            meta.ignored[cb.slotId] = not cb:GetChecked()
        end
        meta.icon = f.selectedIcon
        local ok, err
        if f.mode == "update" and Engine.GetSetID(name) then
            ok, err = Engine.SaveSet(name, f.selectedIcon)
        else
            ok, err = Engine.CreateSet(name, f.selectedIcon)
        end
        if ok then
            Fn.Print((f.mode == "update" and "Updated: " or "Created: ") .. name)
            f:Hide()
            SlotFlyout.RefreshStrip()
            if ns.QuickBar and ns.QuickBar.Refresh then
                ns.QuickBar.Refresh()
            end
        else
            Fn.Print("Failed: " .. tostring(err))
        end
    end)

    local cancelBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    cancelBtn:SetSize(90, 22)
    cancelBtn:SetPoint("BOTTOMRIGHT", -16, 14)
    cancelBtn:SetText("Cancel")
    cancelBtn:SetScript("OnClick", function()
        f:Hide()
    end)

    if UISpecialFrames then
        UISpecialFrames[#UISpecialFrames + 1] = "XiusGearSetEditor"
    end
    SF.editor = f
    return f
end

function SlotFlyout.OpenEditor(mode, setName)
    local f = EnsureEditor()
    f.mode = mode or "new"
    f.title:SetText(mode == "update" and "Update Gear Set" or "New Gear Set")
    f.nameBox:SetText(setName or "")
    f.nameBox:SetEnabled(mode ~= "update")
    local meta = setName and Fn.GetMeta(setName) or nil
    f.selectedIcon = (meta and meta.icon) or Const.SET_ICONS[1]
    for i = 1, #f.iconButtons do
        if f.iconButtons[i].path == f.selectedIcon then
            f.iconButtons[i].hl:Show()
        else
            f.iconButtons[i].hl:Hide()
        end
    end
    for i = 1, #f.slotChecks do
        local cb = f.slotChecks[i]
        local ignored = meta and meta.ignored and meta.ignored[cb.slotId]
        cb:SetChecked(not ignored)
    end
    f:Show()
end

---------------------------------------------------------------------------
-- Bottom CharacterFrame set bar (dropdown + Save / New / Delete)
---------------------------------------------------------------------------

local function HideDropMenu()
    if SF.dropMenu then
        SF.dropMenu:Hide()
    end
end

local function EnsureDropMenu()
    if SF.dropMenu then
        return SF.dropMenu
    end
    local menu = CreateFrame("Frame", "XiusGearSetDropMenu", UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu:Hide()
    StyleXiusPanel(menu)
    menu.buttons = {}
    SF.dropMenu = menu
    return menu
end

local function SetSelected(name, equipNow)
    local strip = SF.strip
    if strip then
        strip.selected = name
    end
    if name and name ~= "" then
        State.currentSet = name
        if equipNow then
            Engine.EquipSet(name)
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
    local sets = Engine.ListSets()
    local rows = { { name = "", label = "<No Set>" } }
    for i = 1, #sets do
        local mark = sets[i].equipped and "  |cff66ff66●|r" or ""
        rows[#rows + 1] = { name = sets[i].name, label = sets[i].name .. mark }
    end

    local width = max(160, strip.drop:GetWidth())
    for i = 1, max(#menu.buttons, #rows) do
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
            Paint(hl, Const.GOLD[1], Const.GOLD[2], Const.GOLD[3], 0.18)
            b:SetScript("OnClick", function(self)
                if self.setName == "" then
                    if strip then
                        strip.selected = nil
                    end
                    HideDropMenu()
                    SlotFlyout.RefreshStrip()
                else
                    SetSelected(self.setName, true)
                end
            end)
            menu.buttons[i] = b
        end
        if i <= #rows then
            b.setName = rows[i].name
            b.label:SetText(rows[i].label)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 2, -2 - (i - 1) * 18)
            b:SetPoint("TOPRIGHT", -2, -2 - (i - 1) * 18)
            b:Show()
        else
            b:Hide()
        end
    end
    menu:SetSize(width, 4 + #rows * 18)
    menu:ClearAllPoints()
    menu:SetPoint("BOTTOMLEFT", strip.drop, "TOPLEFT", 0, 2)
    menu:Show()
end

local function MakeStripButton(parent, text, width, tip, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 20)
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
            GameTooltip:Hide()
        end
    end)
    return b
end

local function EnsureStrip()
    if SF.strip then
        return SF.strip
    end
    local parent = ParentFrame()
    local f = CreateFrame("Frame", "XiusGearSetStrip", parent)
    f:SetSize(320, SF.STRIP_H)
    -- Flush under CharacterFrame — never over Level text / model / stats.
    f:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", 0, -2)
    f:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", 0, -2)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(true)
    StyleXiusPanel(f)

    local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", 8, 0)
    label:SetTextColor(Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
    label:SetText("Set")
    f.label = label

    local drop = CreateFrame("Button", nil, f)
    drop:SetSize(140, 20)
    drop:SetPoint("LEFT", label, "RIGHT", 6, 0)
    local dropBG = drop:CreateTexture(nil, "BACKGROUND")
    dropBG:SetAllPoints()
    Paint(dropBG, 0.08, 0.08, 0.09, 0.95)
    local dropBorder = drop:CreateTexture(nil, "BORDER")
    dropBorder:SetPoint("TOPLEFT", 0, 0)
    dropBorder:SetPoint("BOTTOMRIGHT", 0, 0)
    Paint(dropBorder, Const.GOLD[1], Const.GOLD[2], Const.GOLD[3], 0.7)
    local dropInset = drop:CreateTexture(nil, "ARTWORK")
    dropInset:SetPoint("TOPLEFT", 1, -1)
    dropInset:SetPoint("BOTTOMRIGHT", -1, 1)
    Paint(dropInset, 0.08, 0.08, 0.09, 0.95)
    local dropText = drop:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dropText:SetPoint("LEFT", 6, 0)
    dropText:SetPoint("RIGHT", -16, 0)
    dropText:SetJustifyH("LEFT")
    dropText:SetText("<No Set>")
    drop.text = dropText
    local arrow = drop:CreateTexture(nil, "OVERLAY")
    arrow:SetSize(10, 10)
    arrow:SetPoint("RIGHT", -4, 0)
    arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    arrow:SetVertexColor(Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
    drop:SetScript("OnClick", function()
        if SF.dropMenu and SF.dropMenu:IsShown() then
            HideDropMenu()
        else
            OpenDropMenu()
        end
    end)
    f.drop = drop

    f.btnSave = MakeStripButton(f, "Save", 48, "Update selected set from worn gear", function()
        if f.selected then
            SlotFlyout.OpenEditor("update", f.selected)
        else
            Fn.Print("Select a set first, or click New.")
        end
    end)
    f.btnNew = MakeStripButton(f, "New", 44, "Create a new gear set", function()
        SlotFlyout.OpenEditor("new")
    end)
    f.btnDelete = MakeStripButton(f, "Delete", 54, "Delete selected set", function()
        if not f.selected then
            Fn.Print("Select a set first.")
            return
        end
        local name = f.selected
        StaticPopupDialogs["XIUSGEARSET_DELETE"] = {
            text = "Delete gear set \"%s\"?",
            button1 = YES or "Yes",
            button2 = NO or "No",
            OnAccept = function()
                Engine.DeleteSet(name)
                f.selected = nil
                SlotFlyout.RefreshStrip()
            end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
        }
        StaticPopup_Show("XIUSGEARSET_DELETE", name)
    end)

    f.btnSave:SetPoint("LEFT", drop, "RIGHT", 8, 0)
    f.btnNew:SetPoint("LEFT", f.btnSave, "RIGHT", 4, 0)
    f.btnDelete:SetPoint("LEFT", f.btnNew, "RIGHT", 4, 0)

    SF.strip = f
    return f
end

function SlotFlyout.RefreshStrip()
    local db = State.db
    local f = EnsureStrip()
    if not db or db.enabled == false or db.showSetStrip == false then
        f:Hide()
        HideDropMenu()
        return
    end
    local parent = ParentFrame()
    if not (parent and parent:IsShown()) then
        f:Hide()
        HideDropMenu()
        return
    end

    -- Keep flush under CharacterFrame if parent was recreated.
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", 0, -2)
    f:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", 0, -2)
    StyleXiusPanel(f)

    local selected = f.selected
    if not selected or selected == "" then
        selected = State.currentSet
        local sets = Engine.ListSets()
        for i = 1, #sets do
            if sets[i].equipped then
                selected = sets[i].name
                break
            end
        end
        f.selected = selected
    end
    if selected and selected ~= "" and Engine.GetSetID(selected) then
        f.drop.text:SetText(selected)
        f.drop.text:SetTextColor(Const.GOLD[1], Const.GOLD[2], Const.GOLD[3])
    else
        f.selected = nil
        f.drop.text:SetText("<No Set>")
        f.drop.text:SetTextColor(0.65, 0.65, 0.68)
    end
    f:Show()
end

---------------------------------------------------------------------------
-- PaperDoll slot hover (no corner tabs)
---------------------------------------------------------------------------

local function SlotFrameName(slotInfo)
    return "Character" .. slotInfo.name
end

local function CanOpenOnHover()
    local db = State.db
    if not db or db.enabled == false or db.flyoutEnabled == false then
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

local function HookAllSlots()
    for i = 1, #Const.SLOTS do
        HookSlot(Const.SLOTS[i])
    end
end

function SlotFlyout.OnLogin()
    HookAllSlots()
    local parent = ParentFrame()
    if parent then
        parent:HookScript("OnShow", function()
            HookAllSlots()
            SlotFlyout.RefreshStrip()
        end)
        parent:HookScript("OnHide", function()
            HideFlyout()
            HideDropMenu()
            if SF.strip then
                SF.strip:Hide()
            end
        end)
    end
    if PaperDollFrame and PaperDollFrame ~= parent then
        PaperDollFrame:HookScript("OnShow", function()
            SlotFlyout.RefreshStrip()
        end)
    end

    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("ADDON_LOADED")
    watcher:RegisterEvent("EQUIPMENT_SETS_CHANGED")
    watcher:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    watcher:SetScript("OnEvent", function(_, event, name)
        if event == "ADDON_LOADED" then
            if name == "Blizzard_CharacterUI" or name == "Blizzard_UIPanels_Game" then
                HookAllSlots()
                SlotFlyout.RefreshStrip()
            end
            return
        end
        SlotFlyout.RefreshStrip()
    end)

    if parent and parent:IsShown() then
        SlotFlyout.RefreshStrip()
    end
end

function SlotFlyout.Refresh()
    SlotFlyout.RefreshStrip()
end

UI.RefreshStrip = SlotFlyout.RefreshStrip
