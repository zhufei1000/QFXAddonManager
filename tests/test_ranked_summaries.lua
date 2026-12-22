local config = "QFXAddonManager_Config/"
local rankedPath = config .. "UI/CurseForgeRankedSummaries.lua"
local curatedPath = config .. "UI/CurseForgeSummaries.lua"

local function Count(entries)
    local n = 0
    for _ in pairs(entries) do n = n + 1 end
    return n
end

local curated, targets = {}, {}
for line in io.lines(curatedPath) do
    local id = line:match("^%s*%[(%d+)%] = {")
    if id then
        assert(not curated[id], "Duplicate curated project: " .. id)
        curated[id] = true
    end
end

local source = { retail = {}, forever = {} }
for _, manifest in ipairs({ "cf_ranked_projects.tsv", "cf_ranked_delta.tsv" }) do
    for line in io.lines("tests/fixtures/" .. manifest) do
        local flavor, id, status, folders = line:match("^([^\t]+)\t%d+\t(%d+)\t[^\t]+\t%d*\t([^\t]+)\t?([^\t]*)")
        if id then
            if status ~= "support" then targets[id] = true end
            local claims = assert(source[flavor])
            for folder in folders:gmatch("[^;]+") do
                folder = folder:match("^%s*(.-)%s*$"):lower()
                claims[folder] = claims[folder] or {}
                claims[folder][id] = true
            end
        end
    end
end

local packed, retail, forever
QFXAddonManager = { UI = { SetCurseForgeRankedSummaries = function(text, standard, camelot)
    packed, retail, forever = text, standard, camelot
end } }
assert(loadfile(rankedPath))()
local added = {}
for line in packed:gmatch("([^\n]+)\n") do
    local id, en, cn, tw = line:match("^(%d+)\t([^\t]+)\t([^\t]+)\t([^\t]+)$")
    assert(id and utf8.len(en) and utf8.len(cn) and utf8.len(tw), "Every ranked row needs three valid locales")
    assert(not added[id] and not curated[id] and targets[id], "Unexpected or duplicate ranked Summary: " .. id)
    added[id] = true
end
for id in pairs(targets) do assert(added[id] or curated[id], "Missing ranked project Summary: " .. id) end

local reached = {}
for flavor, map in pairs({ retail = retail, forever = forever }) do
    local names, seen = {}, {}
    for line in io.lines(config .. "Integration/Ranked/" .. (flavor == "retail" and "Retail" or "Forever") .. ".lua") do
        local name = line:match("^([^\t]+)\t")
        if name then names[name] = true end
    end
    for line in map:gmatch("([^\n]+)\n") do
        local name, shared, owners = line:match("^([^\t]+)\t(!?)([%d,]+)$")
        assert(name and names[name] and not seen[name] and source[flavor][name], line)
        seen[name] = true
        if owners:find(",", 1, true) then assert(shared == "!", "Ambiguous folder requires a TOC project ID: " .. name) end
        local ids = {}
        for id in owners:gmatch("%d+") do
            assert(source[flavor][name][id] and not ids[id], "Unverified ownership: " .. name .. " / " .. id)
            ids[id], reached[id] = true, true
        end
        assert(Count(ids) == Count(source[flavor][name]), "An owner is missing: " .. name)
    end
    assert(Count(seen) == Count(names), "Every adapted ranked folder must have an owner mapping")
end
for id in pairs(targets) do assert(reached[id], "Ranked Summary cannot be reached: " .. id) end

local function Session(isForever, installed)
    local locale, reads = "enUS", 0
    QFXAddonManager = {
        GetLocale = function() return locale end,
        IsForever = function() return isForever end,
        API = { GetAddOnMetadata = function(name, field)
            assert(field == "X-Curse-Project-ID")
            reads = reads + 1
            return installed[name:lower()]
        end },
    }
    assert(loadfile(curatedPath))()
    assert(loadfile(rankedPath))()
    local read = QFXAddonManager.UI.GetCurseForgeSummary
    return function(name, language, adapted)
        locale = language or "enUS"
        return read({ adapted = adapted ~= false }, name)
    end, function() return reads end
end

local get, metadataReads = Session(false, { outfitter = "1011204", atlas = "1115649" })
assert(get("AstralKeys") == "Keystone Manager customized for Astral")
assert(get("MythicRankHUD", "zhCN"):find("大秘境", 1, true) and not get("QFXMythicRankHUD"))
assert(get("BetterBags", "zhCN") == "彻底替换魔兽世界原生背包界面，是 AdiBags 的后继插件。")
assert(get("BetterBags", "zhTW") == "完整取代魔獸世界原生背包介面的插件，是 AdiBags 的後繼插件。")
assert(not get("BetterBags", nil, false) and not get("ShortestPathForever"), "Only adapted cards on the current client")
assert(metadataReads() == 0, "Unique folders do not query extra TOC metadata")
assert(get("Outfitter"):find("unified version", 1, true) and get("OUTFITTER", "zhTW"):find("統一版", 1, true))
assert(metadataReads() == 1, "Ambiguous ownership is cached per folder")
assert(get("Atlas") and get("Atlas") ~= "Core map browser for Atlas. Install separate map modules and plugins to view detailed maps and reference information.",
    "A verified alternate Atlas project must not use the dedicated adapter's Summary")
local camelot, reads = Session(true, { outfitter = "1011204", cursortrail = "1352570" })
assert(camelot("ShortestPathForever", "zhCN") == "从地图或任务日志规划路线，并在任务追踪器、世界地图和小地图上查看导航。")
assert(not camelot("AstralKeys"))
assert(camelot("Outfitter") == get("Outfitter") and reads() == 1, "Outfitter Retrofit now supports both clients")
assert(not camelot("CursorTrail") and reads() == 2, "An alternate project on the other client cannot borrow a Summary")
assert(not camelot("OneForAll"), "An ambiguous folder without an ID keeps existing notes")
print(("PASS: CurseForge Summaries cover %d distinct ranked projects, both client maps and all three locales"):format(Count(targets)))
