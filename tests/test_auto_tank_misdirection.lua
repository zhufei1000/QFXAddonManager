-- Exercise the real AutoTools loader and button attributes without casting spells.
local source = "QFXAddonManager_Toolbox_Daily/AutoTools/AutoTankMisdirection.lua"
local locked, class, spellName, tank, inRaid, focus, pet, restricted
local secret = {}
local writes, made, unitReads = 0, 0, 0
UIParent = {}
function InCombatLockdown() return locked end
function issecretvalue(value) return value == secret end
function UnitClass() return class, class end
function IsInRaid() return inRaid end
function UnitExists(unit)
    unitReads = unitReads + 1
    return unit == "player" or unit == "party1" or unit == tank
        or unit == "pet" and pet or unit == "focus" and focus or false
end
function UnitGroupRolesAssigned(unit)
    if restricted and unit == "party1" then return secret end
    if unit == tank or unit == "focus" then return class == "DRUID" and "HEALER" or "TANK" end
    return "DAMAGER"
end
function UnitIsFriend(_, unit) return UnitExists(unit) end
function UnitIsDeadOrGhost() return false end
function UnitInParty(unit) return unit == "party1" or unit == "focus" and focus end
function UnitInRaid() return nil end
function UnitIsUnit(a, b) return a == b end
function CreateFrame(kind, name, parent, template)
    if kind == "Frame" then return {RegisterEvent = function() end, SetScript = function() end} end
    assert(not locked and kind == "Button" and template == "SecureActionButtonTemplate")
    assert(parent == UIParent and name == (class == "DRUID" and "QFXInnervateBtn" or "QFXTankBtn"))
    made = made + 1
    local b = { attr = {} }
    function b:Hide() assert(not locked) end
    function b:SetAttribute(key, value)
        assert(not locked)
        writes = writes + 1
        self.attr[key] = value
    end
    function b:RegisterForClicks(...) self.clicks = {...} end
    _G[name] = b
    return b
end

local function Load(token, id, name)
    class, spellName = token, name
    locked, tank, inRaid, focus, pet, restricted = false, "party1", false, false, true, false
    QFXTankBtn, QFXInnervateBtn = nil, nil
    C_Spell = { GetSpellName = function(spell) assert(spell == id); return spellName end }
    local am, db, events, mod = {}, { enabled = true }, {}
    assert(loadfile("QFXAddonManager/Toolbox/Bootstrap.lua"))("QFXAddonManager", am)
    assert(loadfile("QFXAddonManager/Toolbox/Core/Compat.lua"))("QFXAddonManager", am)
    local runtime = am.ToolboxRuntime
    assert(runtime:Load("Core"))
    local ns = runtime.ns
    function ns.GetModuleDB() return db end
    function ns.GetModuleDefaults() return {} end
    function ns.RegisterModule(_, info) mod = info end
    function ns.RegisterModuleEvents(_, keys, fn) for _, k in ipairs(keys) do events[k] = fn end end
    function ns.UnregisterModuleEvents(_, keys) for _, k in ipairs(keys) do events[k] = nil end end
    assert(loadfile(source))("QFXAddonManager_Toolbox_Daily", am)
    assert(runtime:Load("AutoTools"))
    return mod, db, function(key) assert(events[key], key)(key) end
end

local function CheckClick(b)
    assert(#b.clicks == 1 and b.clicks[1] == "LeftButtonUp")
    assert(b.attr.useOnKeyDown == false and not b.attr.pressAndHoldAction and not b.attr.typerelease)
    assert(b.attr.checkselfcast == false and b.attr.checkfocuscast == false)
end

for _, spec in ipairs({ {"HUNTER", 34477, "误导"}, {"ROGUE", 57934, "Tricks of the Trade"},
    {"EVOKER", 360827, "Blistering Scales"} }) do
    local mod, db, fire = Load(table.unpack(spec))
    locked = true
    mod:OnInitialize(db)
    mod:OnEnable(db)
    assert(not QFXTankBtn)
    locked = false
    fire("PLAYER_REGEN_ENABLED")
    CheckClick(QFXTankBtn)
    local a = QFXTankBtn.attr
    assert(a.type == "spell" and a.unit == "party1" and a.spell == spec[3] and not a.macrotext)
    local n = writes
    fire("GROUP_ROSTER_UPDATE")
    assert(writes == n)
    db.preferFocus, focus, locked = true, true, true
    fire("PLAYER_FOCUS_CHANGED")
    assert(writes == n and a.unit == "party1")
    locked = false
    fire("PLAYER_REGEN_ENABLED")
    assert(a.unit == "focus")
    focus, restricted = false, true
    fire("PLAYER_FOCUS_CHANGED")
    assert(not a.unit and not a.spell and not a.type)
    restricted, tank = false, nil
    fire("GROUP_ROSTER_UPDATE")
    if class == "HUNTER" then assert(a.unit == "pet") else assert(not a.type) end
    inRaid, tank = true, "raid40"
    fire("GROUP_ROSTER_UPDATE")
    assert(a.unit == "raid40")
    local reads, changes = unitReads, writes
    for _ = 1, 20 do fire("SPELLS_CHANGED") end
    assert(unitReads == reads and writes == changes, "Unchanged spell data must bypass the raid scan")
    for _, missing in ipairs({ "", tostring(spec[2]), secret, false }) do
        spellName = missing
        fire("SPELLS_CHANGED")
        assert(not a.unit and not a.spell and not a.type)
        spellName = spec[3]
        fire("SPELLS_CHANGED")
        assert(a.unit == "raid40" and a.spell == spec[3])
    end
    locked, db.enabled = true, false
    mod:OnDisable(db)
    assert(a.type == "spell")
    locked = false
    fire("PLAYER_REGEN_ENABLED")
    assert(not a.type and not a.spell and not a.unit)
end

local mod, db, fire = Load("DRUID", 29166, "激活")
mod:OnEnable(db)
CheckClick(QFXInnervateBtn)
local a = QFXInnervateBtn.attr
assert(a.type == "macro" and not a.spell and a.macrotext:find("[@mouseover,help,nodead] 激活", 1, true))
assert(a.macrotext:find("[@party1,help,nodead] 激活", 1, true))
db.preferFocus, focus = true, true
fire("PLAYER_FOCUS_CHANGED")
assert(a.macrotext:find("[@focus,help,nodead] 激活", 1, true))
-- Read the actual dynamic settings text for both unavailable target states.
local status
local function noop() end
local section = { CheckGrid = noop, MultilineBox = noop, ButtonRow = noop, Text = noop }
function section:DynamicText(getText) status = getText end
local page = { NewSection = function() return section end, AddSection = noop }
mod.tabs[1].build(page, db, mod, { L = function(s) return s end, Colors = {} })
db.preferFocus, focus, tank = false, false, nil
local function CheckStatus(expected)
    fire("GROUP_ROSTER_UPDATE")
    assert(status():find(expected, 1, true), status())
end
GetSpecialization = function() return nil end
CheckStatus("Mouseover only")
assert(a.macrotext:find("[@mouseover,help,nodead] 激活", 1, true) and not a.macrotext:find(";", 1, true))
GetSpecialization = function() return secret end
CheckStatus("Unit info restricted")
GetSpecialization = function() error("restricted specialization") end
CheckStatus("Unit info restricted")
GetSpecialization = function() return 1 end
GetSpecializationRole = function() return secret end
CheckStatus("Unit info restricted")
GetSpecializationRole = function() error("restricted role") end
CheckStatus("Unit info restricted")
GetSpecializationRole = function() return "DAMAGER" end
CheckStatus("Mouseover only")
GetSpecializationRole = function() return "HEALER" end
CheckStatus("Self")
mod:OnDisable(db)
assert(not a.type and not a.macrotext and made == 4)
print("PASS: secure click setup, party/raid/focus/pet, four classes, missing data and combat deferral")
