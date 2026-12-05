local _, ns = ...
local AM = ns.Manager
local A = AM.AdapterUtils

local function CategoryOpener(info, label)
    local plain = A.NativeSettingsName
    local names = { plain(info.name), plain(info.title), plain(info.titleEN), plain(info.titleZH) }
    label = plain(label)
    local function Resolve() return A.FindNativeSettingsCategoryID(label, names) end
    local open = A.NativeOptions(function()
        local id = Resolve()
        if id == nil then return false end
        Settings.OpenToCategory(id)
        return true
    end)
    if label then return open end
    return nil, function()
        if Resolve() ~= nil then return open end
    end
end

local function BuildRankedMap(packed)
    local map = {}
    for line in packed:gmatch("[^\r\n]+") do
        local name, rest = line:match("^([^\t]+)\t(.*)$")
        if name and not name:match("^%-%-") then
            name = name:lower()
            if not map[name] then
                local category, label = rest:match("^([^\t]*)\t?(.*)$")
                map[name] = { category = category, label = label }
            end
        end
    end
    return map
end

local function Register(entries, info, children)
    local name = info.name
    if info.protected or info.technical or (children and children[name]) then return end
    local entry = entries[name:lower()]
    if not entry or AM.Registry.Get(name) or AM.Modules.GetModuleForAddon(name)
        or AM.Groups.GetGroupForAddon(name) then return end
    local label = entry.label
    local open, findOpen = CategoryOpener(info, label ~= "" and label or nil)
    A.ApplyCatalogEntry({
        name = name,
        category = entry.category, nativeOptions = true,
        openOptions = open, findOpenOptions = findOpen,
    })
end

function ns.ApplyRankedOptions(packed)
    local entries = BuildRankedMap(packed)
    local cache = AM.Cache
    if cache and cache.list and #cache.list > 0 then
        -- Snapshot ownership before registrations can invalidate the family cache.
        local children = cache.addonChildren
        for _, info in ipairs(cache.list) do Register(entries, info, children) end
        return
    end
    -- A consumer may load Config before the first login scan.
    local API = AM.API
    local installed = {}
    for index = 1, API.GetNumAddOns() do
        local name, title, notes, _, reason = API.GetAddOnInfo(index)
        if name and reason ~= "MISSING" then
            installed[name] = {
                name = name, title = title, deps = API.GetAddOnDependencies(name),
                protected = name == AM.name, technical = AM.IsTechnicalAddon(name, title, notes),
            }
        end
    end
    if not next(installed) then return end
    local children = AM.GetAddonPowerChildren(installed)
    for _, info in pairs(installed) do Register(entries, info, children) end
end
