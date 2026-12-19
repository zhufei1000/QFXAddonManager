local _, manager = ...
manager.ToolboxRuntime:AddFile("Core", function(...)
local _, ns = ...

-- 宏界面优化
--
-- 在暴雪宏窗口和"选择宏图标"弹窗上做两件事：
--   1. 放大窗口和正文区。暴雪创建按钮后只调整显示位置，保留原生
--      六列数据布局、选择索引、点击、拖动和保存逻辑。
--   2. 图标搜索：宏图标弹窗是暴雪共享模板 IconSelectorPopupFrameTemplate，
--      名称输入框与"选择图标"标签之间有一条空档，把搜索框放在这条空档
--      上；按法术书/装备套装名称、图标路径或图标 ID 过滤图标网格。装备
--      套装图标本来不在暴雪图标数据源里，搜索命中套装名时直接注入套装
--      图标——配合暴雪原生规则（宏用"?"图标且宏名与套装同名时，动作条
--      自动显示套装图标），套装宏可以全程搜着做。
--
-- 实现说明：
--   * 启用后在脱战时预载 Blizzard_MacroUI，只准备隐藏窗口，不打开它；
--   * 挂钩只安装一次。十列视图一旦初始化，布局切换需重载。
--     搜索框仍可独立隐藏并恢复暴雪默认图标数据源。

local KEY = "macro_enhance"

local GROW_WIDTH = 170
local SELECTOR_GROW = 98
local EDITOR_GROW = 42
local COLUMNS = 10
local COLUMN_STEP, ROW_STEP = 47, 49
local gridBox, hookedBox, gridPending
local preloadAttempted = false

local hooksInstalled = false
local layoutSnapshot
local layoutApplied = false
local layoutPending = false
local iconSearch, iconFilter, popupOpen
local LAYOUT_EVENT_OWNER = KEY .. "_layout"
local OnEvent

local function L(key)
    return ns.L and ns.L(key) or key
end

local function IsEnabled()
    local db = ns.GetModuleDB(KEY)
    return db ~= nil and db.enabled == true
end

local function Trim(value)
    if type(value) ~= "string" then return "" end
    return (value:match("^%s*(.-)%s*$"))
end

-- ---------------------------------------------------------------------------
-- 宏窗口布局：快照 -> 放大 / 还原
-- ---------------------------------------------------------------------------

-- 参照暴雪 MacroFrame.xml 的锚点父子关系：横条、选中宏背景、正文背景直接
-- 挂在窗口上，列表区增高后需要下移；宏名、编辑按钮、滚动区挂在选中背景
-- 上，跟随父锚点移动，只需要调尺寸。
local function GetLayoutParts()
    return {
        { frame = MacroFrame.MacroSelector, isSelector = true },
        { frame = MacroHorizontalBarLeft, growWidth = true },
        { frame = MacroFrameSelectedMacroBackground },
        { frame = MacroFrameSelectedMacroName, growWidth = true },
        { frame = MacroEditButton, growWidth = true },
        { frame = MacroFrameTextBackground, growWidth = true, growHeight = EDITOR_GROW },
        { frame = MacroFrameScrollFrame, growWidth = true, growHeight = EDITOR_GROW },
        { frame = MacroFrameText, growWidth = true, growHeight = EDITOR_GROW },
        { frame = MacroFrameTextButton, growWidth = true, growHeight = EDITOR_GROW },
    }
end

local function CaptureSnapshot()
    local parts = GetLayoutParts()
    local snapshot = { width = MacroFrame:GetWidth(), height = MacroFrame:GetHeight(), parts = {} }
    for index, part in ipairs(parts) do
        local frame = part.frame
        if frame and frame.GetWidth then
            local point, relTo, relPoint, x, y = frame:GetPoint(1)
            snapshot.parts[index] = {
                scale = part.isSelector and frame:GetScale() or nil,
                width = frame:GetWidth(),
                height = frame:GetHeight(),
                point = point,
                relTo = relTo,
                relPoint = relPoint,
                x = x,
                y = y,
            }
        end
    end
    return snapshot
end

-- 已初始化的列表不能从插件栈改变逻辑尺寸，否则 OnSizeChanged 可能
-- 经 FullUpdate 和 RunSetup 写入原生按钮索引。此时只等比放大。
local function ScaleSelector(frame, saved)
    if not saved.point or saved.width <= 0 or saved.height <= 0 then return end
    local scale = saved.scale + math.min(GROW_WIDTH / saved.width, SELECTOR_GROW / saved.height)
    local x = saved.x * saved.scale + (GROW_WIDTH - saved.width * (scale - saved.scale)) / 2
    local y = saved.y * saved.scale - (SELECTOR_GROW - saved.height * (scale - saved.scale)) / 2
    frame:SetScale(scale)
    frame:ClearAllPoints()
    frame:SetPoint(saved.point, saved.relTo, saved.relPoint, x / scale, y / scale)
end

local function Readable(value)
    if issecretvalue and issecretvalue(value) then return false end
    return not canaccessvalue or canaccessvalue(value)
end

local function CanPosition(frame, combat)
    if not Readable(frame) then return false end
    if frame.IsForbidden then
        local forbidden = frame:IsForbidden()
        if not Readable(forbidden) or forbidden ~= false then return false end
    elseif combat then
        return false
    end
    if not combat then return true end
    if not frame.IsProtected or not frame.CanChangeProtectedState then return false end
    local protected = frame:IsProtected()
    if not Readable(protected) or protected ~= false then return false end
    local canChange = frame:CanChangeProtectedState()
    return Readable(canChange) and canChange == true
end

-- MacroFrame 的 OnLoad 先初始化标签，随后才会分发 ADDON_LOADED。
-- 移动插件在首次接入时就决定使用普通鼠标事件还是原生安全拖动条。
-- 若等顶部菜单稍后挂载安全子帧，前者可能已选中普通拖动路径。
local dragHookInstalled, dragCheckDone
local function PrepareMacroDrag(frame)
    if dragCheckDone or not frame or frame ~= MacroFrame then return end
    dragCheckDone = true
    -- 图标弹窗在宏主窗之后加载。若它已存在，不能再改变拖动路径。
    if MacroPopupFrame or InCombatLockdown() or not CanPosition(frame, false) or frame:IsShown()
        or not frame.MacroSelector or not frame.IsProtected then return end
    local protected = frame:IsProtected()
    if not Readable(protected) or protected ~= false then return end

    -- 其他入口可能早于 PLAYER_LOGIN 加载宏窗口，此时只读已有偏好，
    -- 不提前创建运行数据库或改变开关。
    if ns.db then
        if not IsEnabled() then return end
    else
        local saved = ns.Builtin and ns.Builtin.savedDB
        local modules = type(saved) == "table" and saved.modules
        local settings = type(modules) == "table" and modules[KEY]
        local enabled = ns.GetModuleDefaults(KEY).enabled
        if type(settings) == "table" and settings.enabled ~= nil then enabled = settings.enabled end
        if enabled ~= true then return end
        if manager.IsToolboxClassBlocked and manager.IsToolboxClassBlocked(KEY) then return end
    end

    -- 只给宏主窗挂一个无绘制、无鼠标输入的安全子帧。不要挂到
    -- MacroSelector 或 ScrollBox，否则战斗中的十列排版也可能受保护。
    local child = CreateFrame("Frame", nil, frame, "SecureHandlerBaseTemplate")
    child:SetSize(1, 1)
    child:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
end

local function WatchMacroCreation()
    if dragHookInstalled or MacroFrame or InCombatLockdown() then return end
    if type(PanelTemplates_SetNumTabs) ~= "function" or type(hooksecurefunc) ~= "function"
        or not ns.Compat or not ns.Compat.IsAddOnLoaded or not ns.Compat.IsAddOnLoaded("BlizzMove") then return end
    hooksecurefunc("PanelTemplates_SetNumTabs", PrepareMacroDrag)
    dragHookInstalled = true
end

local function DeferGrid(combat)
    if not combat or gridPending then return end
    gridPending = true
    ns.RegisterEvent("PLAYER_REGEN_ENABLED", LAYOUT_EVENT_OWNER, OnEvent)
end

-- ScrollBox 在 Update 中完成按钮复用和初始化。检查整批后只改显示，
-- 不读写 selectionIndex，不改父级、显隐、脚本和数据源。按钮会复用，
-- 每次滚动都要重新判断保护状态，不能沿用上次的检查结果。
local buttonScales = {}
local function PositionMacroButtons(box)
    if not gridBox or box ~= gridBox then return end
    local combat = InCombatLockdown()
    if not CanPosition(box, combat) then return DeferGrid(combat) end
    if not box:GetView() then return end
    local first = box:GetDataIndexBegin()
    if not Readable(first) then return DeferGrid(combat) end
    if not first or first < 1 then return end
    local offset = box:GetDerivedScrollOffset()
    local boxScale = box:GetScale()
    if not Readable(offset) or type(offset) ~= "number" or not Readable(boxScale)
        or type(boxScale) ~= "number" or boxScale <= 0 then
        return DeferGrid(combat)
    end
    local buttons = box:GetFrames()
    if not Readable(buttons) or type(buttons) ~= "table"
        or (canaccesstable and not canaccesstable(buttons)) then return DeferGrid(combat) end
    for i, button in ipairs(buttons) do
        if not CanPosition(button, combat) then return DeferGrid(combat) end
        local current = button:GetScale()
        if not Readable(current) or type(current) ~= "number" then return DeferGrid(combat) end
        buttonScales[i] = current
    end
    local scale = 1 / boxScale
    for i, button in ipairs(buttons) do
        local slot = first + i - 2
        local x = 5 + (slot % COLUMNS) * COLUMN_STEP
        local y = offset - 5 - math.floor(slot / COLUMNS) * ROW_STEP
        if math.abs(buttonScales[i] - scale) > 0.0001 then button:SetScale(scale) end
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", box, "TOPLEFT", x, y)
    end
end

local function PrepareSelector(frame, saved)
    local box = frame.ScrollBox
    local limits = Constants and Constants.MacroConsts
    if not box or not box.GetView or box:GetView() or not box.GetFrames
        or not box.GetDerivedScrollOffset or not box.GetDataIndexBegin
        or not box.Update or not box.GetScale or not box.SetScale or not hooksecurefunc or not limits
        or limits.MAX_ACCOUNT_MACROS ~= 120 or (limits.MAX_CHARACTER_MACROS or 31) > 30
        or math.abs(saved.width - 319) > 0.5 or math.abs(saved.height - 146) > 0.5 or saved.scale ~= 1
        or box:GetScale() ~= 1 or not frame.GetStride or frame:GetStride() ~= 6
        or not frame.GetButtonHeight or frame:GetButtonHeight() ~= 36
        or not frame.GetButtonWidth or frame:GetButtonWidth() ~= 36 then
        ScaleSelector(frame, saved)
        return
    end

    -- 120 个位置按原生六列有 20 行，十列有 12 行。显示 5 行需要滚动
    -- 7 行，因此给原生视图预留 20 - 7 = 13 行。滚轮和滚动条仍由暴雪驱动。
    -- 在第一次创建视图之前设置视口，按钮反向缩放后仍为 36 像素。
    local height = saved.height + SELECTOR_GROW
    local nativeRows = math.ceil(limits.MAX_ACCOUNT_MACROS / frame:GetStride())
    local displayRows = math.ceil(limits.MAX_ACCOUNT_MACROS / COLUMNS)
    local logicalHeight = height + (nativeRows - displayRows) * ROW_STEP
    if hookedBox ~= box then
        hooksecurefunc(box, "Update", PositionMacroButtons)
        hookedBox = box
    end
    gridBox = box
    frame:SetSize(saved.width + GROW_WIDTH, height)
    box:SetScale(height / logicalHeight)
end

local function EnlargeLayout(snapshot)
    MacroFrame:SetSize(snapshot.width + GROW_WIDTH, snapshot.height + SELECTOR_GROW + EDITOR_GROW)

    for index, part in ipairs(GetLayoutParts()) do
        local frame, saved = part.frame, snapshot.parts[index]
        if frame and saved and part.isSelector then
            PrepareSelector(frame, saved)
        elseif frame and saved then
            frame:SetSize(
                saved.width + (part.growWidth and GROW_WIDTH or 0),
                saved.height + (part.growHeight or 0))
            -- 直接挂在窗口上、且位于列表区下方的分区，补偿列表区的增高
            if saved.relTo == MacroFrame and saved.point then
                frame:ClearAllPoints()
                frame:SetPoint(saved.point, saved.relTo, saved.relPoint, saved.x, saved.y - SELECTOR_GROW)
            end
        end
    end
end

local function RestoreLayout(snapshot)
    MacroFrame:SetSize(snapshot.width, snapshot.height)

    for index, part in ipairs(GetLayoutParts()) do
        local frame, saved = part.frame, snapshot.parts[index]
        if frame and saved then
            if part.isSelector and gridBox then
                gridBox:SetScale(1)
                gridBox = nil
                frame:SetSize(saved.width, saved.height)
            elseif part.isSelector then
                frame:SetScale(saved.scale)
            else
                frame:SetSize(saved.width, saved.height)
            end
            if saved.point then
                frame:ClearAllPoints()
                frame:SetPoint(saved.point, saved.relTo, saved.relPoint, saved.x, saved.y)
            end
        end
    end
end

local function ApplyLiveLayout()
    local enabled = IsEnabled()
    local needsLayout = enabled ~= layoutApplied
    local needsSearch = popupOpen and iconSearch and iconSearch:IsShown() ~= enabled
    layoutPending = InCombatLockdown() and (needsLayout or needsSearch or (enabled and not hooksInstalled))
    if layoutPending or gridPending then
        ns.RegisterEvent("PLAYER_REGEN_ENABLED", LAYOUT_EVENT_OWNER, OnEvent)
        return
    end
    ns.UnregisterEvent("PLAYER_REGEN_ENABLED", LAYOUT_EVENT_OWNER)
    -- 切换开关时若正在编辑，等原生 OnHide 完成保存后再动编辑区。
    if not MacroFrame or not needsLayout or MacroFrame:IsShown() then return end
    -- 已创建视图后改回尺寸同样会触发 FullUpdate。此时保留当前布局到
    -- 重载，搜索开关仍即时生效。
    if gridBox and gridBox:GetView() then return end
    if enabled then
        if not layoutSnapshot then layoutSnapshot = CaptureSnapshot() end
        EnlargeLayout(layoutSnapshot)
    elseif layoutSnapshot then
        RestoreLayout(layoutSnapshot)
    end
    layoutApplied = enabled
end

-- ---------------------------------------------------------------------------
-- 图标搜索
-- ---------------------------------------------------------------------------

-- 图标名称索引：icon -> { 小写名称... }，数据变化后首次搜索时重建。
local iconNames = {}
local iconNamesDirty = true

local function AddIconName(icon, name)
    if icon == nil or type(name) ~= "string" or name == "" then return end
    local lowered = string.lower(name)
    local names = iconNames[icon]
    if not names then
        iconNames[icon] = { lowered }
        return
    end
    for _, existing in ipairs(names) do
        if existing == lowered then return end
    end
    names[#names + 1] = lowered
end

local function IndexSpellBookNames()
    if not C_SpellBook or not Enum or not Enum.SpellBookSpellBank then return end
    if not C_SpellBook.GetNumSpellBookSkillLines or not C_SpellBook.GetSpellBookSkillLineInfo then return end
    local ok, lineCount = pcall(C_SpellBook.GetNumSpellBookSkillLines)
    if not ok or type(lineCount) ~= "number" then return end
    for line = 1, lineCount do
        local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
        for index = 1, (info and info.numSpellBookItems or 0) do
            local slot = info.itemIndexOffset + index
            local icon = C_SpellBook.GetSpellBookItemTexture(slot, Enum.SpellBookSpellBank.Player)
            local name, subName = C_SpellBook.GetSpellBookItemName(slot, Enum.SpellBookSpellBank.Player)
            AddIconName(icon, name)
            AddIconName(icon, subName)
        end
    end
end

local function ForEachEquipmentSet(callback)
    if not C_EquipmentSet or not C_EquipmentSet.GetEquipmentSetIDs or not C_EquipmentSet.GetEquipmentSetInfo then return end
    local ok, setIDs = pcall(C_EquipmentSet.GetEquipmentSetIDs)
    if not ok or type(setIDs) ~= "table" then return end
    for _, setID in ipairs(setIDs) do
        local info = { pcall(C_EquipmentSet.GetEquipmentSetInfo, setID) }
        if info[1] and type(info[2]) == "string" and info[3] then
            callback(info[2], info[3])
        end
    end
end

local function RebuildIconNames()
    if not iconNamesDirty then return end
    iconNames = {}
    IndexSpellBookNames()
    ForEachEquipmentSet(function(name, icon)
        AddIconName(icon, name)
    end)
    iconNamesDirty = false
end

local function IconMatches(icon, query, numericQuery)
    if icon == nil then return false end
    if numericQuery and string.find(tostring(icon), query, 1, true) then
        return true
    end
    for _, name in ipairs(iconNames[icon] or {}) do
        if string.find(name, query, 1, true) then return true end
    end
    if type(icon) == "string" then
        local lowered = string.lower(icon)
        if string.find(lowered, query, 1, true) then return true end
        -- 只按文件名（不含路径）再对一次，方便输入 "inv_sword" 这类片段
        local filename = string.match(lowered, "([^\\/]*)$")
        if filename ~= "" and string.find(filename, query, 1, true) then return true end
        if numericQuery and GetFileIDFromPath then
            local ok, fileID = pcall(GetFileIDFromPath, icon)
            if ok and type(fileID) == "number" and string.find(tostring(fileID), query, 1, true) then
                return true
            end
        end
    end
    return false
end

local function CollectMatchingIcons(popup, query)
    local numericQuery = tonumber(query)
    local results, seen = {}, {}
    local function Add(icon)
        if icon == nil or seen[icon] then return end
        seen[icon] = true
        results[#results + 1] = icon
    end

    local provider = popup.iconDataProvider
    for index = 1, provider:GetNumIcons() do
        local icon = provider:GetIconByIndex(index)
        if IconMatches(icon, query, numericQuery) then Add(icon) end
    end

    -- 数字查询把图标 ID 本身和对应法术图标也列为候选
    if numericQuery then
        Add(numericQuery)
        if C_Spell and C_Spell.GetSpellTexture then
            local ok, icon = pcall(C_Spell.GetSpellTexture, numericQuery)
            if ok and icon then Add(icon) end
        end
    end

    -- 套装图标不在暴雪数据源里，名称命中时直接注入结果
    ForEachEquipmentSet(function(name, icon)
        if string.find(string.lower(name), query, 1, true) then Add(icon) end
    end)

    return results
end

-- 这里只操作图标弹窗的列表。未搜索时保留暴雪创建的回调，清空时只
-- 撤销自己仍在使用的过滤结果，避免覆盖原生 Update 刚换上的数据源。
local function RefreshIconList(popup)
    if not popupOpen or InCombatLockdown() or not iconSearch or not popup then return end
    local selector = popup.IconSelector
    if not selector then return end
    if iconFilter and selector.getSelectionByIndex ~= iconFilter.getIcon then
        iconFilter = nil
    end

    local enabled = IsEnabled()
    iconSearch:SetShown(enabled)
    local query = enabled and Trim(iconSearch:GetText()) or ""
    if query == "" or not popup.iconDataProvider then
        if iconFilter then
            local original = iconFilter
            iconFilter = nil
            selector:SetSelectionsDataProvider(original.getSelectionByIndex, original.getNumSelections)
        end
        return
    end

    if not iconFilter then
        if not selector.getSelectionByIndex or not selector.getNumSelections then return end
        iconFilter = {
            getSelectionByIndex = selector.getSelectionByIndex,
            getNumSelections = selector.getNumSelections,
        }
    end
    RebuildIconNames()
    local icons = CollectMatchingIcons(popup, query)
    iconFilter.getIcon = function(index) return icons[index] end
    -- SetSelectionsDataProvider 内部已经调用 UpdateSelections。
    selector:SetSelectionsDataProvider(iconFilter.getIcon, function() return #icons end)
end

local function EnsureIconSearch(popup)
    if iconSearch then return iconSearch end
    local borderBox = popup.BorderBox
    if not borderBox then return nil end

    local search = CreateFrame("EditBox", nil, borderBox, "SearchBoxTemplate")
    search:SetSize(200, 20)
    search:SetPoint("TOPLEFT", borderBox, "TOPLEFT", 29, -66)
    search:SetAutoFocus(false)
    if search.Instructions then search.Instructions:SetText(L("Search spells, items, and gear sets")) end
    -- HookScript 追加在 SearchBoxTemplate 自身的脚本之后：占位文字由模板
    -- 脚本维护（含 Esc 清空），这里只负责按新内容重刷图标列表。
    search:HookScript("OnTextChanged", function() RefreshIconList(popup) end)
    iconSearch = search
    return search
end

-- ---------------------------------------------------------------------------
-- 挂载与开关
-- ---------------------------------------------------------------------------

local function InstallHooks()
    if InCombatLockdown() then return end
    if hooksInstalled or not MacroFrame or not MacroPopupFrame then return end
    hooksInstalled = true

    MacroFrame:HookScript("OnHide", ApplyLiveLayout)

    MacroPopupFrame:HookScript("OnShow", function(popup)
        if InCombatLockdown() then return end
        local search = IsEnabled() and EnsureIconSearch(popup)
        if search then search:SetText("") end
        popupOpen = true
        RefreshIconList(popup)
    end)
    MacroPopupFrame:HookScript("OnHide", function()
        popupOpen = false
        iconFilter = nil
        if iconSearch then iconSearch:Hide() end
    end)
    -- 弹窗每次重建图标列表后重新套用过滤；类型下拉（全部/法术/物品）会
    -- 更换数据源内容，也一并重刷。
    if type(MacroPopupFrame.Update) == "function" then
        hooksecurefunc(MacroPopupFrame, "Update", RefreshIconList)
    end
    if type(MacroPopupFrame.SetIconFilter) == "function" then
        hooksecurefunc(MacroPopupFrame, "SetIconFilter", RefreshIconList)
    end
end

local function ApplySettings()
    if IsEnabled() then
        -- 登录或运行中启用时只尝试一次。载入会同步触发 ADDON_LOADED，
        -- 因此先置标志。失败时仍可等玩家用原生入口载入，不主动打开窗口。
        if not MacroFrame and not preloadAttempted and not InCombatLockdown()
            and ns.Compat and ns.Compat.LoadAddOn then
            WatchMacroCreation()
            preloadAttempted = true
            ns.Compat.LoadAddOn("Blizzard_MacroUI")
        end
        InstallHooks()
    end
    ApplyLiveLayout()
    RefreshIconList(MacroPopupFrame)
end

OnEvent = function(event, name)
    if event == "ADDON_LOADED" then
        -- ADDON_LOADED 时 OnLoad 已完成，在第一次打开前调整隐藏窗口。
        if name == "Blizzard_MacroUI" then
            InstallHooks()
            ApplyLiveLayout()
        end
    elseif event == "PLAYER_LOGIN" then
        InstallHooks()
        ApplyLiveLayout()
    elseif event == "SPELLS_CHANGED" or event == "PLAYER_LEVEL_UP"
        or event == "PLAYER_EQUIPMENT_CHANGED" or event == "EQUIPMENT_SETS_CHANGED" then
        -- The cached icon/name index is only invalidated by data that can
        -- actually change its source lists, not by every macro popup opening.
        iconNamesDirty = true
        RefreshIconList(MacroPopupFrame)
    elseif event == "PLAYER_REGEN_ENABLED" and (layoutPending or gridPending) then
        if gridPending then
            gridPending = nil
            if gridBox then PositionMacroButtons(gridBox) end
        end
        ApplySettings()
    end
end

ns.RegisterModule(KEY, {
    titleKey = "Macro UI Enhancement",
    descKey = "Show 10 macros per row, expand the editor, and search icons by spell, item, or gear set. Reload to change the layout after opening Macros.",
    categoryToggleOnly = true,
    defaults = ns.GetModuleDefaults(KEY),
    OnEnable = function()
        -- Re-enabling after a time with no event subscription must rebuild from
        -- the current spellbook instead of keeping the old cache.
        iconNamesDirty = true
        if ns.RegisterModuleEvents then
            ns.RegisterModuleEvents(KEY, { "ADDON_LOADED", "PLAYER_LOGIN",
                "SPELLS_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_EQUIPMENT_CHANGED",
                "EQUIPMENT_SETS_CHANGED" }, OnEvent)
        end
        ApplySettings()
    end,
    OnDisable = function()
        if ns.UnregisterModuleEvents then
            ns.UnregisterModuleEvents(KEY, { "ADDON_LOADED", "PLAYER_LOGIN",
                "SPELLS_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_EQUIPMENT_CHANGED",
                "EQUIPMENT_SETS_CHANGED" })
        end
        ApplySettings()
    end,
    ApplySettings = ApplySettings,
})

-- 同时覆盖其他群飞轩功能先加载宏窗口，以及本模块主动预载两种顺序。
WatchMacroCreation()

end)
