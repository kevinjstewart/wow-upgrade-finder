local _, UF = ...
-- Match ElvUI's (and ElvUI WindTools') look when ElvUI skins the Auction House.
-- Without ElvUI, or with its Auction House skin turned off, every call here does nothing.
local failed = {}

local function hasFrame(value)
    return type(value) == "table"
end

local function hasShadow(frame)
    return hasFrame(frame) and (hasFrame(frame.shadow)
        or (hasFrame(frame.backdrop) and hasFrame(frame.backdrop.shadow)))
end

local function engine()
    local E = ElvUI and ElvUI[1]
    local skins = E and E.private and E.private.skins and E.private.skins.blizzard
    if not (skins and skins.enable and skins.auctionhouse) then return end
    return E, E:GetModule("Skins")
end

local function windTools(E)
    local W = ElvUI_WindTools and ElvUI_WindTools[1]
    local wtSkins = E and E.private and E.private.WT and E.private.WT.skins
    if not (W and wtSkins and wtSkins.enable) then return end
    return W, W.GetModule and W:GetModule("Skins", true), wtSkins
end

local function safe(kind, fn)
    local ok, trace = xpcall(fn, UF.trace)
    if not ok and not failed[kind] then
        failed[kind] = true
        UF.log(UF.currentContext(), "ElvUI skin failed", "kind=%s\n%s", kind, trace)
    end
end

local function applyWindShadow(frame, WS, wtSkins)
    if not (WS and wtSkins and wtSkins.shadow ~= false) then return end
    if hasShadow(frame) then return end
    if hasFrame(frame.backdrop) and type(WS.CreateBackdropShadow) == "function" then
        WS:CreateBackdropShadow(frame)
    elseif type(WS.CreateShadow) == "function" then
        WS:CreateShadow(frame)
    end
end

local function flatHighlight(control, E)
    local r, g, b = unpack(E.media.rgbvaluecolor)
    control:SetHighlightTexture(E.media.blankTex)
    control:GetHighlightTexture():SetVertexColor(r,g,b,.25)
end

local styles = {
    button = function(_,S,control) S:HandleButton(control) end,
    -- The Auction House toggle floats above the top-right edge, so match WindTools' outer shadow.
    toggle = function(E,S,control)
        S:HandleButton(control)
        local _, WS, wtSkins = windTools(E)
        applyWindShadow(control, WS, wtSkins)
    end,
    checkbox = function(_,S,control) S:HandleCheckBox(control) end,
    icon = function(_,S,texture) S:HandleIcon(texture) end,
    highlight = function(E,_,control) flatHighlight(control,E) end,
    input = function(_,S,control)
        S:HandleEditBox(control)
        -- ElvUI's box is wider than Blizzard's and would touch the next button.
        control.backdrop:SetPoint("BOTTOMRIGHT",1,0)
    end,
    scrollbar = function(_,S,control) S:HandleScrollBar(control) end,
    panel = function(_,_,frame)
        frame:StripTextures()
        frame:SetTemplate("Transparent")
    end,
    dialog = function(E,_,frame)
        frame:StripTextures()
        frame:SetTemplate("Transparent")
        local _, WS, wtSkins = windTools(E)
        applyWindShadow(frame, WS, wtSkins)
    end,
    -- Menus open on top of the list, so they need a solid background.
    menu = function(E,_,frame)
        frame:SetTemplate()
        local _, WS, wtSkins = windTools(E)
        applyWindShadow(frame, WS, wtSkins)
    end,
    line = function(E,_,texture)
        local r, g, b = unpack(E.media.bordercolor)
        texture:SetColorTexture(r,g,b,1)
    end,
    stripe = function(_,_,texture,index)
        texture:SetColorTexture(1,1,1,index%2 == 0 and .05 or .015)
    end,
}

-- A changed ElvUI or WindTools must never break the finder: log once and keep the default look.
function UF.skin(kind, control, index)
    safe(kind, function()
        local E, S = engine()
        if E then styles[kind](E,S,control,index) end
    end)
end
