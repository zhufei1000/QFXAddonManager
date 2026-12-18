-- Simulate the native add-on list, including its separate loaded and enabled states.
local names = {"Plain", "Plain_Data", "Guarded", "Restricted", "Mixed", "Rejected", "Unreadable"}
local states, writes = {}, 0
for _, name in ipairs(names) do states[name] = 2 end
states.Mixed = 1
C_AddOns = {}
function C_AddOns.GetNumAddOns() return #names end
function C_AddOns.GetAddOnInfo(id) return names[id] or (states[id] and id) end
function C_AddOns.GetAddOnMetadata(name, key)
    if name == "Guarded" and key == "GuardedAddOn" then return "1" end
end
function C_AddOns.GetAddOnDependencies(name) if name == "Plain_Data" then return "Plain" end end
local mixedPlayer = 0
function UnitName() return "Tester" end
function C_AddOns.GetAddOnEnableState(name, player)
    if name == "Mixed" and player == "Tester" then return mixedPlayer end
    return states[name]
end
function C_AddOns.IsAddOnLoaded() return true end
function C_AddOns.EnableAddOn(name) writes = writes + 1; states[name] = 2 end
function C_AddOns.DisableAddOn(name)
    writes = writes + 1
    if name ~= "Rejected" then states[name] = 0 end
end
local class = "MAGE"
function UnitClass() return class, class end
function CreateFrame()
    return {
        RegisterEvent = function(self, event) self[event] = true end,
        SetScript = function(self, key, fn) self[key] = fn end,
    }
end
local saved = {Plain=true, Plain_Data=false, Guarded=false, Restricted=true,
    Mixed=true, Absent=true, Rejected=false, Unreadable=true}
QFXAddonManagerDB = {addonEnablement=saved, addonDefaultsInitialized=true,
    addonClassRules={Restricted={WARRIOR=true}}}
local function boot()
    local am = {name="QFXAddonManager", L={}}
    for _, file in ipairs({"API","DB","Registry","Groups","Modules","Scanner","AddonModes","AddonClasses","Loader","Init"}) do
        assert(loadfile("QFXAddonManager/Core/" .. file .. ".lua"))(am.name, am)
    end
    local frame = am.eventFrame
    assert(frame.PLAYER_LOGOUT)
    frame:OnEvent("ADDON_LOADED", am.name)
    am.State.category = "all"
    am.ScanAddOns()
    return am
end
local am = boot()
assert(saved.Mixed and am.db.addonEnablement ~= saved, "Old account preferences remain intact")
saved = am.db.addonEnablement
assert(states.Rejected == 2 and saved.Rejected == false)
am.eventFrame:OnEvent("PLAYER_LOGOUT")
assert(saved.Rejected == false, "A rejected restore is not a native enable")
states.Rejected = 0
local function reload()
    local before = writes
    states.Unreadable = nil
    am.eventFrame:OnEvent("PLAYER_LOGOUT")
    assert(writes == before, "Logout must never change native switches")
    assert(saved.Unreadable and saved.Absent and saved.Restricted and saved.Rejected == false and saved.Mixed)
    assert(not saved.Plain_Data and not saved.Guarded)
    states.Unreadable = 2
    am = boot()
    assert(writes == before, "No startup writes for native disables")
    assert(states.Mixed == 1 and states.Restricted == 0)
end
local modes = am.db.addonModes
assert(not am.IsItemEnabled(am.Cache.addons.Mixed) and saved.Mixed == false,
    "A native OFF for this character is remembered even when the account aggregate is Some")
assert(modes.mythic.Mixed and modes.raid.Mixed and modes.pvp.Mixed,
    "The remembered native OFF also marks all three global modes")
mixedPlayer = 2
am.RefreshAddOnStates("Mixed")
assert(am.IsItemEnabled(am.Cache.addons.Mixed))
-- The native list commits after logout, so the first boot still sees saved ON.
am.eventFrame:OnEvent("PLAYER_LOGOUT")
assert(saved.Mixed == true and not modes.mythic.Mixed and not modes.raid.Mixed and not modes.pvp.Mixed,
    "A native ON for this character is remembered from a mixed account and clears the global marks")
states.Plain = 0
local before = writes
am = boot()
assert(writes == before and not am.IsItemEnabled(am.Cache.addons.Plain) and saved.Plain == false)
reload()
reload()
assert(saved.Plain == false and states.Plain == 0)
assert(modes.mythic.Plain and modes.raid.Plain and modes.pvp.Plain)
states.Plain = 2
reload()
assert(saved.Plain and states.Plain == 2)
assert(not modes.mythic.Plain and not modes.raid.Plain and not modes.pvp.Plain)
class = "WARRIOR"
am = boot()
assert(saved.Restricted and states.Restricted == 2, "Class suppression must remain reversible")
for _, mode in ipairs({"mythic","raid","pvp"}) do
    assert(am.ApplyAddonMode(mode) and states.Plain == 2)
    am.eventFrame:OnEvent("PLAYER_LOGOUT")
    states.Plain = 0
    local before = writes
    am = boot()
    assert(writes == before and states.Plain == 0 and saved.Plain and not modes[mode].Plain)
    assert(am.ApplyAddonMode(mode) and states.Plain == 2)
end
print("PASS: native list, repeated reload, global and temporary switches, class, protected, mixed and failed reads/writes")
