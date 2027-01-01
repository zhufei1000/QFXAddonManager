-- Run from the repository root with lua tests/test_chatbar_runtime.lua
-- Focused regressions: disabled ChatBar edit-box hooks do no DB normalization,
-- and Whisper History appends only the new tail while retaining safe full
-- fallbacks for clear/trim/reopen. All widgets and APIs are local stand-ins.

local function readSource(path)
    local file = assert(io.open(path, "rb"), "Missing " .. path)
    local source = file:read("*a")
    file:close()
    return source
end

local noop = function() end
local unpack = table.unpack or unpack
local methods = {}
local function method(name, fn) methods[name] = fn end

function methods:SetScript(key, fn) self.scripts[key] = fn end
function methods:GetScript(key) return self.scripts[key] end
function methods:HookScript(key, fn)
    local previous = self.scripts[key]
    self.scripts[key] = function(widget, ...)
        if previous then previous(widget, ...) end
        fn(widget, ...)
    end
end
local function RunScripts(widget, key, ...)
    local script = widget.scripts[key]
    if script then script(widget, ...) end
end
function methods:Show()
    if self.shown then return end
    self.shown = true
    RunScripts(self, "OnShow")
end
function methods:Hide()
    if not self.shown then return end
    self.shown = false
    RunScripts(self, "OnHide")
end
function methods:SetShown(value) if value then self:Show() else self:Hide() end end
function methods:IsShown() return self.shown == true end
function methods:IsVisible() return self:IsShown() end
function methods:GetName() return self.name end
function methods:GetParent() return self.parent end
function methods:SetParent(parent) self.parent = parent end
function methods:SetSize(width, height) self.width, self.height = width, height end
function methods:GetSize() return self.width, self.height end
function methods:SetWidth(width) self.width = width end
function methods:GetWidth() return self.width end
function methods:SetHeight(height) self.height = height end
function methods:GetHeight() return self.height end
function methods:ClearAllPoints() self.points = {} end
function methods:SetPoint(...)
    if not self.points then self.points = {} end
    self.points[#self.points + 1] = { ... }
end
function methods:GetNumPoints() return self.points and #self.points or 0 end
function methods:GetPoint(index) return unpack(self.points[index]) end
function methods:SetText(text) self.text = text end
function methods:GetText() return self.text end
function methods:SetFont(path, size, flags) self.fontPath, self.fontSize, self.fontFlags = path, size, flags end
function methods:GetFont() return self.fontPath, self.fontSize, self.fontFlags end
function methods:GetStringHeight()
    if self.measureCalls then self.measureCalls() end
    return 12 + (#tostring(self.text or "") % 3) * 8
end
function methods:GetVerticalScroll() return self.verticalScroll or 0 end
function methods:SetVerticalScroll(value)
    self.verticalScroll = value or 0
    if self.scripts.OnVerticalScroll then self.scripts.OnVerticalScroll(self) end
end
function methods:SetScrollChild(child) self.scrollChild = child end
function methods:UpdateScrollChildRect() end
function methods:GetEffectiveScale() return 1 end
function methods:IsMouseOver() return false end
function methods:GetLeft() return self.left or 0 end
function methods:GetBottom() return self.bottom or 0 end
function methods:GetRight() return (self.left or 0) + (self.width or 0) end
function methods:GetTop() return (self.bottom or 0) + (self.height or 0) end
function methods:SetFocus() self.focusCount = (self.focusCount or 0) + 1 end
function methods:RegisterEvent(event) self.events = self.events or {}; self.events[event] = true end
function methods:UnregisterEvent(event) if self.events then self.events[event] = nil end end
function methods:UnregisterAllEvents() self.events = {} end
function methods:GetFrameLevel() return self.frameLevel or 1 end
function methods:SetFrameLevel(value) self.frameLevel = value end
function methods:CreateTexture()
    return CreateFrame("Texture", nil, self)
end
function methods:CreateFontString()
    local text = CreateFrame("FontString", nil, self)
    text.fontPath, text.fontSize, text.fontFlags = "test.ttf", 12, ""
    return text
end

local widgetMethods = {}
for name, fn in pairs(methods) do widgetMethods[name] = fn end
for _, name in ipairs({
    "SetAllPoints", "SetColorTexture", "SetTexture", "SetVertexColor", "SetAlpha", "SetDrawLayer",
    "SetTexCoord", "SetRotation", "SetSnapToPixelGrid", "SetTexelSnappingBias", "SetHitRectInsets",
    "RegisterForClicks", "RegisterForDrag", "EnableMouse", "EnableMouseWheel", "SetMovable", "SetClampedToScreen",
    "SetFrameStrata", "SetBackdrop", "SetBackdropColor", "SetBackdropBorderColor", "SetHighlightTexture",
    "StartMoving", "StopMovingOrSizing", "SetResizeBounds", "SetMinResize", "SetMaxResize", "SetResizable",
    "SetJustifyH", "SetJustifyV", "SetWordWrap", "SetNonSpaceWrap", "SetTextColor", "SetShadowColor",
    "SetShadowOffset", "SetCursorPosition", "HighlightText", "SetFontObject", "SetOwner", "SetID",
    "SetGradient", "SetGradientAlpha", "SetTexelSnappingBias", "SetScale",
}) do
    widgetMethods[name] = function(self) return self end
end
for _, name in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture", "GetFontString", "GetEditBox" }) do
    widgetMethods[name] = function() return nil end
end

function CreateFrame(kind, name, parent, template)
    local widget = {
        kind = kind, name = name, parent = parent, template = template,
        scripts = {}, hooks = {}, points = {}, shown = true, children = {},
        width = nil, height = nil,
    }
    if name == "UIParent" then widget.width, widget.height = 1920, 1080 end
    if template == "UIPanelScrollFrameTemplate" then widget.width, widget.height = 560, 320 end
    setmetatable(widget, { __index = widgetMethods })
    if parent and parent.children then parent.children[#parent.children + 1] = widget end
    if name then _G[name] = widget end
    return widget
end

UIParent = CreateFrame("Frame", "UIParent")
local chatFrame = CreateFrame("Frame", "ChatFrame1", UIParent)
chatFrame.width, chatFrame.height = 520, 220
local editBox = CreateFrame("EditBox", "ChatFrame1EditBox", chatFrame)
editBox.shown = false
editBox.chatFrame = chatFrame
editBox:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 12, -34)
editBox:SetWidth(333)
editBox:SetHeight(27)
chatFrame.editBox = editBox
chatFrame.AddMessage = noop
DEFAULT_CHAT_FRAME = chatFrame
SELECTED_DOCK_FRAME = chatFrame
ChatFrame1 = chatFrame
ChatEdit_GetActiveWindow = function() return nil end
ChatEdit_ChooseBoxForSend = function() return nil end
ChatEdit_CustomTabPressed = nil
ChatEdit_ParseText = nil
ChatEdit_ActivateChat = nil
ChatFrame_AddMessageEventFilter = noop
ChatFrame_RemoveMessageEventFilter = noop
SlashCmdList = {}
C_Timer = nil
EventRegistry = nil
SOUNDKIT = { TELL_MESSAGE = 1 }
PlaySound = function() return true end
ChatTypeInfo = {
    WHISPER = { r = 1, g = 0.5, b = 1, sticky = 1 },
    BN_WHISPER = { r = 0.51, g = 0.77, b = 1 },
}
RAID_CLASS_COLORS = { MAGE = { r = 0.25, g = 0.78, b = 0.92, a = 1 } }
CUSTOM_CLASS_COLORS = nil
STANDARD_TEXT_FONT = "test.ttf"
local function fontObject() return { GetFont = function() return "test.ttf", 12, "" end } end
GameFontNormal, GameFontNormalSmall, GameFontHighlightSmall, GameFontDisableSmall, GameFontNormalLarge =
    fontObject(), fontObject(), fontObject(), fontObject(), fontObject()
function GetLocale() return "enUS" end
function GetPhysicalScreenSize() return 1920, 1080 end
function GetTime() return __testNow or 0 end
function GetNormalizedRealmName() return "TestRealm" end
GetRealmName = GetNormalizedRealmName
function UnitName() return "Tester" end
function UnitClass() return "Tester", "MAGE" end
function GetMousePosition() return 0, 0 end
function GetCursorPosition() return 0, 0 end
function IsShiftKeyDown() return false end
function wipe(tbl) for key in pairs(tbl) do tbl[key] = nil end end
date, time = os.date, os.time
__testNow = 1700000000
time = function() return __testNow end

local ns = { Builtin = { files = {}, loaded = {} }, db = { modules = {} }, L = function(key) return key end }
ns.Print = noop
ns.GetResolvedLocale = function() return "enUS" end
ns.RequestConfigRefresh = noop
local manager = { ToolboxRuntime = { AddFile = function(_, _, fn) fn("QFXAddonManager", ns) end } }
QFXAddonManagerToolboxDB = ns.db
_G.QFXAddonManager = manager
local function loadModule(path, source)
    assert(load(source or readSource(path), "@" .. path))("QFXAddonManager", manager)
end
local core = "QFXAddonManager/Toolbox/Core/"
local chat = "QFXAddonManager_Toolbox_ChatBar/ChatBar/"
loadModule(core .. "Defaults.lua")
loadModule(core .. "Compat.lua")
local coreSource = readSource(core .. "Core.lua"):gsub("local eventFrame = CreateFrame",
    "ns.testInitDB = InitializeSavedVariables\nlocal eventFrame = CreateFrame", 1)
loadModule(core .. "Core.lua", coreSource)
loadModule(chat .. "ChatBarData.lua")

-- Wrap the local normalizer after its definition; every call from any closure
-- sees the same upvalue and increments the counter.
local chatSource = readSource(chat .. "ChatBar.lua")
local ensureAnchor = "local function FindChannelByKeyword"
local ensurePattern = ensureAnchor
local ensureWrapper = [[
EnsureDB = (function(original)
    return function(db)
        __testEnsureDBCalls = (__testEnsureDBCalls or 0) + 1
        return original(db)
    end
end)(EnsureDB)

]]
local patched, replacements = chatSource:gsub(ensurePattern, function() return ensureWrapper .. ensureAnchor end, 1)
assert(replacements == 1, "ChatBar EnsureDB wrapper anchor changed")
loadModule(chat .. "ChatBar.lua", patched)

local uiSource = readSource(chat .. "UI.lua")
local buildAnchor = "local function BuildLayout(width, startIndex)\n"
local buildPattern = "local function BuildLayout%(width, startIndex%)\n"
local buildProbe = [[
local function BuildLayout(width, startIndex)
    if startIndex ~= nil then
        __testTailBuilds = (__testTailBuilds or 0) + 1
    else
        __testFullBuilds = (__testFullBuilds or 0) + 1
    end
]]
uiSource, replacements = uiSource:gsub(buildPattern, function() return buildProbe end, 1)
assert(replacements == 1, "Whisper BuildLayout probe anchor changed")
local loopPattern = "    for index = startIndex or 1, #messages do\n        local message = messages%[index%]\n"
uiSource, replacements = uiSource:gsub(loopPattern, function()
    return "    for index = startIndex or 1, #messages do\n        __testLayoutVisited = (__testLayoutVisited or 0) + 1\n        local message = messages[index]\n"
end, 1)
assert(replacements == 1, "Whisper tail loop probe anchor changed")
loadModule(chat .. "Core.lua")
loadModule(chat .. "Module.lua")
loadModule(chat .. "UI.lua", uiSource)

local function resetBuildCounts()
    __testFullBuilds, __testTailBuilds, __testLayoutVisited = 0, 0, 0
end
local function resetMeasure()
    __testMeasures = 0
end
__testFullBuilds, __testTailBuilds, __testLayoutVisited = 0, 0, 0
local function attachMeasure(widget)
    widget.measureCalls = function() __testMeasures = __testMeasures + 1 end
    return widget
end

-- 1) ChatBar hooks: enabled anchoring plus disabled/non-following fast exits.
local chatInfo = assert(ns.modules.chat_bar)
QFXAddonManagerToolboxDB = { modules = { chat_bar = { gap = 7 } } }
ns.testInitDB()
assert(not ns.db.modules.chat_bar.initialGapPending and ns.db.modules.chat_bar.gap == 7)
QFXAddonManagerToolboxDB = nil
ns.testInitDB()
assert(ns.db.modules.chat_bar.initialGapPending and not ns.db.modules.chat_bar.enabled)
ns.testInitDB() -- A reload while still disabled must preserve the pending fit.
local chatDB = ns.GetModuleDB("chat_bar")
assert(chatDB.initialGapPending)
chatFrame.width = 0
chatDB.enabled = true
chatDB.attachEditBox = true
chatDB.editBoxWidthMode = "original"
chatDB.editBoxPosition = "above"
chatDB.editBoxAlignment = "left"
local tabFallback
function editBox:SecureTabPressed() end
hooksecurefunc = function(box, method, callback)
    assert(box == editBox and method == "SecureTabPressed" and not tabFallback)
    tabFallback = callback
end
ns.ApplyModule("chat_bar")
hooksecurefunc = nil
assert(tabFallback)
assert(chatInfo.__enabled and chatInfo.__initialized)
do
    assert(chatDB.initialGapPending, "wait for a usable chat frame")
    local visible = chatDB.buttonProfiles.full.visible
    local saved = ns.CopyTable(visible)
    for key in pairs(visible) do visible[key] = key == "say" or key == "yell" or key == "party" end
    local label = QFXToolBox_ChatBar_yell.label
    label.GetUnboundedStringWidth = function() return 50 end
    chatFrame.GetEffectiveScale = function() return 0.8 end
    local buttonsWidth = chatDB.buttonSize * 2 + 50 + 6 + 2 * math.abs(chatDB.labelOffsetX)
    chatFrame.width = (buttonsWidth + 11) * chatDB.scale / 0.8
    RunScripts(chatFrame, "OnSizeChanged")
    assert(not chatDB.initialGapPending and chatDB.gap == 5 and chatDB.modeSettings.color_text.gap == 5)
    assert(math.abs(ChatBar:GetWidth() - buttonsWidth - 10) < 1)
    chatFrame.width = 520
    RunScripts(chatFrame, "OnSizeChanged")
    chatInfo.ApplySettings(chatInfo, chatDB)
    assert(chatDB.gap == 5, "resize and rebuild must preserve the chosen gap")
    chatDB.initialGapPending, chatDB.layout = true, "vertical"
    chatInfo.ApplySettings(chatInfo, chatDB)
    assert(chatDB.initialGapPending and chatDB.gap == 5)
    chatDB.layout = "horizontal"
    chatInfo.ApplySettings(chatInfo, chatDB)
    assert(chatDB.gap == 8 and not chatDB.initialGapPending)
    chatDB.initialGapPending, chatFrame.width = true, 100
    chatInfo.ApplySettings(chatInfo, chatDB)
    assert(chatDB.gap == 0 and not chatDB.initialGapPending)
    chatFrame.width, chatFrame.GetEffectiveScale, label.GetUnboundedStringWidth = 520, nil, nil
    for key, value in pairs(saved) do visible[key] = value end
    chatInfo.ApplySettings(chatInfo, chatDB)
    print("PASS: ChatBar first-install spacing, delayed width, scaling, bounds and saved settings")
end
do
    local locale, style, layout = ns.GetResolvedLocale, chatDB.appearanceStyle, chatDB.layout
    local clientLocale = GetLocale
    ns.GetResolvedLocale = function() return "zhCN" end
    GetLocale = ns.GetResolvedLocale
    local function apply(text, direction)
        chatDB.customText.yell = text
        chatDB.layout = direction or "horizontal"
        chatInfo.ApplySettings(chatInfo, chatDB)
    end
    for _, mode in ipairs({ "color_text", "qfx", "native" }) do
        chatDB.appearanceStyle = mode
        apply("喊")
        assert(chatDB.appearanceStyle == mode)
        local native = mode == "native"
        local suffix = native and "_Native" or ""
        local yell = assert(_G["QFXToolBox_ChatBar_yell" .. suffix])
        local party = assert(_G["QFXToolBox_ChatBar_party" .. suffix])
        local bar = yell:GetParent()
        local label = native and yell:CreateFontString() or yell.label
        if native then
            yell.GetFontString = function() return label end
            yell.SetText = function(_, text) label:SetText(text) end
        end
        label.GetUnboundedStringWidth = function(self) return #self:GetText() / 3 * 18 end
        apply("喊")
        local one, total, x = yell:GetWidth(), bar:GetWidth(), select(4, party:GetPoint(1))
        apply("大喊")
        local two = yell:GetWidth()
        apply("大声喊")
        local three = yell:GetWidth()
        assert(one < two and two < three and three >= 54 and label:GetText() == "大声喊")
        assert(native or label:GetWidth() == three)
        assert(math.abs(bar:GetWidth() - total - (three - one)) < 1)
        assert(math.abs(select(4, party:GetPoint(1)) - x - (three - one)) < 1)
        apply("大声喊", "vertical")
        assert(math.abs(bar:GetWidth() - three) < 1 and select(4, yell:GetPoint(1)) == 0)
        apply("喊")
        assert(yell:GetWidth() == one and bar:GetWidth() == total)
        label.GetUnboundedStringWidth = nil
        if native then yell.GetFontString, yell.SetText = nil, nil end
    end
    GetLocale, ns.GetResolvedLocale, chatDB.appearanceStyle = clientLocale, locale, style
    apply(nil, layout)
    print("PASS: ChatBar variable label widths, horizontal spacing, vertical sizing and reuse")
end
__testEnsureDBCalls = 0

editBox:Show()
assert(editBox:IsShown(), "the stand-in chat input must open")
assert(__testEnsureDBCalls == 1, "first enabled edit-box show normalizes settings once")
assert(editBox:GetNumPoints() == 1 and editBox.points[1][1] == "BOTTOMLEFT",
    "enabled ChatBar anchors the shown edit box above the bar")
editBox:SetWidth(444)
editBox:SetHeight(66)

editBox:Hide()
assert(__testEnsureDBCalls == 1, "closing an attached edit box must not normalize settings")
editBox:Show()
assert(__testEnsureDBCalls == 2 and editBox:GetNumPoints() == 1, "reopening remains anchored")
editBox:SetText("normal chat input")
editBox:SetFocus()
assert(editBox:GetText() == "normal chat input" and editBox.focusCount == 1,
    "attachment hooks do not replace chat text or focus handling")

do
    local shift, locked, reads, writes = false, false, 0, 0
    local oldShift = IsShiftKeyDown
    InCombatLockdown = function() return true end
    IsShiftKeyDown = function() return shift end
    LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
    IsInGroup = function(category) return category == LE_PARTY_CATEGORY_HOME end
    IsInRaid = function() return false end
    IsInGuild = function() return false end
    local restricted = {}
    issecretvalue = function(v) return rawequal(v, restricted) or rawequal(v, 97) end
    GetChannelList = function()
        reads = reads + 1
        return 97, "General", false, 2, "General", restricted, 3, "General", false, 4, "Trade", true
    end
    local lookups = 0
    GetChannelName = function() lookups = lookups + 1; return 4, "Trade" end
    local chatType, channel = "SAY"
    function editBox:GetChatType() return chatType end
    function editBox:CanChangeAttribute() return not locked end
    function editBox:GetChannelTarget() return channel end
    function editBox:SetChannelTarget(id) channel = id end
    function editBox:SetChatType(target) chatType = target; writes = writes + 1 end
    function editBox:UpdateHeader() self.headerUpdates = (self.headerUpdates or 0) + 1 end
    local visible = chatDB.buttonProfiles.full.visible
    local saved = ns.CopyTable(visible)
    for key in pairs(visible) do
        visible[key] = key == "say" or key == "yell" or key == "party" or key == "general" or key == "trade"
    end
    local function tab(expected)
        local before = writes
        assert(ChatEdit_CustomTabPressed(editBox) and chatType == expected, "failed combat Tab to " .. expected)
        assert(writes == before + 1 and editBox.headerUpdates == writes)
    end
    tab("YELL")
    tab("PARTY")
    assert(reads == 0 and lookups == 0, "combat Tab between normal types must not probe channels")
    tab("CHANNEL")
    assert(channel == 3 and reads == 1, "skip secret channel IDs and flags")
    tab("SAY")
    assert(reads == 2 and lookups == 0, "disabled channels must not re-enter via name lookup")
    shift = true
    tab("CHANNEL")
    tab("PARTY")
    shift = false
    GetChannelList = function() error("combat channel list unavailable") end
    tab("SAY")
    visible.raid, visible.instance, visible.guild = true, true, true
    IsInGroup, IsInRaid, IsInGuild = function() return true end, function() return true end, function() return true end
    editBox:SetText(restricted)
    chatType = "PARTY"
    tab("RAID")
    tab("INSTANCE_CHAT")
    tab("GUILD")
    tab("SAY")
    assert(editBox:GetText() == restricted, "never rewrite a restricted draft")
    editBox:SetText("normal chat input")
    tabFallback(editBox)
    assert(chatType == "SAY", "the normal Tab callback must not advance twice")
    local normal = ChatEdit_CustomTabPressed
    ChatEdit_CustomTabPressed = function() return false end
    tabFallback(editBox)
    assert(chatType == "YELL", "unclaimed combat Tab must survive a replaced callback")
    chatDB.tabCycleChatType = false
    tabFallback(editBox)
    assert(chatType == "YELL", "the fallback must respect the setting")
    chatDB.tabCycleChatType = true
    InCombatLockdown = function() return false end
    tabFallback(editBox)
    assert(chatType == "YELL", "a later callback keeps its normal out-of-combat behavior")
    InCombatLockdown = function() return true end
    ChatEdit_CustomTabPressed = normal
    locked = true
    local before = writes
    assert(not ChatEdit_CustomTabPressed(editBox) and writes == before)
    locked = false
    editBox:SetText("/tar")
    assert(not ChatEdit_CustomTabPressed(editBox))
    editBox:SetText("normal chat input")
    for _, target in ipairs({"WHISPER", "BN_WHISPER"}) do
        chatType = target
        assert(not ChatEdit_CustomTabPressed(editBox))
    end
    assert(writes == before and editBox:GetText() == "normal chat input" and editBox.focusCount == 1)
    for key, value in pairs(saved) do visible[key] = value end
    IsShiftKeyDown, InCombatLockdown, issecretvalue = oldShift, nil, nil
    LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = nil, nil
    IsInGroup, IsInRaid, IsInGuild, GetChannelList, GetChannelName = nil, nil, nil, nil, nil
    print("PASS: combat Tab, Shift+Tab, channel restrictions, text, focus and native Tab handling")
end

-- Turning attachment off while ChatBar stays enabled must restore an active
-- anchored edit box, without making a disabled hook normalize the DB.
chatDB.attachEditBox = false
editBox:Hide()
assert(__testEnsureDBCalls == 2, "restoring for attach-off needs no EnsureDB")
assert(editBox:GetNumPoints() == 1 and editBox.points[1][1] == "TOPLEFT"
    and editBox.points[1][4] == 12 and editBox.points[1][5] == -34,
    "attach-off restores the original anchor")
assert(editBox:GetWidth() == 333 and editBox:GetHeight() == 27,
    "attach-off restores the original width and height")
editBox:Show()
assert(__testEnsureDBCalls == 2 and editBox:GetNumPoints() == 1 and editBox.points[1][1] == "TOPLEFT",
    "showing with attachment off leaves native placement untouched")

chatDB.attachEditBox = true
editBox:Hide()
editBox:Show()
assert(__testEnsureDBCalls == 3 and editBox:GetNumPoints() == 1 and editBox.points[1][1] == "BOTTOMLEFT",
    "re-enabling attachment anchors normally")
__testEnsureDBCalls = 0
chatFrame:GetScript("OnSizeChanged")(chatFrame, chatFrame:GetWidth(), chatFrame:GetHeight())
assert(__testEnsureDBCalls == 0, "original-width layout ignores unrelated chat-frame size changes")

chatDB.enabled = false
ns.ApplyModule("chat_bar")
assert(not chatInfo.__enabled)
InCombatLockdown = function() return true end
local updates = editBox.headerUpdates
tabFallback(editBox)
assert(editBox.headerUpdates == updates, "a disabled module leaves native Tab alone")
InCombatLockdown = nil
assert(editBox:GetNumPoints() == 1 and editBox.points[1][1] == "TOPLEFT"
    and editBox:GetWidth() == 333 and editBox:GetHeight() == 27,
    "module disable restores the captured placement before hooks go quiet")
__testEnsureDBCalls = 0
for _ = 1, 3 do
    editBox:Hide()
    editBox:Show()
    chatFrame:GetScript("OnSizeChanged")(chatFrame, chatFrame:GetWidth(), chatFrame:GetHeight())
end
assert(__testEnsureDBCalls == 0, "disabled show/hide/size hooks must not call EnsureDB")
assert(editBox:GetNumPoints() == 1 and editBox.points[1][1] == "TOPLEFT",
    "disabled edit-box events leave the restored input unchanged")
editBox:Hide()

-- 2) Whisper window: only the appended tail is visited/measured; fallbacks
-- still happen for clear, trim, hidden progress and warm reuse.
local M = assert(ns.WhisperHistory)
local wDB = ns.GetModuleDB(M.KEY)
wDB.enabled = true
wDB.maxMessages = 2000
wDB.persistHistory = true
wDB.messageFontSize = 12
wDB.allowInCombatOpen = true
ns.ApplyModule(M.KEY)
assert(M.enabled and M.UI)
local data = M.data
assert(type(data) == "table" and data.messages)
wipe(data.messages)
data.unreadCount, data.nextID, data.sourceClass, data.sourceMessageID = 0, 0, nil, 0
local baseTime = 1700000000
for index = 1, 40 do
    local stamp = baseTime + index
    data.messages[index] = {
        id = index, time = stamp, name = "Tester", replyName = "Tester-TestRealm",
        class = "MAGE", text = "Stable message " .. index, read = true, isBN = false,
    }
end
data.nextID, data.sourceClass, data.sourceMessageID = 40, "MAGE", 40
__testNow = baseTime + 100
M.UI.OpenWindow()
local UI = M.UI
assert(UI.listFrame:IsShown())
attachMeasure(UI.measureText)

local function shownRows()
    local rows = {}
    for _, child in ipairs(UI.scrollChild.children) do
        if child:IsShown() then rows[#rows + 1] = child end
    end
    return rows
end
local function findShownMessage(message)
    for _, row in ipairs(shownRows()) do
        if row.message == message then return row end
    end
end
local function assertAtBottom()
    local expected = math.max(0, UI.scrollChild:GetHeight() - UI.scrollFrame:GetHeight())
    assert((UI.scrollFrame:GetVerticalScroll() or 0) == expected,
        "whisper list must stay scrolled to the bottom")
end

local rowPoolFrames = #UI.scrollChild.children
local initialHeight = UI.scrollChild:GetHeight()
assert(__testFullBuilds == 1 and __testTailBuilds == 0, "opening builds the initial layout once")
resetBuildCounts()
resetMeasure()

-- A real AddReceivedWhisper goes through NotifyDataChanged(true) -> RefreshWindow(true).
M.AddReceivedWhisper("Tester", "MAGE", "tail one", false)
local firstTail = data.messages[#data.messages]
assert(__testFullBuilds == 0 and __testTailBuilds == 1 and __testLayoutVisited == 1,
    "one whisper must append only the new tail")
assert(__testMeasures == 2, "one same-day whisper measures its message and boundary divider")
assert(findShownMessage(firstTail), "the new whisper is rendered without waiting another frame")
assert(UI.scrollChild:GetHeight() > initialHeight, "scroll child grows by the appended rows")
assertAtBottom()
assert(#UI.scrollChild.children == rowPoolFrames, "appending reuses the existing row pool")

resetBuildCounts()
resetMeasure()
UI.RefreshWindow(true)
assert(__testFullBuilds == 0 and __testTailBuilds == 0 and __testLayoutVisited == 0,
    "a warm refresh reuses the layout without walking history")
assert(__testMeasures == 1 and #UI.scrollChild.children == rowPoolFrames,
    "a warm refresh only refreshes the boundary divider and reuses row frames")
assertAtBottom()

resetBuildCounts()
resetMeasure()
__testNow = baseTime + 86400
M.AddReceivedWhisper("Tester", "MAGE", "next day", false)
local nextDayTail = data.messages[#data.messages]
assert(__testFullBuilds == 0 and __testTailBuilds == 1 and __testLayoutVisited == 1,
    "a cross-day whisper also appends incrementally")
assert(__testMeasures == 2, "the new day measures one divider plus one message")
assert(findShownMessage(nextDayTail), "new-day message remains visible at the bottom")
local dividerSeen = false
for _, row in ipairs(shownRows()) do
    if type(row.text and row.text.text) == "string" and row.text.text:find("----------", 1, true) then
        dividerSeen = true
        break
    end
end
assert(dividerSeen, "the appended date divider is rendered once for the new day")
assertAtBottom()

-- A multi-message batch is still one tail operation and visits only those rows.
resetBuildCounts()
resetMeasure()
__testNow = baseTime + 86400 + 30
for offset = 1, 3 do
    local id = data.nextID + 1
    data.nextID = id
    data.messages[#data.messages + 1] = {
        id = id, time = __testNow + offset, name = "Tester", replyName = "Tester-TestRealm",
        class = "MAGE", text = "batched tail " .. offset, read = true, isBN = false,
    }
end
UI.RefreshWindow(true)
assert(__testFullBuilds == 0 and __testTailBuilds == 1 and __testLayoutVisited == 3,
    "a batch appends once and touches only its three messages")
assert(__testMeasures == 4, "a same-day batch measures three messages plus one boundary divider")
assertAtBottom()
assert(#UI.scrollChild.children == rowPoolFrames, "batched append retains pooled row frames")

-- Reading a hovered row updates that row directly; marking all/read targets
-- reuses the layout and still repaints visible read tags.
local readTarget = findShownMessage(nextDayTail)
assert(readTarget and readTarget:GetScript("OnEnter"), "an unread visible row is interactive")
local beforeUnread = M.GetUnreadCount()
readTarget:GetScript("OnEnter")(readTarget)
assert(M.GetUnreadCount() == beforeUnread - 1 and nextDayTail.read)
assert(tostring(readTarget.text:GetText()):find(M.L("READ_TAG"), 1, true),
    "marking the hovered row read repaints its text immediately")
resetBuildCounts()
resetMeasure()
M.MarkAllRead(true)
assert(__testFullBuilds == 0 and __testTailBuilds == 0 and __testLayoutVisited == 0,
    "mark-all-read reuses the stable layout")
assert(M.GetUnreadCount() == 0)
for _, row in ipairs(shownRows()) do
    if row.message then
        assert(tostring(row.text:GetText()):find(M.L("READ_TAG"), 1, true),
            "all rendered messages show their read state after mark-all-read")
    end
end
assertAtBottom()

resetBuildCounts()
resetMeasure()
M.AddReceivedWhisper("Alice", "MAGE", "please read me", false)
local aliceTail = data.messages[#data.messages]
assert(M.GetUnreadCount() == 1 and __testTailBuilds == 1 and __testLayoutVisited == 1)
resetBuildCounts()
resetMeasure()
assert(M.MarkNormalTargetRead("Alice"), "an outgoing whisper marks the matching unread target read")
assert(nextDayTail and aliceTail.read and M.GetUnreadCount() == 0)
assert(__testFullBuilds == 0 and __testTailBuilds == 0 and __testLayoutVisited == 0,
    "outgoing-read refresh reuses the layout")
assertAtBottom()

-- Filling to the configured cap and then trimming removes an old prefix, so
-- the tail can no longer be extended and a full rebuild is mandatory.
wDB.maxMessages = 2000
while #data.messages < 55 do
    __testNow = __testNow + 1
    M.AddReceivedWhisper("Tester", "MAGE", "cap filler " .. (#data.messages + 1), false)
end
wDB.maxMessages = 50
assert(M.TrimMessages(50) and #data.messages == 50)
assert(M.GetUnreadCount() == 9, "trimming read prefixes preserves the unread remainder")
local keptFirst = data.messages[1]
resetBuildCounts()
resetMeasure()
UI.RefreshWindow(true)
assert(__testFullBuilds == 1 and __testTailBuilds == 0 and __testLayoutVisited == 50,
    "trimming old messages falls back to one full layout pass")
assert(data.messages[1] == keptFirst and data.messages[1].id == 6,
    "the oldest messages are removed without replacing the messages array")
assertAtBottom()
assert(UI.scrollChild.children and #shownRows() > 0)

-- New messages at the cap trim from the prefix in the same Add call; the
-- same length with a different tail must also take the full fallback.
resetBuildCounts()
resetMeasure()
__testNow = __testNow + 1
M.AddReceivedWhisper("Tester", "MAGE", "at the cap", false)
assert(#data.messages == 50 and data.messages[50].text == "at the cap")
assert(M.GetUnreadCount() == 10, "adding an unread message while evicting a read one increments once")
assert(__testFullBuilds == 1 and __testTailBuilds == 0 and __testLayoutVisited == 50,
    "an append that trims the prefix takes the full fallback")
assert(findShownMessage(data.messages[50]))
assertAtBottom()

-- Clear empties the visible layout; the next append reuses the empty layout.
resetBuildCounts()
resetMeasure()
M.ClearHistory(true)
assert(#data.messages == 0 and UI.emptyText:IsShown())
assert(__testFullBuilds == 1 and __testTailBuilds == 0 and __testLayoutVisited == 0,
    "clear rebuilds an empty layout once")
assertAtBottom()

resetBuildCounts()
resetMeasure()
__testNow = __testNow + 1
M.AddReceivedWhisper("Tester", "MAGE", "after clear", false)
local afterClear = data.messages[1]
assert(__testFullBuilds == 0 and __testTailBuilds == 1 and __testLayoutVisited == 1,
    "the first message after clear appends to the empty layout")
assert(__testMeasures == 2 and not UI.emptyText:IsShown())
assert(findShownMessage(afterClear))
assertAtBottom()

-- Hiding loses the layout but never loses messages added while hidden.
UI.CloseWindow()
assert(not UI.listFrame:IsShown())
__testNow = __testNow + 1
M.AddReceivedWhisper("Tester", "MAGE", "while hidden", false)
local hiddenTail = data.messages[#data.messages]
UI.OpenWindow()
assert(findShownMessage(hiddenTail), "messages received while hidden appear on reopen")
resetBuildCounts()
resetMeasure()
UI.RefreshWindow(true)
assert(__testFullBuilds == 0 and __testTailBuilds == 0 and __testLayoutVisited == 0,
    "the reopened window accepts incremental updates again")
assertAtBottom()

-- Disabling closes and clears UI state; re-enabling rebuilds existing data.
wDB.enabled = false
ns.ApplyModule(M.KEY)
assert(not M.enabled and not M.UI.IsWindowShown())
assert(not M.AddReceivedWhisper("Tester", "MAGE", "disabled drop", false))
assert(#data.messages == 2)
wDB.enabled = true
ns.ApplyModule(M.KEY)
assert(M.enabled)
M.UI.OpenWindow()
assert(M.UI.IsWindowShown())
resetBuildCounts()
resetMeasure()
M.UI.RefreshWindow(true)
assert(__testFullBuilds == 0 and __testTailBuilds == 0 and __testLayoutVisited == 0,
    "re-enabled window reuses its fresh open layout")
assertAtBottom()

-- Unchanged full-refresh path catches direct read-state edits (settings and
-- explicit non-bottom refreshes remain the conservative fallback).
resetBuildCounts()
resetMeasure()
__testNow = __testNow + 1
local stableFirst = data.messages[1]
M.AddReceivedWhisper("Tester", "MAGE", "stable tail", false)
assert(__testTailBuilds == 1 and __testLayoutVisited == 1)
resetBuildCounts()
resetMeasure()
assert(not stableFirst.read)
stableFirst.read = true
M.UI.RefreshWindow(false)
assert(__testFullBuilds == 1 and __testTailBuilds == 0 and __testLayoutVisited == 3,
    "non-bottom refresh keeps the full validation fallback")
assert(__testMeasures == 2, "cached unchanged heights are reused during the read-state fallback")
assert(stableFirst.read and data.messages[#data.messages].read == false)
assertAtBottom()

M.UI.Shutdown()
assert(not M.UI.IsWindowShown())
print("PASS: ChatBar hook EnsureDB gating/anchor restore, Whisper tail layout, warm reuse, batch append, read state, clear/trim/hide/disable fallbacks")
