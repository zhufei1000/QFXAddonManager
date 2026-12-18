do
    dofile("tools/validate_ui.lua")
end

local AM, API, UI, W, fixture = QFXAddonManager, QFXAddonManager.API, QFXAddonManager.UI, QFXWidgets, QFXTestFixture
W:SetMotionEnabled(false)

local function visibleRows()
    local rows, panel = {}, UI.addonListPanel
    for _, row in ipairs({ panel.factoryList:GetChildren() }) do
        if row._index and row._item and row:IsShown() then rows[#rows + 1] = row end
    end
    return rows, panel
end

local function rowForName(name)
    local rows = visibleRows()
    for _, row in ipairs(rows) do
        local right = row._rightSlot.item
        if right and right.name == name then return row end
    end
end

local function findUpvalues(fn)
    local values, index = {}, 1
    while true do
        local name, value = debug.getupvalue(fn, index)
        if not name then break end
        values[name] = value
        index = index + 1
    end
    return values
end

-- 1) A same-layout manager refresh configures each visible row once. Render is
-- observable through both the Layout dispatch (region._addonRefresh) and the
-- registered W:Refresh callback. Before this fix ConfigureRow caused 3 per
-- region (SetColumns Layout, explicit _layout, W:Refresh).
AM.State.category, AM.State.search = "all", ""
UI.Refresh(true)
assert(UI.frame:IsVisible() and AM.GetSelectedItem(), "The normal list page is visible for measurement")
local rows = visibleRows()
assert(#rows >= 6, "Fixture must expose a realistic visible window")
local measured, restore = {}, {}
local totalRenders = 0
for _, row in ipairs(rows) do
    local counts = {}
    measured[#measured + 1] = { row = row, counts = counts }
    for _, side in ipairs({ "left", "right" }) do
        local region = row._settings[side == "left" and "_leftRegion" or "_rightRegion"]
        local original = region._addonRefresh
        local wrapper
        wrapper = function()
            counts[side] = (counts[side] or 0) + 1
            return original()
        end
        region._addonRefresh = wrapper
        assert(type(original) == "function", "Visible regions must expose the factory renderer")
        local registered = 0
        for _, entry in ipairs(W._refresh) do
            if entry.owner == row._settingsHost and entry.fn == original then
                entry.fn = wrapper
                registered = registered + 1
            end
        end
        assert(registered == 1, "Each visible card must have one scoped factory render callback")
        restore[#restore + 1] = { region = region, original = original, wrapper = wrapper }
    end
end
UI.RefreshList()
for _, record in ipairs(restore) do
    record.region._addonRefresh = record.original
    for _, entry in ipairs(W._refresh) do
        if entry.fn == record.wrapper then entry.fn = record.original end
    end
end
for _, result in ipairs(measured) do
    assert(result.counts.left == 1 and result.counts.right == 1,
        "A normal same-layout refresh must fully render each visible region exactly once")
    totalRenders = totalRenders + result.counts.left + result.counts.right
end
assert(totalRenders == #rows * 2)
print(string.format("PERF normal-refresh full renders: %d regions -> %d calls (1 per region; old path was 3 per region, 6 per row)",
    #rows * 2, totalRenders))

-- 2) Hover is visual-only; a click still performs one full Render and changes
-- state. The synthetic card also checks the non-wrapping overflow +N contract
-- when a stable getter array grows and shrinks between refreshes.
local host = CreateFrame("Frame", nil, UIParent)
host:SetSize(190, 100)
local state = { on = false, headers = {} }
for index, entry in ipairs(AM.AddonClasses) do
    state.headers[index] = { atlas = entry.atlas, texture = entry.texture }
end
local cfg = {
    type = "addonToggle", motion = false, text = "Static hover title",
    getText = function() return "Static hover title" end,
    getSubText = function() return "Static subtitle" end,
    getHeaderIcons = function() return state.headers end,
    getValue = function() return state.on end,
    getLoaded = function() return state.on end,
    setValue = function(value) state.on = value and true or false end,
    enableText = "Enable", disableText = "Disable",
}
W:BeginPage(host)
local compact = W:AddonButtons(host, 0, cfg, nil, {
    height = 60, columns = 1, headerIconSize = 15, preserveTitlePosition = true,
})
W:EndPage()
local tile = compact._leftRegion
local overflow = assert(tile._headerOverflow, "A narrow non-wrapping card must create +N overflow")
assert(overflow:IsShown() and overflow:GetText():match("^%+%d+$"), "Overflow must report the hidden icon count")
local shownIcons = 0
for _, texture in ipairs(tile._headerIcons) do if texture:IsShown() then shownIcons = shownIcons + 1 end end
assert(shownIcons + tonumber(overflow:GetText():sub(2)) == 13,
    "Visible class textures plus +N must equal the live getter length")

local originalTruncate = W.TruncateToFit
local measurements, atlasWrites = 0, 0
W.TruncateToFit = function(self, ...)
    measurements = measurements + 1
    return originalTruncate(self, ...)
end
for _, texture in ipairs(tile._headerIcons) do
    local original = texture.SetAtlas
    texture.SetAtlas = function(self, ...)
        atlasWrites = atlasWrites + 1
        return original(self, ...)
    end
end
local power, glyph = tile._control, tile._control._powerIcon
local glyphWrites = 0
local originalGlyphTexture = glyph.SetTexture
glyph.SetTexture = function(self, ...)
    glyphWrites = glyphWrites + 1
    return originalGlyphTexture(self, ...)
end
measurements, atlasWrites, glyphWrites = 0, 0, 0
power:GetScript("OnEnter")(power)
assert(power:GetScript("OnEnter") and tile._hover == true
    and tile._bg.color, "Hover must immediately paint the outer visual state")
assert(measurements == 0 and atlasWrites == 0 and glyphWrites == 0,
    "Hover must not re-run text truncation, atlas metadata or the power glyph render")
power:GetScript("OnLeave")(power)
assert(tile._hover == false and measurements == 0 and atlasWrites == 0 and glyphWrites == 0,
    "Leaving hover must also remain visual-only")
print(string.format("PERF hover enter+leave: TruncateToFit=%d SetAtlas=%d power SetTexture=%d",
    measurements, atlasWrites, glyphWrites))
power:Click()
assert(state.on and power._state == true and glyphWrites > 0 and measurements > 0,
    "Clicking the power must still run the complete Render and reflect the new value")
assert(power._powerIcon.tint[1] == W.Skin.good[1] and power._powerIcon.tint[2] == W.Skin.good[2],
    "The click Render must apply the enabled power tint")

-- Refill the same getter array; width/title metadata must update without
-- allocating a replacement list.
local overflowBefore = tonumber(overflow:GetText():sub(2))
local liveHeaders = state.headers
for index = #liveHeaders, 1, -1 do liveHeaders[index] = nil end
liveHeaders[1] = { atlas = "classicon-warrior", texture = AM.AddonClasses[1].texture }
liveHeaders[2] = { atlas = "classicon-mage", texture = AM.AddonClasses[8].texture }
assert(cfg.getHeaderIcons() == liveHeaders and #liveHeaders == 2)
W:Refresh(host)
assert(not overflow:IsShown() and tile._headerIcons[1].IsShown and tile._headerIcons[1]:IsShown()
    and not tile._headerIcons[3]:IsShown() and overflowBefore > 0,
    "Shortening header data must hide stale textures and the +N overflow")
for _, texture in ipairs(tile._headerIcons) do texture.SetAtlas = nil end
W.TruncateToFit = originalTruncate
glyph.SetTexture = nil
W:ClearRefreshes(host)
host:Hide()

-- 3) Manager slot getters keep stable list identities but refill live class
-- rules and mode badges. The returned data must shrink and grow immediately.
local classRow = assert(rowForName("Addon2"), "The fixture must keep Addon2 visible")
local slot, slotTile = classRow._rightSlot, classRow._rightSlot.region
local classItem = slot.item
local classKey = classItem.primary or (classItem.source and classItem.source.name) or classItem.name
local rules = AM.db.addonClassRules
local oldRule = rules and rules[classKey] or nil
rules = rules or {}
AM.db.addonClassRules = rules
local allClasses = {}
for _, entry in ipairs(AM.AddonClasses) do allClasses[entry.key] = true end
rules[classKey] = allClasses
local iconData = slot.cfg.getHeaderIcons()
assert(#iconData == 13 and slot.cfg.getHeaderIcons() == iconData,
    "Header icon getter output must have stable identity across calls")
assert(iconData[1].atlas == "classicon-warrior" and iconData[13].atlas == "classicon-evoker")
UI.RefreshList()
assert(slot.region == slotTile and slotTile:GetHeight() > 60 and #slotTile._headerIcons == 13,
    "Thirteen class icons must still wrap and grow the manager row")
local allShown = true
for _, texture in ipairs(slotTile._headerIcons) do allShown = allShown and texture:IsShown() end
assert(allShown, "Wrapped manager cards must continue to show every class icon")
rules[classKey] = { WARRIOR = true }
local shorter = slot.cfg.getHeaderIcons()
assert(shorter == iconData and #shorter == 1 and shorter[1].atlas == "classicon-warrior",
    "Live rule changes must refill the same getter list and drop stale entries")
UI.RefreshList()
assert(slotTile._headerIcons[1]:IsShown() and not slotTile._headerIcons[2]:IsShown(), "Shrinking rules must hide stale icon textures")
rules[classKey] = nil
local emptyIcons = slot.cfg.getHeaderIcons()
assert(emptyIcons == iconData and #emptyIcons == 0 and slotTile:GetHeight() == 60,
    "Clearing class rules must restore the original compact row")
UI.RefreshList()
for _, texture in ipairs(slotTile._headerIcons) do assert(not texture:IsShown()) end

local modes = { "mythic", "raid", "pvp" }
local previousExcluded = {}
for _, mode in ipairs(modes) do previousExcluded[mode] = AM.IsModeItemExcluded(classItem, mode) end
AM.db.addonModes = type(AM.db.addonModes) == "table" and AM.db.addonModes or {}
for _, mode in ipairs(modes) do
    AM.db.addonModes[mode] = type(AM.db.addonModes[mode]) == "table" and AM.db.addonModes[mode] or {}
    AM.db.addonModes[mode][classKey] = nil
end
local badgeData = assert(slot.cfg.getBadges(), "Badge getter must return a list")
assert(#badgeData == 0)
AM.db.addonModes.mythic[classKey] = true
local mythicBadges = slot.cfg.getBadges()
assert(mythicBadges == badgeData and #mythicBadges == 1 and mythicBadges[1].texture:find("mythic", 1, true))
AM.db.addonModes.raid[classKey], AM.db.addonModes.pvp[classKey] = true, true
local threeBadges = slot.cfg.getBadges()
assert(threeBadges == badgeData and #threeBadges == 3)
assert(threeBadges[1].texture:find("mythic", 1, true)
    and threeBadges[2].texture:find("raid", 1, true)
    and threeBadges[3].texture:find("pvp", 1, true),
    "Live M/R/PVP exclusions must refill the same badge list in display order")
UI.RefreshList()
assert(#slotTile._badges >= 3, "Pooled badge controls must exist for all three exclusions")
for index = 1, 3 do assert(slotTile._badges[index]:IsShown()) end
for _, mode in ipairs(modes) do AM.db.addonModes[mode][classKey] = nil end
local noBadges = slot.cfg.getBadges()
assert(noBadges == badgeData and #noBadges == 0, "Removing exclusions must clear stale badge entries")
UI.RefreshList()
for _, badge in pairs(slotTile._badges) do assert(not badge:IsShown()) end
for _, mode in ipairs(modes) do
    if previousExcluded[mode] then AM.db.addonModes[mode][classKey] = true end
end
if oldRule ~= nil then rules[classKey] = oldRule else rules[classKey] = nil end

-- 4) Owner-scoped refresh uses the new index while the public canonical list
-- keeps its identity/order and unscoped Refresh still visits every callback.
local ownerA, ownerB, ownerError = {}, {}, {}
local baseRefresh, baseCount = W._refresh, #W._refresh
local calls = { a = 0, b = 0, errorTail = 0 }
W:BeginPage(ownerA)
W:RegisterRefresh(function() calls.a = calls.a + 1 end)
W:RegisterRefresh(function() calls.a = calls.a + 1 end)
W:EndPage()
W:BeginPage(ownerB)
W:RegisterRefresh(function() calls.b = calls.b + 1 end)
W:EndPage()
W:BeginPage(ownerError)
W:RegisterRefresh(function() error("expected refresh error") end)
W:RegisterRefresh(function() calls.errorTail = calls.errorTail + 1 end)
W:EndPage()
assert(W._refresh == baseRefresh and #W._refresh == baseCount + 5, "The compatibility refresh mirror must stay in place")
assert(#W._refreshByOwner[ownerA] == 2 and #W._refreshByOwner[ownerB] == 1 and #W._refreshByOwner[ownerError] == 2,
    "Owner buckets must contain only that owner's callbacks")
W:Refresh(ownerA)
assert(calls.a == 2 and calls.b == 0 and calls.errorTail == 0, "Scoped refresh must only dispatch the requested owner")
local oldRefreshError = W.lastRefreshError
W:Refresh(ownerError)
assert(calls.errorTail == 1 and tostring(W.lastRefreshError):find("expected refresh error", 1, true),
    "Owner dispatch must keep pcall isolation and error reporting")
W.lastRefreshError = oldRefreshError
calls.a, calls.b = 0, 0
W:Refresh()
assert(calls.a == 2 and calls.b == 1, "Unscoped Refresh must continue to visit every owner in the canonical list")
local currentB = W._refreshByOwner[ownerB]
W:ClearRefreshes(ownerB)
assert(W._refresh == baseRefresh and #W._refresh == baseCount + 4 and currentB ~= nil and W._refreshByOwner[ownerB] == nil,
    "Clearing one owner must compact the same mirror table without disturbing other entries")
W:Refresh(ownerB)
assert(calls.b == 1, "Cleared owner callbacks must not run again")
W:Refresh(ownerA)
assert(calls.a == 4, "Other owners must survive one owner's clear")
W:BeginPage(ownerA)
W:RegisterRefresh(function() calls.a = calls.a + 1 end)
W:EndPage()
assert(#W._refresh == baseCount + 3 and #W._refreshByOwner[ownerA] == 1, "Rebuilding one page must replace only its callbacks")
W:Refresh(ownerA)
assert(calls.a == 5, "Rebuilt page refreshes one replacement callback")
W:ClearRefreshes(ownerA); W:ClearRefreshes(ownerError)
assert(W._refresh == baseRefresh and #W._refresh == baseCount, "Owner cleanup must restore the original mirror")

-- StatusTicker reuses its row/signature arrays and caches text measurement.
-- State changes still repaint text/colour without restarting or remeasuring.
local tickerHost = CreateFrame("Frame", nil, UIParent)
tickerHost:SetSize(180, 20)
local tickerOwner = {}
local tickerState = { label = "Macro:", value = "ON" }
local tickerItems = {
    { key = "macro", label = function() return tickerState.label end, getText = function() return tickerState.value end },
    { key = "loot", label = "Loot:", getText = function() return "OFF" end },
}
W:BeginPage(tickerOwner)
local ticker = W:StatusTicker(tickerHost, {
    width = 180, height = 18, stateTexts = { "ON", "OFF", "-" },
    items = function() return tickerItems end,
})
W:EndPage()
local tickerRows, tickerSignature = ticker.rows, ticker._signature
local tickerRow, tickerRow2 = tickerRows[1], tickerRows[2]
local tickerMeasures = 0
for _, row in ipairs(tickerRows) do
    for _, text in ipairs({ row._label, row._value }) do
        local original = text.GetStringWidth
        text.GetStringWidth = function(self, ...)
            tickerMeasures = tickerMeasures + 1
            return original(self, ...)
        end
    end
end
local firstLayout = ticker.layout
W:Refresh(ticker)
assert(ticker.rows == tickerRows and ticker._signature == tickerSignature
    and tickerRows[1] == tickerRow and tickerRows[2] == tickerRow2 and tickerMeasures == 0,
    "Unchanged ticker state must reuse rows/signature and perform zero repeated width measurements")
tickerState.value = "OFF"
W:Refresh(ticker)
assert(tickerRow._value:GetText() == "OFF" and tickerMeasures == 0 and ticker.layout == firstLayout,
    "A same-width state change must repaint without rescaling or restarting playback")
print(string.format("PERF ticker unchanged + same-width state change: width measurements=%d", tickerMeasures))
tickerState.label = "Macro settings:"
W:Refresh(ticker)
assert(tickerMeasures == 1 and ticker.layout ~= firstLayout,
    "A changed label must measure only that label and update the layout signature")
print(string.format("PERF ticker changed label: width measurements=%d (only the changed label)", tickerMeasures))
tickerItems[2] = nil
W:Refresh(ticker)
assert(ticker.rows == tickerRows and #tickerRows == 1 and ticker._signature == tickerSignature and not tickerRow2:IsShown(),
    "Removing a status must clear the reused row/signature tails and hide its pooled row")
tickerItems[2] = { key = "loot", label = "Loot:", getText = function() return "ON" end }
W:Refresh(ticker)
assert(#tickerRows == 2 and tickerRows[2] == tickerRow2 and tickerRow2:IsShown(),
    "A returning status must reuse its pooled row and stable rows table")
W:ClearRefreshes(ticker)
ticker:Hide()
tickerHost:Hide()

-- 5) Render scratch state for virtual scrolling is allocated once per list,
-- not once per wheel/scroll render.
local virtualRender = UI.addonListPanel.virtualRender
local before = findUpvalues(virtualRender)
assert(type(before.Ensure) == "function" and type(before.configuredStamp) == "number",
    "Virtual Render must expose reusable scratch state")
local scratch, stampBefore = assert(findUpvalues(before.Ensure).configured), before.configuredStamp
assert(type(scratch) == "table", "Ensure must capture the stable configured scratch table")
for _ = 1, 10 do UI.RefreshListRows() end
local after = findUpvalues(virtualRender)
assert(findUpvalues(after.Ensure).configured == scratch and after.Ensure == before.Ensure
    and after.configuredStamp >= stampBefore + 10,
    "Repeated scroll renders must reuse the configured table and Ensure closure")
print(string.format("PERF scroll scratch reused across 10 renders: configured=%s Ensure=%s stamp=%d->%d",
    tostring(findUpvalues(after.Ensure).configured == scratch), tostring(after.Ensure == before.Ensure), stampBefore, after.configuredStamp))

-- IsSecret must safely probe the client function and tolerate missing or
-- throwing implementations without leaking an error into text measurement.
local originalSecretProbe = rawget(_G, "issecretvalue")
local token = {}
_G.issecretvalue = function(value) return value == token end
assert(W.IsSecret(token) == true and W.IsSecret(42) == false)
_G.issecretvalue = function() error("simulated secret probe failure") end
assert(W.IsSecret(42) == false, "A throwing probe must fail closed to false without escaping")
_G.issecretvalue = true
assert(W.IsSecret(42) == false, "A non-function global must be ignored")
_G.issecretvalue = originalSecretProbe

-- 6) Detail snapshots use two stable buffers, child lists reuse one live table,
-- state-only refreshes keep child cards, and a real snapshot change still
-- takes the full rebuild boundary without replacing the pooled holder.
local cache, panel = AM.Cache, UI.detailPanel
local parentName, childName = "PerfDetailParent", "PerfDetailChild"
local childInfo = { name = childName, title = "Perf Detail Child", titleEN = "Perf Detail Child", titleZH = "Perf Detail Child",
    version = "1", notes = "", enabled = true, loaded = true, technical = false }
local parentInfo = { name = parentName, title = "Perf Detail Parent", titleEN = "Perf Detail Parent", titleZH = "Perf Detail Parent",
    version = "1", enabled = true, loaded = true, installed = 2, loadedCount = 1, adapted = true }
local parentItem = { type = "singleBundle", name = parentName, primary = parentName, title = "Perf Detail Parent",
    titleEN = "Perf Detail Parent", titleZH = "Perf Detail Parent", children = { childInfo }, installed = 2,
    loadedCount = 1, enabled = true, loaded = true, category = "other", adapted = true, notes = "" }
local oldParentInfo, oldChildInfo = cache.addons[parentName], cache.addons[childName]
local oldFamilies = cache.addonFamilies
local oldFamily, oldDisplayLength = oldFamilies and oldFamilies[parentName] or nil, #cache.display
local oldSelectedType, oldSelectedKey = AM.State.selectedType, AM.State.selectedKey
cache.addons[parentName], cache.addons[childName] = parentInfo, childInfo
cache.addonFamilies = oldFamilies or {}
cache.addonFamilies[parentName] = { childInfo }
cache.display[#cache.display + 1] = parentItem
AM.SelectItem(parentItem)
UI.RefreshDetail()
local childrenTable = assert(panel.detailChildren)
assert(#childrenTable == 1 and childrenTable[1] == childInfo)
local snapshotStable, snapshotBuffer = assert(panel.detailSnapshot), assert(panel.detailSnapshotBuffer)
local holder = assert(panel.childCards, "A real child must create the pooled child-card holder")
local childRow = assert(panel.childCardsAPI:GetRow(1))
local childRegion = childRow.tile._leftRegion
local childOriginal = childRegion._addonRefresh
local childRenders = 0
childRegion._addonRefresh = function()
    childRenders = childRenders + 1
    return childOriginal()
end
childInfo.enabled = false
UI.RefreshDetail()
childRegion._addonRefresh = childOriginal
assert(childRenders == 1, "A same-detail refresh must repaint each child card once through the pooled list")
assert(panel.detailSnapshot == snapshotStable and panel.detailSnapshotBuffer == snapshotBuffer
    and panel.detailChildren == childrenTable and panel.childCards == holder,
    "A state-only detail refresh must keep both buffers, the live child list and childCards holder")
assert(panel.childCardsAPI:GetRow(1) == childRow, "The pooled child row must stay reusable for state-only changes")
childInfo.version = "2"
UI.RefreshDetail()
assert(panel.detailChildren == childrenTable and panel.childCards == holder
    and panel.childCardsAPI:GetRow(1) == childRow,
    "A full detail rebuild must still reuse the child list and pooled child cards")
assert(panel.detailSnapshot ~= snapshotStable and panel.detailSnapshotBuffer == snapshotStable,
    "Snapshot change must swap the two stable buffers instead of allocating a fresh table")
-- Restore the surrounding fixture's selection and injected cache entries.
cache.display[#cache.display] = nil
cache.addons[parentName], cache.addons[childName] = oldParentInfo, oldChildInfo
if oldFamily ~= nil then cache.addonFamilies[parentName] = oldFamily else cache.addonFamilies[parentName] = nil end
if oldFamilies == nil then cache.addonFamilies = nil end
assert(#cache.display == oldDisplayLength)
AM.State.selectedType, AM.State.selectedKey = oldSelectedType, oldSelectedKey
UI.RefreshDetail()
print("PASS: list render coalescing, visual-only hover, stable dynamic getter arrays, owner refresh buckets, reusable scroll scratch and detail buffers")
