-- Run with: lua tests/test_cleanup_contract.lua
local function expect(condition, message)
    if not condition then error(message or "expectation failed", 2) end
end

local function readFile(path)
    local file = assert(io.open(path, "r"))
    local text = file:read("*a")
    file:close()
    return text
end

local function occurrences(text, needle)
    local count, start = 0, 1
    while true do
        local first, last = text:find(needle, start, true)
        if not first then return count end
        count = count + 1
        start = last + 1
    end
end

local function loadRegistered(path, host, ns)
    local callback
    local previous = host.ToolboxRuntime.AddFile
    host.ToolboxRuntime.AddFile = function(_, _, fn) callback = fn end
    assert(loadfile(path))("QFXAddonManager", host)
    host.ToolboxRuntime.AddFile = previous
    expect(type(callback) == "function", "missing registered callback: " .. path)
    return callback("QFXAddonManager", ns)
end

-- ---------------------------------------------------------------------------
-- 1. Dead locale keys, identity English entries, and dynamic whitelist.
-- ---------------------------------------------------------------------------
local REMOVED_BUILTIN_KEYS = {
    "Ambience", "Hidden", "Chat Edit Box",
    "Enable the QFX dark native-text chat shortcut bar.",
    "Place the chat edit box above or below the chat bar.",
    "Align fixed-width edit boxes to the left or right edge of the chat bar.",
    "Reset This Mode Layout", "Keystone", "No keystone found.", "Show preview", "Open options",
    "Independent position marker and GCD ring.",
    "Change color when out of attack range", "Solid", "Clear Marker Short", "Grid",
}
local ENGLISH_IDENTITY_KEYS = {
    "Auto Quest",
    "Automatically accept and turn in quests, with separate Shift controls and quest filters.",
    "Auto Accept Quests", "Auto Turn In Quests",
    "Ignore Low Level Quests", "Ignore Older Expansion Quests",
    "Hold Shift to Enable",
    "Auto Quest pauses in combat. Multiple reward choices and turn-ins that cost gold require manual confirmation.",
    "Use only one addon's quest automation at a time, including EUI's Auto Accept and Auto Turn In.",
    "Accept quests from NPC quest lists and quest detail pages.",
    "Leave NPCs offering multiple eligible quests for manual selection.",
    "Skip quests marked as trivial by the game.",
    "At maximum level, skip older expansion quests unless you are in Chromie Time.",
    "Hold Shift to pause. This turns off Hold Shift to Enable.",
    "Turn in completed quests when there is no reward choice or only one reward.",
    "A UI reload is required to fully apply these changes. Reload now?", "Reload Now",
    "Name / Value Gap", "Name Alignment", "Value Alignment", "Center Align",
    "Alignment applies within each column. For a compact gap, use right-aligned names and left-aligned values.",
    "Current Spec Value",
}
local ENGLISH_UI_OVERRIDES = {
    "Prevent Multi Quest Accept", "Hold Shift to Skip",
    "Run only while Shift is held. This turns off Hold Shift to Skip.",
    "CVar Presets, Combat Numbers, Lag Tolerance, and Map Entrances are enabled by default. Macro UI Enhancement and Merchant Page Expand are disabled by default.",
}
local DISPLAY_KEYS = {
    "Armor Display", "Dodge Display", "Parry Display", "Block Display", "Defense Display",
}
local STRATA_KEYS = {
    "Strata: BACKGROUND", "Strata: LOW", "Strata: MEDIUM", "Strata: HIGH",
    "Strata: DIALOG", "Strata: FULLSCREEN", "Strata: FULLSCREEN_DIALOG", "Strata: TOOLTIP",
}
local WHISPER_KEYS = {
    "WHISPER_HISTORY_BNET_REPLY_UNAVAILABLE", "WHISPER_HISTORY_BN_PREFIX",
    "WHISPER_HISTORY_CLEARED", "WHISPER_HISTORY_CLEAR_CONFIRM",
    "WHISPER_HISTORY_COMBAT_BLOCKED", "WHISPER_HISTORY_CONFLICT",
    "WHISPER_HISTORY_DATE_FORMAT", "WHISPER_HISTORY_DISABLED_COMMAND",
    "WHISPER_HISTORY_DRAG", "WHISPER_HISTORY_DRAG_LOCKED", "WHISPER_HISTORY_EMPTY",
    "WHISPER_HISTORY_HELP_1", "WHISPER_HISTORY_HELP_2",
    "WHISPER_HISTORY_HELP_3", "WHISPER_HISTORY_HELP_4",
    "WHISPER_HISTORY_READ_TAG", "WHISPER_HISTORY_SAYS_TO_YOU", "WHISPER_HISTORY_TIME_FORMAT",
    "WHISPER_HISTORY_TITLE", "WHISPER_HISTORY_TOTAL_COUNT", "WHISPER_HISTORY_UNREAD_COUNT",
    "WHISPER_HISTORY_WINDOW_DRAG_UNLOCKED", "WHISPER_HISTORY_WINDOW_TITLE",
}

local function countKeys(value)
    local count = 0
    for _ in pairs(value) do count = count + 1 end
    return count
end

local function loadDictionaries(selected)
    local ns = { LOCALES = {} }
    ns.RegisterLocale = function(locale, entries) ns.LOCALES[locale] = entries end
    ns.GetResolvedLocale = function() return selected end
    _G.QFXAddonManagerToolboxNS = ns
    for _, locale in ipairs({ "enUS", "zhCN", "zhTW" }) do
        assert(loadfile("QFXAddonManager/Toolbox/Locale/" .. locale .. ".lua"))(
            "QFXAddonManager_Locale", {})
    end
    function ns.L(key)
        local active = ns.LOCALES[selected]
        return (active and active[key]) or (ns.LOCALES.enUS and ns.LOCALES.enUS[key]) or key
    end
    return ns
end

local selectedLocales = {}
for _, selected in ipairs({ "zhCN", "zhTW", "enUS", "deDE" }) do
    local ns = loadDictionaries(selected)
    local registration = selected == "deDE" and "enUS" or selected
    expect(countKeys(ns.LOCALES) == 1 and ns.LOCALES[registration],
        "only the selected/default dictionary registers: " .. selected)
    local dictionary = ns.LOCALES[registration]
    expect(countKeys(dictionary) == ((selected == "enUS" or selected == "deDE") and 154 or 810),
        "unexpected dictionary size: " .. selected)
    selectedLocales[selected] = ns
    for _, key in ipairs(REMOVED_BUILTIN_KEYS) do
        expect(dictionary[key] == nil, selected .. " still contains dead key: " .. key)
        expect(ns.L(key) == key, selected .. " removed key must use the key fallback: " .. key)
    end
    if registration == "enUS" then
        for _, key in ipairs(ENGLISH_IDENTITY_KEYS) do
            expect(dictionary[key] == nil, "identity enUS override was not removed: " .. key)
            expect(ns.L(key) == key, "identity removal changed enUS/fallback output: " .. key)
        end
        for _, key in ipairs(ENGLISH_UI_OVERRIDES) do
            expect(type(dictionary[key]) == "string" and dictionary[key] ~= key,
                "missing intentional English UI override: " .. key)
        end
    else
        for _, key in ipairs(ENGLISH_IDENTITY_KEYS) do
            expect(type(dictionary[key]) == "string" and dictionary[key] ~= key,
                registration .. " lost its translation: " .. key)
            expect(ns.L(key) == dictionary[key], registration .. " output changed: " .. key)
        end
        for _, key in ipairs(ENGLISH_UI_OVERRIDES) do
            expect(type(dictionary[key]) == "string" and dictionary[key] ~= key,
                registration .. " lost its translation: " .. key)
        end
    end
end

for _, locale in ipairs({ "zhCN", "zhTW" }) do
    local dictionary = selectedLocales[locale].LOCALES[locale]
    for _, key in ipairs(DISPLAY_KEYS) do
        expect(type(dictionary[key]) == "string" and dictionary[key] ~= key,
            locale .. " must retain PlayerStats dynamic label: " .. key)
        expect(selectedLocales[locale].L(key) == dictionary[key],
            locale .. " dynamic label output changed: " .. key)
    end
    for _, key in ipairs(STRATA_KEYS) do expect(type(dictionary[key]) == "string", locale .. " lost " .. key) end
    for _, key in ipairs(WHISPER_KEYS) do expect(type(dictionary[key]) == "string", locale .. " lost " .. key) end
end
for _, key in ipairs(DISPLAY_KEYS) do
    expect(selectedLocales.enUS.L(key) == key and selectedLocales.deDE.L(key) == key,
        "English/fallback PlayerStats dynamic labels must stay on key fallback: " .. key)
end
for _, key in ipairs(STRATA_KEYS) do
    expect(selectedLocales.zhCN.L(key) ~= key and selectedLocales.zhTW.L(key) ~= key,
        "dynamic strata translation missing: " .. key)
end

local function loadSelfMarker(locale)
    _G.GetLocale = function() return locale end
    _G.QFXToolBoxSelfMarker = nil
    local host = {
        GetLocale = function() return locale end,
        ToolboxRuntime = { AddFile = function(_, _, fn) fn("QFXAddonManager_Toolbox_SelfMarker") end },
    }
    assert(loadfile("QFXAddonManager_Toolbox_Combat/SelfMarker/Localization.lua"))(
        "QFXAddonManager_Toolbox_SelfMarker", host)
    return assert(_G.QFXToolBoxSelfMarker)
end

local OLD_SELF_MARKER_KEYS = {
    "VERSION_LABEL", "ENABLE_ADDON", "LOCK_MARKER", "PREVIEW_MARKER", "PREVIEW_GCD",
    "RESET_MARKER_POSITION", "RESET_GCD_POSITION", "TAB_COLOR", "TAB_GCD_APPEARANCE",
    "ENABLED_SHORT", "DISABLED_SHORT",
}
local RANGE_REASONS = {
    "INACTIVE", "NO_HOSTILE_TARGET", "TARGET_NOT_VISIBLE", "MARKER_HIDDEN",
    "TARGET_CHANGED", "READY", "SPELL_NOT_FOUND", "NO_VALID_PROBE",
    "IN_RANGE", "OUT_OF_RANGE", "SECRET_OR_INACCESSIBLE",
}
for _, locale in ipairs({ "enUS", "zhCN", "zhTW" }) do
    local sm = loadSelfMarker(locale)
    expect(countKeys(sm.L) == 91, locale .. " SelfMarker dictionary count changed unexpectedly")
    for _, key in ipairs(OLD_SELF_MARKER_KEYS) do
        expect(rawget(sm.L, key) == nil and sm.L[key] == key,
            locale .. " still has a dictionary entry for " .. key)
    end
    for _, key in ipairs({ "LOCK_POSITION", "PREVIEW_ALL", "RESET_POSITION", "RESET_DEFAULTS",
        "TAB_OVERVIEW", "TAB_MARKER", "TAB_ANIMATION", "TAB_VISIBILITY", "TAB_GCD", "TAB_ADVANCED" }) do
        expect(type(rawget(sm.L, key)) == "string", locale .. " lost live SelfMarker key " .. key)
    end
    for _, reason in ipairs(RANGE_REASONS) do
        local key = "RANGE_REASON_" .. reason
        expect(type(rawget(sm.L, key)) == "string", locale .. " lost dynamic debug reason " .. key)
    end
end

-- ---------------------------------------------------------------------------
-- 2. Zero-caller helpers and single IsSecretValue implementation.
-- ---------------------------------------------------------------------------
local host = { ToolboxRuntime = {} }
local compatNs = {}
loadRegistered("QFXAddonManager/Toolbox/Core/Compat.lua", host, compatNs)
local compat = assert(compatNs.Compat)
for _, removed in ipairs({ "GetPlayerSpecializationInfo", "CanAttackFocus", "SafeBoolean" }) do
    expect(compat[removed] == nil, "removed Compat helper still exists: " .. removed)
end
for _, kept in ipairs({ "GetPlayerSpecializationID", "IsSecretValue", "SafeNumber",
    "SafeString", "SafeNonEmptyString", "ReadBoolean", "ReadBooleanCall" }) do
    expect(type(compat[kept]) == "function", "required Compat helper was removed: " .. kept)
end
local originalSecret = _G.issecretvalue
local secretValue = {}
_G.issecretvalue = function(value) return value == secretValue end
expect(not compat.IsSecretValue(5) and compat.IsSecretValue(secretValue), "IsSecretValue semantics changed")
expect(compat.SafeNumber(secretValue, 17) == 17 and compat.SafeNumber("23", 17) == 23,
    "SafeNumber semantics changed")
expect(compat.ReadBoolean(secretValue) == nil and compat.ReadBoolean(false) == false
    and compat.ReadBoolean(true) == true, "ReadBoolean tri-state semantics changed")
_G.issecretvalue = originalSecret
_G.GetSpecialization = function() return 2 end
_G.GetSpecializationInfo = function(index) return index == 2 and 253 or nil end
expect(compat.GetPlayerSpecializationID(0) == 253, "GetPlayerSpecializationID must stay available")

local utilsNs = { L = function(key) return key end }
loadRegistered("QFXAddonManager/Toolbox/Core/Utils.lua", host, utilsNs)
expect(type(utilsNs.Util) == "table", "Utils namespace missing")
for _, removed in ipairs({ "EnsureTable", "Clamp01", "GetClientLocale" }) do
    expect(utilsNs.Util[removed] == nil, "removed Utils helper still exists: " .. removed)
end
expect(utilsNs.Util.Trim("  ok  ") == "ok"
    and utilsNs.Util.ClampNumber("7", 1, 0, 5, true) == 5, "retained Utils helpers changed")

local glowNs = {}
local previousToolboxNs = _G.QFXAddonManagerToolboxNS
_G.QFXAddonManagerToolboxNS = glowNs
loadRegistered("QFXAddonManager/Toolbox/Core/GlowService.lua", host, glowNs)
expect(glowNs.GlowService.SpeedToFrequency == nil, "unused SpeedToFrequency wrapper still exists")
expect(glowNs.GlowService:NormalizeSpeed(0) == 0.5 and glowNs.GlowService:NormalizeSpeed(9) == 3,
    "retained glow speed normalization changed")
expect(type(glowNs.GlowService.IsRestrictedClient) == "function",
    "GlowService client capability detection must remain")

local gcdNs = {
    Compat = {
        IsSecretValue = function(value) return compat.IsSecretValue(value) end,
        IsForever = function() return false end,
    },
    RegisterEvent = function() return true end,
    UnregisterEvent = function() return true end,
}
local delegateCalls = 0
local delegate = gcdNs.Compat.IsSecretValue
gcdNs.Compat.IsSecretValue = function(value)
    delegateCalls = delegateCalls + 1
    return delegate(value)
end
_G.GetTime = function() return 11 end
_G.issecretvalue = function(value) return value == secretValue end
local durationToken = {}
_G.C_Spell = {
    GetSpellCooldown = function() return { startTime = 10, duration = 2, isActive = true, modRate = 1 } end,
    GetSpellCooldownDuration = function() return durationToken end,
}
loadRegistered("QFXAddonManager/Toolbox/Core/GCDService.lua", host, gcdNs)
local service = assert(gcdNs.GCDService)
expect(service.GetSubscriberCount == nil and service.IsEventRegistered == nil,
    "unused public GCD wrappers still exist")
local normal = service:GetSnapshot(true)
expect(normal and normal.startTime == 10 and normal.duration == 2 and delegateCalls > 0,
    "ordinary GCD snapshot changed or did not delegate secret checks")
_G.C_Spell.GetSpellCooldown = function()
    return { startTime = secretValue, duration = secretValue, isActive = true, modRate = 1 }
end
local beforeSecret = delegateCalls
local restricted = service:GetSnapshot(true)
expect(delegateCalls > beforeSecret, "GCDService did not delegate its secret-value predicate")
expect(restricted and restricted.startTime == nil and restricted.duration == nil
    and restricted.durationObject == durationToken and restricted.modRate == 1,
    "restricted GCD snapshot read secret timing fields or dropped native duration")
local received
expect(service:Acquire("cleanup-test", function(snapshot) received = snapshot end) == true,
    "GCDService Acquire changed")
expect(service.registered == true and service.subscribers["cleanup-test"] ~= nil, "GCD acquire internals changed")
service:Release("cleanup-test")
expect(service.registered == false and service.subscribers["cleanup-test"] == nil,
    "internal SubscriberCount tracking must unregister the last subscriber")
_G.C_Spell, _G.GetTime, _G.issecretvalue = nil, nil, originalSecret

local lagInfo
local lagSecret = {}
local lagDelegateCalls = 0
local lagButtons
local lagApplied = 0
local lagNs = {
    Compat = {
        IsSecretValue = function(value)
            lagDelegateCalls = lagDelegateCalls + 1
            return value == lagSecret
        end,
        GetPlayerSpecializationID = function(fallback) return 250 or fallback end,
        GetCVar = function(_, fallback) return "77", fallback end,
        SetCVar = function() return true end,
    },
    L = function(key) return key end,
    GetModuleDefaults = function() return { enabled = true, specs = {} } end,
    GetModuleDB = function() return { enabled = true, specs = {} } end,
    RegisterModule = function(key, info) lagInfo = info end,
    ApplyModule = function() lagApplied = lagApplied + 1 end,
    RegisterModuleEvents = function() end,
    UnregisterModuleEvents = function() end,
}
loadRegistered("QFXAddonManager/Toolbox/Core/Modules/LagTolerance.lua", host, lagNs)
expect(lagInfo and lagInfo.tabs[2], "LagTolerance specialization page missing")
local function lagSection()
    return {
        Text = function() end, EditBoxGrid = function() end, CheckGrid = function() end,
        EditBox = function() end, DynamicText = function() end,
        ButtonRow = function(_, buttons) lagButtons = buttons end,
    }
end
local lagPage = { NewSection = function() return lagSection() end, AddSection = function() end }
local lagUI = { L = function(key) return key end, Refresh = function() end,
    Colors = { warning = {}, muted = {}, text = {} } }
local lagDB = { enabled = true, specs = { ["250"] = 120, ["62"] = 200 } }
lagInfo.tabs[2].build(lagPage, lagDB, lagInfo, lagUI)
local resetClass
for _, button in ipairs(lagButtons or {}) do
    if button.text == "Reset Current Class" then resetClass = button end
end
expect(type(resetClass) == "table" and type(resetClass.onClick) == "function", "reset class button missing")
_G.UnitClass = function() return "Death Knight", lagSecret end
local oldApplied = lagApplied
resetClass.onClick()
expect(lagDelegateCalls > 0, "LagTolerance did not delegate secret-value checks")
expect(lagDB.specs["250"] == 120 and lagDB.specs["62"] == 200 and lagApplied == oldApplied,
    "LagTolerance considered a secret class token safe")
_G.UnitClass = function() return "Death Knight", "DEATHKNIGHT" end
resetClass.onClick()
expect(lagDB.specs["250"] == nil and lagDB.specs["251"] == nil and lagDB.specs["252"] == nil
    and lagDB.specs["62"] == 200 and lagApplied == oldApplied + 1,
    "LagTolerance ordinary class reset semantics changed")
_G.UnitClass = nil
_G.QFXAddonManagerToolboxNS = previousToolboxNs

-- ---------------------------------------------------------------------------
-- 3. Fresh defaults do not seed retired toolbox fields; legacy saves survive.
-- ---------------------------------------------------------------------------
local function loadCleanCore(initialDB)
    local frames = {}
    _G.CreateFrame = function()
        local frame = { scripts = {} }
        function frame:RegisterEvent() end
        function frame:UnregisterEvent() end
        function frame:SetScript(name, fn) self.scripts[name] = fn end
        frames[#frames + 1] = frame
        return frame
    end
    _G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
    _G.SlashCmdList = {}
    local ns = { Builtin = { PrepareDB = function() end }, modules = {}, moduleOrder = {} }
    local coreHost = {
        ToolboxRuntime = {},
        NoticeQueue = { Enqueue = function() end },
        L = {},
    }
    _G.QFXAddonManager = coreHost
    _G.QFXAddonManagerToolboxDB = initialDB
    loadRegistered("QFXAddonManager/Toolbox/Core/Defaults.lua", coreHost, ns)
    loadRegistered("QFXAddonManager/Toolbox/Core/Core.lua", coreHost, ns)
    return ns, frames
end

local freshNs, freshFrames = loadCleanCore(nil)
for _, retired in ipairs({ "locked", "scale", "uiLanguage", "minimap", "panel" }) do
    expect(freshNs.defaults[retired] == nil, "fresh toolbox defaults still seed " .. retired)
end
expect(freshNs.defaults.schemaVersion == 10 and type(freshNs.defaults.modules) == "table"
    and freshNs.defaults.modules.minimap_button == nil and freshNs.ModuleDefaults.minimap_button == nil,
    "retired minimap_button default is still reachable")
expect(freshNs.SetLocked == nil, "ns.SetLocked aggregate entry still exists")
local freshLogin = freshFrames[#freshFrames]
freshLogin.scripts.OnEvent(freshLogin, "PLAYER_LOGIN")
for _, retired in ipairs({ "locked", "scale", "uiLanguage", "minimap", "panel" }) do
    expect(QFXAddonManagerToolboxDB[retired] == nil, "fresh saved tree was seeded with " .. retired)
end
expect(QFXAddonManagerToolboxDB.modules.minimap_button == nil, "fresh saved tree seeded retired minimap_button")

local legacySave = {
    locked = false, scale = 1.25, uiLanguage = "zhCN",
    minimap = { show = true }, panel = { point = "TOPLEFT", x = 9 },
    legacyMarker = "keep-me", globalData = { audit = "keep" },
    modules = {
        minimap_button = { enabled = true, show = true, minimap = { minimapPos = 225 } },
        pet_status_alert = { enabled = false, alertLocked = false, alertFontSize = 40, legacy = true },
        whisper_history = { enabled = false, maxMessages = 77 },
    },
}
local legacyNs, legacyFrames = loadCleanCore(legacySave)
local legacyLogin = legacyFrames[#legacyFrames]
legacyLogin.scripts.OnEvent(legacyLogin, "PLAYER_LOGIN")
expect(legacyNs.db == legacySave and QFXAddonManagerToolboxDB == legacySave, "legacy table identity changed")
expect(legacySave.locked == false and legacySave.scale == 1.25 and legacySave.uiLanguage == "zhCN"
    and legacySave.minimap.show == true and legacySave.panel.x == 9 and legacySave.legacyMarker == "keep-me"
    and legacySave.globalData.audit == "keep", "legacy top-level user data changed")
expect(legacySave.modules.minimap_button.enabled == true
    and legacySave.modules.minimap_button.minimap.minimapPos == 225,
    "legacy minimap history was removed")
expect(legacySave.modules.pet_status_alert.enabled == false
    and legacySave.modules.pet_status_alert.alertLocked == false
    and legacySave.modules.pet_status_alert.alertFontSize == 40
    and legacySave.modules.pet_status_alert.legacy == true,
    "legacy pet_status_alert history was changed")
expect(legacySave.modules.whisper_history.maxMessages == 77, "saved whisper settings were overwritten")
expect(legacyNs.GetModuleSettings("pet_status_alert") == legacySave.modules.pet_status_alert,
    "GetModuleSettings changed legacy pet_status_alert data")
_G.QFXAddonManager, _G.QFXAddonManagerToolboxDB = nil, nil

-- ---------------------------------------------------------------------------
-- 4. One /qfw and /qfxwhisper owner; resident stub routes to loaded module.
-- ---------------------------------------------------------------------------
local stubText = readFile("QFXAddonManager/Toolbox/Core/Modules/WhisperHistoryStub.lua")
local moduleText = readFile("QFXAddonManager_Toolbox_ChatBar/ChatBar/Module.lua")
expect(occurrences(stubText, "SlashCmdList.QFXTOOLBOXWHISPER") == 1
    and occurrences(stubText, "SLASH_QFXTOOLBOXWHISPER") == 2,
    "stub must own both aliases and the single SlashCmdList assignment")
expect(occurrences(moduleText, "SlashCmdList") == 0
    and occurrences(moduleText, "SLASH_QFXTOOLBOXWHISPER") == 0
    and occurrences(moduleText, "slashRegistered") == 0,
    "ChatBar whisper module still registers a second slash command")

local function noop() end
_G.CreateFrame = function()
    return { RegisterEvent = noop, UnregisterEvent = noop,
        SetScript = function(self, key, fn) self[key] = fn end }
end
_G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
_G.os.time, _G.SlashCmdList = os.time, {}
local commandNs = { Builtin = {}, db = { modules = {} }, L = function(key) return key end }
local commandHost = { ToolboxRuntime = {}, L = { CLASS_BLOCKED = "CLASS_BLOCKED" } }
local function loadToolbox(path) return loadRegistered(path, commandHost, commandNs) end
loadToolbox("QFXAddonManager/Toolbox/Core/Defaults.lua")
loadToolbox("QFXAddonManager/Toolbox/Core/Compat.lua")
loadToolbox("QFXAddonManager/Toolbox/Core/Core.lua")
loadToolbox("QFXAddonManager/Toolbox/Core/Modules/WhisperHistoryStub.lua")
local notices, classNotices = {}, {}
commandNs.Print = function(message) notices[#notices + 1] = message end
commandHost.Print = function(message) classNotices[#classNotices + 1] = message end
commandNs.RequestConfigRefresh = noop
commandNs.RefreshConfig = noop
_G.QFXAddonManagerToolboxDB = commandNs.db
local slash = assert(_G.SlashCmdList.QFXTOOLBOXWHISPER, "resident stub did not register whisper slash handler")
local registeredSlash = slash
expect(_G.SLASH_QFXTOOLBOXWHISPER1 == "/qfw" and _G.SLASH_QFXTOOLBOXWHISPER2 == "/qfxwhisper",
    "whisper slash aliases changed")
local commandDB = commandNs.GetModuleDB("whisper_history")
expect(commandDB.enabled == false, "whisper history must default disabled")
local ensureBase = commandNs.EnsureExternalModuleLoaded
local ensureCalls = 0
commandNs.EnsureExternalModuleLoaded = function(key)
    ensureCalls = ensureCalls + 1
    return ensureBase(key)
end
expect(slash("read") == nil and notices[1] == "WHISPER_HISTORY_DISABLED_COMMAND" and #notices == 1
    and ensureCalls == 0, "disabled whisper command must stop before loading or action")

-- Enabled stub, but neither ChatBar core state nor a full module exists yet.
commandDB.enabled = true
expect(slash("") == nil and #notices == 1, "command without a loaded full module must be a safe no-op")
expect(ensureCalls == 1, "enabled stub should ask the loader before checking the full module")
commandDB.enabled = false

local chat = "QFXAddonManager_Toolbox_ChatBar/ChatBar/"
loadToolbox(chat .. "Core.lua")
loadToolbox(chat .. "Module.lua")
expect(rawequal(_G.SlashCmdList.QFXTOOLBOXWHISPER, registeredSlash),
    "loading the full whisper module replaced the resident slash callback")
local M = assert(commandNs.WhisperHistory)
expect(M.mod and type(M.mod.HandleSlashCommand) == "function",
    "full whisper module did not expose its actual routed handler")
M.UI = {
    EnsureFrames = noop, ApplySettings = noop, ResetPulse = noop, Shutdown = noop,
    RefreshIndicators = noop, ToggleWindow = noop,
}
local toggles, reads, resets, clears, popupShows = 0, 0, 0, 0, 0
M.mod.ToggleWindow = function() toggles = toggles + 1 end
M.mod.MarkAllRead = function(_, silent)
    expect(silent == false, "read command must request a non-silent mark")
    reads = reads + 1
end
M.mod.ResetPositions = function() resets = resets + 1 end
M.ClearHistory = function(silent) clears = clears + (silent == false and 1 or 0) end
_G.StaticPopupDialogs, _G.YES, _G.NO = {}, "Yes", "No"
_G.StaticPopup_Show = function(name) popupShows = popupShows + 1; expect(name == "QFXTOOLBOX_WHISPER_HISTORY_CLEAR", "wrong clear dialog") end

M.IsStandaloneEnabled = function() return true end
commandDB.enabled = true
notices = {}
expect(slash("") == nil and M.conflict == true and not M.enabled,
    "conflict must disable the full whisper runtime")
expect(#notices == 1 and notices[1] == "WHISPER_HISTORY_CONFLICT" and toggles == 0,
    "conflict must be reported once and never reach the actual handler")
slash("read")
expect(#notices == 1 and reads == 0, "repeated conflict command must stay gated without duplicate reports")
M.conflict = false
M.enabled = false
commandDB.enabled = false
commandNs.ApplyModule(M.KEY)
notices = {}
slash("help")
expect(#notices == 1 and notices[1] == "WHISPER_HISTORY_DISABLED_COMMAND" and reads == 0,
    "disabled command after a conflict must not reach the handler")

M.IsStandaloneEnabled = function() return false end
commandDB.enabled = true
notices = {}
slash("")
expect(M.enabled == true and not M.conflict and toggles == 1,
    "empty command must enable the loaded module and toggle the window")
slash("  READ  ")
expect(reads == 1 and toggles == 1, "read must trim/lower its argument and call the handler")
slash("clear")
expect(popupShows == 1 and clears == 0 and toggles == 1, "clear must only ask for confirmation")
local clearDialog = _G.StaticPopupDialogs.QFXTOOLBOX_WHISPER_HISTORY_CLEAR
expect(type(clearDialog) == "table" and type(clearDialog.OnAccept) == "function", "clear confirmation missing")
clearDialog.OnAccept()
expect(clears == 1, "clear confirmation must execute the routed clear action")
slash("reset")
expect(resets == 1 and toggles == 1, "reset must call the handler reset action")
local helpSeen = {}
notices = {}
slash("help")
for i, message in ipairs(notices) do helpSeen[message] = (helpSeen[message] or 0) + 1 end
expect(helpSeen.WHISPER_HISTORY_HELP_1 == 1 and helpSeen.WHISPER_HISTORY_HELP_2 == 1
    and helpSeen.WHISPER_HISTORY_HELP_3 == 1 and helpSeen.WHISPER_HISTORY_HELP_4 == 1 and toggles == 1,
    "help must print the four routed help lines")
notices = {}
slash("?")
expect(#notices == 4 and notices[1] == "WHISPER_HISTORY_HELP_1" and toggles == 1,
    "question-mark help alias changed")
notices = {}
slash("unknown")
expect(toggles == 2, "ordinary argument must toggle the window")
commandHost.IsToolboxClassBlocked = function(key) return key == M.KEY end
slash("read")
expect(#classNotices == 1 and classNotices[1] == "CLASS_BLOCKED" and reads == 1 and toggles == 2,
    "class-blocked command must report the gate and never call the handler")
commandHost.IsToolboxClassBlocked = nil
commandDB.enabled = false
commandNs.ApplyModule(M.KEY)
expect(not M.enabled and not M.conflict, "disabling must stop the actual handler runtime")
notices = {}
slash("read")
expect(#notices == 1 and notices[1] == "WHISPER_HISTORY_DISABLED_COMMAND" and reads == 1,
    "disabled command after normal use must stay gated")

print("PASS: cleanup contract - dictionaries, SelfMarker dead keys, helper removal/delegation, fresh/legacy defaults, single whisper command owner and full/absent module cases")
