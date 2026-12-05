local _, ns = ...
local AM = _G.QFXAddonManager or ns.Manager or ns
local A = AM.AdapterUtils
local unpack = unpack or table.unpack
local aceUIName = "QFXAddonManager-1.1.0"

local genericNames = { options = true, settings = true, config = true, general = true, profiles = true }
function A.NativeSettingsName(value)
    if issecretvalue and issecretvalue(value) then return end
    if type(value) ~= "string" then return end
    local name = value:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("^%s*(.-)%s*$"):lower()
    if name ~= "" and not genericNames[name] then return name end
end

local lastCategories, lastAddonSet, categoryIDs
local function AddonCategoryIDs()
    local panel, settings = SettingsPanel, Settings
    local addonSet = settings and settings.CategorySet and settings.CategorySet.AddOns
    if not (addonSet and settings.OpenToCategory and panel and panel.GetAllCategories) then return end
    local categories = panel:GetAllCategories()
    if type(categories) ~= "table" then return end
    if lastCategories ~= categories or lastAddonSet ~= addonSet then
        local ids = {}
        for _, category in ipairs(categories) do
            if category:GetCategorySet() == addonSet and not category:HasParentCategory() then
                local name, id = A.NativeSettingsName(category:GetName()), category:GetID()
                if name and not (issecretvalue and issecretvalue(id))
                    and (type(id) == "number" or type(id) == "string") then
                    if ids[name] == nil then ids[name] = id else ids[name] = false end
                end
            end
        end
        lastCategories, lastAddonSet, categoryIDs = categories, addonSet, ids
    end
    return categoryIDs
end

-- Names are pre-normalized. An ambiguous explicit label cannot be guessed.
function A.FindNativeSettingsCategoryID(label, names)
    local ids = AddonCategoryIDs()
    if not ids then return end
    if label and ids[label] ~= nil then return ids[label] or nil end
    if not names then return end
    local match
    for _, name in pairs(names) do
        local id = ids[name]
        if id == false or (id ~= nil and match ~= nil and id ~= match) then return end
        match = id or match
    end
    return match
end

local function Resolve(path)
    local value, owner = _G
    for key in path:gmatch("[^.]+") do
        if issecretvalue and issecretvalue(value) then return end
        local kind = type(value)
        if kind ~= "table" and kind ~= "userdata" then return end
        owner = value
        value = owner[key]
    end
    if not (issecretvalue and issecretvalue(value)) then return value, owner end
end

local function OpenCategory(category)
    local settings = _G.Settings
    if not settings or type(settings.OpenToCategory) ~= "function" or category == nil then return end
    local kind = type(category)
    local id = category
    if kind == "table" or kind == "userdata" then
        if type(category.GetID) ~= "function" then return end
        id = category:GetID()
    end
    if issecretvalue and issecretvalue(id) then return end
    if type(id) ~= "number" and type(id) ~= "string" then return end
    settings.OpenToCategory(id)
    return true
end

local function AceOptions(app)
    local registry = LibStub and LibStub("AceConfigRegistry-3.0", true)
    if not registry or type(registry.GetOptionsTable) ~= "function" then return end
    local ok, options = pcall(registry.GetOptionsTable, registry, app, "dialog", aceUIName)
    if ok and type(options) == "table" then return options end
end

local function ActionArgs(action, ...)
    if action.forward then return ... end
    if action.anchor then
        local panel = AM.UI and AM.UI.detailPanel
        return panel and panel:IsVisible() and panel or "cursor", 0, 0
    end
    if action.args then return unpack(action.args) end
end
local function Pack(...) return {...}, select("#", ...) end

-- Return nil only when the route is unavailable. An invoked native route
-- returning false is a failure, not a signal to open a different window.
local function Run(action, ...)
    if action.requires and not Resolve(action.requires) then return end
    if action.ownerPrefix then
        local owner = Resolve(action.ownerPath)
        if type(owner) ~= "table" or tostring(owner):sub(1, #action.ownerPrefix) ~= action.ownerPrefix then return end
    end
    if action.slash then return A.CallNativeSlash(action.slash, action.arg) or nil end
    if action.keys then return A.TrySlash(action.keys, action.arg) or nil end
    if action.category then
        return OpenCategory(A.FindNativeSettingsCategoryID(A.NativeSettingsName(action.category)))
    end
    if action.categoryPath then return OpenCategory(Resolve(action.categoryPath)) end
    if action.ace or action.aceCategory then
        local dialog = LibStub and LibStub("AceConfigDialog-3.0", true)
        if not dialog then return end
        if action.aceCategory then return OpenCategory(dialog.BlizOptionsIDMap and dialog.BlizOptionsIDMap[action.aceCategory]) end
        if type(dialog.Open) ~= "function" or (not action.requires and not AceOptions(action.ace)) then return end
        dialog:Open(action.ace)
        return true
    end
    if action.broker then
        local broker = LibStub and LibStub("LibDataBroker-1.1", true)
        local launcher = broker and broker:GetDataObjectByName(action.broker)
        if not launcher or type(launcher.OnClick) ~= "function" then return end
        local result, reason = launcher:OnClick("RightButton")
        return result ~= false, reason
    end
    if action.load then
        local api = AM.API
        if not api or not api.LoadAddOn then return end
        local ok, reason = api.LoadAddOn(action.load)
        if not ok then return false, reason end
    end
    local path = action.method or action.call
    if not path then return end
    local fn, owner = Resolve(path)
    if type(fn) ~= "function" then return end
    local args, count = Pack(ActionArgs(action, ...))
    local function Invoke()
        if action.method then return fn(owner, unpack(args, 1, count)) end
        return fn(unpack(args, 1, count))
    end
    local result, reason
    if action.direct then result, reason = A.WithoutManagerOptions(Invoke)
    else result, reason = Invoke() end
    return result ~= false, reason
end

local function BuildOptions(recipe)
    return function(...)
        local L = AM.L or {}
        if InCombatLockdown and InCombatLockdown() then error(L.COMBAT_LOCKED_TIP or "Unavailable in combat.") end
        for _, branch in ipairs(recipe) do
            local result, reason
            if branch.steps then
                for _, step in ipairs(branch.steps) do
                    result, reason = Run(step, ...)
                    if result ~= true then break end
                end
            else
                result, reason = Run(branch, ...)
            end
            if result == true then return true end
            if result == false then error(reason or L.OPEN_OPTIONS_FAILED or "Options unavailable") end
        end
        error(L.OPEN_OPTIONS_FAILED or "Options unavailable")
    end
end

function A.OpenAce(app)
    return BuildOptions({{ ace = app }})()
end

local function ConfigureAceToggle(spec)
    local function Option()
        if not Resolve(spec.requires) then return end
        local options = AceOptions(spec.app)
        local option = options and options.args and options.args[spec.key]
        if not option or type(option.get) ~= "function" or type(option.set) ~= "function" then return end
        return option, { spec.key, appName = spec.app, uiType = "dialog", uiName = aceUIName,
            options = options, option = option, arg = option.arg, type = option.type }
    end
    return {
        isAvailable = function() return Option() ~= nil end,
        getValue = function()
            local option, info = Option()
            return option and option.get(info) and true or false
        end,
        setValue = function(on)
            local option, info = Option()
            if option then option.set(info, on and true or false) end
        end,
    }
end

local function LocalText(text) return A.Text(unpack(text)) end

local function RegisterSwitch(name, spec)
    if not (AM.Toolbox and AM.Toolbox.RegisterSummarySwitch) then return end
    AM.Toolbox.RegisterSummarySwitch(spec.key, {
        addon = name,
        title = function() return LocalText(spec.title) end,
        description = function() return LocalText(spec.description) end,
        available = function() return Resolve(spec.requires) ~= nil end,
        get = function() return Resolve(spec.db) and Resolve(spec.value) ~= false end,
        set = function(on)
            local fn = Resolve(spec.setter)
            if type(fn) == "function" then fn(on, true) end
        end,
    })
end

local metadata = { "title", "key", "category", "categories", "addons", "userFacing", "technical", "adapted", "nativeOptions",
    "openOptions", "findOpenOptions" }

-- Both curated rows and the ranked catalog use this registration path. A
-- patch augments a core registration without replacing its group or module.
function A.ApplyCatalogEntry(row)
    local name = row.name
    local present = row.always or A.IsInstalled(name)
    if not present and not (row.presentWith and A.IsInstalled(row.presentWith)) then return end
    local patch = {}
    local existing = AM.Registry.Get(name)
    local mode = row.mode
    if mode == "existing" then mode = existing and "patch" or nil end
    if mode == "patch" and not existing then return end
    if present then
        for _, key in ipairs(metadata) do
            if mode ~= "patch" or not row.overlay or key == "openOptions" or key == "findOpenOptions" then patch[key] = row[key] end
        end
        if row.source then patch.sourceURL = "https://www.curseforge.com/wow/addons/" .. row.source end
        if row.staticNote then
            patch.description = LocalText(row.note)
        elseif row.note or row.localeNote then
            patch.description = function()
                local prefix = row.localeNote and AM.L[row.localeNote]
                local note = row.note and LocalText(row.note)
                if prefix and note then return prefix .. "\n\n" .. note end
                return prefix or note
            end
        end
        if row.options then patch.openOptions, patch.nativeOptions = BuildOptions(row.options), true end
        if row.iconFrom then
            patch.getIcon = function()
                local texture = AM.API.GetAddOnMetadata(row.iconFrom, "IconTexture")
                local atlas = AM.API.GetAddOnMetadata(row.iconFrom, "IconAtlas")
                return texture ~= "" and texture or nil, atlas ~= "" and atlas or nil
            end
        end
        if row.aceToggle then patch.featureToggle = ConfigureAceToggle(row.aceToggle) end
        if mode == "patch" then
            if row.iconFrom then AM.NotifyRegistrationChanged() end
            A.Update(name, patch)
        elseif mode == "metadata" then
            AM.RegisterAddon(name, patch)
        else
            A.Register(name, patch)
        end
        if row.summarySwitch then RegisterSwitch(name, row.summarySwitch) end
    end
    if row.children then
        for child, data in pairs(row.children) do AM.RegisterAddon(child, data) end
    elseif row.catalogChildren then
        for _, child in ipairs(row.addons or {}) do
            if child ~= name then
                local technical = row.technicalChildren == nil or row.technicalChildren[child] == true
                AM.RegisterAddon(child, { adapted = true, technical = technical })
            end
        end
    end
    return present and true or nil
end

function A.ApplyCatalog(rows, legacyList)
    local installed = legacyList and {} or nil
    for _, row in ipairs(rows) do
        if A.ApplyCatalogEntry(row) and installed then installed[#installed + 1] = row end
    end
    -- Keep the installed catalog view for existing consumers. It is not used
    -- to determine visibility or to launch settings.
    if installed then AM.ThirdPartyCatalog = installed end
end
