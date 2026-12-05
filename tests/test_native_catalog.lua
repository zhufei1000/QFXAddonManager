local root = "QFXAddonManager_Config/"
local tocFiles = dofile("tools/toc_lua_files.lua")
local toc = root .. "QFXAddonManager_Config.toc"
local allowed = { Common = true, QFXBeggar = true, QfxUI_Installer = true, QFXSkillAlerts = true }
local adapters = 0
for path in tocFiles(toc, "Integration", "standard") do
    local name = path:match("^Integration/Adapters/(.+)%.lua$")
    if name then
        assert(allowed[name], "Ordinary addon regained a dedicated script: " .. name)
        adapters = adapters + 1
    end
end
assert(adapters == 4)

-- The common and per-client directories contain data, not addon callbacks.
local function CheckData(value)
    if type(value) == "table" then
        for key, item in pairs(value) do CheckData(key); CheckData(item) end
    else
        assert(type(value) ~= "function" and type(value) ~= "userdata")
    end
end
local rows = 0
local env = { _G = { QFXAddonManager = { AdapterUtils = {
    ApplyCatalog = function(data) rows = rows + #data; CheckData(data) end,
} } } }
for _, name in ipairs({"Common", "Retail", "Forever"}) do
    assert(loadfile(root .. "Integration/Catalog/" .. name .. ".lua", "t", env))()
end
assert(rows >= 120)

local installed = {
    ["DBM-Core"] = true, Bagnon = true, Baganator = true, GroupFinder = true, QFXSystemBar = true,
    QFXfocus = true, QFXTalents = true, Auctionator = true, BlizzMove = true, AbilityTimeline_zhCN = true, HomeBound = true,
}
local switch
local AM = { L = { OPEN_OPTIONS_FAILED = "unavailable", COMBAT_LOCKED_TIP = "combat" }, Cache = {},
    API = { GetAddOnInfo = function(name) if installed[name] then return name end end },
    Toolbox = { RegisterSummarySwitch = function(key, spec) assert(key == "qfxtalents_recommendations"); switch = spec end },
}
QFXAddonManager = AM
CreateFrame = function() error("Catalog must not create frames") end
hooksecurefunc = function() error("Catalog must not hook addon settings") end
AM.API.LoadAddOn = function() error("Catalog setup must not load plugins") end
for _, path in ipairs({"Core/Registry.lua", "Core/Groups.lua", "Core/Modules.lua",
    "Configs/KnownAddons.lua", "Configs/Groups.lua", "Configs/Modules.lua"}) do
    assert(loadfile("QFXAddonManager/" .. path))("QFXAddonManager", AM)
end
for _, path in ipairs({"Adapters/Common.lua", "Catalog.lua", "Catalog/Common.lua", "Catalog/Retail.lua"}) do
    assert(loadfile(root .. "Integration/" .. path))("QFXAddonManager_Config", { Manager = AM })
end
local function Open(name, ...)
    return assert(AM.Registry.GetOpenOptions(name), name)(...)
end
assert(not AM.Registry.Get("AbilityTimeline") and AM.Registry.Get("AbilityTimeline_zhCN").technical)
assert(not AM.Registry.Get("EllesmereUI") and not AM.Registry.GetOpenOptions("Plater"))
assert(not AM.Registry.GetEmbeddedSettings("QFXSystemBar") and AM.Modules.Get("qfxsystembar").downloadURL)
assert(AM.Registry.Get("QFXTalentData_MythicPlus").technical and not AM.Registry.GetOpenOptions("QFXTalents"))
assert(AM.Modules.Get("dbm").primary == "DBM-Core" and AM.Registry.Get("DBM-Core").group == "dbm")

local last
DBM = { LoadGUI = function(self) assert(self == DBM); last = "native" end }
SlashCmdList = {
    DBM = function(arg) assert(arg == ""); last = "fallback" end,
    QFX_BAG_TEST = function(arg) assert(arg == "config"); last = "slash" end,
    Baganator = function(arg) assert(arg == ""); last = "slash-key" end,
}
SLASH_QFX_BAG_TEST1 = "/bagnon"
assert(Open("DBM-Core") and last == "native")
DBM.LoadGUI = nil
assert(Open("DBM-Core") and last == "fallback")
assert(Open("Bagnon") and last == "slash")
assert(Open("Baganator") and last == "slash-key")
Auctionator = { State = { OptionsCategory = {GetID = function() return 17 end} } }
Settings = { OpenToCategory = function(id) assert(id == 17); last = "category" end }
assert(Open("Auctionator") and last == "category")
local function Category(id, categorySet, child)
    return {
        GetName = function() return "Home Bound" end,
        GetID = function() return id end,
        GetCategorySet = function() return categorySet end,
        HasParentCategory = function() return child end,
    }
end
local categories = { Category(11, 1), Category(12, 2, true), Category(27, 2) }
SettingsPanel = { GetAllCategories = function() return categories end }
Settings.CategorySet = { Game = 1, AddOns = 2 }
Settings.OpenToCategory = function(id) assert(id == 27); last = "unique addon category" end
assert(Open("HomeBound") and last == "unique addon category")
categories = { Category(11, 1), Category(27, 2), Category(28, 2) }
assert(not pcall(Open, "HomeBound"), "Two top-level addon categories with the same name must not be guessed")
categories = { Category(11, 1), Category(12, 2, true) }
assert(not pcall(Open, "HomeBound"), "An explicit name must not select a system or child category")
QFXSystemBarAPI = { OpenNativeOptions = function(key) assert(key == "bags"); last = key end }
assert(Open("QFXSystemBar", "bags") and last == "bags")
local managerOpen = function() error("Must not reenter the management window") end
QFXAddonManagerAPI = { OpenAddonSettings = managerOpen }
QFXfocusAPI = { OpenOptions = function()
    assert(not QFXAddonManagerAPI.OpenAddonSettings)
    last = "direct"
end }
assert(Open("QFXfocus") and last == "direct" and QFXAddonManagerAPI.OpenAddonSettings == managerOpen)
GroupFinder = { MainFrame = { OpenSettingsTab = function() return false, "original reason" end } }
local ok, reason = pcall(Open, "GroupFinder")
assert(not ok and reason:find("original reason", 1, true))
local registry = { GetOptionsTable = function(_, app, kind, ui)
    assert(app == "BlizzMove" and kind == "dialog" and ui == "QFXAddonManager-1.1.0")
    return {}
end }
local dialog = { Open = function(_, app) assert(app == "BlizzMove"); last = "ace" end }
LibStub = function(name, silent)
    assert(silent)
    return name == "AceConfigDialog-3.0" and dialog or registry
end
assert(Open("BlizzMove") and last == "ace")
assert(not switch.available())
QFXTalentsDB = { showPercentages = true }
QFXTalents = { SetPercentagesEnabled = function(on, refresh)
    assert(refresh); QFXTalentsDB.showPercentages = on
end }
assert(switch.available() and switch.get())
switch.set(false); assert(not switch.get())
InCombatLockdown = function() return true end
ok, reason = pcall(Open, "Bagnon")
assert(not ok and reason:find("combat", 1, true) and last == "ace")
print(("PASS: %d native catalog rows; only two owned settings windows and the voice adapter; slash, API, Ace, package and combat contracts"):format(rows))
