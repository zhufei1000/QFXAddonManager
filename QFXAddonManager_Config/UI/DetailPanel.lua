local QFXAM = _G.QFXAddonManager
local UI = QFXAM.UI
local L = QFXAM.L

local function GetPrimaryName(item)
    if not item then return nil end
    if item.type == "module" then return item.primary or (item.children and item.children[1]) end
    if item.type == "group" then return item.primary or (item.children and item.children[1]) end
    if item.type == "singleBundle" then return item.primary or item.name end
    if item.type == "singleAddon" then return item.name end
    return item.name
end

local function GetItemNote(item, primaryInfo)
    local primary = GetPrimaryName(item)
    local summary = UI.GetCurseForgeSummary and UI.GetCurseForgeSummary(item, primary)
    if summary then return UI.WithoutInlineIcons(summary) end
    local description = item and QFXAM.Registry.GetDescription(primary)
    local note = item and (item.notes or (primaryInfo and primaryInfo.notes)) or ""
    if description and description ~= "" then note = description end
    note = UI.WithoutInlineIcons(note)
    if note and note ~= "" then return note end
    if item and item.type == "module" then
        return string.format("%s · %d", L.MODULE or "Module", item.installed or 0)
    elseif item and item.type == "group" then
        return string.format("%s · %d", L.GROUP or "Group", item.installed or 0)
    elseif item and item.type == "singleBundle" then
        if (item.installed or 0) > 1 then
            return string.format("%s：%d    %s：%d", L.TOTAL or "Total", item.installed or 0, L.LOADED or "Loaded", item.loadedCount or 0)
        end
        return UI.WithoutInlineIcons(item.name or "")
    elseif item and item.type == "single" then
        return note
    elseif item and item.type == "singleAddon" then
        return UI.WithoutInlineIcons(item.name or "")
    end
    return ""
end

-- Only detach disposable rows. Cached mode pages must keep the scroll parent
-- for clipping, inherited scale and visibility even while another page is open.
local function ClearFactoryContent(panel, categoryHost)
    local content = panel.factoryContent
    if not content or not content.GetChildren then return end
    local keep = {}
    if categoryHost then keep[categoryHost] = true end
    if panel.childCards then keep[panel.childCards] = true end
    for _, state in pairs(panel.modePages or {}) do
        keep[state.frame] = true
    end
    for _, child in ipairs({ content:GetChildren() }) do
        child:Hide()
        if not keep[child] then
            if not pcall(child.SetParent, child, nil) and UIParent then
                pcall(child.SetParent, child, UIParent)
            end
        end
    end
end
UI.ClearFactoryContent = ClearFactoryContent

local function GetItemChildren(item, children, seen, stamp)
    children = children or {}
    for index = #children, 1, -1 do children[index] = nil end
    if item and item.missing then return children end
    local primary = GetPrimaryName(item)
    local cache = QFXAM.Cache
    local family = primary and cache.addonFamilies and cache.addonFamilies[primary]
    seen, stamp = seen or {}, stamp or true
    for _, child in ipairs(family or (item and item.children) or {}) do
        local info = type(child) == "table" and child or cache.addons[child] or cache.addons[string.lower(child)]
        local name = info and info.name
        if name and name ~= primary and seen[name] ~= stamp then
            seen[name] = stamp
            -- Implementation/data sub-packages (adapter technical registration,
            -- libraries, manager/Blizzard children) stay merged into the parent
            -- card: no card and no manual power, so a settings host such as
            -- QFXSkillAlerts_Config can never be switched off from here.
            if info.technical ~= true then children[#children + 1] = info end
        end
    end
    return children
end

local function ChildStatus(info)
    return (info.enabled and L.ENABLED or L.DISABLED) .. " · " .. (info.loaded and L.LOADED or L.NOT_LOADED)
end

local function AppendChildCards(panel, y, W)
    if #panel.detailChildren == 0 then return y end
    local _, headerHeight = W:SectionHeader(panel.factoryContent, L.CHILDREN, y)
    y = y - headerHeight
    if not panel.childCards then
        local holder, _, api = W:ListRows(panel.factoryContent, y, {
            rowH = 44,
            items = function() return panel.detailChildren end,
            rowBuilder = function(row)
                local function Current() return row._item end
                local function Parent() return GetPrimaryName(QFXAM.GetSelectedItem()) end
                row.tile = W:AddonButtons(row, 0, {
                    type = "addonToggle", text = "", motion = true,
                    getText = function() return UI.GetItemTitle(Current()) end,
                    getSubText = function() return Current() and ChildStatus(Current()) or "" end,
                    getIcon = function()
                        local info = Current()
                        if not info then return nil end
                        local icon = QFXAM.GetLocalAddonIcon(info.icon)
                        if icon then return icon, nil, info.iconCoords end
                        return UI.DEFAULT_ADDON_ICON
                    end,
                    getValue = function() return Current() and Current().enabled or false end,
                    getLoaded = function() return Current() and Current().loaded or false end,
                    setValue = function(on)
                        local info = Current()
                        if info and QFXAM.SetChildAddonEnabled then QFXAM.SetChildAddonEnabled(Parent(), info.name, on) end
                    end,
                    enableText = L.ENABLE_ADDON, disableText = L.DISABLE_ADDON,
                    disabled = function() return not Current() or not panel.childPowerTargets[Current().name] end,
                    tooltip = function()
                        local info = Current()
                        if not info then return "" end
                        local text = table.concat({ info.name, ChildStatus(info), info.version or "", info.notes or "" }, "\n")
                        return UI.WithoutInlineIcons(text)
                    end,
                }, nil, { height = 40, columns = 1 })
                row.tile:SetColumns(1)
                row.tile:ClearAllPoints()
                row.tile:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
            end,
            rowUpdate = function(row)
                row:SetWidth(W.ContentWidth(panel.factoryContent))
                row.tile:SetWidth(row:GetWidth())
                local region = row.tile._leftRegion
                region._addonRefresh()
                region._setAddonHover(region._hover or false)
            end,
        })
        panel.childCards, panel.childCardsAPI = holder, api
    else
        panel.childCardsAPI:Render()
    end
    panel.childCards:ClearAllPoints()
    panel.childCards:SetPoint("TOPLEFT", panel.factoryContent, "TOPLEFT", W.Theme.pad, y)
    panel.childCards:SetWidth(W.ContentWidth(panel.factoryContent))
    panel.childCards:Show()
    W:RegisterRefresh(function()
        panel.childCardsAPI:Render()
        panel.childCards:SetWidth(W.ContentWidth(panel.factoryContent))
    end)
    return y - panel.childCards:GetHeight()
end

function UI.AppendSearchKeywords(content, y, item, W)
    if not item then return y end
    local _, h = W:SectionHeader(content, L.CUSTOM_SEARCH_KEYWORDS, y)
    y = y - h
    local _, inputH = W:DualRow(content, y, {
        type = "input", text = "", width = 210, tooltip = L.CUSTOM_SEARCH_KEYWORDS_TIP,
        getValue = function() return QFXAM.GetSearchKeywords(item) end,
        setValue = function(text)
            QFXAM.SetSearchKeywords(item, text)
            UI.Refresh()
        end,
    })
    return y - inputH
end

-- Reuse a single guide and its artwork across command editors.
local function CreateCommandHint(panel, region, height, W)
    local T, S = W.Theme, W:Tokens()
    local hint = CreateFrame("Frame", nil, region)
    hint:Hide()
    local function Text(parent, text, size, color, inset, y)
        local label = W.Font(parent, size, color[1], color[2], color[3])
        label:SetPoint("LEFT", parent, "LEFT", inset, y)
        label:SetPoint("RIGHT", parent, "RIGHT", -T.labelGap, y)
        label:SetJustifyH("LEFT")
        label:SetWordWrap(false)
        label:SetText(text)
        return label
    end
    local inset = height + 2
    hint.title = Text(hint, L.ADDON_OPTIONS_COMMAND_TITLE, T.sectionSize, S.warmAccentHi, inset, 11)
    hint.caption = Text(hint, L.ADDON_OPTIONS_COMMAND_HINT, T.noteSize, S.text, inset, -10)
    local field = CreateFrame("Frame", nil, hint)
    field:EnableMouse(false)
    W:Perimeter(field, { warm = S.warmAccentHi, warmEndRatio = 0.75 })
    hint.example = Text(field, L.ADDON_OPTIONS_COMMAND_EXAMPLE, T.noteSize, S.sectionText, T.labelGap, 0)
    hint.field = field

    local quill = W.NoSnap(hint:CreateTexture(nil, "ARTWORK", nil, 1))
    quill:SetTexture(UI.MEDIA_PATH .. "command-quill.blp", "CLAMP", "CLAMP", "TRILINEAR")
    quill:SetSize(height, height)
    quill:SetPoint("BOTTOMLEFT", hint, "BOTTOMLEFT", 5, -1)
    if UI.Animations then UI.Animations:BindQuill(panel, hint, field, quill) end
    hint:EnableMouse(true)
    W.AttachTooltip(hint, L.ADDON_OPTIONS_COMMAND, L.ADDON_OPTIONS_COMMAND_TIP)
    local function Tint(color) W:AnimateColor(hint.title, color, "text", hint) end
    hint:HookScript("OnEnter", function() Tint(S.text) end)
    hint:HookScript("OnLeave", function() Tint(S.warmAccentHi) end)
    hint:SetScript("OnMouseDown", function(self, button)
        if button == "LeftButton" and not W:InCombatLocked() then
            GameTooltip:Hide()
            self.box:SetFocus()
        end
    end)
    function hint:Present(box, input)
        self.box = box
        self.endOffset = input:GetHeight() - select(5, input:GetPoint(1))
        self:ClearAllPoints()
        field:ClearAllPoints()
        if self:GetParent() ~= box:GetParent() then self:SetParent(box:GetParent()) end
        self:SetFrameLevel(box:GetFrameLevel() + 6)
        self:SetPoint("TOPLEFT", self:GetParent(), "TOPLEFT", T.sidePad, 0)
        self:SetPoint("BOTTOMRIGHT", box, "TOPRIGHT", 0, 0)
        field:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
        field:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
        Tint(S.warmAccentHi)
        self:Show()
    end
    return hint
end

local function BindCommandHint(panel, input, W)
    local T, region = W.Theme, input._leftRegion
    local box, label = region._control, region._label
    -- Reserve the same space while editing so the cursor and buttons stay put.
    local header = T.rowH + T.controlH + T.labelGap / 2
    input:SetHeight(header + T.rowH)
    label:SetHeight(header)
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", region, "TOPLEFT", T.sidePad, -header)
    box:SetPoint("TOPRIGHT", region, "TOPRIGHT", -T.rightPad, -header)
    box:SetHeight(T.rowH - 6)
    -- The factory's single-column row has one background wash. Let the
    -- guide sit directly on the panel, restoring the wash for the editor.
    local wash = input:GetRegions()
    local function Hide()
        local hint = panel.commandHint
        if hint and hint.box == box then hint:Hide() end
        label:Show()
        if wash then wash:Show() end
    end
    local function Refresh()
        if not box:IsVisible() or box:HasFocus() or box:GetText() ~= "" or W:InCombatLocked() then
            Hide()
            return
        end
        local hint = panel.commandHint
        if hint and hint.box == box and hint:IsShown() then return end
        if not hint then
            hint = CreateCommandHint(panel, region, header, W)
            panel.commandHint = hint
        end
        label:Hide()
        if wash then wash:Hide() end
        hint:Present(box, input)
    end
    box:HookScript("OnEditFocusGained", Hide)
    box:HookScript("OnEditFocusLost", Refresh)
    box:HookScript("OnHide", Hide)
    box:HookScript("OnShow", Refresh)
    W:RegisterRefresh(Refresh)
    Refresh()
    return input:GetHeight()
end

local function BuildFactoryDetail(panel, item, W)
    local content = panel.factoryContent
    if not content then return end
    local primary = GetPrimaryName(item)
    local info = item and (item.source or (primary and QFXAM.Cache.addons[primary]) or item)
    local openOptions = item and not item.missing and QFXAM.Registry.GetOpenOptions(primary or item.name)
    local canEditCommand = item and item.adapted == false and not item.missing
        and QFXAM.CanSetAddonOptionsCommand(primary)
    local presetName = primary or (item and item.name)
    local presetStatus = presetName and QFXAM.Presets and QFXAM.Presets.GetStatus(presetName) or nil
    local hasPreset = not (item and item.missing) and presetStatus ~= nil and presetStatus.hasContent == true
    local children = panel.detailChildren
    if not children then children = {}; panel.detailChildren = children end
    local seen = panel.detailSeen
    if not seen then seen = {}; panel.detailSeen = seen end
    local seenStamp = (tonumber(panel.detailSeenStamp) or 0) + 1
    panel.detailSeenStamp = seenStamp
    GetItemChildren(item, children, seen, seenStamp)
    local manualOptionsOnly = UI.IsUnadaptedCard(item)
    -- Measure into a reusable work list, then compare with the last committed
    -- list. Only a genuinely changed page is allowed through to a full rebuild.
    local previousSnapshot = panel.detailSnapshot
    local snapshot = panel.detailSnapshotBuffer
    if not snapshot then snapshot = {}; panel.detailSnapshotBuffer = snapshot end
    for index = #snapshot, 1, -1 do snapshot[index] = nil end
    if item then
        snapshot[#snapshot + 1] = item.type or false
        snapshot[#snapshot + 1] = item.key or item.name or false
        snapshot[#snapshot + 1] = primary or false
        snapshot[#snapshot + 1] = item.protected and true or false
        snapshot[#snapshot + 1] = manualOptionsOnly
        snapshot[#snapshot + 1] = openOptions or false
        snapshot[#snapshot + 1] = canEditCommand or false
        snapshot[#snapshot + 1] = GetItemNote(item, info)
        snapshot[#snapshot + 1] = item.category or false
        snapshot[#snapshot + 1] = (info and info.version) or item.version or false
        snapshot[#snapshot + 1] = (info and info.author) or item.author or false
        snapshot[#snapshot + 1] = item.installed or 0
        snapshot[#snapshot + 1] = item.type == "single" and (item.loadedCount or 0) or false
        snapshot[#snapshot + 1] = QFXAM.GetSearchKeywords(item)
        snapshot[#snapshot + 1] = hasPreset or false
        snapshot[#snapshot + 1] = item.missing or false
        snapshot[#snapshot + 1] = item.downloadURL or false
        snapshot[#snapshot + 1] = item.companionNote or false
        snapshot[#snapshot + 1] = item.companionURL or false
    else
        snapshot[1] = false
    end
    for _, child in ipairs(children) do
        snapshot[#snapshot + 1] = child.name
        snapshot[#snapshot + 1] = UI.GetItemTitle(child)
        snapshot[#snapshot + 1] = child.version or false
        snapshot[#snapshot + 1] = child.notes or false
        snapshot[#snapshot + 1] = child.icon or false
        snapshot[#snapshot + 1] = child.iconCoords or false
    end
    local same = previousSnapshot and #previousSnapshot == #snapshot
    if same then
        for i = 1, #snapshot do
            if previousSnapshot[i] ~= snapshot[i] then same = false; break end
        end
    end
    if same then
        W:Refresh(content)
        return
    end
    -- This walks every installed addon (dependency + protection graph). It is
    -- only needed when the child card list is actually rebuilt, not on every
    -- search/combat/refresh pass with the same selection.
    panel.childPowerTargets = #panel.detailChildren > 0 and QFXAM.GetChildAddonPowerTargets
        and QFXAM.GetChildAddonPowerTargets(primary) or {}
    panel.detailSnapshot, panel.detailSnapshotBuffer = snapshot, previousSnapshot
    ClearFactoryContent(panel)
    -- The toolbox category host belongs to the previous (toolbox) page and is
    -- not in the keep set; drop the field so returning to Tools rebuilds it
    -- instead of reusing an unparented frame.
    panel.toolboxCategoryHost, panel.toolboxCategoryNav = nil, nil
    W:BeginPage(content)
    W:ResetRows(content)
    local y = -W.Theme.pad

    local row, h = W:SectionHeader(content, L.SETTINGS or "Settings", y)
    y = y - h

    if not item then
        y = W:Note(content, y, L.NO_SELECTION or "Select an addon from the list.")
    else
        local primary = GetPrimaryName(item)
        local primaryInfo = primary and QFXAM.Cache.addons[primary]
        local openName = primary or item.name
        local combatTip = L.COMBAT_LOCKED_TIP or "Unavailable in combat."

        -- Card actions: Open Options for cards with an entry, Restore Defaults
        -- for adapted addons with a declared preset.
        local buttons = {}
        local commandBox, commandValid
        if canEditCommand then
            local input, inputHeight = W:DualRow(content, y, {
                type = "input", layout = "stacked", text = L.ADDON_OPTIONS_COMMAND,
                tooltip = L.ADDON_OPTIONS_COMMAND_TIP,
                getValue = function() return QFXAM.GetAddonOptionsCommand(openName) or "" end,
                setValue = function(text)
                    commandValid = QFXAM.SetAddonOptionsCommand(openName, text)
                    if not commandValid then QFXAM.Print(L.ADDON_OPTIONS_COMMAND_INVALID) end
                    W:Refresh(content)
                end,
            })
            commandBox = input._leftRegion._control
            if commandBox.SetMaxLetters then commandBox:SetMaxLetters(255) end
            if not openOptions then inputHeight = BindCommandHint(panel, input, W) end
            y = y - inputHeight
        end
        if item.missing then
            y = W:Note(content, y, L.NOT_INSTALLED_TIP)
            if item.downloadURL then
                y = W:Note(content, y, L.DOWNLOAD_ADDON .. ":\n" .. item.downloadURL)
                buttons[#buttons + 1] = {
                    text = L.COPY_DOWNLOAD_LINK, width = 210, tooltip = item.downloadURL,
                    onClick = function()
                        UI.ShowCopyDialog(item.downloadURL, { title = L.DOWNLOAD_ADDON, hint = L.ADDON_DOWNLOAD_HINT })
                    end,
                }
            end
            if item.companionNote then y = W:Note(content, y, UI.WithoutInlineIcons(item.companionNote)) end
            if item.companionURL then y = W:Note(content, y, item.companionURL) end
        end
        if openOptions or canEditCommand then
            buttons[#buttons + 1] = {
                text = L.OPEN_OPTIONS or "Open Options",
                width = UI.OPEN_OPTIONS_WIDTH,
                onClick = function()
                    if commandBox and commandBox:HasFocus() then
                        commandBox:ClearFocus()
                        if not commandValid then return end
                    end
                    local cur = QFXAM.GetSelectedItem()
                    local name = GetPrimaryName(cur)
                    if canEditCommand and not openOptions and not QFXAM.GetAddonOptionsCommand(name) then
                        QFXAM.Print(L.ADDON_OPTIONS_COMMAND_REQUIRED)
                        return
                    end
                    if name then UI.OpenSettingsFromManager(name) end
                end,
            }
        end
        if hasPreset then
            buttons[#buttons + 1] = {
                text = L.PRESET_RESTORE or "Restore Defaults",
                width = 110,
                tooltip = L.PRESET_RESTORE_TIP,
                onClick = function()
                    local cur = QFXAM.GetSelectedItem()
                    local name = GetPrimaryName(cur)
                    if not (name and QFXAM.Presets and QFXAM.Presets.CanApply(name)) then return end
                    local title = UI.WithoutInlineIcons(cur.title or name)
                    W:Confirm({
                        title = L.PRESET_RESTORE or "Restore Defaults",
                        text = string.format(L.PRESET_RESTORE_CONFIRM or "Replace %s settings with the preset values?", title),
                        acceptText = L.PRESET_RESTORE or "Restore Defaults",
                        cancelText = L.CANCEL or "Cancel",
                        danger = true,
                        onAccept = function()
                            local ok = QFXAM.Presets.Restore(name)
                            if ok then
                                QFXAM.Print(string.format(L.PRESET_RESTORED or "%s defaults restored", title))
                                if UI.toolboxSettingsKey then UI.RefreshToolboxSettings() end
                                UI.RefreshDetail()
                            end
                        end,
                    })
                end,
                disabled = function()
                    local cur = QFXAM.GetSelectedItem()
                    local name = GetPrimaryName(cur)
                    return not (name and QFXAM.Presets and QFXAM.Presets.CanApply(name))
                end,
                disabledTooltip = L.PRESET_NOT_LOADED,
            }
        end
        if #buttons > 0 then
            row, h = W:DualRow(content, y, {
                type = "buttonRow",
                blockInCombat = true,
                combatTooltip = combatTip,
                buttons = buttons,
            }, nil)
            if openOptions or canEditCommand then
                UI.BindOpenOptionsAttention(row, function()
                    return openOptions or QFXAM.GetAddonOptionsCommand(openName)
                end)
            end
            y = y - h
        end

        if item.missing and item.companionURL then
            row, h = W:DualRow(content, y, { type = "buttonRow", buttons = {{
                text = L.COPY_COMPANION_LINK, width = 210, tooltip = item.companionURL,
                onClick = function()
                    UI.ShowCopyDialog(item.companionURL, { title = L.DOWNLOAD_ADDON, hint = L.ADDON_DOWNLOAD_HINT })
                end,
            }} })
            y = y - h
        end

        if QFXAM.CanAssignAddonCategory and QFXAM.CanAssignAddonCategory(item) then
            local default = item.adapted and "default" or "single"
            local tip = item.adapted and L.ASSIGN_CATEGORY_ADAPTED_TIP or L.ASSIGN_CATEGORY_TIP
            local values, order = { [default] = item.adapted and L.ASSIGN_CATEGORY_DEFAULT or L.ASSIGN_CATEGORY_NONE }, { default }
            for _, category in ipairs(QFXAM.Categories) do
                if category.key ~= "all" and category.key ~= "toolbox" and not category.navOnly then
                    values[category.key] = category.text
                    order[#order + 1] = category.key
                end
            end
            row, h = W:DualRow(content, y, { type = "label", text = L.ASSIGN_CATEGORY, tooltip = tip })
            y = y - h
            local width = math.max(1, W.ContentWidth(content) - W.Theme.sidePad - W.Theme.rightPad)
            row, h = W:DualRow(content, y, {
                type = "dropdown", text = "", tooltip = tip,
                width = width, menuWidth = math.max(170, width), values = values, order = order,
                getValue = function() return QFXAM.GetAddonCategoryOverride(primary) or default end,
                setValue = function(key)
                    if QFXAM.SetAddonCategoryOverride(item, key) then UI.Refresh() end
                end,
            })
            y = y - h
        end

        y = AppendChildCards(panel, y, W)

        row, h = W:SectionHeader(content, L.NOTES or "Notes", y)
        y = y - h
        local note = GetItemNote(item, primaryInfo or item.source)
        if note ~= "" then y = W:Note(content, y, note) end

        row, h = W:SectionHeader(content, L.PLUGIN_INFO or "Plugin Info", y)
        y = y - h
        local sourceInfo = item.source or primaryInfo
        local fileText = item.name or item.key or ""
        if item.type == "module" or item.type == "group" then fileText = primary or item.key or "" end
        if item.type == "single" then fileText = L.SINGLE_ADDONS or "Unadapted AddOns" end
        if item.type == "singleBundle" then fileText = primary or item.name or "" end
        local versionText = (item.type == "single")
            and string.format("%s：%d    %s：%d", L.TOTAL or "Total", item.installed or 0, L.LOADED or "Loaded", item.loadedCount or 0)
            or ((sourceInfo and sourceInfo.version) or item.version or "-")
        local authorText = (item.type == "single") and "-" or ((sourceInfo and sourceInfo.author) or item.author or "-")
        fileText = UI.WithoutInlineIcons(fileText)
        versionText = UI.WithoutInlineIcons(versionText)
        authorText = UI.WithoutInlineIcons(authorText)

        if item.missing then
            row, h = W:StatusRow(content, y, { label = L.INSTALLATION_STATUS,
                getText = function() return L.NOT_INSTALLED end, color = W:Tokens().danger })
            y = y - h
        end
        row, h = W:StatusRow(content, y, { label = L.FILE_NAME or "Folder", getText = function() return fileText end })
        y = y - h
        row, h = W:StatusRow(content, y, { label = L.AUTHOR or "Author", getText = function() return authorText end })
        y = y - h
        row, h = W:StatusRow(content, y, { label = L.VERSION or "Version", getText = function() return versionText end })
        y = y - h
        row, h = W:StatusRow(content, y, { label = L.CATEGORY or "Category", getText = function()
            return QFXAM.GetCategoryText(item.category or "other")
        end })
        y = y - h
    end

    y = UI.AppendSearchKeywords(content, y, item, W)
    W:EndPage()
    if panel.factoryPage and panel.factoryPage.SetContentHeight then
        panel.factoryPage:SetContentHeight(-y + W.Theme.pad)
    end
end

function UI.CreateDetailPanel(parent)
    local panel = UI.CreatePanel(parent)
    panel:SetSize(304, 516) -- ui-lint: allow qfx/hardcoded-size -- fixed main-window column contract

    panel.title = UI.CreateFont(panel, "GameFontNormalLarge", "")
    panel.title:SetPoint("TOPLEFT", 16, -14)
    -- Keep room for the copy glyph that follows the visible name text.
    panel.title:SetWidth(panel:GetWidth() - 32 - 24)
    if panel.title.SetWordWrap then panel.title:SetWordWrap(false) end
    UI.SetFontColor(panel.title, "gold")

    local W = UI.GetWidgets and UI.GetWidgets() or nil
    if W and type(W.ScrollPage) == "function" and type(W.SectionHeader) == "function" then
        if type(W.IconButton) == "function" then
            panel.copyButton = W:IconButton(panel, {
                texture = UI.MEDIA_PATH .. "addon-copy.blp",
                size = 15,
                tooltip = L.COPY_NAME,
                onClick = function() UI.CopyDetailName() end,
            })
            -- The truncation-hover frame (UI.SetLabelText) spans the whole label
            -- width, so the glyph must sit above it to stay clickable.
            panel.copyButton:SetFrameLevel(panel:GetFrameLevel() + 2)
            panel.copyButton:Hide()
        end
        local host = CreateFrame("Frame", nil, panel)
        host:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -44)
        host:SetSize(panel:GetWidth() - 24, panel:GetHeight() - 56)
        local page = W:ScrollPage(host, { reserveBar = true, width = host:GetWidth(), height = host:GetHeight(),
            point = "TOPLEFT", relPoint = "TOPLEFT", x = 0, y = 0 })
        panel.factoryHost = host
        panel.factoryPage = page
        panel.factoryContent = page.content
        panel.isFactory = true
        UI.detailPanel = panel
        return panel
    end

    UI.detailPanel = panel
    return panel
end

-- Places the copy glyph right after the visible (possibly ellipsized) title
-- text; hidden while no addon/module is selected. The host owns when this is
-- called (selection, refresh) so the icon never drifts from the title.
function UI.UpdateDetailCopyButton(panel, item)
    panel = panel or UI.detailPanel
    if not (panel and panel.copyButton) then return end
    local title = panel.title
    local text = item and title and (title._fullText or title:GetText()) or ""
    if not text or text == "" then
        panel.copyButton:Hide()
        return
    end
    local width = title:GetStringWidth() or 0
    local maxWidth = title:GetWidth()
    if maxWidth and maxWidth > 0 and width > maxWidth then width = maxWidth end
    panel.copyButton:ClearAllPoints()
    panel.copyButton:SetPoint("LEFT", title, "LEFT", width + 6, 0)
    panel.copyButton:Show()
end

function UI.CopyDetailName()
    local panel = UI.detailPanel
    local item = QFXAM.GetSelectedItem()
    if not panel or not item then return end
    local text = item.titleEN
    if item.type == "toolboxFeature" then
        text = UI.GetItemTitle(item)
    elseif not text or text == "" then
        text = GetPrimaryName(item) or item.name
    end
    text = UI.WithoutInlineIcons(text)
    if not text or text == "" then return end
    local ok, mode = UI.CopyText(text)
    if ok and mode == "clipboard" and panel.copyButton and panel.copyButton._icon then
        local W = UI.GetWidgets()
        local good = W and W:Tokens().good
        if good then
            panel.copyButton._icon:SetVertexColor(good[1], good[2], good[3], good[4] or 1)
            if C_Timer and C_Timer.After then
                C_Timer.After(0.9, function()
                    if panel.copyButton and panel.copyButton._icon then
                        panel.copyButton._icon:SetVertexColor(1, 1, 1, 1) -- ui-lint: allow qfx/hardcoded-colour -- restore untinted artwork
                    end
                end)
            end
        end
    end
end

function UI.RefreshDetail()
    local panel = UI.detailPanel
    if not panel then return end
    if UI.selectedModeSettings and UI.RefreshModeMapDetail then return UI.RefreshModeMapDetail() end
    if UI.IsToolboxDetail and UI.IsToolboxDetail() then return UI.RefreshToolboxDetail() end
    UI.toolboxAutoKey = nil
    if UI.LayoutToolboxDetail then UI.LayoutToolboxDetail() end
    local item = QFXAM.GetSelectedItem()
    if UI.RefreshExternalSettings then UI.RefreshExternalSettings(item) end
    if panel.isFactory then
        local W = UI.GetWidgets and UI.GetWidgets() or nil
        if not W then return end
        UI.SetLabelText(panel.title, item and UI.GetItemTitle(item) or (L.NO_SELECTION or "Select an addon."))
        UI.UpdateDetailCopyButton(panel, item)
        BuildFactoryDetail(panel, item, W)
        return
    end
end
