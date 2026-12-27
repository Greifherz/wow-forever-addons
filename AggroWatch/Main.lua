local addonName, ns = ...
local readable, say, Log = ns.readable, ns.say, ns.Log

local SAMPLE_EVERY = 2 -- seconds between log samples
local moveMode = false
local history = {}     -- [mob key] = { holder = who has it, { time, pct }, ... }
local errorCount, lastError = 0, nil
local lastSample = 0

-- Change in pct over roughly the last TREND_WINDOW seconds.
local function trend(key, pct, holder, now)
    local h = history[key]
    if not h or h.holder ~= holder then -- the percentage means something else after aggro changes hands
        h = { holder = holder }
        history[key] = h
    end
    h[#h + 1] = { now, pct }
    while #h > 1 and now - h[2][1] >= ns.TREND_WINDOW do table.remove(h, 1) end
    return pct - h[1][2]
end

local function update()
    if moveMode then return end
    if not IsInGroup() then -- nobody to compare against
        ns.render({})
        ns.renderPlates({})
        return
    end
    ns.collectGroup()
    local now = GetTime()
    local rows = ns.collectRows()

    local seen = {}
    for _, d in ipairs(rows) do
        seen[d.key] = true
        if d.kind == "exact" then d.trend = trend(d.key, d.pct, d.holder, now) end
    end
    for key in pairs(history) do
        if not seen[key] then history[key] = nil end
    end

    if Log.active() and now - lastSample >= SAMPLE_EVERY then
        lastSample = now
        Log.sample(rows)
    end
    ns.render(rows)
    ns.renderPlates(rows)
end

-- Some unit and threat calls can throw on Forever. Keep the meter running and report the first error.
local function safeUpdate()
    local ok, err = pcall(update)
    if not ok then
        errorCount, lastError = errorCount + 1, tostring(err)
        if errorCount == 1 then say("error (the meter keeps trying): " .. lastError) end
    end
end

local function setMoveMode(on)
    moveMode = on
    ns.frame:EnableMouse(on)
    if on then
        ns.renderPlates({})
        ns.renderSample()
        say("drag the window, then type /aggrowatch again to lock it.")
    else
        ns.frame:Hide()
        safeUpdate()
    end
end

-- /aggrowatch debug: one snapshot of what the meter sees. Printed and kept in AggroWatchDB.debug.
local function debugReport()
    local lines = {}
    local function out(...)
        local parts = {}
        for i = 1, select("#", ...) do
            local v = select(i, ...)
            parts[i] = readable(v) and tostring(v) or "<hidden>"
        end
        local line = table.concat(parts, " ")
        lines[#lines + 1] = line
        say(line)
    end

    local instanceName, instanceType = GetInstanceInfo()
    out("zone:", GetRealZoneText and GetRealZoneText(), "| instance:", instanceName, instanceType)
    out("in group:", IsInGroup(), "| raid:", IsInRaid(), "| members:", GetNumSubgroupMembers(),
        "| move mode:", moveMode, "| errors:", errorCount, lastError)
    ns.collectGroup()
    local tankNames = {}
    for _, unit in ipairs(ns.tankList) do tankNames[#tankNames + 1] = ns.nameOf(unit) end
    out("you:", ns.iAmTank and "tank" or "not tank", "| role:", ns.roleText("player"),
        "| form:", GetShapeshiftFormID and GetShapeshiftFormID(), "| righteous fury:", ns.righteousFury(),
        "| other tanks:", #tankNames > 0 and table.concat(tankNames, ", ") or "none")

    local units = {}
    for _, unit in ipairs(ns.targetUnits()) do units[#units + 1] = unit end
    units[#units + 1] = "mouseover"
    for _, unit in ipairs(ns.plateUnits()) do units[#units + 1] = unit end
    local shown = 0
    for _, unit in ipairs(units) do
        if UnitExists(unit) and shown < 14 then
            shown = shown + 1
            local ok, err = pcall(function()
                local guid = UnitGUID(unit)
                local d = ns.scan(unit)
                local status = UnitThreatSituation("player", unit)
                out(unit, ns.nameOf(unit), "| id:", readable(guid) and "readable" or "hidden",
                    "| status:", status, "| row:", d and d.kind or "none",
                    d and d.kind == "exact" and math.floor(d.pct) or "",
                    "| has it:", d and d.holder or "?", d and d.who or "",
                    d and (d.loose and "LOOSE" or (d.cotank and "co-tank" or "")) or "")
            end)
            if not ok then out(unit, "| error:", err) end
        end
    end
    if shown == 0 then out("no target, focus or nameplate units exist right now.") end

    AggroWatchDB.debug = AggroWatchDB.debug or {}
    table.insert(AggroWatchDB.debug, 1, { at = date("%Y-%m-%d %H:%M:%S"), lines = lines })
    while #AggroWatchDB.debug > 5 do table.remove(AggroWatchDB.debug) end
    say("report saved. /reload (or log out) to write it to disk.")
end

-- /aggrowatch log: what has been recorded so far.
local function logReport()
    local fights = AggroWatchDB.fights or {}
    say(#fights .. " group fights logged (the last 10 are kept). /reload or log out to write them to disk.")
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        AggroWatchDB = AggroWatchDB or {}
        AggroWatchDB.fights = AggroWatchDB.fights or {}
        AggroWatchDB.factors = nil -- left over from the combat-log estimate, which Forever doesn't allow
        local p = AggroWatchDB.point
        ns.frame:ClearAllPoints()
        if p then ns.frame:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else ns.frame:SetPoint("CENTER", 0, -180) end
        C_Timer.NewTicker(ns.TICK, safeUpdate)
    elseif event == "PLAYER_REGEN_DISABLED" then
        if moveMode then setMoveMode(false) end -- never leave the meter frozen on the sample in a fight
        if IsInGroup() then
            ns.collectGroup()
            Log.start()
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        Log.finish()
        wipe(history)
    end
end)

SLASH_AGGROWATCH1 = "/aggrowatch"
SlashCmdList.AGGROWATCH = function(msg)
    msg = (msg or ""):lower()
    if msg:match("^%s*debug") then
        debugReport()
    elseif msg:match("^%s*log") then
        logReport()
    else
        setMoveMode(not moveMode)
    end
end
