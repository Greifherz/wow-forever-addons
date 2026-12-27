local addonName, ns = ...
local readable, SECRET = ns.readable, ns.SECRET

-- Reads the game's real threat. Two kinds of rows come out of here:
--   "exact"  the numbers are readable: top challenger, colors and trend.
--   "hidden" the game hides the numbers on this mob (anything but your target): every member's % is
--            still shown, as text and as a bar, because the game can display a hidden number
--            without the addon reading it.
-- Every row also says who has the mob (d.holder):
--   "me"     you
--   "tank"   another tank
--   "other"  someone who isn't a tank
--   "notme"  not you, but the game won't say who
-- and what that means for you: d.loose (sound the alarm) or d.cotank (another tank has it, all fine).

-- isTanking, threat, raw% for a unit on a mob's threat list: nil when it isn't on the list, SECRET when
-- hidden. Raw% is the unit's threat as a percentage of whoever the mob is attacking.
function ns.threatOf(unit, mob)
    local isTanking, status, _, raw, value = UnitDetailedThreatSituation(unit, mob)
    if not readable(isTanking, status, raw, value) then return SECRET end
    if status == nil or value == nil then return end
    return isTanking and true or false, value, raw
end
local threatOf = ns.threatOf

-- "Name 71%  " for one group member, also when the % is hidden: TruncateWhenZero and WrapString drop a
-- zero without the addon ever reading the number (the same technique Questie uses on Forever).
local function fragment(name, raw)
    name = ns.short(name, 7)
    if readable(raw) then
        if type(raw) ~= "number" or raw <= 0 then return "" end
        return string.format("%s %d%%  ", name, raw)
    end
    if C_StringUtil and C_StringUtil.TruncateWhenZero and C_StringUtil.WrapString then
        return C_StringUtil.WrapString(C_StringUtil.TruncateWhenZero(raw), name .. " ", "%  ")
    end
    return string.format("%s %d%%  ", name, raw)
end

-- Every group member's raw% on a mob: one line of text and the list of values for the bar. Either may
-- hold hidden numbers. type() is safe on a hidden value and tells a number from nil (not on the list).
-- The bar leaves out other tanks (one of them taking the mob is no emergency), and is skipped in a raid:
-- one bar per member would mean dozens per mob.
local function members(mob)
    local line, raws = "", (not IsInRaid()) and {} or nil
    for _, unit in ipairs(ns.others) do
        local ok, part, raw = pcall(function()
            local _, _, _, raw = UnitDetailedThreatSituation(unit, mob)
            return fragment(ns.nameOf(unit), raw), raw
        end)
        if ok then
            line = line .. part
            if raws and type(raw) == "number" and not ns.tanks[unit] then raws[#raws + 1] = raw end
        end
    end
    return line, raws
end

-- Whether unit has aggro on mob: true or false, or nil when the game won't say. Second result: which
-- question the game answered, for the fight log.
local function holds(unit, mob)
    local ok, isTanking = pcall(UnitDetailedThreatSituation, unit, mob)
    if ok and readable(isTanking) then return isTanking == true, "detail" end
    local okStatus, status = pcall(UnitThreatSituation, unit, mob)
    if okStatus and readable(status) then return status ~= nil and status >= 2, "status" end
    local okTarget, same = pcall(UnitIsUnit, mob .. "target", unit)
    if okTarget and readable(same) then return same == true, "mobtarget" end
end

-- Who has a mob you don't, and their name when the game shows it.
local function whoHas(mob)
    local unsure = false
    for _, unit in ipairs(ns.tankList) do
        local has, how = holds(unit, mob)
        ns.Log.probe("holder:" .. (how or "hidden"))
        if has then return "tank", ns.nameOf(unit) end
        if has == nil then unsure = true end
    end
    if unsure then return "notme" end
    local name = UnitName(mob .. "target")
    return "other", (readable(name) and name) or nil
end

-- As a tank: alarm when anyone but a tank has the mob, calm blue when another tank has it.
-- Otherwise: alarm when you have it, or a non-tank does (only when the group has a known tank; without
-- one there's no telling the tank from anyone else).
local function judge(d)
    local holder = d.holder
    if ns.iAmTank then
        d.cotank = holder == "tank"
        d.loose = holder == "other" or holder == "notme"
    else
        d.loose = holder == "me" or (holder == "other" and #ns.tankList > 0)
    end
end

-- One row for a mob, or nil if it isn't fighting your group.
function ns.scan(mob)
    local canAttack, inCombat = UnitCanAttack("player", mob), UnitAffectingCombat(mob)
    if not readable(canAttack, inCombat) or not (canAttack and inCombat) then return end

    local icon, isTarget, name = GetRaidTargetIndex(mob), UnitIsUnit(mob, "target"), UnitName(mob)
    if readable(name) and not name then name = "?" end
    local d = {
        unit = mob,
        mob = name, -- may be hidden: displayable, not inspectable
        icon = readable(icon) and icon or nil,
        isTarget = (readable(isTarget) and isTarget) and true or false,
        loose = false,
    }
    d.line, d.raws = members(mob)

    local myTanking, myThreat = threatOf("player", mob)
    if myTanking == SECRET then
        d.kind = "hidden"
        local status = UnitThreatSituation("player", mob) -- 3 tanking, 2 tanking but outthreatened, 0-1 not
        d.statusHidden = not readable(status)
        if not d.statusHidden then
            d.status = status
            if status and status >= 2 then
                d.holder = "me"
            else
                d.holder, d.who = whoHas(mob)
            end
        end
        if not ns.iAmTank then
            -- Your own % of the tank's threat: how close you are to pulling.
            local _, _, _, myRaw = UnitDetailedThreatSituation("player", mob)
            d.raws = type(myRaw) == "number" and { myRaw } or nil
            d.line = fragment("you", myRaw) .. d.line
        end
        judge(d)
        d.pct = d.cotank and -3 or (d.status == 2 and 100 or (d.status == 3 and -1 or -2)) -- only used for sorting
        return d
    end

    d.kind = "exact"
    d.threat = { player = myThreat } -- real values, for the log
    local holderUnit, holderThreat, topUnit, topThreat = nil, nil, nil, -1
    for _, unit in ipairs(ns.others) do
        local tanking, value = threatOf(unit, mob)
        if value then
            d.threat[unit] = value
            if tanking then
                holderUnit, holderThreat = unit, value
            elseif value > topThreat and not (ns.iAmTank and ns.tanks[unit]) then
                topUnit, topThreat = unit, value
            end
        end
    end

    if myTanking then
        d.holder = "me"
        if topUnit then
            d.who = ns.nameOf(topUnit)
            if topThreat <= 0 then d.pct = 0
            elseif myThreat <= 0 then d.pct = 999
            else d.pct = topThreat / myThreat * 100 end
        else
            d.pct = 0
        end
    elseif holderUnit then
        d.holder = ns.tanks[holderUnit] and "tank" or "other"
        d.who = ns.nameOf(holderUnit)
        -- your % of their threat: how close you are to taking it (back)
        d.pct = (myThreat and holderThreat > 0) and myThreat / holderThreat * 100 or 0
    else
        return -- fighting someone outside the group
    end
    judge(d)
    return d
end

-- Units the game may answer in full: your target and focus, and whatever your group is targeting.
local targets = {}
function ns.targetUnits()
    wipe(targets)
    targets[1], targets[2] = "target", "focus"
    if UnitExists("pet") then targets[#targets + 1] = "pettarget" end
    local prefix, count = "party", GetNumSubgroupMembers()
    if IsInRaid() then prefix, count = "raid", GetNumGroupMembers() end
    for i = 1, count do targets[#targets + 1] = prefix .. i .. "target" end
    return targets
end

-- Every nameplate's unit token, asked from the plates themselves (the numbers aren't limited to 1-40).
function ns.plateUnits()
    local units = {}
    local ok = pcall(function()
        for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
            local frame = plate.UnitFrame
            local token = plate.namePlateUnitToken or (frame and (frame.unit or frame.displayedUnit))
            if readable(token) and type(token) == "string" then units[#units + 1] = token end
        end
    end)
    if not ok then
        for i = 1, 40 do units[#units + 1] = "nameplate" .. i end
    end
    return units
end

local function category(unit)
    if unit:find("^nameplate") then return "nameplate" end
    if unit:find("^party%d+target$") then return "partytarget" end
    if unit:find("^raid%d+target$") then return "raidtarget" end
    return unit
end

local function plateFor(unit)
    if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if ok then return plate end
end

-- All rows for this update. Target-like units go first and only count when readable; then every
-- nameplate not already covered. A mob seen twice is recognized by its ID or, when that's hidden,
-- by its nameplate.
function ns.collectRows()
    local rows, seenGUID, seenPlate = {}, {}, {}

    local function consider(unit, exactOnly)
        if not UnitExists(unit) then return end
        local guid = UnitGUID(unit)
        guid = (readable(guid) and guid) or nil
        local plate = plateFor(unit)
        if (guid and seenGUID[guid]) or (plate and seenPlate[plate]) then return end
        local d = ns.scan(unit)
        if not d then return end
        ns.Log.probe(category(unit) .. ":" .. d.kind .. (d.statusHidden and ":nostatus" or "") .. (guid and "" or ":noid"))
        if exactOnly and d.kind ~= "exact" then return end
        if guid then seenGUID[guid] = true end
        if plate then seenPlate[plate] = true end
        d.guid = guid
        d.plate = plate
        d.key = guid or (plate and tostring(plate)) or unit
        rows[#rows + 1] = d
    end

    for _, unit in ipairs(ns.targetUnits()) do consider(unit, true) end
    for _, unit in ipairs(ns.plateUnits()) do consider(unit, false) end
    return rows
end
