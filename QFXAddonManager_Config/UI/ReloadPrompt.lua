local QFXAM = _G.QFXAddonManager
local UI = QFXAM.UI
local L = QFXAM.L

-- Size the plaque to the two natural text widths. The icon and pointer keep
-- their own aspect ratios even for wider translations or replacement fonts.
local function BuildReloadCallout(bubble)
    local W = UI.GetWidgets()
    local T, S = W.Theme, W:Tokens()
    local function Art(name, layer)
        local tex = W.NoSnap(bubble:CreateTexture(nil, layer))
        tex:SetTexture(UI.MEDIA_PATH .. name .. ".blp", "CLAMP", "CLAMP", "TRILINEAR")
        return tex
    end
    local plate = Art("reload-plaque", "BACKGROUND")
    plate:SetPoint("TOPLEFT", bubble, "TOPLEFT", -6, 5)
    plate:SetPoint("BOTTOMRIGHT", bubble, "BOTTOMRIGHT", 6, -13)
    local orbit = Art("reload-orbit", "ARTWORK")
    orbit:SetSize(52, 52) -- ui-lint: allow qfx/hardcoded-size -- includes the transparent rim of the dial
    orbit:SetPoint("LEFT", bubble, "LEFT", 4, 0)
    local core = Art("command-glint", "OVERLAY")
    core:SetSize(T.controlH, T.controlH)
    core:SetPoint("CENTER", orbit, "CENTER")
    local pointer = Art("command-glint", "OVERLAY")
    pointer:SetSize(T.headerH, T.headerH)
    pointer:SetPoint("CENTER", bubble, "BOTTOM")
    pointer:SetAlpha(0.45)

    local function Label(size, color)
        local label = W.Font(bubble, size, color[1], color[2], color[3])
        label:SetJustifyH("LEFT")
        label:SetWordWrap(false)
        return label
    end
    local title = Label(T.sectionSize, S.warmAccentHi)
    local action = Label(T.noteSize, S.text)
    local inset = 6 * T.pad
    action:SetPoint("LEFT", bubble, "LEFT", inset, -T.pad)
    function bubble:SetText(text)
        if self.message == text then return end
        self.message = text
        local heading, detail = text:match("^([^\n]+)\n(.+)$")
        title:SetText(heading or text)
        title:ClearAllPoints()
        title:SetPoint("LEFT", self, "LEFT", inset, detail and T.pad or 0)
        action:SetText(detail or "")
        action:SetShown(detail ~= nil)
        local width = math.max(title:GetStringWidth(), action:GetStringWidth())
        self:SetSize(math.max(220, math.ceil(width) + inset + 3 * T.pad), 54)
    end
    bubble.title, bubble.action = title, action
    if UI.Animations then UI.Animations:BindReloadCallout(bubble, orbit, pointer) end
end

-- Short hints and persistent reminders must change together, including when
-- the parent is hidden and Show/Hide cannot fire visibility scripts.
local function SetCallout(text)
    local bubble = UI.reloadPrompt
    if text then bubble:SetText(text) end
    bubble:SetShown(text ~= nil)
    UI.SetButtonAttention(bubble:GetParent(), bubble:IsShown())
end

function UI.CreateReloadPrompt(parent)
    local button = parent.reloadButton
    UI.reloadPrompt = UI.GetWidgets():SpeechBubble(button, { build = BuildReloadCallout, gap = 15 })
    if UI.Animations then UI.Animations:BindBubble(UI.reloadPrompt) end
    button:HookScript("OnHide", function()
        UI.reloadHintToken = (UI.reloadHintToken or 0) + 1
        UI.reloadInProgress = nil
        SetCallout(nil)
    end)
    button:HookScript("OnShow", function() UI.UpdateReloadPrompt() end)
    return UI.reloadPrompt
end

function UI.ShowReloadHint(message)
    if not UI.reloadPrompt or UI.reloadInProgress or UI.modeReloadInProgress then return end
    UI.reloadHintToken = (UI.reloadHintToken or 0) + 1
    local token = UI.reloadHintToken
    local pending = QFXAM.reloadRequired or QFXAM.languageReloadRequired
    SetCallout(message or (QFXAM.languageReloadRequired and not QFXAM.reloadRequired and L.LANGUAGE_RELOAD_HINT)
        or (pending and L.RELOAD_PENDING_BUBBLE or L.RELOAD_DOUBLE_CLICK))
    if not pending then
        C_Timer.After(4, function()
            if UI.reloadHintToken == token and not QFXAM.reloadRequired and not QFXAM.languageReloadRequired
                and not UI.reloadInProgress then SetCallout(nil) end
        end)
    end
end

function UI.RequestReload()
    if UI.reloadInProgress or UI.modeReloadInProgress then return end
    if not UI.frame or not UI.frame:IsShown() or UI.frame._qfxClosing then return end
    if UI.GetWidgets():InCombatLocked() then UI.ShowReloadHint(L.COMBAT_LOCKED_TIP); return end
    UI.reloadInProgress = true
    UI.reloadHintToken = (UI.reloadHintToken or 0) + 1
    SetCallout(L.RELOADING_BUBBLE)
    -- A timer loses the hardware event required by C_UI.Reload.
    ReloadUI()
end

function UI.UpdateReloadPrompt()
    if not UI.reloadPrompt or UI.reloadInProgress then return end
    local pending = (QFXAM.reloadRequired or QFXAM.languageReloadRequired) and not UI.modeReloadInProgress
    if pending then
        UI.reloadHintToken = (UI.reloadHintToken or 0) + 1
        SetCallout(QFXAM.languageReloadRequired and not QFXAM.reloadRequired
            and L.LANGUAGE_RELOAD_HINT or L.RELOAD_PENDING_BUBBLE)
    else
        SetCallout(nil)
    end
end
