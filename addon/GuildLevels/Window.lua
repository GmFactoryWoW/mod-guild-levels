-- GuildLevels window: the guild's level and XP bar, then three tabs: every perk (the ones the
-- guild has in colour, the rest grayed with the level they come at), the guild news, and this
-- week's guild XP by member. All stock Blizzard art; with DragonUI its own guild window shows the
-- same instead. A side tab on the guild
-- tab of the social window (the guild's level on a tabard icon) opens it, as does /glevel.

local GL = GuildLevels
if GL.Toggle then
    return
end

local WIDTH, HEIGHT = 384, 506
local ROW_HEIGHT = 56
local CONTENT_WIDTH = WIDTH - 68
local GOLD, GRAY, WHITE = { 1, 0.82, 0 }, { 0.5, 0.5, 0.5 }, { 1, 1, 1 }

local window = CreateFrame("Frame", "GuildLevelsFrame", UIParent)
window:SetSize(WIDTH, HEIGHT)
window:SetPoint("CENTER")
window:SetFrameStrata("DIALOG") -- Keep the window above character panels when they open.
window:SetToplevel(true)
window:SetMovable(true)
window:EnableMouse(true)
window:RegisterForDrag("LeftButton")
window:SetScript("OnDragStart", window.StartMoving)
window:SetScript("OnDragStop", window.StopMovingOrSizing)
window:SetClampedToScreen(true)
window:SetClampRectInsets(0, 0, 12, -32)    -- keep the header plate and the tabs on screen
window:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
})
window:Hide()
tinsert(UISpecialFrames, "GuildLevelsFrame")

local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -6, -6)

-- Title on the stock header plate, cut in three so a long guild name widens it without stretching
-- the ends.
local headerMiddle = window:CreateTexture(nil, "ARTWORK")
headerMiddle:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
headerMiddle:SetTexCoord(0.31, 0.67, 0, 0.63)
headerMiddle:SetPoint("TOP", 0, 12)
headerMiddle:SetSize(100, 40)
local headerLeft = window:CreateTexture(nil, "ARTWORK")
headerLeft:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
headerLeft:SetTexCoord(0.21, 0.31, 0, 0.63)
headerLeft:SetPoint("RIGHT", headerMiddle, "LEFT")
headerLeft:SetSize(30, 40)
local headerRight = window:CreateTexture(nil, "ARTWORK")
headerRight:SetTexture("Interface\\DialogFrame\\UI-DialogBox-Header")
headerRight:SetTexCoord(0.67, 0.77, 0, 0.63)
headerRight:SetPoint("LEFT", headerMiddle, "RIGHT")
headerRight:SetSize(30, 40)

local title = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("TOP", headerMiddle, "TOP", 0, -14)

local subtitle = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
subtitle:SetPoint("TOP", 0, -32)

-- XP bar, as the skill bars on the character window
local bar = CreateFrame("StatusBar", nil, window)
bar:SetSize(271, 15)
bar:SetPoint("TOP", 0, -56)
bar:SetStatusBarTexture("Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar")
bar:SetStatusBarColor(0.25, 0.75, 0.25)
local barBg = bar:CreateTexture(nil, "BACKGROUND")
barBg:SetAllPoints()
barBg:SetTexture(1, 1, 1, 0.2)
local barBorder = CreateFrame("Frame", nil, bar)
barBorder:SetSize(281, 32)
barBorder:SetPoint("LEFT", -5, 0)
local barBorderTexture = barBorder:CreateTexture(nil, "ARTWORK")
barBorderTexture:SetAllPoints()
barBorderTexture:SetTexture("Interface\\PaperDollInfoFrame\\UI-Character-Skills-BarBorder")
local barText = barBorder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
barText:SetPoint("CENTER", 0, 1)

local detail = window:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
detail:SetPoint("TOP", bar, "BOTTOM", 0, -10)
detail:SetWidth(WIDTH - 50)

local cash = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
cash:SetPoint("TOP", detail, "BOTTOM", 0, -4)
cash:SetWidth(WIDTH - 50)

-- Tabs along the bottom, as on the character window
local TABS = { "perks", "news", "roster" }
local TAB_TEXT = { perks = "Avantages", news = "Actualités", roster = "Contributions" }
local current = "perks"

-- News comes again only when the last copy is a minute old, so this window and DragonUI's guild
-- window (which asks when it opens) don't both ask for it.
local function requestNews()
    if GL.newsAt and GetTime() - GL.newsAt < 60 then
        return
    end
    if DragonUIGuildFrame and DragonUIGuildFrame:IsShown() then
        return
    end
    GL.Send("NEWS")
end

local function requestTab(key)
    if key == "roster" then
        GL.Send("ROSTER")
    elseif key == "news" then
        requestNews()
    end
end

for i, key in ipairs(TABS) do
    local tab = CreateFrame("Button", "GuildLevelsFrameTab" .. i, window, "CharacterFrameTabButtonTemplate")
    tab:SetID(i)
    tab:SetText(TAB_TEXT[key])
    if i == 1 then
        tab:SetPoint("TOPLEFT", window, "BOTTOMLEFT", 11, 6)
    else
        tab:SetPoint("LEFT", _G["GuildLevelsFrameTab" .. (i - 1)], "RIGHT", -15, 0)
    end
    -- The template's own scripts are CharacterFrame's.
    tab:SetScript("OnShow", function(self)
        PanelTemplates_TabResize(self, 0)
    end)
    tab:SetScript("OnClick", function(self)
        PanelTemplates_SetTab(window, self:GetID())
        PlaySound("igCharacterInfoTab")
        current = key
        GuildLevelsDB.tab = key
        requestTab(key)
        GL.RefreshWindow()
    end)
end
PanelTemplates_SetNumTabs(window, #TABS)

-- The list, in a stock options box
local inset = CreateFrame("Frame", nil, window)
inset:SetPoint("TOPLEFT", 16, -146)
inset:SetPoint("BOTTOMRIGHT", -16, 16)
inset:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 16,
    insets = { left = 5, right = 5, top = 5, bottom = 5 },
})
inset:SetBackdropColor(0.1, 0.1, 0.1)
inset:SetBackdropBorderColor(0.4, 0.4, 0.4)

local scroll = CreateFrame("ScrollFrame", "GuildLevelsScroll", inset, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -8)
scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -28, 8)
local content = CreateFrame("Frame", nil, scroll)
content:SetSize(CONTENT_WIDTH, 10)
scroll:SetScrollChild(content)

local perkRows, rosterRows, newsRows = {}, {}, {}

local function hidePerkTooltip(row)
    if GameTooltip:IsOwned(row) then
        GameTooltip:Hide()
    end
end

local function perkRow(i)
    local row = perkRows[i]
    if row then
        return row
    end
    row = CreateFrame("Frame", nil, content)
    row:SetSize(CONTENT_WIDTH, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(32, 32)
    row.icon:SetPoint("TOPLEFT", 2, -4)
    row.lock = row:CreateTexture(nil, "OVERLAY")
    row.lock:SetTexture("Interface\\Buttons\\LockButton-Locked-Up")
    row.lock:SetTexCoord(6 / 32, 25 / 32, 7 / 32, 25 / 32)
    row.lock:SetSize(16, 16)
    row.lock:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT")
    row:SetScript("OnEnter", function(self)
        if self.lock:IsShown() then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Avantage désactivé jusqu'à obtention du rang amical de guilde", 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end)
    row:SetScript("OnLeave", hidePerkTooltip)
    row:SetScript("OnHide", hidePerkTooltip)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 0)
    row.level = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.level:SetPoint("TOPRIGHT", -4, -4)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
    row.text:SetWidth(CONTENT_WIDTH - 46)
    row.text:SetJustifyH("LEFT")
    row.text:SetJustifyV("TOP")
    perkRows[i] = row
    return row
end

local function rosterRow(i)
    local row = rosterRows[i]
    if row then
        return row
    end
    row = CreateFrame("Frame", nil, content)
    row:SetSize(CONTENT_WIDTH, 18)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 18)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", 4, 0)
    row.week = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.week:SetPoint("RIGHT", -110, 0)
    row.total = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.total:SetPoint("RIGHT", -4, 0)
    rosterRows[i] = row
    return row
end

local function color(fs, c)
    fs:SetTextColor(c[1], c[2], c[3])
end

local function drawPerks()
    local reputationLocked = GL.level > 0 and not GL.friendly
    for i, perk in ipairs(GL.perks) do
        local row = perkRow(i)
        local have = GL.friendly and GL.level >= perk.level
        row.icon:SetTexture("Interface\\Icons\\" .. (GL.ICONS[perk.level] or "INV_Misc_QuestionMark"))
        row.icon:SetDesaturated(not have)
        if reputationLocked then
            row.lock:Show()
        else
            row.lock:Hide()
        end
        row:EnableMouse(reputationLocked)
        row.name:SetText(perk.name)
        color(row.name, have and GOLD or GRAY)
        row.level:SetText("Niv. " .. perk.level)
        color(row.level, have and WHITE or GRAY)
        row.text:SetText(perk.description)
        color(row.text, have and WHITE or GRAY)
        row:Show()
    end
    for i = #GL.perks + 1, #perkRows do
        perkRows[i]:Hide()
    end
    content:SetHeight(math.max(10, #GL.perks * ROW_HEIGHT))
end

local function drawRoster()
    local header = rosterRow(1)
    header.name:SetText("Membre")
    header.week:SetText("Cette semaine")
    header.total:SetText("Total")
    for _, fs in ipairs({ header.name, header.week, header.total }) do
        color(fs, GOLD)
    end
    header:Show()

    local count = 1
    for _, entry in ipairs(GL.roster) do
        count = count + 1
        local row = rosterRow(count)
        row.name:SetText(entry.name)
        row.week:SetText(GL.Number(entry.week))
        row.total:SetText(GL.Number(entry.total))
        for _, fs in ipairs({ row.name, row.week, row.total }) do
            color(fs, entry.name == UnitName("player") and GOLD or WHITE)
        end
        row:Show()
    end
    for i = count + 1, #rosterRows do
        rosterRows[i]:Hide()
    end
    content:SetHeight(math.max(10, count * 18))
end

-- News
local NEWS_HEIGHT = 34

local function newsRow(i)
    local row = newsRows[i]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, content)
    row:SetSize(CONTENT_WIDTH, NEWS_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * NEWS_HEIGHT)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    row:GetHighlightTexture():SetBlendMode("ADD")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(26, 26)
    row.icon:SetPoint("LEFT", 2, 0)
    row.time = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.time:SetPoint("TOPRIGHT", -2, -3)
    row.time:SetJustifyH("RIGHT")
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 2)
    row.text:SetPoint("RIGHT", -76, 0)
    row.text:SetHeight(30)
    row.text:SetJustifyH("LEFT")
    row.text:SetJustifyV("MIDDLE")
    row:SetScript("OnEnter", function(self)
        if not self.link then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(self.link)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    row:SetScript("OnClick", function(self)
        if self.chatLink and IsModifiedClick("CHATLINK") then
            ChatEdit_InsertLink(self.chatLink)
        end
    end)
    newsRows[i] = row
    return row
end

local function ago(seconds)
    seconds = math.max(0, seconds)
    if seconds < 60 then
        return "À l’instant"
    elseif seconds < 3600 then
        return format("Il y a %d min", math.floor(seconds / 60))
    elseif seconds < 86400 then
        return format("Il y a %d h", math.floor(seconds / 3600))
    end
    return format("Il y a %d j", math.floor(seconds / 86400))
end

local function member(name)
    return "|cffffffff" .. (name or UNKNOWN) .. "|r"
end

-- Text, icon and the hyperlink for the tooltip of one news item; nil for a type this addon
-- doesn't know.
local function newsItem(item)
    if item.type == GL.NEWS_GUILD_LEVEL then
        local text = format("La guilde a atteint le |cff40ff40niveau %d|r.", item.value)
        if item.text ~= "" then
            text = text .. format(" Nouvel avantage : |cffffd200%s|r", item.text)
        end
        return text, "Interface\\Icons\\Achievement_Reputation_01"
    elseif item.type == GL.NEWS_ENCOUNTER then
        local boss = "|cffffd200" .. (item.text ~= "" and item.text or UNKNOWN) .. "|r"
        if item.text2 ~= "" then
            return format("La guilde a vaincu %s (%s).", boss, item.text2), "Interface\\Icons\\INV_Misc_Head_Dragon_01"
        end
        return format("La guilde a vaincu %s.", boss), "Interface\\Icons\\INV_Misc_Head_Dragon_01"
    elseif item.type == GL.NEWS_ITEM_LOOTED or item.type == GL.NEWS_ITEM_CRAFTED then
        local _, link, _, _, _, _, _, _, _, icon = GetItemInfo(item.value)
        if not link then
            local c = ITEM_QUALITY_COLORS[item.extra] or ITEM_QUALITY_COLORS[4]
            link = format("%s|Hitem:%d:0:0:0:0:0:0:0:0|h[%s]|h|r", c.hex, item.value,
                item.text ~= "" and item.text or ("Objet " .. item.value))
        end
        local verb = item.type == GL.NEWS_ITEM_CRAFTED and "%s a fabriqué %s." or "%s a obtenu %s."
        return format(verb, member(item.who), link), icon or GetItemIcon(item.value) or "Interface\\Icons\\INV_Misc_QuestionMark",
            "item:" .. item.value, link
    elseif item.type == GL.NEWS_ACHIEVEMENT then
        local _, name, _, _, _, _, _, _, _, icon = GetAchievementInfo(item.value)
        local link = GetAchievementLink(item.value)
        return format("%s a obtenu le haut fait %s.", member(item.who),
            link or ("|cffffff00[" .. (name or item.text) .. "]|r")),
            icon or "Interface\\Icons\\Achievement_General", link, link
    end
end

local function drawNews()
    local now = time() + (GL.newsClockOffset or 0)
    local count = 0
    for _, item in ipairs(GL.news) do
        local text, icon, link, chatLink = newsItem(item)
        if text then
            count = count + 1
            local row = newsRow(count)
            row.icon:SetTexture(icon)
            row.icon:Show()
            row.text:SetText(text)
            row.time:SetText(ago(now - (item.time or now)))
            row.link, row.chatLink = link, chatLink
            row:Show()
        end
    end
    if count == 0 then
        count = 1
        local row = newsRow(1)
        row.icon:Hide()
        row.time:SetText("")
        row.text:SetText(GL.newsAt and "Aucune actualité de guilde." or "En attente du serveur…")
        row.link, row.chatLink = nil, nil
        row:Show()
    end
    for i = count + 1, #newsRows do
        newsRows[i]:Hide()
    end
    content:SetHeight(math.max(10, count * NEWS_HEIGHT))
end

function GL.RefreshWindow()
    if not window:IsShown() then
        return
    end

    local guild = GetGuildInfo("player")
    if not GL.connected then
        title:SetText("Niveaux de guilde")
        subtitle:SetText("En attente du serveur (mod-guild-levels)…")
    elseif not guild or GL.level == 0 then
        title:SetText("Niveaux de guilde")
        subtitle:SetText("Vous ne faites pas partie d’une guilde.")
    else
        title:SetText(guild)
        local guildLevel = "Niveau de guilde " .. GL.level
        subtitle:SetText(GL.friendly and guildLevel or guildLevel .. " · Amical requis pour les avantages")
    end

    if GL.level >= GL.MAX_LEVEL then
        bar:SetMinMaxValues(0, 1)
        bar:SetValue(1)
        barText:SetText("Niveau maximum")
    else
        bar:SetMinMaxValues(0, math.max(1, GL.needed))
        bar:SetValue(GL.xp)
        barText:SetText(GL.Number(GL.xp) .. " / " .. GL.Number(GL.needed))
    end

    local parts = {}
    if GL.cap > 0 then
        parts[#parts + 1] = "Aujourd’hui : " .. GL.Number(GL.today) .. " / " .. GL.Number(GL.cap)
    end
    parts[#parts + 1] = "Votre XP cette semaine : " .. GL.Number(GL.myWeek)
    local summary = table.concat(parts, "   ")
    local nextPerk = GL.NextPerk()
    if nextPerk then
        summary = summary .. format("\nProchain avantage : %s (niv. %d)", nextPerk.name, nextPerk.level)
    end
    detail:SetText(summary)

    -- Guild Tithe (guild level 7) pays into the bank without a word; this is where it shows.
    if GL.level >= 7 then
        cash:SetText(format("%s cette semaine : %s (vous : %s)", GL.cashLabel,
            GL.Money(GL.cashWeek), GL.Money(GL.myCashWeek)))
    else
        cash:SetText("")
    end

    headerMiddle:SetWidth(math.max(100, title:GetStringWidth() + 20))

    for i, key in ipairs(TABS) do
        if key == current then
            PanelTemplates_SetTab(window, i)
        end
    end

    for _, row in ipairs(perkRows) do
        row:Hide()
    end
    for _, row in ipairs(rosterRows) do
        row:Hide()
    end
    for _, row in ipairs(newsRows) do
        row:Hide()
    end
    if current == "roster" then
        drawRoster()
    elseif current == "news" then
        drawNews()
    else
        drawPerks()
    end
end

function GL.Toggle()
    if window:IsShown() then
        window:Hide()
        return
    end
    window:Show()
    if not GL.perks[1] then
        GL.Send("HELLO")
    else
        GL.Send("STATE")
    end
    requestTab(current)
    GL.RefreshWindow()
end

window:SetScript("OnShow", function()
    PlaySound("igCharacterInfoOpen")
    GL.RefreshGuildButton()
end)
window:SetScript("OnHide", function()
    PlaySound("igCharacterInfoClose")
    GL.RefreshGuildButton()
end)

-- The guild tab's way in: a spellbook-style side tab on the social window's right edge, with the
-- guild's level on it (the top row of the guild tab has no room for a button).
local guildButton
function GL.RefreshGuildButton()
    if not guildButton then
        return
    end
    if GL.connected and GL.level > 0 then
        guildButton.level:SetText(GL.level)
        guildButton:SetChecked(window:IsShown())
        guildButton:Show()
    else
        guildButton:Hide()
    end
end

local function makeGuildButton()
    if guildButton or not GuildFrame then
        return
    end
    guildButton = CreateFrame("CheckButton", "GuildLevelsGuildButton", GuildFrame, "SpellBookSkillLineTabTemplate")
    guildButton:SetPoint("TOPLEFT", GuildFrame, "TOPRIGHT", -32, -65)
    guildButton:SetNormalTexture("Interface\\Icons\\INV_Shirt_GuildTabard_01")
    guildButton.level = guildButton:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    guildButton.level:SetPoint("BOTTOMRIGHT", -2, 2)
    guildButton:SetScript("OnClick", function(self)
        GL.Toggle()
        self:SetChecked(window:IsShown())
    end)
    guildButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Niveau de guilde " .. GL.level)
        if GL.level < GL.MAX_LEVEL then
            GameTooltip:AddLine(GL.Number(GL.xp) .. " / " .. GL.Number(GL.needed) .. " XP de guilde", 1, 1, 1)
        end
        local nextPerk = GL.NextPerk()
        if nextPerk then
            GameTooltip:AddLine(format("Prochain avantage : %s (niv. %d)", nextPerk.name, nextPerk.level), 1, 0.82, 0)
        end
        GameTooltip:AddLine("Afficher les avantages, les actualités et les contributions.", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    guildButton:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    GL.RefreshGuildButton()
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
    if GL.frameXML then
        GuildLevelsFrameXMLDB = GuildLevelsFrameXMLDB or {}
        local key = GetRealmName() .. ":" .. UnitName("player")
        GuildLevelsFrameXMLDB[key] = GuildLevelsFrameXMLDB[key] or {}
        GuildLevelsDB = GuildLevelsFrameXMLDB[key]
    else
        GuildLevelsDB = GuildLevelsDB or {}
    end
    current = TAB_TEXT[GuildLevelsDB.tab] and GuildLevelsDB.tab or "perks"
    makeGuildButton()
    if GuildFrame then
        GuildFrame:HookScript("OnShow", function()
            GL.Send("STATE")
        end)
    end
end)
