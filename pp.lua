--[[
    Cryptic Emotes  -  Standalone R15 emote menu
    - Runs on its own (no hub, no Tab/UI, no translation system)
    - English only
    - Press "," or tap the "Emotes" button to open / close
    - Favorites are saved in CrypticFavs.json
    - Most favorited emotes (all users) show right after your favorites (Firebase)
    - Delta users: emotes from the Roblox catalog (game:HttpGet) load first and
      show right after the Firebase ones; emotes from other sources come below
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
local MarketplaceService = game:GetService("MarketplaceService")
local LocalPlayer        = Players.LocalPlayer

----------------------------------------------------------------
-- Config
----------------------------------------------------------------
local GUI_NAME      = "CrypticEmotesGui"
local FAV_FILE      = "CrypticFavs.json"
local CACHE_FILE    = "CrypticEmotesCache.json"
local TOGGLE_KEY    = Enum.KeyCode.Comma

local REMOTE_LIST   = "https://raw.githubusercontent.com/OnlyCryptic/Cryptic/main/emotes.json"
local ENDPOINTS     = { "https://catalog.roblox.com", "https://catalog.roproxy.com" }
local CATALOG_QUERY = "/v1/search/items/details?Category=12&Subcategory=39&SortType=3&limit=30&IncludeNotForSale=true&cursor="
local SORTS         = { "Relevance", "MostFavorited", "BestSelling", "RecentlyCreated", "PriceAsc", "PriceDesc" }
local AES_MAX_PAGES = 12
local MIN_OK        = 300

local C = {
    BG         = Color3.fromRGB(15, 15, 23),
    PANEL      = Color3.fromRGB(22, 22, 34),
    CARD       = Color3.fromRGB(30, 30, 46),
    CARD_HOVER = Color3.fromRGB(42, 42, 66),
    CARD_FAV   = Color3.fromRGB(48, 40, 18),
    CARD_FAV_H = Color3.fromRGB(64, 52, 20),
    ACCENT     = Color3.fromRGB(124, 92, 255),
    ACCENT2    = Color3.fromRGB(70, 150, 255),
    RED        = Color3.fromRGB(214, 62, 74),
    RED_HOVER  = Color3.fromRGB(235, 82, 94),
    GOLD       = Color3.fromRGB(255, 196, 48),
    TEXT       = Color3.fromRGB(242, 242, 250),
    SUB        = Color3.fromRGB(150, 150, 174),
    STROKE     = Color3.fromRGB(54, 54, 82),
}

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
    return New("UICorner", { CornerRadius = UDim.new(0, r) }, o)
end

local function Stroke(o, color, thickness, transparency)
    return New("UIStroke", {
        Color = color, Thickness = thickness or 1, Transparency = transparency or 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, o)
end

local function Tween(o, t, props)
    pcall(function()
        TweenService:Create(o, TweenInfo.new(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props):Play()
    end)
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
local defaultStatus = "Loading emotes..."

local ScreenGui, Window, OpenBtn, Scroll, Search, RandomCard
local EmptyLbl, SubtitleLbl, StatusLbl, TabAll, TabFav, Toast, UIScaleObj
local BaseScale = 1
local Pop = { rank = {} }   -- global popularity (Firebase), filled in below

----------------------------------------------------------------
-- UI feedback
----------------------------------------------------------------
local statusToken = 0
local function SetStatus(text, secs)
    if not StatusLbl then return end
    statusToken += 1
    local tok = statusToken
    StatusLbl.Text = text
    if secs then
        task.delay(secs, function()
            if tok == statusToken and StatusLbl then StatusLbl.Text = defaultStatus end
        end)
    end
end

local toastToken = 0
local function ShowToast(text, secs)
    if not Toast then return end
    toastToken += 1
    local tok = toastToken
    Toast.Text = text
    Toast.Visible = true
    Toast.TextTransparency = 1
    Toast.BackgroundTransparency = 1
    Tween(Toast, 0.15, { TextTransparency = 0, BackgroundTransparency = 0.05 })
    task.delay(secs or 3, function()
        if tok ~= toastToken or not Toast then return end
        Tween(Toast, 0.2, { TextTransparency = 1, BackgroundTransparency = 1 })
        task.delay(0.22, function()
            if tok == toastToken and Toast then Toast.Visible = false end
        end)
    end)
end

local function UpdateSubtitle()
    if not SubtitleLbl then return end
    local favs = 0
    for _ in pairs(Favorites) do favs += 1 end
    SubtitleLbl.Text = string.format("%d emotes  |  %d favorites", cardCount, favs)
end

----------------------------------------------------------------
-- Filtering
----------------------------------------------------------------
local function CardMatches(card)
    local q = Search and Search.Text:lower() or ""
    if currentTab == "fav" and not Favorites[card.id] then return false end
    if q ~= "" and not card.name:lower():find(q, 1, true) then return false end
    return true
end

local function ApplyFilter()
    if not Scroll then return end
    local shown = 0
    for _, card in pairs(Cards) do
        local ok = CardMatches(card)
        card.btn.Visible = ok
        if ok then shown += 1 end
    end

    local q = Search.Text
    RandomCard.Visible = (q == "") and shown > 0

    if shown == 0 then
        if currentTab == "fav" then
            EmptyLbl.Text = (q == "")
                and "No favorites yet\nTap the star on any emote to save it here"
                or "No favorites match your search"
        else
            EmptyLbl.Text = loading and "Loading emotes..." or "No emotes found"
        end
        EmptyLbl.Visible = true
    else
        EmptyLbl.Visible = false
    end
    UpdateSubtitle()
end

local function SetTab(name)
    currentTab = name
    local function style(btn, active)
        Tween(btn, 0.15, {
            BackgroundColor3 = active and C.ACCENT or C.PANEL,
            TextColor3       = active and C.TEXT or C.SUB,
        })
    end
    style(TabAll, name == "all")
    style(TabFav, name == "fav")
    ApplyFilter()
    if Scroll then Scroll.CanvasPosition = Vector2.new(0, 0) end
end

----------------------------------------------------------------
-- Window open / close
----------------------------------------------------------------
local function SetOpen(v)
    if not Window then return end
    if v then
        Window.Visible = true
        UIScaleObj.Scale = BaseScale * 0.94
        Tween(UIScaleObj, 0.16, { Scale = BaseScale })
    else
        Window.Visible = false
    end
end

----------------------------------------------------------------
-- Emote playback
----------------------------------------------------------------
local function StopEmote()
    local char = LocalPlayer.Character
    local hum  = char and char:FindFirstChildOfClass("Humanoid")
    if hum then
        pcall(function()
            for _, t in ipairs(hum:GetPlayingAnimationTracks()) do t:Stop() end
        end)
    end
    ShowToast("Emote stopped", 1.5)
end

local function PlayEmoteRaw(name, id)
    local char = LocalPlayer.Character
    local hum  = char and char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.RigType ~= Enum.HumanoidRigType.R15 then return false end
    local desc = hum:FindFirstChildOfClass("HumanoidDescription")
    if not desc then return false end

    local function try()
        local ok, played = pcall(function()
            return hum:PlayEmoteAndGetAnimTrackById(id)
        end)
        return ok and played == true
    end

    if try() then return true end
    pcall(function() desc:AddEmote(name, id) end)
    return try()
end

local function RemoveCard(id)
    local card = Cards[id]
    if not card then return end
    Cards[id] = nil
    cardCount -= 1
    pcall(function() card.btn:Destroy() end)
end

local function PlayEmote(name, id)
    local char = LocalPlayer.Character
    local hum  = char and char:FindFirstChildOfClass("Humanoid")
    if not hum then return ShowToast("Character not found", 3) end
    if hum.RigType ~= Enum.HumanoidRigType.R15 then
        return ShowToast("Emotes need an R15 avatar", 4)
    end

    SetOpen(false)
    if PlayEmoteRaw(name, id) then return end

    -- Playback failed: check whether the emote was really deleted
    task.spawn(function()
        local state = CheckAsset(id)
        if state == "gone" then
            if Pop.DropGone then
                Pop.DropGone(id)
            elseif IsFav(id) then
                RemoveFav(id)
                RemoveCard(id)
            end
            ApplyFilter()
            ShowToast("This emote is no longer available", 4)
        else
            ShowToast("Couldn't play that emote, try again", 3)
        end
    end)
end

----------------------------------------------------------------
-- Cards
----------------------------------------------------------------
local function StyleCard(card)
    local fav = Favorites[card.id]
    card.btn.BackgroundColor3       = fav and C.CARD_FAV or C.CARD
    card.stroke.Color               = fav and C.GOLD or C.STROKE
    card.stroke.Transparency        = fav and 0.05 or 0.45
    card.star.TextColor3            = fav and C.GOLD or C.SUB
    card.star.BackgroundTransparency = fav and 0.15 or 0.45
    local rank = Pop.rank[card.id]
    card.btn.LayoutOrder            = (fav and fav.order)
        or (rank and (1000000 + rank))
        or (card.tier == "delta" and (1500000 + card.idx))
        or (2000000 + card.idx)
    if card.rankLbl then
        card.rankLbl.Visible = rank ~= nil
        if rank then card.rankLbl.Text = "#" .. rank end
    end
end

local function SetCardName(card, name)
    card.name = name
    card.nameLbl.Text = name
end

local function ToggleFav(card)
    local nowFav = not IsFav(card.id)
    if nowFav then
        AddFav(card.id, card.name)
    else
        RemoveFav(card.id)
    end
    if Pop.Vote then Pop.Vote(card.id, nowFav) end
    StyleCard(card)
    ApplyFilter()
end

local function MakeCard(id, name, idx, placeholder, tier)
    local card = { id = id, name = name, idx = idx, placeholder = placeholder, tier = tier }

    local btn = New("TextButton", {
        Name = ToId(id), Text = "", AutoButtonColor = false,
        BackgroundColor3 = C.CARD, BorderSizePixel = 0,
    })
    Corner(btn, 10)
    card.btn    = btn
    card.stroke = Stroke(btn, C.STROKE, 1, 0.45)

    New("ImageLabel", {
        BackgroundTransparency = 1, Image = IconFor(id), ScaleType = Enum.ScaleType.Fit,
        Size = UDim2.fromOffset(72, 72), Position = UDim2.new(0.5, -36, 0, 8),
    }, btn)

    card.nameLbl = New("TextLabel", {
        BackgroundTransparency = 1, Text = name, TextColor3 = C.TEXT,
        Font = Enum.Font.GothamMedium, TextSize = 12, TextWrapped = true,
        TextTruncate = Enum.TextTruncate.AtEnd, TextYAlignment = Enum.TextYAlignment.Top,
        Position = UDim2.new(0, 6, 0, 84), Size = UDim2.new(1, -12, 0, 38),
    }, btn)

    card.star = New("TextButton", {
        Text = "★", Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = C.SUB,
        BackgroundColor3 = Color3.fromRGB(10, 10, 18), BackgroundTransparency = 0.45,
        BorderSizePixel = 0, AutoButtonColor = false,
        Size = UDim2.fromOffset(24, 24), Position = UDim2.new(1, -28, 0, 4),
    }, btn)
    Corner(card.star, 12)

    card.rankLbl = New("TextLabel", {
        Text = "", Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = C.GOLD,
        BackgroundColor3 = Color3.fromRGB(10, 10, 18), BackgroundTransparency = 0.35,
        BorderSizePixel = 0, Visible = false,
        Size = UDim2.fromOffset(32, 18), Position = UDim2.new(0, 4, 0, 6),
    }, btn)
    Corner(card.rankLbl, 9)

    StyleCard(card)

    btn.MouseEnter:Connect(function()
        Tween(btn, 0.12, { BackgroundColor3 = Favorites[id] and C.CARD_FAV_H or C.CARD_HOVER })
    end)
    btn.MouseLeave:Connect(function()
        Tween(btn, 0.12, { BackgroundColor3 = Favorites[id] and C.CARD_FAV or C.CARD })
    end)
    btn.MouseButton1Click:Connect(function() PlayEmote(card.name, id) end)
    card.star.MouseButton1Click:Connect(function() ToggleFav(card) end)

    btn.Visible = CardMatches(card)
    btn.Parent  = Scroll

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
        ShowToast(string.format("Cleanup done: %d removed from Firebase", deleted), 4)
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
        if not dragging then return end
        if inp.UserInputType ~= Enum.UserInputType.MouseMovement and inp ~= dragging then return end

        local d = inp.Position - startPos
        if not moved and d.Magnitude < 6 then return end
        moved = true

        local vp, size, anchor = ScreenGui.AbsoluteSize, target.AbsoluteSize, target.AnchorPoint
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

----------------------------------------------------------------
-- Build the interface
----------------------------------------------------------------
local function HoverTint(btn, base, hover)
    btn.MouseEnter:Connect(function() Tween(btn, 0.12, { BackgroundColor3 = hover }) end)
    btn.MouseLeave:Connect(function() Tween(btn, 0.12, { BackgroundColor3 = base }) end)
end

local function BuildGui()
    RemoveOldGui()

    ScreenGui = New("ScreenGui", {
        Name = GUI_NAME, DisplayOrder = 50, ResetOnSpawn = false,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling, IgnoreGuiInset = true,
    })
    ParentGui(ScreenGui)

    -- Window ------------------------------------------------------
    Window = New("Frame", {
        Name = "Window", AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(620, 440),
        BackgroundColor3 = C.BG, BorderSizePixel = 0, Visible = false,
    }, ScreenGui)
    Corner(Window, 14)
    Stroke(Window, C.STROKE, 1, 0.2)
    UIScaleObj = New("UIScale", {}, Window)

    local function UpdateScale()
        local vp = ScreenGui.AbsoluteSize
        BaseScale = math.clamp(math.min(vp.X / 680, vp.Y / 490), 0.5, 1.1)
        if Window.Visible then UIScaleObj.Scale = BaseScale end
    end
    UpdateScale()
    UIScaleObj.Scale = BaseScale
    table.insert(Conns, ScreenGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(UpdateScale))

    -- Header
    local Header = New("Frame", {
        Name = "Header", Size = UDim2.new(1, 0, 0, 56),
        BackgroundColor3 = C.PANEL, BorderSizePixel = 0,
    }, Window)
    Corner(Header, 14)
    New("Frame", {
        Position = UDim2.new(0, 0, 1, -14), Size = UDim2.new(1, 0, 0, 14),
        BackgroundColor3 = C.PANEL, BorderSizePixel = 0,
    }, Header)

    local AccentLine = New("Frame", {
        Position = UDim2.new(0, 0, 0, 56), Size = UDim2.new(1, 0, 0, 2),
        BackgroundColor3 = C.TEXT, BorderSizePixel = 0,
    }, Window)
    New("UIGradient", { Color = ColorSequence.new(C.ACCENT, C.ACCENT2) }, AccentLine)

    New("TextLabel", {
        BackgroundTransparency = 1, Text = "Cryptic Emotes", TextColor3 = C.TEXT,
        Font = Enum.Font.GothamBold, TextSize = 19, TextXAlignment = Enum.TextXAlignment.Left,
        Position = UDim2.new(0, 16, 0, 8), Size = UDim2.new(0.5, 0, 0, 22),
    }, Header)

    SubtitleLbl = New("TextLabel", {
        BackgroundTransparency = 1, Text = "0 emotes  |  0 favorites", TextColor3 = C.SUB,
        Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
        Position = UDim2.new(0, 16, 0, 31), Size = UDim2.new(0.5, 0, 0, 16),
    }, Header)

    local CloseBtn = New("TextButton", {
        Text = "X", Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = C.TEXT,
        BackgroundColor3 = C.CARD, BorderSizePixel = 0, AutoButtonColor = false,
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0),
        Size = UDim2.fromOffset(34, 34),
    }, Header)
    Corner(CloseBtn, 10)
    HoverTint(CloseBtn, C.CARD, C.CARD_HOVER)
    CloseBtn.MouseButton1Click:Connect(function() SetOpen(false) end)

    local StopBtn = New("TextButton", {
        Text = "Stop", Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = C.TEXT,
        BackgroundColor3 = C.RED, BorderSizePixel = 0, AutoButtonColor = false,
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -54, 0.5, 0),
        Size = UDim2.fromOffset(72, 34),
    }, Header)
    Corner(StopBtn, 10)
    HoverTint(StopBtn, C.RED, C.RED_HOVER)
    StopBtn.MouseButton1Click:Connect(StopEmote)

    MakeDraggable(Header, Window)

    -- Toolbar: search + tabs
    local Toolbar = New("Frame", {
        Position = UDim2.new(0, 14, 0, 70), Size = UDim2.new(1, -28, 0, 38),
        BackgroundTransparency = 1,
    }, Window)

    local SearchWrap = New("Frame", {
        Size = UDim2.new(1, -188, 1, 0), BackgroundColor3 = C.PANEL, BorderSizePixel = 0,
    }, Toolbar)
    Corner(SearchWrap, 10)
    local SearchStroke = Stroke(SearchWrap, C.STROKE, 1, 0.2)

    Search = New("TextBox", {
        BackgroundTransparency = 1, Text = "", PlaceholderText = "Search emotes...",
        PlaceholderColor3 = C.SUB, TextColor3 = C.TEXT, ClearTextOnFocus = false,
        Font = Enum.Font.Gotham, TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left,
        Position = UDim2.new(0, 14, 0, 0), Size = UDim2.new(1, -28, 1, 0),
    }, SearchWrap)
    Search.Focused:Connect(function() Tween(SearchStroke, 0.15, { Color = C.ACCENT }) end)
    Search.FocusLost:Connect(function() Tween(SearchStroke, 0.15, { Color = C.STROKE }) end)
    Search:GetPropertyChangedSignal("Text"):Connect(ApplyFilter)

    local Tabs = New("Frame", {
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0),
        Size = UDim2.fromOffset(176, 38), BackgroundColor3 = C.PANEL, BorderSizePixel = 0,
    }, Toolbar)
    Corner(Tabs, 10)
    Stroke(Tabs, C.STROKE, 1, 0.2)

    local function TabButton(text, x)
        local b = New("TextButton", {
            Text = text, Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = C.SUB,
            BackgroundColor3 = C.PANEL, BorderSizePixel = 0, AutoButtonColor = false,
            Position = UDim2.new(x, x == 0 and 3 or 2, 0, 3), Size = UDim2.new(0.5, -5, 1, -6),
        }, Tabs)
        Corner(b, 8)
        return b
    end
    TabAll = TabButton("All", 0)
    TabFav = TabButton("Favorites", 0.5)
    TabAll.MouseButton1Click:Connect(function() SetTab("all") end)
    TabFav.MouseButton1Click:Connect(function() SetTab("fav") end)

    -- Emote grid
    Scroll = New("ScrollingFrame", {
        Position = UDim2.new(0, 14, 0, 118), Size = UDim2.new(1, -28, 1, -150),
        BackgroundTransparency = 1, BorderSizePixel = 0,
        CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        ScrollBarThickness = 4, ScrollBarImageColor3 = C.ACCENT,
    }, Window)
    New("UIGridLayout", {
        CellSize = UDim2.fromOffset(108, 128), CellPadding = UDim2.fromOffset(8, 8),
        SortOrder = Enum.SortOrder.LayoutOrder,
        HorizontalAlignment = Enum.HorizontalAlignment.Center,
    }, Scroll)
    New("UIPadding", { PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 6) }, Scroll)

    EmptyLbl = New("TextLabel", {
        BackgroundTransparency = 1, Text = "", TextColor3 = C.SUB, Visible = false,
        Font = Enum.Font.Gotham, TextSize = 15, TextWrapped = true,
        Position = UDim2.new(0, 14, 0, 118), Size = UDim2.new(1, -28, 1, -150),
    }, Window)

    -- Random card (first cell)
    RandomCard = New("TextButton", {
        Name = "Random", Text = "", AutoButtonColor = false, LayoutOrder = 0,
        BackgroundColor3 = C.TEXT, BorderSizePixel = 0,
    }, Scroll)
    Corner(RandomCard, 10)
    New("UIGradient", {
        Color = ColorSequence.new(C.ACCENT, C.ACCENT2), Rotation = 45,
    }, RandomCard)
    New("TextLabel", {
        BackgroundTransparency = 1, Text = "RANDOM", TextColor3 = C.TEXT,
        Font = Enum.Font.GothamBold, TextSize = 17,
        Position = UDim2.new(0, 0, 0.5, -22), Size = UDim2.new(1, 0, 0, 24),
    }, RandomCard)
    New("TextLabel", {
        BackgroundTransparency = 1, Text = "Surprise me", TextColor3 = C.TEXT, TextTransparency = 0.2,
        Font = Enum.Font.Gotham, TextSize = 12,
        Position = UDim2.new(0, 0, 0.5, 2), Size = UDim2.new(1, 0, 0, 16),
    }, RandomCard)
    RandomCard.MouseButton1Click:Connect(function()
        local pool = {}
        for _, card in pairs(Cards) do
            if card.btn.Visible then pool[#pool + 1] = card end
        end
        if #pool == 0 then return end
        local pick = pool[math.random(1, #pool)]
        PlayEmote(pick.name, pick.id)
    end)

    -- Footer
    local Footer = New("Frame", {
        Position = UDim2.new(0, 14, 1, -28), Size = UDim2.new(1, -28, 0, 22),
        BackgroundTransparency = 1,
    }, Window)

    StatusLbl = New("TextLabel", {
        BackgroundTransparency = 1, Text = defaultStatus, TextColor3 = C.SUB,
        Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(0.55, 0, 1, 0),
    }, Footer)

    local UnloadBtn = New("TextButton", {
        Text = "Unload", Font = Enum.Font.GothamMedium, TextSize = 12, TextColor3 = C.SUB,
        BackgroundTransparency = 1, AutoButtonColor = false,
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.fromOffset(52, 20),
    }, Footer)
    UnloadBtn.MouseEnter:Connect(function() Tween(UnloadBtn, 0.12, { TextColor3 = C.RED_HOVER }) end)
    UnloadBtn.MouseLeave:Connect(function() Tween(UnloadBtn, 0.12, { TextColor3 = C.SUB }) end)

    New("TextLabel", {
        BackgroundTransparency = 1, Text = 'Press "," to open / close', TextColor3 = C.SUB,
        Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Right,
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -60, 0.5, 0),
        Size = UDim2.new(0.4, 0, 1, 0),
    }, Footer)

    -- Floating open button ----------------------------------------
    OpenBtn = New("TextButton", {
        Name = "OpenButton", Text = "Emotes", Font = Enum.Font.GothamBold, TextSize = 14,
        TextColor3 = C.TEXT, BackgroundColor3 = C.PANEL, BorderSizePixel = 0,
        AutoButtonColor = false, Position = UDim2.new(0, 14, 0.3, 0), Size = UDim2.fromOffset(86, 36),
    }, ScreenGui)
    Corner(OpenBtn, 18)
    Stroke(OpenBtn, C.ACCENT, 1.5, 0.1)
    HoverTint(OpenBtn, C.PANEL, C.CARD_HOVER)
    MakeDraggable(OpenBtn, OpenBtn, function() SetOpen(not Window.Visible) end)

    -- Toast (small message shown even when the window is closed)
    Toast = New("TextLabel", {
        AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -90),
        Size = UDim2.fromOffset(0, 36), AutomaticSize = Enum.AutomaticSize.X,
        BackgroundColor3 = C.PANEL, BackgroundTransparency = 1, TextTransparency = 1,
        TextColor3 = C.TEXT, Font = Enum.Font.GothamMedium, TextSize = 14,
        BorderSizePixel = 0, Visible = false, ZIndex = 50,
    }, ScreenGui)
    Corner(Toast, 10)
    Stroke(Toast, C.ACCENT, 1, 0.3)
    New("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16) }, Toast)

    return UnloadBtn
end

----------------------------------------------------------------
-- Unload
----------------------------------------------------------------
local function Unload()
    running = false
    session += 1
    for _, c in ipairs(Conns) do pcall(function() c:Disconnect() end) end
    Conns = {}
    if ScreenGui then pcall(function() ScreenGui:Destroy() end) end
    ScreenGui = nil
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
        return running and token == session and ScreenGui ~= nil
    end

    local function Add(id, name, tier)
        local added = AddEmote(id, name, tier)
        if added then total += 1 end
        return added
    end

    local function Progress()
        SetStatus(string.format("Loading emotes... %d", total))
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
        defaultStatus = string.format("%d emotes ready", cardCount)
        SetStatus(string.format("Loaded %d emotes", cardCount), 4)
    else
        defaultStatus = "Couldn't load the emote list (favorites still work)"
        SetStatus(defaultStatus)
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
            ShowToast("Some favorites are no longer available and were removed", 4)
        end
    end)
end

----------------------------------------------------------------
-- Start
----------------------------------------------------------------
local UnloadBtn = BuildGui()
UnloadBtn.MouseButton1Click:Connect(Unload)

-- Favorites appear instantly (before the catalog finishes loading)
do
    local favList = {}
    for id, f in pairs(Favorites) do favList[#favList + 1] = { id = id, f = f } end
    table.sort(favList, function(a, b) return a.f.order < b.f.order end)
    for _, e in ipairs(favList) do
        insertIdx += 1
        MakeCard(e.id, e.f.name or ("Emote " .. ToId(e.id)), insertIdx, e.f.name == nil)
    end
end

SetTab("all")

table.insert(Conns, UIS.InputBegan:Connect(function(inp, gameProcessed)
    if gameProcessed or UIS:GetFocusedTextBox() then return end
    if inp.KeyCode == TOGGLE_KEY and Window then
        SetOpen(not Window.Visible)
    end
end))

SetOpen(true)

session += 1
local myToken = session
task.spawn(function() FetchAllEmotes(myToken) end)
ValidateFavorites(myToken)
Pop.Start(myToken)
