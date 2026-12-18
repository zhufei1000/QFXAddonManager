-- Run from the repository root with lua tests/test_whisper_history.lua
local ns = { Builtin = {}, db = { modules = {} }, L = function(key) return key end }
local manager = { ToolboxRuntime = {
    AddFile = function(_, _, fn) fn("QFXAddonManager", ns) end,
} }
local function loadModule(path)
    assert(loadfile(path))("QFXAddonManager", manager)
end
local function noop() end
function CreateFrame()
    return { RegisterEvent = noop, UnregisterEvent = noop,
        SetScript = function(self, key, fn) self[key] = fn end }
end
time, SlashCmdList, QFXAddonManagerToolboxDB = os.time, {}, ns.db
DEFAULT_CHAT_FRAME = { AddMessage = function(_, message) error(message) end }
local core = "QFXAddonManager/Toolbox/Core/"
loadModule(core .. "Defaults.lua")
loadModule(core .. "Compat.lua")
loadModule(core .. "Core.lua")
loadModule(core .. "Modules/WhisperHistoryStub.lua")
ns.RequestConfigRefresh = noop
local chat = "QFXAddonManager_Toolbox_ChatBar/ChatBar/"
loadModule(chat .. "Core.lua")
loadModule(chat .. "Module.lua")
local M = ns.WhisperHistory
local db = ns.GetModuleDB(M.KEY)
local standalone, queries, sounds, refreshes = true, 0, 0, 0
local notices = {}
ns.Print = function(message) notices[#notices + 1] = message end
M.IsStandaloneEnabled = function() queries = queries + 1; return standalone end
M.UI = { EnsureFrames = noop, ApplySettings = noop, ResetPulse = noop, Shutdown = noop,
    RefreshIndicators = function() refreshes = refreshes + 1 end }
SOUNDKIT = { TELL_MESSAGE = 1 }
PlaySound = function() sounds = sounds + 1; return true end
local function receive()
    for _, event in ipairs({ "CHAT_MSG_WHISPER", "CHAT_MSG_BN_WHISPER" }) do
        ns.CoreEventFrame:OnEvent(event, "Hello", "Tester")
    end
end

-- The chat bar and the settings host can load this module while its switch is off.
assert(not db.enabled and db.soundEnabled)
ns.ApplyModule(M.KEY)
receive()
assert(#notices == 0 and queries == 0 and not M.conflict, "Disabled initialization reported a conflict")
assert(not M.PlayWhisperAlert() and not M.PlayWhisperAlert(true))
assert(sounds == 0 and refreshes == 0 and M.GetMessageCount() == 0)
ns.SetModuleEnabled(M.KEY, true)
assert(#notices == 1 and notices[1] == "WHISPER_HISTORY_CONFLICT" and not M.enabled)
ns.SetModuleEnabled(M.KEY, false)
assert(not M.conflict)
standalone = false
ns.SetModuleEnabled(M.KEY, true)
receive()
assert(M.GetUnreadCount() == 2 and sounds == 2)
db.soundEnabled = false
receive()
assert(M.GetUnreadCount() == 4 and sounds == 2 and M.PlayWhisperAlert(true))
db.soundEnabled = true

-- Mode changes can write the switch before the old handler is unregistered.
local before = refreshes
db.enabled = false
receive()
assert(sounds == 3 and M.GetUnreadCount() == 4 and refreshes == before)
ns.SetModuleEnabled(M.KEY, false)
for _, event in ipairs(M.EVENTS) do
    assert(not ns.EventHandlers[event] or not ns.EventHandlers[event][M])
end
receive()
assert(sounds == 3 and #notices == 1 and M.GetUnreadCount() == 4)
print("PASS: whisper history disabled, conflict, normal/Battle.net alerts, preview and shutdown")

-- Use the actual card, mode writer and floating button with two unread messages.
manager.ToolboxRuntime.ns = ns
manager.API, manager.State, manager.L = {}, {}, {}
manager.GetSearchKeywords = function() return "" end
loadModule(core .. "ModuleCatalog.lua")
loadModule("QFXAddonManager/Core/Toolbox.lua")
local T = manager.Toolbox
local summaryModules = {}
for _, modules in pairs(T.SummaryModules) do
    for _, key in ipairs(modules) do summaryModules[key] = true end
end
local ordinaryCards = {}
for _, group in ipairs(ns.ModuleCategories) do
    for _, key in ipairs(group.modules) do
        if not summaryModules[key] then ordinaryCards[key] = true end
    end
end
local mappedCards = 0
for key, path in pairs(T.CardIcons) do
    mappedCards = mappedCards + 1
    assert(ordinaryCards[key], "Toolbox icon mapped to a non-card module: " .. key)
    assert(path == [[Interface\AddOns\QFXAddonManager\Media\ToolboxIcons\]] .. key .. ".blp",
        "Toolbox card icon must use the bundled per-module texture")
    assert(T.GetCardIcon(key) == path, "Known toolbox cards must keep their own icon")
    local file = assert(io.open("QFXAddonManager/Media/ToolboxIcons/" .. key .. ".blp", "rb"),
        "Missing toolbox card texture: " .. key)
    assert(file:read(4) == "BLP2", "Toolbox card texture must be a BLP file: " .. key)
    file:close()
end
assert(mappedCards == 16, "All sixteen ordinary toolbox cards must have artwork")
for key in pairs(ordinaryCards) do
    assert(T.CardIcons[key], "Ordinary toolbox card is missing artwork: " .. key)
end
assert(T.GetCardIcon("macro_enhance") == [[Interface\AddOns\QFXAddonManager\Media\addon-fei.blp]],
    "Summary-only modules must retain the Fei fallback")
assert(T.GetCardIcon("unknown_module") == [[Interface\AddOns\QFXAddonManager\Media\addon-fei.blp]],
    "Unknown toolbox cards must retain the Fei fallback")
local Frame = {}
function Frame:SetScript(key, fn) self.scripts[key] = fn end
function Frame:Show()
    if self.visible then return end
    self.visible = true
    if self.scripts.OnShow then self.scripts.OnShow(self) end
end
function Frame:Hide()
    if not self.visible then return end
    self.visible = false
    if self.scripts.OnHide then self.scripts.OnHide(self) end
end
function Frame:IsVisible() return self.visible end
function Frame:SetText(value) self.text = value end
function CreateFrame()
    return setmetatable({ scripts = {}, visible = true }, { __index = function(_, key) return Frame[key] or noop end })
end
Frame.CreateTexture, Frame.CreateFontString = CreateFrame, CreateFrame
wipe = function(t) for k in pairs(t) do t[k] = nil end end
M.UI = nil
loadModule(chat .. "UI.lua")
M.MarkAllRead(true)
ns.SetModuleEnabled(M.KEY, true)
receive()
local button = M.UI.floatButton
assert(T.IsEnabled(M.KEY) and button:IsVisible() and button.countText.text == 2)
T.StoreModeEnablement({ whisper_history = false })
assert(not T.IsEnabled(M.KEY) and not button:IsVisible(), "Mode left two unread whispers visible on a disabled card")
assert(not M.enabled and not M.UI.heartbeatFrame.scripts.OnUpdate)
button:Show()
assert(not button:IsVisible() and M.GetUnreadCount() == 2, "Re-showing the frame must respect the switch")
ns.SetModuleEnabled(M.KEY, true)
assert(button:IsVisible() and button.countText.text == 2)
local saved = ns.db.modules[M.KEY]
ns.db.modules[M.KEY] = { enabled = false }
M.UI.RefreshIndicators()
receive()
assert(not button:IsVisible() and M.GetUnreadCount() == 2, "Old settings must not override the card")
ns.db.modules[M.KEY] = saved
M.UI.RefreshIndicators()
assert(button:IsVisible())
manager.IsToolboxClassBlocked = function() return true end
M.UI.heartbeatFrame.scripts.OnUpdate(nil, 1)
assert(not T.IsEnabled(M.KEY) and not button:IsVisible() and saved.enabled)
manager.IsToolboxClassBlocked = nil
ns.SetModuleEnabled(M.KEY, false)
local card = assert(T.BuildDisplay("whisper_history", "toolbox")[1])
assert(card.titleEN == "Whisper History")
assert(card.icon == T.GetCardIcon("whisper_history"))
print("PASS: unread badge, mode disable, re-show, settings replacement, class restriction and card subtitle")
