local addonName, ns = ...

ns.NOTE_MAX_BYTES = 120   -- keeps one entry inside a single 255-byte addon message
ns.book = nil             -- the current guild's entries, keyed by lowercase "first last"; nil outside a guild

function ns.Print(...)
    print("|cffc41e3aBook of Grudges:|r", ...)
end

function ns.Refresh() end -- replaced by UI.lua

-- Some values (unit names, chat text) can be secret to addons in restricted situations.
function ns.Readable(v)
    return not (issecretvalue and issecretvalue(v))
end

local function trim(s)
    return s:match("^%s*(.-)%s*$")
end

------------------------------------------------------------------------------------------------
-- Names. A Forever character has a first name and a surname; together they are unique in the
-- region, and there are no realms. Each part is 2-12 letters (accents allowed), with no digits,
-- spaces, hyphens, apostrophes or symbols, and no letter three times in a row.
------------------------------------------------------------------------------------------------

local UTF8_CHAR = "[%z\1-\127\194-\244][\128-\191]*"

-- Latin-1 accented letters (U+00C0-U+00FE) differ by 0x20 between cases, like ASCII.
local function lowerChar(ch)
    if #ch == 1 then return ch:lower() end
    local b1, b2 = ch:byte(1, 2)
    if b1 == 0xC3 and b2 >= 0x80 and b2 <= 0x9E and b2 ~= 0x97 then return string.char(b1, b2 + 0x20) end
    return ch
end

local function upperChar(ch)
    if #ch == 1 then return ch:upper() end
    local b1, b2 = ch:byte(1, 2)
    if b1 == 0xC3 and b2 >= 0xA0 and b2 <= 0xBE and b2 ~= 0xB7 then return string.char(b1, b2 - 0x20) end
    return ch
end

-- The characters of one name part, or nil if it contains anything that isn't a letter.
local function letters(part)
    local chars = {}
    for ch in part:gmatch(UTF8_CHAR) do
        if #ch == 1 then
            if not ch:find("^%a$") then return end
        elseif ch:byte(1) == 0xC2 or ch == "\195\151" or ch == "\195\183"  -- Latin-1 symbols, x and /
            or (ch:byte(1) == 0xE2 and ch:byte(2) <= 0x81) then            -- punctuation such as curly quotes
            return
        end
        chars[#chars + 1] = ch
    end
    if table.concat(chars) ~= part then return end -- malformed UTF-8
    return chars
end

local function normalizePart(part)
    local chars = letters(part)
    if not chars or #chars < 2 or #chars > 12 then return end
    local run = 1
    for i, ch in ipairs(chars) do
        chars[i] = i == 1 and upperChar(ch) or lowerChar(ch)
        if i > 1 and lowerChar(ch) == lowerChar(chars[i - 1]) then
            run = run + 1
            if run > 2 then return end
        else
            run = 1
        end
    end
    return table.concat(chars)
end

function ns.KeyOf(display)
    return (display:gsub(UTF8_CHAR, lowerChar))
end

-- Accepts "first last" in any case. Returns a lookup key and the display name "First Last",
-- or nil if it can't be a Forever character name.
function ns.NormalizeName(input)
    if type(input) ~= "string" then return end
    local first, last = input:match("^%s*(%S+)%s+(%S+)%s*$")
    first, last = first and normalizePart(first), last and normalizePart(last)
    if not first or not last then return end
    local display = first .. " " .. last
    return ns.KeyOf(display), display
end

ns.NAME_RULES = "Use their first and last name, e.g. \"Durgan Ironvein\" (2-12 letters each, no numbers or symbols)."

function ns.UnitKey(unit)
    if not unit or not ns.Readable(unit) then return end
    local name, surname = UnitName(unit)
    if not ns.Readable(name) or not ns.Readable(surname) then return end
    if not name or not surname or surname == "" then return end
    return ns.NormalizeName(name .. " " .. surname)
end

function ns.MyName()
    local name, surname = UnitName("player")
    return name .. " " .. (surname or "")
end

-- Strips control and escape characters and cuts to NOTE_MAX_BYTES without splitting a UTF-8 character.
function ns.CleanNote(note)
    note = trim(((note or ""):gsub("[%c|]", " ")))
    if #note > ns.NOTE_MAX_BYTES then
        local cut = ns.NOTE_MAX_BYTES
        while cut > 0 and note:byte(cut + 1) >= 0x80 and note:byte(cut + 1) < 0xC0 do
            cut = cut - 1
        end
        note = note:sub(1, cut)
    end
    return note
end

------------------------------------------------------------------------------------------------
-- Entries: { name = "First Last", note = "...", by = "First Last", ts = <server time>, del = true|nil }
-- Removed entries stay as tombstones (del = true) so an older copy elsewhere can't bring them back.
------------------------------------------------------------------------------------------------

function ns.Get(key)
    local e = ns.book and key and ns.book[key]
    if e and not e.del then return e end
end

local function isNewer(a, b)
    if a.ts ~= b.ts then return a.ts > b.ts end
    return a.by > b.by
end

-- Applies an entry received from a guildmate. Returns true if the book changed.
function ns.Merge(e)
    local key = ns.KeyOf(e.name)
    local cur = ns.book[key]
    if cur and not isNewer(e, cur) then return false end
    ns.book[key] = e
    return true
end

local function write(key, e)
    local cur = ns.book[key]
    if cur and e.ts <= cur.ts then e.ts = cur.ts + 1 end -- a local edit always wins over what we had
    ns.book[key] = e
    ns.Sync.SendEntry(e)
    ns.Refresh()
end

function ns.SetGrudge(input, note)
    if not ns.book then ns.Print("You need to be in a guild.") return end
    local key, display = ns.NormalizeName(input)
    if not key then ns.Print(ns.NAME_RULES) return end
    write(key, { name = display, note = ns.CleanNote(note), by = ns.MyName(), ts = GetServerTime() })
    return display
end

function ns.RemoveGrudge(input)
    if not ns.book then ns.Print("You need to be in a guild.") return end
    local e = ns.Get((ns.NormalizeName(input)))
    if not e then ns.Print(tostring(input), "is not in the book.") return end
    write(ns.KeyOf(e.name), { name = e.name, note = "", by = ns.MyName(), ts = GetServerTime(), del = true })
    ns.Print(e.name, "has been struck from the book.")
end

------------------------------------------------------------------------------------------------
-- Each guild has its own book. Guild info can be missing for a few seconds after login.
------------------------------------------------------------------------------------------------

local loggedIn = false

-- Forever has no realm names; the server segment of the player GUID tells rulesets apart.
local function serverID()
    local guid = UnitGUID("player")
    return ns.Readable(guid) and type(guid) == "string" and guid:match("^Player%-(%d+)%-") or "0"
end

local function updateGuild()
    if not loggedIn then return end
    local guildName = GetGuildInfo("player")
    if IsInGuild() and not guildName then return end -- not loaded yet; a later guild event retries
    local guildKey = guildName and (guildName .. "-" .. serverID()) or nil
    if guildKey == ns.guildKey then return end
    ns.guildKey = guildKey
    if guildKey then
        ns.db.guilds[guildKey] = ns.db.guilds[guildKey] or {}
        ns.book = ns.db.guilds[guildKey]
        ns.Sync.Hello()
    else
        ns.book = nil
    end
    ns.Refresh()
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
for _, event in ipairs({ "PLAYER_GUILD_UPDATE", "GUILD_ROSTER_UPDATE" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= addonName then return end
        BookOfGrudgesDB = BookOfGrudgesDB or {}
        BookOfGrudgesDB.version = 1
        BookOfGrudgesDB.guilds = BookOfGrudgesDB.guilds or {}
        ns.db = BookOfGrudgesDB
        self:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        loggedIn = true
        updateGuild()
        C_Timer.After(5, updateGuild)
    else
        updateGuild()
    end
end)

SLASH_BOOKOFGRUDGES1 = "/grudge"
SLASH_BOOKOFGRUDGES2 = "/grudges"
SlashCmdList.BOOKOFGRUDGES = function(msg)
    local cmd, rest = msg:match("^%s*(%S*)%s*(.-)%s*$")
    cmd = cmd:lower()
    if cmd == "add" then
        local first, last, note = rest:match("^(%S+)%s+(%S+)%s*(.*)$")
        if not first then
            ns.Print("Usage: /grudge add <first name> <last name> <what they did>")
        else
            local display = ns.SetGrudge(first .. " " .. last, note)
            if display then ns.Print(display, "has been written into the book.") end
        end
    elseif cmd == "remove" then
        if rest == "" then ns.Print("Usage: /grudge remove <first name> <last name>") else ns.RemoveGrudge(rest) end
    else
        ns.ToggleWindow()
    end
end
