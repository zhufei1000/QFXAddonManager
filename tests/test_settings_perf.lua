-- Settings host ownership, cached toolbox refreshes and targeted module power.
dofile("tools/validate_builtin_toolbox.lua")
local AM, W, fixture = QFXAddonManager, QFXWidgets, QFXTestFixture
local ns, UI, T = QFXAddonManagerToolboxNS, AM.UI, AM.Toolbox
local host = assert(UI.toolboxSettingsPanel.host, "builtin toolbox settings host")
W:SetMotionEnabled(false)
fixture.setCombat(false)

-- The offline frame stand-in predates WoW's SetParent(nil). Install that real
-- contract on newly created roots so disposal is verified by detached parents
-- and released child lists rather than by a swallowed fixture error.
local createFrame = CreateFrame
CreateFrame = function(kind, name, parent, template)
    local frame = createFrame(kind, name, parent, template)
    if kind == "Frame" then
        local setParent = frame.SetParent
        frame.SetParent = function(self, newParent)
            if newParent then return setParent(self, newParent) end
            local old = rawget(self, "parent")
            if old and old.children then
                for index, child in ipairs(old.children) do
                    if child == self then table.remove(old.children, index); break end
                end
            end
            rawset(self, "parent", nil)
        end
    end
    return frame
end

local function contains(list, value)
    for _, item in ipairs(list or {}) do if item == value then return true end end
    return false
end

local function findCard(key)
    local api = UI.addonListPanel.factoryApi
    for index = 1, api:GetCount() do
        local row = api:GetRow(index)
        for _, slot in ipairs({ row._leftSlot, row._rightSlot }) do
            if slot.item and slot.item.key == key then return slot end
        end
    end
end

-- 1) Player Stats keeps its stable definition table and cached page/frame.
-- SettingsTabs creates a derivation only for rendering; it is not stored as
-- state.definition, so repeated opens must not rebuild the merged tabs.
AM.UI.Show()
AM.API.OpenToolbox("player_stats")
local statsInfo = ns.modules.player_stats
local statsState = host.qfxToolboxState
local statsDefinition = statsInfo.tabs
assert(statsState.key == "player_stats" and statsState.info == statsInfo
    and statsState.definition == statsDefinition and statsState.tabs.display
    and statsState.tabs.colors and not statsState.tabs.basic,
    "Player Stats merges Basic+Display into the cached display tab")
local statsFrame = statsState.frame
local statsInitCalls, originalStatsInit = 0, statsInfo.OnInitialize
statsInfo.OnInitialize = function(...) statsInitCalls = statsInitCalls + 1; return originalStatsInit(...) end
for _ = 1, 3 do
    local frameCount = #fixture.frames
    AM.UI.HideToolboxSettings()
    AM.UI.OpenToolboxSettings()
    assert(host.qfxToolboxState == statsState and statsState.frame == statsFrame
        and statsFrame:GetParent() == host and statsFrame:IsVisible())
    assert(#fixture.frames == frameCount, "Reopening Player Stats allocates no new frames")
end
statsInfo.OnInitialize = originalStatsInit
assert(statsInitCalls == 0, "Reopening settings never re-runs Player Stats OnInitialize")

-- 2) Cached pages stay attached and reusable. Structural invalidation retires
-- every stale cache tree, while alternate ChatBar appearance keys keep their
-- own attached trees and are reused when the user cycles back to that style.
local hostChildren = #host.children
AM.UI.HideToolboxSettings()
AM.UI.OpenToolboxSettings()
assert(#host.children == hostChildren and host.qfxToolboxState == statsState)
local cachedBefore = {}
for slot, state in pairs(host.qfxToolboxPages) do cachedBefore[#cachedBefore + 1] = state end
assert(#cachedBefore >= 2, "The harness cached another settings module before invalidation")
local oldStatsFrame = statsState.frame
ns.QFXManagerHost.Invalidate(true)
local rebuiltStats = host.qfxToolboxState
assert(rebuiltStats ~= statsState and rebuiltStats.key == "player_stats"
    and rebuiltStats.definition == statsDefinition and rebuiltStats.frame
    and rebuiltStats.frame:GetParent() == host)
assert(statsState.frame == nil and statsState.tabs == nil and statsState.key == nil
    and oldStatsFrame:GetParent() == nil and not contains(host.children, oldStatsFrame),
    "Invalidation detaches and clears the retired Player Stats root")
for _, stale in ipairs(cachedBefore) do
    if stale ~= rebuiltStats then
        assert(stale.frame == nil, "Structural invalidation retires every cached page tree")
    end
end
local persistentChildren = 0
for _, child in ipairs(host.children) do if child._qfx == "scrollPage" then persistentChildren = persistentChildren + 1 end end
assert(#host.children == persistentChildren + 1,
    "Only the replacement settings root remains among cached roots under the host parent")

AM.UI.HideToolboxSettings()
AM.UI.OpenToolboxSettings()
assert(host.qfxToolboxState == rebuiltStats and rebuiltStats.frame:GetParent() == host)

-- Same-key cached page, then a ChatBar appearance cache-key change. The new
-- key needs one new tree; the old key remains a useful cache entry.
AM.API.OpenToolbox("chat_bar")
local chatDB = ns.GetModuleDB("chat_bar")
local originalStyle = chatDB.appearanceStyle
local chatState = host.qfxToolboxState
local chatFrame = chatState.frame
local childrenBeforeStyle = #host.children
local alternateStyle
for _, style in ipairs({ "color_text", "color_blocks", "ndui_blocks", "qfx", "native" }) do
    if style ~= originalStyle then alternateStyle = style; break end
end
chatDB.appearanceStyle = alternateStyle
AM.UI.RefreshToolboxSettings()
local alternateState = host.qfxToolboxState
assert(alternateState ~= chatState and alternateState.key == "chat_bar")
assert(chatState.frame == chatFrame and chatFrame:GetParent() == host
    and contains(host.children, chatFrame), "An appearance variant retains the previous key's cache tree")
assert(alternateState.frame:GetParent() == host and #host.children == childrenBeforeStyle + 1)
local cachedOriginal = false
for _, state in pairs(host.qfxToolboxPages) do
    if state == chatState then cachedOriginal = true end
end
assert(cachedOriginal, "The previous appearance remains available in the page cache")
AM.UI.HideToolboxSettings()
AM.UI.OpenToolboxSettings()
local alternateFrame = assert(alternateState.frame)
assert(host.qfxToolboxState == alternateState and alternateState.frame == alternateFrame)
chatDB.appearanceStyle = originalStyle
AM.UI.RefreshToolboxSettings()
local restoredState = host.qfxToolboxState
assert(restoredState == chatState and restoredState.frame == chatFrame
    and restoredState.frame:GetParent() == host,
    "Cycling back to the original appearance reuses its cached control tree")
assert(alternateState.frame == alternateFrame and alternateFrame:GetParent() == host)
local restoredFrame = chatFrame

-- Switching to another module must not retire a valid ChatBar cache entry.
ns.QFXManagerHost.Show(host, "range_to_target")
assert(host.qfxToolboxState.key == "range_to_target")
assert(restoredFrame and restoredFrame:GetParent() == host)
ns.QFXManagerHost.Show(host, "chat_bar")
assert(host.qfxToolboxState == restoredState and restoredState.frame == restoredFrame)
print("PASS: settings cache keys, stable Player Stats page and retired parent trees")

-- 3) Status ticker descriptors/items are reused; value-only changes update the
-- existing text without remeasuring or restarting playback.
AM.API.OpenToolbox("fast_loot")
local status = assert(UI.toolboxSwitchStatus)
local tickerState = assert(status._toolboxTickerState)
local itemsTable, firstDescriptor, secondDescriptor = tickerState.items, tickerState.items[1], tickerState.items[2]
local fastLootRow = assert(status.pool.fast_loot)
local value = fastLootRow._value
local setText, measureWidth = value.SetText, value.GetStringWidth
local setCount, measureCount = 0, 0
value.SetText = function(self, text) setCount = setCount + 1; return setText(self, text) end
value.GetStringWidth = function(self) measureCount = measureCount + 1; return measureWidth(self) end
local framesBeforeTicker = #fixture.frames
UI.LayoutToolboxDetail()
UI.LayoutToolboxDetail()
assert(setCount == 0 and measureCount == 0, "Unchanged ticker values perform no writes or width measurements")
assert(tickerState.items == itemsTable and tickerState.items[1] == firstDescriptor
    and tickerState.items[2] == secondDescriptor
    and #fixture.frames == framesBeforeTicker, "Stable ticker descriptors and rows are reused")
W:SetMotionEnabled(true)
local playingLayout = status.layout
local originalLoot = T.IsManuallyEnabled("fast_loot")
T.SetEnabled("fast_loot", not originalLoot)
assert(T.IsManuallyEnabled("fast_loot") == not originalLoot)
assert(value:GetText() == (not originalLoot and AM.L.SWITCH_ON or AM.L.SWITCH_OFF))
assert(setCount == 1 and measureCount == 0, "A value change writes the existing value once without remeasuring")
local expectedColor = not originalLoot and W:Tokens().good or W:Tokens().textMuted
assert(value.textColor[2] == expectedColor[2], "Value-only repaint preserves enabled color semantics")
assert(status.playing and status.layout == playingLayout, "Value-only repaint does not restart or resize the ticker")
UI.LayoutToolboxDetail()
assert(setCount == 1 and measureCount == 0, "Repeated detail refresh keeps the warm ticker")
T.SetEnabled("fast_loot", originalLoot)
assert(setCount == 2 and measureCount == 0)
W:SetMotionEnabled(false)

-- Adding an external switch or changing its label is a structural change and
-- does trigger a factory remeasure. Its value-only changes stay lightweight.
local externalOn, externalTitle = true, "Perf External"
T.RegisterSummarySwitch("perf_external_switch", {
    title = function() return externalTitle end,
    get = function() return externalOn end,
    set = function(value) externalOn = value end,
    available = function() return true end,
})
local fullTickerRefreshes = 0
local rawStatusRefresh = status.Refresh
status.Refresh = function(self, ...)
    fullTickerRefreshes = fullTickerRefreshes + 1
    return rawStatusRefresh(self, ...)
end
UI.LayoutToolboxDetail()
local externalRow = assert(status.pool.perf_external_switch)
assert(status.rows[#status.rows].key == "perf_external_switch" and status.rows[#status.rows] == externalRow,
    "External switches stay ordered at the end of the ticker")
assert(fullTickerRefreshes == 1, "A new ticker member asks the factory to refresh its layout")
assert(tickerState.items == itemsTable, "Ticker reconciliation mutates its cached item array")
local extValue = externalRow._value
local extSet, extMeasure = 0, 0
local rawExtSet, rawExtMeasure = extValue.SetText, extValue.GetStringWidth
extValue.SetText = function(self, text) extSet = extSet + 1; return rawExtSet(self, text) end
extValue.GetStringWidth = function(self) extMeasure = extMeasure + 1; return rawExtMeasure(self) end
externalOn = false
UI.LayoutToolboxDetail()
assert(extValue:GetText() == AM.L.SWITCH_OFF and extSet == 1 and extMeasure == 0
    and fullTickerRefreshes == 1,
    "External switch values update in place")
externalTitle = "Perf External Renamed"
UI.LayoutToolboxDetail()
assert(externalRow._label:GetText() == externalTitle .. ":"
    and fullTickerRefreshes == 2,
    "A label change is reflected by the structural factory refresh")
T.SummarySwitches.perf_external_switch = nil
UI.LayoutToolboxDetail()
assert(status.pool.perf_external_switch and not status.pool.perf_external_switch:IsShown()
    and fullTickerRefreshes == 3)
status.Refresh = rawStatusRefresh
print("PASS: ticker descriptor/value caches, external switch order, colors and playback continuity")

-- 4) T.SetEnabled repaints the stable model instead of rebuilding it; the
-- builtin card power color, details, global manual record and applied mode
-- snapshot keep their existing contracts.
AM.API.OpenToolbox("auto_merchant")
local cardKey = "auto_merchant"
local originalCard = T.IsManuallyEnabled(cardKey)
local modes = AM.db.addonModes or {}
local beforeSnapshot = {}
if type(modes.toolboxEnablement) == "table" then
    for key, value in pairs(modes.toolboxEnablement) do beforeSnapshot[key] = value end
end
local builds, buildDisplay = 0, AM.BuildDisplayList
AM.BuildDisplayList = function(...) builds = builds + 1; return buildDisplay(...) end
T.SetEnabled(cardKey, not originalCard)
AM.BuildDisplayList = buildDisplay
assert(builds == 0, "A builtin module power toggle must not rebuild the static display model")
assert(T.IsManuallyEnabled(cardKey) == not originalCard)
local slot = assert(findCard(cardKey))
assert(slot.control._powerIcon.tint[2]
    == (not originalCard and W:Tokens().good or W:Tokens().textMuted)[2],
    "The visible builtin card repaints its power color immediately")
if modes.active == "global" then
    assert(modes.toolboxManual[cardKey] == not originalCard,
        "Ordinary toggles still update the global manual toolbox record")
end
if type(modes.toolboxEnablement) == "table" then
    for key, value in pairs(beforeSnapshot) do
        assert(modes.toolboxEnablement[key] == value, "Applied toolbox mode snapshots remain untouched by a power toggle")
    end
end
T.SetEnabled(cardKey, originalCard)
print("PASS: builtin power uses targeted list/detail refresh without model rebuild")

-- 5) Combat refresh repaints combat-blocked header controls, including the
-- language dropdown alpha, only when their blocked state changes. Existing
-- visible list/detail and editor refresh contracts remain one pass each.
AM.API.OpenToolbox("range_to_target")
AM.UI.OpenToolboxSettings()
fixture.setCombat(false)
local event = AM.eventFrame:GetScript("OnEvent")
event(AM.eventFrame, "PLAYER_REGEN_ENABLED")
local frame = UI.frame
frame._qfxCombatBlocked = false
local refreshed = { language = 0, scale = 0, minimap = 0 }
local refreshWidgets = W.Refresh
W.Refresh = function(self, owner, ...)
    if owner == frame.languageHost then refreshed.language = refreshed.language + 1 end
    if owner == frame.scaleHost then refreshed.scale = refreshed.scale + 1 end
    if owner == frame.minimapButtonsHost then refreshed.minimap = refreshed.minimap + 1 end
    return refreshWidgets(self, owner, ...)
end
local hostRefresh, hostCalls = ns.QFXManagerHost.Refresh, 0
ns.QFXManagerHost.Refresh = function(...) hostCalls = hostCalls + 1; return hostRefresh(...) end
local list, detail = UI.RefreshList, UI.RefreshDetail
local listCalls, detailCalls = 0, 0
UI.RefreshList = function(...) listCalls = listCalls + 1; return list(...) end
UI.RefreshDetail = function(...) detailCalls = detailCalls + 1; return detail(...) end
fixture.setCombat(true)
event(AM.eventFrame, "PLAYER_REGEN_DISABLED")
assert(refreshed.language == 1, "A combat-state change repaints the blocked language dropdown")
assert(refreshed.scale == 1 and refreshed.minimap == 1 and frame.scaleDropdown:GetAlpha() == 0.35)
assert(listCalls == 1 and detailCalls == 1 and hostCalls == 1,
    "Visible combat refresh keeps one list/detail/editor pass")
UI.RefreshForCombat()
assert(refreshed.language == 1 and refreshed.scale == 1 and refreshed.minimap == 1,
    "A repeated same-state combat refresh does not repaint header chrome")
local listAtReentry, detailAtReentry, hostAtReentry = listCalls, detailCalls, hostCalls
fixture.setCombat(false)
event(AM.eventFrame, "PLAYER_REGEN_ENABLED")
assert(refreshed.language == 2 and refreshed.scale == 2 and refreshed.minimap == 2
    and frame.scaleDropdown:GetAlpha() == 1)
assert(listCalls == listAtReentry + 1 and detailCalls == detailAtReentry + 1
    and hostCalls == hostAtReentry + 1)
ns.QFXManagerHost.Refresh, UI.RefreshList, UI.RefreshDetail, W.Refresh = hostRefresh, list, detail, refreshWidgets
W:SetMotionEnabled(false)
print("PASS: settings performance regressions (host cache, ticker/detail cache, targeted power and combat chrome)")
