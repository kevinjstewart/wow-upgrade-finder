local _, UF = ...
-- Match ElvUI's (and ElvUI WindTools') look when ElvUI skins the Auction House.
-- Without ElvUI, or with its Auction House skin turned off, every call here does nothing.
local failed = {}
local tabState = setmetatable({}, {__mode = "k"})

local function stateOf(tab)
    local state = tabState[tab]
    if not state then
        state = {}
        tabState[tab] = state
    end
    return state
end

local function hasFrame(value)
    return type(value) == "table"
end

local function hasShadow(frame)
    return hasFrame(frame) and (hasFrame(frame.shadow)
        or (hasFrame(frame.backdrop) and hasFrame(frame.backdrop.shadow)))
end

local function isElvSkinned(tab, state)
    return state.elv or tab.isSkinned == true or hasFrame(tab.backdrop)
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

local function visualBox(frame)
    if not hasFrame(frame) then return nil end
    return hasFrame(frame.backdrop) and frame.backdrop or frame
end

local function scaledEdge(frame, getter, targetScale)
    if not hasFrame(frame) then return end
    local fn = frame[getter]
    local value = type(fn) == "function" and fn(frame)
    if type(value) ~= "number" then return end
    local scale = type(frame.GetEffectiveScale) == "function" and frame:GetEffectiveScale()
    if type(scale) ~= "number" or scale <= 0 then scale = targetScale end
    return value * scale / targetScale
end

local function measuredGap(first, second, scale)
    local r1 = scaledEdge(visualBox(first), "GetRight", scale)
    local l2 = scaledEdge(visualBox(second), "GetLeft", scale)
    if not (r1 and l2) then return end
    local gap = l2 - r1
    if gap >= -4 and gap <= 24 then return gap end
end

local function windToolsAllowsTab(wtSkins)
    local ahTabs = AuctionHouseFrame and AuctionHouseFrame.Tabs
    if hasFrame(ahTabs) and hasShadow(ahTabs[1]) then return true end
    local blizz = wtSkins.blizzard
    local blizzOff = blizz and (blizz.enable == false or blizz.auctionHouse == false or blizz.auctionhouse == false)
    local auctionatorOn = wtSkins.addons and wtSkins.addons.auctionator
    return not blizzOff or auctionatorOn == true
end

local function applyWindTab(tab, state, WS, wtSkins)
    if not (WS and wtSkins) then return end
    if state.wind or tab.__windSkin == true or hasShadow(tab) then
        state.wind = true
        return
    end
    if not windToolsAllowsTab(wtSkins) then return end
    if type(WS.ReskinTab) == "function" then
        WS:ReskinTab(tab)
    elseif wtSkins.shadow ~= false then
        if type(WS.CreateBackdropShadow) == "function" then
            WS:CreateBackdropShadow(tab)
        elseif hasFrame(tab.backdrop) and type(WS.CreateShadow) == "function" then
            WS:CreateShadow(tab.backdrop)
        end
    end
    state.wind = true
end

local function applyWindShadow(frame, WS, wtSkins)
    if not (WS and wtSkins and wtSkins.shadow ~= false) then return end
    if hasShadow(frame) then return end
    if type(WS.CreateShadow) == "function" then
        WS:CreateShadow(frame)
    end
end

-- WindTools' Tab widget skin can swap the tab font for a wider or outlined one.
-- Ensure the button and its backdrop always fit the full label without clipping.
local function resizeTab(tab, growOnly)
    local text = hasFrame(tab.Text) and tab.Text
        or (type(tab.GetFontString) == "function" and tab:GetFontString())
    if not (hasFrame(text) and type(text.GetStringWidth) == "function") then return end
    if type(text.SetWidth) == "function" then text:SetWidth(0) end
    local textWidth = text:GetStringWidth()
    if type(textWidth) ~= "number" or textWidth <= 0 then return end
    local leftInset, rightInset = 0, 0
    if hasFrame(tab.backdrop) then
        local scale = type(tab.GetEffectiveScale) == "function" and tab:GetEffectiveScale()
        if type(scale) ~= "number" or scale <= 0 then scale = 1 end
        local tl = scaledEdge(tab, "GetLeft", scale)
        local tr = scaledEdge(tab, "GetRight", scale)
        local bl = scaledEdge(tab.backdrop, "GetLeft", scale)
        local br = scaledEdge(tab.backdrop, "GetRight", scale)
        if tl and tr and bl and br then
            leftInset = math.max(0, bl - tl)
            rightInset = math.max(0, tr - br)
        end
    end
    local needed = math.max(90, math.ceil(textWidth + 20 + leftInset + rightInset))
    local current = type(tab.GetWidth) == "function" and tab:GetWidth() or 0
    if growOnly and current >= needed then return end
    if type(tab.SetWidth) == "function" and math.abs(current - needed) > 1 then
        tab:SetWidth(needed)
    end
end

-- Align the tab's visual backdrop to match its neighbor's edge, gap, and vertical
-- line, regardless of ElvUI backdrop insets, WindTools shadows, or LibAHTab's wrapper.
local function alignTab(tab)
    local point, previous, relativePoint, curX, curY = tab:GetPoint(1)
    if not hasFrame(previous) then return end
    local ahTabs = AuctionHouseFrame and AuctionHouseFrame.Tabs
    local neighbor = previous
    local prevIsButton = type(previous.IsObjectType) == "function" and previous:IsObjectType("Button")
    if not prevIsButton then
        -- LibAHTab anchors its first tab to a plain frame beside Blizzard's tabs.
        local _, anchor = type(previous.GetPoint) == "function" and previous:GetPoint(1)
        if hasFrame(anchor) and type(anchor.IsObjectType) == "function" and anchor:IsObjectType("Button") then
            neighbor = anchor
        elseif hasFrame(ahTabs) and #ahTabs > 0 then
            neighbor = ahTabs[#ahTabs]
        end
    end

    local scale = type(tab.GetEffectiveScale) == "function" and tab:GetEffectiveScale()
    if type(scale) ~= "number" or scale <= 0 then scale = 1 end
    local targetGap
    if prevIsButton and type(previous.GetPoint) == "function" then
        local _, prevPrev = previous:GetPoint(1)
        if hasFrame(prevPrev) and type(prevPrev.IsObjectType) == "function" and prevPrev:IsObjectType("Button") then
            targetGap = measuredGap(prevPrev, previous, scale)
        end
    end
    if not targetGap and hasFrame(ahTabs) and #ahTabs >= 2 then
        targetGap = measuredGap(ahTabs[1], ahTabs[2], scale)
    end

    local prevVisual = visualBox(neighbor)
    local tabVisual = visualBox(tab)
    local prevRight = scaledEdge(prevVisual, "GetRight", scale)
    local tabLeft = scaledEdge(tabVisual, "GetLeft", scale)
    local refTop = scaledEdge(prevVisual, "GetTop", scale)
        or (hasFrame(ahTabs) and #ahTabs > 0 and scaledEdge(visualBox(ahTabs[#ahTabs]), "GetTop", scale))
    local tabTop = scaledEdge(tabVisual, "GetTop", scale)

    if prevRight and tabLeft then
        local gap = targetGap or 3
        local deltaX = gap - (tabLeft - prevRight)
        local deltaY = (refTop and tabTop) and (refTop - tabTop) or 0
        if math.abs(deltaX) > .25 or math.abs(deltaY) > .25 then
            tab:SetPoint(point, previous, relativePoint, (curX or 0) + deltaX, (curY or 0) + deltaY)
        end
        return
    end

    -- Before screen rects exist, follow Blizzard's skinned tab anchor offset if available.
    local fallbackX
    if hasFrame(ahTabs) and #ahTabs >= 2 and type(ahTabs[2].GetPoint) == "function" then
        local _, _, _, ahX = ahTabs[2]:GetPoint(1)
        if type(ahX) == "number" then fallbackX = ahX end
    end
    local skinned = hasFrame(neighbor.backdrop) or not prevIsButton
    tab:SetPoint(point, previous, relativePoint, skinned and (fallbackX or -5) or 0, curY or 0)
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
    tab = function(E,S,tab)
        local state = stateOf(tab)
        if not isElvSkinned(tab, state) then
            S:HandleTab(tab)
            state.elv = true
        end
        local _, WS, wtSkins = windTools(E)
        applyWindTab(tab, state, WS, wtSkins)
        if not state.hooked and type(tab.HookScript) == "function" then
            state.hooked = true
            tab:HookScript("OnDisable", function(self)
                safe("tab", function() resizeTab(self, true) end)
            end)
        end
        -- Wait for other addons (Auctionator, WindTools) to finish skinning and
        -- anchoring adjacent tabs, then size and align our tab to match.
        local token = (state.token or 0) + 1
        state.token = token
        local function settle()
            if state.token ~= token then return end
            if type(tab.IsShown) == "function" and not tab:IsShown() then return end
            safe("tab", function()
                local curE, curS = engine()
                if not curE then return end
                if not isElvSkinned(tab, state) then
                    curS:HandleTab(tab)
                    state.elv = true
                end
                local _, curWS, curWT = windTools(curE)
                applyWindTab(tab, state, curWS, curWT)
                resizeTab(tab)
                alignTab(tab)
            end)
        end
        C_Timer.After(0, settle)
        C_Timer.After(.1, settle)
    end,
}

-- A changed ElvUI or WindTools must never break the finder: log once and keep the default look.
function UF.skin(kind, control, index)
    safe(kind, function()
        local E, S = engine()
        if E then styles[kind](E,S,control,index) end
    end)
end
