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
-- texture when a control actually requests its preset. Width/height describe
-- the frame baked by prepare_manager_animations.py, independent of UI scale.
local function Sheet(name, duration, width, height)
    local file = "motion-" .. name
    return { wide = file .. ".blp", compact = file .. "-compact.blp",
        square = file .. "-square.blp", circle = file .. "-circle.blp",
        columns = 8, rows = 8, duration = duration,
        scaleX = 1 + 16 / (width or 108), scaleY = 1 + 14 / (height or 24) }
end
-- The two opposing sparks exchange places after half a revolution.
local reloadPeriod = 1.92
local presets = {
    reload   = Sheet("reload", reloadPeriod / 2, 90, 24),
    settings = Sheet("settings", 2.56, 110, 20),
    prism    = Sheet("prism", 2.56),
    eclipse  = Sheet("eclipse", 1.92, 110, 20),
    amethyst = Sheet("amethyst", 3.84),
    tide     = Sheet("tide", 2.56),
}
local visible, pool, attached = {}, {}, {}
local dragging, reduced = false, false
local flipBookUnavailable = false

local function Allowed()
    return not dragging and not reduced and W:MotionAllowed()
end

local function RefreshVisible()
    local animate = Allowed()
    for _, update in pairs(visible) do update(animate) end
end

function M:SetDragging(active)
    if dragging == active then return end
    dragging = active
    RefreshVisible()
end

-- One subscription per manager, never per recycled button or card.
function M:BindWindow(frame)
    -- A collapse or close may interrupt a drag before OnDragStop.
    local function ResetDrag() dragging = false end
    frame:HookScript("OnHide", ResetDrag)
    if frame.body then frame.body:HookScript("OnHide", ResetDrag) end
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

-- Scale the transparent margins with the artwork so the bright path follows
-- the control edge. Portrait rectangles reuse the landscape sheets.
local function Fit(effect, width, height)
    local spec, texture = effect.spec, effect.texture
    local short, long = math.min(width, height), math.max(width, height)
    if short <= 0 then
        texture:Hide()
        return false
    end
    local layout, vertical = "square", false
    if effect.circle then
        layout = "circle"
        width, height = short * 4/3, short * 4/3
    elseif long >= short * 3 then
        layout, vertical = "wide", height > width
        width, height = long * spec.scaleX, short * spec.scaleY
    elseif long >= short * 1.45 then
        layout, vertical = "compact", height > width
        width, height = long * (84/68), short * (48/32)
    else
        width, height = width * 4/3, height * 4/3
    end
    if effect.layout ~= layout then
        texture:SetTexture(UI.MEDIA_PATH .. spec[layout], "CLAMP", "CLAMP", "TRILINEAR")
        effect.layout = layout
    end
    texture:SetSize(width, height)
    if effect.vertical ~= vertical then
        texture:SetRotation(vertical and math.pi / 2 or 0)
        effect.vertical = vertical
    end
    texture:Show()
    return true
end

local function FitButton(effect, button)
    local width, height = button:GetWidth(), button:GetHeight()
    if effect.width ~= width or effect.height ~= height then
        effect.width, effect.height = width, height
        effect.ready = Fit(effect, width, height)
    end
end

-- Probe the complete native setup once on first use. A client can expose
-- animation groups without the FlipBook type or all of its setters.
local function CreateFlipBook(texture, spec)
    local group = texture:CreateAnimationGroup()
    if not group or not group.Play or not group.Stop or not group.IsPlaying then return end
    group:SetLooping("REPEAT")
    local flip = group:CreateAnimation("FlipBook")
    if not flip then return end
    flip:SetOrder(1)
    flip:SetFlipBookRows(spec.rows)
    flip:SetFlipBookColumns(spec.columns)
    flip:SetFlipBookFrames(spec.rows * spec.columns)
    flip:SetFlipBookFrameWidth(0)
    flip:SetFlipBookFrameHeight(0)
    flip:SetDuration(spec.duration)
    return group, flip
end

local function CreateButtonEffect(button, spec)
    local frame = CreateFrame("Frame", nil, button)
    frame:Hide()
    frame:EnableMouse(false)
    local texture = W.NoSnap(frame:CreateTexture(nil, "OVERLAY"))
    -- The baked sheet stores light intensity in alpha, including its soft halo.
    texture:SetBlendMode("ADD")
    texture:SetPoint("CENTER", frame, "CENTER")
    local ok, group, flip = pcall(CreateFlipBook, texture, spec)
    if not ok or not flip then
        -- Leave the probe hidden and unbound. Never retry on every refresh.
        flipBookUnavailable = true
        return nil
    end
    local effect = { frame = frame, texture = texture, group = group, flip = flip, spec = spec,
        vertical = false }
    local function Update(animate)
        if frame:IsVisible() then FitButton(effect, frame:GetParent()) end
        if animate and effect.ready then
            if group:IsPlaying() then return end
            texture:SetTexCoord(0, 1, 0, 1)
            group:Play()
        else
            group:Stop()
            texture:SetTexCoord(0, 1 / spec.columns, 0, 1 / spec.rows)
        end
    end
    effect.update = Update
    if spec == presets.reload and group.SetScript then
        group:SetScript("OnStop", function()
            local bubble = UI.reloadPrompt
            if bubble and bubble.QueueAttentionCheck and bubble:IsVisible() and Allowed() and effect.ready
                and attached[bubble:GetParent()] == effect then
                bubble:QueueAttentionCheck()
            end
        end)
    end
    frame:SetScript("OnSizeChanged", function()
        if frame:IsVisible() then Update(Allowed()) end
    end)
    Bind(frame, Update)
    return effect
end

-- Pool by preset. A long browsing session reuses the same settings overlay.
function M:SetButton(button, name, enabled, shape)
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
    if not enabled then return end
    if effect then
        local circle = shape == "circle"
        if effect.circle ~= circle then
            effect.circle, effect.width = circle, nil
        end
        if not effect.frame:IsShown() then effect.frame:Show() end
        if effect.frame:IsVisible() then
            local animate = Allowed()
            if effect.ready and not effect.texture:IsShown() then effect.texture:Show() end
            if effect.width ~= button:GetWidth() or effect.height ~= button:GetHeight()
                or (effect.ready and animate ~= effect.group:IsPlaying()) then
                effect.update(animate)
            end
        end
        return effect
    end
    if flipBookUnavailable then return end
    local spare = pool[spec]
    effect = (spare and table.remove(spare)) or CreateButtonEffect(button, spec)
    if not effect then return end
    if not spare then pool[spec] = {} end
    effect.circle, effect.width = shape == "circle", nil
    local frame = effect.frame
    if frame:GetParent() ~= button then frame:SetParent(button) end
    frame:SetFrameLevel(button:GetFrameLevel() + 6)
    frame:SetAllPoints(button)
    attached[button] = effect
    -- Have the texture and size ready before the first visible FlipBook frame.
    if button:IsVisible() then FitButton(effect, button) end
    frame:Show()
    if spec == presets.reload and frame:IsVisible() and not visible[frame] then
        -- A parent visibility transition may defer the child's OnShow.
        visible[frame] = effect.update
        effect.update(Allowed())
    end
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
    local inset, unit = 2 * T.pad, T.sectionBarH
    local width = S.buttonMinW + inset
    local col, row = width + 2 * inset, 4 * unit + T.rowH
    local top = 2 * T.rowH + T.pad
    panel:SetSize(col * 3 + inset, top + 2 * row + T.pad)
    local title = W.Font(panel, T.sectionSize, unpack(S.warmAccentHi))
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", inset, -T.pad)
    title:SetText(L.MOTION_PREVIEW)
    panel.close = W:CloseButton(panel, { tooltip = L.CLOSE })
    panel.samples = {}
    local names = { "reload", "settings", "prism", "eclipse", "amethyst", "tide" }
    local labels = { L.MOTION_RELOAD, L.MOTION_SETTINGS, L.MOTION_PRISM,
        L.MOTION_ECLIPSE, L.MOTION_AMETHYST, L.MOTION_TIDE }
    for index, name in ipairs(names) do
        local sample = CreateFrame("Frame", nil, panel)
        local x = T.pad + ((index - 1) % 3 + 0.5) * col
        local y = top + math.floor((index - 1) / 3) * row
        sample:SetPoint("CENTER", panel, "TOPLEFT", x, -y - 2 * unit)
        sample.base = CreateFrame("Frame", nil, sample)
        sample.base:SetAllPoints(sample)
        W:SkinFrame(sample.base, { bg = S.buttonBg, border = S.buttonBorder })
        local label = W.Font(panel, T.labelSize, unpack(S.text))
        label:SetPoint("CENTER", panel, "TOPLEFT", x, -y - 4 * unit - T.pad)
        label:SetText(labels[index])
        panel.samples[name] = sample
    end
    local sizes = {
        wide = { width, unit }, compact = { 3 * unit, 1.5 * unit },
        square = { 2 * unit, 2 * unit }, tall = { unit, 3.25 * unit },
        circle = { 2 * unit, 2 * unit },
    }
    local function Select(shape)
        panel.shape = shape
        local size = sizes[shape]
        for name, sample in pairs(panel.samples) do
            sample:SetSize(size[1], size[2])
            sample.base:SetShown(shape ~= "circle")
            self:SetButton(sample, name, true, shape == "circle" and shape or nil)
        end
    end
    Select("wide")
    panel.tabs = W:Tabs(panel, -T.rowH, {
        { key = "wide", label = L.MOTION_WIDE }, { key = "compact", label = L.MOTION_COMPACT },
        { key = "square", label = L.MOTION_SQUARE }, { key = "tall", label = L.MOTION_TALL },
        { key = "circle", label = L.MOTION_CIRCLE },
    }, function() return panel.shape end, Select, { padX = inset })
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

-- One revolution every four full orbits. The star pulses on the same beat
-- as the paired sparks travelling around the button below the callout.
function M:BindReloadCallout(bubble, orbit, pointer)
    local period = reloadPeriod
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
    local function Update(animate)
        if not animate then
            spin:Stop()
            pulse:Stop()
            return
        end
        if not spin:IsPlaying() then spin:Play() end
        if not pulse:IsPlaying() then pulse:Play() end
    end
    Bind(bubble, Update)

    -- Visibility and native playback can settle after the parent's OnShow.
    -- Only reconcile the current visual state; never queue a reload action.
    local queued = false
    local function Check()
        if bubble:IsVisible() and not UI.modeReloadInProgress then
            UI.SetButtonAttention(bubble:GetParent(), true)
            Update(Allowed())
        end
        queued = false
    end
    function bubble:QueueAttentionCheck()
        if queued or not self:IsVisible() then return end
        queued = true
        C_Timer.After(0, Check)
    end
    bubble:SetScript("OnEvent", bubble.QueueAttentionCheck)
    bubble:HookScript("OnShow", function(self)
        self:RegisterEvent("LOADING_SCREEN_DISABLED")
        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        self:QueueAttentionCheck()
    end)
    bubble:HookScript("OnHide", function(self)
        self:UnregisterEvent("LOADING_SCREEN_DISABLED")
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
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
