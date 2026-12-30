local _, UF = ...
-- Match ElvUI's look when it skins the Auction House. Without ElvUI, or with
-- its Auction House skin turned off, every call here does nothing.
local failed = {}

local function engine()
    local E = ElvUI and ElvUI[1]
    local skins = E and E.private and E.private.skins and E.private.skins.blizzard
    if not (skins and skins.enable and skins.auctionhouse) then return end
    return E, E:GetModule("Skins")
end

local function flatHighlight(control, E)
    local r, g, b = unpack(E.media.rgbvaluecolor)
    control:SetHighlightTexture(E.media.blankTex)
    control:GetHighlightTexture():SetVertexColor(r,g,b,.25)
end

local styles = {
    button = function(_,S,control) S:HandleButton(control) end,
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
    -- Menus open on top of the list, so they need a solid background.
    menu = function(_,_,frame) frame:SetTemplate() end,
    line = function(E,_,texture)
        local r, g, b = unpack(E.media.bordercolor)
        texture:SetColorTexture(r,g,b,1)
    end,
    stripe = function(_,_,texture,index)
        texture:SetColorTexture(1,1,1,index%2 == 0 and .05 or .015)
    end,
    tab = function(_,S,tab)
        S:HandleTab(tab)
        -- ElvUI moves its tabs closer together. Wait a frame so other addons
        -- can skin the tab before ours first.
        C_Timer.After(0,function()
            local point, previous, relativePoint, _, y = tab:GetPoint(1)
            if not previous then return end
            -- LibAHTab anchors its first tab to a plain frame beside Blizzard's tabs.
            local skinned = previous.backdrop or not previous:IsObjectType("Button")
            tab:SetPoint(point,previous,relativePoint,skinned and -5 or 0,y)
        end)
    end,
}

-- A changed ElvUI must never break the finder: log once and keep the default look.
function UF.skin(kind, control, index)
    local ok, trace = xpcall(function()
        local E, S = engine()
        if E then styles[kind](E,S,control,index) end
    end,UF.trace)
    if not ok and not failed[kind] then
        failed[kind] = true
        UF.log(UF.currentContext(),"ElvUI skin failed","kind=%s\n%s",kind,trace)
    end
end
