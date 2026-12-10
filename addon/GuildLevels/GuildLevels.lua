-- GuildLevels: the client half of mod-guild-levels. Asks the server for the guild's level, XP
-- and perks, and keeps them for Window.lua to draw.
--
-- Wire format, both directions: an addon whisper to yourself, "<COMMAND>:<field>:<field>...".
--   to the server    HELLO, STATE, ROSTER, NEWS
--   from the server  S:<level>:<xp>:<needed>:<today>:<daily cap>:<total>:<my week>:<my total>
--                      :<guild Tithe this week>:<guild Tithe total>:<my Tithe this week>:<friendly>
--                    UP:<level>:<perk name>   (the guild just levelled up)
--                    K:<level>:<name>:<description> ... KEND
--                    R:<name>,<week>,<total>;... ... REND
--                    N:<type>,<time>,<member>,<value>,<extra>,<text>,<text2>;... ... NEND:<server time>
--                      newest first. type 0 guild level (value level, text perk), 1 boss (value
--                      encounter, extra difficulty, text boss, text2 instance), 2 item looted and
--                      3 item crafted (value item, extra quality, text item name), 4 achievement
--                      (value id, extra points, text name).
--
-- Other addons (DragonUI's guild window) read the GuildLevels table and set GL.OnUpdate to hear
-- about new data. The module has no guild rewards, so rewards stays empty. cashLabel names the guild-bank perk.

if GuildLevels then
    return
end

local addonName = ...
local PREFIX = "GuildLevels"
local MAX_LEVEL = 25

local frameXML = addonName ~= "GuildLevels"
if frameXML and type(RegisterForSave) == "function" then
    RegisterForSave("GuildLevelsFrameXMLDB")
end

GuildLevels = {
    frameXML = frameXML,
    connected = false,  -- the server answered, so mod-guild-levels is there
    level = 0,          -- 0: not in a guild
    xp = 0, needed = 0, today = 0, cap = 0, total = 0,
    myWeek = 0, myTotal = 0,
    cashWeek = 0, cashTotal = 0, myCashWeek = 0,   -- Guild Tithe, copper
    friendly = false,
    perks = {},         -- in level order: { level, name, description }
    roster = {},        -- { name, week, total }, most this week first
    news = {},          -- { type, time, who, value, extra, text, text2 }, newest first
    rewards = {},       -- always empty: this fork has no guild rewards
    noRewards = true,   -- for other addons (DragonUI): there is no rewards list to show
    cashLabel = "Dîme de guilde",  -- for other addons: the guild-bank perk (upstream: Cash Flow)
    newsClockOffset = 0,    -- server time minus time(), for "3 hours ago"
    newsAt = nil,           -- GetTime() when the news last came in
    NEWS_GUILD_LEVEL = 0, NEWS_ENCOUNTER = 1, NEWS_ITEM_LOOTED = 2, NEWS_ITEM_CRAFTED = 3, NEWS_ACHIEVEMENT = 4,
    MAX_LEVEL = MAX_LEVEL,
}
local GL = GuildLevels
local pendingPerks, pendingRoster, pendingNews

-- Icons for the perk list, by the level the perk comes with.
GL.ICONS = {
    [2] = "Achievement_Reputation_01", [3] = "INV_Misc_Coin_01", [4] = "INV_BannerPVP_02",
    [5] = "Ability_Mount_RidingHorse", [6] = "INV_Shirt_GuildTabard_01", [7] = "INV_Misc_Coin_02",
    [8] = "INV_Potion_54", [9] = "INV_Hammer_20", [10] = "INV_Misc_Coin_01",
    [11] = "INV_Box_01", [12] = "Achievement_Reputation_01", [13] = "INV_Misc_Bag_10_Blue",
    [14] = "INV_BannerPVP_02", [15] = "Spell_Holy_GuardianSpirit", [16] = "INV_Misc_Coin_02",
    [17] = "INV_Hammer_20", [18] = "INV_Shirt_GuildTabard_01", [19] = "INV_Alchemy_EndlessFlask_06",
    [20] = "Trade_Alchemy", [21] = "INV_Potion_54", [22] = "INV_Misc_Bag_10_Blue",
    [23] = "INV_Alchemy_EndlessFlask_06", [24] = "Ability_Mount_RidingHorse", [25] = "Spell_Holy_Resurrection",
}

function GL.Send(message)
    SendAddonMessage(PREFIX, message, "WHISPER", UnitName("player"))
end

function GL.Refresh()
    if GL.RefreshWindow then
        GL.RefreshWindow()
    end
    if GL.RefreshGuildButton then
        GL.RefreshGuildButton()
    end
    if GL.OnUpdate then
        GL.OnUpdate()
    end
end

local function onMessage(message)
    local command, rest = message:match("^(%u+):?(.*)$")
    if command == "S" then
        local v = {}
        for n in rest:gmatch("[^:]+") do
            v[#v + 1] = tonumber(n) or 0
        end
        GL.connected = true
        GL.level = math.min(MAX_LEVEL, math.max(0, v[1] or 0))
        GL.xp = GL.level < MAX_LEVEL and (v[2] or 0) or 0
        GL.needed = GL.level < MAX_LEVEL and (v[3] or 0) or 0
        GL.today, GL.cap, GL.total, GL.myWeek, GL.myTotal = v[4] or 0, v[5] or 0, v[6] or 0, v[7] or 0, v[8] or 0
        GL.cashWeek, GL.cashTotal, GL.myCashWeek = v[9] or 0, v[10] or 0, v[11] or 0
        GL.friendly = v[12] == nil or v[12] == 1
        GL.Refresh()
    elseif command == "UP" then
        local level, perk = rest:match("^(%d+):(.*)$")
        level = tonumber(level)
        if level and level >= 1 and level <= MAX_LEVEL and GL.ShowLevelUp then
            GL.ShowLevelUp(level, perk)
        end
    elseif command == "K" then
        local level, name, description = rest:match("^(%d+):([^:]*):(.*)$")
        if level then
            pendingPerks = pendingPerks or {}
            pendingPerks[#pendingPerks + 1] = { level = tonumber(level), name = name, description = description }
        end
    elseif command == "KEND" then
        GL.perks = pendingPerks or {}
        pendingPerks = nil
        GL.Refresh()
    elseif command == "R" then
        pendingRoster = pendingRoster or {}
        for row in rest:gmatch("[^;]+") do
            local name, week, total = row:match("^([^,]+),(%d+),(%d+)$")
            if name then
                pendingRoster[#pendingRoster + 1] = { name = name, week = tonumber(week), total = tonumber(total) }
            end
        end
    elseif command == "REND" then
        GL.roster = pendingRoster or {}
        pendingRoster = nil
        GL.Refresh()
    elseif command == "N" then
        pendingNews = pendingNews or {}
        for row in rest:gmatch("[^;]+") do
            local t, when, who, value, extra, text, text2 = row:match("^(%d+),(%d+),([^,]*),(%d+),(%d+),([^,]*),(.*)$")
            t, value = tonumber(t), tonumber(value)
            if t and (t ~= GL.NEWS_GUILD_LEVEL or (value >= 1 and value <= MAX_LEVEL)) then
                pendingNews[#pendingNews + 1] = {
                    type = t, time = tonumber(when), who = who ~= "" and who or nil,
                    value = value, extra = tonumber(extra), text = text, text2 = text2,
                }
            end
        end
    elseif command == "NEND" then
        GL.news = pendingNews or {}
        GL.newsAt = GetTime()
        pendingNews = nil
        local now = tonumber(rest)
        if now then
            GL.newsClockOffset = now - time()
        end
        GL.Refresh()
    end
end

-- The next perk the guild will get, or nil at the cap.
function GL.NextPerk()
    for _, perk in ipairs(GL.perks) do
        if perk.level > GL.level then
            return perk
        end
    end
end

-- Copper as "12 po 34 pa 56 pc", in coin colours, leaving out the empty leading parts.
function GL.Money(copper)
    copper = math.floor(copper or 0)
    local gold, silver, rest = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if gold > 0 then
        parts[#parts + 1] = "|cffffd700" .. GL.Number(gold) .. " po|r"
    end
    if gold > 0 or silver > 0 then
        parts[#parts + 1] = "|cffc7c7cf" .. silver .. " pa|r"
    end
    parts[#parts + 1] = "|cffeda55f" .. rest .. " pc|r"
    return table.concat(parts, " ")
end

-- 1234567 -> "1 234 567"
function GL.Number(n)
    local text = tostring(math.floor(n or 0))
    local out = text:reverse():gsub("(%d%d%d)", "%1 "):reverse()
    return (out:gsub("^(-?) ", "%1"))
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_GUILD_UPDATE")
frame:RegisterEvent("CHAT_MSG_ADDON")
frame:SetScript("OnEvent", function(self, event, prefix, message, channel, sender)
    if event == "CHAT_MSG_ADDON" then
        if prefix == PREFIX and channel == "WHISPER" and sender == UnitName("player") then
            onMessage(message)
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        if not GL.helloSent then
            GL.helloSent = true
            GL.Send("HELLO")
        end
    elseif event == "PLAYER_GUILD_UPDATE" then
        GL.Send("STATE")
    end
end)

SLASH_GUILDLEVELS1 = "/guildlevels"
SLASH_GUILDLEVELS2 = "/glevel"
SlashCmdList.GUILDLEVELS = function()
    if GL.Toggle then
        GL.Toggle()
    end
end
