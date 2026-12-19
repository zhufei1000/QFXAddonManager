-- lua tests/test_macro_drag.lua
-- Optional: pipe Blizzard_MacroUI.lua into this test with --native.
-- The fixture models inherited protection. Only WoW can verify it in combat.
local function noop() end
local function onLoad(frame) PanelTemplates_SetNumTabs(frame, 2) end
if arg[1] == "--native" then
    UIPanelWindows, StaticPopupDialogs = {}, {}
    EventRegistry = { RegisterCallback = noop }
    PanelTemplates_SetTab = noop
    assert(load(io.read("*a")))()
    onLoad = MacroFrameMixin.OnLoad
end

local function scenario(opts)
    local hook, module, onEvent
    local created, ready, protected = 0, false, opts.protected or false
    local db = {enabled = opts.enabled ~= false}
    MacroFrame, MacroPopupFrame = nil, nil
    local saved = { modules = { macro_enhance = db } }
    local frame = {
        MacroSelector = {
            AdjustScrollBarOffsets = noop, SetSetupCallback = noop,
            SetCustomStride = noop, SetCustomPadding = noop, SetSelectedCallback = noop,
            GetScale = function() return 1 end,
        },
        SelectedMacroButton = { SetScript = noop },
        IsShown = function() return false end,
        IsProtected = function() return protected, false end,
        IsForbidden = function() return opts.forbidden or false end,
        GetWidth = function() return 338 end, GetHeight = function() return 424 end,
        SetSize = function() assert(ready) end,
        HookScript = function(_, event) assert(ready and event == "OnHide") end,
        StartMoving = function() error("addon tried to move MacroFrame directly") end,
    }
    InCombatLockdown = function() return opts.combat or false end
    PanelTemplates_SetNumTabs = function(target, n)
        assert(n == 2)
        if hook and not opts.missed then hook(target, n) end
    end
    hooksecurefunc = function(name, fn)
        assert(name == "PanelTemplates_SetNumTabs" and not hook)
        hook = fn
    end
    CreateFrame = function(kind, name, parent, template)
        assert(not ready and not InCombatLockdown() and not protected)
        assert(kind == "Frame" and not name and parent == frame and template == "SecureHandlerBaseTemplate")
        created = created + 1
        return {
            SetSize = function(_, w, h) assert(w == 1 and h == 1) end,
            SetPoint = function(_, point, anchor)
                assert(point == "TOPLEFT" and anchor == frame)
                protected = true
            end,
        }
    end
    local function loadUI(name)
        assert(name == "Blizzard_MacroUI")
        MacroFrame = frame
        PanelTemplates_SetNumTabs({}, 2)
        assert(created == 0)
        onLoad(frame)
        -- A mover can inspect the frame before the manager's ADDON_LOADED.
        ready = true
        opts.missed = false
        assert(created == opts.expected)
        if opts.expected == 1 then assert(frame:IsProtected()) end
        MacroPopupFrame = {HookScript = noop}
        if onEvent then onEvent("ADDON_LOADED", name) end
        PanelTemplates_SetNumTabs(frame, 2)
        assert(created == opts.expected)
    end
    local ns = {
        Builtin = {savedDB = saved},
        Compat = {
            IsAddOnLoaded = function(name) return name == "BlizzMove" and not opts.absent and not opts.late end,
            LoadAddOn = loadUI,
        },
        GetModuleDefaults = function() return { enabled = true } end,
        GetModuleDB = function() assert(opts.login) return db end,
        RegisterModule = function(_, info) module = info end,
        RegisterModuleEvents = function(_, _, handler) onEvent = handler end,
        RegisterEvent = noop, UnregisterEvent = noop,
    }
    assert(loadfile("QFXAddonManager/Toolbox/Core/Modules/MacroEnhance.lua"))("QFXAddonManager", {
        ToolboxRuntime = {AddFile = function(_, _, fn) fn("QFXAddonManager", ns) end},
    })
    if opts.login then
        opts.late = false
        ns.db = saved
        module.OnEnable()
        module.ApplySettings()
    else
        opts.combat = opts.loadInCombat
        loadUI("Blizzard_MacroUI")
    end
    assert(ready and created == opts.expected)
end
scenario({login = true, expected = 1})
scenario({login = true, late = true, expected = 1})
scenario({expected = 1})
scenario({absent = true, expected = 0})
scenario({enabled = false, expected = 0})
scenario({protected = true, expected = 0})
scenario({forbidden = true, expected = 0})
scenario({loadInCombat = true, expected = 0})
scenario({missed = true, expected = 0})
print("Macro drag setup: early load, login preload and guard cases passed")
