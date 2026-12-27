local addonName, ns = ...
local readable = ns.readable

-- Records every group fight into AggroWatchDB.fights (the last 10; written to disk on /reload or logout):
--   probes   which units the game showed ("exact") or hid ("hidden"), counted per update; and
--            "holder:<how>": how the game told whether another tank has a hidden mob (or "hidden")
--   samples  every 2 s: the real threat values on the readable mobs
-- Only readable values are ever stored.

local Log = {}
ns.Log = Log

local MAX_FIGHTS, MAX_SAMPLES = 10, 600
local fight, t0

local function str(v)
    return readable(v) and tostring(v) or "hidden"
end

function Log.active()
    return fight ~= nil
end

function Log.start()
    if fight then return end
    local db = AggroWatchDB
    db.fights = db.fights or {}
    local members = {}
    for _, unit in ipairs(ns.others) do
        local _, class = UnitClass(unit)
        members[#members + 1] = unit .. "=" .. ns.nameOf(unit) .. ":" .. str(class) .. ":" .. ns.roleText(unit)
    end
    local _, myClass = UnitClass("player")
    local instanceName, instanceType = GetInstanceInfo()
    fight = {
        start = date("%Y-%m-%d %H:%M:%S"),
        zone = str(GetRealZoneText and GetRealZoneText()),
        instance = str(instanceName) .. " (" .. str(instanceType) .. ")",
        me = ns.nameOf("player") .. ":" .. str(myClass) .. ":" .. ns.roleText("player")
            .. " form=" .. str(GetShapeshiftFormID and GetShapeshiftFormID()) .. (ns.righteousFury() and " fury" or "")
            .. (ns.iAmTank and " tank" or " not-tank"),
        group = table.concat(members, ", "),
        probes = {},
        samples = {},
    }
    t0 = GetTime()
    table.insert(db.fights, 1, fight)
    while #db.fights > MAX_FIGHTS do table.remove(db.fights) end
end

function Log.probe(name)
    if fight then fight.probes[name] = (fight.probes[name] or 0) + 1 end
end

-- "12 real target T id:3F2A91C0 player=711 party3=508"
function Log.sample(rows)
    if not fight or #fight.samples >= MAX_SAMPLES then return end
    local t = math.floor(GetTime() - t0)
    for _, d in ipairs(rows) do
        if d.kind == "exact" then
            local parts = { t, "real", d.unit, d.isTarget and "T" or "-", d.guid and ("id:" .. d.guid:sub(-8)) or "id:-" }
            for unit, v in pairs(d.threat) do parts[#parts + 1] = unit .. "=" .. math.floor(v) end
            fight.samples[#fight.samples + 1] = table.concat(parts, " ")
        end
    end
end

function Log.finish()
    if not fight then return end
    fight.seconds = math.floor(GetTime() - t0)
    fight = nil
end
