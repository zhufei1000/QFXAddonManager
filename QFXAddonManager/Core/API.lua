local _, QFXAM = ...
QFXAM.API = QFXAM.API or {}
local API = QFXAM.API

local function Safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g end
    return nil
end

-- Variable-length API results need every return value. Safe above intentionally
-- stays bounded for the fixed-arity metadata methods.
local function CollectValues(fn, ...)
    if type(fn) ~= "function" then return nil end
    local packed = { pcall(fn, ...) }
    if not packed[1] then return nil end
    local values = {}
    for index = 2, #packed do values[index - 1] = packed[index] end
    return values
end

-- Character-aware C_AddOns parameters accept the player's GUID; fixtures
-- without UnitGUID fall back to the player name.
function API.GetPlayerCharacterID()
    if type(UnitGUID) == "function" then
        local ok, guid = pcall(UnitGUID, "player")
        if ok and type(guid) == "string" and guid ~= "" then return guid end
    end
    if type(UnitName) == "function" then
        local ok, name = pcall(UnitName, "player")
        if ok and type(name) == "string" and name ~= "" then return name end
    end
    return nil
end

function API.GetNumAddOns()
    return Safe(C_AddOns and C_AddOns.GetNumAddOns) or Safe(_G.GetNumAddOns) or 0
end

function API.GetAddOnInfo(nameOrIndex)
    local name, title, notes, loadable, reason, security, updateAvailable = Safe(C_AddOns and C_AddOns.GetAddOnInfo, nameOrIndex)
    if name ~= nil then return name, title, notes, loadable, reason, security, updateAvailable end
    return Safe(_G.GetAddOnInfo, nameOrIndex)
end

function API.GetAddOnMetadata(nameOrIndex, key)
    return Safe(C_AddOns and C_AddOns.GetAddOnMetadata, nameOrIndex, key) or Safe(_G.GetAddOnMetadata, nameOrIndex, key)
end

function API.ReadAddOnEnableState(nameOrIndex, character)
    local state
    if character then
        state = Safe(C_AddOns and C_AddOns.GetAddOnEnableState, nameOrIndex, character)
    else
        state = Safe(C_AddOns and C_AddOns.GetAddOnEnableState, nameOrIndex)
    end
    if state ~= nil then return state end
    return Safe(_G.GetAddOnEnableState, character, nameOrIndex)
end

-- With no character this is the account aggregate (None/Some/All). Passing a
-- player GUID or name resolves that character's effective enabled state.
function API.GetAddOnEnableState(nameOrIndex, character)
    return API.ReadAddOnEnableState(nameOrIndex, character) or 0
end
API._DefaultGetAddOnEnableState = API.GetAddOnEnableState

-- Resolve a character's effective enabled state, not the account aggregate.
-- Test/consumer overrides of API.GetAddOnEnableState remain authoritative; the
-- bundled wrapper is identified so its nil-to-None normalization does not hide
-- unreadable native state in production.
function API.GetPlayerAddOnEnableState(nameOrIndex, character)
    character = character or API.GetPlayerCharacterID()
    if not character then return nil, nil end
    local getter = API.GetAddOnEnableState
    local state
    if type(getter) == "function" and getter ~= API._DefaultGetAddOnEnableState then
        state = getter(nameOrIndex, character)
    elseif API.ReadAddOnEnableState then
        state = API.ReadAddOnEnableState(nameOrIndex, character)
    elseif type(getter) == "function" then
        state = getter(nameOrIndex, character)
    end
    if state == 2 then return true, 2 end
    if state == 0 then return false, 0 end
    return nil, state
end

function API.SetAddOnEnabledForPlayer(nameOrIndex, enabled, character)
    character = character or API.GetPlayerCharacterID()
    if not character then return false end
    if enabled then return API.EnableAddOn(nameOrIndex, character) end
    return API.DisableAddOn(nameOrIndex, character)
end

function API.IsAddOnLoaded(nameOrIndex)
    local loaded, finished = Safe(C_AddOns and C_AddOns.IsAddOnLoaded, nameOrIndex)
    if loaded ~= nil then return loaded, finished end
    return Safe(_G.IsAddOnLoaded, nameOrIndex)
end

function API.IsAddOnLoadOnDemand(nameOrIndex)
    local lod = Safe(C_AddOns and C_AddOns.IsAddOnLoadOnDemand, nameOrIndex)
    if lod ~= nil then return lod end
    return Safe(_G.IsAddOnLoadOnDemand, nameOrIndex)
end

function API.EnableAddOn(nameOrIndex, character)
    local fn = C_AddOns and C_AddOns.EnableAddOn
    if type(fn) == "function" then
        local ok, result
        if character ~= nil then ok, result = pcall(fn, nameOrIndex, character) else ok, result = pcall(fn, nameOrIndex) end
        if ok then return result end
    end
    if character ~= nil then return false end
    return Safe(_G.EnableAddOn, nameOrIndex)
end

function API.DisableAddOn(nameOrIndex, character)
    local fn = C_AddOns and C_AddOns.DisableAddOn
    if type(fn) == "function" then
        local ok, result
        if character ~= nil then ok, result = pcall(fn, nameOrIndex, character) else ok, result = pcall(fn, nameOrIndex) end
        if ok then return result end
    end
    if character ~= nil then return false end
    return Safe(_G.DisableAddOn, nameOrIndex)
end

function API.LoadAddOn(nameOrIndex)
    local loaded, reason = Safe(C_AddOns and C_AddOns.LoadAddOn, nameOrIndex)
    if loaded ~= nil or reason ~= nil then return loaded, reason end
    return Safe(_G.LoadAddOn, nameOrIndex)
end

function API.SaveAddOns()
    return Safe(C_AddOns and C_AddOns.SaveAddOns) or Safe(_G.SaveAddOns)
end

local function ReadDependencyList(primary, legacy, nameOrIndex)
    local deps = CollectValues(primary, nameOrIndex)
    if deps and #deps > 0 then return deps end
    local fallback = CollectValues(legacy, nameOrIndex)
    if fallback and #fallback > 0 then return fallback end
    return deps or {}
end

function API.GetAddOnDependencies(nameOrIndex)
    return ReadDependencyList(C_AddOns and C_AddOns.GetAddOnDependencies,
        _G.GetAddOnDependencies, nameOrIndex)
end

function API.GetAddOnOptionalDependencies(nameOrIndex)
    return ReadDependencyList(C_AddOns and C_AddOns.GetAddOnOptionalDependencies,
        _G.GetAddOnOptionalDependencies, nameOrIndex)
end

function API.OpenReloadDialog()
    if ReloadUI then ReloadUI() end
end

-- Interface number is the only reliable way to tell the Forever (Camelot)
-- client from Retail: WOW_PROJECT_ID still reports MAINLINE there. Treat
-- 16000-19999 as the "Forever" family and keep 12.x checks working for it.
local function ReadInterfaceNumber()
    if type(_G.GetBuildInfo) ~= "function" then return nil end
    local ok, _, _, _, interfaceNumber = pcall(_G.GetBuildInfo)
    if ok then return tonumber(interfaceNumber) end
    return nil
end

function QFXAM.GetInterfaceNumber()
    return ReadInterfaceNumber()
end

function QFXAM.IsForever()
    local interfaceNumber = ReadInterfaceNumber()
    return interfaceNumber ~= nil and interfaceNumber >= 16000 and interfaceNumber < 20000
end

function QFXAM.IsRetail12x()
    local interfaceNumber = ReadInterfaceNumber()
    if interfaceNumber == nil then return false end
    return (interfaceNumber >= 120000 and interfaceNumber < 130000)
        or (interfaceNumber >= 16000 and interfaceNumber < 20000)
end
