local addonName, ns = ...
local readable = ns.readable

-- A threat strip right under each mob's health bar: the same bar as in the window, so you can tell which
-- of several look-alike mobs is getting away. A loose mob blinks red; one another tank has is dark blue.
--
-- Placement, from Blizzard's Forever nameplate code: the name and debuffs sit above the health bar, the
-- raid and elite icons left of it, the level badge and crowd-control icons right of it, and the cast bar
-- (with the spell name) below it. The strip sits right under the health bar; while the mob casts it moves
-- under the cast bar, which would otherwise draw over it (frame level 100).
-- Anchored only to the plate's UnitFrame and its children: anchoring to the plate itself (NamePlateN)
-- breaks Blizzard's nameplate layout on Forever.

local HEIGHT = 11
local GAP = 1 -- between the strip and what's above it
local FALLBACK_WIDTH = 150
local strips = {} -- [plate UnitFrame] = bar. Plates are reused for other mobs; a strip stays with its frame.
local errorShown = false

local function number(ok, ...)
    if not (ok and readable(...)) then return end
    for i = 1, select("#", ...) do
        if type((select(i, ...))) ~= "number" then return end
    end
    return ...
end

local function widthOf(healthBar)
    local w = number(pcall(healthBar.GetWidth, healthBar))
    if w and w > 0 then return w end
end

-- The cast bar area: the container also holds the spell name under the bar.
local function castArea(unitFrame)
    local container = unitFrame.CastBarsContainer
    return container, (container and container.castBar) or unitFrame.castBar
end

-- Whether the mob's cast bar is up. The cast bar itself is the best answer (it stays up while fading
-- out); if that can't be read, ask whether the unit is casting. Its spell name may be hidden, but
-- testing it for nil is allowed.
local function casting(unitFrame, unit)
    local _, castBar = castArea(unitFrame)
    if castBar then
        local ok, shown = pcall(castBar.IsShown, castBar)
        if ok and readable(shown) then return shown and true or false end
    end
    local ok, isCasting = pcall(function()
        return (UnitCastingInfo(unit) or UnitChannelInfo(unit)) and true or false
    end)
    return ok and isCasting
end

-- Under the health bar, or under the whole cast bar area while the mob casts.
local function anchor(bar, unitFrame, healthBar, low)
    if bar.low == low then return end
    bar.low = low
    local track = bar.track
    track:ClearAllPoints()
    local container, castBar = castArea(unitFrame)
    local below = low and (container or castBar)
    if below then
        -- line up with the health bar, which may be inset from the cast bar area
        local hLeft, cLeft = number(pcall(function() return healthBar:GetLeft(), below:GetLeft() end))
        track:SetPoint("TOPLEFT", below, "BOTTOMLEFT", (hLeft and cLeft) and hLeft - cLeft or 0, -GAP)
    else
        track:SetPoint("TOPLEFT", healthBar, "BOTTOMLEFT", 0, -GAP)
    end
end

local function stripFor(d)
    local unitFrame = d.plate.UnitFrame
    local healthBar = unitFrame and unitFrame.healthBar
    if not healthBar then return end
    local bar = strips[unitFrame]
    if not bar then
        bar = ns.NewBar(unitFrame, widthOf(healthBar) or FALLBACK_WIDTH, HEIGHT)
        strips[unitFrame] = bar
    else
        local w = widthOf(healthBar) -- the level badge narrows the health bar on some mobs
        if w then bar:SetWidth(w) end
    end
    anchor(bar, unitFrame, healthBar, casting(unitFrame, d.unit))
    return bar
end

local function paint(d)
    local bar = stripFor(d)
    if not bar then return end
    if d.loose then
        bar:Alarm(ns.blink())
    elseif d.cotank then
        bar:CoTank()
    elseif d.kind == "exact" then
        bar:Fill({ d.pct })
    elseif d.raws then
        bar:Fill(d.raws)
    else
        return -- hidden numbers in a raid: no per-member values to draw
    end
    bar.track:Show()
    return bar
end

local shown = {}
function ns.renderPlates(rows)
    wipe(shown)
    for _, d in ipairs(rows) do
        if d.plate then
            local ok, bar = pcall(paint, d)
            if ok and bar then
                shown[bar] = true
            elseif not ok and not errorShown then
                errorShown = true
                ns.say("nameplate error (the window keeps working): " .. tostring(bar))
            end
        end
    end
    for _, bar in pairs(strips) do
        if not shown[bar] then bar.track:Hide() end
    end
end

-- A plate going away is handed to another mob soon after: clear its strip right away.
local events = CreateFrame("Frame")
events:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
events:SetScript("OnEvent", function(_, _, unit)
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    local bar = ok and plate and plate.UnitFrame and strips[plate.UnitFrame]
    if bar then bar.track:Hide() end
end)
