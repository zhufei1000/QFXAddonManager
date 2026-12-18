local _, QFXAM = ...
local API = QFXAM.API
local L = QFXAM.L

local function PlayerCharacterID()
    if API.GetPlayerCharacterID then return API.GetPlayerCharacterID() end
    -- Test fixtures may replace API wholesale before Core/API.lua is used.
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

-- Resolve only the current character's effective state. The account aggregate
-- (None/Some/All) is deliberately not used here: during login, mode/class
-- application and native-change tracking must not turn another character's
-- selection into this character's state.
local function ReadPlayerEnabled(name, character)
    if API.GetPlayerAddOnEnableState then return API.GetPlayerAddOnEnableState(name, character) end
    local reader = API.ReadAddOnEnableState
    local state
    if reader then state = reader(name, character) else state = API.GetAddOnEnableState(name, character) end
    if state == 2 then return true, 2 end
    if state == 0 then return false, 0 end
    return nil, state
end

local function WritePlayerEnabled(name, enabled, character)
    if API.SetAddOnEnabledForPlayer then return API.SetAddOnEnabledForPlayer(name, enabled, character) end
    if enabled then return API.EnableAddOn(name, character) end
    return API.DisableAddOn(name, character)
end

local function IsChildAddon(name, children)
    children = children or (QFXAM.GetAddonPowerChildren and QFXAM.GetAddonPowerChildren()) or {}
    return children[name] == true
        or (name and name:lower() ~= "qfxtoolbox" and QFXAM.IsLegacyToolboxAddon and QFXAM.IsLegacyToolboxAddon(name))
end

local function SetAndRememberAddonEnabled(name, enabled, restoring, children)
    if not name or name == QFXAM.name then return false end
    if IsChildAddon(name, children) then return false end
    if enabled and QFXAM.IsLegacyToolboxAddon and QFXAM.IsLegacyToolboxAddon(name) then
        local runtime = QFXAM.ToolboxRuntime
        QFXAM.Print(runtime and not runtime.migrationPersisted and not runtime.legacyAbsent
            and L.TOOLBOX_MIGRATION_REQUIRED or L.LEGACY_TOOLBOX_REMOVAL)
        return false
    end
    enabled = enabled and true or false
    if enabled and QFXAM.IsAddonClassBlocked and QFXAM.IsAddonClassBlocked(name) then
        QFXAM.Print(L.CLASS_BLOCKED)
        return false
    end
    local character = PlayerCharacterID()
    if API.GetPlayerCharacterID and not character then return false end
    WritePlayerEnabled(name, enabled, character)
    -- Record only an accepted operation; a guarded addon may reject it.
    if ReadPlayerEnabled(name, character) ~= enabled then return false end
    -- Dungeon/raid power changes last until the next mode apply and do not
    -- replace the manual choices used by Global Mode.
    if not restoring and QFXAM.RememberModeAddonOverride
        and QFXAM.RememberModeAddonOverride(name, enabled) then return true end
    if QFXAM.db then
        QFXAM.db.addonEnablement = QFXAM.db.addonEnablement or {}
        QFXAM.db.addonEnablement[name] = enabled
    end
    if not restoring and QFXAM.SyncGlobalModeExclusions then
        QFXAM.SyncGlobalModeExclusions({ name = name }, enabled)
    end
    return true
end

local failedRestores = {}
local pendingRestores = {}

-- Logout can miss the last native checkbox change. Before startup restores,
-- accept a native OFF even if the previous session saved ON. An automatic
-- class disable must still be reversible when switching characters.
function QFXAM.RememberNativeAddonChanges(starting)
    local saved = QFXAM.db and QFXAM.db.addonEnablement
    if not saved or not next(saved) or not QFXAM.GetAddonPowerInventory then return end
    if starting then
        if QFXAM.addonDefaultsApplied then return end
    elseif (not QFXAM.addonDefaultsApplied and not next(pendingRestores)) or QFXAM.classRulesPending then return end
    local previous = starting and QFXAM.db.addonClassState
    local installed, _, protected, children = QFXAM.GetAddonPowerInventory()
    local character = PlayerCharacterID()
    if API.GetPlayerCharacterID and not character then return end
    local retry = starting and next(pendingRestores) ~= nil
    for name, manual in pairs(saved) do
        if type(manual) == "boolean" and installed[name] and not failedRestores[name]
            and (not retry or pendingRestores[name])
            and (starting or not pendingRestores[name])
            and not (type(previous) == "table" and previous[name])
            and not protected[name] and not children[name]
            and not (QFXAM.IsLegacyToolboxAddon and QFXAM.IsLegacyToolboxAddon(name))
            and not (QFXAM.IsAddonClassBlocked and QFXAM.IsAddonClassBlocked(name)) then
            -- Native checkbox changes are per character. Read the effective
            -- state for this character even when the account aggregate is Some.
            local enabled, state = ReadPlayerEnabled(name, character)
            if (state == 0 or (not starting and state == 2)) and enabled ~= QFXAM.GetAddonModeTarget(name, manual) then
                if not QFXAM.RememberModeAddonOverride(name, enabled) then
                    saved[name] = enabled
                    QFXAM.SyncGlobalModeExclusions({ name = name }, enabled)
                end
            end
        end
    end
end

function QFXAM.ApplyAddonDefaults()
    if not QFXAM.db or QFXAM.addonDefaultsApplied then return end
    if InCombatLockdown and InCombatLockdown() and type(QFXAM.db.addonClassRules) == "table"
        and next(QFXAM.db.addonClassRules) ~= nil then
        QFXAM.classRulesPending = true
        return
    end
    local saved = QFXAM.db.addonEnablement
    local defaults = not QFXAM.db.addonDefaultsInitialized and (QFXAM.DefaultAddonEnablement or {}) or {}
    if next(saved) == nil and next(defaults) == nil then
        QFXAM.addonDefaultsApplied = true
        QFXAM.db.addonDefaultsInitialized = true
        QFXAM.seedExistingAddonEnablement = false
        return
    end
    local changed = false
    local character = PlayerCharacterID()
    if API.GetPlayerCharacterID and not character then return end
    local retry = next(pendingRestores) and pendingRestores
    pendingRestores = {}
    -- Fresh-install preset changes feed the first-run popup; user-choice
    -- restores on later launches never do.
    local appliedDefaults = {}
    local installed = {}
    local children = QFXAM.GetAddonPowerChildren and QFXAM.GetAddonPowerChildren() or {}
    -- Only installed addons are touched. Missing addons retain their saved
    -- choice and receive it when they are installed on a later launch.
    for index = 1, API.GetNumAddOns() do
        local name = API.GetAddOnInfo(index)
        if name then installed[name] = true end
        if name and (not retry or retry[name]) and name ~= QFXAM.name and not name:match("^Blizzard_") and not children[name]
            and not (QFXAM.IsLegacyToolboxAddon and QFXAM.IsLegacyToolboxAddon(name)) then
            local desired = saved[name]
            if type(desired) ~= "boolean" then desired = defaults[name] end
            if type(desired) == "boolean" then
                local enabled, state = ReadPlayerEnabled(name, character)
                local effective = QFXAM.GetAddonModeTarget and QFXAM.GetAddonModeTarget(name, desired)
                if effective == nil then effective = desired end
                local guarded = API.GetAddOnMetadata(name, "GuardedAddOn")
                -- Some is only an account aggregate. Retry once player identity
                -- is available instead of guessing or retrying forever here.
                if guarded ~= "1" and (state == 0 or state == 2) then
                    if saved[name] == nil and QFXAM.seedExistingAddonEnablement then
                        -- Existing users keep their game settings during migration.
                        saved[name] = enabled
                    elseif enabled == effective then
                        -- This character's effective state already matches.
                        -- Keep the manual/mode baselines separate from one another.
                        saved[name] = desired
                    else
                        local fromDefaults = saved[name] == nil and not QFXAM.seedExistingAddonEnablement
                            and type(defaults[name]) == "boolean"
                        -- Login/mode/class restoration is character-scoped. It
                        -- must not rewrite another character's native override.
                        WritePlayerEnabled(name, effective, character)
                        local accepted = ReadPlayerEnabled(name, character) == effective
                        if accepted then saved[name] = desired end
                        if accepted then
                            changed = true
                            if fromDefaults then
                                appliedDefaults[#appliedDefaults + 1] = { name = name, enabled = desired and true or false }
                            end
                        else
                            failedRestores[name] = true
                        end
                    end
                elseif guarded ~= "1" and (state == nil or state == 1) then
                    pendingRestores[name] = true
                end
            end
        end
    end
    if not QFXAM.seedExistingAddonEnablement then
        for name, desired in pairs(defaults) do
            if type(name) == "string" and name ~= QFXAM.name and not name:match("^Blizzard_")
                and type(desired) == "boolean" and saved[name] == nil and not installed[name] then
                saved[name] = desired
            end
        end
    end
    if not next(pendingRestores) then
        QFXAM.addonDefaultsApplied = true
        QFXAM.db.addonDefaultsInitialized = true
        QFXAM.seedExistingAddonEnablement = false
    end
    if changed then
        -- The toolbox first-run popup reads this in the same session; it is
        -- never saved and never shown again on later launches.
        if #appliedDefaults > 0 then
            if QFXAM.defaultsNotice then
                for _, entry in ipairs(QFXAM.defaultsNotice) do appliedDefaults[#appliedDefaults + 1] = entry end
            end
            QFXAM.defaultsNotice = appliedDefaults
        end
        API.SaveAddOns()
        -- Changing enablement cannot unload code already running this session.
        QFXAM.MarkReloadRequired()
    end
end

function QFXAM.MarkReloadRequired()
    QFXAM.reloadRequired = true
    if QFXAM.UI and QFXAM.UI.UpdateReloadPrompt then
        QFXAM.UI.UpdateReloadPrompt()
    end
end

local function RefreshUI()
    if QFXAM.UI and QFXAM.UI.Refresh then QFXAM.UI.Refresh(true, "cards") end
end

local function CommitEnablement(target)
    API.SaveAddOns()
    QFXAM.MarkReloadRequired()
    -- Single-card changes only need that addon's session state refreshed; bulk
    -- and mode paths still update every installed addon.
    QFXAM.RefreshAddOnStates(target)
    RefreshUI()
end

function QFXAM.SetAddonEnabled(name, enabled)
    if not name then return end
    if name == QFXAM.name then
        QFXAM.Print(L.PROTECTED_SELF or "Cannot disable itself.")
        return
    end
    if not SetAndRememberAddonEnabled(name, enabled) then return false end
    CommitEnablement(name)
end

function QFXAM.SetChildAddonEnabled(parent, child, enabled)
    local targets = QFXAM.GetChildAddonPowerTargets and QFXAM.GetChildAddonPowerTargets(parent)
    if not targets or not targets[child] then return false end
    enabled = enabled and true or false
    local character = PlayerCharacterID()
    if API.GetPlayerCharacterID and not character then return false end
    WritePlayerEnabled(child, enabled, character)
    if ReadPlayerEnabled(child, character) ~= enabled then return false end
    CommitEnablement(child)
    return true
end

function QFXAM.SetSingleAddonsEnabled(enabled)
    if not (QFXAM.Cache and QFXAM.Cache.singleAddons) then return end
    local children = QFXAM.GetAddonPowerChildren and QFXAM.GetAddonPowerChildren() or {}
    local changed = false
    for _, info in ipairs(QFXAM.Cache.singleAddons) do
        if info and info.name and info.name ~= QFXAM.name and not children[info.name] then
            if SetAndRememberAddonEnabled(info.name, enabled, nil, children) then changed = true end
        end
    end
    if not changed then return false end
    CommitEnablement()
end

local function ResolveSingleBundlePrimary(itemOrName)
    local item = itemOrName
    if type(itemOrName) == "string" and QFXAM.Cache and QFXAM.Cache.singleBundles then
        for _, bundle in ipairs(QFXAM.Cache.singleBundles) do
            if bundle.name == itemOrName or bundle.key == itemOrName or bundle.primary == itemOrName then
                item = bundle
                break
            end
        end
    end
    if type(item) ~= "table" then return nil end
    return item.primary or item.name or item.key
end

function QFXAM.SetSingleBundleEnabled(itemOrName, enabled)
    -- 单体插件组只管理父插件。子插件通常由父插件依赖/LoadOnDemand 关系带动，
    -- 不额外启用/禁用，避免把用户的子插件状态改乱。
    local primaryName = ResolveSingleBundlePrimary(itemOrName)
    if not primaryName or primaryName == QFXAM.name then return end
    if not SetAndRememberAddonEnabled(primaryName, enabled) then return false end
    CommitEnablement(primaryName)
end

local function GetGroupPrimaryName(groupKey)
    local group = QFXAM.Groups and QFXAM.Groups.Get and QFXAM.Groups.Get(groupKey)
    if not group then return nil end
    return group.primary or (group.children and group.children[1])
end

function QFXAM.SetGroupEnabled(groupKey, enabled)
    -- 适配组也只管理主插件。子插件跟随父插件依赖/LOD 关系，不单独改状态。
    local addonName = GetGroupPrimaryName(groupKey)
    if not addonName or addonName == QFXAM.name then return end
    if not QFXAM.Cache.addons[addonName] or not SetAndRememberAddonEnabled(addonName, enabled) then return false end
    CommitEnablement(addonName)
end

local function GetModulePrimaryName(moduleKey)
    local module = QFXAM.Modules and QFXAM.Modules.Get and QFXAM.Modules.Get(moduleKey)
    if not module then return nil end
    if module.primary then return module.primary end
    if module.group then return GetGroupPrimaryName(module.group) end
    return module.addons and module.addons[1]
end

function QFXAM.SetModuleEnabled(moduleKey, enabled)
    -- 模块启用/禁用只动主插件，不动子插件。
    local addonName = GetModulePrimaryName(moduleKey)
    if not addonName or addonName == QFXAM.name then return end
    if not QFXAM.Cache.addons[addonName] or not SetAndRememberAddonEnabled(addonName, enabled) then return false end
    CommitEnablement(addonName)
end

-- Both manager controls share this saved enablement state and action dispatch.
function QFXAM.IsItemEnabled(item)
    return item and (item.enabled or item.partial) and true or false
end

function QFXAM.SetItemEnabled(item, enabled)
    if not item or item.protected or item.missing then return end
    if item.type == "single" then
        QFXAM.SetSingleAddonsEnabled(enabled)
    elseif item.type == "singleBundle" then
        QFXAM.SetSingleBundleEnabled(item, enabled)
    elseif item.type == "module" then
        QFXAM.SetModuleEnabled(item.key, enabled)
    elseif item.type == "group" then
        QFXAM.SetGroupEnabled(item.key, enabled)
    else
        QFXAM.SetAddonEnabled(item.name, enabled)
    end
end

local function CanLoadAddonNow(name)
    if not name or IsChildAddon(name) then return false end
    if QFXAM.IsAddonClassBlocked and QFXAM.IsAddonClassBlocked(name) then
        QFXAM.Print(L.CLASS_BLOCKED)
        return false
    end
    return true
end

local function LoadPrimaryNow(addonName)
    if not CanLoadAddonNow(addonName) then return false end
    local info = addonName and QFXAM.Cache.addons[addonName]
    if info and not info.loaded and info.lod then
        API.LoadAddOn(addonName)
    end
    QFXAM.ScanAddOns()
    RefreshUI()
end

function QFXAM.LoadModuleNow(moduleKey)
    -- 立即载入也只尝试主插件。子插件由父插件自身处理。
    return LoadPrimaryNow(GetModulePrimaryName(moduleKey))
end

function QFXAM.LoadAddonNow(name)
    if not CanLoadAddonNow(name) then return false end
    local ok, reason = API.LoadAddOn(name)
    if ok then
        QFXAM.Print((L.LOAD_OK or "Loaded") .. ": " .. name)
    else
        QFXAM.Print((L.LOAD_FAILED or "Load failed") .. ": " .. name .. (reason and (" - " .. tostring(reason)) or ""))
    end
    QFXAM.ScanAddOns()
    RefreshUI()
end

function QFXAM.LoadGroupNow(groupKey)
    -- 立即载入组时也只载入主插件。
    return LoadPrimaryNow(GetGroupPrimaryName(groupKey))
end

function QFXAM.OpenRegisteredOptions(name, quiet, ...)
    local openArgs, openCount = { ... }, select("#", ...)
    -- An adapter or an older consumer addon can route its native options entry
    -- back into the manager. Reject the reentrant call instead of recursing
    -- until the client overflows the C stack.
    if type(name) ~= "string" or QFXAM.__openingOptions then return false end
    if InCombatLockdown and InCombatLockdown() then
        if not quiet then QFXAM.Print(L.COMBAT_LOCKED_TIP or "Unavailable in combat.") end
        return false
    end

    -- Config and its adapters load together. Resolve the launcher afterwards,
    -- including when a consumer calls the API before the manager was opened.
    if QFXAM.EnsureAdaptersLoaded and QFXAM.EnsureAdaptersLoaded() == false then return false end
    local open = QFXAM.Registry.GetOpenOptions(name)
    if not open then
        local command, argument = QFXAM.ParseAddonOptionsCommand(QFXAM.GetAddonOptionsCommand(name))
        local call = QFXAM.AdapterUtils and QFXAM.AdapterUtils.CallNativeSlash
        if command and call then
            open = function()
                if call(command, argument, true) then return true end
                return false, L.ADDON_OPTIONS_COMMAND_UNAVAILABLE
            end
        end
    end
    if type(open) ~= "function" then
        if not quiet then QFXAM.Print(L.OPEN_OPTIONS_FAILED or "Options unavailable.") end
        return false
    end

    local info = QFXAM.Cache and QFXAM.Cache.addons and QFXAM.Cache.addons[name]
    local loaded = (info and info.loaded) or (not info and API.IsAddOnLoaded and API.IsAddOnLoaded(name))
    if not loaded and QFXAM.IsAddonClassBlocked and QFXAM.IsAddonClassBlocked(name) then
        QFXAM.Print(L.CLASS_BLOCKED)
        return false
    end
    local lod = (info and info.lod) or (not info and API.IsAddOnLoadOnDemand and API.IsAddOnLoadOnDemand(name))

    local loadedNow = false
    QFXAM.__openingOptions = true
    local ok, result, reason = pcall(function()
        if lod and not loaded then
            local success, loadReason = API.LoadAddOn(name)
            if not success then return false, loadReason end
            loadedNow = true
        end
        return open((unpack or table.unpack)(openArgs, 1, openCount))
    end)
    QFXAM.__openingOptions = nil
    if not ok or result == false then
        QFXAM.Print((not ok and result) or reason or L.OPEN_OPTIONS_FAILED or "Options unavailable.")
    end
    local cache, ui = QFXAM.Cache, QFXAM.UI
    if loadedNow or QFXAM.scanDirty or not (cache and cache.list) then
        QFXAM.ScanAddOns()
        RefreshUI()
    elseif ui and ui.frame and ui.frame:IsShown() and ui.RefreshDetail then
        ui.RefreshDetail()
    end
    return ok and result ~= false
end
