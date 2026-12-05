local AM = { name = "QFXAddonManager", API = {} }
local interface = 120107
GetBuildInfo = function() return "12.1.7", "71263", "", interface end
assert(loadfile("QFXAddonManager/Core/API.lua"))(AM.name, AM)

local compatFile
local host = { ToolboxRuntime = { AddFile = function(_, _, fn) compatFile = fn end } }
assert(loadfile("QFXAddonManager/Toolbox/Core/Compat.lua"))(AM.name, host)
assert(compatFile)(AM.name, AM)
local compat = AM.Compat
assert(AM.GetInterfaceNumber() == 120107 and AM.IsRetail12x() and not AM.IsForever())
assert(compat.IsSupportedRetailInterface() and compat.IsRetail1207OrNewer() and not compat.IsForever())

local function DeclaresInterface(toc, expected)
    for line in io.lines(toc) do
        local values = line:match("^## Interface:%s*(.+)$")
        if values then
            for value in values:gmatch("%d+") do
                if tonumber(value) == expected then return true end
            end
        end
    end
end
local addons = {
    "QFXAddonManager", "QFXAddonManager_Config", "QFXAddonManager_Toolbox_Daily",
    "QFXAddonManager_Toolbox_Combat", "QFXAddonManager_Toolbox_ChatBar", "QFXAddonManager_Libraries_GlowFallback",
}
for _, supported in ipairs({ 120005, 120007, 120100, 120105, 120107, 16001 }) do
    interface = supported
    assert(compat.IsSupportedRetailInterface(), "TOC support missing at runtime: " .. supported)
    for _, addon in ipairs(addons) do
        assert(DeclaresInterface(addon .. "/" .. addon .. ".toc", supported),
            addon .. " missing Interface " .. supported)
    end
end
assert(AM.IsForever() and compat.IsForever(), "Forever still selects its own implementation")
print("PASS: Retail 12.1.7 (120107), older declared Retail builds and Forever 16001 agree across all six TOCs and runtime gates")
