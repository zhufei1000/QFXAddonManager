-- Two-character native addon-list model. Account aggregate is None(0)/Some(1)/All(2);
-- reads with a character resolve that character, and writes with a character only
-- change that character. Omitting the character is the account-wide native write.
local LUA_ROOT = "QFXAddonManager/Core/"
local CHARS = { "Alice", "Bob" }
local GUID = { Alice = "Player-1-0000000000000A", Bob = "Player-2-0000000000000B" }

local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

local function newEnv(options)
    options = options or {}
    local names = options.names or { "QFXAddonManager", "X" }
    local states = {}
    for _, name in ipairs(names) do states[name] = { Alice = true, Bob = true } end
    for name, values in pairs(options.initial or {}) do
        states[name] = states[name] or {}
        for _, character in ipairs(CHARS) do
            if values[character] ~= nil then states[name][character] = values[character] == true end
        end
    end
    local dependencies = options.dependencies or {}
    local optionalDependencies = options.optional or {}
    local guarded = options.guarded or {}
    local reject = options.reject or {}
    local unreadable = options.unreadable or {}
    local writes = {}
    local counts = { saves = 0, playerID = 0 }
    local currentCharacter = options.currentCharacter or "Alice"
    local useGUID = options.useGUID ~= false

    local reverseGUID = {}
    for character, guid in pairs(GUID) do reverseGUID[guid] = character end
    local function addonName(value)
        if type(value) == "number" then return names[value] end
        return value
    end
    local function targetCharacter(character)
        if character == nil or character == "0" then return nil end
        return reverseGUID[character] or character
    end
    local function accountState(name)
        local entry = states[name]
        if not entry then return nil end
        local enabled = 0
        for _, character in ipairs(CHARS) do if entry[character] then enabled = enabled + 1 end end
        if enabled == 0 then return 0 end
        if enabled == #CHARS then return 2 end
        return 1
    end
    local function currentState(name)
        local entry = states[name]
        if not entry then return nil end
        return entry[currentCharacter] and 2 or 0
    end

    local C = {}
    function C.GetNumAddOns() return #names end
    function C.GetAddOnInfo(value)
        local name = addonName(value)
        if not states[name] then return nil end
        local enabled = states[name][currentCharacter]
        return name, name, "", enabled, enabled and nil or "DISABLED", 0, nil
    end
    function C.GetAddOnMetadata(name, key)
        if key == "GuardedAddOn" and guarded[name] then return "1" end
        return nil
    end
    function C.GetAddOnEnableState(value, character)
        local name = addonName(value)
        if unreadable[name] then return nil end
        if character == nil or character == "0" then return accountState(name) end
        local target = targetCharacter(character)
        if not target or not states[name] then return nil end
        return states[name][target] and 2 or 0
    end
    local function write(value, character, enabled)
        local name = addonName(value)
        writes[#writes + 1] = { name = name, character = character, enabled = enabled }
        if reject[name] then return end
        local entry = states[name]
        if not entry then return end
        local target = targetCharacter(character)
        if target == nil then
            for _, player in ipairs(CHARS) do entry[player] = enabled end
        elseif entry[target] ~= nil then
            entry[target] = enabled
        end
    end
    function C.EnableAddOn(value, character) write(value, character, true) end
    function C.DisableAddOn(value, character) write(value, character, false) end
    function C.SaveAddOns() counts.saves = counts.saves + 1 end
    function C.IsAddOnLoaded() return false end
    function C.IsAddOnLoadOnDemand() return false end
    function C.GetAddOnDependencies(value, ...)
        local list = dependencies[addonName(value)]
        if list then return table.unpack(list, 1, #list) end
    end
    function C.GetAddOnOptionalDependencies(value)
        local list = optionalDependencies[addonName(value)]
        if list then return table.unpack(list, 1, #list) end
    end

    _G.C_AddOns = C
    _G.UnitGUID = function(unit)
        assert(unit == "player")
        if useGUID then return GUID[currentCharacter] end
        return nil
    end
    _G.UnitName = function(unit)
        assert(unit == "player")
        return currentCharacter
    end
    _G.UnitClass = function(unit)
        assert(unit == "player")
        return "Player", options.class or "MAGE", 1
    end
    _G.InCombatLockdown = function() return options.combat == true end
    _G.CreateFrame = function()
        local frame = {}
        function frame:RegisterEvent(event) self[event] = true end
        function frame:SetScript(key, fn) self[key] = fn end
        return frame
    end

    local db
    if options.fresh then
        db = nil
    else
        db = copy(options.db or { addonDefaultsInitialized = true, addonEnablement = copy(options.saved or {}) })
    end
    _G.QFXAddonManagerDB = db
    _G.QFXAddonManagerCharacterDB = copy(options.profile)

    local AM = { name = "QFXAddonManager", L = {
        MODE_APPLY_FAILED = "Failed to apply %s", CLASS_BLOCKED = "Class blocked",
        COMBAT_LOCKED_TIP = "Combat", LEGACY_TOOLBOX_REMOVAL = "Legacy toolbox",
        PROTECTED_SELF = "Protected self",
    } }
    for _, file in ipairs({ "API", "DB", "Registry", "Groups", "Modules", "Scanner",
        "AddonModes", "AddonClasses", "Loader", "Init" }) do
        assert(loadfile(LUA_ROOT .. file .. ".lua"))(AM.name, AM)
    end
    AM.Print = function(message) counts.lastPrint = tostring(message) end
    if options.autoInit ~= false then AM.InitDB() end

    local env = {
        AM = AM, states = states, writes = writes, counts = counts, reject = reject,
        guid = GUID,
    }
    function env.setCurrent(character) currentCharacter = character end
    function env.current() return currentCharacter end
    function env.aggregate(name) return accountState(name) end
    function env.resetWrites() for i = #writes, 1, -1 do writes[i] = nil end end
    function env.fire(event, addonName) AM.eventFrame:OnEvent(event, addonName) end
    return env
end

-- 1. API helpers: variable-length dependency lists and character identity.
do
    local ten = {}
    for i = 1, 10 do ten[i] = "Required" .. i end
    local nine = {}
    for i = 1, 9 do nine[i] = "Optional" .. i end
    local env = newEnv({ names = { "QFXAddonManager" }, dependencies = { Long = ten }, optional = { Long = nine } })
    local API = env.AM.API
    assert(API.GetPlayerCharacterID() == GUID.Alice, "UnitGUID is the preferred character parameter")
    local deps = API.GetAddOnDependencies("Long")
    assert(#deps == 10 and deps[8] == "Required8" and deps[10] == "Required10", "all required dependencies survive")
    local optional = API.GetAddOnOptionalDependencies("Long")
    assert(#optional == 9 and optional[9] == "Optional9", "all optional dependencies survive")

    local oldDependencies = _G.GetAddOnDependencies
    local legacy = {}
    for i = 1, 11 do legacy[i] = "Legacy" .. i end
    _G.GetAddOnDependencies = function(name)
        if name == "Legacy" then return table.unpack(legacy, 1, #legacy) end
    end
    _G.C_AddOns.GetAddOnDependencies = nil
    local fallback = API.GetAddOnDependencies("Legacy")
    assert(#fallback == 11 and fallback[11] == "Legacy11", "legacy dependency fallback keeps every return")
    _G.GetAddOnDependencies = oldDependencies

    local originalC = _G.C_AddOns
    _G.C_AddOns = nil
    _G.GetAddOnEnableState = function(character, name)
        assert(character == "Alice" and name == "QFXAddonManager",
            "legacy ReadAddOnEnableState keeps (character, name)")
        return 2
    end
    assert(API.ReadAddOnEnableState("QFXAddonManager", "Alice") == 2)
    _G.C_AddOns = originalC

    local byName = newEnv({ names = { "QFXAddonManager", "X" }, useGUID = false,
        initial = { X = { Alice = false, Bob = true } } })
    assert(byName.AM.API.GetPlayerCharacterID() == "Alice", "fixtures without GUID fall back to UnitName")
    assert(byName.AM.ApplyAddonMode("raid"))
    assert(byName.states.X.Alice and byName.writes[1].character == "Alice",
        "name fallback is used for character-scoped writes")
    print("PASS: API full dependency lists, legacy fallback and GUID/name identity")
end

-- 2. Current-character mode application, partial-account Some, rollback and manual writes.
do
    local env = newEnv({ names = { "QFXAddonManager", "X" },
        initial = { X = { Alice = false, Bob = true } } })
    local AM = env.AM
    assert(env.aggregate("X") == 1)
    assert(AM.ApplyAddonMode("raid"))
    assert(env.states.X.Alice and env.states.X.Bob, "target ON enables the currently disabled character")
    assert(#env.writes == 1 and env.writes[1].name == "X" and env.writes[1].enabled
        and env.writes[1].character == GUID.Alice, "mode writes use this player's GUID")
    assert(AM.db.addonModes.active == "raid" and AM.db.addonModes.enablement.X == true)
    env.resetWrites()

    assert(AM.SetModeItemExcluded({ type = "addon", name = "X" }, "raid", true))
    assert(AM.ApplyAddonMode("raid"))
    assert(not env.states.X.Alice and env.states.X.Bob and env.aggregate("X") == 1,
        "mode disable changes only the current character instead of rewriting the alt")
    assert(#env.writes == 1 and not env.writes[1].enabled and env.writes[1].character == GUID.Alice)
    env.resetWrites()

    -- Current player is enabled while the other player is disabled: account aggregate is Some.
    local mixed = newEnv({ names = { "QFXAddonManager", "X" },
        initial = { X = { Alice = true, Bob = false } } })
    assert(mixed.aggregate("X") == 1)
    assert(mixed.AM.SetModeItemExcluded({ type = "addon", name = "X" }, "raid", true))
    assert(mixed.AM.ApplyAddonMode("raid"))
    assert(not mixed.states.X.Alice and not mixed.states.X.Bob)
    assert(#mixed.writes == 1 and not mixed.writes[1].enabled and mixed.writes[1].character == GUID.Alice)
    -- Disabling one participant from All leaves Some, and that still verifies this player's OFF.
    mixed.states.X.Bob = true
    mixed.states.X.Alice = true
    mixed.AM.db.addonModes.active = "global"
    mixed.AM.db.addonModes.enablement = nil
    mixed.resetWrites()
    assert(mixed.AM.ApplyAddonMode("raid"))
    assert(not mixed.states.X.Alice and mixed.states.X.Bob and mixed.aggregate("X") == 1,
        "a Some account after a character OFF is success, not a rollback")
    assert(#mixed.writes == 1 and not mixed.writes[1].enabled and mixed.writes[1].character == GUID.Alice)

    local failure = newEnv({ names = { "QFXAddonManager", "X", "Z" },
        initial = { X = { Alice = false, Bob = true }, Z = { Alice = true, Bob = true } }, reject = { Z = true } })
    assert(failure.AM.SetModeItemExcluded({ type = "addon", name = "Z" }, "raid", true))
    failure.AM.db.addonEnablement.X, failure.AM.db.addonEnablement.Z = false, true
    assert(not failure.AM.ApplyAddonMode("raid"))
    assert(not failure.states.X.Alice and failure.states.X.Bob, "previous character state was rolled back")
    assert(failure.states.Z.Alice and failure.states.Z.Bob, "rejected native write leaves Z unchanged")
    assert(failure.AM.GetAddonMode() == "global" and failure.AM.db.addonModes.enablement == nil,
        "failed apply leaves the active mode snapshot untouched")

    local ordinary = newEnv({ names = { "QFXAddonManager", "X" }, saved = { X = false },
        initial = { X = { Alice = false, Bob = true } },
        db = { addonDefaultsInitialized = true, addonEnablement = { X = false },
            addonModes = { active = "global", mythic = { X = true }, raid = { X = true }, pvp = { X = true } } } })
    assert(ordinary.AM.SetAddonEnabled("X", true) ~= false)
    assert(ordinary.states.X.Alice and ordinary.states.X.Bob)
    assert(ordinary.AM.db.addonEnablement.X == true)
    assert(not ordinary.AM.db.addonModes.mythic.X and not ordinary.AM.db.addonModes.raid.X
        and not ordinary.AM.db.addonModes.pvp.X, "ordinary manual enable clears all three mode marks")
    assert(#ordinary.writes == 1 and ordinary.writes[1].character == GUID.Alice)
    ordinary.resetWrites()
    assert(ordinary.AM.SetAddonEnabled("X", false) ~= false)
    assert(not ordinary.states.X.Alice and ordinary.states.X.Bob)
    assert(ordinary.AM.db.addonModes.mythic.X and ordinary.AM.db.addonModes.raid.X and ordinary.AM.db.addonModes.pvp.X)
    assert(#ordinary.writes == 1 and ordinary.writes[1].character == GUID.Alice)
    print("PASS: mode current-character Some semantics, per-character rollback and single power")
end

do
    local e = newEnv({ names = { "QFXAddonManager", "Parent", "Parent_Child", "Other" },
        dependencies = { Parent_Child = { "Parent" } } })
    local am = e.AM
    am.Cache.singleAddons = { { name = "Parent" }, { name = "Other" }, { name = "Parent_Child" } }
    am.SetSingleAddonsEnabled(false)
    assert(#e.writes == 2 and not e.states.Parent.Alice and not e.states.Other.Alice)
    assert(e.states.Parent.Bob and e.states.Other.Bob and e.states.Parent_Child.Alice)
    assert(am.SetChildAddonEnabled("Parent", "Parent_Child", false))
    assert(not e.states.Parent_Child.Alice and e.states.Parent_Child.Bob)
    assert(am.db.addonEnablement.Parent_Child == nil and not am.db.addonModes.raid.Parent_Child)
    for _, write in ipairs(e.writes) do assert(write.character == GUID.Alice) end
    print("PASS: character-only bulk and child switches with independent child state")
end

-- 3. Class allow/block and rollback on a two-character account.
do
    local env = newEnv({ names = { "QFXAddonManager", "X" }, class = "MAGE",
        initial = { X = { Alice = true, Bob = true } }, saved = { X = true } })
    env.AM.db.addonClassRules = { X = { PRIEST = true } }
    assert(env.aggregate("X") == 2)
    assert(env.AM.ApplyClassRules())
    assert(not env.states.X.Alice and env.states.X.Bob and env.aggregate("X") == 1,
        "blocked class disables only the current character and accepts resulting Some aggregate")
    assert(#env.writes == 1 and not env.writes[1].enabled and env.writes[1].character == GUID.Alice)
    assert(env.AM.db.addonEnablement.X == true and env.AM.db.addonClassState.X == true)

    local allowed = newEnv({ names = { "QFXAddonManager", "X" }, class = "MAGE",
        initial = { X = { Alice = false, Bob = true } }, saved = { X = true } })
    allowed.AM.db.addonClassRules = { X = { MAGE = true } }
    assert(allowed.aggregate("X") == 1)
    assert(allowed.AM.ApplyClassRules())
    assert(allowed.states.X.Alice and allowed.states.X.Bob, "allowed class enables this closed character")
    assert(#allowed.writes == 1 and allowed.writes[1].enabled and allowed.writes[1].character == GUID.Alice)
    assert(allowed.AM.db.addonEnablement.X == true and not allowed.AM.db.addonClassState.X)

    local failure = newEnv({ names = { "QFXAddonManager", "X", "Z" }, class = "MAGE",
        initial = { X = { Alice = false, Bob = true }, Z = { Alice = true, Bob = true } }, reject = { Z = true } })
    failure.AM.db.addonEnablement.X, failure.AM.db.addonEnablement.Z = true, true
    failure.AM.db.addonClassRules = { X = { MAGE = true }, Z = { PRIEST = true } }
    assert(not failure.AM.ApplyClassRules())
    assert(not failure.states.X.Alice and failure.states.X.Bob, "class rule rollback restores only this character")
    assert(failure.states.Z.Alice and failure.states.Z.Bob, "rejected class write stays unreported as a success")
    assert(not failure.AM.db.addonClassState, "failed class pass does not commit the receipt")
    print("PASS: class allow/block current-character semantics and atomic rollback")
end

-- 4. Class icon arrays are stable read-only values and invalidate on rule identity.
do
    local originalFreeze = table.freeze
    local freezeCalls = 0
    table.freeze = function(value) freezeCalls = freezeCalls + 1; return value end
    local ok, err = pcall(function()
        local env = newEnv({ names = { "QFXAddonManager", "X" }, saved = { X = true } })
        local AM = env.AM
        local item = { type = "addon", name = "X" }
        local emptyA = AM.GetItemClassIcons(item)
        local emptyB = AM.GetItemClassIcons(item)
        assert(emptyA == emptyB and #emptyA == 0, "empty icon result is one stable array")
        local ruleA = { MAGE = true, PRIEST = true }
        AM.db.addonClassRules.X = ruleA
        local iconsA = AM.GetItemClassIcons(item)
        local again = AM.GetItemClassIcons(item)
        assert(iconsA == again and #iconsA == 2, "same rule table is cached")
        assert(iconsA[1].atlas == "classicon-priest" and iconsA[2].atlas == "classicon-mage")
        assert(iconsA[1] == AM.GetItemClassIcons({ type = "addon", name = "X" })[1],
            "fresh lookup returns the same entry objects")
        local other = { WARLOCK = true }
        AM.db.addonClassRules.Y = other
        local otherItem = { type = "addon", name = "Y" }
        local iconsOther = AM.GetItemClassIcons(otherItem)
        assert(iconsOther[1].atlas == "classicon-warlock")
        assert(AM.GetItemClassIcons(item) == iconsA and AM.GetItemClassIcons(otherItem) == iconsOther,
            "alternating different rule tables reuses each stable array instead of thrashing one slot")
        local replacement = { WARRIOR = true }
        AM.db.addonClassRules.X = replacement
        local iconsB = AM.GetItemClassIcons(item)
        assert(iconsB ~= iconsA and #iconsB == 1 and iconsB[1].atlas == "classicon-warrior",
            "replacing the rule table invalidates the identity cache")
        assert(#iconsA == 2 and iconsA[2].atlas == "classicon-mage", "old returned array stays intact")
        assert(freezeCalls >= 3, "table.freeze is used for cached arrays/entries on modern clients")
    end)
    table.freeze = originalFreeze
    if not ok then error(err, 0) end
    print("PASS: class icon cache identity, stable arrays and read-only freeze path")
end

-- 5. Scanner resolves one character identifier per pass and uses it for Some addons.
do
    local env = newEnv({ names = { "QFXAddonManager", "X" },
        initial = { X = { Alice = true, Bob = false } } })
    local AM = env.AM
    local getID = AM.API.GetPlayerCharacterID
    local calls = 0
    AM.API.GetPlayerCharacterID = function() calls = calls + 1; return getID() end
    AM.ScanAddOns()
    assert(calls == 1, "one character identifier lookup per scan")
    assert(AM.Cache.addons.X.state == 1 and AM.Cache.addons.X.enabled == true)
    local bundle = assert(AM.Cache.singleBundles and AM.Cache.singleBundles[1],
        "the unadapted card model is available for state-only updates")
    env.setCurrent("Bob")
    AM.RefreshAddOnStates("X")
    assert(calls == 2, "one character identifier lookup per targeted refresh")
    assert(AM.Cache.addons.X.state == 1 and AM.Cache.addons.X.enabled == false,
        "Some addon follows the active character's effective state")
    assert(AM.Cache.singleBundles[1] == bundle and bundle.enabled == false,
        "card identity is retained while only its live state fields are refreshed")
    print("PASS: scanner shared identity and targeted Some-state refresh")
end

-- 6. Login/native tracking and current-character restoration.
do
    local env = newEnv({ names = { "QFXAddonManager", "X" }, autoInit = false,
        initial = { X = { Alice = false, Bob = true } }, saved = { X = true } })
    env.fire("ADDON_LOADED", env.AM.name)
    assert(env.AM.db.addonEnablement.X == false, "startup native OFF for this character is remembered")
    assert(env.AM.db.addonModes.mythic.X and env.AM.db.addonModes.raid.X and env.AM.db.addonModes.pvp.X)
    assert(#env.writes == 0 and env.AM.addonDefaultsApplied == true)
    env.states.X.Alice = true
    env.fire("PLAYER_LOGOUT")
    assert(env.AM.db.addonEnablement.X == true, "logout native ON for this character is remembered")
    assert(not env.AM.db.addonModes.mythic.X and not env.AM.db.addonModes.raid.X and not env.AM.db.addonModes.pvp.X)
    env.states.X.Alice = false
    env.fire("PLAYER_LOGOUT")
    assert(env.AM.db.addonEnablement.X == false and env.AM.db.addonModes.raid.X)
    assert(#env.writes == 0, "native tracking never writes the game switch")

    local temporary = newEnv({ names = { "QFXAddonManager", "X" }, autoInit = false,
        initial = { X = { Alice = false, Bob = true } },
        db = { addonDefaultsInitialized = true, addonEnablement = { X = true },
            addonModes = { active = "raid", enablement = { X = true }, suppressed = {} } } })
    temporary.fire("ADDON_LOADED", temporary.AM.name)
    assert(temporary.AM.db.addonEnablement.X == true and temporary.AM.db.addonModes.enablement.X == false,
        "native changes in a dungeon mode update only the mode snapshot, not the global manual choice")
    temporary.states.X.Alice = true
    temporary.fire("PLAYER_LOGOUT")
    assert(temporary.AM.db.addonEnablement.X == true and temporary.AM.db.addonModes.enablement.X == true
        and #temporary.writes == 0, "native changes update this character's temporary snapshot")

    local restore = newEnv({ names = { "QFXAddonManager", "X" }, autoInit = false, class = "MAGE",
        initial = { X = { Alice = true, Bob = true } },
        db = { addonDefaultsInitialized = true, addonEnablement = { X = true },
            addonClassRules = { X = { PRIEST = true } }, addonClassState = { X = true } } })
    restore.fire("ADDON_LOADED", restore.AM.name)
    assert(not restore.states.X.Alice and restore.states.X.Bob,
        "login class restoration disables only this character")
    assert(restore.AM.db.addonEnablement.X == true and restore.AM.db.addonClassState.X == true)
    assert(#restore.writes == 1 and not restore.writes[1].enabled and restore.writes[1].character == GUID.Alice)
    assert(restore.AM.reloadRequired == true and restore.counts.saves >= 1)

    local restoreOff = newEnv({ names = { "QFXAddonManager", "X" }, autoInit = false,
        initial = { X = { Alice = true, Bob = false } }, saved = { X = false } })
    restoreOff.fire("ADDON_LOADED", restoreOff.AM.name)
    assert(not restoreOff.states.X.Alice and not restoreOff.states.X.Bob)
    assert(restoreOff.AM.db.addonEnablement.X == false)
    assert(#restoreOff.writes == 1 and not restoreOff.writes[1].enabled and restoreOff.writes[1].character == GUID.Alice)

    local rejected = newEnv({ names = { "QFXAddonManager", "X" }, autoInit = false,
        initial = { X = { Alice = true, Bob = false } }, saved = { X = false }, reject = { X = true } })
    rejected.fire("ADDON_LOADED", rejected.AM.name)
    assert(rejected.states.X.Alice and not rejected.states.X.Bob, "rejected restore leaves the native state")
    assert(rejected.AM.db.addonEnablement.X == false and rejected.AM.reloadRequired == nil
        and rejected.counts.saves == 0)
    local firstWrites = #rejected.writes
    rejected.AM.ApplyAddonDefaults()
    assert(#rejected.writes == firstWrites, "a rejected restore is not retried in a loop")

    local guarded = newEnv({ names = { "QFXAddonManager", "X" }, autoInit = false,
        initial = { X = { Alice = true, Bob = true } }, saved = { X = false }, guarded = { X = true } })
    guarded.fire("ADDON_LOADED", guarded.AM.name)
    assert(guarded.states.X.Alice and guarded.states.X.Bob and #guarded.writes == 0,
        "GuardedAddOn is not written by login restoration")
    assert(guarded.AM.db.addonEnablement.X == false)
    print("PASS: login restoration, native per-character tracking, reject retry bound and Guarded isolation")
end

-- Simulate WoW saving the account file and independently selecting a character
-- file on each login. Do not reuse the previous session's runtime view.
do
    local toc = assert(io.open("QFXAddonManager/QFXAddonManager.toc"))
    assert(toc:read("*a"):find("## SavedVariablesPerCharacter: QFXAddonManagerCharacterDB", 1, true))
    toc:close()
    local account = { addonDefaultsInitialized = true, addonEnablement = { X = true },
        addonModes = { active = "global", raid = {}, maps = { raid = { enabled = true } } } }
    local profiles, native, tool = {}, nil, true
    local function login(who)
        local e = newEnv({ db = account, profile = profiles[who], initial = native,
            currentCharacter = who, autoInit = false })
        e.fire("ADDON_LOADED", e.AM.name)
        e.AM.Toolbox = {
            GetModeKeys = function() return { "chat_bar" } end,
            IsEnabled = function() return tool end,
            StoreModeEnablement = function(values) tool = values.chat_bar end,
        }
        e.AM.RestoreToolboxMode()
        account, profiles[who], native = QFXAddonManagerDB, QFXAddonManagerCharacterDB, e.states
        return e
    end
    local a = login("Alice")
    local am = a.AM
    am.db.ui.scale = 1.2
    am.db.addonModes.maps.raid.enabled = false
    am.db.addonModes.raid["toolbox:chat_bar"] = true
    assert(am.SetModeItemExcluded({ name = "X" }, "raid", true))
    assert(am.ApplyAddonMode("raid") and not tool)
    a.fire("PLAYER_LOGOUT")
    local b = login("Bob")
    assert(b.AM.db.ui.scale == 1.2 and b.AM.db.addonModes.maps.raid.enabled)
    assert(tool and b.AM.GetAddonMode() == "global" and not b.AM.db.addonModes.raid.X)
    assert(b.AM.ApplyAddonMode("global"))
    b.fire("PLAYER_LOGOUT")
    a = login("Alice")
    assert(a.AM.GetAddonMode() == "raid" and not tool and not native.X.Alice and native.X.Bob)
    assert(a.AM.db.addonEnablement.X and not a.AM.db.addonModes.mythic.X and not a.AM.db.addonModes.pvp.X)
    assert(a.AM.ApplyAddonMode("global") and native.X.Alice and tool)
    a.AM.SetAddonEnabled("X", false)
    a.fire("PLAYER_LOGOUT")
    b = login("Bob")
    assert(native.X.Bob and not native.X.Alice and b.AM.db.addonEnablement.X)
    assert(account.addonEnablement.X and not account.addonModes.raid.X and account.addonModes.maps.raid.enabled)
    assert(not login("Alice").AM.db.addonEnablement.X)
    print("PASS: alternating character files, legacy seed, tool switches and independent snapshots")
end

do
    local e = newEnv({ saved = { X = false }, autoInit = false })
    local guid, name = UnitGUID, UnitName
    UnitGUID, UnitName = nil, nil
    e.fire("ADDON_LOADED", e.AM.name)
    assert(not e.AM.ApplyAddonMode("raid") and e.AM.SetAddonEnabled("X", false) == false)
    assert(#e.writes == 0 and e.states.X.Alice and e.states.X.Bob)
    UnitGUID, UnitName = guid, name
    e.AM.ApplyAddonDefaults()
    assert(not e.states.X.Alice and e.states.X.Bob)
    local legacyCalls = 0
    C_AddOns.EnableAddOn = function() error("native failure") end
    _G.EnableAddOn = function() legacyCalls = legacyCalls + 1 end
    assert(e.AM.SetAddonEnabled("X", true) == false and legacyCalls == 0)
    _G.EnableAddOn = nil
    local unreadable = { Y = true }
    local f = newEnv({ names = { "QFXAddonManager", "X", "Y" }, autoInit = false,
        saved = { X = true, Y = false }, unreadable = unreadable })
    f.fire("ADDON_LOADED", f.AM.name)
    f.states.X.Alice = false
    f.AM.ApplyAddonDefaults()
    f.fire("PLAYER_LOGOUT")
    assert(not f.AM.db.addonEnablement.X and f.AM.db.addonModes.mythic.X)
    assert(f.AM.db.addonEnablement.Y == false and #f.writes == 0)
    unreadable.Y = nil
    f.AM.ApplyAddonDefaults()
    assert(#f.writes == 1 and f.writes[1].name == "Y" and f.AM.addonDefaultsApplied)
    print("PASS: unavailable identity, rejected native API and isolated unreadable state")
end

print("PASS: two-character effective enablement, mode/class writes, rollback, caches and native tracking")
