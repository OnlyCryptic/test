--[[
    Cryptic Emotes  -  Standalone R15 emote menu   (UI v2)
    - Runs on its own (no hub, no Tab/UI, no translation system)
    - Press "," or tap the floating "Emotes" button to open / close
    - Sidebar: All / Favorites / Popular / Recent / Settings
    - Favorites, recents and settings are saved to local JSON files
    - Most favorited emotes (all users) are ranked through Firebase
    - Delta users: emotes from the Roblox catalog (game:HttpGet) load first
    Order in the grid: 1) your favorites  2) most favorited (Firebase)
                       3) Delta catalog   4) everything else
]]

local env = (getgenv and getgenv()) or _G
if type(env.CrypticEmotesUnload) == "function" then
    pcall(env.CrypticEmotesUnload) -- re-running the script replaces the old copy
end

----------------------------------------------------------------
-- Services
----------------------------------------------------------------
local HttpService        = game:GetService("HttpService")
local Players            = game:GetService("Players")
local CoreGui            = game:GetService("CoreGui")
local UIS                = game:GetService("UserInputService")
local TweenService       = game:GetService("TweenService")
local RunService         = game:GetService("RunService")
local MarketplaceService = game:GetService("MarketplaceService")
local LocalPlayer        = Players.LocalPlayer

----------------------------------------------------------------
-- Config
----------------------------------------------------------------
local GUI_NAME      = "CrypticEmotesGui"
local FAV_FILE      = "CrypticFavs.json"
local CACHE_FILE    = "CrypticEmotesCache.json"
local RECENT_FILE   = "CrypticRecent.json"
local SETTINGS_FILE = "CrypticSettings.json"
local TOGGLE_KEY    = Enum.KeyCode.Comma
local MAX_RECENT    = 40

local REMOTE_LIST   = "https://raw.githubusercontent.com/OnlyCryptic/Cryptic/main/emotes.json"
local ENDPOINTS     = { "https://catalog.roblox.com", "https://catalog.roproxy.com" }
local CATALOG_QUERY = "/v1/search/items/details?Category=12&Subcategory=39&SortType=3&limit=30&IncludeNotForSale=true&cursor="
local SORTS         = { "Relevance", "MostFavorited", "BestSelling", "RecentlyCreated", "PriceAsc", "PriceDesc" }
local AES_MAX_PAGES = 12
local MIN_OK        = 300

-- Window geometry (design size, the window can be resized by the user)
local WIN_W, WIN_H = 780, 510
local MIN_W, MIN_H = 620, 430
local SB_W         = 188   -- sidebar width

-- Card sizes (Settings > Card size)
local SIZES = {
    small  = { w = 96,  h = 116, img = 60 },
    medium = { w = 110, h = 134, img = 74 },
    large  = { w = 132, h = 158, img = 94 },
}

local C = {
    BG         = Color3.fromRGB(12, 12, 20),
    SIDEBAR    = Color3.fromRGB(16, 16, 27),
    PANEL      = Color3.fromRGB(22, 22, 36),
    CARD       = Color3.fromRGB(27, 27, 43),
    CARD_HOVER = Color3.fromRGB(38, 38, 61),
    CARD_FAV   = Color3.fromRGB(43, 36, 22),
    CARD_FAV_H = Color3.fromRGB(58, 48, 24),
    THUMB      = Color3.fromRGB(20, 20, 33),
    DARK       = Color3.fromRGB(9, 9, 15),
    ACCENT     = Color3.fromRGB(124, 92, 255),
    ACCENT2    = Color3.fromRGB(70, 150, 255),
    RED        = Color3.fromRGB(214, 62, 74),
    RED_HOVER  = Color3.fromRGB(236, 84, 96),
    GOLD       = Color3.fromRGB(255, 196, 48),
    GREEN      = Color3.fromRGB(62, 214, 140),
    TEXT       = Color3.fromRGB(242, 242, 250),
    SUB        = Color3.fromRGB(150, 150, 176),
    MUTED      = Color3.fromRGB(100, 100, 128),
    STROKE     = Color3.fromRGB(48, 48, 74),
}

local TABS = {
    all      = { title = "All Emotes" },
    fav      = { title = "Favorites" },
    pop      = { title = "Most Popular" },
    recent   = { title = "Recently Played" },
    settings = { title = "Settings" },
}

----------------------------------------------------------------
-- Settings (saved in CrypticSettings.json)
----------------------------------------------------------------
local Settings = {
    closeOnPlay = true,
    showBadges  = true,
    animations  = true,
    cardSize    = "medium",
}

local function LoadSettings()
    pcall(function()
        if not readfile then return end
        if isfile and not isfile(SETTINGS_FILE) then return end
        local data = HttpService:JSONDecode(readfile(SETTINGS_FILE))
        if type(data) ~= "table" then return end
        for k, default in pairs(Settings) do
            local v = data[k]
            if type(v) == type(default) then Settings[k] = v end
        end
        if not SIZES[Settings.cardSize] then Settings.cardSize = "medium" end
    end)
end

local function SaveSettings()
    pcall(function()
        if writefile then writefile(SETTINGS_FILE, HttpService:JSONEncode(Settings)) end
    end)
end
LoadSettings()

----------------------------------------------------------------
-- Small helpers
----------------------------------------------------------------
local function New(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    if parent then o.Parent = parent end
    return o
end

local function Corner(o, r)
    return New("UICorner", { CornerRadius = (r == "full") and UDim.new(1, 0) or UDim.new(0, r) }, o)
end

local function Stroke(o, color, thickness, transparency)
    return New("UIStroke", {
        Color = color, Thickness = thickness or 1, Transparency = transparency or 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, o)
end

local function Gradient(o, c1, c2, rot)
    return New("UIGradient", { Color = ColorSequence.new(c1, c2), Rotation = rot or 0 }, o)
end

local function Label(props, parent)
    local p = {
        BackgroundTransparency = 1, BorderSizePixel = 0, Text = "",
        Font = Enum.Font.Gotham, TextSize = 13, TextColor3 = C.TEXT,
        TextXAlignment = Enum.TextXAlignment.Left,
    }
    for k, v in pairs(props) do p[k] = v end
    return New("TextLabel", p, parent)
end

local function Tween(o, t, props, style, dir)
    if not Settings.animations then
        pcall(function() for k, v in pairs(props) do o[k] = v end end)
        return
    end
    pcall(function()
        TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad,
            dir or Enum.EasingDirection.Out), props):Play()
    end)
end

local function HoverTint(btn, base, hover)
    btn.MouseEnter:Connect(function() Tween(btn, 0.12, { BackgroundColor3 = hover }) end)
    btn.MouseLeave:Connect(function() Tween(btn, 0.12, { BackgroundColor3 = base }) end)
end

local function ParentGui(gui)
    local ok = pcall(function()
        if gethui then gui.Parent = gethui()
        elseif syn and syn.protect_gui then syn.protect_gui(gui); gui.Parent = CoreGui
        else gui.Parent = CoreGui end
    end)
    if not ok then gui.Parent = LocalPlayer:WaitForChild("PlayerGui") end
end

local function RemoveOldGui()
    pcall(function()
        for _, root in ipairs({ gethui and gethui() or nil, CoreGui, LocalPlayer:FindFirstChild("PlayerGui") }) do
            local old = root and root:FindFirstChild(GUI_NAME)
            if old then old:Destroy() end
        end
    end)
end

-- 15-digit IDs break with normal tostring, so use %.0f
local function ToId(n)
    return string.format("%.0f", n)
end

local function IconFor(id)
    return "rbxthumb://type=Asset&id=" .. ToId(id) .. "&w=150&h=150"
end

-- 12345 -> "12,345"
local function Fmt(n)
    local s = tostring(n)
    local r = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (r:gsub("^,", ""))
end

----------------------------------------------------------------
-- Favorites (saved by name + id, independent from the catalog)
----------------------------------------------------------------
local Favorites  = {}   -- [id] = { name = , order = }
local FavCounter = 0

local function SaveFavs()
    pcall(function()
        local arr = {}
        for id, f in pairs(Favorites) do
            arr[#arr + 1] = { id = id, name = f.name, order = f.order }
        end
        table.sort(arr, function(a, b) return a.order < b.order end)
        local out = {}
        for _, f in ipairs(arr) do
            out[#out + 1] = { id = ToId(f.id), name = f.name }
        end
        writefile(FAV_FILE, HttpService:JSONEncode(out))
    end)
end

local function LoadFavs()
    pcall(function()
        local ok, raw = pcall(readfile, FAV_FILE)
        if not ok or not raw or raw == "" then return end
        local data = HttpService:JSONDecode(raw)
        if type(data) ~= "table" then return end
        for _, v in ipairs(data) do
            local id, name
            if type(v) == "number" then
                id = v
            elseif type(v) == "table" then
                id, name = tonumber(v.id), v.name
            end
            if id and not Favorites[id] then
                FavCounter += 1
                Favorites[id] = { name = name, order = FavCounter }
            end
        end
    end)
end
LoadFavs()

local function IsFav(id) return Favorites[id] ~= nil end

local function AddFav(id, name)
    if Favorites[id] then return end
    FavCounter += 1
    Favorites[id] = { name = name, order = FavCounter }
    SaveFavs()
end

local function RemoveFav(id)
    if not Favorites[id] then return end
    Favorites[id] = nil
    SaveFavs()
end

----------------------------------------------------------------
-- Recently played (newest first, saved in CrypticRecent.json)
----------------------------------------------------------------
local Recent      = {}   -- array of { id = , name = }
local RecentIndex = {}   -- [id] = position in Recent

local function RebuildRecentIndex()
    table.clear(RecentIndex)
    for i, e in ipairs(Recent) do RecentIndex[e.id] = i end
end

local function SaveRecent()
    pcall(function()
        local out = {}
        for _, e in ipairs(Recent) do
            out[#out + 1] = { id = ToId(e.id), name = e.name }
        end
        writefile(RECENT_FILE, HttpService:JSONEncode(out))
    end)
end

local function LoadRecent()
    pcall(function()
        local ok, raw = pcall(readfile, RECENT_FILE)
        if not ok or not raw or raw == "" then return end
        local data = HttpService:JSONDecode(raw)
        if type(data) ~= "table" then return end
        for _, v in ipairs(data) do
            if type(v) == "table" then
                local id = tonumber(v.id)
                if id and #Recent < MAX_RECENT then
                    Recent[#Recent + 1] = { id = id, name = v.name }
                end
            end
        end
        RebuildRecentIndex()
    end)
end
LoadRecent()

local function PushRecent(id, name)
    for i, e in ipairs(Recent) do
        if e.id == id then table.remove(Recent, i) break end
    end
    table.insert(Recent, 1, { id = id, name = name })
    while #Recent > MAX_RECENT do table.remove(Recent) end
    RebuildRecentIndex()
    SaveRecent()
end

local function RemoveRecent(id)
    for i, e in ipairs(Recent) do
        if e.id == id then
            table.remove(Recent, i)
            RebuildRecentIndex()
            SaveRecent()
            return
        end
    end
end

-- "ok" / "gone" / "unknown"
local function CheckAsset(id)
    local ok, info = pcall(function()
        return MarketplaceService:GetProductInfo(id, Enum.InfoType.Asset)
    end)
    if ok and type(info) == "table" then
        return "ok", info.Name
    end
    local msg = tostring(info):lower()
    if msg:find("http 400", 1, true) or msg:find("http 404", 1, true)
    or msg:find("not found", 1, true) or msg:find("does not exist", 1, true)
    or msg:find("invalid", 1, true) then
        return "gone"
    end
    return "unknown" -- network / rate limit: never delete anything
end

----------------------------------------------------------------
-- State
----------------------------------------------------------------
local running    = true
local session    = 0
local Conns      = {}
local Cards      = {}      -- [id] = card table
local cardCount  = 0
local insertIdx  = 0
local currentTab = "all"
local loading    = true
local BaseScale  = 1
local Pop        = { rank = {} }   -- global popularity (Firebase), filled in below

local nowId, nowName, nowTrack

-- All interface references live in one table (keeps the script light)
local UI = { Nav = {} }
local Skeleton = { on = false, frames = {} }

local defaultStatus = "Loading emotes..."
local tempStatus, hoverText
local statusToken, toastToken, filterToken = 0, 0, 0

-- forward declarations
local ApplyFilter, SetTab, SetOpen, UpdateNowPlaying, SetNowPlaying
local Unload

----------------------------------------------------------------
-- Status bar + toast
----------------------------------------------------------------
local function RefreshStatus()
    if not UI.Status then return end
    UI.Status.Text = hoverText or tempStatus or defaultStatus
end

-- With secs: temporary message. Without: becomes the default message.
local function SetStatus(text, secs)
    statusToken += 1
    local tok = statusToken
    if secs then
        tempStatus = text
        task.delay(secs, function()
            if tok == statusToken then tempStatus = nil; RefreshStatus() end
        end)
    else
        tempStatus = nil
        defaultStatus = text
    end
    RefreshStatus()
end

local function SetHover(text)
    hoverText = text
    RefreshStatus()
end

-- kind: nil (info) / "ok" / "err" / "warn"
local function ShowToast(text, secs, kind)
    if not UI.Toast or not running then return end
    toastToken += 1
    local tok = toastToken
    local col = ({ ok = C.GREEN, err = C.RED, warn = C.GOLD })[kind or ""] or C.ACCENT

    UI.ToastText.Text = text
    UI.ToastDot.BackgroundColor3 = col
    UI.ToastStroke.Color = col
    UI.Toast.Visible = true
    UI.Toast.Position = UDim2.new(0.5, 0, 1, -62)
    UI.Toast.BackgroundTransparency = 1
    UI.ToastText.TextTransparency = 1
    UI.ToastDot.BackgroundTransparency = 1
    UI.ToastStroke.Transparency = 1

    Tween(UI.Toast, 0.2, { BackgroundTransparency = 0.04, Position = UDim2.new(0.5, 0, 1, -84) })
    Tween(UI.ToastText, 0.2, { TextTransparency = 0 })
    Tween(UI.ToastDot, 0.2, { BackgroundTransparency = 0 })
    Tween(UI.ToastStroke, 0.2, { Transparency = 0.45 })

    task.delay(secs or 3, function()
        if tok ~= toastToken or not running then return end
        Tween(UI.Toast, 0.22, { BackgroundTransparency = 1 })
        Tween(UI.ToastText, 0.22, { TextTransparency = 1 })
        Tween(UI.ToastDot, 0.22, { BackgroundTransparency = 1 })
        Tween(UI.ToastStroke, 0.22, { Transparency = 1 })
        task.delay(0.25, function()
            if tok == toastToken and running then UI.Toast.Visible = false end
        end)
    end)
end

----------------------------------------------------------------
-- Ordering + card painting
----------------------------------------------------------------
-- Grid order: 1) favorites 2) most favorited 3) Delta catalog 4) everything else
local function OrderFor(card)
    local tab = currentTab
    if tab == "recent" then return RecentIndex[card.id] or 9000000 end
    if tab == "pop" then return Pop.rank[card.id] or 9000000 end
    local fav  = Favorites[card.id]
    local rank = Pop.rank[card.id]
    return (fav and fav.order)
        or (rank and (1000000 + rank))
        or (card.tier == "delta" and (1500000 + card.idx))
        or (2000000 + card.idx)
end

-- card.hover / playing / favorite decide colors. instant = no tween
local function Paint(card, instant)
    local fav     = Favorites[card.id] ~= nil
    local playing = (nowId ~= nil and nowId == card.id)
    local hover   = card.hover

    local bg
    if fav then bg = hover and C.CARD_FAV_H or C.CARD_FAV
    else bg = hover and C.CARD_HOVER or C.CARD end

    local sc, st, sw
    if playing then sc, st, sw = C.GREEN, 0, 2
    elseif hover then sc, st, sw = (fav and C.GOLD or C.ACCENT), 0.1, 1.5
    elseif fav then sc, st, sw = C.GOLD, 0.4, 1
    else sc, st, sw = C.STROKE, 0.55, 1 end

    if instant then
        card.btn.BackgroundColor3 = bg
        card.stroke.Color, card.stroke.Transparency, card.stroke.Thickness = sc, st, sw
    else
        Tween(card.btn, 0.12, { BackgroundColor3 = bg })
        Tween(card.stroke, 0.12, { Color = sc, Transparency = st, Thickness = sw })
    end
    card.nameLbl.TextColor3 = (hover or playing) and C.TEXT or Color3.fromRGB(214, 214, 230)
end

local function StyleCard(card)
    local fav = Favorites[card.id]
    card.star.TextColor3 = fav and C.GOLD or C.SUB
    card.star.BackgroundTransparency = fav and 0.1 or 0.45

    local rank = Pop.rank[card.id]
    local show = rank ~= nil and Settings.showBadges
    card.rankLbl.Visible = show
    if show then
        local top = rank <= 3
        card.rankLbl.Text = "#" .. rank
        card.rankLbl.BackgroundColor3 = top and C.GOLD or C.DARK
        card.rankLbl.TextColor3 = top and C.DARK or C.GOLD
        card.rankLbl.BackgroundTransparency = top and 0.05 or 0.2
    end
    card.btn.LayoutOrder = OrderFor(card)
    Paint(card, true)
end

local function SetCardName(card, name)
    card.name = name
    card.lname = name:lower()
    card.nameLbl.Text = name
end

local function ApplyCardSize()
    local sz = SIZES[Settings.cardSize] or SIZES.medium
    if UI.Grid then UI.Grid.CellSize = UDim2.fromOffset(sz.w, sz.h) end
    for _, card in pairs(Cards) do
        card.img.Size = UDim2.fromOffset(sz.img, sz.img)
    end
end

----------------------------------------------------------------
-- Filtering, counters, empty states
----------------------------------------------------------------
local function CardPasses(card, q, tab)
    local id = card.id
    if tab == "fav" then
        if not Favorites[id] then return false end
    elseif tab == "pop" then
        if not Pop.rank[id] then return false end
    elseif tab == "recent" then
        if not RecentIndex[id] then return false end
    elseif tab == "settings" then
        return false
    end
    if q ~= "" and not card.lname:find(q, 1, true) then return false end
    return true
end

local function SetSkeleton(on)
    if on == Skeleton.on or not UI.Scroll then return end
    Skeleton.on = on
    if on then
        for i = 1, 18 do
            local f = New("Frame", {
                BackgroundColor3 = C.CARD, BorderSizePixel = 0, LayoutOrder = i,
            }, UI.Scroll)
            Corner(f, 12)
            Skeleton.frames[i] = f
        end
    else
        for _, f in ipairs(Skeleton.frames) do pcall(function() f:Destroy() end) end
        table.clear(Skeleton.frames)
    end
end

local function UpdateLoadIndicator()
    if UI.Spinner then UI.Spinner.Visible = loading end
    if UI.StatusDot then UI.StatusDot.Visible = not loading end
end

local EMPTY = {
    fav    = { "No favorites yet", "Tap the star on any emote to save it here.", "*" },
    pop    = { "Nothing ranked yet", "Popular emotes show up once the community ranking loads.", "#" },
    recent = { "No recent emotes", "Emotes you play will show up here.", "-" },
}

ApplyFilter = function()
    if not UI.Scroll or not running then return end
    local q   = UI.Search.Text:lower()
    local tab = currentTab
    local shown, favN, popN, recN = 0, 0, 0, 0

    for _, card in pairs(Cards) do
        local id = card.id
        if Favorites[id] then favN += 1 end
        if Pop.rank[id] then popN += 1 end
        if RecentIndex[id] then recN += 1 end

        local ok = CardPasses(card, q, tab)
        local btn = card.btn
        if btn.Visible ~= ok then btn.Visible = ok end
        if ok then
            shown += 1
            local o = OrderFor(card)
            if btn.LayoutOrder ~= o then btn.LayoutOrder = o end
        end
    end

    -- counters
    UI.Nav.all.count.Text    = Fmt(cardCount)
    UI.Nav.fav.count.Text    = Fmt(favN)
    UI.Nav.pop.count.Text    = Fmt(popN)
    UI.Nav.recent.count.Text = Fmt(recN)

    local isSettings = tab == "settings"
    UI.Title.Text = TABS[tab].title
    if q ~= "" then
        UI.Result.Text = string.format("%s %s for \"%s\"", Fmt(shown), shown == 1 and "result" or "results", UI.Search.Text)
    else
        UI.Result.Text = string.format("%s %s", Fmt(shown), shown == 1 and "emote" or "emotes")
    end
    UI.RandomBtn.Visible = (not isSettings) and shown > 0

    -- skeleton while the very first emotes are loading
    local wantSkeleton = loading and cardCount == 0 and tab == "all" and q == ""
    SetSkeleton(wantSkeleton)

    -- empty state
    if isSettings or shown > 0 or wantSkeleton then
        UI.Empty.Visible = false
    else
        local title, sub, glyph
        if q ~= "" then
            title, sub, glyph = "No matches", "Try a different keyword.", "?"
        elseif tab == "all" then
            if loading then title, sub, glyph = "Loading emotes", "Hang tight, this only takes a moment.", "..."
            else title, sub, glyph = "No emotes found", "Check your connection and re-run the script.", "!" end
        else
            local e = EMPTY[tab]
            title, sub, glyph = e[1], e[2], e[3]
        end
        UI.EmptyTitle.Text = title
        UI.EmptySub.Text = sub
        UI.EmptyGlyph.Text = glyph
        UI.EmptyBtn.Visible = (tab == "fav" and q == "")
        UI.Empty.Visible = true
    end
    UpdateLoadIndicator()
end

local function ScheduleFilter()
    filterToken += 1
    local tok = filterToken
    task.delay(0.1, function()
        if tok ~= filterToken or not running then return end
        ApplyFilter()
        if UI.Scroll then UI.Scroll.CanvasPosition = Vector2.new(0, 0) end
    end)
end

SetTab = function(name)
    currentTab = name
    local isSettings = name == "settings"
    for key, nav in pairs(UI.Nav) do
        local active = key == name
        Tween(nav.btn,   0.15, { BackgroundTransparency = active and 0.82 or 1 })
        Tween(nav.bar,   0.15, { BackgroundTransparency = active and 0 or 1 })
        Tween(nav.label, 0.15, { TextColor3 = active and C.TEXT or C.SUB })
        if nav.count then
            Tween(nav.count, 0.15, { TextColor3 = active and C.ACCENT2 or C.MUTED })
        end
    end
    UI.SearchWrap.Visible    = not isSettings
    UI.SettingsTitle.Visible = isSettings
    UI.HeaderRow.Visible     = not isSettings
    UI.Scroll.Visible        = not isSettings
    UI.SettingsPage.Visible  = isSettings
    ApplyFilter()
    UI.Scroll.CanvasPosition = Vector2.new(0, 0)
end

----------------------------------------------------------------
-- Window open / close
----------------------------------------------------------------
SetOpen = function(v)
    if not UI.Window then return end
    if v then
        UI.Window.Visible = true
        UI.Scale.Scale = BaseScale * 0.92
        Tween(UI.Scale, 0.22, { Scale = BaseScale }, Enum.EasingStyle.Back)
    else
        UI.Window.Visible = false
    end
    if UI.OpenStroke then
        Tween(UI.OpenStroke, 0.15, { Transparency = v and 0 or 0.35 })
    end
end

----------------------------------------------------------------
-- Now playing
----------------------------------------------------------------
UpdateNowPlaying = function()
    if not UI.NP or not running then return end
    local np = UI.NP
    if nowId then
        np.name.Text = nowName or "Emote"
        np.state.Text = "NOW PLAYING"
        np.state.TextColor3 = C.GREEN
        np.thumb.Image = IconFor(nowId)
        np.stop.BackgroundColor3 = C.RED
        np.stop.TextColor3 = C.TEXT
    else
        np.name.Text = "Nothing playing"
        np.state.Text = "IDLE"
        np.state.TextColor3 = C.MUTED
        np.thumb.Image = ""
        np.stop.BackgroundColor3 = C.CARD
        np.stop.TextColor3 = C.SUB
    end
    if UI.OpenDot then UI.OpenDot.Visible = nowId ~= nil end
end

SetNowPlaying = function(id, name, track)
    if not running then return end
    local prev = nowId
    nowId, nowName, nowTrack = id, name, track
    if prev and Cards[prev] then Paint(Cards[prev]) end
    if id and Cards[id] then Paint(Cards[id]) end
    UpdateNowPlaying()
    if track then
        track.Stopped:Connect(function()
            if nowTrack == track then SetNowPlaying(nil) end
        end)
    end
end

----------------------------------------------------------------
-- Emote playback
----------------------------------------------------------------
local function StopEmote()
    local char = LocalPlayer.Character
    local hum  = char and char:FindFirstChildOfClass("Humanoid")
    if nowTrack then pcall(function() nowTrack:Stop() end) end
    if hum then
        pcall(function()
            for _, t in ipairs(hum:GetPlayingAnimationTracks()) do t:Stop() end
        end)
    end
    SetNowPlaying(nil)
    ShowToast("Emote stopped", 1.5)
end

-- returns ok, track
local function PlayEmoteRaw(name, id)
    local char = LocalPlayer.Character
    local hum  = char and char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.RigType ~= Enum.HumanoidRigType.R15 then return false end
    local desc = hum:FindFirstChildOfClass("HumanoidDescription")
    if not desc then return false end

    local function try()
        local ok, played, track = pcall(function()
            return hum:PlayEmoteAndGetAnimTrackById(id)
        end)
        if ok and played == true then return true, track end
        return false
    end

    local ok1, tr1 = try()
    if ok1 then return true, tr1 end
    pcall(function() desc:AddEmote(name, id) end)
    return try()
end

local function RemoveCard(id)
    local card = Cards[id]
    if not card then return end
    Cards[id] = nil
    cardCount -= 1
    if nowId == id then nowId = nil; nowTrack = nil; UpdateNowPlaying() end
    pcall(function() card.btn:Destroy() end)
end

local function PlayEmote(name, id)
    local char = LocalPlayer.Character
    local hum  = char and char:FindFirstChildOfClass("Humanoid")
    if not hum then return ShowToast("Character not found", 3, "err") end
    if hum.RigType ~= Enum.HumanoidRigType.R15 then
        return ShowToast("Emotes need an R15 avatar", 4, "err")
    end

    local ok, track = PlayEmoteRaw(name, id)
    if ok then
        if Settings.closeOnPlay then SetOpen(false) end
        PushRecent(id, name)
        SetNowPlaying(track and id or nil, name, track)
        ShowToast("Playing  " .. name, 1.8, "ok")
        if currentTab == "recent" or currentTab == "all" then ApplyFilter() end
        return
    end

    -- Playback failed: check whether the emote was really deleted
    if Settings.closeOnPlay then SetOpen(false) end
    task.spawn(function()
        local state = CheckAsset(id)
        if state == "gone" then
            if Pop.DropGone then
                Pop.DropGone(id)
            elseif IsFav(id) then
                RemoveFav(id)
                RemoveCard(id)
            end
            RemoveRecent(id)
            ApplyFilter()
            ShowToast("This emote is no longer available", 4, "warn")
        else
            ShowToast("Couldn't play that emote, try again", 3, "err")
        end
    end)
end

----------------------------------------------------------------
-- Cards
----------------------------------------------------------------
local function ToggleFav(card)
    local nowFav = not IsFav(card.id)
    if nowFav then
        AddFav(card.id, card.name)
    else
        RemoveFav(card.id)
    end
    if Pop.Vote then Pop.Vote(card.id, nowFav) end
    StyleCard(card)
    if nowFav then
        card.star.TextSize = 21
        Tween(card.star, 0.25, { TextSize = 15 }, Enum.EasingStyle.Back)
    end
    ApplyFilter()
end

local function MakeCard(id, name, idx, placeholder, tier)
    local sz = SIZES[Settings.cardSize] or SIZES.medium
    local card = {
        id = id, name = name, lname = name:lower(), idx = idx,
        placeholder = placeholder, tier = tier, hover = false,
    }

    local btn = New("TextButton", {
        Name = ToId(id), Text = "", AutoButtonColor = false,
        BackgroundColor3 = C.CARD, BorderSizePixel = 0, Visible = false,
    })
    Corner(btn, 12)
    card.btn    = btn
    card.stroke = Stroke(btn, C.STROKE, 1, 0.55)

    card.img = New("ImageLabel", {
        BackgroundColor3 = C.THUMB, BackgroundTransparency = 0, BorderSizePixel = 0,
        Image = IconFor(id), ScaleType = Enum.ScaleType.Fit,
        AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 9),
        Size = UDim2.fromOffset(sz.img, sz.img),
    }, btn)
    Corner(card.img, 10)

    card.nameLbl = Label({
        Text = name, Font = Enum.Font.GothamMedium, TextSize = 12,
        TextColor3 = Color3.fromRGB(214, 214, 230),
        TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center,
        TextWrapped = true, TextTruncate = Enum.TextTruncate.AtEnd,
        AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -6),
        Size = UDim2.new(1, -14, 0, 32),
    }, btn)

    card.star = New("TextButton", {
        Text = "\u{2605}", Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = C.SUB,
        BackgroundColor3 = C.DARK, BackgroundTransparency = 0.45,
        BorderSizePixel = 0, AutoButtonColor = false,
        AnchorPoint = Vector2.new(1, 0), Size = UDim2.fromOffset(24, 24),
        Position = UDim2.new(1, -5, 0, 5),
    }, btn)
    Corner(card.star, "full")

    card.rankLbl = New("TextLabel", {
        Text = "", Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.GOLD,
        BackgroundColor3 = C.DARK, BackgroundTransparency = 0.2,
        BorderSizePixel = 0, Visible = false,
        Size = UDim2.fromOffset(32, 18), Position = UDim2.new(0, 5, 0, 7),
    }, btn)
    Corner(card.rankLbl, 9)

    StyleCard(card)

    btn.MouseEnter:Connect(function()
        card.hover = true
        Paint(card)
        SetHover(card.name .. "   |   ID " .. ToId(id))
    end)
    btn.MouseLeave:Connect(function()
        card.hover = false
        Paint(card)
        SetHover(nil)
    end)
    btn.MouseButton1Click:Connect(function() PlayEmote(card.name, id) end)
    card.star.MouseButton1Click:Connect(function() ToggleFav(card) end)

    btn.Visible = CardPasses(card, UI.Search and UI.Search.Text:lower() or "", currentTab)
    btn.Parent  = UI.Scroll

    Cards[id] = card
    cardCount += 1
    return card
end

-- Adds an emote coming from the catalog (ignores duplicates and deleted emotes)
-- tier: optional, "delta" puts the emote in the Delta group (after the Firebase ones)
local function AddEmote(id, name, tier)
    if not running then return false end
    id = tonumber(id)
    if not id or type(name) ~= "string" or name == "" then return false end
    if name:find("Content Deleted", 1, true) then return false end

    local existing = Cards[id]
    if existing then
        if tier and not existing.tier then
            existing.tier = tier
            StyleCard(existing)
        end
        if existing.placeholder then
            existing.placeholder = false
            SetCardName(existing, name)
            local f = Favorites[id]
            if f and not f.name then f.name = name; SaveFavs() end
        end
        return false
    end

    insertIdx += 1
    MakeCard(id, name, insertIdx, false, tier)
    if cardCount == 1 or cardCount % 100 == 0 then ApplyFilter() end
    if cardCount % 25 == 0 then task.wait() end -- keeps the game smooth while loading
    return running
end

----------------------------------------------------------------
-- Global popularity (Firebase Realtime Database, REST API)
-- Shows the most favorited emotes (across all users) right after
-- the user's own favorites.
----------------------------------------------------------------
Pop.URL           = "https://cryptic-emotes-default-rtdb.firebaseio.com"
Pop.API_KEY       = "AIzaSyDvtmH-qeG9soLSwayhG1b-pDK4WEXVuFY"
Pop.MIN_VOTES     = 6     -- any emote saved by 6+ people always shows
Pop.TOP_COUNT     = 100   -- the top 100 also show...
Pop.MIN_TOP_VOTES = 2     -- ...as long as at least 2 people saved them (use 1 to show all)
Pop.REFRESH_SECS  = 300   -- refresh the ranking every 5 minutes
Pop.UID_FILE      = "CrypticUid.json"
Pop.OWNER_UID     = ""    -- paste YOUR Firebase UID here to enable the admin cleanup (only you)

Pop.auth     = { uid = nil, idToken = nil, refreshToken = nil, exp = 0 }
Pop.mine     = {}   -- [emoteId] = true  (votes this user has on the server)
Pop.pending  = {}   -- [emoteId] = true/false (waiting to be sent)
Pop.checked  = {}   -- [emoteId] = "ok" / "bad"
Pop.names    = {}   -- [emoteId] = emote name (from Roblox)
Pop.ready    = false

local httpReq = (syn and syn.request) or request or http_request or (http and http.request)

local function fbRequest(method, url, body, contentType)
    if not httpReq then return false end
    local ok, res = pcall(httpReq, {
        Url = url, Method = method,
        Headers = { ["Content-Type"] = contentType or "application/json" },
        Body = body,
    })
    if not ok or type(res) ~= "table" then return false end
    local code = res.StatusCode or 0
    if code < 200 or code >= 300 then return false end
    local data
    if type(res.Body) == "string" and res.Body ~= "" then
        local okd, d = pcall(function() return HttpService:JSONDecode(res.Body) end)
        if okd then data = d end
    end
    return true, data
end

-- Anonymous sign-in: every device gets one fixed identity (this is what stops double voting)
local function fbSignUp()
    local ok, data = fbRequest("POST",
        "https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=" .. Pop.API_KEY,
        HttpService:JSONEncode({ returnSecureToken = true }))
    if not ok or type(data) ~= "table" or not data.idToken then return false end
    Pop.auth.uid          = data.localId
    Pop.auth.idToken      = data.idToken
    Pop.auth.refreshToken = data.refreshToken
    Pop.auth.exp          = os.time() + 3000
    return true
end

local function fbEnsureToken()
    local a = Pop.auth
    if a.idToken and os.time() < a.exp then return true end
    if not a.refreshToken then return false end
    local ok, data = fbRequest("POST",
        "https://securetoken.googleapis.com/v1/token?key=" .. Pop.API_KEY,
        "grant_type=refresh_token&refresh_token=" .. a.refreshToken,
        "application/x-www-form-urlencoded")
    if not ok or type(data) ~= "table" or not data.id_token then return false end
    if a.uid and data.user_id and data.user_id ~= a.uid then return false end
    a.idToken, a.refreshToken = data.id_token, data.refresh_token
    a.uid = a.uid or data.user_id
    a.exp = os.time() + 3000
    return true
end

local function fbLogin()
    -- reuse the saved identity so we don't create a new account on every run
    if readfile then
        local okf, raw = pcall(readfile, Pop.UID_FILE)
        if okf and type(raw) == "string" and raw ~= "" then
            local okd, d = pcall(function() return HttpService:JSONDecode(raw) end)
            if okd and type(d) == "table" and d.uid and d.refreshToken then
                Pop.auth.uid, Pop.auth.refreshToken = d.uid, d.refreshToken
                if fbEnsureToken() then return true end
            end
        end
    end
    Pop.auth = { uid = nil, idToken = nil, refreshToken = nil, exp = 0 }
    if not fbSignUp() then return false end
    if writefile then
        pcall(function()
            writefile(Pop.UID_FILE, HttpService:JSONEncode({
                uid = Pop.auth.uid, refreshToken = Pop.auth.refreshToken,
            }))
        end)
    end
    return true
end

local function fbSendVote(id, on)
    if not fbEnsureToken() then return false end
    local url = string.format("%s/votes/%s/%s.json?auth=%s",
        Pop.URL, ToId(id), Pop.auth.uid, Pop.auth.idToken)
    local ok = fbRequest(on and "PUT" or "DELETE", url, on and "true" or nil)
    return ok
end

-- Called by the star button (queued + sent in the background, so spamming the star is safe)
function Pop.Vote(id, on)
    Pop.pending[id] = on and true or false
end

-- Makes sure the emote really exists and is an emote (type 61) before showing it
local function checkEmote(id)
    if Pop.checked[id] then return Pop.checked[id] end
    local ok, info = pcall(function()
        return MarketplaceService:GetProductInfo(id, Enum.InfoType.Asset)
    end)
    if ok and type(info) == "table" then
        if info.AssetTypeId == 61 and not (type(info.Name) == "string"
            and info.Name:find("Content Deleted", 1, true)) then
            Pop.checked[id] = "ok"
            Pop.names[id] = info.Name
            return "ok", info.Name
        end
        Pop.checked[id] = "bad"
        return "bad"
    end
    local msg = tostring(info):lower()
    if msg:find("http 400", 1, true) or msg:find("http 404", 1, true)
    or msg:find("not found", 1, true) or msg:find("does not exist", 1, true)
    or msg:find("invalid", 1, true) then
        Pop.checked[id] = "bad"
        return "bad"
    end
    return "unknown"
end

local function applyRanks(picked)
    table.clear(Pop.rank)
    local n = 0
    for _, item in ipairs(picked) do
        if Pop.checked[item.id] ~= "bad" then
            n += 1
            Pop.rank[item.id] = n
        end
    end
    for _, card in pairs(Cards) do StyleCard(card) end
end

-- Roblox deleted this emote: remove it from favorites, the grid, the ranking and our own vote
function Pop.DropGone(id)
    Pop.checked[id] = "bad"
    Pop.rank[id] = nil
    if Favorites[id] then RemoveFav(id) end
    RemoveRecent(id)
    RemoveCard(id)
    Pop.pending[id] = false
end

local function processVotes(data, alive)
    local list, mine = {}, {}
    if type(data) == "table" then
        for emoteId, users in pairs(data) do
            local id = tonumber(emoteId)
            if id and type(users) == "table" then
                local n = 0
                for _ in pairs(users) do n += 1 end
                if users[Pop.auth.uid] then mine[id] = true end
                list[#list + 1] = { id = id, n = n }
            end
        end
    end
    Pop.mine  = mine
    Pop.ready = true   -- from now on pending votes can be sent safely
    Pop.allIds = {}
    for _, item in ipairs(list) do Pop.allIds[#Pop.allIds + 1] = item.id end

    table.sort(list, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.id < b.id
    end)

    local picked = {}
    for rank, item in ipairs(list) do
        if item.n >= Pop.MIN_VOTES or (rank <= Pop.TOP_COUNT and item.n >= Pop.MIN_TOP_VOTES) then
            picked[#picked + 1] = item
        end
    end

    applyRanks(picked)
    ApplyFilter()

    -- Check every popular emote against Roblox (a few per round, results are remembered):
    --   deleted / not an emote -> cleaned everywhere
    --   missing from this player's catalog -> added
    local checks = 0
    for _, item in ipairs(picked) do
        if not alive() then return end
        local id = item.id
        if Pop.checked[id] == nil and checks < 25 then
            checkEmote(id)
            checks += 1
            task.wait(0.5)
        end
        local state = Pop.checked[id]
        if state == "ok" and not Cards[id] and Pop.names[id] then
            insertIdx += 1
            MakeCard(id, Pop.names[id], insertIdx, false)
        elseif state == "bad" then
            Pop.DropGone(id)
        end
    end

    applyRanks(picked)
    ApplyFilter()
end

-- Admin cleanup (runs ONLY for the account whose UID is Pop.OWNER_UID):
-- deletes the votes of emotes Roblox removed, from Firebase for everyone.
local function strictCheck(id)
    local ok, info = pcall(function()
        return MarketplaceService:GetProductInfo(id, Enum.InfoType.Asset)
    end)
    if ok and type(info) == "table" then
        if info.AssetTypeId ~= 61 then return "gone" end
        if type(info.Name) == "string" and info.Name:find("Content Deleted", 1, true) then
            return "gone"
        end
        return "alive"
    end
    local msg = tostring(info):lower()
    if msg:find("http 404", 1, true) or msg:find("not found", 1, true)
    or msg:find("does not exist", 1, true) then
        return "gone"
    end
    return "unknown"   -- network / rate limit: never delete anything
end

function Pop.AdminCleanup(alive)
    if Pop.OWNER_UID == "" or Pop.auth.uid ~= Pop.OWNER_UID then return end
    local ids = Pop.allIds or {}
    local deleted = 0
    for _, id in ipairs(ids) do
        if not alive() then return end
        if strictCheck(id) == "gone" then
            task.wait(4)                       -- second confirmation before deleting for everyone
            if alive() and strictCheck(id) == "gone" and fbEnsureToken() then
                local url = string.format("%s/votes/%s.json?auth=%s",
                    Pop.URL, ToId(id), Pop.auth.idToken)
                if fbRequest("DELETE", url) then
                    deleted += 1
                    Pop.DropGone(id)
                end
            end
        end
        task.wait(0.6)
    end
    if alive() then
        ShowToast(string.format("Cleanup done: %d removed from Firebase", deleted), 4, "ok")
    end
end

function Pop.Start(token)
    if not httpReq then return end
    local function alive() return running and token == session end

    -- ranking loop
    task.spawn(function()
        if not fbLogin() then return end
        local first = true
        while alive() do
            local ok, data = fbRequest("GET", Pop.URL .. "/votes.json")
            if ok then
                processVotes(data, alive)
                if first then
                    first = false
                    task.spawn(Pop.AdminCleanup, alive)
                    -- upload favorites saved before this feature existed
                    for id in pairs(Favorites) do
                        if not Pop.mine[id] and Pop.pending[id] == nil then
                            Pop.pending[id] = true
                        end
                    end
                end
            end
            for _ = 1, Pop.REFRESH_SECS do
                if not alive() then return end
                task.wait(1)
            end
        end
    end)

    -- vote sender loop
    task.spawn(function()
        while alive() do
            task.wait(1.5)
            if Pop.ready and next(Pop.pending) ~= nil then
                local ids = {}
                for id in pairs(Pop.pending) do ids[#ids + 1] = id end
                for _, id in ipairs(ids) do
                    if not alive() then return end
                    local on = Pop.pending[id]
                    Pop.pending[id] = nil
                    if on ~= nil and (Pop.mine[id] == true) ~= on then
                        if fbSendVote(id, on) then
                            Pop.mine[id] = on or nil
                        elseif Pop.pending[id] == nil then
                            Pop.pending[id] = on -- retry later
                        end
                    end
                    task.wait(0.3)
                end
            end
        end
    end)
end


----------------------------------------------------------------
-- Dragging (mouse + touch), kept on screen
----------------------------------------------------------------
local function MakeDraggable(handle, target, onClick)
    local dragging, startPos, startFramePos, moved

    handle.InputBegan:Connect(function(inp)
        if dragging then return end
        if inp.UserInputType ~= Enum.UserInputType.MouseButton1
        and inp.UserInputType ~= Enum.UserInputType.Touch then return end

        dragging, startPos, startFramePos, moved = inp, inp.Position, target.Position, false
        local ended
        ended = inp.Changed:Connect(function()
            if inp.UserInputState == Enum.UserInputState.End then
                ended:Disconnect()
                if dragging == inp then
                    dragging = nil
                    if not moved and onClick then onClick() end
                end
            end
        end)
    end)

    table.insert(Conns, UIS.InputChanged:Connect(function(inp)
        if not dragging or not UI.Gui then return end
        if inp.UserInputType ~= Enum.UserInputType.MouseMovement and inp ~= dragging then return end

        local d = inp.Position - startPos
        if not moved and d.Magnitude < 6 then return end
        moved = true

        local vp, size, anchor = UI.Gui.AbsoluteSize, target.AbsoluteSize, target.AnchorPoint
        local sp = startFramePos
        local nx, ny = sp.X.Offset + d.X, sp.Y.Offset + d.Y

        local ax = sp.X.Scale * vp.X + nx
        local ay = sp.Y.Scale * vp.Y + ny
        local left = math.clamp(ax - anchor.X * size.X, 60 - size.X, vp.X - 60)
        local top  = math.clamp(ay - anchor.Y * size.Y, 0, vp.Y - 40)
        nx = (left + anchor.X * size.X) - sp.X.Scale * vp.X
        ny = (top  + anchor.Y * size.Y) - sp.Y.Scale * vp.Y

        target.Position = UDim2.new(sp.X.Scale, nx, sp.Y.Scale, ny)
    end))
end

-- Resize grip (bottom-right corner of the window)
local function MakeResizable(grip)
    local rs

    grip.InputBegan:Connect(function(inp)
        if rs then return end
        if inp.UserInputType ~= Enum.UserInputType.MouseButton1
        and inp.UserInputType ~= Enum.UserInputType.Touch then return end

        rs = {
            inp = inp, start = inp.Position,
            w = UI.Window.Size.X.Offset, h = UI.Window.Size.Y.Offset,
            pos = UI.Window.Position, scale = math.max(UI.Scale.Scale, 0.1),
        }
        local ended
        ended = inp.Changed:Connect(function()
            if inp.UserInputState == Enum.UserInputState.End then
                ended:Disconnect()
                if rs and rs.inp == inp then rs = nil end
            end
        end)
    end)

    table.insert(Conns, UIS.InputChanged:Connect(function(inp)
        if not rs or not UI.Gui then return end
        if inp.UserInputType ~= Enum.UserInputType.MouseMovement and inp ~= rs.inp then return end

        local vp = UI.Gui.AbsoluteSize
        local d  = inp.Position - rs.start
        local nw = math.clamp(rs.w + d.X / rs.scale, MIN_W, math.max(MIN_W, vp.X / rs.scale - 20))
        local nh = math.clamp(rs.h + d.Y / rs.scale, MIN_H, math.max(MIN_H, vp.Y / rs.scale - 20))

        UI.Window.Size = UDim2.fromOffset(nw, nh)
        -- keep the top-left corner fixed (the window is center-anchored)
        UI.Window.Position = UDim2.new(
            rs.pos.X.Scale, rs.pos.X.Offset + (nw - rs.w) * rs.scale / 2,
            rs.pos.Y.Scale, rs.pos.Y.Offset + (nh - rs.h) * rs.scale / 2)
    end))
end

----------------------------------------------------------------
-- Interface: sidebar
----------------------------------------------------------------
local function NavButton(parent, key, text, pos, withCount)
    local b = New("TextButton", {
        Name = key, Text = "", AutoButtonColor = false,
        BackgroundColor3 = C.ACCENT, BackgroundTransparency = 1, BorderSizePixel = 0,
        Position = pos, Size = UDim2.new(1, -20, 0, 38),
    }, parent)
    Corner(b, 10)

    local bar = New("Frame", {
        AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, -2, 0.5, 0),
        Size = UDim2.fromOffset(4, 18), BackgroundColor3 = C.ACCENT,
        BackgroundTransparency = 1, BorderSizePixel = 0,
    }, b)
    Corner(bar, "full")

    local lbl = Label({
        Text = text, Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = C.SUB,
        Position = UDim2.new(0, 16, 0, 0), Size = UDim2.new(1, -70, 1, 0),
    }, b)

    local cnt
    if withCount then
        cnt = Label({
            Text = "0", Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.MUTED,
            TextXAlignment = Enum.TextXAlignment.Right,
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0),
            Size = UDim2.fromOffset(46, 16),
        }, b)
    end

    b.MouseEnter:Connect(function()
        if currentTab ~= key then Tween(b, 0.12, { BackgroundTransparency = 0.93 }) end
    end)
    b.MouseLeave:Connect(function()
        if currentTab ~= key then Tween(b, 0.12, { BackgroundTransparency = 1 }) end
    end)
    b.MouseButton1Click:Connect(function() SetTab(key) end)

    UI.Nav[key] = { btn = b, bar = bar, label = lbl, count = cnt }
end

local function BuildSidebar()
    local Sidebar = New("Frame", {
        Name = "Sidebar", Size = UDim2.new(0, SB_W, 1, 0),
        BackgroundColor3 = C.SIDEBAR, BorderSizePixel = 0,
    }, UI.Window)
    Corner(Sidebar, 16)
    New("Frame", { -- squares off the right side of the rounded sidebar
        Position = UDim2.new(1, -20, 0, 0), Size = UDim2.new(0, 20, 1, 0),
        BackgroundColor3 = C.SIDEBAR, BorderSizePixel = 0,
    }, Sidebar)
    New("Frame", { -- divider
        Position = UDim2.new(1, -1, 0, 0), Size = UDim2.new(0, 1, 1, 0),
        BackgroundColor3 = C.STROKE, BackgroundTransparency = 0.45, BorderSizePixel = 0,
    }, Sidebar)
    MakeDraggable(Sidebar, UI.Window)

    -- Brand
    local Logo = New("Frame", {
        Position = UDim2.new(0, 16, 0, 16), Size = UDim2.fromOffset(38, 38),
        BackgroundColor3 = C.TEXT, BorderSizePixel = 0,
    }, Sidebar)
    Corner(Logo, 11)
    Gradient(Logo, C.ACCENT, C.ACCENT2, 45)
    Label({
        Text = "C", Font = Enum.Font.GothamBold, TextSize = 22,
        TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1),
    }, Logo)
    Label({
        Text = "Cryptic", Font = Enum.Font.GothamBold, TextSize = 18,
        Position = UDim2.new(0, 64, 0, 15), Size = UDim2.new(1, -72, 0, 22),
    }, Sidebar)
    Label({
        Text = "EMOTES", Font = Enum.Font.GothamMedium, TextSize = 11, TextColor3 = C.SUB,
        Position = UDim2.new(0, 64, 0, 36), Size = UDim2.new(1, -72, 0, 14),
    }, Sidebar)

    -- Navigation
    Label({
        Text = "BROWSE", Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = C.MUTED,
        Position = UDim2.new(0, 20, 0, 78), Size = UDim2.new(1, -40, 0, 14),
    }, Sidebar)
    NavButton(Sidebar, "all",    "All",       UDim2.new(0, 10, 0, 98),  true)
    NavButton(Sidebar, "fav",    "Favorites", UDim2.new(0, 10, 0, 140), true)
    NavButton(Sidebar, "pop",    "Popular",   UDim2.new(0, 10, 0, 182), true)
    NavButton(Sidebar, "recent", "Recent",    UDim2.new(0, 10, 0, 224), true)
    NavButton(Sidebar, "settings", "Settings", UDim2.new(0, 10, 1, -164), false)

    -- Now playing card
    local NPc = New("Frame", {
        Name = "NowPlaying", Position = UDim2.new(0, 10, 1, -116), Size = UDim2.new(1, -20, 0, 104),
        BackgroundColor3 = C.PANEL, BorderSizePixel = 0,
    }, Sidebar)
    Corner(NPc, 12)
    Stroke(NPc, C.STROKE, 1, 0.5)

    local thumb = New("ImageLabel", {
        Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(40, 40),
        BackgroundColor3 = C.THUMB, BorderSizePixel = 0, Image = "", ScaleType = Enum.ScaleType.Fit,
    }, NPc)
    Corner(thumb, 9)
    local state = Label({
        Text = "IDLE", Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = C.MUTED,
        Position = UDim2.new(0, 60, 0, 12), Size = UDim2.new(1, -68, 0, 12),
    }, NPc)
    local name = Label({
        Text = "Nothing playing", Font = Enum.Font.GothamBold, TextSize = 13,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.new(0, 60, 0, 26), Size = UDim2.new(1, -68, 0, 18),
    }, NPc)
    local stop = New("TextButton", {
        Text = "Stop", Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = C.SUB,
        BackgroundColor3 = C.CARD, BorderSizePixel = 0, AutoButtonColor = false,
        Position = UDim2.new(0, 10, 1, -42), Size = UDim2.new(1, -20, 0, 32),
    }, NPc)
    Corner(stop, 9)
    stop.MouseEnter:Connect(function()
        Tween(stop, 0.12, { BackgroundColor3 = nowId and C.RED_HOVER or C.CARD_HOVER })
    end)
    stop.MouseLeave:Connect(function()
        Tween(stop, 0.12, { BackgroundColor3 = nowId and C.RED or C.CARD })
    end)
    stop.MouseButton1Click:Connect(StopEmote)
    UI.NP = { thumb = thumb, state = state, name = name, stop = stop }
end

----------------------------------------------------------------
-- Interface: settings page
----------------------------------------------------------------
local function BuildSettings(Content)
    local Page = New("ScrollingFrame", {
        Name = "SettingsPage", Position = UDim2.new(0, 16, 0, 68), Size = UDim2.new(1, -32, 1, -106),
        BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false,
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 3, ScrollBarImageColor3 = C.ACCENT,
    }, Content)
    UI.SettingsPage = Page
    New("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, Page)
    New("UIPadding", { PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 10) }, Page)

    local function Section(order, text)
        Label({
            LayoutOrder = order, Text = text, Font = Enum.Font.GothamBold, TextSize = 10,
            TextColor3 = C.MUTED, Size = UDim2.new(1, 0, 0, 22),
            TextYAlignment = Enum.TextYAlignment.Bottom,
        }, Page)
    end

    local function Row(order, title, sub, textWidth)
        local row = New("Frame", {
            LayoutOrder = order, Size = UDim2.new(1, 0, 0, 62),
            BackgroundColor3 = C.PANEL, BorderSizePixel = 0,
        }, Page)
        Corner(row, 12)
        Stroke(row, C.STROKE, 1, 0.55)
        Label({
            Text = title, Font = Enum.Font.GothamBold, TextSize = 14,
            TextTruncate = Enum.TextTruncate.AtEnd,
            Position = UDim2.new(0, 16, 0, 11), Size = UDim2.new(1, -textWidth, 0, 18),
        }, row)
        Label({
            Text = sub, TextSize = 12, TextColor3 = C.SUB,
            TextTruncate = Enum.TextTruncate.AtEnd,
            Position = UDim2.new(0, 16, 0, 32), Size = UDim2.new(1, -textWidth, 0, 16),
        }, row)
        return row
    end

    local function Toggle(row, key, onChange)
        local t = New("TextButton", {
            Text = "", AutoButtonColor = false, BorderSizePixel = 0,
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -16, 0.5, 0),
            Size = UDim2.fromOffset(46, 26), BackgroundColor3 = C.CARD,
        }, row)
        Corner(t, "full")
        Stroke(t, C.STROKE, 1, 0.35)
        local knob = New("Frame", {
            AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 3, 0.5, 0),
            Size = UDim2.fromOffset(20, 20), BackgroundColor3 = C.TEXT, BorderSizePixel = 0,
        }, t)
        Corner(knob, "full")

        local function render(instant)
            local on  = Settings[key]
            local col = on and C.ACCENT or C.CARD
            local pos = UDim2.new(0, on and 23 or 3, 0.5, 0)
            if instant then
                t.BackgroundColor3, knob.Position = col, pos
            else
                Tween(t, 0.15, { BackgroundColor3 = col })
                Tween(knob, 0.15, { Position = pos }, Enum.EasingStyle.Back)
            end
        end
        render(true)
        t.MouseButton1Click:Connect(function()
            Settings[key] = not Settings[key]
            render(false)
            SaveSettings()
            if onChange then onChange(Settings[key]) end
        end)
    end

    local function Segmented(row, options, current, onPick)
        local wrap = New("Frame", {
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -16, 0.5, 0),
            Size = UDim2.fromOffset(190, 32), BackgroundColor3 = C.CARD, BorderSizePixel = 0,
        }, row)
        Corner(wrap, 9)
        Stroke(wrap, C.STROKE, 1, 0.35)
        New("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 2),
            VerticalAlignment = Enum.VerticalAlignment.Center,
            HorizontalAlignment = Enum.HorizontalAlignment.Center,
            SortOrder = Enum.SortOrder.LayoutOrder,
        }, wrap)

        local buttons = {}
        local function render(value)
            for v, b in pairs(buttons) do
                local on = v == value
                Tween(b, 0.15, {
                    BackgroundTransparency = on and 0 or 1,
                    TextColor3 = on and C.TEXT or C.SUB,
                })
            end
        end
        for i, opt in ipairs(options) do
            local b = New("TextButton", {
                LayoutOrder = i, Text = opt[2], Font = Enum.Font.GothamBold, TextSize = 12,
                TextColor3 = C.SUB, BackgroundColor3 = C.ACCENT, BackgroundTransparency = 1,
                BorderSizePixel = 0, AutoButtonColor = false, Size = UDim2.fromOffset(60, 26),
            }, wrap)
            Corner(b, 7)
            buttons[opt[1]] = b
            b.MouseButton1Click:Connect(function()
                render(opt[1])
                onPick(opt[1])
            end)
        end
        for v, b in pairs(buttons) do -- initial state without animation
            local on = v == current
            b.BackgroundTransparency = on and 0 or 1
            b.TextColor3 = on and C.TEXT or C.SUB
        end
    end

    local function Action(row, text, danger, onClick)
        local base = danger and C.RED or C.CARD
        local b = New("TextButton", {
            Text = text, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = C.TEXT,
            BackgroundColor3 = base, BorderSizePixel = 0, AutoButtonColor = false,
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -16, 0.5, 0),
            Size = UDim2.fromOffset(92, 32),
        }, row)
        Corner(b, 9)
        if not danger then Stroke(b, C.STROKE, 1, 0.35) end
        HoverTint(b, base, danger and C.RED_HOVER or C.CARD_HOVER)
        b.MouseButton1Click:Connect(onClick)
    end

    Section(1, "INTERFACE")
    Toggle(Row(2, "Close after playing", "Hide the window when an emote starts", 110), "closeOnPlay")
    Toggle(Row(3, "Popularity badges", "Show #rank on trending emotes", 110), "showBadges", function()
        for _, card in pairs(Cards) do StyleCard(card) end
    end)
    Toggle(Row(4, "Animations", "Smooth hover and window effects", 110), "animations")
    Segmented(Row(5, "Card size", "How big the emote cards are", 230), {
        { "small", "Small" }, { "medium", "Medium" }, { "large", "Large" },
    }, Settings.cardSize, function(v)
        Settings.cardSize = v
        SaveSettings()
        ApplyCardSize()
    end)

    Section(6, "DATA")
    Action(Row(7, "Recent history", "Forget the emotes you played", 130), "Clear", false, function()
        table.clear(Recent)
        RebuildRecentIndex()
        SaveRecent()
        ApplyFilter()
        ShowToast("Recent history cleared", 2, "ok")
    end)
    Action(Row(8, "Unload script", "Remove the menu until you run it again", 130), "Unload", true, function()
        Unload()
    end)

    Label({
        LayoutOrder = 9, Text = "Cryptic Emotes  |  UI v2  |  Press \",\" anywhere to toggle the menu",
        TextSize = 11, TextColor3 = C.MUTED, Size = UDim2.new(1, 0, 0, 26),
        TextXAlignment = Enum.TextXAlignment.Center,
    }, Page)
end

----------------------------------------------------------------
-- Interface: main content (top bar, grid, footer)
----------------------------------------------------------------
local function BuildContent()
    local Content = New("Frame", {
        Name = "Content", Position = UDim2.new(0, SB_W, 0, 0), Size = UDim2.new(1, -SB_W, 1, 0),
        BackgroundTransparency = 1,
    }, UI.Window)

    -- Top bar ------------------------------------------------------
    local TopBar = New("Frame", { Size = UDim2.new(1, 0, 0, 64), BackgroundTransparency = 1 }, Content)
    MakeDraggable(TopBar, UI.Window)

    UI.SearchWrap = New("Frame", {
        Position = UDim2.new(0, 16, 0, 13), Size = UDim2.new(1, -74, 0, 38),
        BackgroundColor3 = C.PANEL, BorderSizePixel = 0,
    }, TopBar)
    Corner(UI.SearchWrap, 11)
    local SearchStroke = Stroke(UI.SearchWrap, C.STROKE, 1, 0.3)

    -- magnifier icon (drawn with frames, no image assets needed)
    local ring = New("Frame", {
        Position = UDim2.fromOffset(14, 10), Size = UDim2.fromOffset(13, 13),
        BackgroundTransparency = 1, BorderSizePixel = 0,
    }, UI.SearchWrap)
    Corner(ring, "full")
    local ringStroke = Stroke(ring, C.SUB, 2, 0)
    local handle = New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(27, 23),
        Size = UDim2.fromOffset(2, 6), BackgroundColor3 = C.SUB, BorderSizePixel = 0, Rotation = -45,
    }, UI.SearchWrap)
    Corner(handle, "full")

    UI.Search = New("TextBox", {
        BackgroundTransparency = 1, Text = "", PlaceholderText = "Search emotes...",
        PlaceholderColor3 = C.MUTED, TextColor3 = C.TEXT, ClearTextOnFocus = false,
        Font = Enum.Font.Gotham, TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left,
        Position = UDim2.new(0, 42, 0, 0), Size = UDim2.new(1, -80, 1, 0),
    }, UI.SearchWrap)

    local ClearBtn = New("TextButton", {
        Text = "\u{00D7}", Font = Enum.Font.GothamBold, TextSize = 22, TextColor3 = C.SUB,
        BackgroundTransparency = 1, AutoButtonColor = false, Visible = false,
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -6, 0.5, 0),
        Size = UDim2.fromOffset(28, 28),
    }, UI.SearchWrap)
    ClearBtn.MouseEnter:Connect(function() Tween(ClearBtn, 0.1, { TextColor3 = C.TEXT }) end)
    ClearBtn.MouseLeave:Connect(function() Tween(ClearBtn, 0.1, { TextColor3 = C.SUB }) end)
    ClearBtn.MouseButton1Click:Connect(function() UI.Search.Text = "" end)

    UI.Search.Focused:Connect(function()
        Tween(SearchStroke, 0.15, { Color = C.ACCENT, Transparency = 0 })
        Tween(ringStroke, 0.15, { Color = C.ACCENT })
        Tween(handle, 0.15, { BackgroundColor3 = C.ACCENT })
    end)
    UI.Search.FocusLost:Connect(function()
        Tween(SearchStroke, 0.15, { Color = C.STROKE, Transparency = 0.3 })
        Tween(ringStroke, 0.15, { Color = C.SUB })
        Tween(handle, 0.15, { BackgroundColor3 = C.SUB })
    end)
    UI.Search:GetPropertyChangedSignal("Text"):Connect(function()
        ClearBtn.Visible = UI.Search.Text ~= ""
        ScheduleFilter()
    end)

    UI.SettingsTitle = Label({
        Text = "Settings", Font = Enum.Font.GothamBold, TextSize = 22, Visible = false,
        Position = UDim2.new(0, 16, 0, 0), Size = UDim2.new(1, -80, 1, 0),
    }, TopBar)

    local CloseBtn = New("TextButton", {
        Text = "\u{00D7}", Font = Enum.Font.GothamBold, TextSize = 24, TextColor3 = C.SUB,
        BackgroundColor3 = C.PANEL, BorderSizePixel = 0, AutoButtonColor = false,
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 15),
        Size = UDim2.fromOffset(34, 34),
    }, TopBar)
    Corner(CloseBtn, 10)
    CloseBtn.MouseEnter:Connect(function()
        Tween(CloseBtn, 0.12, { BackgroundColor3 = C.RED, TextColor3 = C.TEXT })
    end)
    CloseBtn.MouseLeave:Connect(function()
        Tween(CloseBtn, 0.12, { BackgroundColor3 = C.PANEL, TextColor3 = C.SUB })
    end)
    CloseBtn.MouseButton1Click:Connect(function() SetOpen(false) end)

    -- Section header (title, result count, random) ------------------
    UI.HeaderRow = New("Frame", {
        Position = UDim2.new(0, 0, 0, 64), Size = UDim2.new(1, 0, 0, 46), BackgroundTransparency = 1,
    }, Content)
    UI.Title = Label({
        Text = "All Emotes", Font = Enum.Font.GothamBold, TextSize = 18,
        Position = UDim2.new(0, 18, 0, 3), Size = UDim2.new(1, -150, 0, 24),
    }, UI.HeaderRow)
    UI.Result = Label({
        Text = "0 emotes", TextSize = 12, TextColor3 = C.SUB,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.new(0, 18, 0, 27), Size = UDim2.new(1, -150, 0, 16),
    }, UI.HeaderRow)

    UI.RandomBtn = New("TextButton", {
        Text = "", AutoButtonColor = false, BackgroundColor3 = C.TEXT, BorderSizePixel = 0,
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 5),
        Size = UDim2.fromOffset(110, 34),
    }, UI.HeaderRow)
    Corner(UI.RandomBtn, 10)
    Gradient(UI.RandomBtn, C.ACCENT, C.ACCENT2, 30)
    Label({
        Text = "Random", Font = Enum.Font.GothamBold, TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1),
    }, UI.RandomBtn)
    UI.RandomBtn.MouseEnter:Connect(function() Tween(UI.RandomBtn, 0.12, { BackgroundTransparency = 0.18 }) end)
    UI.RandomBtn.MouseLeave:Connect(function() Tween(UI.RandomBtn, 0.12, { BackgroundTransparency = 0 }) end)
    UI.RandomBtn.MouseButton1Click:Connect(function()
        local pool = {}
        for _, card in pairs(Cards) do
            if card.btn.Visible then pool[#pool + 1] = card end
        end
        if #pool == 0 then return end
        local pick = pool[math.random(1, #pool)]
        PlayEmote(pick.name, pick.id)
    end)

    -- Emote grid ---------------------------------------------------
    local sz = SIZES[Settings.cardSize] or SIZES.medium
    UI.Scroll = New("ScrollingFrame", {
        Name = "Grid", Position = UDim2.new(0, 16, 0, 114), Size = UDim2.new(1, -32, 1, -148),
        BackgroundTransparency = 1, BorderSizePixel = 0,
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 4, ScrollBarImageColor3 = C.ACCENT, ScrollBarImageTransparency = 0.15,
    }, Content)
    UI.Grid = New("UIGridLayout", {
        CellSize = UDim2.fromOffset(sz.w, sz.h), CellPadding = UDim2.fromOffset(9, 9),
        SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Center,
    }, UI.Scroll)
    New("UIPadding", { PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 8) }, UI.Scroll)

    -- Empty state ----------------------------------------------------
    UI.Empty = New("Frame", {
        Position = UDim2.new(0, 16, 0, 114), Size = UDim2.new(1, -32, 1, -148),
        BackgroundTransparency = 1, Visible = false,
    }, Content)
    New("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical, Padding = UDim.new(0, 8),
        HorizontalAlignment = Enum.HorizontalAlignment.Center,
        VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
    }, UI.Empty)
    local Icon = New("Frame", {
        LayoutOrder = 1, Size = UDim2.fromOffset(68, 68), BackgroundColor3 = C.PANEL, BorderSizePixel = 0,
    }, UI.Empty)
    Corner(Icon, "full")
    Stroke(Icon, C.STROKE, 1.5, 0.3)
    UI.EmptyGlyph = Label({
        Font = Enum.Font.GothamBold, TextSize = 26, TextColor3 = C.SUB,
        TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1),
    }, Icon)
    UI.EmptyTitle = Label({
        LayoutOrder = 2, Font = Enum.Font.GothamBold, TextSize = 18,
        TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.new(1, 0, 0, 24),
    }, UI.Empty)
    UI.EmptySub = Label({
        LayoutOrder = 3, TextSize = 13, TextColor3 = C.SUB, TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.new(0, 330, 0, 36),
        TextYAlignment = Enum.TextYAlignment.Top,
    }, UI.Empty)
    UI.EmptyBtn = New("TextButton", {
        LayoutOrder = 4, Text = "Browse emotes", Font = Enum.Font.GothamBold, TextSize = 13,
        TextColor3 = C.TEXT, BackgroundColor3 = C.ACCENT, BorderSizePixel = 0,
        AutoButtonColor = false, Size = UDim2.fromOffset(150, 36), Visible = false,
    }, UI.Empty)
    Corner(UI.EmptyBtn, 10)
    HoverTint(UI.EmptyBtn, C.ACCENT, Color3.fromRGB(146, 118, 255))
    UI.EmptyBtn.MouseButton1Click:Connect(function() SetTab("all") end)

    -- Footer ---------------------------------------------------------
    local Footer = New("Frame", {
        Position = UDim2.new(0, 0, 1, -32), Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1,
    }, Content)
    New("Frame", {
        Position = UDim2.new(0, 16, 0, 0), Size = UDim2.new(1, -32, 0, 1),
        BackgroundColor3 = C.STROKE, BackgroundTransparency = 0.55, BorderSizePixel = 0,
    }, Footer)

    UI.StatusDot = New("Frame", {
        AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 18, 0.5, 1),
        Size = UDim2.fromOffset(8, 8), BackgroundColor3 = C.GREEN, BorderSizePixel = 0, Visible = false,
    }, Footer)
    Corner(UI.StatusDot, "full")

    UI.Spinner = New("Frame", {
        AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 16, 0.5, 1),
        Size = UDim2.fromOffset(12, 12), BackgroundTransparency = 1, BorderSizePixel = 0,
    }, Footer)
    Corner(UI.Spinner, "full")
    local SpinStroke = Stroke(UI.Spinner, C.ACCENT, 2, 0)
    UI.SpinGrad = New("UIGradient", {
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0),
            NumberSequenceKeypoint.new(0.55, 0.2),
            NumberSequenceKeypoint.new(0.56, 1),
            NumberSequenceKeypoint.new(1, 1),
        }),
    }, SpinStroke)

    UI.Status = Label({
        Text = defaultStatus, TextSize = 12, TextColor3 = C.SUB,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.new(0, 38, 0, 1), Size = UDim2.new(0.55, -38, 1, 0),
    }, Footer)

    local Hint = New("Frame", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -34, 0.5, 1),
        Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1,
    }, Footer)
    New("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6),
        VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
    }, Hint)
    Label({
        LayoutOrder = 1, Text = "Press", TextSize = 12, TextColor3 = C.MUTED,
        AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0),
    }, Hint)
    local Key = New("Frame", {
        LayoutOrder = 2, Size = UDim2.fromOffset(20, 20), BackgroundColor3 = C.PANEL, BorderSizePixel = 0,
    }, Hint)
    Corner(Key, 6)
    Stroke(Key, C.STROKE, 1, 0.1)
    Label({
        Text = ",", Font = Enum.Font.GothamBold, TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1),
    }, Key)
    Label({
        LayoutOrder = 3, Text = "to open / close", TextSize = 12, TextColor3 = C.MUTED,
        AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0),
    }, Hint)

    BuildSettings(Content)
end

----------------------------------------------------------------
-- Interface: floating open button + toast
----------------------------------------------------------------
local function BuildFloating()
    UI.OpenBtn = New("TextButton", {
        Name = "OpenButton", Text = "", AutoButtonColor = false,
        BackgroundColor3 = C.PANEL, BorderSizePixel = 0,
        Position = UDim2.new(0, 14, 0.3, 0), Size = UDim2.fromOffset(110, 40),
    }, UI.Gui)
    Corner(UI.OpenBtn, "full")
    UI.OpenStroke = Stroke(UI.OpenBtn, C.ACCENT, 1.5, 0)
    local mini = New("Frame", {
        Position = UDim2.fromOffset(8, 8), Size = UDim2.fromOffset(24, 24),
        BackgroundColor3 = C.TEXT, BorderSizePixel = 0,
    }, UI.OpenBtn)
    Corner(mini, "full")
    Gradient(mini, C.ACCENT, C.ACCENT2, 45)
    Label({
        Text = "C", Font = Enum.Font.GothamBold, TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1),
    }, mini)
    Label({
        Text = "Emotes", Font = Enum.Font.GothamBold, TextSize = 14,
        Position = UDim2.new(0, 42, 0, 0), Size = UDim2.new(1, -50, 1, 0),
    }, UI.OpenBtn)
    UI.OpenDot = New("Frame", {
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -2, 0, 2),
        Size = UDim2.fromOffset(11, 11), BackgroundColor3 = C.GREEN, BorderSizePixel = 0, Visible = false,
    }, UI.OpenBtn)
    Corner(UI.OpenDot, "full")
    Stroke(UI.OpenDot, C.PANEL, 2, 0)
    HoverTint(UI.OpenBtn, C.PANEL, C.CARD_HOVER)
    MakeDraggable(UI.OpenBtn, UI.OpenBtn, function() SetOpen(not UI.Window.Visible) end)

    -- Toast (small message shown even when the window is closed)
    UI.Toast = New("Frame", {
        AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -84),
        Size = UDim2.fromOffset(0, 40), AutomaticSize = Enum.AutomaticSize.X,
        BackgroundColor3 = C.PANEL, BackgroundTransparency = 1, BorderSizePixel = 0,
        Visible = false, ZIndex = 100,
    }, UI.Gui)
    Corner(UI.Toast, 12)
    UI.ToastStroke = Stroke(UI.Toast, C.ACCENT, 1, 1)
    New("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 18) }, UI.Toast)
    New("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 10),
        VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
    }, UI.Toast)
    UI.ToastDot = New("Frame", {
        LayoutOrder = 1, Size = UDim2.fromOffset(8, 8), BackgroundColor3 = C.ACCENT,
        BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 101,
    }, UI.Toast)
    Corner(UI.ToastDot, "full")
    UI.ToastText = Label({
        LayoutOrder = 2, Font = Enum.Font.GothamMedium, TextSize = 14, TextTransparency = 1,
        AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0), ZIndex = 101,
    }, UI.Toast)
end

----------------------------------------------------------------
-- Build the interface
----------------------------------------------------------------
local function BuildGui()
    RemoveOldGui()

    UI.Gui = New("ScreenGui", {
        Name = GUI_NAME, DisplayOrder = 50, ResetOnSpawn = false,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling, IgnoreGuiInset = true,
    })
    ParentGui(UI.Gui)

    UI.Window = New("Frame", {
        Name = "Window", Active = true, AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(WIN_W, WIN_H),
        BackgroundColor3 = C.BG, BorderSizePixel = 0, Visible = false,
    }, UI.Gui)
    Corner(UI.Window, 16)
    local WinStroke = Stroke(UI.Window, Color3.new(1, 1, 1), 1.25, 0.35)
    Gradient(WinStroke, C.ACCENT, C.ACCENT2, 45)
    UI.Scale = New("UIScale", {}, UI.Window)

    local function UpdateScale()
        if not UI.Gui then return end
        local vp = UI.Gui.AbsoluteSize
        BaseScale = math.clamp(math.min(vp.X / (WIN_W + 40), vp.Y / (WIN_H + 40)), 0.5, 1.1)
        if UI.Window.Visible then UI.Scale.Scale = BaseScale end
    end
    UpdateScale()
    UI.Scale.Scale = BaseScale
    table.insert(Conns, UI.Gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(UpdateScale))

    -- soft accent glow behind the top of the content area
    local Glow = New("Frame", {
        Position = UDim2.new(0, SB_W - 20, 0, 0), Size = UDim2.new(1, -(SB_W - 20), 0, 150),
        BackgroundColor3 = C.ACCENT, BorderSizePixel = 0,
    }, UI.Window)
    Corner(Glow, 16)
    New("UIGradient", { Rotation = 90, Transparency = NumberSequence.new(0.86, 1) }, Glow)

    BuildContent()   -- content first so the sidebar sits above the glow
    BuildSidebar()

    -- resize grip
    local Grip = New("TextButton", {
        Name = "ResizeGrip", Text = "", AutoButtonColor = false, BackgroundTransparency = 1,
        AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -2, 1, -2),
        Size = UDim2.fromOffset(22, 22), ZIndex = 5,
    }, UI.Window)
    for _, ln in ipairs({ { 17, 17, 4 }, { 12, 12, 9 } }) do
        New("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(ln[1], ln[2]),
            Size = UDim2.fromOffset(2, ln[3]), Rotation = 45, ZIndex = 5,
            BackgroundColor3 = C.SUB, BackgroundTransparency = 0.35, BorderSizePixel = 0,
        }, Grip)
    end
    MakeResizable(Grip)

    BuildFloating()

    -- animated bits: footer spinner + loading skeleton
    local spinRot = 0
    table.insert(Conns, RunService.Heartbeat:Connect(function(dt)
        if not UI.Window.Visible then return end
        if loading and UI.SpinGrad then
            spinRot = (spinRot + dt * 420) % 360
            UI.SpinGrad.Rotation = spinRot
        end
        if Skeleton.on then
            local a = 0.45 + 0.18 * math.sin(os.clock() * 4)
            for _, f in ipairs(Skeleton.frames) do f.BackgroundTransparency = a end
        end
    end))
end

----------------------------------------------------------------
-- Unload
----------------------------------------------------------------
Unload = function()
    running = false
    session += 1
    for _, c in ipairs(Conns) do pcall(function() c:Disconnect() end) end
    Conns = {}
    if UI.Gui then pcall(function() UI.Gui:Destroy() end) end
    UI.Gui = nil
    if env.CrypticEmotesUnload == Unload then env.CrypticEmotesUnload = nil end
end
env.CrypticEmotesUnload = Unload


----------------------------------------------------------------
-- Emote loading: game catalog -> HTTP -> GitHub list -> local cache
-- (data only, no external scripts are ever executed)
----------------------------------------------------------------
local function DecodeJson(body)
    if type(body) ~= "string" then return nil end
    local ok, data = pcall(function() return HttpService:JSONDecode(body) end)
    if ok and type(data) == "table" then return data end
    return nil
end

local function ReadJsonFile(path)
    if not readfile then return nil end
    if isfile and not isfile(path) then return nil end
    local ok, raw = pcall(readfile, path)
    if not ok then return nil end
    return DecodeJson(raw)
end

local function WriteJsonFile(path, data)
    if not writefile then return end
    pcall(function() writefile(path, HttpService:JSONEncode(data)) end)
end

local function HttpGetSafe(url)
    local ok, body = pcall(function() return game:HttpGet(url) end)
    if ok and type(body) == "string" and body ~= "" then return body end

    local ok1, body1 = pcall(function() return game:HttpGetAsync(url) end)
    if ok1 and type(body1) == "string" and body1 ~= "" then return body1 end

    local req = (syn and syn.request) or request or http_request
    if req then
        local ok2, res = pcall(req, { Url = url, Method = "GET" })
        if ok2 and type(res) == "table" and type(res.Body) == "string" and res.Body ~= ""
            and (res.StatusCode == nil or res.StatusCode == 200) then
            return res.Body
        end
    end
    return nil
end

-- True when the script is running on the Delta executor
local function IsDelta()
    local ok, name = pcall(function() return identifyexecutor and identifyexecutor() end)
    return ok and type(name) == "string" and name:lower():find("delta", 1, true) ~= nil
end

-- Only real emote assets (no bundles, no other asset types)
local function IsEmoteItem(v)
    if type(v) ~= "table" or not v.id or type(v.name) ~= "string" then return false end
    if v.itemType and v.itemType ~= "Asset" then return false end
    if v.assetType and tonumber(v.assetType) ~= 61 then return false end
    return true
end

local function GetEnum(group, name)
    local ok, v = pcall(function() return Enum[group][name] end)
    if ok then return v end
    return nil
end

local function NewEmoteParams(sortName)
    local ok, params = pcall(function() return CatalogSearchParams.new() end)
    if not ok or not params then return nil end
    local emoteType = GetEnum("AvatarAssetType", "EmoteAnimation")
    if not emoteType then return nil end
    pcall(function() params.AssetTypes = { emoteType } end)
    local sort = GetEnum("CatalogSortType", sortName)
    if sort then pcall(function() params.SortType = sort end) end
    pcall(function() params.IncludeOffSale = true end)
    pcall(function() params.Limit = 120 end)
    return params
end

local function StartSearch(svc, params, isAlive)
    for attempt = 1, 4 do
        if not isAlive() then return nil end
        local ok, pages = pcall(function() return svc:SearchCatalogAsync(params) end)
        if ok and pages then return pages end
        local ok2, pages2 = pcall(function() return svc:SearchCatalog(params) end)
        if ok2 and pages2 then return pages2 end
        task.wait(2 * attempt)
    end
    return nil
end

local function FetchAllEmotes(token)
    local total = 0

    local function alive()
        return running and token == session and UI.Gui ~= nil
    end

    local function Add(id, name, tier)
        local added = AddEmote(id, name, tier)
        if added then total += 1 end
        return added
    end

    local function Progress()
        SetStatus(string.format("Loading emotes... %s", Fmt(total)))
    end

    -- 1) The game's own catalog (works even on executors that block HTTP)
    local function FetchViaGame()
        local okSvc, svc = pcall(function() return game:GetService("AvatarEditorService") end)
        if not okSvc or not svc then return 0 end

        local got, failures = 0, 0
        for _, sortName in ipairs(SORTS) do
            if not alive() then break end
            if failures >= 2 and got == 0 then break end

            local params = NewEmoteParams(sortName)
            local pages = params and StartSearch(svc, params, alive)
            if not pages then failures += 1 end

            if pages then
                for _ = 1, AES_MAX_PAGES do
                    if not alive() then break end
                    local okp, items = pcall(function() return pages:GetCurrentPage() end)
                    if okp and type(items) == "table" then
                        for _, it in ipairs(items) do
                            local t = it.ItemType and tostring(it.ItemType) or ""
                            if it.Id and it.Name and not t:find("Bundle", 1, true) then
                                if Add(it.Id, it.Name) then got += 1 end
                            end
                        end
                    end
                    Progress()

                    local finished = true
                    pcall(function() finished = pages.IsFinished end)
                    if finished then break end

                    local advanced = false
                    for attempt = 1, 6 do
                        if not alive() then break end
                        if pcall(function() pages:AdvanceToNextPageAsync() end) then
                            advanced = true
                            break
                        end
                        task.wait(2 * attempt)
                    end
                    if not advanced then break end
                    task.wait(0.4)
                end
            end
            task.wait(0.5)
        end
        return got
    end

    -- 2) HTTP catalog with several mirrors
    local function FetchPage(base, cursor)
        local data = DecodeJson(HttpGetSafe(base .. CATALOG_QUERY .. cursor))
        if data and type(data.data) == "table" then return data end
        return nil
    end

    local function FetchViaHttp(tier)
        local data, base
        for i, b in ipairs(ENDPOINTS) do
            if not alive() then return 0 end
            data = FetchPage(b, "")
            if data then base = i; break end
        end
        if not base then return 0 end

        local got, pages = 0, 0
        while alive() do
            for _, v in ipairs(data.data) do
                if IsEmoteItem(v) and Add(v.id, v.name, tier) then got += 1 end
            end
            pages += 1
            Progress()

            local nextCursor = data.nextPageCursor
            if type(nextCursor) ~= "string" or nextCursor == "" or pages >= 50 then break end

            task.wait(0.3)
            data = nil
            local tries = 0
            while alive() and not data and tries < 8 do
                tries += 1
                data = FetchPage(ENDPOINTS[base], nextCursor)
                if not data then
                    if tries % 2 == 0 then base = (base % #ENDPOINTS) + 1 end
                    task.wait(math.min(2 * tries, 15))
                end
            end
            if not data then break end
        end
        return got
    end

    -- 3) Backup list (JSON only) and 4) local cache
    local function AddList(data)
        if type(data) ~= "table" then return 0 end
        local n, added = 0, 0
        for _, v in ipairs(data) do
            if not alive() then break end
            if type(v) == "table" then
                local id   = tonumber(v.id or v[1])
                local name = v.name or v[2]
                if id and type(name) == "string" and name ~= "" and Add(id, name) then
                    added += 1
                end
            end
            n += 1
            if n % 40 == 0 then task.wait() end
        end
        return added
    end

    local function SaveCache()
        local list = {}
        for id, card in pairs(Cards) do
            if not card.placeholder then
                list[#list + 1] = { id = ToId(id), name = card.name }
            end
        end
        if #list > 0 then WriteJsonFile(CACHE_FILE, list) end
    end

    local got = 0
    if IsDelta() then
        -- Delta: catalog over game:HttpGet first (these show after the Firebase ones),
        -- then the other methods add whatever is still missing below them
        SetStatus("Loading emotes (Delta)...")
        got += FetchViaHttp("delta")
        if alive() then got += FetchViaGame() end
    else
        got = FetchViaGame()
        if alive() and got < MIN_OK then got += FetchViaHttp() end
    end

    if alive() and got < MIN_OK then
        local extra = AddList(DecodeJson(HttpGetSafe(REMOTE_LIST)))
        if extra == 0 then extra = AddList(ReadJsonFile(CACHE_FILE)) end
        got += extra
    end

    if not alive() then return end
    if got >= MIN_OK then SaveCache() end

    for _, e in ipairs({
        { name = "Arm Wave",          id = 5915773155 },
        { name = "Head Banging",      id = 5915779725 },
        { name = "Face Calisthenics", id = 9830731012 },
    }) do
        Add(e.id, e.name)
    end

    loading = false
    ApplyFilter()

    if got > 0 then
        SetStatus(string.format("%s emotes ready", Fmt(cardCount)))
        SetStatus(string.format("Loaded %s emotes", Fmt(cardCount)), 4)
    else
        SetStatus("Couldn't load the emote list (favorites still work)")
        ShowToast("Couldn't load the emote list", 4, "err")
    end
end

-- Background check: removes only favorites that were really deleted from Roblox
local function ValidateFavorites(token)
    task.spawn(function()
        local ids = {}
        for id in pairs(Favorites) do ids[#ids + 1] = id end

        local changed, removed = false, 0
        for _, id in ipairs(ids) do
            if not running or token ~= session then return end
            local state, name = CheckAsset(id)
            local f = Favorites[id]
            if f then
                if state == "gone" then
                    Favorites[id] = nil
                    RemoveCard(id)
                    if Pop.DropGone then Pop.DropGone(id) end
                    changed, removed = true, removed + 1
                elseif state == "ok" and name and f.name ~= name then
                    f.name = name
                    local card = Cards[id]
                    if card then card.placeholder = false; SetCardName(card, name) end
                    changed = true
                end
            end
            task.wait(0.35)
        end

        if not running or token ~= session then return end
        if changed then
            SaveFavs()
            ApplyFilter()
        end
        if removed > 0 then
            ShowToast("Some favorites are no longer available and were removed", 4, "warn")
        end
    end)
end


----------------------------------------------------------------
-- Start
----------------------------------------------------------------
BuildGui()
UpdateNowPlaying()

-- Favorites and recents appear instantly (before the catalog finishes loading)
do
    local favList = {}
    for id, f in pairs(Favorites) do favList[#favList + 1] = { id = id, f = f } end
    table.sort(favList, function(a, b) return a.f.order < b.f.order end)
    for _, e in ipairs(favList) do
        insertIdx += 1
        MakeCard(e.id, e.f.name or ("Emote " .. ToId(e.id)), insertIdx, e.f.name == nil)
    end
    for _, e in ipairs(Recent) do
        if not Cards[e.id] then
            insertIdx += 1
            MakeCard(e.id, e.name or ("Emote " .. ToId(e.id)), insertIdx, e.name == nil)
        end
    end
end

SetTab("all")

table.insert(Conns, UIS.InputBegan:Connect(function(inp, gameProcessed)
    if gameProcessed or UIS:GetFocusedTextBox() then return end
    if inp.KeyCode == TOGGLE_KEY and UI.Window then
        SetOpen(not UI.Window.Visible)
    end
end))

-- a respawn cancels whatever emote was playing
table.insert(Conns, LocalPlayer.CharacterAdded:Connect(function()
    SetNowPlaying(nil)
end))

SetOpen(true)

session += 1
local myToken = session
task.spawn(function() FetchAllEmotes(myToken) end)
ValidateFavorites(myToken)
Pop.Start(myToken)
