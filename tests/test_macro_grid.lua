-- lua tests/test_macro_grid.lua
-- Optional: pipe Blizzard's ScrollBoxStride.lua to this test with --stride.
local stride
if arg[1] == "--stride" then
    Round = function(n) return math.floor(n + 0.5) end
    ScrollBoxViewUtil = { CheckDataIndicesReturn = function(a, b) return a, b end }
    assert(load(io.read("*a")))()
    stride = ScrollBoxListStrideMixin
end
local db, module, deferred = { enabled = false }
local handler, loads, subscriptions = nil, 0, 0
local ns = {
    GetModuleDB = function() return db end,
    GetModuleDefaults = function() return db end,
    RegisterModule = function(_, info) module = info end,
    RegisterModuleEvents = function(_, _, fn) handler = fn end,
    UnregisterModuleEvents = function() handler = nil end,
    RegisterEvent = function(event, _, fn)
        assert(event == "PLAYER_REGEN_ENABLED")
        subscriptions = subscriptions + 1
        deferred = fn
    end,
    UnregisterEvent = function() deferred = nil end,
}
local combat, initialized = false, false
function InCombatLockdown() return combat end
Constants = { MacroConsts = { MAX_ACCOUNT_MACROS = 120, MAX_CHARACTER_MACROS = 30 } }
local function frame(w, h)
    local scale = 1
    return {
        GetScale = function() return scale end,
        SetScale = function(_, n) assert(not initialized and not combat) scale = n end,
        IsShown = function() return false end,
        HookScript = function(self, script, fn) self[script] = fn end,
        GetWidth = function() return w end,
        GetHeight = function() return h end,
        SetSize = function(_, x, y) assert(not initialized and not combat) w, h = x, y end,
        GetPoint = function() return "TOPLEFT", MacroFrame, "TOPLEFT", 12, -66 end,
        ClearAllPoints = function() end, SetPoint = function() end,
    }
end
local selector, box = frame(319, 146), frame()
selector.ScrollBox = box
ns.Compat = { LoadAddOn = function(name)
    assert(name == "Blizzard_MacroUI" and not combat and not MacroFrame)
    loads = loads + 1
    MacroFrame, MacroPopupFrame = frame(338, 424), frame()
    MacroFrame.MacroSelector = selector
    handler("ADDON_LOADED", name)
    return true
end }
local secret = {}
function issecretvalue(value) return value == secret end
function canaccessvalue(value) return value ~= secret end
function box:IsForbidden() return false end
function box:IsProtected() return self.protected or false end
function box:CanChangeProtectedState() return true end
function selector:GetStride() return 6 end
function selector:GetButtonWidth() return 36 end
function selector:GetButtonHeight() return 36 end
local size, first, scroll, buttons = 120, 1, 0, {}
local view = {
    GetStride = selector.GetStride, IsVirtualized = function() return true end,
    HasIdenticalStrideExtent = function() return true end,
    GetIdenticalStrideExtent = selector.GetButtonHeight, GetElementExtent = selector.GetButtonHeight,
    GetExtentSpacing = function() return 13 end, GetDataProviderSize = function() return size end,
}
function box:GetView() return initialized and view or nil end
function box:GetFrames() return buttons end
function box:GetDataIndexBegin() return first end
function box:GetDataProviderSize() return size end
function box:GetScrollPercentage() return scroll / 341 end
function box:GetDerivedScrollOffset() return scroll end
function box:GetVisibleExtent() return math.floor(selector:GetHeight() / self:GetScale() + 0.5) end
function box:GetUpperPadding() return 5 end
function box:Update() error("the addon drove a native update") end
local postUpdate
function hooksecurefunc(target, name, fn)
    assert(target == box and name == "Update" and not postUpdate)
    postUpdate = fn
end
local function loadModule()
    assert(loadfile("QFXAddonManager/Toolbox/Core/Modules/MacroEnhance.lua"))("QFXAddonManager", {
        ToolboxRuntime = { AddFile = function(_, _, fn) fn("QFXAddonManager", ns) end },
    })
end
loadModule()
module.ApplySettings()
assert(loads == 0 and not deferred)
db.enabled = true
module.OnEnable()
module.ApplySettings()
assert(loads == 1 and not MacroFrame:IsShown())
assert(postUpdate and MacroFrame:GetWidth() == 508 and MacroFrame:GetHeight() == 564)
assert(selector:GetWidth() == 489 and selector:GetHeight() == 244 and box:GetVisibleExtent() == 636)
db.enabled = false
module.OnDisable()
assert(selector:GetWidth() == 319 and box:GetScale() == 1)
db.enabled = true
module.OnEnable()
initialized = true
local pool, points, writes = {}, {}, 0
for i = 1, 120 do
    local p = {}
    pool[i] = setmetatable({
        IsForbidden = function() return p.forbidden or false end,
        IsProtected = function() return p.protected or false end,
        CanChangeProtectedState = function() return not p.locked end,
        GetScale = function() return p.scale or 1 end,
        SetScale = function(_, s) writes, p.scale = writes + 1, s end,
        ClearAllPoints = function() writes, p.x = writes + 1, nil end,
        SetPoint = function(_, point, anchor, rel, x, y)
            assert(point == "TOPLEFT" and anchor == box and rel == point)
            writes = writes + 1
            p.x, p.y = x, y
        end,
    }, { __newindex = function() error("wrote native button state") end })
    points[i] = p
end
local function check(n, offset)
    size, scroll = n, offset
    local last
    if stride then
        first, last = stride.CalculateDataIndices(view, box)
    else
        first = 1 + 6 * math.max(0, math.floor((offset + 7) / 49))
        last = math.min(size, 6 * math.ceil((offset + 636 - 5) / 49))
    end
    buttons = {}
    for i = first, last do buttons[#buttons + 1] = pool[#buttons + 1] end
    postUpdate(box)
    for slot = 0, n - 1 do
        local y = offset - 5 - math.floor(slot / 10) * 49
        if y < 36 and y > -244 then
            local i = slot + 2 - first
            assert(buttons[i], ("missing %d at %d"):format(slot + 1, offset))
            assert(math.abs(points[i].scale * box:GetScale() - 1) < 0.001)
            assert(points[i].x == 5 + (slot % 10) * 47 and math.abs(points[i].y - y) < 0.001)
        end
    end
end
-- First opening in combat, then recycled buttons while out of combat.
for _, state in ipairs({ true, false }) do
    combat = state
    for offset = 0, 341 do check(120, offset) end
    check(30, 0)
    check(120, 0)
    assert(not deferred)
end
combat = true
local before = writes
local tail = points[#buttons]
-- Even if only the last button is unsafe, earlier ones must not move.
for _, field in ipairs({ "protected", "locked", "forbidden", "scale" }) do
    local old = tail[field]
    tail[field] = field == "scale" and secret or true
    postUpdate(box)
    tail[field] = old
    assert(writes == before and deferred, field)
end
tail.protected = secret
postUpdate(box)
tail.protected = nil
box.protected = true
postUpdate(box)
box.protected = nil
assert(writes == before and subscriptions == 1)
combat = false
assert(deferred)("PLAYER_REGEN_ENABLED")
assert(not deferred and writes > before)
db.enabled = false
module.OnDisable()
assert(box:GetVisibleExtent() == 636, "a live grid must not be resized when disabled")

-- A reload in combat with no Blizzard UI must not load it until regen.
MacroFrame, MacroPopupFrame = nil, nil
initialized, postUpdate, selector, box = false, nil, frame(319, 146), frame()
selector.ScrollBox = box
loadModule()
combat, db.enabled = true, true
module.OnEnable()
assert(deferred and loads == 1)
db.enabled = false
module.OnDisable()
assert(not deferred and loads == 1)
db.enabled = true
module.OnEnable()
combat = false
assert(deferred)("PLAYER_REGEN_ENABLED")
assert(not deferred and loads == 2 and MacroFrame:GetWidth() == 508)
print("Macro grid passed: preload, 342 positions in and out of combat, both tabs, protected and deferred layouts")
