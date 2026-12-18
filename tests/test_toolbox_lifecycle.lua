-- Run from the repository root: lua tests/test_toolbox_lifecycle.lua
-- Exercise the real lifecycle modules with small, deterministic WoW API fixtures.

local passed = {}
local function loadModule(path, ns)
    local body
    local chunk = assert(loadfile(path))
    chunk("QFXAddonManager", { ToolboxRuntime = { AddFile = function(_, _, fn) body = fn end } })
    assert(body, "module did not register a runtime body: " .. path)
    local previous = rawget(_G, "QFXAddonManagerToolboxNS")
    rawset(_G, "QFXAddonManagerToolboxNS", ns)
    local ok, err = xpcall(function() return body("QFXAddonManager", ns) end, debug.traceback)
    rawset(_G, "QFXAddonManagerToolboxNS", previous)
    assert(ok, path .. "\n" .. tostring(err))
end

local function loadCompat(ns)
    loadModule("QFXAddonManager/Toolbox/Core/Compat.lua", ns)
    assert(ns.Compat and ns.Compat.IsSecretValue)
    return ns.Compat
end

local function test(name, fn)
    local ok, err = xpcall(fn, debug.traceback)
    assert(ok, name .. "\n" .. tostring(err))
    passed[#passed + 1] = name
    print("ok - " .. name)
end

local function resetCommon()
    rawset(_G, "QFXAddonManagerToolboxNS", nil)
    for _, key in ipairs({
        "UIParent", "CreateFrame", "C_Timer", "issecretvalue", "hooksecurefunc",
        "InCombatLockdown", "GetTime", "UnitExists", "GetGlobals",
        "MovieFrame_PlayMovie", "CinematicFrame", "CinematicFrame_CancelCinematic",
        "CinematicFinished", "GameMovieFinished", "MovieFrame", "TalkingHeadFrame",
        "StopSound", "PlaySoundFile", "TextToSpeechFrame", "PlaySound", "SpeakText",
        "C_Spell", "C_AddOns", "IsAddOnLoaded", "C_GetTime",
        "MerchantFrame", "MerchantFrame_Update", "MERCHANT_ITEMS_PER_PAGE",
        "MerchantBuyBackItem", "MerchantPrevPageButton", "MerchantNextPageButton",
        "MerchantPageText", "MerchantFrameBottomLeftBorder",
    }) do rawset(_G, key, nil) end
    for i = 1, 12 do rawset(_G, "MerchantItem" .. i, nil) end
end

local function newWidget(kind)
    local w = { kind = kind, shown = false, scripts = {}, points = {}, children = {} }
    function w:Show()
        if not self.shown then
            self.shown = true
            local handler = self.scripts.OnShow
            if handler then handler(self) end
        end
    end
    function w:Hide()
        if self.shown then
            self.shown = false
            local handler = self.scripts.OnHide
            if handler then handler(self) end
        end
    end
    function w:IsShown() return self.shown end
    function w:SetAlpha(value) self.alpha = value end
    function w:GetNumPoints() return self.point and 1 or 0 end
    function w:GetWidth() return self.width or 0 end
    function w:GetHeight() return self.height or 0 end
    function w:SetWidth(value) self.width = value end
    function w:SetHeight(value) self.height = value end
    function w:SetSize(width, height) self.width, self.height = width, height end
    function w:SetScript(name, fn) self.scripts[name] = fn end
    function w:GetScript(name) return self.scripts[name] end
    function w:GetPoint() return self.point or "CENTER", self.pointTarget, self.relativePoint, self.x or 0, self.y or 0 end
    function w:SetPoint(point, target, relPoint, x, y)
        if type(target) == "number" then x, y = target, relPoint; target, relPoint = nil, nil end
        if type(relPoint) == "number" then x, y = relPoint, x; relPoint = nil end
        self.point, self.pointTarget, self.relativePoint, self.x, self.y = point, target, relPoint, x or 0, y or 0
    end
    function w:ClearAllPoints() self.point = nil end
    function w:CreateFontString()
        local fs = newWidget("FontString")
        fs.text = ""
        function fs:SetText(value) self.text = tostring(value or "") end
        function fs:SetFont(path, size, flags) self.fontPath, self.fontSize, self.fontFlags = path, size, flags end
        function fs:GetFont() return self.fontPath, self.fontSize, self.fontFlags end
        function fs:GetStringWidth() return #self.text * 7 end
        function fs:GetStringHeight() return 14 end
        self.children[#self.children + 1] = fs
        return fs
    end
    function w:CreateTexture()
        local tx = newWidget("Texture")
        tx.texture = nil
        tx.texCoord = nil
        function tx:SetTexture(value) self.texture = value end
        function tx:SetTexCoord(...) self.texCoord = { ... } end
        function tx:SetColorTexture(...) self.color = { ... } end
        self.children[#self.children + 1] = tx
        return tx
    end
    -- Stable no-op geometry/visual API stubs. Widget-specific state is asserted
    -- through shown/alpha/text/font fields above or through explicit spies.
    for _, method in ipairs({
        "SetSize", "SetWidth", "SetHeight", "SetAllPoints", "SetJustifyH", "SetJustifyV",
        "SetTextColor", "SetVertexColor", "SetAlpha", "SetDrawLayer", "SetBackdrop",
        "SetBackdropColor", "SetBackdropBorderColor", "SetClampedToScreen", "SetMovable",
        "SetResizable", "SetFrameStrata", "SetFrameLevel", "SetToplevel", "EnableMouse",
        "EnableMouseWheel", "RegisterForDrag", "RegisterForClicks", "SetMouseClickEnabled",
        "SetFont", "SetMaxLines", "SetWordWrap", "SetTexture", "SetTexCoord", "SetColorTexture",
        "SetObeyStepOnDrag", "SetScale", "SetPadding", "SetSpacing", "SetOrientation",
        "SetScrollChild", "SetFading", "SetIgnoreParentAlpha", "SetIgnoreParentScale",
        "SetHitRectInsets", "SetHighlightTexture", "SetPushedTexture", "SetNormalTexture",
    }) do
        if not w[method] then w[method] = function(self, ...) self.lastCall = { method, ... }; return self end end
    end
    return w
end

-- 1. RangeToTarget: unknown range must not leave a hidden polling ticker. -----------
test("RangeToTarget hidden/unknown/known restores and clears only live ticker", function()
    resetCommon()
    local ns = {}
    ns.Compat = loadCompat(ns)
    issecretvalue = function(value) return value == nil and false or false end
    local db = { enabled = true, locked = true, combatOnly = false, fontSize = 18, x = 0, y = -130 }
    local info
    local tickers, tickerCreates = {}, 0
    C_Timer = {}
    function C_Timer.NewTicker(interval, callback)
        tickerCreates = tickerCreates + 1
        local t = { interval = interval, callback = callback, cancelled = false }
        function t:Cancel() self.cancelled = true end
        tickers[#tickers + 1] = t
        return t
    end
    local range = { values = {} }
    function range:GetRangeInfo() return table.unpack(self.values) end
    function range:Rebuild() self.rebuilds = (self.rebuilds or 0) + 1 end
    function range:Clear() self.clears = (self.clears or 0) + 1 end
    function range:OnItemDataLoadResult() return false end
    ns.LibRangeCheckQFX = range
    local main = newWidget("Frame")
    main.shown = true
    UIParent = newWidget("Frame")
    UIParent.shown = true
    function UIParent:IsVisible() return true end
    CreateFrame = function(kind)
        assert(kind == "Frame")
        return main
    end
    UnitExists = function() return true end
    InCombatLockdown = function() return false end
    ns.GetModuleDB = function() return db end
    ns.RegisterModule = function(key, data) info = data end
    local registered = {}
    ns.RegisterModuleEvents = function(owner, events, fn) for _, event in ipairs(events) do registered[event] = fn end end
    ns.UnregisterModuleEvents = function(owner, events) for _, event in ipairs(events) do registered[event] = nil end end
    ns.RegisterUnitModuleEvents = function() end
    ns.UnregisterUnitModuleEvents = function() end
    loadModule("QFXAddonManager_Toolbox_Combat/HudTools/RangeToTarget.lua", ns)

    range.values = {}
    info.OnEnable(info, db)
    assert(range.rebuilds == 1)
    assert(main:IsShown() == false, "unknown range must hide the placeholder")
    assert(tickerCreates == 0 and #tickers == 0, "hidden unknown range must not create a ticker")

    range.values = { 12, 24 }
    info.ApplySettings(info, db)
    assert(main:IsShown() and main.text.text == "12 - 24")
    assert(tickerCreates == 1 and not tickers[1].cancelled, "known range must have one live ticker")
    range.values = {}
    tickers[1].callback()
    assert(not main:IsShown())
    assert(tickers[1].cancelled, "losing range cancels the current polling ticker")
    assert(tickerCreates == 1)

    range.values = { 8, nil, "distance" }
    info.ApplySettings(info, db)
    assert(main:IsShown() and main.text.text == "8.0")
    assert(tickerCreates == 2 and not tickers[2].cancelled)
    info.OnDisable(info, db)
    assert(not main:IsShown() and tickers[2].cancelled)
    assert(range.clears == 1 and registered.PLAYER_TARGET_CHANGED == nil)
end)

-- 2. GCDHistory: casts during an active fade reuse that ticker. ---------------------
test("GCDHistory keeps active fade ticker, rearms wake timer, refreshes new icons and cleans up", function()
    resetCommon()
    local ns = {}
    ns.Compat = loadCompat(ns)
    issecretvalue = function() return false end
    local clock = 1
    GetTime = function() return clock end
    local db = {
        enabled = true, locked = true, combatOnly = false, showIdleGap = false, fadeEnabled = true,
        iconCount = 8, iconSize = 34, spacing = 2, direction = "LEFT", showIdleGap = false,
        fadeStartSeconds = 6, fadeDurationSeconds = 3, x = 0, y = -180,
    }
    ns.GetModuleDB = function() return db end
    ns.L = function(key) return key end
    local info
    ns.RegisterModule = function(key, data) info = data end
    local eventHandler
    ns.RegisterModuleEvents = function() end
    ns.UnregisterModuleEvents = function() end
    function ns.RegisterUnitModuleEvents(owner, events, fn) eventHandler = fn end
    function ns.UnregisterUnitModuleEvents() end
    ns.Compat.GetSharedMedia = function() return nil end
    local buttons = {}
    local main = newWidget("Frame")
    CreateFrame = function(kind)
        if kind == "Frame" then return main end
        local w = newWidget(kind)
        if kind == "Button" then buttons[#buttons + 1] = w end
        return w
    end
    C_Spell = {
        GetSpellTexture = function(id) return 1000 + id end,
        GetSpellInfo = function(id) return { name = "Spell" .. id } end,
    }
    local tickers, wakes, tickerCreates, wakeCreates = {}, {}, 0, 0
    C_Timer = {}
    function C_Timer.NewTicker(interval, callback)
        tickerCreates = tickerCreates + 1
        local t = { interval = interval, callback = callback, cancelled = false }
        function t:Cancel() self.cancelled = true end
        tickers[#tickers + 1] = t
        return t
    end
    function C_Timer.NewTimer(delay, callback)
        wakeCreates = wakeCreates + 1
        local t = { delay = delay, callback = callback, cancelled = false }
        function t:Cancel() self.cancelled = true end
        wakes[#wakes + 1] = t
        return t
    end
    ns.GCDService = { GetSnapshot = function() return { startTime = clock, duration = 1.5 } end }
    loadModule("QFXAddonManager_Toolbox_Combat/HudTools/GCDHistory.lua", ns)

    info.OnEnable(info, db)
    assert(info and eventHandler and main:IsShown() == false)
    assert(tickerCreates == 0 and wakeCreates == 0)
    local function Cast(guid, spellID)
        eventHandler("UNIT_SPELLCAST_SUCCEEDED", "player", guid, spellID)
    end

    Cast("cast-1", 100)
    assert(wakeCreates == 1 and tickerCreates == 0, "a young icon sleeps until its first fade step")
    assert(math.abs(wakes[1].delay - 6.2) < 0.0001)
    assert(#buttons == 8 and buttons[1].entry.spellID == 100 and buttons[1]:IsShown())

    clock = 7.2
    wakes[1].callback()
    assert(tickerCreates == 1 and wakes[1].cancelled == false)
    local firstTicker = tickers[1]
    assert(buttons[1].alpha and buttons[1].alpha < 1 and buttons[1].alpha > 0, "the first fade step updates alpha")

    clock = 7.3
    Cast("cast-2", 101)
    clock = 7.4
    Cast("cast-3", 102)
    assert(tickerCreates == 1, "new successful casts reuse the active fade ticker")
    assert(firstTicker == tickers[1] and not firstTicker.cancelled)
    assert(main:IsShown() and buttons[1].entry.spellID == 102 and buttons[2].entry.spellID == 101
        and buttons[3].entry.spellID == 100,
        string.format("each new icon refreshes and rebuilds the displayed sequence: shown=%s ids=%s,%s,%s ticker=%d",
            tostring(main:IsShown()), tostring(buttons[1].entry and buttons[1].entry.spellID),
            tostring(buttons[2].entry and buttons[2].entry.spellID), tostring(buttons[3].entry and buttons[3].entry.spellID),
            tickerCreates))
    assert(buttons[1]:IsShown() and buttons[2]:IsShown() and buttons[3]:IsShown())
    assert(buttons[1].alpha == 1 and buttons[2].alpha == 1 and buttons[3].alpha < 1)
    local beforeTickAlpha = buttons[3].alpha

    clock = 8.4
    firstTicker.callback()
    assert(tickerCreates == 1 and not firstTicker.cancelled)
    assert(buttons[3].alpha < beforeTickAlpha, "the retained ticker keeps stepping the fade")

    clock = 10.4
    firstTicker.callback()
    assert(firstTicker.cancelled, "the old fade ticker retires with its fade group")
    assert(wakeCreates == 2 and tickerCreates == 1, "newer icons schedule one wake timer for their own fade")
    assert(#buttons >= 2 and buttons[1].entry.spellID == 102 and buttons[2].entry.spellID == 101,
        string.format("post-expiry ids=%s,%s,%s", tostring(buttons[1].entry and buttons[1].entry.spellID),
            tostring(buttons[2].entry and buttons[2].entry.spellID), tostring(buttons[3].entry and buttons[3].entry.spellID)))
    assert(buttons[1]:IsShown() and buttons[2]:IsShown() and not buttons[3]:IsShown(),
        "expiry rebuilds the visible layout after removing the oldest icon")
    assert(not buttons[1].alpha or buttons[1].alpha == 1)

    clock = 13.6
    wakes[2].callback()
    assert(tickerCreates == 2 and not tickers[2].cancelled, "the wake timer starts the next fade group")
    -- Becoming hidden cleans up both ticker and wake work. A successful cast
    -- while hidden must not restart them; showing the frame again resumes from
    -- the entries that still have fade work.
    db.combatOnly = true
    eventHandler("PLAYER_REGEN_ENABLED")
    assert(not main:IsShown() and tickers[2].cancelled, "hiding the history stops an active fade ticker")
    clock = 13.7
    Cast("cast-4", 103)
    assert(not main:IsShown() and tickerCreates == 2 and wakeCreates == 2,
        "successful casts while hidden do not create invisible timers")
    InCombatLockdown = function() return true end
    eventHandler("PLAYER_REGEN_DISABLED")
    assert(main:IsShown() and tickerCreates == 3 and not tickers[3].cancelled,
        "showing the frame resumes one ticker for still-active fades")
    info.OnDisable(info, db)
    assert(tickers[3].cancelled)
    assert(not main:IsShown())
end)

-- 3. MythicPlusTools: permanent UI callbacks stay dormant after disable. -----------
test("MythicPlusTools permanent hooks and already queued timers are inert while disabled", function()
    resetCommon()
    local ns = {}
    ns.Compat = loadCompat(ns)
    local info
    local db = { enabled = true, abbreviate = true, showBest = true, showRating = true, bestKey = true }
    ns.GetModuleDB = function() return db end
    ns.DungeonData = { maps = { [1] = { abbr = "TST", ports = {} } } }
    ns.Util = { L = function(key) return key end }
    ns.L = function(key) return key end
    ns.GetModuleDefaults = function() return {} end
    local overlay = { hidden = {}, updated = {} }
    function overlay:Init(ctx) self.ctx = ctx end
    function overlay:Hide(icon) self.hidden[#self.hidden + 1] = icon end
    function overlay:Update(icon, dbArg, rating) self.updated[#self.updated + 1] = icon end
    ns.MythicPlusIconOverlay = overlay
    ns.RegisterModule = function(key, data) info = data end
    local registeredEvents
    ns.RegisterModuleEvents = function(owner, events, fn) registeredEvents = { owner = owner, events = events, fn = fn } end
    ns.UnregisterModuleEvents = function(owner, events) registeredEvents = nil end
    local after = {}
    C_Timer = { After = function(delay, callback) after[#after + 1] = { delay = delay, callback = callback } end }
    local iconA, iconB = { name = "A" }, { name = "B" }
    local challengeHooks, pveHooks = {}, {}
    local ChallengesFrame = { DungeonIcons = { [iconA] = iconA, [iconB] = iconB } }
    function ChallengesFrame:HookScript(name, fn) challengeHooks[name] = fn end
    function ChallengesFrame:Update() self.nativeUpdates = (self.nativeUpdates or 0) + 1 end
    local PVEFrame = { shown = true }
    function PVEFrame:IsShown() return self.shown end
    function PVEFrame:HookScript(name, fn) pveHooks[name] = fn end
    function PVEFrame:Hide() self.shown = false end
    rawset(_G, "ChallengesFrame_Update", function() globalUpdateCalls = (globalUpdateCalls or 0) + 1 end)
    rawset(_G, "PVEFrame_ShowFrame", function(frameType) selfCalls = (selfCalls or 0) + 1 end)
    rawset(_G, "ChallengesFrame", ChallengesFrame)
    rawset(_G, "PVEFrame", PVEFrame)
    hooksecurefunc = function(target, name, callback)
        local obj = target
        if type(target) == "string" then obj = _G; callback = name; name = target end
        local original = assert(obj[name])
        obj[name] = function(...)
            local results = table.pack(original(...))
            callback(...)
            return table.unpack(results, 1, results.n)
        end
    end

    loadModule("QFXAddonManager_Toolbox_Combat/MythicPlus/MythicPlusTools.lua", ns)
    info.OnEnable(info, db)
    assert(after[1] and after[2], "enabled lifecycle schedules the debounced update and weekly check")
    assert(challengeHooks.OnShow and pveHooks.OnShow)
    -- Disable without running either queued callback, then exercise every permanent
    -- entry point and drain the old closures.
    info.OnDisable(info, db)
    assert(registeredEvents == nil)
    assert(#overlay.hidden == 2, "disable restores native icon overlays once")
    info.OnDisable(info, db)
    info.ApplySettings(info, { enabled = false })
    assert(#overlay.hidden == 2, "repeated disabled lifecycle calls are idempotent")
    local queued = #after
    assert(queued == 2)
    for i = 1, queued do after[i].callback() end
    ChallengesFrame:Update()
    ChallengesFrame_Update()
    challengeHooks.OnShow()
    pveHooks.OnShow()
    PVEFrame_ShowFrame("ChallengesFrame")
    assert(#after == queued, "disabled hooks and pre-disable timers must not schedule more work")
    assert(#overlay.hidden == 2 and #overlay.updated == 0,
        "disabled callbacks must not walk or update dungeon icons")
end)

-- 4. AutoSkipQuietDialogs: default-off does not patch movie playback. --------------
test("AutoSkipQuietDialogs installs only when enabled and restores only its own movie wrapper", function()
    resetCommon()
    local ns = {}
    ns.Compat = loadCompat(ns)
    local info
    local db = { enabled = false, skipCinematics = true, skipMovies = true, hideTalkingHead = true,
        muteTalkingHead = true, onlyInInstance = false, pauseOnModifier = false, skipStoryGossip = false }
    ns.GetModuleDB = function() return db end
    ns.L = function(key) return key end
    ns.GetModuleDefaults = function() return {} end
    ns.RegisterModule = function(key, data) info = data end
    local originalCalls = 0
    function MovieFrame_PlayMovie(...) originalCalls = originalCalls + 1; return "played", ... end
    local originalMovie = MovieFrame_PlayMovie
    local cinematicHooks = {}
    local behind, talkingPlays, cinemaStops, soundStops, hides = 0, 0, 0, 0, 0
    CinematicFrame = { IsShown = function() return true end }
    function CinematicFrame:HookScript(name, fn) cinematicHooks[name] = fn end
    local th = { voHandle = 42 }
    function th:PlayCurrent() talkingPlays = talkingPlays + 1; return "started" end
    function th:Hide() hides = hides + 1 end
    TalkingHeadFrame = th
    hooksecurefunc = function(target, name, callback)
        local original = target[name]
        target[name] = function(...)
            local results = table.pack(original(...))
            callback(...)
            return table.unpack(results, 1, results.n)
        end
    end
    function CinematicFrame_CancelCinematic() cinemaStops = cinemaStops + 1; return true end
    function CinematicFinished() behind = behind + 1; return true end
    function StopSound(handle) soundStops = soundStops + 1; assert(handle == 42) end
    local timers, frames = {}, {}
    C_Timer = { After = function(delay, cb) timers[#timers + 1] = { delay = delay, cb = cb } end }
    CreateFrame = function(kind)
        assert(kind == "Frame")
        local f = newWidget(kind)
        f.events = {}
        function f:RegisterEvent(event) self.events[event] = true end
        function f:UnregisterAllEvents() self.events = {} end
        frames[#frames + 1] = f
        return f
    end

    loadModule("QFXAddonManager_Toolbox_Daily/AutoTools/AutoSkipQuietDialogs.lua", ns)
    info.OnInitialize(info, db)
    info.ApplySettings(info, db)
    assert(#frames == 0, "disabled initialization does not create frames")
    assert(rawget(_G, "MovieFrame_PlayMovie") == originalMovie and not cinematicHooks.OnShow)
    assert(th.PlayCurrent() == "started" and talkingPlays == 1 and hides == 0)

    db.enabled = true
    info.OnEnable(info, db)
    assert(#frames == 1 and cinematicHooks.OnShow and rawget(_G, "MovieFrame_PlayMovie") ~= originalMovie)
    assert(frames[1].events.CINEMATIC_START and frames[1].events.PLAY_MOVIE)
    local skipped, skipDetail = rawget(_G, "MovieFrame_PlayMovie")("argument")
    assert(skipped == true, string.format("enabled movie skip: result=%s detail=%s cin=%s orig=%s behind=%s",
        tostring(skipped), tostring(skipDetail), tostring(type(CinematicFinished)), tostring(originalCalls), tostring(behind)))
    assert(originalCalls == 0 and behind == 1, "enabled wrapper uses the normal skip path")
    db.skipMovies = false
    local result, passedArg = rawget(_G, "MovieFrame_PlayMovie")("argument")
    assert(result == "played" and passedArg == "argument" and originalCalls == 1,
        "disabled skip option forwards the original movie call and arguments")
    cinematicHooks.OnShow()
    assert(cinemaStops == 1, "enabled cinematic hook cancels through the client path")
    assert(th.PlayCurrent() == "started" and hides == 1, "enabled talking-head hook hides the frame")
    assert(#timers == 1 and timers[1].delay == 0.025)
    timers[1].cb()
    assert(soundStops == 1)

    local installedWrapper = rawget(_G, "MovieFrame_PlayMovie")
    db.enabled = false
    info.OnDisable(info, db)
    assert(rawget(_G, "MovieFrame_PlayMovie") == originalMovie, "disable restores the exact original function")
    assert(next(frames[1].events) == nil)
    local stopsBefore, hidesBefore, behindBefore = cinemaStops, hides, behind
    cinematicHooks.OnShow()
    assert(th.PlayCurrent() == "started" and hides == hidesBefore)
    assert(stopsBefore == cinemaStops)
    -- A caller that cached our wrapper must get transparent forwarding even if
    -- it invokes that closure after disable (and even with stale enabled flags).
    db.enabled = true
    local result2, arg2 = installedWrapper("cached")
    assert(result2 == "played" and arg2 == "cached" and originalCalls == 2 and behind == behindBefore)

    -- Re-enable, then replace the global with a third-party function. Uninstall
    -- must not clobber that newer function.
    info.OnEnable(info, db)
    local ours = rawget(_G, "MovieFrame_PlayMovie")
    local function external(...) return "external", ... end
    rawset(_G, "MovieFrame_PlayMovie", external)
    db.enabled = false
    info.OnDisable(info, db)
    assert(rawget(_G, "MovieFrame_PlayMovie") == external)
    local r, a = ours("cached-after-replace")
    assert(r == "played" and a == "cached-after-replace", "inactive cached wrapper forwards its captured original")
    db.skipMovies = true
    db.enabled = true
    info.OnEnable(info, db)
    assert(rawget(_G, "MovieFrame_PlayMovie") ~= external)
    assert(rawget(_G, "MovieFrame_PlayMovie")("next") == true)
    db.enabled = false
    info.OnDisable(info, db)
    assert(rawget(_G, "MovieFrame_PlayMovie") == external)
    info.ApplySettings(info, db)
    assert(rawget(_G, "MovieFrame_PlayMovie") == external)
end)

-- 5. MerchantExpand: unchanged native refreshes rebind only dynamic slots. --------
test("MerchantExpand caches unchanged layout, rebinds generated slots, and re-applies on page/settings changes", function()
    resetCommon()
    local ns = {}
    ns.Compat = loadCompat(ns)
    local info
    local db = { enabled = true, expand = true, columns = 3, nameFontSize = 11 }
    ns.GetModuleDB = function() return db end
    ns.GetModuleDefaults = function() return {} end
    ns.RegisterModule = function(key, data) info = data end
    local knownRefresh, knownHide, knownInvalidates = 0, 0, 0
    ns.MerchantKnown = {
        Refresh = function() knownRefresh = knownRefresh + 1 end,
        Hide = function() knownHide = knownHide + 1 end,
        Invalidate = function() knownInvalidates = knownInvalidates + 1; return true end,
        NeedsItemData = function() return true end,
    }
    issecretvalue = function() return false end
    C_AddOns = { IsAddOnLoaded = function() return false end }
    local eventFrame = newWidget("Frame")
    eventFrame.events = {}
    function eventFrame:RegisterEvent(event) self.events[event] = true end
    function eventFrame:UnregisterEvent(event) self.events[event] = nil end
    function eventFrame:UnregisterAllEvents() self.events = {} end
    local slots = {}
    local slotWrites, auxWrites, fontSetCount = 0, 0, 0
    local function makeFont(initialSize)
        local fs = newWidget("FontString")
        fs.text = ""
        fs.fontPath, fs.fontSize, fs.fontFlags = "Fonts\\MOCK.TTF", initialSize or 12, ""
        function fs:GetFont() return self.fontPath, self.fontSize, self.fontFlags end
        function fs:SetFont(path, size, flags)
            self.fontPath, self.fontSize, self.fontFlags = path, size, flags
            fontSetCount = fontSetCount + 1
        end
        function fs:SetText(value) self.text = tostring(value or "") end
        return fs
    end
    local function makeSlot(index)
        local slot = newWidget("Button")
        slot.slotName = "MerchantItem" .. index
        function slot:GetName() return self.slotName end
        slot.width, slot.height = 152, 48
        slot.top = index == 3 and 377 or 425
        slot.left = index == 2 and 278 or 118
        slot:SetPoint("CENTER", nil, nil, 0, 0)
        slot.Name = makeFont(12)
        local button = newWidget("Button")
        button:SetPoint("CENTER", nil, nil, 0, 0)
        function button:SetID(id) self.id = id end
        button.Icon = newWidget("Texture")
        slot.ItemButton = button
        function slot:GetLeft() return self.left end
        function slot:GetTop() return self.top end
        function slot:GetBottom() return self.top - self.height end
        local clear, setPoint = slot.ClearAllPoints, slot.SetPoint
        function slot:ClearAllPoints() slotWrites = slotWrites + 1; return clear(self) end
        function slot:SetPoint(...) slotWrites = slotWrites + 1; return setPoint(self, ...) end
        return slot
    end
    for index = 1, 12 do
        slots[index] = makeSlot(index)
        rawset(_G, "MerchantItem" .. index, slots[index])
    end
    local merchant = newWidget("Frame")
    merchant.shown, merchant.selectedTab, merchant.page = true, 1, 1
    merchant.width, merchant.height, merchant.left, merchant.top = 334, 480, 100, 500
    function merchant:GetWidth() return self.width end
    function merchant:SetWidth(value) self.width = value end
    function merchant:GetLeft() return self.left end
    function merchant:GetTop() return self.top end
    function merchant:IsShown() return self.shown end
    function merchant:SetHeight(value) self.height = value end
    rawset(_G, "MerchantFrame", merchant)
    rawset(_G, "MERCHANT_ITEMS_PER_PAGE", 10)
    local pageText = newWidget("FontString")
    function pageText:GetBottom() return 377 end
    local pageClear, pageSet = pageText.ClearAllPoints, pageText.SetPoint
    function pageText:ClearAllPoints() auxWrites = auxWrites + 1; return pageClear(self) end
    function pageText:SetPoint(...) auxWrites = auxWrites + 1; return pageSet(self, ...) end
    rawset(_G, "MerchantPageText", pageText)
    local affordable = 30
    function GetMerchantNumItems() return affordable end
    local itemInfoCalls = 0
    C_MerchantFrame = {
        GetItemInfo = function(index)
            itemInfoCalls = itemInfoCalls + 1
            return { name = "Item" .. index, texture = 1000 + index, numAvailable = 5,
                price = index, hasExtendedCost = false, hasItem = true, isBound = false, stackCount = 1 }
        end,
        IsMerchantItemRefundable = function() return false end,
    }
    CreateFrame = function(kind, name, parent, template)
        if kind == "Frame" then return eventFrame end
        assert(kind == "Button" and template == "MerchantItemTemplate", "unexpected merchant frame creation")
        local index = assert(tonumber(name:match("MerchantItem(%d+)$")))
        local slot = makeSlot(index)
        slots[index] = slot
        rawset(_G, name, slot)
        return slot
    end
    local timers = {}
    C_Timer = { After = function(delay, callback)
        timers[#timers + 1] = { delay = delay, callback = callback }
    end }
    local nativeUpdates, merchantHook = 0, nil
    hooksecurefunc = function(name, callback)
        assert(name == "MerchantFrame_Update")
        merchantHook = callback
    end
    rawset(_G, "MerchantFrame_Update", function()
        nativeUpdates = nativeUpdates + 1
        if merchantHook then merchantHook() end
    end)
    local previousMerchantFrame = MerchantFrame
    assert(type(previousMerchantFrame) == "table" and type(MerchantFrame_Update) == "function")
    loadModule("QFXAddonManager_Toolbox_Daily/Optional/MerchantExpand.lua", ns)

    info.OnEnable(info, db)
    assert(#timers == 1 and timers[1].delay == 0)
    timers[1].callback()
    -- First expansion performs the complete layout and creates the missing 13..15.
    assert(MERCHANT_ITEMS_PER_PAGE == 15 and merchant.width == 494, "three-column expansion uses measured spacing")
    assert(#slots == 15 and slots[13] and slots[15] and slots[15].ItemButton.id == 15)
    assert(slotWrites == 30 and auxWrites == 2 and knownRefresh == 1 and itemInfoCalls == 5)
    assert(slots[15].Name.text == "Item15" and slots[15].Name.fontSize == 11)
    assert(#timers == 2 and timers[2].delay == 0.15)
    local baseline = { slotWrites = slotWrites, auxWrites = auxWrites, knownRefresh = knownRefresh,
        fontSetCount = fontSetCount, itemInfoCalls = itemInfoCalls, timers = #timers }
    -- The delayed skin correction is a no-op when the actual geometry still matches.
    timers[2].callback()
    assert(slotWrites == baseline.slotWrites and auxWrites == baseline.auxWrites and knownRefresh == baseline.knownRefresh)
    assert(itemInfoCalls == baseline.itemInfoCalls)

    -- An ordinary native refresh with identical settings/page/layout skips all
    -- page-wide Arrange/Font/Known/aux passes but still rebinds 11..15.
    -- Re-wrap via the saved fixture; the module hook is already captured.
    rawset(_G, "MerchantFrame_Update", function()
        nativeUpdates = nativeUpdates + 1
        merchantHook()
    end)
    local nativeBefore = nativeUpdates
    MerchantFrame_Update()
    assert(nativeUpdates == nativeBefore + 1)
    assert(slotWrites == baseline.slotWrites and auxWrites == baseline.auxWrites
        and knownRefresh == baseline.knownRefresh and fontSetCount == baseline.fontSetCount,
        "unchanged native refresh must not rerun full geometry/font/known/aux layout")
    assert(itemInfoCalls == baseline.itemInfoCalls + 5, "generated slots 11..15 are rebound on every native refresh")
    assert(#timers == baseline.timers, "unchanged native refresh does not arm another delayed correction timer")

    -- A native/skin pass that resets even a stock-slot anchor is detected by
    -- the lightweight geometry check and repaired without repeating font or
    -- known-item passes or arming another delayed timer.
    slots[1].point, slots[1].pointTarget, slots[1].relativePoint = "TOPLEFT", merchant, "TOPLEFT"
    slots[1].x, slots[1].y = 999, 0
    MerchantFrame_Update()
    assert(slotWrites == baseline.slotWrites + 30 and auxWrites == baseline.auxWrites + 2,
        "detected slot drift is repaired")
    assert(knownRefresh == baseline.knownRefresh and fontSetCount == baseline.fontSetCount
        and itemInfoCalls == baseline.itemInfoCalls + 10 and #timers == baseline.timers)
    baseline = { slotWrites = slotWrites, auxWrites = auxWrites, knownRefresh = knownRefresh,
        fontSetCount = fontSetCount, itemInfoCalls = itemInfoCalls, timers = #timers }

    -- A page change is a full refresh: slots and known badges must update.
    merchant.page = 2
    MerchantFrame_Update()
    assert(slotWrites == baseline.slotWrites + 30 and auxWrites == baseline.auxWrites + 2
        and knownRefresh == baseline.knownRefresh + 1 and itemInfoCalls == baseline.itemInfoCalls + 5,
        "page changes rebuild layout and refresh known-item overlays")
    assert(#timers == baseline.timers + 1, "the new full layout arms its skin-drift correction once")
    timers[#timers].callback()
    baseline = { slotWrites = slotWrites, auxWrites = auxWrites, knownRefresh = knownRefresh,
        fontSetCount = fontSetCount, itemInfoCalls = itemInfoCalls, timers = #timers }

    -- A settings signature change (3 -> 4 columns) goes through the normal queued
    -- sync: missing slots are created, layout is recomputed and generated slots
    -- are rebound from page one.
    merchant.page = 1
    db.columns = 4
    info.ApplySettings(info, db)
    assert(#timers == baseline.timers + 1 and timers[#timers].delay == 0)
    timers[#timers].callback()
    assert(MERCHANT_ITEMS_PER_PAGE == 20 and merchant.width == 654 and #slots == 20 and slots[20].ItemButton.id == 20)
    assert(slotWrites == baseline.slotWrites + 40 and auxWrites == baseline.auxWrites + 2
        and knownRefresh == baseline.knownRefresh + 1 and itemInfoCalls == baseline.itemInfoCalls + 10,
        "four-column settings rebuild the full page and rebind ten generated slots")
    assert(slots[20].Name.text == "Item20")

    -- Closing the matching native window restores the stock width/fonts and hides
    -- generated slots; a following disabled lifecycle is a safe no-op.
    info.OnDisable(info, db)
    assert(merchant.width == 334 and #eventFrame.events == 0)
    assert(slots[20]:IsShown() == false and slots[12].Name.fontSize == 12)
    info.OnDisable(info, db)
end)

-- 6. Removed dead indirections stay gone while their live APIs remain. -------------
test("dead spell-name and raid wrapper chains are removed without deleting live actions or shared audio", function()
    local function source(path)
        local file = assert(io.open(path, "rb"))
        local text = file:read("*a")
        file:close()
        return text
    end
    local teleportSource = source("QFXAddonManager_Toolbox_Combat/MythicPlus/MythicPlusTeleport.lua")
    for _, name in ipairs({ "GetSpellIDByName", "RebuildSpellNameLookup", "AddSpellNameLookup",
        "TELEPORT_SPELL_NAME_TO_ID", "TELEPORT_SPELL_IDS", "ADDITIONAL_KEYSTONE_TELEPORT_SPELLS" }) do
        assert(not teleportSource:find(name, 1, true), "removed teleport lookup remains: " .. name)
    end
    for _, name in ipairs({ "function Teleport:GetSpellName", "function Teleport:GetCooldownText",
        "function Teleport:GetSpellIDs", "function Teleport:SelectSpell" }) do
        assert(teleportSource:find(name, 1, true), "live teleport API missing: " .. name)
    end
    local raid = source("QFXAddonManager_Toolbox_Combat/HudTools/RaidModule.lua")
    local panel = source("QFXAddonManager_Toolbox_Combat/HudTools/RaidPanel.lua")
    local secure = source("QFXAddonManager_Toolbox_Combat/HudTools/SecureActions.lua")
    local combined = raid .. panel .. secure
    for _, name in ipairs({ "CanUseTargetMarker", "CanUseWorldMarker", "GetCachedWorldUsable", "CanStartReadyCheck",
        "RequestSecureRefresh", "ApplyPendingSecureRefresh", "RefreshVisualState" }) do
        assert(not combined:find(name, 1, true), "zero-call raid wrapper remains: " .. name)
    end
    for _, name in ipairs({ "function RM.GetRestrictionReason", "function RM.CanStartCountdown",
        "function RM.RequestVisualRefresh", "function RM.ApplyMarkerSecureAttributes", "function RM.ValidateMarkerSecureAttributes",
        "function RM.ApplyPendingChanges", "function RM.CreateMarkerActionButton", "function RM.CreateClearActionButton" }) do
        local found = raid:find(name, 1, true) or panel:find(name, 1, true) or secure:find(name, 1, true)
        assert(found, "live raid API missing: " .. name)
    end

    local ns = {}
    ns.Compat = {
        Call = function(fn, ...)
            local packed = table.pack(pcall(fn, ...))
            if packed[1] then return table.unpack(packed, 2, packed.n) end
        end,
        SafeNumber = function(value, fallback)
            local number = tonumber(value)
            if number == nil then return fallback end
            return number
        end,
        IsSpellKnown = function() return true end,
    }
    ns.DungeonData = { maps = { [99] = { ports = { 777 } } } }
    ns.L = function(key) return key end
    ns.GetModuleDefaults = function() return {} end
    local Teleport
    ns.RegisterModule = function() end
    -- Load the retained teleport API without loading the M+ panel module.
    local body
    assert(loadfile("QFXAddonManager_Toolbox_Combat/MythicPlus/MythicPlusTeleport.lua"))(
        "QFXAddonManager", { ToolboxRuntime = { AddFile = function(_, _, fn) body = fn end } })
    local previousNS = rawget(_G, "QFXAddonManagerToolboxNS")
    rawset(_G, "QFXAddonManagerToolboxNS", ns)
    assert(body)("QFXAddonManager", ns)
    rawset(_G, "QFXAddonManagerToolboxNS", previousNS)
    Teleport = assert(ns.MythicPlusTeleport)
    assert(Teleport.GetSpellIDByName == nil and Teleport.RebuildSpellNameLookup == nil and Teleport.AddSpellNameLookup == nil)
    assert(Teleport:GetSpellIDs(99)[1] == 777 and Teleport:SelectSpell(99) == 777)
    C_Spell = {
        GetSpellName = function(id) if id == 777 then return "Teleport: Test" end return nil end,
        GetSpellCooldown = function(id)
            if id == 777 then return { startTime = 10, duration = 30 } end
        end,
    }
    GetTime = function() return 15 end
    SecondsToTime = function(value) return tostring(value) .. "s" end
    Teleport:Init({})
    assert(Teleport:GetSpellName(777) == "Teleport: Test")
    assert(Teleport:GetCooldownText(777) == "25s")

    local sharedSource = source("QFXAddonManager_Toolbox_Daily/Optional/SharedAudio.lua")
    assert(not sharedSource:find("PlaySoundName", 1, true), "uncalled SharedAudio.PlaySoundName must stay removed")
    for _, file in ipairs({
        "QFXAddonManager_Toolbox_Combat/HudTools/RangeToTarget.lua",
        "QFXAddonManager_Toolbox_Combat/HudTools/GCDHistory.lua",
        "QFXAddonManager_Toolbox_Combat/HudTools/RaidModule.lua",
        "QFXAddonManager_Toolbox_Combat/HudTools/RaidPanel.lua",
        "QFXAddonManager_Toolbox_Combat/HudTools/SecureActions.lua",
        "QFXAddonManager_Toolbox_Combat/MythicPlus/MythicPlusTools.lua",
        "QFXAddonManager_Toolbox_Daily/Optional/SharedAudio.lua",
        "QFXAddonManager_Toolbox_Daily/Optional/PlayerDeathAlert.lua",
        "QFXAddonManager_Toolbox_Daily/Optional/MerchantExpand.lua",
    }) do
        local text = source(file)
        assert(not text:find("local function IsSecret", 1, true), "local secret wrapper remains: " .. file)
        assert(not text:find("type(issecretvalue)", 1, true), "raw secret predicate remains: " .. file)
    end
end)

-- 7. SharedAudio keeps its real callers; death voice preview/playback share one path.
test("SharedAudio drops uncalled PlaySoundName and PlayerDeathAlert uses the shared playback/fallback path", function()
    resetCommon()
    local ns = {}
    ns.Compat = loadCompat(ns)
    local secretPath = {}
    issecretvalue = function(value) return value == secretPath end
    local media = { fetched = {} }
    function media:Fetch(kind, name)
        self.fetched[#self.fetched + 1] = { kind, name }
        if name == "SecretSound" then return secretPath end
        if name == "MissingSound" then return nil end
        return "Media\\" .. tostring(name) .. ".ogg"
    end
    function media:List(kind) if kind == "sound" then return { "SharedSound" } end return {} end
    ns.Compat.GetSharedMedia = function() return media end
    ns.L = function(key) return key end
    ns.GetModuleDefaults = function() return {} end
    ns.Util = {
        Trim = function(value)
            value = tostring(value or "")
            value = value:gsub("^%s+", "")
            value = value:gsub("%s+$", "")
            return value
        end,
    }
    loadModule("QFXAddonManager_Toolbox_Daily/Optional/SharedAudio.lua", ns)
    local Audio = assert(ns.OptionalAudio)
    assert(Audio.PlaySoundName == nil, "uncalled shared helper is removed")
    assert(Audio.ResolveSoundPath("builtin:raid_warning") == Audio.BUILTIN_SOUNDS.raid_warning)
    assert(Audio.ResolveSoundPath("SharedSound") == "Media\\SharedSound.ogg")
    assert(Audio.ResolveSoundPath("SecretSound") == nil, "secret media paths never reach Lua consumers")
    assert(Audio.ResolveSoundPath("MissingSound") == nil)
    local played = {}
    local playResult = true
    PlaySoundFile = function(path, channel)
        played[#played + 1] = { path, channel }
        return playResult
    end
    assert(Audio.PlaySoundPath("Media\\x.ogg") == true)
    playResult = false
    assert(Audio.PlaySoundPath("Media\\x.ogg") == false)
    playResult = true

    local db = {
        enabled = true, voiceEnabled = true, imageEnabled = false, voiceSource = "shared",
        voiceShared = "builtin:raid_warning", voiceCustomPath = "", imageSource = "shared",
        imageShared = "builtin:skull", imageCustomPath = "",
    }
    ns.GetModuleDB = function() return db end
    local info
    ns.RegisterModule = function(key, data) info = data end
    local speaks = {}
    TextToSpeechFrame = {
        Speak = function(_, text) speaks[#speaks + 1] = text; return true end,
    }
    loadModule("QFXAddonManager_Toolbox_Daily/Optional/PlayerDeathAlert.lua", ns)

    local buttons, voicePreview = {}, nil
    local function section(label)
        local s = {}
        function s:ButtonRow(rows)
            for _, row in ipairs(rows or {}) do buttons[row.text] = row.onClick end
        end
        function s:SearchPicker(text, getValue, setValue, options, opts)
            if text == "Shared voice" then voicePreview = opts and opts.onPreview end
        end
        setmetatable(s, { __index = function() return function() end end })
        return s
    end
    local page = {}
    function page:NewSection(label, desc) return section(label) end
    function page:AddSection() end
    local ui = {
        L = function(key) return key end,
        Colors = setmetatable({}, { __index = function() return {} end }),
    }
    for _, tab in ipairs(info.tabs) do tab.build(page, db, info, ui) end
    assert(type(buttons["Preview voice"]) == "function" and type(voicePreview) == "function")
    assert(type(buttons["Preview death alert"]) == "function")

    played, speaks, playResult = {}, {}, false
    buttons["Preview voice"]()
    assert(#played == 1 and played[1][1] == Audio.BUILTIN_SOUNDS.raid_warning and played[1][2] == "Master")
    assert(#speaks == 1 and speaks[1] == "You are dead")
    played, speaks, playResult = {}, {}, true
    buttons["Preview voice"]()
    assert(#played == 1 and #speaks == 0, "successful shared playback does not speak")
    played, speaks, playResult = {}, {}, false
    voicePreview("builtin:ready_check")
    assert(#played == 1 and played[1][1] == Audio.BUILTIN_SOUNDS.ready_check)
    assert(#speaks == 1 and speaks[1] == "You are dead",
        "shared voice picker preview uses the same spoken fallback as death playback")

    db.voiceSource, db.voiceCustomPath = "custom", "  Media\\custom.ogg  "
    played, speaks, playResult = {}, {}, true
    buttons["Preview voice"]()
    assert(#played == 1 and played[1][1] == "Media\\custom.ogg" and #speaks == 0)
    db.voiceEnabled = false
    played, speaks = {}, {}
    buttons["Preview voice"]()
    assert(#played == 0 and #speaks == 0, "voice-disabled death preview stays silent")
    played, speaks, playResult = {}, {}, true
    voicePreview("builtin:ready_check")
    assert(#played == 1 and #speaks == 0, "explicit shared picker preview still previews while death voice is off")
end)

print(string.format("PASS %d lifecycle tests", #passed))
