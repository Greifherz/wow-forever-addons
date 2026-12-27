local addonName, ns = ...
local readable = ns.readable

local WIDTH, ROW_HEIGHT, BAR_HEIGHT = 320, 30, 15
local BAR_WIDTH = WIDTH - 12

local frame = CreateFrame("Frame", "AggroWatchFrame", UIParent, "BackdropTemplate")
ns.frame = frame
frame:SetSize(WIDTH, 26)
frame:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
})
frame:SetBackdropColor(0, 0, 0, 0.6)
frame:SetBackdropBorderColor(0.4, 0.4, 0.4, 0.8)
frame:SetClampedToScreen(true)
frame:SetMovable(true)
frame:EnableMouse(false) -- clicks pass through except while moving it
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    AggroWatchDB.point = { point, relPoint, x, y }
end)
frame:Hide()

local header = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
header:SetPoint("TOPLEFT", 8, -6)
header:SetText("Threat")

local rows = {}
for i = 1, ns.MAX_ROWS do
    local row = CreateFrame("Frame", nil, frame)
    row:SetSize(BAR_WIDTH, ROW_HEIGHT - 2)
    row:SetPoint("TOPLEFT", 6, -20 - (i - 1) * ROW_HEIGHT)

    row.bar = ns.NewBar(row, BAR_WIDTH, BAR_HEIGHT)
    local track = row.bar.track
    track:SetPoint("TOPLEFT")

    -- Text on its own frame, above every bar.
    local top = CreateFrame("Frame", nil, row)
    top:SetAllPoints(track)
    top:SetFrameLevel(track:GetFrameLevel() + 20)

    row.left = top:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.left:SetPoint("LEFT", 4, 0)
    row.left:SetWidth(160)
    row.left:SetJustifyH("LEFT")
    row.left:SetWordWrap(false)

    row.arrow = top:CreateTexture(nil, "OVERLAY")
    row.arrow:SetSize(12, 12)
    row.arrow:SetPoint("RIGHT", -3, 0)
    row.arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")

    row.right = top:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.right:SetPoint("RIGHT", row.arrow, "LEFT", -3, 0)
    row.right:SetJustifyH("RIGHT")

    -- Second line: every group member's % of your threat (real numbers, possibly hidden-but-displayed).
    row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.sub:SetPoint("TOPLEFT", track, "BOTTOMLEFT", 4, -1)
    row.sub:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    row.sub:SetJustifyH("LEFT")
    row.sub:SetWordWrap(false)
    row.sub:SetTextColor(0.8, 0.8, 0.8)

    row:Hide()
    rows[i] = row
end

local function iconText(index)
    return index and ("|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_" .. index .. ":0|t ") or ""
end

local function setName(fs, icon, name)
    if readable(name) then
        fs:SetText(icon .. (name or "?"))
    elseif not pcall(function() fs:SetText(icon .. name) end) then
        fs:SetText(icon .. "?")
    end
end

-- Loose mobs first, then yours (closest calls first), then the ones another tank has.
local function rank(d)
    return d.loose and 0 or (d.cotank and 2 or 1)
end

local function rightText(row, d)
    local text = row.right
    if d.loose then
        row.bar:Alarm(ns.blink())
        text:SetText(d.holder == "me" and "ON YOU" or (d.who and ("LOOSE: " .. d.who) or "LOOSE"))
    elseif d.cotank then
        row.bar:CoTank()
        text:SetTextColor(0.45, 0.7, 1)
        text:SetText((d.who or "tank") .. " (tank)")
    elseif d.kind == "hidden" then -- the numbers are hidden from the addon, but the game draws them
        row.bar:Fill(d.raws)
        if d.status == 2 or (d.status == 1 and not ns.iAmTank) then
            text:SetTextColor(1, 0.4, 0)
            text:SetText(ns.iAmTank and "LOSING" or "above tank")
        else
            text:SetText(d.status == 3 and "tanking" or "")
        end
    else
        row.bar:Fill({ d.pct })
        local who = "you" -- your % of the tank's threat
        if d.holder == "me" then who = d.who end -- the top challenger's % of yours, nil when nobody is close
        text:SetText(who and (who .. " " .. math.floor(d.pct + 0.5) .. "%") or "solo")
    end
end

function ns.render(list)
    table.sort(list, function(a, b)
        local ra, rb = rank(a), rank(b)
        if ra ~= rb then return ra < rb end
        return a.pct > b.pct
    end)
    local n = math.min(#list, ns.MAX_ROWS)
    for i = 1, n do
        local d, row = list[i], rows[i]
        setName(row.left, iconText(d.icon), d.mob)
        local shade = d.isTarget and 1 or 0.75
        row.left:SetTextColor(shade, shade, shade)
        row.right:SetTextColor(1, 1, 1)
        row.arrow:Hide()
        rightText(row, d)

        if d.kind == "exact" and not d.cotank and d.trend and math.abs(d.trend) >= ns.TREND_MIN then
            local rising = d.trend > 0
            -- d.pct is the top challenger's % of you when you have the mob, else your % of whoever has it.
            -- A rising number is good when you want the mob to change hands: you're a tank and someone
            -- else has it, or you aren't and you have it.
            local good = (d.holder == "me") ~= (ns.iAmTank and true or false)
            if rising == good then row.arrow:SetVertexColor(0.2, 1, 0.2) else row.arrow:SetVertexColor(1, 0.2, 0.2) end
            row.arrow:SetTexCoord(0, 1, rising and 1 or 0, rising and 0 or 1)
            row.arrow:Show()
        end

        ns.setText(row.sub, d.line, "") -- always a string, possibly hidden: never truth-test it
        row:Show()
    end
    for i = n + 1, ns.MAX_ROWS do rows[i]:Hide() end

    frame:SetHeight(20 + n * ROW_HEIGHT + 6)
    frame:SetShown(n > 0)
end

function ns.renderSample()
    ns.render({
        { kind = "exact", mob = "Drag me to move", holder = "me", who = "Healer", pct = 96, icon = 8, trend = 6,
          loose = false, isTarget = true, line = "Healer 96%  Mage 40%  Rogue 12%" },
        { kind = "hidden", mob = "/aggrowatch to lock", holder = "me", status = 2, pct = 100, loose = false,
          line = "Mage 112%  Healer 30%", raws = { 112, 30 } },
        { kind = "hidden", mob = "Another tank's mob", holder = "tank", who = "Tank", cotank = true, pct = -3,
          loose = false, line = "Mage 60%" },
        { kind = "hidden", mob = "A loose mob", holder = "other", who = "Rogue", status = 0, pct = 0,
          loose = true, line = "Rogue 100%" },
    })
end
