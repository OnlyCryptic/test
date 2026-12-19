--[[
    Cryptic Emotes  -  Standalone R15 emote menu   (UI v3)
    - Runs on its own (no hub, no Tab/UI, no translation system)
    - Press "," or tap the floating "Emotes" button to open / close
    - Phone friendly: compact window, small button, small notifications
    - Sidebar: All / Favorites / Popular / Recent / Animations / Settings
    - Favorites, recents and settings are saved to local JSON files
    - Popular  = emotes saved by MORE than 4 people (Firebase); equal counts are shuffled
    - All      = your favorites, then 40 random emotes other people saved, then the rest
    - Cards are only built when they scroll into view (no lag on weak phones)
    - Emote settings: speed, loop forever, keep playing while moving
    - Animations: walk / idle / run / jump / fall / climb / swim bundles from the Roblox catalog
      (random on open, search, favorites, mix single slots, paste a bundle id / link)
]]

local env = (getgenv and getgenv()) or _G

-- Single instance: running the script again never builds a second menu and never
-- reloads the emotes. It just opens the menu that is already running and tells you.
do
    local inst = env.CrypticEmotesInstance
    if type(inst) == "table" and type(inst.alive) == "function" then
        local okA, alive = pcall(inst.alive)
        if okA and alive then
            pcall(inst.focus)
            return
        end
    end
    -- nothing alive (failed start, rejoin, older version): clean up what is left, start fresh
    if type(env.CrypticEmotesUnload) == "function" then
        pcall(env.CrypticEmotesUnload)
    end
    local t0 = os.clock()
    env.CrypticEmotesInstance = {   -- claimed right away, so two quick runs cannot both start
        t = t0,
        alive = function() return os.clock() - t0 < 10 end,
        focus = function() end,
    }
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

-- Device: phone / tablet without a keyboard gets the compact layout
local MOB = UIS.TouchEnabled and not UIS.KeyboardEnabled

-- Window geometry (design size, the window can be resized by the user)
local WIN_W, WIN_H = 780, 510
local MIN_W, MIN_H = 620, 500
local SB_W         = 188   -- sidebar width
if MOB then
    WIN_W, WIN_H = 560, 366
    MIN_W, MIN_H = 480, 366
    SB_W         = 146
end
local TOP_H    = MOB and 48 or 64    -- top bar height
local HDR_H    = MOB and 40 or 46    -- section header height
local FOOT_H   = MOB and 26 or 32    -- footer height
local GRID_Y   = TOP_H + HDR_H + 4
local NAV_H    = MOB and 26 or 36
local NAV_STEP = MOB and 28 or 40
local NAV_Y0   = MOB and 66 or 98
local NAV_ANIM_Y = NAV_Y0 + NAV_STEP * 3 + NAV_H + (MOB and 26 or 28)   -- the Animations button sits under its own divider

-- Lag protection: only a few cards exist at the same time
local PAGE       = MOB and 24 or 40     -- cards built per "page"
local MAX_RENDER = MOB and 480 or 900   -- most cards shown for one list (use search for the rest)
local MAX_BUILT  = MOB and 140 or 320   -- built cards kept in memory

-- Card sizes (Settings > Card size)
local SIZES = {
    small  = { w = 96,  h = 116, img = 60 },
    medium = { w = 110, h = 134, img = 74 },
    large  = { w = 132, h = 158, img = 94 },
}
if MOB then
    SIZES.small  = { w = 84,  h = 100, img = 50 }
    SIZES.medium = { w = 96,  h = 116, img = 62 }
    SIZES.large  = { w = 112, h = 134, img = 80 }
end

-- Settings > Window size
local UI_MULT = { small = 0.85, normal = 1, large = 1.2 }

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
    anim     = { title = "Animations" },
    settings = { title = "Settings" },
}

----------------------------------------------------------------
-- Settings (saved in CrypticSettings.json)
----------------------------------------------------------------
local Settings = {
    closeOnPlay   = true,
    showBadges    = true,
    animations    = not MOB,        -- off by default on phones (lighter)
    notifications = true,
    cardSize      = MOB and "small" or "medium",
    uiScale       = "normal",
    speed         = 1,              -- emote speed
    loop          = false,          -- repeat emotes forever
    keepOnMove    = false,          -- emote keeps playing while you move
    animAuto      = true,           -- remember the picked animation pack and re-apply it
    ver           = 0,
}

local function SaveSettings()
    pcall(function()
        if writefile then writefile(SETTINGS_FILE, HttpService:JSONEncode(Settings)) end
    end)
end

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
    end)
    if Settings.ver < 3 then            -- first run of this version: compact cards on phones
        Settings.ver = 3
        if MOB then Settings.cardSize = "small" end
    end
    if not SIZES[Settings.cardSize] then Settings.cardSize = MOB and "small" or "medium" end
    if not UI_MULT[Settings.uiScale] then Settings.uiScale = "normal" end
    Settings.speed = math.clamp(Settings.speed, 0.25, 3)
    SaveSettings()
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
local Pop = { rank = {}, feat = {}, tie = {} }   -- global popularity (Firebase), filled in below

local nowId, nowName, nowTrack
local stopConn                       -- Stopped connection of the current track
local Anim = { off = false }         -- true while the Animate script is disabled (keep playing while moving)

-- Lazy grid: only the first renderN cards of Shown have a visible GUI
local Shown, Rendered = {}, {}
local renderN, builtCount = 0, 0
local fillToken, filling = 0, false

-- All interface references live in one table (keeps the script light)
local UI = { Nav = {} }
local Skeleton = { on = false, frames = {} }
local Anm = {}                       -- animation packs (defined further down)
local Rig = { r6 = false }           -- R15 guard (defined further down)

local defaultStatus = "Loading emotes..."
local tempStatus, hoverText
local statusToken, toastToken, filterToken = 0, 0, 0

-- forward declarations
local ApplyFilter, SetTab, SetOpen, UpdateNowPlaying, SetNowPlaying
local BuildCard, PlayEmote, ToggleFav, MaybeFillMore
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

local TOAST_Y0 = MOB and 20 or 62
local TOAST_Y1 = MOB and 36 or 84

-- kind: nil (info) / "ok" / "err" / "warn"   (errors always show, the rest can be turned off)
local function ShowToast(text, secs, kind)
    if not UI.Toast or not running then return end
    if kind ~= "err" and kind ~= "alert" and not Settings.notifications then return end
    toastToken += 1
    local tok = toastToken
    local col = ({ ok = C.GREEN, err = C.RED, warn = C.GOLD, alert = C.GOLD })[kind or ""] or C.ACCENT

    UI.ToastText.Text = text
    UI.ToastDot.BackgroundColor3 = col
    UI.ToastStroke.Color = col
    UI.Toast.Visible = true
    UI.Toast.Position = UDim2.new(0.5, 0, 1, -TOAST_Y0)
    UI.Toast.BackgroundTransparency = 1
    UI.ToastText.TextTransparency = 1
    UI.ToastDot.BackgroundTransparency = 1
    UI.ToastStroke.Transparency = 1

    Tween(UI.Toast, 0.2, { BackgroundTransparency = 0.04, Position = UDim2.new(0.5, 0, 1, -TOAST_Y1) })
    Tween(UI.ToastText, 0.2, { TextTransparency = 0 })
    Tween(UI.ToastDot, 0.2, { BackgroundTransparency = 0 })
    Tween(UI.ToastStroke, 0.2, { Transparency = 0.45 })

    task.delay(math.min(secs or 2, MOB and 2 or 3), function()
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
-- Links: Discord invite + main script (copy buttons)
----------------------------------------------------------------
local DISCORD_LINK = "https://discord.gg/QSvQJs7BdP"
local MAIN_SCRIPT  = 'loadstring(game:HttpGet("https://raw.githubusercontent.com/OnlyCryptic/Cryptic/main/main.lua"))()'

local function CopyText(text, what)
    local fn = setclipboard or toclipboard or set_clipboard
    if not fn and type(Clipboard) == "table" and Clipboard.set then fn = Clipboard.set end
    local ok = false
    if fn then ok = pcall(fn, text) end
    if ok then
        ShowToast(what .. " copied", 1.6, "ok")
    else
        ShowToast("Copy is not supported here. " .. what .. ": " .. text, 4, "warn")
    end
end

----------------------------------------------------------------
-- Ordering + card painting
----------------------------------------------------------------
-- All tab : 1) your favorites 2) the random "featured" emotes 3) Delta catalog 4) the rest
-- Popular : most saved first (equal counts are already shuffled in Pop.rank)
local function OrderFor(card)
    local tab, id = currentTab, card.id
    if tab == "recent" then return RecentIndex[id] or 9000000 end
    if tab == "pop" then return Pop.rank[id] or 9000000 end
    local fav = Favorites[id]
    if fav then return fav.order end
    local feat = Pop.feat[id]
    if feat then return 1000000 + feat end
    if card.tier == "delta" then return 1500000 + card.idx end
    return 2000000 + card.idx
end

-- card.hover / playing / favorite decide colors. instant = no tween
local function Paint(card, instant)
    if not card.btn then return end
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
    if not card.btn then return end   -- card has no GUI yet (not scrolled into view)
    local fav = Favorites[card.id]
    card.star.TextColor3 = fav and C.GOLD or C.SUB
    card.star.BackgroundTransparency = fav and 0.1 or 0.45

    local rank = Pop.rank[card.id]
    local show = rank ~= nil and Settings.showBadges and currentTab == "pop"
    card.rankLbl.Visible = show
    if show then
        local top = rank <= 3
        card.rankLbl.Text = "#" .. rank
        card.rankLbl.BackgroundColor3 = top and C.GOLD or C.DARK
        card.rankLbl.TextColor3 = top and C.DARK or C.GOLD
        card.rankLbl.BackgroundTransparency = top and 0.05 or 0.2
    end
    Paint(card, true)
end

local function SetCardName(card, name)
    card.name = name
    card.lname = name:lower()
    if card.nameLbl then card.nameLbl.Text = name end
end

local function ApplyCardSize()
    local sz = SIZES[Settings.cardSize] or SIZES.medium
    if UI.Grid then UI.Grid.CellSize = UDim2.fromOffset(sz.w, sz.h) end
    for _, card in pairs(Cards) do
        if card.img then card.img.Size = UDim2.fromOffset(sz.img, sz.img) end
    end
    if Anm.OnSize then Anm.OnSize() end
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
    pop    = { "Nothing ranked yet", "Emotes saved by 5 or more people show up here.", "#" },
    recent = { "No recent emotes", "Emotes you play will show up here.", "-" },
}

-- Builds the GUI of the next n cards of Shown
local function RenderMore(n)
    local added = 0
    while added < n and renderN < #Shown do
        renderN += 1
        local c = Shown[renderN]
        if not c.btn then BuildCard(c) end
        c.btn.LayoutOrder = renderN
        StyleCard(c)
        c.btn.Visible = true
        Rendered[renderN] = c
        added += 1
    end
end

-- Hides (and frees, when there are too many) every card that is currently on the grid
local function Unrender()
    fillToken += 1
    filling = false
    for _, c in ipairs(Rendered) do
        if c.btn then
            c.hover = false
            if builtCount > MAX_BUILT then
                pcall(function() c.btn:Destroy() end)
                c.btn, c.img, c.stroke, c.nameLbl, c.star, c.rankLbl = nil, nil, nil, nil, nil, nil
                builtCount -= 1
            else
                c.btn.Visible = false
            end
        end
    end
    table.clear(Rendered)
    renderN = 0
    SetHover(nil)
end

-- Fills the grid a few cards per frame (never a big freeze)
local function FillGrid(target)
    fillToken += 1
    local tok = fillToken
    filling = true
    task.spawn(function()
        while running and tok == fillToken do
            local limit = math.min(target, #Shown, MAX_RENDER)
            if renderN >= limit then break end
            RenderMore(math.min(6, limit - renderN))
            RunService.Heartbeat:Wait()
        end
        if tok == fillToken then
            filling = false
            task.delay(0.15, function() if running then MaybeFillMore() end end)
        end
    end)
end

-- Called while scrolling: builds the next page when the bottom is close
MaybeFillMore = function()
    if not running or filling or not UI.Scroll or not UI.Window then return end
    if not UI.Window.Visible or not UI.Scroll.Visible then return end
    if renderN >= #Shown or renderN >= MAX_RENDER then return end
    local s = UI.Scroll
    if s.CanvasPosition.Y + s.AbsoluteWindowSize.Y >= s.AbsoluteCanvasSize.Y - 260 then
        FillGrid(renderN + PAGE)
    end
end

local function UpdateCounters()
    if not UI.Nav.all then return end
    local favN, popN, recN = 0, 0, 0
    for id in pairs(Favorites) do if Cards[id] then favN += 1 end end
    for id in pairs(Pop.rank) do if Cards[id] then popN += 1 end end
    for _, e in ipairs(Recent) do if Cards[e.id] then recN += 1 end end
    UI.Nav.all.count.Text    = Fmt(cardCount)
    UI.Nav.fav.count.Text    = Fmt(favN)
    UI.Nav.pop.count.Text    = Fmt(popN)
    UI.Nav.recent.count.Text = Fmt(recN)
end

ApplyFilter = function()
    if not UI.Scroll or not running then return end
    local q   = UI.Search.Text:lower()
    local tab = currentTab
    local isSettings = tab == "settings"
    local isAnim = tab == "anim"

    -- 1) which cards pass the filter, in display order
    local list = {}
    if not (isSettings or isAnim) then
        for _, card in pairs(Cards) do
            if CardPasses(card, q, tab) then
                card.key = OrderFor(card)
                list[#list + 1] = card
            end
        end
        table.sort(list, function(a, b)
            if a.key ~= b.key then return a.key < b.key end
            return a.idx < b.idx
        end)
    end

    -- 2) keep what is already on screen when the start of the list did not change
    local same = renderN <= #list
    if same then
        for i = 1, renderN do
            if list[i] ~= Rendered[i] then same = false break end
        end
    end
    if not same then Unrender() end
    Shown = list
    if renderN < math.min(PAGE, #Shown) then FillGrid(PAGE) end

    UpdateCounters()
    local shown = #Shown

    UI.Title.Text = TABS[tab].title
    if isAnim then
        UI.Result.Text = Anm.Summary()
    elseif q ~= "" then
        UI.Result.Text = string.format("%s %s for \"%s\"", Fmt(shown), shown == 1 and "result" or "results", UI.Search.Text)
    else
        UI.Result.Text = string.format("%s %s", Fmt(shown), shown == 1 and "emote" or "emotes")
    end
    UI.RandomBtn.Visible = (not (isSettings or isAnim)) and shown > 0

    -- skeleton while the very first emotes are loading
    local wantSkeleton = loading and cardCount == 0 and tab == "all" and q == ""
    SetSkeleton(wantSkeleton)

    -- empty state
    if isSettings or isAnim or shown > 0 or wantSkeleton then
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
    if isAnim and Anm.Filter then Anm.Filter() end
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
    local prev = currentTab
    currentTab = name
    local isSettings = name == "settings"
    local isAnim = name == "anim"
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
    UI.Scroll.Visible        = not (isSettings or isAnim)
    UI.SettingsPage.Visible  = isSettings
    if UI.AnimPage then UI.AnimPage.Visible = isAnim end
    if UI.AnimReset then UI.AnimReset.Visible = isAnim end
    UI.Search.PlaceholderText = isAnim and "Search animations..." or "Search emotes..."
    if (prev == "anim") ~= isAnim and UI.Search.Text ~= "" then UI.Search.Text = "" end
    if isAnim and prev ~= "anim" and Anm.OnEnter then Anm.OnEnter() end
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
        task.delay(0.1, function() if running then MaybeFillMore() end end)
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

local function GetAnimate()
    local char = LocalPlayer.Character
    local a = char and char:FindFirstChild("Animate")
    if a and a:IsA("LuaSourceContainer") then return a end
    return nil
end

-- "Keep playing while moving": the default Animate script stops emotes when you walk,
-- so it is switched off while the emote plays
local function SetAnimateOff(v)
    local a = GetAnimate()
    if a then pcall(function() a.Disabled = v end) end
    Anim.off = (v and a ~= nil) or false
end

-- Switch Animate off and on again: the character goes back to idle / walk
local function RestartAnimate()
    Anim.off = false
    local a = GetAnimate()
    if not a then return end
    task.spawn(function()
        pcall(function() a.Disabled = true end)
        task.wait()
        pcall(function() a.Disabled = false end)
    end)
end

SetNowPlaying = function(id, name, track)
    if not running then return end
    local prev = nowId
    nowId, nowName, nowTrack = id, name, track
    if prev and Cards[prev] then Paint(Cards[prev]) end
    if id and Cards[id] then Paint(Cards[id]) end
    UpdateNowPlaying()
    if stopConn then stopConn:Disconnect(); stopConn = nil end
    if track then
        stopConn = track.Stopped:Connect(function()
            if nowTrack == track then
                SetNowPlaying(nil)
                if Anim.off then RestartAnimate() end
            end
        end)
    end
end

----------------------------------------------------------------
-- Emote playback
----------------------------------------------------------------
local function StopEmote()
    local char = LocalPlayer.Character
    local hum  = char and char:FindFirstChildOfClass("Humanoid")
    local tr   = nowTrack
    SetNowPlaying(nil)
    if tr then pcall(function() tr:Stop(0.1) end) end
    if hum then
        pcall(function()
            for _, t in ipairs(hum:GetPlayingAnimationTracks()) do t:Stop(0.1) end
        end)
    end
    RestartAnimate()   -- back to the normal idle / walk animations
    ShowToast("Emote stopped", 1.2)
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
    card.removed = true
    if nowId == id then nowId = nil; nowTrack = nil; UpdateNowPlaying() end
    if card.btn then
        pcall(function() card.btn:Destroy() end)
        card.btn, card.img, card.stroke, card.nameLbl, card.star, card.rankLbl = nil, nil, nil, nil, nil, nil
        builtCount -= 1
    end
end

-- speed / loop / keep playing while moving
local function ApplyTrack(track)
    if not track then return end
    pcall(function() if Settings.loop then track.Looped = true end end)
    pcall(function() track:AdjustSpeed(Settings.speed) end)
    if Settings.keepOnMove then
        pcall(function() track.Priority = Enum.AnimationPriority.Action4 end)
        SetAnimateOff(true)
    end
end

local playBusy = false

local function DoPlay(name, id)
    -- Animate has to be alive to start an emote
    if Anim.off then
        SetAnimateOff(false)
        task.wait(0.3)
    end

    local ok, track = PlayEmoteRaw(name, id)
    if ok then
        ApplyTrack(track)
        if Settings.closeOnPlay then SetOpen(false) end
        PushRecent(id, name)
        SetNowPlaying(track and id or nil, name, track)
        ShowToast("Playing  " .. name, 1.2, "ok")
        if currentTab == "recent" then ApplyFilter() else UpdateCounters() end
        return
    end

    -- Playback failed: check whether the emote was really deleted
    if Settings.closeOnPlay then SetOpen(false) end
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
        ShowToast("This emote is no longer available", 2.5, "warn")
    else
        ShowToast("Couldn't play that emote, try again", 2.5, "err")
    end
end

PlayEmote = function(name, id)
    if playBusy then return end   -- ignores spam taps (nothing heavy runs twice)
    local char = LocalPlayer.Character
    local hum  = char and char:FindFirstChildOfClass("Humanoid")
    if not hum then return ShowToast("Character not found", 2.5, "err") end
    if hum.RigType ~= Enum.HumanoidRigType.R15 then
        return ShowToast("Your character isn't R15. Emotes need R15", 3, "err")
    end
    playBusy = true
    task.spawn(function()
        pcall(DoPlay, name, id)
        playBusy = false
    end)
end

----------------------------------------------------------------
-- R15 guard: emotes and animations only work with R15 characters
----------------------------------------------------------------
Rig.Get = function()   -- "R15" / "R6" / nil (no character or humanoid yet)
    local char = LocalPlayer.Character
    local hum  = char and char:FindFirstChildOfClass("Humanoid")
    if not hum then return nil end
    if hum.RigType == Enum.HumanoidRigType.R6 then return "R6" end
    return "R15"
end

-- runs once a second (and on every respawn); only speaks when something changes
Rig.Check = function()
    local now = Rig.Get()
    if not now then return end
    local was = Rig.last
    Rig.last = now
    Rig.r6 = (now == "R6")
    if was == now then return end

    if now == "R6" then
        -- whatever was playing cannot continue
        if Anim.off then SetAnimateOff(false) end
        SetNowPlaying(nil)
        if was == "R15" then
            ShowToast("Your character isn't R15 anymore. Emotes and animations are off until it is R15 again", 5, "err")
        else
            ShowToast("Your character isn't R15. Emotes and animations only work with R15", 5, "err")
        end
    elseif was == "R6" then
        ShowToast("R15 detected. Emotes and animations work again", 3, "ok")
        if Anm.Reapply then Anm.Reapply() end
    end
    if Anm.OnRig then Anm.OnRig() end
end

----------------------------------------------------------------
-- Cards
----------------------------------------------------------------
ToggleFav = function(card)
    local nowFav = not IsFav(card.id)
    if nowFav then
        AddFav(card.id, card.name)
    else
        RemoveFav(card.id)
    end
    if Pop.Vote then Pop.Vote(card.id, nowFav) end
    StyleCard(card)
    if nowFav and card.star then
        card.star.TextSize = MOB and 17 or 21
        Tween(card.star, 0.25, { TextSize = MOB and 13 or 15 }, Enum.EasingStyle.Back)
    end
    -- the grid is only re-sorted in Favorites (so the scroll position never jumps)
    if currentTab == "fav" then ApplyFilter() else UpdateCounters() end
end

-- Card data only (cheap). The GUI is built later by BuildCard, when the card is on screen.
local function MakeCardData(id, name, idx, placeholder, tier)
    local card = {
        id = id, name = name, lname = name:lower(), idx = idx,
        placeholder = placeholder, tier = tier, hover = false,
    }
    Cards[id] = card
    cardCount += 1
    return card
end

BuildCard = function(card)
    local sz = SIZES[Settings.cardSize] or SIZES.medium
    local id = card.id
    local STAR = MOB and 20 or 24

    local btn = New("TextButton", {
        Name = ToId(id), Text = "", AutoButtonColor = false,
        BackgroundColor3 = C.CARD, BorderSizePixel = 0, Visible = false,
    })
    Corner(btn, MOB and 10 or 12)
    card.btn    = btn
    card.stroke = Stroke(btn, C.STROKE, 1, 0.55)

    card.img = New("ImageLabel", {
        BackgroundColor3 = C.THUMB, BackgroundTransparency = 0, BorderSizePixel = 0,
        Image = IconFor(id), ScaleType = Enum.ScaleType.Fit,
        AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, MOB and 7 or 9),
        Size = UDim2.fromOffset(sz.img, sz.img),
    }, btn)
    Corner(card.img, 10)

    card.nameLbl = Label({
        Text = card.name, Font = Enum.Font.GothamMedium, TextSize = MOB and 11 or 12,
        TextColor3 = Color3.fromRGB(214, 214, 230),
        TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center,
        TextWrapped = true, TextTruncate = Enum.TextTruncate.AtEnd,
        AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -5),
        Size = UDim2.new(1, -10, 0, MOB and 28 or 32),
    }, btn)

    card.star = New("TextButton", {
        Text = "\u{2605}", Font = Enum.Font.GothamBold, TextSize = MOB and 13 or 15, TextColor3 = C.SUB,
        BackgroundColor3 = C.DARK, BackgroundTransparency = 0.45,
        BorderSizePixel = 0, AutoButtonColor = false,
        AnchorPoint = Vector2.new(1, 0), Size = UDim2.fromOffset(STAR, STAR),
        Position = UDim2.new(1, -4, 0, 4),
    }, btn)
    Corner(card.star, "full")

    card.rankLbl = New("TextLabel", {
        Text = "", Font = Enum.Font.GothamBold, TextSize = MOB and 10 or 11, TextColor3 = C.GOLD,
        BackgroundColor3 = C.DARK, BackgroundTransparency = 0.2,
        BorderSizePixel = 0, Visible = false,
        Size = UDim2.fromOffset(MOB and 28 or 32, MOB and 16 or 18), Position = UDim2.new(0, 4, 0, 6),
    }, btn)
    Corner(card.rankLbl, 9)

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

    btn.Parent = UI.Scroll
    builtCount += 1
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
    MakeCardData(id, name, insertIdx, false, tier)
    if cardCount == 1 or cardCount % 150 == 0 then ApplyFilter() end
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
Pop.MIN_VOTES      = 5     -- Popular tab: saved by MORE than 4 people (5 or more)
Pop.FEATURED_COUNT = 40    -- random emotes (saved by anyone) shown first in All
Pop.REFRESH_SECS   = 900   -- refresh the ranking every 15 minutes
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

-- The 40 random emotes of the All tab: chosen once per run from every emote somebody saved
local function pickFeatured()
    table.clear(Pop.feat)
    local n = 0
    for _, id in ipairs(Pop.featCands or {}) do
        if Pop.checked[id] ~= "bad" then
            n += 1
            Pop.feat[id] = n
            if n >= Pop.FEATURED_COUNT then break end
        end
    end
end

-- popular = array of { id, n } already sorted (most saved first, equal counts shuffled)
local function applyRanks(popular)
    local touched = {}
    for id in pairs(Pop.rank) do touched[id] = true end
    for id in pairs(Pop.feat) do touched[id] = true end

    table.clear(Pop.rank)
    local n = 0
    for _, item in ipairs(popular) do
        if Pop.checked[item.id] ~= "bad" then
            n += 1
            Pop.rank[item.id] = n
        end
    end
    pickFeatured()

    for id in pairs(Pop.rank) do touched[id] = true end
    for id in pairs(Pop.feat) do touched[id] = true end
    for id in pairs(touched) do
        local card = Cards[id]
        if card then StyleCard(card) end   -- only cards that are on screen have a GUI
    end
end

-- Roblox deleted this emote: remove it from favorites, the grid, the ranking and our own vote
function Pop.DropGone(id)
    Pop.checked[id] = "bad"
    Pop.rank[id] = nil
    Pop.feat[id] = nil
    if Favorites[id] then RemoveFav(id) end
    RemoveRecent(id)
    RemoveCard(id)
    Pop.pending[id] = false
end

local function processVotes(data, alive)
    -- count the people that saved each emote (no duplicates, only real "true" votes)
    local agg, n = {}, 0
    if type(data) == "table" then
        for emoteId, users in pairs(data) do
            n += 1
            if n % 150 == 0 then            -- never one long freeze, even with a big database
                task.wait()
                if not alive() then return end
            end
            local id = tonumber(emoteId)
            if id and type(users) == "table" then
                local e = agg[id]
                if not e then e = { count = 0, users = {} }; agg[id] = e end
                for uid, v in pairs(users) do
                    if v == true and not e.users[uid] then
                        e.users[uid] = true
                        e.count += 1
                    end
                end
            end
        end
    end

    local list, mine = {}, {}
    for id, e in pairs(agg) do
        if Pop.auth.uid and e.users[Pop.auth.uid] then mine[id] = true end
        if e.count > 0 then list[#list + 1] = { id = id, n = e.count } end
    end
    Pop.mine  = mine
    Pop.ready = true   -- from now on pending votes can be sent safely
    Pop.allIds = {}
    for _, item in ipairs(list) do Pop.allIds[#Pop.allIds + 1] = item.id end

    -- Popular tab: saved by 5+ people. Most saved first; same count = random order
    local popular = {}
    for _, item in ipairs(list) do
        if item.n >= Pop.MIN_VOTES then
            if not Pop.tie[item.id] then Pop.tie[item.id] = math.random() end
            popular[#popular + 1] = item
        end
    end
    table.sort(popular, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return Pop.tie[a.id] < Pop.tie[b.id]
    end)

    -- All tab: 40 random emotes out of everything that was saved (even by 1 person), once per run
    if not Pop.featCands or #Pop.featCands == 0 then
        local cands = {}
        for _, item in ipairs(list) do cands[#cands + 1] = item.id end
        for i = #cands, 2, -1 do
            local j = math.random(1, i)
            cands[i], cands[j] = cands[j], cands[i]
        end
        Pop.featCands = cands
    end

    applyRanks(popular)
    ApplyFilter()

    -- Check the shown emotes against Roblox (a few per round, results are remembered):
    --   deleted / not an emote -> cleaned everywhere
    --   missing from this player's catalog -> added
    local order = {}
    local byIdx = {}
    for id, idx in pairs(Pop.feat) do byIdx[idx] = id end
    for _, id in ipairs(byIdx) do order[#order + 1] = id end
    for _, item in ipairs(popular) do order[#order + 1] = item.id end

    local checks = 0
    for _, id in ipairs(order) do
        if not alive() then return end
        local c = Cards[id]
        if Pop.checked[id] == nil and not (c and not c.placeholder) and checks < 40 then
            checkEmote(id)
            checks += 1
            task.wait(0.4)
        end
        local state = Pop.checked[id]
        if state == "ok" and not Cards[id] and Pop.names[id] then
            insertIdx += 1
            MakeCardData(id, Pop.names[id], insertIdx, false)
        elseif state == "bad" then
            Pop.DropGone(id)
        end
    end

    if not alive() then return end
    applyRanks(popular)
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
-- Dragging (mouse + touch), always kept on screen
----------------------------------------------------------------
local EDGE = 4

-- Pushes a GUI object back inside the screen (never lets it leave)
local function KeepOnScreen(target)
    if not UI.Gui or not target then return end
    local vp, size, anchor = UI.Gui.AbsoluteSize, target.AbsoluteSize, target.AnchorPoint
    if vp.X < 50 or vp.Y < 50 or size.X < 1 or size.Y < 1 then return end   -- not laid out yet
    local pos = target.Position
    local ax = pos.X.Scale * vp.X + pos.X.Offset
    local ay = pos.Y.Scale * vp.Y + pos.Y.Offset
    local left = math.clamp(ax - anchor.X * size.X, EDGE, math.max(EDGE, vp.X - size.X - EDGE))
    local top  = math.clamp(ay - anchor.Y * size.Y, EDGE, math.max(EDGE, vp.Y - size.Y - EDGE))
    target.Position = UDim2.new(
        pos.X.Scale, (left + anchor.X * size.X) - pos.X.Scale * vp.X,
        pos.Y.Scale, (top  + anchor.Y * size.Y) - pos.Y.Scale * vp.Y)
end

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

        local sp = startFramePos
        target.Position = UDim2.new(sp.X.Scale, sp.X.Offset + d.X, sp.Y.Scale, sp.Y.Offset + d.Y)
        KeepOnScreen(target)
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
        KeepOnScreen(UI.Window)
    end))
end

----------------------------------------------------------------
-- Animation packs (idle / walk / run / jump / fall / climb / swim)
-- Browse animation bundles from the Roblox catalog (random on open, or search),
-- tap one to use it, or mix single slots (Walk / Idle / ...) from different ones.
-- It works by patching the character's default Animate script, so it survives respawns.
-- Everything lives inside Anm.Install (keeps the main script's local count low).
----------------------------------------------------------------
function Anm.Install()
    local AssetSvc, AvatarSvc
    do
        local ok1, s1 = pcall(game.GetService, game, "AssetService")
        local ok2, s2 = pcall(game.GetService, game, "AvatarEditorService")
        if ok1 then AssetSvc = s1 end
        if ok2 then AvatarSvc = s2 end
    end

    local FAV_FILE_A = "CrypticAnimFavs2.json"
    local SEL_FILE   = "CrypticAnimSel.json"
    local UGC_FILE   = "CrypticAnimUGC.json"

    local function ReadSaved(name)
        local ok, data = pcall(function()
            if not (isfile and readfile) then return nil end
            if not isfile(name) then return nil end
            return HttpService:JSONDecode(readfile(name))
        end)
        if ok and type(data) == "table" then return data end
        return nil
    end

    local function WriteSaved(name, tbl)
        pcall(function()
            if writefile then writefile(name, HttpService:JSONEncode(tbl)) end
        end)
    end

    local function HasId(v) return v ~= nil and tostring(v) ~= "" end
    local function Rbx(id) return "rbxassetid://" .. tostring(id) end

    ------------------------------------------------------------
    -- Built-in packs
    ------------------------------------------------------------
    -- (no built-in packs: everything comes from the Roblox catalog)
    local AnimationPacks = {}

    local SLOT_KEYS  = { "idle", "idle2", "walk", "run", "jump", "fall", "climb", "swim" }
    local FOLDERS    = { "idle", "walk", "run", "jump", "fall", "climb", "swim" }
    local ANIM_NAME  = {
        walk = "WalkAnim", run = "RunAnim", jump = "JumpAnim",
        fall = "FallAnim", climb = "ClimbAnim", swim = "Swim",
    }
    local LINK       = { idle = "idle2", walk = "run" }   -- Idle also carries Idle2, Walk also carries Run
    local SLOT_LABEL = { idle = "Idle", walk = "Walk", jump = "Jump", fall = "Fall", climb = "Climb", swim = "Swim" }
    local CHIPS      = {
        { "pack", "Full pack" }, { "idle", "Idle" }, { "walk", "Walk" }, { "jump", "Jump" },
        { "fall", "Fall" }, { "climb", "Climb" }, { "swim", "Swim" },
    }
    local CUSTOM_KEYS = { "idle", "walk", "jump", "fall", "climb", "swim" }

    -- Imported (store) packs are saved between sessions
    local UGCStore = {}   -- [packName] = { bundleId = , data = { idle = ... }, t = }
    do
        local saved = ReadSaved(UGC_FILE)
        if saved then
            for name, rec in pairs(saved) do
                if type(name) == "string" and type(rec) == "table" and type(rec.data) == "table"
                    and not AnimationPacks[name] then
                    local clean = {}
                    for _, k in ipairs(SLOT_KEYS) do
                        if HasId(rec.data[k]) then clean[k] = tostring(rec.data[k]) end
                    end
                    if clean.idle or clean.walk then
                        UGCStore[name]       = { bundleId = rec.bundleId, data = clean, t = rec.t }
                        AnimationPacks[name] = clean
                    end
                end
            end
        end
    end

    local PackNames, PackRank = {}, {}
    local function SortPacks()
        table.sort(PackNames, function(a, b) return a:lower() < b:lower() end)
        PackRank = {}
        for i, n in ipairs(PackNames) do PackRank[n] = i end
    end
    for name in pairs(AnimationPacks) do PackNames[#PackNames + 1] = name end
    SortPacks()

    local function RegisterPack(name, data)
        AnimationPacks[name] = data
        local exists = false
        for _, n in ipairs(PackNames) do
            if n == name then exists = true; break end
        end
        if not exists then PackNames[#PackNames + 1] = name end
        SortPacks()
    end

    local function UnregisterPack(name)
        AnimationPacks[name] = nil
        for i, n in ipairs(PackNames) do
            if n == name then table.remove(PackNames, i); break end
        end
        SortPacks()
    end

    ------------------------------------------------------------
    -- Favorites + saved selection
    ------------------------------------------------------------
    local Favs = ReadSaved(FAV_FILE_A) or {}
    local function SaveFavs() WriteSaved(FAV_FILE_A, Favs) end

    local sel = { pack = nil, slots = {}, names = {} }
    if Settings.animAuto then
        local d = ReadSaved(SEL_FILE)
        if d then
            if type(d.pack) == "string" and AnimationPacks[d.pack] then sel.pack = d.pack end
            if type(d.slots) == "table" then
                for _, k in ipairs(SLOT_KEYS) do
                    local v = d.slots[k]
                    if (type(v) == "string" or type(v) == "number") and HasId(v) then
                        sel.slots[k] = tostring(v)
                    end
                end
            end
            if type(d.slotNames) == "table" then
                for _, k in ipairs(SLOT_KEYS) do
                    local v = d.slotNames[k]
                    if type(v) == "string" and sel.slots[k] then sel.names[k] = v end
                end
            end
        end
        -- Run / Idle2 only exist as part of a custom Walk / Idle pick
        if not sel.slots.walk or sel.names.run ~= sel.names.walk then
            sel.slots.run, sel.names.run = nil, nil
        end
        if not sel.slots.idle or sel.names.idle2 ~= sel.names.idle then
            sel.slots.idle2, sel.names.idle2 = nil, nil
        end
    end

    local function SaveSel()
        local s, n = {}, {}
        for _, k in ipairs(SLOT_KEYS) do
            if HasId(sel.slots[k]) then s[k] = tostring(sel.slots[k]) end
            if type(sel.names[k]) == "string" then n[k] = sel.names[k] end
        end
        WriteSaved(SEL_FILE, { pack = sel.pack or "", slots = s, slotNames = n })
    end

    -- pack data + custom slots = what the Animate script should use
    local function Effective()
        local base = {}
        local pd = sel.pack and AnimationPacks[sel.pack]
        if pd then
            for k, v in pairs(pd) do
                if HasId(v) then base[k] = v end
            end
        end
        -- a custom idle / walk brings its own idle2 / run, never the old pack's
        if sel.slots.idle then base.idle2 = nil end
        if sel.slots.walk then base.run = nil end
        for slot, id in pairs(sel.slots) do
            if HasId(id) then base[slot] = id end
        end
        return base
    end

    ------------------------------------------------------------
    -- Engine: patches the Animate script's Animation objects
    ------------------------------------------------------------
    local backup, lastSig, lastScript = nil, nil, nil
    local reloadGen, charGen = 0, 0

    local function Ensure(animScript)
        if backup and backup.script == animScript then return end
        backup = { script = animScript, ids = {}, weights = {}, created = {} }
        for _, folder in ipairs(animScript:GetChildren()) do
            for _, child in ipairs(folder:GetChildren()) do
                if child:IsA("Animation") then
                    table.insert(backup.ids, { obj = child, id = child.AnimationId })
                    local w = child:FindFirstChild("Weight")
                    if w and w:IsA("NumberValue") then
                        table.insert(backup.weights, { obj = w, val = w.Value })
                    end
                end
            end
        end
    end

    local function SetWeight(anim, value)
        local w = anim:FindFirstChild("Weight")
        if not (w and w:IsA("NumberValue")) then
            w = Instance.new("NumberValue")
            w.Name = "Weight"
            w.Value = value
            w.Parent = anim
            if backup then table.insert(backup.created, w) end
        else
            w.Value = value
        end
    end

    -- Roblox picks Animation1 / Animation2 by Weight every time the idle loop ends
    local function PatchIdle(folder, idle, idle2)
        local a1 = folder:FindFirstChild("Animation1")
        local a2 = folder:FindFirstChild("Animation2")
        if not (a1 and a1:IsA("Animation")) then
            a1 = Instance.new("Animation")
            a1.Name = "Animation1"
            a1.Parent = folder
            if backup then table.insert(backup.created, a1) end
        end
        if not (a2 and a2:IsA("Animation")) then
            a2 = Instance.new("Animation")
            a2.Name = "Animation2"
            a2.Parent = folder
            if backup then table.insert(backup.created, a2) end
        end

        a1.AnimationId = Rbx(idle)
        SetWeight(a1, 9)
        if HasId(idle2) then
            a2.AnimationId = Rbx(idle2)
            SetWeight(a2, 1)
        else
            a2.AnimationId = Rbx(idle)
            SetWeight(a2, 0)   -- weight 0 = never picked
        end

        for _, c in ipairs(folder:GetChildren()) do
            if c:IsA("Animation") and c ~= a1 and c ~= a2 then
                c.AnimationId = Rbx(idle)
                SetWeight(c, 0)
            end
        end
    end

    local function PatchSimple(folder, folderName, animId)
        local found = false
        for _, c in ipairs(folder:GetChildren()) do
            if c:IsA("Animation") then
                c.AnimationId = Rbx(animId)
                found = true
            end
        end
        if not found then
            local a = Instance.new("Animation")
            a.Name = ANIM_NAME[folderName] or (folderName .. "Anim")
            a.AnimationId = Rbx(animId)
            a.Parent = folder
            if backup then table.insert(backup.created, a) end
        end
    end

    local function Revert()
        if not backup then return end
        for _, e in ipairs(backup.ids) do
            if e.obj and e.obj.Parent then pcall(function() e.obj.AnimationId = e.id end) end
        end
        for _, e in ipairs(backup.weights) do
            if e.obj and e.obj.Parent then pcall(function() e.obj.Value = e.val end) end
        end
        for _, inst in ipairs(backup.created) do
            pcall(function() inst:Destroy() end)
        end
        backup.created = {}
    end

    local function Patch(animScript, d)
        Ensure(animScript)
        Revert()
        local mapping = {
            idle = d.idle, walk = d.walk, run = d.run or d.walk,
            jump = d.jump, fall = d.fall, climb = d.climb, swim = d.swim,
        }
        for _, name in ipairs(FOLDERS) do
            local folder = animScript:FindFirstChild(name)
            local id = mapping[name]
            if folder and HasId(id) then
                if name == "idle" then
                    PatchIdle(folder, id, d.idle2)
                else
                    PatchSimple(folder, name, id)
                end
            end
        end
    end

    -- Switching Animate off and on again makes it read the new ids.
    -- It is always switched back on (never leaves the character frozen).
    local function Reload(animScript, animator, fn)
        reloadGen += 1
        local gen = reloadGen
        animScript.Disabled = true
        for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
            pcall(function() track:Stop(0) end)
        end
        pcall(fn)
        task.delay(0.05, function()
            if gen == reloadGen and animScript.Parent then
                animScript.Disabled = false
            end
        end)
    end

    local function Signature(d)
        local parts = {}
        for _, k in ipairs(SLOT_KEYS) do parts[#parts + 1] = k .. "=" .. tostring(d[k]) end
        return table.concat(parts, "|")
    end

    -- returns: "applied" / "restored" / "same" / "idle" / "r6" / "noanim" / "nochar"
    local function Resolve()
        local char = LocalPlayer.Character
        local hum  = char and char:FindFirstChildOfClass("Humanoid")
        if not hum then return "nochar" end
        if hum.RigType == Enum.HumanoidRigType.R6 then return "r6" end
        local animScript = char:FindFirstChild("Animate")
        local animator   = hum:FindFirstChildOfClass("Animator")
        if not animScript or not animator then return "noanim" end

        local eff = Effective()
        if next(eff) then
            local sig = Signature(eff)
            if sig == lastSig and lastScript == animScript then return "same" end
            lastSig, lastScript = sig, animScript
            Reload(animScript, animator, function() Patch(animScript, eff) end)
            return "applied"
        end

        lastSig, lastScript = nil, nil
        if backup and backup.script == animScript then
            Reload(animScript, animator, function()
                Revert()
                backup = nil
            end)
            return "restored"
        end
        backup = nil
        return "idle"
    end

    function Anm.Push()
        local ok, r = pcall(Resolve)
        if ok then return r end
        return "error"
    end

    -- after a respawn the new character gets the picked animations again
    table.insert(Conns, LocalPlayer.CharacterAdded:Connect(function(char)
        backup, lastSig, lastScript = nil, nil, nil
        charGen += 1
        local my = charGen
        local hum = char:WaitForChild("Humanoid", 10)
        local a   = char:WaitForChild("Animate", 10)
        if not hum or not a or my ~= charGen then return end
        task.wait(0.5)
        if my ~= charGen or not char.Parent or hum.Health <= 0 or not running then return end
        if next(Effective()) then Anm.Push() end
    end))

    -- gives the normal animations back (the saved pick stays on disk)
    function Anm.Shutdown()
        local b = backup
        if not (b and b.script and b.script.Parent) then return end
        local hum = b.script.Parent:FindFirstChildOfClass("Humanoid")
        local animator = hum and hum:FindFirstChildOfClass("Animator")
        if not animator then return end
        Reload(b.script, animator, function()
            Revert()
            backup = nil
        end)
    end

    function Anm.AutoApply()
        if next(Effective()) then
            task.delay(0.8, function()
                if running then Anm.Push() end
            end)
        end
    end

    function Anm.Reapply()
        if next(Effective()) then Anm.Push() end
    end

    ------------------------------------------------------------
    -- Selecting packs / slots
    ------------------------------------------------------------
    local RefreshAll   -- assigned when the page is built
    Anm.OnRig = function() if RefreshAll then RefreshAll() end end   -- R15 / R6 changed

    local function Announce(r, label)
        if r == "r6" then
            ShowToast("Your character isn't R15. Animations need R15", 3, "err")
        elseif r == "noanim" then
            ShowToast("This game has no default Animate script", 2.5, "warn")
        elseif r == "applied" then
            ShowToast("Applied  " .. label, 1.4, "ok")
        elseif r == "restored" then
            ShowToast("Back to default animations", 1.4, "ok")
        end
    end

    local function ApplySelection(label)
        SaveSel()
        if RefreshAll then RefreshAll() end
        Announce(Anm.Push(), label)
    end

    local function TogglePack(name)
        if sel.pack == name then
            sel.pack = nil
        else
            sel.pack = name
            -- a new pack: every slot follows it again
            for _, k in ipairs(SLOT_KEYS) do
                sel.slots[k], sel.names[k] = nil, nil
            end
        end
        ApplySelection(name)
    end

    local function PickSlot(slot, packName)
        local lk = LINK[slot]
        if sel.names[slot] == packName then   -- tapping the picked one again clears it
            sel.slots[slot], sel.names[slot] = nil, nil
            if lk then sel.slots[lk], sel.names[lk] = nil, nil end
            return ApplySelection(SLOT_LABEL[slot])
        end
        local pd = AnimationPacks[packName]
        local id = pd and pd[slot]
        if not HasId(id) then
            ShowToast(packName .. " has no " .. SLOT_LABEL[slot] .. " animation", 2, "warn")
            return
        end
        sel.slots[slot], sel.names[slot] = tostring(id), packName
        if lk then
            local lid = pd[lk]
            if HasId(lid) then
                sel.slots[lk], sel.names[lk] = tostring(lid), packName
            else
                sel.slots[lk], sel.names[lk] = nil, nil
            end
        end
        ApplySelection(SLOT_LABEL[slot] .. ": " .. packName)
    end

    -- Reset: only gives your original animations back (walk, idle...).
    -- It never touches the animation cards, and the search / list stays as it is.
    local function ResetAll()
        sel.pack = nil
        for _, k in ipairs(SLOT_KEYS) do
            sel.slots[k], sel.names[k] = nil, nil
        end
        pcall(SaveSel)
        local okP, r = pcall(function() return Anm.Push() end)
        if not okP then r = "error" end
        if RefreshAll then pcall(RefreshAll) end
        if Anm.KeepCards then Anm.KeepCards() end
        if r == "idle" or r == "same" then
            ShowToast("Already using your default animations", 1.4, "ok")
        else
            Announce(r, "")
        end
    end

    local function StatusText()
        local n = 0
        for _, k in ipairs(CUSTOM_KEYS) do
            if sel.names[k] then n += 1 end
        end
        if sel.pack and n > 0 then return sel.pack .. " + " .. tostring(n) .. " custom" end
        if sel.pack then return sel.pack end
        if n > 0 then return tostring(n) .. " custom slot" .. (n == 1 and "" or "s") end
        return "Default animations"
    end

    function Anm.Summary()
        return StatusText()
    end

    ------------------------------------------------------------
    -- Roblox store: search animation bundles and import them
    ------------------------------------------------------------
    local ASSET_TYPE_IDS = {
        [48] = "climb", [50] = "fall", [51] = "idle", [52] = "jump",
        [53] = "run",   [54] = "swim", [55] = "walk",
    }
    local DESC_PROP = {
        idle = "IdleAnimation", walk = "WalkAnimation", run = "RunAnimation", jump = "JumpAnimation",
        fall = "FallAnimation", climb = "ClimbAnimation", swim = "SwimAnimation",
    }
    local SIMPLE_FOLDER = { walk = "walk", run = "run", jump = "jump", fall = "fall", climb = "climb", swim = "swim" }

    local function Digits(id)
        if id == nil then return nil end
        local s = tostring(id)
        if s == "" then return nil end
        local d = s:match("%d+")
        if d and d ~= "0" then return d end
        return nil
    end

    -- which animation slot is this item of a bundle?
    local function ClassifyItem(item)
        local n = tonumber(item.AssetType)
        if n and ASSET_TYPE_IDS[n] then return ASSET_TYPE_IDS[n] end

        local lt = string.lower(tostring(item.AssetType or "")):gsub("[%s_%-]", "")
        lt = lt:gsub("animation", "")
        if DESC_PROP[lt] then return lt end
        if lt ~= "" then return nil end   -- a known type that is not an animation slot

        local nm = string.lower(tostring(item.Name or ""))
        for _, k in ipairs({ "swim", "idle", "walk", "run", "jump", "fall", "climb" }) do
            if nm:find(k, 1, true) then return k end
        end
        return nil
    end

    -- main way: build an R15 dummy from a HumanoidDescription and read its Animate script
    local function ReadFromDummy(slots)
        local out = {}
        local dummy
        pcall(function()
            local desc = Instance.new("HumanoidDescription")
            for slot, id in pairs(slots) do
                local prop = DESC_PROP[slot]
                if prop then desc[prop] = tonumber(id) end
            end
            dummy = Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
            local animate = dummy and dummy:FindFirstChild("Animate")
            if not animate then return end

            if slots.idle then
                local f = animate:FindFirstChild("idle")
                if f then
                    local a1 = f:FindFirstChild("Animation1")
                    local a2 = f:FindFirstChild("Animation2")
                    out.idle  = a1 and Digits(a1.AnimationId) or nil
                    out.idle2 = a2 and Digits(a2.AnimationId) or nil
                    if out.idle2 == out.idle then out.idle2 = nil end
                end
            end

            for slot, folderName in pairs(SIMPLE_FOLDER) do
                if slots[slot] then
                    local f = animate:FindFirstChild(folderName)
                    if f then
                        for _, c in ipairs(f:GetChildren()) do
                            if c:IsA("Animation") then
                                local id = Digits(c.AnimationId)
                                if id then out[slot] = id; break end
                            end
                        end
                    end
                end
            end
        end)
        if dummy then pcall(function() dummy:Destroy() end) end
        return out
    end

    -- fallback: load the asset itself and read the Animation objects inside (data only)
    local function ReadViaObjects(assetId)
        local list = {}
        pcall(function()
            local objs = game:GetObjects("rbxassetid://" .. tostring(assetId))
            if objs and objs[1] then
                local function take(o)
                    if o:IsA("Animation") then
                        local id = Digits(o.AnimationId)
                        if id then list[#list + 1] = { name = o.Name, id = id } end
                    end
                end
                take(objs[1])
                for _, d in ipairs(objs[1]:GetDescendants()) do take(d) end
            end
        end)
        return list
    end

    -- returns data, bundleName   or   nil, reason
    local function ResolveBundle(bundleId)
        local id = tonumber(bundleId)
        if not id then return nil, "bad id" end
        if not AssetSvc then return nil, "AssetService is not available" end

        local okD, details = pcall(function() return AssetSvc:GetBundleDetailsAsync(id) end)
        if not okD then
            task.wait(1.5)
            okD, details = pcall(function() return AssetSvc:GetBundleDetailsAsync(id) end)
        end
        if not okD or type(details) ~= "table" or type(details.Items) ~= "table" then
            return nil, "bundle not found"
        end

        local slots = {}
        for _, item in ipairs(details.Items) do
            local slot = ClassifyItem(item)
            if slot and not slots[slot] then slots[slot] = item.Id end
        end
        if not next(slots) then return nil, "not an animation bundle" end

        local data = ReadFromDummy(slots)

        for slot, assetId in pairs(slots) do
            if not data[slot] then
                local found = ReadViaObjects(assetId)
                if slot == "idle" then
                    for _, f in ipairs(found) do
                        if f.name == "Animation1" and not data.idle then data.idle = f.id end
                        if f.name == "Animation2" and not data.idle2 then data.idle2 = f.id end
                    end
                    if not data.idle and found[1] then data.idle = found[1].id end
                elseif found[1] then
                    data[slot] = found[1].id
                end
            end
        end

        if not data.idle and data.idle2 then data.idle, data.idle2 = data.idle2, nil end
        for k, v in pairs(data) do
            if not HasId(v) then data[k] = nil end
        end
        if not next(data) then return nil, "no animations found" end

        return data, tostring(details.Name or "")
    end

    -- imports a bundle and registers it. returns packName   or   nil, reason
    local function ImportBundle(bundleId, nameHint)
        local data, second = ResolveBundle(bundleId)
        if not data then return nil, second end

        local key  = tostring(bundleId)
        local base = (second ~= "" and second) or nameHint or ("Bundle " .. key)
        base = base:gsub("^%s+", ""):gsub("%s+$", "")
        if base == "" then base = "Bundle " .. key end

        if AnimationPacks[base] and not UGCStore[base] then
            base = base .. " (Store)"   -- same name as a built-in pack
        end
        if UGCStore[base] and tostring(UGCStore[base].bundleId) ~= key then
            base = base .. " #" .. key:sub(-4)   -- same name, different bundle
        end

        UGCStore[base] = { bundleId = tonumber(bundleId) or bundleId, data = data, t = os.time() }
        WriteSaved(UGC_FILE, UGCStore)
        RegisterPack(base, data)
        return base
    end

    ------------------------------------------------------------
    -- Roblox catalog: browse / search animation bundles
    ------------------------------------------------------------
    local function OpenCatalog(keyword, sortName)
        if not AvatarSvc then return nil, "Roblox catalog search isn't available here" end

        local okP, params = pcall(function() return CatalogSearchParams.new() end)
        if not okP or not params then return nil, "Roblox catalog search isn't available here" end
        pcall(function() params.SearchKeyword  = keyword or "" end)
        pcall(function() params.BundleTypes    = { Enum.BundleType.Animations } end)
        pcall(function() params.IncludeOffSale = true end)
        pcall(function() params.Limit          = 30 end)
        pcall(function() params.SortType       = Enum.CatalogSortType[sortName or "Relevance"] end)

        local okS, pages = pcall(function() return AvatarSvc:SearchCatalog(params) end)
        if not okS or not pages then
            task.wait(1.5)   -- most likely a rate limit: try once more
            okS, pages = pcall(function() return AvatarSvc:SearchCatalog(params) end)
        end
        if not okS or not pages then return nil, "Search failed, try again" end
        return pages
    end

    local function PageEntries(pages)
        local out = {}
        local okC, page = pcall(function() return pages:GetCurrentPage() end)
        if okC and type(page) == "table" then
            for _, e in ipairs(page) do
                if type(e) == "table" and e.Id then
                    out[#out + 1] = { Id = e.Id, Name = tostring(e.Name or ("Bundle " .. tostring(e.Id))) }
                end
            end
        end
        return out
    end

    local function Shuffle(t)
        for i = #t, 2, -1 do
            local j = math.random(1, i)
            t[i], t[j] = t[j], t[i]
        end
        return t
    end

    -- "123456" or a link with /bundles/123456
    local function ParsePasted(text)
        local id = text:match("bundles/(%d+)")
        if not id and text:match("^%d+$") and #text >= 5 then id = text end
        return id
    end

    local function Trim(s)
        return (s:gsub("^%s+", ""):gsub("%s+$", ""))
    end

    local function IdStr(entry)
        return ToId(tonumber(entry.Id) or 0)
    end

    local function BundleOf(packName)
        local rec = packName and UGCStore[packName]
        if rec and rec.bundleId then return ToId(tonumber(rec.bundleId) or 0) end
        return nil
    end

    local function FindImported(bundleId)
        local want = ToId(tonumber(bundleId) or 0)
        for name, rec in pairs(UGCStore) do
            if rec.bundleId and ToId(tonumber(rec.bundleId) or 0) == want then return name end
        end
        return nil
    end

    ------------------------------------------------------------
    -- Interface: header button (Reset) and the page itself
    ------------------------------------------------------------
    function Anm.BuildHeader(HeaderRow, PADX)
        local b = New("TextButton", {
            Text = "", AutoButtonColor = false, BackgroundColor3 = C.RED, BorderSizePixel = 0, Visible = false,
            AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -PADX, 0, 5),
            Size = UDim2.fromOffset(MOB and 78 or 110, MOB and 28 or 34),
        }, HeaderRow)
        Corner(b, 10)
        Label({
            Text = "Reset", Font = Enum.Font.GothamBold, TextSize = MOB and 12 or 14,
            TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1),
        }, b)
        HoverTint(b, C.RED, C.RED_HOVER)
        b.MouseButton1Click:Connect(ResetAll)
        UI.AnimReset = b
    end

    function Anm.BuildPage(Content, PADX)
        local ACTIVE_BG = Color3.fromRGB(22, 52, 42)
        local chipH  = MOB and 26 or 30
        local hintH  = 16
        local topOff = chipH + 4 + hintH + 4
        local PAGE_N = MOB and 18 or 30

        local target, favMode = "pack", false
        local entries, seen = {}, {}      -- what the catalog returned
        local shown = entries             -- what the grid shows (entries, or the favorites list)
        local cards = {}                  -- cards on screen
        local renderN = 0
        local pages, finished, loading = nil, false, false
        local failMsg = nil
        local browseGen, debounceGen, fillTok = 0, 0, 0
        local curQ, lastRaw = "", nil
        local busy = {}

        local Page = New("Frame", {
            Name = "AnimPage", Position = UDim2.new(0, PADX, 0, GRID_Y),
            Size = UDim2.new(1, -PADX * 2, 1, -(GRID_Y + FOOT_H + 2)),
            BackgroundTransparency = 1, Visible = false,
        }, Content)
        UI.AnimPage = Page

        -- chips: what the next tap changes (+ favorites filter) -------------
        local ChipBar = New("ScrollingFrame", {
            Size = UDim2.new(1, 0, 0, chipH + 4), BackgroundTransparency = 1, BorderSizePixel = 0,
            ScrollBarThickness = 0, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.X,
            ScrollingDirection = Enum.ScrollingDirection.X,
        }, Page)
        New("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6),
            VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
        }, ChipBar)

        local chips = {}
        local function MakeChip(key, text, order)
            local b = New("TextButton", {
                LayoutOrder = order, Text = text, Font = Enum.Font.GothamBold, TextSize = MOB and 11 or 12,
                TextColor3 = C.SUB, BackgroundColor3 = C.PANEL, BorderSizePixel = 0, AutoButtonColor = false,
                AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, chipH),
            }, ChipBar)
            Corner(b, 9)
            Stroke(b, C.STROKE, 1, 0.45)
            New("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }, b)
            local dot = New("Frame", {   -- this slot has its own animation
                AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 9, 0, 3),
                Size = UDim2.fromOffset(6, 6), BackgroundColor3 = C.GREEN, BorderSizePixel = 0, Visible = false,
            }, b)
            Corner(dot, "full")
            chips[key] = { btn = b, dot = dot }
        end
        for i, def in ipairs(CHIPS) do MakeChip(def[1], def[2], i) end
        MakeChip("fav", "Favorites", 0)

        local Hint = Label({
            Position = UDim2.new(0, 2, 0, chipH + 4), Size = UDim2.new(1, -4, 0, hintH),
            TextSize = MOB and 10 or 11, TextColor3 = C.MUTED, TextTruncate = Enum.TextTruncate.AtEnd, Text = "",
        }, Page)

        -- grid of animation cards (same look as the emotes) -------------------
        local sz = SIZES[Settings.cardSize] or SIZES.medium
        local Grid = New("ScrollingFrame", {
            Name = "AnimGrid", Position = UDim2.new(0, 0, 0, topOff), Size = UDim2.new(1, 0, 1, -topOff),
            BackgroundTransparency = 1, BorderSizePixel = 0,
            CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
            ScrollingDirection = Enum.ScrollingDirection.Y,
            ScrollBarThickness = 4, ScrollBarImageColor3 = C.ACCENT, ScrollBarImageTransparency = 0.15,
        }, Page)
        local GridLayout = New("UIGridLayout", {
            CellSize = UDim2.fromOffset(sz.w, sz.h), CellPadding = UDim2.fromOffset(MOB and 8 or 9, MOB and 8 or 9),
            SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Center,
        }, Grid)
        New("UIPadding", { PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 8) }, Grid)

        local Msg = Label({
            Position = UDim2.new(0, 0, 0, topOff), Size = UDim2.new(1, 0, 1, -topOff),
            Font = Enum.Font.GothamMedium, TextSize = MOB and 13 or 14, TextColor3 = C.SUB,
            TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center,
            TextWrapped = true, Text = "", Visible = false,
        }, Page)

        local ShowAll = New("TextButton", {
            Text = "Show all animations", Font = Enum.Font.GothamBold, TextSize = MOB and 12 or 13,
            TextColor3 = C.TEXT, BackgroundColor3 = C.ACCENT, BorderSizePixel = 0, AutoButtonColor = false,
            AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0.5, MOB and 30 or 36),
            Size = UDim2.fromOffset(MOB and 150 or 170, MOB and 28 or 32), Visible = false,
        }, Page)
        Corner(ShowAll, 10)

        local function IsActive(entry)
            local b
            if target == "pack" then b = BundleOf(sel.pack) else b = BundleOf(sel.names[target]) end
            return b ~= nil and b == IdStr(entry)
        end

        local function PaintCard(card)
            local active = IsActive(card.entry)
            local fav = Favs[IdStr(card.entry)] ~= nil
            if active then
                card.btn.BackgroundColor3 = ACTIVE_BG
            elseif fav then
                card.btn.BackgroundColor3 = card.hover and C.CARD_FAV_H or C.CARD_FAV
            else
                card.btn.BackgroundColor3 = card.hover and C.CARD_HOVER or C.CARD
            end
            card.stroke.Color        = active and C.GREEN or (fav and C.GOLD or C.STROKE)
            card.stroke.Transparency = active and 0.1 or (fav and 0.45 or 0.55)
            card.star.TextColor3     = fav and C.GOLD or C.SUB
            card.nameLbl.TextColor3  = active and C.GREEN or Color3.fromRGB(214, 214, 230)
        end

        local function UpdateMsg()
            ShowAll.Visible = favMode and #shown == 0
            if #shown > 0 then
                Msg.Visible = false
                return
            end
            Msg.Visible = true
            if loading then
                Msg.Text = "Loading animations..."
            elseif favMode then
                Msg.Text = (curQ ~= "") and "No favorites match your search" or "No favorites yet.\nTap the star on any animation to save it here."
            elseif failMsg then
                Msg.Text = failMsg
            else
                Msg.Text = "No animations found"
            end
        end

        RefreshAll = function()
            for key, chip in pairs(chips) do
                if key == "fav" then
                    chip.btn.BackgroundColor3 = favMode and C.CARD_FAV or C.PANEL
                    chip.btn.TextColor3 = favMode and C.GOLD or C.SUB
                    chip.dot.Visible = false
                else
                    local on = key == target
                    chip.btn.BackgroundColor3 = on and C.ACCENT or C.PANEL
                    chip.btn.TextColor3 = on and C.TEXT or C.SUB
                    chip.dot.Visible = key ~= "pack" and sel.names[key] ~= nil
                end
            end
            if Rig.r6 then
                Hint.Text = "Your character isn't R15, so animations are off"
                Hint.TextColor3 = C.GOLD
            else
                Hint.TextColor3 = C.MUTED
                if target == "pack" then
                    Hint.Text = "Tap an animation to use it. Tap it again to go back to default."
                else
                    Hint.Text = "Only the " .. SLOT_LABEL[target] .. " animation changes. Tap the picked one again to clear it."
                end
            end
            for _, card in ipairs(cards) do PaintCard(card) end
            if currentTab == "anim" and UI.Result then UI.Result.Text = StatusText() end
        end

        -- cards ---------------------------------------------------------
        local function UseEntry(entry)
            local key = IdStr(entry)
            if busy[key] then return end
            if Rig.Get() == "R6" then
                ShowToast("Your character isn't R15. Animations need R15", 3, "err")
                return
            end
            local name = FindImported(entry.Id)
            if name then
                if target == "pack" then TogglePack(name) else PickSlot(target, name) end
                return
            end
            busy[key] = true
            ShowToast("Loading  " .. entry.Name, 1.5)
            task.spawn(function()
                local okI, newName, err = pcall(ImportBundle, entry.Id, entry.Name)
                busy[key] = nil
                if not running then return end
                if not okI or not newName then
                    local why = (okI and err) and (": " .. tostring(err)) or ""
                    ShowToast("Could not load that animation" .. why, 2.5, "err")
                    return
                end
                if target == "pack" then TogglePack(newName) else PickSlot(target, newName) end
            end)
        end

        local function BuildFavList()
            local list = {}
            for idStr, name in pairs(Favs) do
                local idNum = tonumber(idStr)
                if idNum and type(name) == "string" and (curQ == "" or name:lower():find(curQ, 1, true)) then
                    list[#list + 1] = { Id = idNum, Name = name }
                end
            end
            table.sort(list, function(a, b) return a.Name:lower() < b.Name:lower() end)
            return list
        end

        local function ToggleFav(card)
            local k = IdStr(card.entry)
            if Favs[k] then Favs[k] = nil else Favs[k] = card.entry.Name end
            SaveFavs()
            PaintCard(card)
            if favMode then
                shown = BuildFavList()
                Anm.Rebuild()
            end
        end

        local function MakeCard(entry, order)
            local s = SIZES[Settings.cardSize] or SIZES.medium
            local STAR = MOB and 20 or 24
            local card = { entry = entry, hover = false }

            local btn = New("TextButton", {
                Name = IdStr(entry), Text = "", AutoButtonColor = false, BackgroundColor3 = C.CARD,
                BorderSizePixel = 0, LayoutOrder = order,
            }, Grid)
            Corner(btn, MOB and 10 or 12)
            card.btn = btn
            card.stroke = Stroke(btn, C.STROKE, 1, 0.55)

            card.img = New("ImageLabel", {
                BackgroundColor3 = C.THUMB, BackgroundTransparency = 0, BorderSizePixel = 0,
                Image = "rbxthumb://type=BundleThumbnail&id=" .. IdStr(entry) .. "&w=150&h=150",
                ScaleType = Enum.ScaleType.Fit,
                AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, MOB and 7 or 9),
                Size = UDim2.fromOffset(s.img, s.img),
            }, btn)
            Corner(card.img, 10)

            card.nameLbl = Label({
                Text = entry.Name, Font = Enum.Font.GothamMedium, TextSize = MOB and 11 or 12,
                TextColor3 = Color3.fromRGB(214, 214, 230),
                TextXAlignment = Enum.TextXAlignment.Center, TextYAlignment = Enum.TextYAlignment.Center,
                TextWrapped = true, TextTruncate = Enum.TextTruncate.AtEnd,
                AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -5),
                Size = UDim2.new(1, -10, 0, MOB and 28 or 32),
            }, btn)

            card.star = New("TextButton", {
                Text = "\u{2605}", Font = Enum.Font.GothamBold, TextSize = MOB and 13 or 15, TextColor3 = C.SUB,
                BackgroundColor3 = C.DARK, BackgroundTransparency = 0.45,
                BorderSizePixel = 0, AutoButtonColor = false,
                AnchorPoint = Vector2.new(1, 0), Size = UDim2.fromOffset(STAR, STAR),
                Position = UDim2.new(1, -4, 0, 4),
            }, btn)
            Corner(card.star, "full")

            btn.MouseEnter:Connect(function() card.hover = true; PaintCard(card) end)
            btn.MouseLeave:Connect(function() card.hover = false; PaintCard(card) end)
            btn.MouseButton1Click:Connect(function() UseEntry(card.entry) end)
            card.star.MouseButton1Click:Connect(function() ToggleFav(card) end)
            return card
        end

        -- cards are created a few per frame so the window never hitches
        local function ClearCards()
            fillTok += 1
            for _, c in ipairs(cards) do pcall(function() c.btn:Destroy() end) end
            cards = {}
            renderN = 0
        end

        local function Fill(upTo)
            local my = fillTok
            task.spawn(function()
                local made = 0
                while running and my == fillTok and renderN < math.min(upTo, #shown) do
                    renderN += 1
                    local card = MakeCard(shown[renderN], renderN)
                    cards[#cards + 1] = card
                    PaintCard(card)
                    made += 1
                    if made % 6 == 0 then task.wait() end
                end
            end)
        end

        function Anm.Rebuild()
            ClearCards()
            Fill(PAGE_N)
            UpdateMsg()
            Grid.CanvasPosition = Vector2.new(0, 0)
        end

        -- safety net: after Reset the cards must still be on screen
        local function CheckCards()
            if not running then return end
            Grid.Visible = true
            if #shown > 0 and #cards == 0 and not loading then
                Fill(PAGE_N)
            else
                for _, c in ipairs(cards) do
                    if c.btn and c.btn.Parent ~= Grid then c.btn.Parent = Grid end
                    if c.btn then c.btn.Visible = true end
                end
            end
            UpdateMsg()
        end
        function Anm.KeepCards()
            task.defer(CheckCards)
            task.delay(0.4, CheckCards)
        end

        -- catalog loading --------------------------------------------------
        local FetchMore
        local browseShuffle, browsedFor = true, nil

        local function MaybeMore()
            if not running or not Page.Visible then return end
            local nearEnd = Grid.CanvasPosition.Y + Grid.AbsoluteWindowSize.Y >= Grid.AbsoluteCanvasSize.Y - 240
            if not nearEnd then return end
            if renderN < #shown then
                Fill(renderN + PAGE_N)
            elseif not favMode then
                FetchMore()
            end
        end

        local function Absorb(list)
            if browseShuffle then Shuffle(list) end
            for _, e in ipairs(list) do
                local k = IdStr(e)
                if not seen[k] then
                    seen[k] = true
                    entries[#entries + 1] = e
                end
            end
        end

        local function StartBrowse(keyword)
            browseGen += 1
            local my = browseGen
            entries, seen = {}, {}
            if not favMode then shown = entries end
            pages, finished, loading, failMsg = nil, false, true, nil
            browseShuffle = (keyword == "")
            browsedFor = keyword
            if not favMode then Anm.Rebuild() end

            task.spawn(function()
                -- empty search = browse: a random sort order, and sometimes a few pages in
                local sort = "Relevance"
                if keyword == "" then
                    sort = ({ "Relevance", "Bestselling", "RecentlyCreated" })[math.random(1, 3)]
                end
                local pg, err = OpenCatalog(keyword, sort)
                if my ~= browseGen or not running then return end
                local first = pg and PageEntries(pg) or {}
                if keyword == "" and #first == 0 then
                    pg, err = OpenCatalog("animation", "Relevance")
                    if my ~= browseGen or not running then return end
                    first = pg and PageEntries(pg) or {}
                end
                if pg and keyword == "" then
                    for _ = 1, math.random(0, 2) do
                        local okF, fin = pcall(function() return pg.IsFinished end)
                        if okF and fin then break end
                        if not pcall(function() pg:AdvanceToNextPageAsync() end) then break end
                        if my ~= browseGen or not running then return end
                        local more = PageEntries(pg)
                        if #more > 0 then first = more end
                    end
                end

                if not pg then failMsg = err end
                pages = pg
                Absorb(first)
                local okF2, fin2 = false, false
                if pg then okF2, fin2 = pcall(function() return pg.IsFinished end) end
                finished = (not pg) or (okF2 and fin2) or false
                loading = false
                if not favMode then
                    Fill(PAGE_N)
                    UpdateMsg()
                end
                task.delay(0.3, MaybeMore)
            end)
        end

        FetchMore = function()
            if loading or finished or not pages or favMode then return end
            loading = true
            local my, pg = browseGen, pages
            task.spawn(function()
                local okF, fin = pcall(function() return pg.IsFinished end)
                local okA = (not (okF and fin)) and pcall(function() pg:AdvanceToNextPageAsync() end)
                if my ~= browseGen or not running then return end
                if okA then Absorb(PageEntries(pg)) end
                local okF2, fin2 = pcall(function() return pg.IsFinished end)
                finished = (not okA) or (okF2 and fin2) or false
                loading = false
                if not favMode then
                    Fill(renderN + PAGE_N)
                    UpdateMsg()
                end
                task.delay(0.3, MaybeMore)
            end)
        end

        local function LoadPasted(id)
            browseGen += 1
            entries, seen = { { Id = tonumber(id), Name = "Bundle " .. id } }, {}
            pages, finished, loading, failMsg = nil, true, false, nil
            browsedFor = id
            if not favMode then
                shown = entries
                Anm.Rebuild()
            end
        end

        -- called by ApplyFilter every time the search text (or the tab) changes
        function Anm.Filter()
            local raw = Trim(UI.Search.Text)
            curQ = raw:lower()
            if raw == lastRaw then return end
            lastRaw = raw
            debounceGen += 1
            local my = debounceGen

            if favMode then
                shown = BuildFavList()
                Anm.Rebuild()
                return
            end
            local pasted = ParsePasted(raw)
            if pasted then
                LoadPasted(pasted)
            elseif raw == "" then
                StartBrowse("")
            elseif #raw >= 2 then
                -- a moment after typing stops, the catalog is searched
                task.delay(0.7, function()
                    if running and my == debounceGen and currentTab == "anim" and Trim(UI.Search.Text) == raw then
                        StartBrowse(raw)
                    end
                end)
            end
        end

        -- Enter in the search box: search right now
        Anm.StoreSearch = function()
            if favMode then return end
            local raw = Trim(UI.Search.Text)
            lastRaw = raw
            debounceGen += 1
            local pasted = ParsePasted(raw)
            if pasted then LoadPasted(pasted) else StartBrowse(raw) end
        end

        -- opening the tab again retries a search that failed
        function Anm.OnEnter()
            if failMsg and not loading and not favMode then lastRaw = nil end
            RefreshAll()
        end

        -- card size setting
        function Anm.OnSize()
            local s = SIZES[Settings.cardSize] or SIZES.medium
            GridLayout.CellSize = UDim2.fromOffset(s.w, s.h)
            for _, c in ipairs(cards) do c.img.Size = UDim2.fromOffset(s.img, s.img) end
        end

        for key, chip in pairs(chips) do
            if key ~= "fav" then
                chip.btn.MouseButton1Click:Connect(function()
                    target = key
                    RefreshAll()
                end)
            end
        end

        local function SetFavMode(on)
            if favMode == on then return end
            favMode = on
            if favMode then
                shown = BuildFavList()
            else
                shown = entries
            end
            RefreshAll()
            Anm.Rebuild()
            if not favMode then
                local raw = Trim(UI.Search.Text)
                if browsedFor ~= raw then
                    local pasted = ParsePasted(raw)
                    if pasted then LoadPasted(pasted) else StartBrowse(raw) end
                end
            end
        end
        chips.fav.btn.MouseButton1Click:Connect(function() SetFavMode(not favMode) end)
        ShowAll.MouseButton1Click:Connect(function() SetFavMode(false) end)

        Grid:GetPropertyChangedSignal("CanvasPosition"):Connect(MaybeMore)

        RefreshAll()
    end
end
Anm.Install()


----------------------------------------------------------------
-- Interface: sidebar
----------------------------------------------------------------
local function NavButton(parent, key, text, pos, withCount)
    local b = New("TextButton", {
        Name = key, Text = "", AutoButtonColor = false,
        BackgroundColor3 = C.ACCENT, BackgroundTransparency = 1, BorderSizePixel = 0,
        Position = pos, Size = UDim2.new(1, -20, 0, NAV_H),
    }, parent)
    Corner(b, MOB and 8 or 10)

    local bar = New("Frame", {
        AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, -2, 0.5, 0),
        Size = UDim2.fromOffset(4, MOB and 14 or 18), BackgroundColor3 = C.ACCENT,
        BackgroundTransparency = 1, BorderSizePixel = 0,
    }, b)
    Corner(bar, "full")

    local lbl = Label({
        Text = text, Font = Enum.Font.GothamMedium, TextSize = MOB and 13 or 14, TextColor3 = C.SUB,
        Position = UDim2.new(0, MOB and 12 or 16, 0, 0), Size = UDim2.new(1, -(MOB and 52 or 70), 1, 0),
    }, b)

    local cnt
    if withCount then
        cnt = Label({
            Text = "0", Font = Enum.Font.GothamBold, TextSize = MOB and 10 or 11, TextColor3 = C.MUTED,
            TextXAlignment = Enum.TextXAlignment.Right,
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0),
            Size = UDim2.fromOffset(44, 16),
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
    local NPH = MOB and 84 or 104   -- now playing card height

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
    local LS = MOB and 32 or 38
    local tx = MOB and 52 or 64
    local Logo = New("Frame", {
        Position = UDim2.new(0, MOB and 12 or 16, 0, MOB and 10 or 16), Size = UDim2.fromOffset(LS, LS),
        BackgroundColor3 = C.TEXT, BorderSizePixel = 0,
    }, Sidebar)
    Corner(Logo, MOB and 9 or 11)
    Gradient(Logo, C.ACCENT, C.ACCENT2, 45)
    Label({
        Text = "C", Font = Enum.Font.GothamBold, TextSize = MOB and 18 or 22,
        TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1),
    }, Logo)
    Label({
        Text = "Cryptic", Font = Enum.Font.GothamBold, TextSize = MOB and 15 or 18,
        Position = UDim2.new(0, tx, 0, MOB and 9 or 15), Size = UDim2.new(1, -(tx + 8), 0, 22),
    }, Sidebar)
    Label({
        Text = "EMOTES", Font = Enum.Font.GothamMedium, TextSize = MOB and 10 or 11, TextColor3 = C.SUB,
        Position = UDim2.new(0, tx, 0, MOB and 28 or 36), Size = UDim2.new(1, -(tx + 8), 0, 14),
    }, Sidebar)

    -- Navigation
    Label({
        Text = "EMOTES", Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = C.MUTED,
        Position = UDim2.new(0, 20, 0, MOB and 50 or 78), Size = UDim2.new(1, -40, 0, 14),
    }, Sidebar)
    NavButton(Sidebar, "all",      "All",       UDim2.new(0, 10, 0, NAV_Y0),                 true)
    NavButton(Sidebar, "fav",      "Favorites", UDim2.new(0, 10, 0, NAV_Y0 + NAV_STEP),      true)
    NavButton(Sidebar, "pop",      "Popular",   UDim2.new(0, 10, 0, NAV_Y0 + NAV_STEP * 2),  true)
    NavButton(Sidebar, "recent",   "Recent",    UDim2.new(0, 10, 0, NAV_Y0 + NAV_STEP * 3),  true)

    -- divider: emotes above, animations below
    local SEP_Y = NAV_Y0 + NAV_STEP * 3 + NAV_H + 6
    New("Frame", {
        Position = UDim2.new(0, 20, 0, SEP_Y), Size = UDim2.new(1, -40, 0, 1),
        BackgroundColor3 = C.STROKE, BackgroundTransparency = 0.35, BorderSizePixel = 0,
    }, Sidebar)
    Label({
        Text = "ANIMATIONS", Font = Enum.Font.GothamBold, TextSize = 10, TextColor3 = C.MUTED,
        Position = UDim2.new(0, 20, 0, SEP_Y + (MOB and 5 or 7)), Size = UDim2.new(1, -40, 0, 14),
    }, Sidebar)
    NavButton(Sidebar, "anim",     "Animations", UDim2.new(0, 10, 0, NAV_ANIM_Y), false)
    NavButton(Sidebar, "settings", "Settings",  UDim2.new(0, 10, 1, -(NPH + 12 + NAV_H + 8)), false)

    -- Now playing card
    local NPc = New("Frame", {
        Name = "NowPlaying", Position = UDim2.new(0, 10, 1, -(NPH + 12)), Size = UDim2.new(1, -20, 0, NPH),
        BackgroundColor3 = C.PANEL, BorderSizePixel = 0,
    }, Sidebar)
    Corner(NPc, MOB and 10 or 12)
    Stroke(NPc, C.STROKE, 1, 0.5)

    local TS = MOB and 30 or 40
    local nx = MOB and 46 or 60
    local thumb = New("ImageLabel", {
        Position = UDim2.fromOffset(MOB and 8 or 10, MOB and 8 or 10), Size = UDim2.fromOffset(TS, TS),
        BackgroundColor3 = C.THUMB, BorderSizePixel = 0, Image = "", ScaleType = Enum.ScaleType.Fit,
    }, NPc)
    Corner(thumb, 9)
    local state = Label({
        Text = "IDLE", Font = Enum.Font.GothamBold, TextSize = MOB and 9 or 10, TextColor3 = C.MUTED,
        Position = UDim2.new(0, nx, 0, MOB and 8 or 12), Size = UDim2.new(1, -(nx + 8), 0, 12),
    }, NPc)
    local name = Label({
        Text = "Nothing playing", Font = Enum.Font.GothamBold, TextSize = MOB and 12 or 13,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.new(0, nx, 0, MOB and 21 or 26), Size = UDim2.new(1, -(nx + 8), 0, 18),
    }, NPc)
    local stop = New("TextButton", {
        Text = "Stop", Font = Enum.Font.GothamBold, TextSize = MOB and 12 or 13, TextColor3 = C.SUB,
        BackgroundColor3 = C.CARD, BorderSizePixel = 0, AutoButtonColor = false,
        Position = UDim2.new(0, 8, 1, MOB and -34 or -42), Size = UDim2.new(1, -16, 0, MOB and 26 or 32),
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
    local ROW_H = MOB and 54 or 62
    local Page = New("ScrollingFrame", {
        Name = "SettingsPage", Position = UDim2.new(0, MOB and 12 or 16, 0, TOP_H + 4),
        Size = UDim2.new(1, -(MOB and 24 or 32), 1, -(TOP_H + 4 + FOOT_H + 6)),
        BackgroundTransparency = 1, BorderSizePixel = 0, Visible = false,
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 3, ScrollBarImageColor3 = C.ACCENT,
    }, Content)
    UI.SettingsPage = Page
    New("UIListLayout", { Padding = UDim.new(0, MOB and 6 or 8), SortOrder = Enum.SortOrder.LayoutOrder }, Page)
    New("UIPadding", { PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 10) }, Page)

    local function Section(order, text)
        Label({
            LayoutOrder = order, Text = text, Font = Enum.Font.GothamBold, TextSize = 10,
            TextColor3 = C.MUTED, Size = UDim2.new(1, 0, 0, MOB and 18 or 22),
            TextYAlignment = Enum.TextYAlignment.Bottom,
        }, Page)
    end

    local function Row(order, title, sub, textWidth)
        local row = New("Frame", {
            LayoutOrder = order, Size = UDim2.new(1, 0, 0, ROW_H),
            BackgroundColor3 = C.PANEL, BorderSizePixel = 0,
        }, Page)
        Corner(row, MOB and 10 or 12)
        Stroke(row, C.STROKE, 1, 0.55)
        Label({
            Text = title, Font = Enum.Font.GothamBold, TextSize = MOB and 13 or 14,
            TextTruncate = Enum.TextTruncate.AtEnd,
            Position = UDim2.new(0, 14, 0, MOB and 8 or 11), Size = UDim2.new(1, -textWidth, 0, 18),
        }, row)
        Label({
            Text = sub, TextSize = MOB and 11 or 12, TextColor3 = C.SUB,
            TextTruncate = Enum.TextTruncate.AtEnd,
            Position = UDim2.new(0, 14, 0, MOB and 28 or 32), Size = UDim2.new(1, -textWidth, 0, 16),
        }, row)
        return row
    end

    local function Toggle(row, key, onChange)
        local t = New("TextButton", {
            Text = "", AutoButtonColor = false, BorderSizePixel = 0,
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -14, 0.5, 0),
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
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -14, 0.5, 0),
            Size = UDim2.fromOffset(MOB and 180 or 190, MOB and 30 or 32), BackgroundColor3 = C.CARD, BorderSizePixel = 0,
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
                BorderSizePixel = 0, AutoButtonColor = false, Size = UDim2.fromOffset(MOB and 56 or 60, MOB and 24 or 26),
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

    -- [-]  1x  [+]
    local function Stepper(row, key, minV, maxV, step, fmt, onChange)
        local wrap = New("Frame", {
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -14, 0.5, 0),
            Size = UDim2.fromOffset(MOB and 132 or 150, 30), BackgroundColor3 = C.CARD, BorderSizePixel = 0,
        }, row)
        Corner(wrap, 9)
        Stroke(wrap, C.STROKE, 1, 0.35)
        local minus = New("TextButton", {
            Text = "-", Font = Enum.Font.GothamBold, TextSize = 20, TextColor3 = C.TEXT,
            BackgroundTransparency = 1, AutoButtonColor = false,
            Position = UDim2.fromOffset(0, 0), Size = UDim2.fromOffset(38, 30),
        }, wrap)
        local plus = New("TextButton", {
            Text = "+", Font = Enum.Font.GothamBold, TextSize = 20, TextColor3 = C.TEXT,
            BackgroundTransparency = 1, AutoButtonColor = false,
            Position = UDim2.new(1, -38, 0, 0), Size = UDim2.fromOffset(38, 30),
        }, wrap)
        local val = Label({
            Text = fmt(Settings[key]), Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = C.ACCENT2,
            TextXAlignment = Enum.TextXAlignment.Center,
            Position = UDim2.fromOffset(38, 0), Size = UDim2.new(1, -76, 1, 0),
        }, wrap)
        local function set(v)
            v = math.clamp(math.floor(v / step + 0.5) * step, minV, maxV)
            Settings[key] = v
            val.Text = fmt(v)
            SaveSettings()
            if onChange then onChange(v) end
        end
        minus.MouseButton1Click:Connect(function() set(Settings[key] - step) end)
        plus.MouseButton1Click:Connect(function() set(Settings[key] + step) end)
    end

    local function Action(row, text, danger, onClick)
        local base = danger and C.RED or C.CARD
        local b = New("TextButton", {
            Text = text, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = C.TEXT,
            BackgroundColor3 = base, BorderSizePixel = 0, AutoButtonColor = false,
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -14, 0.5, 0),
            Size = UDim2.fromOffset(88, 30),
        }, row)
        Corner(b, 9)
        if not danger then Stroke(b, C.STROKE, 1, 0.35) end
        HoverTint(b, base, danger and C.RED_HOVER or C.CARD_HOVER)
        b.MouseButton1Click:Connect(onClick)
    end

    Section(-4, "LINKS")
    Action(Row(-3, "Discord", "discord.gg/QSvQJs7BdP", 130), "Copy", false, function()
        CopyText(DISCORD_LINK, "Discord link")
    end)
    Action(Row(-2, "Main script", "Copy the loadstring to run Cryptic", 130), "Copy", false, function()
        CopyText(MAIN_SCRIPT, "Script")
    end)

    Section(1, "INTERFACE")
    Toggle(Row(2, "Close after playing", "Hide the window when an emote starts", 110), "closeOnPlay")
    Toggle(Row(3, "Popularity badges", "Show #rank in the Popular tab", 110), "showBadges", function()
        for _, c in ipairs(Rendered) do StyleCard(c) end
    end)
    Toggle(Row(4, "Animations", "Smooth hover and window effects", 110), "animations")
    Toggle(Row(5, "Notifications", "Small messages (errors always show)", 110), "notifications")
    Segmented(Row(6, "Card size", "How big the emote cards are", 230), {
        { "small", "Small" }, { "medium", "Medium" }, { "large", "Large" },
    }, Settings.cardSize, function(v)
        Settings.cardSize = v
        SaveSettings()
        ApplyCardSize()
    end)
    Segmented(Row(7, "Window size", "Size of the whole menu", 230), {
        { "small", "Small" }, { "normal", "Normal" }, { "large", "Large" },
    }, Settings.uiScale, function(v)
        Settings.uiScale = v
        SaveSettings()
        if UI.UpdateScale then UI.UpdateScale() end
    end)

    Section(8, "EMOTE")
    Stepper(Row(9, "Speed", "How fast the emote plays", 190), "speed", 0.25, 3, 0.25,
        function(v) return string.format("%gx", v) end,
        function(v)
            if nowTrack then pcall(function() nowTrack:AdjustSpeed(v) end) end
        end)
    Toggle(Row(10, "Loop forever", "Repeat the emote until you stop it", 110), "loop", function(v)
        if v and nowTrack then pcall(function() nowTrack.Looped = true end) end
    end)
    Toggle(Row(11, "Keep playing while moving", "Emote does not stop when you walk or jump", 110), "keepOnMove")

    Section(12, "ANIMATION")
    Toggle(Row(13, "Remember animations", "Re-apply your picked pack next time you run it", 110), "animAuto")

    Section(14, "DATA")
    Action(Row(15, "Recent history", "Forget the emotes you played", 130), "Clear", false, function()
        table.clear(Recent)
        RebuildRecentIndex()
        SaveRecent()
        ApplyFilter()
        ShowToast("Recent history cleared", 1.5, "ok")
    end)
    Action(Row(16, "Unload script", "Remove the menu until you run it again", 130), "Unload", true, function()
        Unload()
    end)

    Label({
        LayoutOrder = 17,
        Text = MOB and "Cryptic Emotes  |  UI v3" or "Cryptic Emotes  |  UI v3  |  Press \",\" anywhere to toggle the menu",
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

    local PADX = MOB and 12 or 16

    -- Top bar ------------------------------------------------------
    local TopBar = New("Frame", { Size = UDim2.new(1, 0, 0, TOP_H), BackgroundTransparency = 1 }, Content)
    MakeDraggable(TopBar, UI.Window)

    local SH = MOB and 32 or 38
    UI.SearchWrap = New("Frame", {
        Position = UDim2.new(0, PADX, 0, (TOP_H - SH) / 2), Size = UDim2.new(1, -(MOB and 62 or 74), 0, SH),
        BackgroundColor3 = C.PANEL, BorderSizePixel = 0,
    }, TopBar)
    Corner(UI.SearchWrap, MOB and 9 or 11)
    local SearchStroke = Stroke(UI.SearchWrap, C.STROKE, 1, 0.3)

    -- magnifier icon (drawn with frames, no image assets needed)
    local ring = New("Frame", {
        Position = UDim2.fromOffset(MOB and 11 or 14, MOB and 9 or 10), Size = UDim2.fromOffset(MOB and 12 or 13, MOB and 12 or 13),
        BackgroundTransparency = 1, BorderSizePixel = 0,
    }, UI.SearchWrap)
    Corner(ring, "full")
    local ringStroke = Stroke(ring, C.SUB, 2, 0)
    local handle = New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(MOB and 23 or 27, MOB and 21 or 23),
        Size = UDim2.fromOffset(2, 6), BackgroundColor3 = C.SUB, BorderSizePixel = 0, Rotation = -45,
    }, UI.SearchWrap)
    Corner(handle, "full")

    UI.Search = New("TextBox", {
        BackgroundTransparency = 1, Text = "", PlaceholderText = "Search emotes...",
        PlaceholderColor3 = C.MUTED, TextColor3 = C.TEXT, ClearTextOnFocus = false,
        Font = Enum.Font.Gotham, TextSize = MOB and 13 or 15, TextXAlignment = Enum.TextXAlignment.Left,
        Position = UDim2.new(0, MOB and 36 or 42, 0, 0), Size = UDim2.new(1, -(MOB and 66 or 80), 1, 0),
    }, UI.SearchWrap)

    local ClearBtn = New("TextButton", {
        Text = "\u{00D7}", Font = Enum.Font.GothamBold, TextSize = 22, TextColor3 = C.SUB,
        BackgroundTransparency = 1, AutoButtonColor = false, Visible = false,
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -4, 0.5, 0),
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
    UI.Search.FocusLost:Connect(function(enter)
        if enter and currentTab == "anim" and Anm.StoreSearch then Anm.StoreSearch(true) end
    end)
    UI.Search:GetPropertyChangedSignal("Text"):Connect(function()
        ClearBtn.Visible = UI.Search.Text ~= ""
        ScheduleFilter()
    end)

    UI.SettingsTitle = Label({
        Text = "Settings", Font = Enum.Font.GothamBold, TextSize = MOB and 18 or 22, Visible = false,
        Position = UDim2.new(0, PADX, 0, 0), Size = UDim2.new(1, -80, 1, 0),
    }, TopBar)

    local CBS = MOB and 30 or 34
    local CloseBtn = New("TextButton", {
        Text = "\u{00D7}", Font = Enum.Font.GothamBold, TextSize = 24, TextColor3 = C.SUB,
        BackgroundColor3 = C.PANEL, BorderSizePixel = 0, AutoButtonColor = false,
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -PADX, 0, (TOP_H - CBS) / 2),
        Size = UDim2.fromOffset(CBS, CBS),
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
        Position = UDim2.new(0, 0, 0, TOP_H), Size = UDim2.new(1, 0, 0, HDR_H), BackgroundTransparency = 1,
    }, Content)
    UI.Title = Label({
        Text = "All Emotes", Font = Enum.Font.GothamBold, TextSize = MOB and 15 or 18,
        Position = UDim2.new(0, MOB and 14 or 18, 0, MOB and 1 or 3), Size = UDim2.new(1, -150, 0, 22),
    }, UI.HeaderRow)
    UI.Result = Label({
        Text = "0 emotes", TextSize = MOB and 11 or 12, TextColor3 = C.SUB,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.new(0, MOB and 14 or 18, 0, MOB and 22 or 27), Size = UDim2.new(1, -150, 0, 14),
    }, UI.HeaderRow)

    UI.RandomBtn = New("TextButton", {
        Text = "", AutoButtonColor = false, BackgroundColor3 = C.TEXT, BorderSizePixel = 0,
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -PADX, 0, MOB and 5 or 5),
        Size = UDim2.fromOffset(MOB and 78 or 110, MOB and 28 or 34),
    }, UI.HeaderRow)
    Corner(UI.RandomBtn, 10)
    Gradient(UI.RandomBtn, C.ACCENT, C.ACCENT2, 30)
    Label({
        Text = "Random", Font = Enum.Font.GothamBold, TextSize = MOB and 12 or 14,
        TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1),
    }, UI.RandomBtn)
    UI.RandomBtn.MouseEnter:Connect(function() Tween(UI.RandomBtn, 0.12, { BackgroundTransparency = 0.18 }) end)
    UI.RandomBtn.MouseLeave:Connect(function() Tween(UI.RandomBtn, 0.12, { BackgroundTransparency = 0 }) end)
    UI.RandomBtn.MouseButton1Click:Connect(function()
        if #Shown == 0 then return end
        local pick = Shown[math.random(1, #Shown)]
        PlayEmote(pick.name, pick.id)
    end)

    Anm.BuildHeader(UI.HeaderRow, PADX)

    -- Emote grid ---------------------------------------------------
    local sz = SIZES[Settings.cardSize] or SIZES.medium
    UI.Scroll = New("ScrollingFrame", {
        Name = "Grid", Position = UDim2.new(0, PADX, 0, GRID_Y), Size = UDim2.new(1, -PADX * 2, 1, -(GRID_Y + FOOT_H + 2)),
        BackgroundTransparency = 1, BorderSizePixel = 0,
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 4, ScrollBarImageColor3 = C.ACCENT, ScrollBarImageTransparency = 0.15,
    }, Content)
    UI.Grid = New("UIGridLayout", {
        CellSize = UDim2.fromOffset(sz.w, sz.h), CellPadding = UDim2.fromOffset(MOB and 8 or 9, MOB and 8 or 9),
        SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Center,
    }, UI.Scroll)
    New("UIPadding", { PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 8) }, UI.Scroll)

    Anm.BuildPage(Content, PADX)

    -- Empty state ----------------------------------------------------
    UI.Empty = New("Frame", {
        Position = UDim2.new(0, PADX, 0, GRID_Y), Size = UDim2.new(1, -PADX * 2, 1, -(GRID_Y + FOOT_H + 2)),
        BackgroundTransparency = 1, Visible = false,
    }, Content)
    New("UIListLayout", {
        FillDirection = Enum.FillDirection.Vertical, Padding = UDim.new(0, MOB and 5 or 8),
        HorizontalAlignment = Enum.HorizontalAlignment.Center,
        VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
    }, UI.Empty)
    local IS = MOB and 48 or 68
    local Icon = New("Frame", {
        LayoutOrder = 1, Size = UDim2.fromOffset(IS, IS), BackgroundColor3 = C.PANEL, BorderSizePixel = 0,
    }, UI.Empty)
    Corner(Icon, "full")
    Stroke(Icon, C.STROKE, 1.5, 0.3)
    UI.EmptyGlyph = Label({
        Font = Enum.Font.GothamBold, TextSize = MOB and 20 or 26, TextColor3 = C.SUB,
        TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1),
    }, Icon)
    UI.EmptyTitle = Label({
        LayoutOrder = 2, Font = Enum.Font.GothamBold, TextSize = MOB and 15 or 18,
        TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.new(1, 0, 0, 22),
    }, UI.Empty)
    UI.EmptySub = Label({
        LayoutOrder = 3, TextSize = MOB and 12 or 13, TextColor3 = C.SUB, TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.new(0, MOB and 260 or 330, 0, 34),
        TextYAlignment = Enum.TextYAlignment.Top,
    }, UI.Empty)
    UI.EmptyBtn = New("TextButton", {
        LayoutOrder = 4, Text = "Browse emotes", Font = Enum.Font.GothamBold, TextSize = 13,
        TextColor3 = C.TEXT, BackgroundColor3 = C.ACCENT, BorderSizePixel = 0,
        AutoButtonColor = false, Size = UDim2.fromOffset(MOB and 130 or 150, MOB and 30 or 36), Visible = false,
    }, UI.Empty)
    Corner(UI.EmptyBtn, 10)
    HoverTint(UI.EmptyBtn, C.ACCENT, Color3.fromRGB(146, 118, 255))
    UI.EmptyBtn.MouseButton1Click:Connect(function() SetTab("all") end)

    -- Footer ---------------------------------------------------------
    local Footer = New("Frame", {
        Position = UDim2.new(0, 0, 1, -FOOT_H), Size = UDim2.new(1, 0, 0, FOOT_H), BackgroundTransparency = 1,
    }, Content)
    New("Frame", {
        Position = UDim2.new(0, PADX, 0, 0), Size = UDim2.new(1, -PADX * 2, 0, 1),
        BackgroundColor3 = C.STROKE, BackgroundTransparency = 0.55, BorderSizePixel = 0,
    }, Footer)

    UI.StatusDot = New("Frame", {
        AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, PADX + 2, 0.5, 1),
        Size = UDim2.fromOffset(8, 8), BackgroundColor3 = C.GREEN, BorderSizePixel = 0, Visible = false,
    }, Footer)
    Corner(UI.StatusDot, "full")

    UI.Spinner = New("Frame", {
        AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, PADX, 0.5, 1),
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
        Text = defaultStatus, TextSize = MOB and 11 or 12, TextColor3 = C.SUB,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Position = UDim2.new(0, PADX + 22, 0, 1),
        Size = MOB and UDim2.new(1, -(PADX * 2 + 22 + 140), 1, 0) or UDim2.new(0.55, -38, 1, 0),
    }, Footer)

    -- always-visible copy buttons: Discord link + main script
    do
        local Links = New("Frame", {
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, MOB and -34 or -200, 0.5, 1),
            Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1,
            ZIndex = 5,
        }, Footer)
        New("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6),
            VerticalAlignment = Enum.VerticalAlignment.Center, HorizontalAlignment = Enum.HorizontalAlignment.Right,
            SortOrder = Enum.SortOrder.LayoutOrder,
        }, Links)
        local function LinkBtn(order, text, onClick)
            local b = New("TextButton", {
                LayoutOrder = order, Text = text, Font = Enum.Font.GothamBold, TextSize = MOB and 10 or 11,
                TextColor3 = C.TEXT, BackgroundColor3 = C.PANEL, BorderSizePixel = 0, AutoButtonColor = false,
                Size = UDim2.fromOffset(MOB and 62 or 74, MOB and 20 or 22), ZIndex = 6,
            }, Links)
            Corner(b, 7)
            Stroke(b, C.ACCENT, 1, 0.45)
            HoverTint(b, C.PANEL, C.CARD_HOVER)
            b.MouseButton1Click:Connect(onClick)
        end
        LinkBtn(1, "Discord", function() CopyText(DISCORD_LINK, "Discord link") end)
        LinkBtn(2, "Script",  function() CopyText(MAIN_SCRIPT, "Script") end)
    end

    if not MOB then   -- the keyboard hint is useless on a phone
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
    end

    BuildSettings(Content)
end

----------------------------------------------------------------
-- Interface: floating open button + toast
----------------------------------------------------------------
local function BuildFloating()
    UI.OpenBtn = New("TextButton", {
        Name = "OpenButton", Text = "", AutoButtonColor = false,
        BackgroundColor3 = C.PANEL, BorderSizePixel = 0,
        Position = UDim2.new(0, 14, 0.3, 0), Size = UDim2.fromOffset(MOB and 80 or 110, MOB and 28 or 40),
    }, UI.Gui)
    Corner(UI.OpenBtn, "full")
    UI.OpenStroke = Stroke(UI.OpenBtn, C.ACCENT, 1.5, 0)
    local MS = MOB and 20 or 24
    local mini = New("Frame", {
        Position = UDim2.fromOffset(MOB and 4 or 8, MOB and 4 or 8), Size = UDim2.fromOffset(MS, MS),
        BackgroundColor3 = C.TEXT, BorderSizePixel = 0,
    }, UI.OpenBtn)
    Corner(mini, "full")
    Gradient(mini, C.ACCENT, C.ACCENT2, 45)
    Label({
        Text = "C", Font = Enum.Font.GothamBold, TextSize = MOB and 11 or 14,
        TextXAlignment = Enum.TextXAlignment.Center, Size = UDim2.fromScale(1, 1),
    }, mini)
    Label({
        Text = "Emotes", Font = Enum.Font.GothamBold, TextSize = MOB and 12 or 14,
        Position = UDim2.new(0, MOB and 28 or 42, 0, 0), Size = UDim2.new(1, -(MOB and 32 or 50), 1, 0),
    }, UI.OpenBtn)
    UI.OpenDot = New("Frame", {
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -1, 0, 1),
        Size = UDim2.fromOffset(MOB and 8 or 11, MOB and 8 or 11), BackgroundColor3 = C.GREEN, BorderSizePixel = 0, Visible = false,
    }, UI.OpenBtn)
    Corner(UI.OpenDot, "full")
    Stroke(UI.OpenDot, C.PANEL, 2, 0)
    HoverTint(UI.OpenBtn, C.PANEL, C.CARD_HOVER)
    MakeDraggable(UI.OpenBtn, UI.OpenBtn, function() SetOpen(not UI.Window.Visible) end)

    -- Toast (small message shown even when the window is closed)
    UI.Toast = New("Frame", {
        AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -TOAST_Y1),
        Size = UDim2.fromOffset(0, MOB and 24 or 40), AutomaticSize = Enum.AutomaticSize.X,
        BackgroundColor3 = C.PANEL, BackgroundTransparency = 1, BorderSizePixel = 0,
        Visible = false, ZIndex = 100,
    }, UI.Gui)
    Corner(UI.Toast, MOB and 8 or 12)
    UI.ToastStroke = Stroke(UI.Toast, C.ACCENT, 1, 1)
    New("UISizeConstraint", { MaxSize = Vector2.new(MOB and 280 or 480, 1000) }, UI.Toast)
    New("UIPadding", {
        PaddingLeft = UDim.new(0, MOB and 10 or 16), PaddingRight = UDim.new(0, MOB and 12 or 18),
    }, UI.Toast)
    New("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, MOB and 6 or 10),
        VerticalAlignment = Enum.VerticalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder,
    }, UI.Toast)
    UI.ToastDot = New("Frame", {
        LayoutOrder = 1, Size = UDim2.fromOffset(MOB and 6 or 8, MOB and 6 or 8), BackgroundColor3 = C.ACCENT,
        BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 101,
    }, UI.Toast)
    Corner(UI.ToastDot, "full")
    UI.ToastText = Label({
        LayoutOrder = 2, Font = Enum.Font.GothamMedium, TextSize = MOB and 11 or 14, TextTransparency = 1,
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
    -- keeps the menu away from the phone notch / rounded corners
    pcall(function() UI.Gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets end)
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

    -- phone: the window takes about 2/3 of the screen height; PC: fits with a margin.
    -- It can never be bigger than the screen.
    local function UpdateScale()
        if not UI.Gui or not UI.Window then return end
        local vp = UI.Gui.AbsoluteSize
        local w, h = UI.Window.Size.X.Offset, UI.Window.Size.Y.Offset
        local fit
        if MOB then
            fit = math.min(vp.X * 0.74 / w, vp.Y * 0.66 / h)
        else
            fit = math.min(vp.X / (w + 40), vp.Y / (h + 40))
        end
        fit = fit * (UI_MULT[Settings.uiScale] or 1)
        fit = math.min(fit, vp.X / (w + 8), vp.Y / (h + 8))
        BaseScale = math.clamp(fit, 0.4, 1.1)
        if UI.Window.Visible then UI.Scale.Scale = BaseScale end
        KeepOnScreen(UI.Window)
        KeepOnScreen(UI.OpenBtn)   -- nil-safe: the button does not exist yet on the first call
    end
    UI.UpdateScale = UpdateScale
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

    -- builds the next page of cards while scrolling
    table.insert(Conns, UI.Scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
        MaybeFillMore()
    end))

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
    KeepOnScreen(UI.OpenBtn)

    -- animated bits: footer spinner + loading skeleton (30 fps is plenty, and lighter)
    local spinRot, acc = 0, 0
    table.insert(Conns, RunService.Heartbeat:Connect(function(dt)
        if not UI.Window or not UI.Window.Visible then return end
        if not loading and not Skeleton.on then return end
        acc += dt
        if acc < 1 / 30 then return end
        local step = acc
        acc = 0
        if loading and UI.SpinGrad then
            spinRot = (spinRot + step * 420) % 360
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
    if not running and UI.Gui == nil then return end   -- already unloaded
    running = false
    session += 1
    if Anim.off then SetAnimateOff(false) end   -- give the normal animations back
    pcall(Anm.Shutdown)                          -- ...and the normal walk / idle / jump ones
    for _, c in ipairs(Conns) do pcall(function() c:Disconnect() end) end
    Conns = {}
    if UI.Gui then pcall(function() UI.Gui:Destroy() end) end
    UI.Gui = nil
    if env.CrypticEmotesUnload == Unload then env.CrypticEmotesUnload = nil end
    local mine = env.CrypticEmotesInstance
    if mine and mine.unload == Unload then env.CrypticEmotesInstance = nil end
end
env.CrypticEmotesUnload = Unload
do
    local t0 = (env.CrypticEmotesInstance and env.CrypticEmotesInstance.t) or os.clock()
    env.CrypticEmotesInstance = {
        t = t0,
        unload = Unload,
        alive = function()
            if not running then return false end
            if UI.Gui == nil then return os.clock() - t0 < 10 end   -- still building the menu
            return UI.Gui.Parent ~= nil and UI.Gui:IsDescendantOf(game)
        end,
        focus = function()
            if not running or not UI.Window then return end
            SetOpen(true)
            ShowToast("Cryptic Emotes is already running", 2.5, "alert")
        end,
    }
end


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
        ShowToast("Couldn't load the emote list", 3, "err")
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
            ShowToast("Deleted favorites were removed", 2.5, "warn")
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
        MakeCardData(e.id, e.f.name or ("Emote " .. ToId(e.id)), insertIdx, e.f.name == nil)
    end
    for _, e in ipairs(Recent) do
        if not Cards[e.id] then
            insertIdx += 1
            MakeCardData(e.id, e.name or ("Emote " .. ToId(e.id)), insertIdx, e.name == nil)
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
table.insert(Conns, LocalPlayer.CharacterAdded:Connect(function(char)
    Anim.off = false
    SetNowPlaying(nil)
    task.spawn(function()   -- R15 / R6 check as soon as the new humanoid exists
        if char:WaitForChild("Humanoid", 10) and running then Rig.Check() end
    end)
end))

SetOpen(true)
Anm.AutoApply()

session += 1
local myToken = session
task.spawn(function()   -- R15 guard: also catches a character that turns into R6 (morphs, avatar changes)
    while running and myToken == session do
        Rig.Check()
        task.wait(1)
    end
end)
task.spawn(function() FetchAllEmotes(myToken) end)
ValidateFavorites(myToken)
Pop.Start(myToken)
