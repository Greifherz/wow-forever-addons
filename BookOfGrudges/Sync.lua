local addonName, ns = ...

-- Keeps every online guildmate's book identical, over the GUILD addon channel.
--
-- Messages (tab-separated, one per addon message):
--   H <digest>                       "this is what my book looks like"
--   D <digest>                       "I'm about to send my whole book"
--   E <name> <ts> <by> <del> <note>  one entry
--
-- On login we send H. Anyone whose book differs waits a random moment and sends theirs
-- (D, all entries, H). Others holding the same book see the D and stay quiet. Entries merge
-- newest-wins, so after a round or two everyone online ends up with the union.

local Sync = {}
ns.Sync = Sync

local PREFIX = "BookOfGrudges"
local SEP = "\t"
local SEND_INTERVAL = 0.3 -- seconds between queued messages, well under the chat throttle
local DUMP_COOLDOWN = 30  -- minimum seconds between sending the whole book

local SendAddonMessage = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
local RegisterPrefix = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or RegisterAddonMessagePrefix

-- Forever's SendAddonMessage returns a result code (Enum.SendAddonMessageResult), not true/false.
-- These codes mean "not now": the message stays first in line and is sent again after RETRY_DELAY.
local RETRY_DELAY = 5
local Result = (Enum and Enum.SendAddonMessageResult) or {}
local RETRY = {
    [Result.AddonMessageThrottle or 3] = true,
    [Result.ChannelThrottle or 8] = true,
    [Result.AddOnMessageLockdown or 11] = true, -- chat lockdown during a dungeon or raid encounter
}

local queue, pumping = {}, false

local function pump()
    local msg = queue[1]
    if not msg then pumping = false return end
    local delay = SEND_INTERVAL
    local result = IsInGuild() and SendAddonMessage(PREFIX, msg, "GUILD")
    if ns.Readable(result) and type(result) == "number" and RETRY[result] then
        delay = RETRY_DELAY
    else
        table.remove(queue, 1)
    end
    C_Timer.After(delay, pump)
end

local function send(msg)
    queue[#queue + 1] = msg
    if not pumping then
        pumping = true
        pump()
    end
end

local function hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
    return h
end

-- Order-independent fingerprint of the book, including tombstones.
function Sync.Digest()
    local count, sum = 0, 0
    for key, e in pairs(ns.book or {}) do
        count = count + 1
        sum = (sum + hash(key .. SEP .. e.ts .. (e.del and SEP .. "x" or ""))) % 4294967296
    end
    return count .. ":" .. sum
end

local function encode(e)
    return table.concat({ "E", e.name, e.ts, e.by, e.del and "1" or "0", e.note or "" }, SEP)
end

-- Everything from the network is untrusted: re-validate and re-clean every field.
local function decode(name, ts, by, del, note)
    local _, display = ns.NormalizeName(name)
    local _, author = ns.NormalizeName(by)
    ts = tonumber(ts)
    if not display or not author or not ts or ts <= 0 or ts > GetServerTime() + 3600 then return end
    return { name = display, note = ns.CleanNote(note), by = author, ts = math.floor(ts), del = (del == "1") or nil }
end

local lastSeenDigest, lastDump, pending = nil, -DUMP_COOLDOWN, nil

local function dump()
    lastDump = GetTime()
    local digest = Sync.Digest()
    send("D" .. SEP .. digest)
    for _, e in pairs(ns.book) do send(encode(e)) end
    send("H" .. SEP .. digest)
end

local function scheduleDump()
    if pending then return end
    local token = {}
    pending = token
    local wait = math.max(0, DUMP_COOLDOWN - (GetTime() - lastDump)) + 1 + math.random() * 5
    C_Timer.After(wait, function()
        if pending ~= token then return end -- cancelled
        pending = nil
        if not ns.book or Sync.Digest() == lastSeenDigest then return end
        dump()
    end)
end

function Sync.Hello()
    lastSeenDigest, pending = nil, nil
    send("H" .. SEP .. Sync.Digest())
end

function Sync.SendEntry(e)
    send(encode(e))
end

local function onMessage(prefix, msg, channel, sender)
    if not (ns.Readable(prefix) and ns.Readable(msg) and ns.Readable(channel) and ns.Readable(sender)) then return end
    if prefix ~= PREFIX or channel ~= "GUILD" or not ns.book or type(sender) ~= "string" then return end
    -- Forever senders arrive as "Firstname Lastname"; drop a server suffix in case one is ever added.
    if ns.NormalizeName((sender:gsub("%-.*$", ""))) == ns.NormalizeName(ns.MyName()) then return end

    local kind, a, b, c, d, e = strsplit(SEP, msg, 6)
    if kind == "E" then
        local entry = decode(a, b, c, d, e)
        if entry and ns.Merge(entry) then ns.Refresh() end
    elseif kind == "H" or kind == "D" then
        lastSeenDigest = a
        if a == Sync.Digest() then
            if kind == "D" then pending = nil end -- someone with the same book is already sending it
        elseif kind == "H" then
            scheduleDump()
        end
    end
end

RegisterPrefix(PREFIX)

local events = CreateFrame("Frame")
events:RegisterEvent("CHAT_MSG_ADDON")
events:SetScript("OnEvent", function(_, _, ...) onMessage(...) end)
