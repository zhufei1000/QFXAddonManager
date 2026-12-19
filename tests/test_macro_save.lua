-- lua tests/test_macro_save.lua
-- Guard the inputs to native SaveMacro. Lua alone cannot reproduce WoW taint.
local db, module, events = { enabled = true }, nil, {}
local ns = {
    GetModuleDB = function() return db end,
    GetModuleDefaults = function() return { enabled = true } end,
    RegisterModule = function(_, info) module = info end,
    RegisterEvent = function(event, _, handler) events[event] = handler end,
    UnregisterEvent = function(event) events[event] = nil end,
}
local combat = false
function InCombatLockdown() return combat end

local function frame(w, h)
    local scripts = {}
    return {
        scripts = scripts,
        HookScript = function(_, name, fn)
            assert(not scripts[name], "duplicate hook")
            scripts[name] = fn
        end,
        IsShown = function(self) return self.shown end,
        GetPoint = function() return "TOPLEFT", MacroFrame, "TOPLEFT", 12, -66 end,
        ClearAllPoints = function() end,
        SetPoint = function() end,
        GetWidth = function() return w end,
        GetHeight = function() return h end,
        SetSize = function(_, width, height)
            assert(not combat and not MacroFrame.shown, "live editor reflow")
            w, h = width, height
        end,
    }
end
MacroFrame, MacroFrameText, MacroPopupFrame = frame(338, 424), frame(286, 85), frame()
local selector = frame(319, 146)
-- Already initialized. The addon must neither resize the selector nor touch its view.
selector.ScrollBox = { GetView = function() return {} end }
MacroFrame.MacroSelector = selector
local scale, index, draft = 1, 1, nil
function selector:GetScale() return scale end
function selector:SetScale(value)
    assert(not combat and not MacroFrame.shown)
    scale = value
end
function selector:SetSize() error("selector resize can force ScrollBox:FullUpdate") end
function selector:GetSelectedIndex() return index end
function MacroFrameText:GetText() return draft end
setmetatable(selector, {
    __index = function(_, key) error("unexpected native selector access: " .. key) end,
    __newindex = function(_, key) error("native selector write: " .. key) end,
})

local saved = {}
function EditMacro(id, _, _, body)
    assert(body and not saved[id])
    saved[id] = body
end
local function save(self)
    if self.textChanged then
        EditMacro(self.macroBase + selector:GetSelectedIndex(), nil, nil, MacroFrameText:GetText())
        self.textChanged = nil
    end
end
local function changeTab(self, tab)
    self.selectedTab = tab
    self:SaveMacro()
    self.macroBase = tab == 2 and 120 or 0
end
MacroFrame.SaveMacro, MacroFrame.ChangeTab = save, changeTab

assert(loadfile("QFXAddonManager/Toolbox/Core/Modules/MacroEnhance.lua"))("QFXAddonManager", {
    ToolboxRuntime = { AddFile = function(_, _, fn) fn("QFXAddonManager", ns) end },
})
module.OnEnable()
assert(scale > 1 and MacroFrameText:GetWidth() == 456 and not next(selector.scripts))
assert(MacroFrame.SaveMacro == save and MacroFrame.ChangeTab == changeTab)
MacroFrame.shown, MacroFrame.macroBase = true, 0
draft, MacroFrame.textChanged = "/say general", 1
module.ApplySettings()
assert(not next(saved) and MacroFrame.textChanged == 1)
MacroFrame:ChangeTab(2)
assert(saved[1] == "/say general")

index, draft, MacroFrame.textChanged = 2, "/say character", 1
db.enabled, combat = false, true
module.OnDisable()
combat = false
assert(events.PLAYER_REGEN_ENABLED)("PLAYER_REGEN_ENABLED")
assert(scale > 1 and MacroFrame.textChanged == 1 and not saved[122])
MacroFrame:ChangeTab(1)
assert(saved[122] == "/say character")

index, draft, MacroFrame.textChanged = 3, "/say close", 1
MacroFrame.shown = false
MacroFrame:SaveMacro()
MacroFrame.scripts.OnHide(MacroFrame)
assert(saved[3] == "/say close" and scale == 1 and MacroFrameText:GetWidth() == 286)
assert(not next(events))
print("Macro tab and close save boundaries passed")
