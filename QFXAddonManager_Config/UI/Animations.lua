-- Native attention effects for ordinary manager controls. Loaded with Config.
-- Use SetButton(button, preset, enabled) from a state refresh. Keep animation
-- timing, textures and lifecycle here, and game actions on the actual button.
local AM = _G.QFXAddonManager
local UI = AM.UI
local M = {}
UI.Animations = M

local W = UI.GetWidgets()
local unpack = table.unpack or unpack
-- All sheets use the same 8x8 grid and transparent overscan. Only bind a
-- texture when a control actually requests its preset.
local function Sheet(name, duration)
    return { file = "motion-" .. name .. ".blp", columns = 8, rows = 8,
        duration = duration, padX = 8, padY = 7 }
end
local presets = {
    reload   = Sheet("reload", 1.92),
    settings = Sheet("settings", 2.56),
    prism    = Sheet("prism", 2.56),
    eclipse  = Sheet("eclipse", 1.92),
    amethyst = Sheet("amethyst", 3.84),
    tide     = Sheet("tide", 2.56),
}
local visible, pool, attached = {}, {}, {}
local dragging, reduced = false, false

local function Allowed()
    return not dragging and not reduced and W:MotionAllowed()
end

local function RefreshVisible()
    local animate = Allowed()
    for _, update in pairs(visible) do update(animate) end
end

-- One subscription per manager, never per recycled button or card.
function M:BindWindow(frame)
    frame:HookScript("OnDragStart", function() dragging = true; RefreshVisible() end)
    frame:HookScript("OnDragStop", function() dragging = false; RefreshVisible() end)
    frame:HookScript("OnHide", function() dragging = false end)
    hooksecurefunc(W, "SetMotionEnabled", RefreshVisible)
    local glow = AM.API.GetGlow and AM.API.GetGlow()
    if glow and glow.GetStatus and glow.SetReducedMotion then
        local function SyncReducedMotion()
            reduced = glow:GetStatus().reducedMotion
            RefreshVisible()
        end
        hooksecurefunc(glow, "SetReducedMotion", SyncReducedMotion)
        SyncReducedMotion()
    end
end

local function Bind(owner, update)
    local function Show()
        visible[owner] = update
        update(Allowed())
    end
    owner:HookScript("OnShow", Show)
    owner:HookScript("OnHide", function()
        visible[owner] = nil
        update(false)
    end)
    if owner:IsVisible() then Show() end
end

-- The static state uses a single cell of the same transparent sheet.
local function CreateButtonEffect(button, spec)
    local frame = CreateFrame("Frame", nil, button)
    frame:Hide()
    frame:EnableMouse(false)
    local texture = W.NoSnap(frame:CreateTexture(nil, "OVERLAY"))
    texture:SetAllPoints()
    texture:SetTexture(UI.MEDIA_PATH .. spec.file, "CLAMP", "CLAMP", "TRILINEAR")
    local group = texture:CreateAnimationGroup()
    group:SetLooping("REPEAT")
    local flip = group:CreateAnimation("FlipBook")
    flip:SetOrder(1)
    flip:SetFlipBookRows(spec.rows)
    flip:SetFlipBookColumns(spec.columns)
    flip:SetFlipBookFrames(spec.rows * spec.columns)
    flip:SetFlipBookFrameWidth(0)
    flip:SetFlipBookFrameHeight(0)
    flip:SetDuration(spec.duration)
    local function Update(animate)
        if animate then
            if group:IsPlaying() then return end
            texture:SetTexCoord(0, 1, 0, 1)
            group:Play()
        else
            group:Stop()
            texture:SetTexCoord(0, 1 / spec.columns, 0, 1 / spec.rows)
        end
    end
    Bind(frame, Update)
    return { frame = frame, texture = texture, group = group, flip = flip, spec = spec }
end

-- Pool by preset. A long browsing session reuses the same settings overlay.
function M:SetButton(button, name, enabled)
    local spec = assert(presets[name], "Unknown QFX button animation")
    local effect = attached[button]
    if effect and (not enabled or effect.spec ~= spec) then
        attached[button] = nil
        effect.frame:Hide()
        effect.frame:ClearAllPoints()
        local spare = pool[effect.spec]
        spare[#spare + 1] = effect
        effect = nil
    end
    if not enabled or effect then return effect end
    pool[spec] = pool[spec] or {}
    effect = table.remove(pool[spec]) or CreateButtonEffect(button, spec)
    local frame = effect.frame
    if frame:GetParent() ~= button then frame:SetParent(button) end
    frame:SetFrameLevel(button:GetFrameLevel() + 6)
    frame:SetPoint("TOPLEFT", button, "TOPLEFT", -spec.padX, spec.padY)
    frame:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", spec.padX, -spec.padY)
    attached[button] = effect
    frame:Show()
    return effect
end

function M:GetButtonEffect(button)
    return attached[button]
end

-- Explicit preview only. Do not create extra controls on ordinary opens or
-- change the state of any real action button while comparing effects.
function M:TogglePreview()
    if self.preview then
        self.preview:SetShown(not self.preview:IsShown())
        return
    end
    local T, S, L = W.Theme, W:Tokens(), AM.L
    local parent = UI.frame.body
    local panel = CreateFrame("Frame", nil, parent)
    panel:Hide()
    panel:SetFrameStrata("DIALOG")
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    panel:SetPoint("CENTER", parent, "CENTER")
    UI.SkinHost(panel)
    local gap, inset = 3 * T.pad, 2 * T.pad
    local width, height = S.buttonMinW + inset, T.sectionBarH
    local top = T.rowH + inset
    panel:SetSize(inset * 2 + width * 2 + gap, top + height * 2 + gap + inset)
    local title = W.Font(panel, T.sectionSize, unpack(S.warmAccentHi))
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", inset, -T.pad)
    title:SetText(L.MOTION_PREVIEW)
    panel.close = W:CloseButton(panel, { tooltip = L.CLOSE })
    panel.samples = {}
    local names = { "prism", "eclipse", "amethyst", "tide" }
    local labels = { L.MOTION_PRISM, L.MOTION_ECLIPSE, L.MOTION_AMETHYST, L.MOTION_TIDE }
    for index, name in ipairs(names) do
        local sample = CreateFrame("Frame", nil, panel)
        sample:SetSize(width, height)
        sample:SetPoint("TOPLEFT", panel, "TOPLEFT", inset + ((index - 1) % 2) * (width + gap),
            -top - math.floor((index - 1) / 2) * (height + gap))
        W:SkinFrame(sample, { bg = S.buttonBg, border = S.buttonBorder })
        local label = W.Font(sample, T.labelSize, unpack(S.text))
        label:SetPoint("CENTER")
        label:SetText(labels[index])
        panel.samples[name] = sample
        self:SetButton(sample, name, true)
    end
    parent:HookScript("OnHide", function() panel:Hide() end)
    self.preview = panel
    panel:Show()
end

-- Show once per appearance. Changing a visible bubble's text never restarts it.
function M:BindBubble(bubble)
    bubble:HookScript("OnShow", function()
        if Allowed() then W:AnimateEntrance(bubble, { duration = 0.22, distance = 5, fromAlpha = 0.45 }) end
    end)
end

-- One revolution every four button loops. The star pulses on the same beat
-- as the paired sparks travelling around the button below the callout.
function M:BindReloadCallout(bubble, orbit, pointer)
    local period = presets.reload.duration
    local spin = orbit:CreateAnimationGroup()
    spin:SetLooping("REPEAT")
    local turn = spin:CreateAnimation("Rotation")
    turn:SetOrigin("CENTER", 0, 0)
    turn:SetRadians(math.pi * 2)
    turn:SetSmoothing("NONE")
    turn:SetDuration(period * 4)
    local pulse = pointer:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local shine = pulse:CreateAnimation("Alpha")
    shine:SetFromAlpha(0.18)
    shine:SetToAlpha(1)
    shine:SetSmoothing("IN_OUT")
    shine:SetDuration(period / 2)
    bubble.spin, bubble.pulse = spin, pulse
    Bind(bubble, function(animate)
        if not animate then
            spin:Stop()
            pulse:Stop()
            return
        end
        if not spin:IsPlaying() then spin:Play() end
        if not pulse:IsPlaying() then pulse:Play() end
    end)
end

function M:BindQuill(panel, hint, field, quill)
    local T, S = W.Theme, W:Tokens()
    local function Art(parent, name, layer, level)
        local tex = W.NoSnap(parent:CreateTexture(nil, layer, nil, level))
        tex:SetTexture(UI.MEDIA_PATH .. "command-" .. name .. ".blp", "CLAMP", "CLAMP", "TRILINEAR")
        return tex
    end
    local half = 1.4
    local float = quill:CreateAnimationGroup()
    float:SetLooping("BOUNCE")
    local lift = float:CreateAnimation("Translation")
    lift:SetDuration(half)
    lift:SetSmoothing("IN_OUT")
    lift:SetOffset(2, 6)
    local function Glint(anchor, x, y, from, to)
        local star = Art(hint, "glint", "ARTWORK", 2)
        star:SetSize(T.headerH, T.headerH)
        star:SetPoint("CENTER", hint, anchor, x, y)
        star:SetAlpha(0.55)
        local group = star:CreateAnimationGroup()
        group:SetLooping("BOUNCE")
        local pulse = group:CreateAnimation("Alpha")
        pulse:SetDuration(half)
        pulse:SetSmoothing("IN_OUT")
        pulse:SetFromAlpha(from)
        pulse:SetToAlpha(to)
        return group
    end
    local tip = Glint("BOTTOMLEFT", 11, 1, 1, 0.08)
    local twinkle = Glint("TOPRIGHT", -11, -15, 0.08, 0.75)

    -- The glint stays fully visible through both turns. Only the long tails
    -- are clipped and faded, so they never sweep across the example text.
    local side = 0.20
    local across = half - side
    local head = Art(field, "glint", "OVERLAY", 2)
    head:SetSize(T.headerH, T.headerH)
    head:SetPoint("CENTER", field, "TOPLEFT", 1, -1)
    head:Hide()
    local orbit = head:CreateAnimationGroup()
    orbit:SetLooping("REPEAT")
    local edges = {}
    for i = 1, 4 do
        local edge = orbit:CreateAnimation("Translation")
        edge:SetOrder(i)
        edge:SetDuration(i % 2 == 1 and across or side)
        edge:SetSmoothing("NONE")
        edges[i] = edge
    end
    local clip = CreateFrame("Frame", nil, field)
    clip:SetPoint("TOPLEFT", field, "TOPLEFT", -T.labelGap, T.labelGap)
    clip:SetPoint("BOTTOMRIGHT", field, "BOTTOMRIGHT", T.labelGap, -T.labelGap)
    clip:SetClipsChildren(true)
    local rail = CreateFrame("Frame", nil, clip)
    rail:SetAllPoints(clip)
    local function Trail(reverse)
        local trail = Art(rail, "trail", "ARTWORK", 1)
        -- The brightest point in the 96 x 24 trail is 20 units from its tip.
        trail:SetSize(96, 24) -- ui-lint: allow qfx/hardcoded-size -- authored trail coordinates
        trail:SetAlpha(0)
        if reverse then
            trail:SetTexCoord(1, 0, 0, 1)
            trail:SetVertexColor(S.buttonSheen[1], S.buttonSheen[2], S.buttonSheen[3])
            trail:SetPoint("LEFT", field, "BOTTOMRIGHT", -21, 1)
        else
            trail:SetPoint("RIGHT", field, "TOPLEFT", 21, -1)
        end
        local group = trail:CreateAnimationGroup()
        group:SetLooping("REPEAT")
        local start = reverse and half or 0
        local move = group:CreateAnimation("Translation")
        move:SetDuration(across)
        move:SetSmoothing("NONE")
        move:SetStartDelay(start)
        move:SetEndDelay(half * 2 - start - across)
        local function Fade(at, duration, from, to)
            local fade = group:CreateAnimation("Alpha")
            fade:SetStartDelay(at)
            fade:SetDuration(duration)
            fade:SetFromAlpha(from)
            fade:SetToAlpha(to)
        end
        Fade(start, across * 0.09, 0, 1)
        Fade(start + across * 0.84, across * 0.16, 1, 0)
        return group, move
    end
    local forward, outbound = Trail(false)
    local backward, inbound = Trail(true)
    hint.loops = { float, tip, twinkle, forward, backward, orbit }
    local function Stop()
        for _, group in ipairs(hint.loops) do group:Stop() end
        head:Hide()
    end
    local function Update(animate)
        if not animate then Stop(); return end
        local width, depth = field:GetWidth() - 2, field:GetHeight() - 2
        if width <= 0 or depth <= 0
            or panel.factoryPage:GetOffset() >= (hint.endOffset or 0) then
            if float:IsPlaying() then Stop() end
            return
        end
        if float:IsPlaying() and hint.travelWidth == width and hint.travelHeight == depth then return end
        Stop()
        hint.travelWidth, hint.travelHeight = width, depth
        outbound:SetOffset(width, 0)
        inbound:SetOffset(-width, 0)
        edges[1]:SetOffset(width, 0)
        edges[2]:SetOffset(0, -depth)
        edges[3]:SetOffset(-width, 0)
        edges[4]:SetOffset(0, depth)
        head:Show()
        for _, group in ipairs(hint.loops) do group:Play() end
    end
    Bind(hint, Update)
    local function Layout()
        if hint:IsVisible() then Update(Allowed()) end
    end
    field:HookScript("OnSizeChanged", Layout)
    panel.factoryPage.viewport:HookScript("OnVerticalScroll", Layout)
end
