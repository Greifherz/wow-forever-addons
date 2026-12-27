local addonName, ns = ...

local WIDTH, HEIGHT, ROW_HEIGHT = 480, 420, 22
local window, content, nameBox, noteBox, saveButton, emptyText
local rows = {}

StaticPopupDialogs.BOOKOFGRUDGES_REMOVE = {
    text = "Strike %s from the Book of Grudges?\nThis removes it for the whole guild.",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, name) ns.RemoveGrudge(name) end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local function createFrameWindow()
    local ok, f = pcall(CreateFrame, "Frame", "BookOfGrudgesFrame", UIParent, "BasicFrameTemplateWithInset")
    if ok and f then return f end
    f = CreateFrame("Frame", "BookOfGrudgesFrame", UIParent, "BackdropTemplate")
    f:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        edgeSize = 24,
        insets = { left = 6, right = 6, top = 6, bottom = 6 },
    })
    return f
end

local function save()
    if ns.SetGrudge(nameBox:GetText(), noteBox:GetText()) then
        nameBox:SetText("")
        noteBox:SetText("")
        nameBox:ClearFocus()
        noteBox:ClearFocus()
    end
end

local function makeBox(width, x, maxBytes)
    local box = CreateFrame("EditBox", nil, window, "InputBoxTemplate")
    box:SetSize(width, 20)
    box:SetPoint("TOPLEFT", x, -48)
    box:SetAutoFocus(false)
    box:SetMaxBytes(maxBytes)
    box:SetScript("OnEscapePressed", box.ClearFocus)
    box:SetScript("OnEnterPressed", save)
    return box
end

local function makeLabel(text, x)
    local label = window:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", x - 4, -34)
    label:SetText(text)
end

local function makeText(row, font, x, width)
    local fs = row:CreateFontString(nil, "OVERLAY", font)
    fs:SetPoint("LEFT", x, 0)
    fs:SetWidth(width)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function showRowTooltip(row)
    local e = row.entry
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(e.name, 1, 1, 1)
    GameTooltip:AddLine(e.note ~= "" and e.note or "(no note)", 1, 0.82, 0, true)
    GameTooltip:AddLine("By " .. e.by .. " on " .. date("%Y-%m-%d", e.ts), 0.6, 0.6, 0.6)
    GameTooltip:AddLine("Click to edit", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local function createRow(i)
    local row = CreateFrame("Button", nil, content)
    row:SetSize(content:GetWidth(), ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    row.name = makeText(row, "GameFontHighlightSmall", 4, 140)
    row.note = makeText(row, "GameFontNormalSmall", 150, 188)
    row.date = makeText(row, "GameFontDisableSmall", 342, 66)

    local remove = CreateFrame("Button", nil, row, "UIPanelCloseButton")
    remove:SetSize(20, 20)
    remove:SetPoint("RIGHT", -2, 0)
    remove:SetScript("OnClick", function()
        StaticPopup_Show("BOOKOFGRUDGES_REMOVE", row.entry.name, nil, row.entry.name)
    end)

    row:SetScript("OnClick", function()
        nameBox:SetText(row.entry.name)
        noteBox:SetText(row.entry.note)
        noteBox:SetFocus()
    end)
    row:SetScript("OnEnter", showRowTooltip)
    row:SetScript("OnLeave", GameTooltip_Hide)

    rows[i] = row
    return row
end

local function createWindow()
    window = createFrameWindow()
    window:SetSize(WIDTH, HEIGHT)
    window:SetFrameStrata("HIGH")
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        ns.db.position = { point, relPoint, x, y }
    end)
    local p = ns.db.position
    if p then window:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else window:SetPoint("CENTER") end
    window:Hide()
    tinsert(UISpecialFrames, "BookOfGrudgesFrame") -- Escape closes it

    if not window.CloseButton then
        local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -4, -4)
    end

    window.title = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    window.title:SetPoint("TOP", 0, -6)

    makeLabel("First and last name", 20)
    makeLabel("What they did", 174)
    nameBox = makeBox(140, 20, 64)
    noteBox = makeBox(210, 174, ns.NOTE_MAX_BYTES + 1)
    nameBox:SetScript("OnTabPressed", function() noteBox:SetFocus() end)
    noteBox:SetScript("OnTabPressed", function() nameBox:SetFocus() end)

    saveButton = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    saveButton:SetSize(72, 22)
    saveButton:SetPoint("TOPLEFT", 392, -47)
    saveButton:SetText("Save")
    saveButton:SetScript("OnClick", save)

    local scroll = CreateFrame("ScrollFrame", nil, window, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -80)
    scroll:SetPoint("BOTTOMRIGHT", -32, 12)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH - 44, 1)
    scroll:SetScrollChild(content)

    emptyText = window:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyText:SetPoint("CENTER", scroll, "CENTER")

    window:SetScript("OnShow", function() ns.Refresh() end)
end

function ns.Refresh()
    if not window or not window:IsShown() then return end

    local list = {}
    for _, e in pairs(ns.book or {}) do
        if not e.del then list[#list + 1] = e end
    end
    table.sort(list, function(a, b) return a.name < b.name end)

    for i, e in ipairs(list) do
        local row = rows[i] or createRow(i)
        row.entry = e
        row.name:SetText(e.name)
        row.note:SetText(e.note)
        row.date:SetText(date("%Y-%m-%d", e.ts))
        row:Show()
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    content:SetHeight(math.max(1, #list * ROW_HEIGHT))

    window.title:SetText(("Book of Grudges (%d)"):format(#list))
    if not ns.book then
        emptyText:SetText("Join a guild to open its Book of Grudges.")
    elseif #list == 0 then
        emptyText:SetText("The book is empty. May it stay that way.")
    else
        emptyText:SetText("")
    end
    local enabled = ns.book ~= nil
    nameBox:SetEnabled(enabled)
    noteBox:SetEnabled(enabled)
    saveButton:SetEnabled(enabled)
end

function ns.ToggleWindow()
    if not window then createWindow() end
    if window:IsShown() then
        window:Hide()
        return
    end
    window:Show()
    -- Targeting the offender before opening the book fills in their name.
    if nameBox:GetText() == "" then
        local _, display = ns.UnitKey("target")
        if display and display ~= select(2, ns.NormalizeName(ns.MyName())) then
            nameBox:SetText(display)
            noteBox:SetFocus()
        end
    end
end
