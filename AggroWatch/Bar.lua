local addonName, ns = ...

-- The threat bar, used in the window and under nameplates.
-- It runs from 0 to 130% of your threat: melee attackers pull at 110, ranged at 130.
-- Each colour zone is its own StatusBar covering only its stretch of the bar. Given one value, the game
-- clamps it into every zone, so the bar fills up to the value and its tip shows how hot it is.
-- StatusBar:SetValue accepts a hidden number, so this works on mobs whose threat the game won't show the
-- addon. One set of zones per group member, stacked: the longest fill, the top challenger, shows on top.

local TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"
local SCALE_MAX = 130
local ZONES = {
    { 0, 70, 0.2, 0.75, 0.2 },          -- green
    { 70, 90, 1, 0.82, 0 },             -- yellow
    { 90, 110, 1, 0.4, 0 },             -- orange: closing in on a melee pull
    { 110, SCALE_MAX, 0.9, 0.1, 0.1 },  -- red: melee would have pulled; ranged pulls at the end
}

local Bar = {}
Bar.__index = Bar

-- Blinks twice a second, for mobs that have left you.
function ns.blink()
    return math.floor(GetTime() * 2) % 2 == 0 and 1 or 0.45
end

local function place(segment, zone, width, height)
    local lo, hi = zone[1], zone[2]
    segment:ClearAllPoints()
    segment:SetPoint("TOPLEFT", width * lo / SCALE_MAX, 0)
    segment:SetSize(width * (hi - lo) / SCALE_MAX, height)
end

-- A bar inside parent. The caller positions bar.track.
function ns.NewBar(parent, width, height)
    local track = CreateFrame("Frame", nil, parent)
    local bg = track:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.5)
    local alarm = track:CreateTexture(nil, "ARTWORK") -- one colour across the whole bar (Flood)
    alarm:SetAllPoints()
    alarm:SetTexture(TEXTURE)
    alarm:Hide()
    local bar = setmetatable({ track = track, alarm = alarm, layers = {}, height = height }, Bar)
    bar:SetWidth(width)
    return bar
end

function Bar:SetWidth(width)
    if width == self.width then return end
    self.width = width
    self.track:SetSize(width, self.height)
    for _, segments in ipairs(self.layers) do
        for z, segment in ipairs(segments) do place(segment, ZONES[z], width, self.height) end
    end
end

function Bar:layer(k)
    local segments = self.layers[k]
    if not segments then
        segments = {}
        for z, zone in ipairs(ZONES) do
            local segment = CreateFrame("StatusBar", nil, self.track)
            place(segment, zone, self.width, self.height)
            segment:SetStatusBarTexture(TEXTURE)
            segment:SetStatusBarColor(zone[3], zone[4], zone[5])
            segment:SetMinMaxValues(zone[1], zone[2])
            segments[z] = segment
        end
        self.layers[k] = segments
    end
    return segments
end

-- Fills the bar to each value in the list, plain or hidden. Never reads them.
function Bar:Fill(values)
    self.alarm:Hide()
    local n = values and #values or 0
    for k = 1, n do
        for _, segment in ipairs(self:layer(k)) do
            segment:SetValue(values[k])
            segment:Show()
        end
    end
    for k = n + 1, #self.layers do
        for _, segment in ipairs(self.layers[k]) do segment:Hide() end
    end
end

-- The whole bar in one colour, at this alpha.
function Bar:Flood(r, g, b, alpha)
    self:Fill(nil)
    self.alarm:SetVertexColor(r, g, b)
    self.alarm:SetAlpha(alpha or 1)
    self.alarm:Show()
end

-- Red: the mob is loose. Pass ns.blink() as the alpha to blink.
function Bar:Alarm(alpha)
    self:Flood(0.8, 0.1, 0.1, alpha)
end

-- Dark blue: another tank has the mob.
ns.COTANK_COLOR = { 0.05, 0.3, 0.6 }
function Bar:CoTank()
    local c = ns.COTANK_COLOR
    self:Flood(c[1], c[2], c[3], 1)
end
