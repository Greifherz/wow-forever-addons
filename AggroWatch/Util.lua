local addonName, ns = ...

ns.MAX_ROWS = 8
ns.TICK = 0.25        -- seconds between updates
ns.TREND_WINDOW = 2   -- seconds back the trend arrow compares against
ns.TREND_MIN = 3      -- percentage points that count as a change
ns.SECRET = {}        -- marker: the game hides this value from addons

-- Forever hides some values from addons (mostly in dungeons). They can be displayed, never inspected.
function ns.readable(...)
    if not issecretvalue then return true end
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then return false end
    end
    return true
end
local readable = ns.readable

function ns.say(...)
    print("|cffffd100AggroWatch:|r", ...)
end

function ns.nameOf(unit)
    local name = UnitName(unit)
    return (readable(name) and name) or "?"
end

-- First n characters of a readable string, without splitting a UTF-8 character.
function ns.short(text, n)
    local out = {}
    for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        if #out >= n then break end
        out[#out + 1] = ch
    end
    return table.concat(out)
end

-- Puts text that may be hidden on a font string; falls back if the game refuses to show it.
function ns.setText(fontString, text, fallback)
    if readable(text) then
        fontString:SetText(text)
    elseif not pcall(fontString.SetText, fontString, text) then
        fontString:SetText(fallback or "?")
    end
end

-- Tanks. Another player counts as a tank when they picked the tank role (group finder, or Set Role on
-- the raid frame) or the raid made them a main tank. You count by your role too, and when you haven't
-- picked one, by your stance or form, or Righteous Fury on a paladin.
local TANK_FORMS = { [5] = true, [8] = true, [18] = true } -- Bear Form, Dire Bear Form, Defensive Stance
local FORM_GRACE = 10 -- seconds: a warrior charges in Battle Stance and swaps to Defensive right after
local lastTankForm = -FORM_GRACE
local tankByGUID = {} -- last answer the game gave, for when it hides the role mid-fight

-- Righteous Fury. Buffs can only be read out of combat (in combat the game answers "no buff"), so the
-- answer from just before the pull is kept through the fight; the buff lasts 30 minutes.
local RIGHTEOUS_FURY = 25780
local hasFury, furyCheckedAt = false, -1
function ns.righteousFury()
    local inCombat = UnitAffectingCombat("player")
    if not readable(inCombat) or inCombat then return hasFury end
    local now = GetTime()
    if now - furyCheckedAt < 1 then return hasFury end
    furyCheckedAt = now
    local ok, found = pcall(function()
        if C_UnitAuras.GetPlayerAuraBySpellID(RIGHTEOUS_FURY) then return true end
        -- by name too, in case Forever numbers the spell differently
        return C_UnitAuras.GetAuraDataBySpellName("player", "Righteous Fury", "HELPFUL") ~= nil
    end)
    if ok then hasFury = found and true or false end
    return hasFury
end

-- true or false, nil when the game hides it.
local function assignedTank(unit)
    if IsInRaid() and GetPartyAssignment then
        local ok, mainTank = pcall(GetPartyAssignment, "MAINTANK", unit)
        if ok and readable(mainTank) and mainTank then return true end
    end
    local ok, role = pcall(UnitGroupRolesAssigned, unit)
    if ok and readable(role) then return role == "TANK" end
end

local function isTank(unit)
    local guid = UnitGUID(unit)
    guid = (readable(guid) and guid) or nil
    local tank = assignedTank(unit)
    if tank == nil then return guid and tankByGUID[guid] or false end
    if guid then tankByGUID[guid] = tank end
    return tank
end

local function iAmTank()
    local ok, role = pcall(UnitGroupRolesAssigned, "player")
    if ok and readable(role) and role and role ~= "NONE" then return role == "TANK" end
    if assignedTank("player") then return true end -- raid main tank
    local okForm, form = pcall(GetShapeshiftFormID)
    if okForm and readable(form) and form and TANK_FORMS[form] then lastTankForm = GetTime() end
    local _, class = UnitClass("player")
    if class == "WARRIOR" or class == "DRUID" then return GetTime() - lastTankForm < FORM_GRACE end
    if class == "PALADIN" then return ns.righteousFury() end
    return false
end

-- Your role as the log and the debug report show it, e.g. "TANK", "NONE form=18".
function ns.roleText(unit)
    local ok, role = pcall(UnitGroupRolesAssigned, unit)
    local text = (ok and readable(role) and tostring(role)) or "hidden"
    if IsInRaid() and GetPartyAssignment then
        local okMT, mainTank = pcall(GetPartyAssignment, "MAINTANK", unit)
        if okMT and readable(mainTank) and mainTank then text = text .. "+MT" end
    end
    return text
end

ns.others = {}     -- group unit tokens other than you, pets included
ns.tanks = {}      -- [unit] = true for the other tanks
ns.tankList = {}   -- the same units, in a list
ns.iAmTank = true
function ns.collectGroup()
    local others, tanks, tankList = ns.others, ns.tanks, ns.tankList
    wipe(others)
    wipe(tanks)
    wipe(tankList)
    ns.iAmTank = iAmTank()
    if UnitExists("pet") then others[#others + 1] = "pet" end
    local prefix, count = "party", GetNumSubgroupMembers()
    if IsInRaid() then prefix, count = "raid", GetNumGroupMembers() end
    for i = 1, count do
        local unit, pet = prefix .. i, prefix .. "pet" .. i
        if UnitExists(unit) and not UnitIsUnit(unit, "player") then
            others[#others + 1] = unit
            if isTank(unit) then
                tanks[unit] = true
                tankList[#tankList + 1] = unit
            end
        end
        if UnitExists(pet) and not UnitIsUnit(pet, "pet") then others[#others + 1] = pet end
    end
end
