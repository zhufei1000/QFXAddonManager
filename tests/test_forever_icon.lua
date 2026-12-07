-- Exercise the actual scanner before icons reach the native texture reader.
function GetLocale() return arg[1] or "enUS" end
local AM = { name = "QFXAddonManager", State = { category = "single", search = "" }, API = {} }
local metadata, forever = {}, true
local function load(file) assert(loadfile("QFXAddonManager/" .. file))(AM.name, AM) end
function AM.IsForever() return forever end
function AM.API.GetNumAddOns() return 1 end
function AM.API.GetAddOnInfo() return "AuctionSniperPlus", "AuctionSniperPlus", "", true end
function AM.API.GetAddOnEnableState() return 2 end
function AM.API.IsAddOnLoaded() return true end
function AM.API.IsAddOnLoadOnDemand() return false end
function AM.API.GetAddOnMetadata(_, key) return metadata[key] end
function AM.API.GetAddOnDependencies() return {} end
function AM.API.GetAddOnOptionalDependencies() return {} end
load("Locale/enUS.lua"); load("Locale/zhCN.lua"); load("Locale/zhTW.lua")
load("Core/DB.lua"); AM.InitDB(); AM.State.category = "single"
load("Core/Registry.lua"); load("Core/Groups.lua"); load("Core/Modules.lua")
load("Configs/Categories.lua"); load("Configs/Groups.lua"); load("Configs/KnownAddons.lua")
load("Configs/ProjectIcons.lua"); load("Configs/Titles.lua"); load("Configs/Modules.lua")
load("Core/Scanner.lua")
local coin = [[Interface\Icons\INV_Misc_Coin_02]]
local safeIcon = [[Interface\AddOns\QFXAddonManager\Media\addon-question-mark.blp]]
local function scan()
    AM.NotifyRegistrationChanged(); AM.ScanAddOns()
    return AM.Cache.addons.AuctionSniperPlus
end
for _, isForever in ipairs({ true, false }) do
    forever = isForever
    for _, texture in ipairs({ coin, "interface/icons/inv_misc_coin_02.blp", 133785, "133785",
        [[Interface\Icons\INV_Misc_QuestionMark]], "interface/icons/inv_misc_questionmark.blp", 134400, "134400" }) do
        metadata = { IconTexture = texture, IconAtlas = "NativeCoinAtlas" }
        local info = scan()
        assert(not info.icon and not info.iconAtlas, "Crash-linked resources must be omitted from card data")
        assert(not info.adapted, "Icon fallback must not create an adaptation")
        assert(not AM.Cache.display[1].source.icon, "Unadapted card data must not receive native artwork")
        assert(info.enabled and info.loaded, "Artwork must not change addon state")
    end
end
AM.RegisterAddon("AuctionSniperPlus", { adapted = true, getIcon = function() return 133785, "NativeCoinAtlas" end })
metadata = { IconTexture = [[Interface\Icons\OtherNativeIcon]] }
local adapted = scan()
assert(adapted.adapted and not adapted.icon and not adapted.iconAtlas, "Adapted card data must also omit native sources")
metadata.IconTexture = [[Interface\AddOns\AuctionSniperPlus\Media\Logo]]
assert(scan().icon == metadata.IconTexture, "A local TOC file must still render")
local file = assert(io.open("QFXAddonManager/Media/addon-question-mark.blp", "rb"))
assert(file:read(4) == "BLP2"); file:close()
print("PASS: " .. GetLocale() .. " crash-linked path/ID aliases and atlas isolation for adapted and unadapted cards")
