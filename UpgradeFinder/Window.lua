local _, UF = ...
local panel, entry, scan, profile, sort, goldInput, silverInput, summary, footer, scrollbar
local header, planSummary, emptyState
local detail, track, fill, displayFailed
local showingPlan = false
local selected, sortedSource, sortedByValue, sortedRows
local controls, results = {}, {}
local visibleRows = 1
local rowHeight = 28
local scrollbarGutter = 22
local coinAPI = C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString
local legacyCoinAPI = GetCoinTextureString
local function coinText(copper)
    if coinAPI then return coinAPI(copper) end
    if legacyCoinAPI then return legacyCoinAPI(copper) end
    return ("%dg %ds %dc"):format(math.floor(copper/10000),math.floor(copper/100)%100,copper%100)
end

local function button(parent, caption, width, callback)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width,24)
    b:SetText(caption)
    b:SetScript("OnClick",callback)
    return b
end

local function label(parent, font)
    local f = parent:CreateFontString(nil,"OVERLAY",font or "GameFontHighlight")
    f:SetJustifyH("LEFT")
    f:SetWordWrap(false)
    return f
end

local function hint(control, title, detail)
    control:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:SetText(title)
        GameTooltip:AddLine(detail,1,1,1,true)
        GameTooltip:Show()
    end)
    control:SetScript("OnLeave",function() GameTooltip:Hide() end)
end

local function closeFinder()
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
    panel:Hide()
end

local function openAuction(row)
    if not C_AuctionHouse.IsThrottledMessageSystemReady() then
        UF.warn("Auction House busy. Select the item again in a moment.")
        return
    end
    selected = row
    closeFinder()
    local ah = AuctionHouseFrame
    ah:GetCategoriesList():SetSelectedCategory(nil)
    ah:SetSearchText(row.name)
    ah.SearchBar:StartSearch()
end

local function tooltip(b)
    if not b.data then return end
    local r = b.data
    GameTooltip:SetOwner(b,"ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(r.link)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Replaces " .. (r.old or "an empty slot"), 1,.82,.4,true)
    if r.off then GameTooltip:AddLine("Also removes " .. r.off, 1,.82,.4,true) end
    if r.moved then
        GameTooltip:AddLine(("Move %s from %s to %s"):format(r.moved.link,
            UF.slotNames[r.moved.from],UF.slotNames[r.moved.to]),1,.82,.4,true)
    end
    GameTooltip:AddLine(("%+.2f EP  (%s)"):format(r.gain, UF.profileLabel or ""),.4,1,.5)
    if r.percent then
        GameTooltip:AddLine(("%+.2f%% compared with replaced gear"):format(r.percent),.4,1,.5)
    end
    GameTooltip:AddLine(("%.2f EP per gold"):format(r.gain*10000/r.price),.8,.8,.8)
    GameTooltip:AddLine("Click to check current listings.",.8,.8,.8)
    GameTooltip:Show()
end

-- Comparisons and plans publish new row tables. A tab switch or footer
-- refresh only needs to repaint the visible buttons.
local function ordered(rows, byValue)
    if rows ~= sortedSource or byValue ~= sortedByValue then
        sortedRows = UF.shortlist(rows,byValue)
        sortedSource, sortedByValue = rows, byValue
        selected = nil
    end
    return sortedRows
end

local function visibleOffers(db)
    local available = db.gold * 10000 + (db.silver or 0) * 100
    local planning = available > 0
    if showingPlan ~= planning then
        showingPlan = planning
        if not planning then UF.shoppingPlan(0) end
        planSummary:SetShown(planning)
        local top = planning and -85 or -60
        header:SetPoint("TOPLEFT",0,top)
        header:SetPoint("TOPRIGHT",0,top)
    end
    emptyState:Hide()
    if not planning then
        return ordered(UF.rows,db.byValue)
    end

    local plan, spent, gain, ready
    local message
    if not db.profile then
        message = "No leveling profile for this character."
    elseif not UF.currentPrices() then
        message = "Scan the market to build a shopping plan."
    else
        plan, spent, gain, ready = UF.shoppingPlan(available)
        if not ready then
            message = UF.ranking and "Comparing equipment for your shopping plan…" or "Calculating the best shopping plan…"
        end
    end
    if message then
        planSummary:SetText(message)
        return {}
    end
    local provisional = UF.draft or UF.ranking or (UF.unresolved or 0) > 0 or (UF.currentPrices().missing or 0) > 0
    planSummary:SetText(("%s   •   Buyout %s   •   +%.2f EP   •   %s left"):format(
        provisional and "Provisional plan" or "Shopping plan", coinText(spent), gain, coinText(available-spent)))
    if #plan == 0 then
        emptyState:SetText(provisional and "No matching upgrades found yet." or "No upgrades fit your shopping budget.")
        emptyState:Show()
    end
    return ordered(plan,db.byValue)
end

local function drawRows(value)
    local offset = math.floor(value + .5)
    for i,b in ipairs(controls) do
        local r = i <= visibleRows and results[offset+i]
        local refreshTip = b.data ~= r and GameTooltip:IsOwned(b)
        b.data = r
        if r then
            if r == selected then b:LockHighlight() else b:UnlockHighlight() end
            b.name:SetText(r.link:find("|Hitem:",1,true) and r.link or r.name)
            b.icon:SetTexture(r.icon)
            b.slot:SetText(UF.slotNames[r.slot])
            b.points:SetText(("%+.1f"):format(r.gain))
            b.percent:SetText(r.percent and ("%+.1f%%"):format(r.percent) or "—")
            b.price:SetText(coinText(r.price))
            b:Show()
            if refreshTip then tooltip(b) end
        else
            b:Hide()
            if refreshTip then GameTooltip:Hide() end
        end
    end
end

local colors = {
    work={1,.82,.2}, wait={.45,.8,1}, success={.4,1,.5},
    warning={1,.65,.25}, error={1,.35,.3}, idle={1,1,1},
}

local function grouped(n)
    if n < 1000 then return tostring(n) end
    return grouped(math.floor(n/1000)) .. (",%03d"):format(n%1000)
end

local function drawActivity()
    local message, tone, started, done, total = UF.activity()
    local color = colors[tone]
    summary:SetText(message)
    summary:SetTextColor(unpack(color))
    track:SetShown(started ~= nil)
    if started then
        local elapsed = GetTime()-started
        local width = track:GetWidth()
        local offset, fraction, prefix = 0, .2, ""
        if total and total > 0 then
            fraction = done/total
            prefix = ("%s / %s    %d%%    "):format(grouped(done),grouped(total),math.floor(fraction*100))
        else
            offset = (1-fraction) * (.5-.5*math.cos(elapsed*3))
        end
        detail:SetText(prefix .. ("%.1fs"):format(elapsed))
        fill:SetColorTexture(color[1],color[2],color[3],1)
        fill:SetPoint("LEFT",track,"LEFT",width*offset,0)
        fill:SetWidth(math.max(1,width*fraction))
        fill:SetShown(fraction > 0)
    else
        local wait = UF.scanCooldown()
        detail:SetText(wait > 0 and ("Next scan in %dm %02ds"):format(math.floor(wait/60),wait%60) or "")
    end
end

local function draw()
    local db = UF.db
    profile:SetText(db.profile and ("%s  ·  Lv. %d"):format(UF.profileLabel,UnitLevel("player")) or "No leveling profile")
    profile:SetEnabled(#UF.profiles > 1)
    sort:SetText(db.byValue and "Sort: Value" or "Sort: Gain")
    scan:SetText(UF.busy and "Cancel scan" or "Scan market")
    results = visibleOffers(db)
    local maxOffset = math.max(0,#results-visibleRows)
    local offset = math.min(scrollbar:GetValue(),maxOffset)
    scrollbar:SetMinMaxValues(0,maxOffset)
    scrollbar:SetValue(offset)
    scrollbar:SetShown(maxOffset > 0)
    local cache = UF.currentPrices()
    local age = cache and math.max(0,math.floor((time()-cache.at)/60))
    local freshness = age and ("Prices %dm old"):format(age) or "No saved prices"
    if UF.preview then
        local function day(age)
            return age == 0 and "today" or age == 1 and "yesterday" or ("%d days ago"):format(age)
        end
        local newest, oldest = UF.preview.newestAge or 0, UF.preview.oldestAge or 0
        freshness = "Auctionator estimates (" .. (newest == oldest and day(newest) or
            day(oldest) .. " to " .. day(newest)) .. ")"
    elseif age and age >= 15 then freshness = freshness .. " (stale)" end
    local auctions = cache and cache.total and ("  •  %d auctions read"):format(cache.total) or ""
    local missing = (UF.unresolved or 0) + (cache and cache.missing or 0)
    local unit = showingPlan and "planned" or "upgrades"
    footer:SetText(("%d %s%s  •  %s%s"):format(#results,unit,auctions,freshness,
        missing > 0 and ((UF.busy or UF.ranking) and "  •  %d pending" or "  •  %d unavailable"):format(missing) or ""))
    drawRows(scrollbar:GetValue())
    drawActivity()
    displayFailed = false
end

local drawErrors = {}
local function render(action, work, context)
    local ok, trace = xpcall(work,UF.trace)
    if ok then
        drawErrors[action] = nil
        return
    end
    context = context or UF.currentContext()
    local signature = (context or "") .. UF.errorMessage(trace)
    if drawErrors[action] ~= signature then
        drawErrors[action] = signature
        UF.log(context,"Display failed","action=%s results=%d offset=%d\n%s",
            action,#results,math.floor(scrollbar:GetValue()),trace)
    end
    displayFailed = true
    track:Hide()
    detail:SetText("")
    summary:SetTextColor(unpack(colors.error))
    summary:SetText("Display interrupted. Open /upgradefinder log for details.")
end

function UF.draw(context)
    if panel and panel:IsShown() then render("draw",draw,context) end
end

local columns = {
    {key="name", title="Item", fraction=.42},
    {key="slot", title="Replaces", fraction=.18},
    {key="points", title="Gain (EP)", fraction=.13},
    {key="percent", title="Upgrade", fraction=.12},
    {key="price", title="Buyout", fraction=.15},
}

local function scrollWheel(_,delta)
    scrollbar:SetValue(scrollbar:GetValue()-delta)
end

local function createRow(body,index)
    local row = CreateFrame("Button",nil,body)
    row:SetPoint("TOPLEFT",0,-(index-1)*rowHeight)
    row:SetPoint("TOPRIGHT",-scrollbarGutter,-(index-1)*rowHeight)
    row:SetHeight(rowHeight)
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel",scrollWheel)
    local background = row:CreateTexture(nil,"BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(.8,.64,.39,index%2 == 0 and .09 or .03)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    row.icon = row:CreateTexture(nil,"ARTWORK")
    row.icon:SetPoint("LEFT",4,0)
    row.icon:SetSize(22,22)
    for _,column in ipairs(columns) do row[column.key] = label(row) end
    row.points:SetTextColor(.45,1,.5)
    row.percent:SetTextColor(.45,1,.5)
    row:SetScript("OnEnter",tooltip)
    row:SetScript("OnLeave",function() GameTooltip:Hide() end)
    row:SetScript("OnClick",function(self) openAuction(self.data) end)
    return row
end

local function alignColumns(parent,width,hasIcon)
    local x = 0
    for i,column in ipairs(columns) do
        local cell = parent[column.key]
        local padding = hasIcon and i==1 and 32 or 5
        local span = width * column.fraction
        cell:SetPoint("LEFT",parent,"LEFT",x+padding,0)
        cell:SetWidth(math.max(1,span-padding-5))
        cell:SetJustifyH(i>=3 and "RIGHT" or "LEFT")
        x = x+span
    end
end

local function budgetField(parent, previous, unit, texture, width, digits, maximum)
    local icon = parent:CreateTexture(nil,"ARTWORK")
    icon:SetTexture(texture)
    icon:SetSize(14,14)
    icon:SetPoint("LEFT",previous,"RIGHT",8,0)
    local input = CreateFrame("EditBox",nil,parent,"InputBoxTemplate")
    input:SetSize(width,24)
    input:SetPoint("LEFT",icon,"RIGHT",7,0)
    input:SetAutoFocus(false)
    input:SetNumeric(true)
    input:SetMaxLetters(digits)
    input:SetScript("OnTextChanged",function(self,userInput)
        if not userInput then return end
        local text = self:GetText()
        local number = tonumber(text) or 0
        local value = math.min(maximum,math.max(0,math.floor(number)))
        if text ~= "" and (number ~= value or not text:match("^%d+$")) then
            self:SetText(tostring(value))
        end
        UF.db[unit] = value
        UF.log(UF.currentContext(),"Budget edited","gold=%d silver=%d",UF.db.gold,UF.db.silver)
        scrollbar:SetValue(0)
        UF.draw()
    end)
    input:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    input:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    hint(input,"Shopping budget · " .. unit,"Enter a total in gold and silver to plan your purchases. Clear both fields to browse all upgrades.")
    return input
end

local function create(ah)
    panel = CreateFrame("Frame","UpgradeFinderWindow",ah)
    panel:Hide()
    panel:SetAllPoints(ah)

    -- Keep the native window title, close button, and external tabs accessible.
    local content = CreateFrame("Frame",nil,panel)
    content:SetPoint("TOPLEFT",10,-32)
    content:SetPoint("BOTTOMRIGHT",-10,7)
    content:EnableMouse(true)

    local profileLabel = label(content,"GameFontNormal")
    profileLabel:SetText("Profile")
    profileLabel:SetPoint("TOPLEFT",4,-7)
    profile = button(content,"",186,function()
        for i,p in ipairs(UF.profiles) do
            if p == UF.db.profile then
                local nextProfile = UF.profiles[i % #UF.profiles + 1]
                UF.db.profile = nextProfile
                local class = select(2, UnitClass("player"))
                if nextProfile == "Mage" or nextProfile == "Warlock" or nextProfile == UF.talentProfile(class) then
                    UF.db.manualProfile = nil
                else
                    UF.db.manualProfile = true
                end
                break
            end
        end
        scrollbar:SetValue(0)
        UF.rank("profile selected")
        UF.draw()
    end)
    profile:SetPoint("LEFT",profileLabel,"RIGHT",8,0)
    sort = button(content,"",106,function()
        UF.db.byValue = not UF.db.byValue
        scrollbar:SetValue(0)
        UF.draw()
    end)
    sort:SetPoint("LEFT",profile,"RIGHT",12,0)
    local budgetLabel = label(content,"GameFontNormal")
    budgetLabel:SetText("Shopping budget")
    budgetLabel:SetPoint("LEFT",sort,"RIGHT",16,0)
    goldInput = budgetField(content,budgetLabel,"gold","Interface\\MoneyFrame\\UI-GoldIcon",61,7,9999999)
    silverInput = budgetField(content,goldInput,"silver","Interface\\MoneyFrame\\UI-SilverIcon",30,2,99)
    goldInput:SetScript("OnTabPressed",function() silverInput:SetFocus() end)
    silverInput:SetScript("OnTabPressed",function() goldInput:SetFocus() end)
    hint(profile,"Leveling profile","Follows your class, level, and active talent tree automatically. Click to cycle and override when multiple profiles are available.")
    hint(sort,"Upgrade order","Gain puts the largest EP improvement first. Value puts the most EP per gold first.")
    scan = button(content,"Scan market",116,function()
        if UF.busy then UF.cancel() else UF.scan() end
    end)
    scan:SetPoint("TOPRIGHT",-4,0)
    summary = label(content)
    detail = label(content)
    detail:SetPoint("TOPRIGHT",-4,-33)
    detail:SetJustifyH("RIGHT")
    detail:SetWidth(235)
    summary:SetPoint("TOPLEFT",4,-33)
    summary:SetPoint("TOPRIGHT",detail,"TOPLEFT",-10,0)
    track = CreateFrame("Frame",nil,content)
    track:SetPoint("TOPLEFT",4,-52)
    track:SetPoint("TOPRIGHT",-4,-52)
    track:SetHeight(3)
    local background = track:CreateTexture(nil,"BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(.28,.23,.16,.8)
    fill = track:CreateTexture(nil,"ARTWORK")
    fill:SetHeight(3)
    track:Hide()

    planSummary = label(content,"GameFontNormal")
    planSummary:SetPoint("TOPLEFT",4,-60)
    planSummary:SetPoint("TOPRIGHT",-4,-60)
    planSummary:Hide()
    header = CreateFrame("Frame",nil,content)
    header:SetPoint("TOPLEFT",0,-60)
    header:SetPoint("TOPRIGHT",0,-60)
    header:SetHeight(24)
    local headerBackground = header:CreateTexture(nil,"BACKGROUND")
    headerBackground:SetAllPoints()
    headerBackground:SetColorTexture(.29,.22,.14,.8)
    for _,col in ipairs(columns) do
        header[col.key] = label(header,"GameFontNormal")
        header[col.key]:SetText(col.title)
    end

    footer = label(content)
    footer:SetPoint("BOTTOMLEFT",4,6)
    footer:SetPoint("BOTTOMRIGHT",-4,6)
    footer:SetJustifyH("RIGHT")
    local body = CreateFrame("Frame",nil,content,"AuctionHouseBackgroundTemplate")
    body:SetPoint("TOPLEFT",header,"BOTTOMLEFT")
    body:SetPoint("BOTTOMRIGHT",0,32)
    scrollbar = CreateFrame("Slider","UpgradeFinderResultsScrollBar",body,"UIPanelScrollBarTemplate")
    scrollbar:SetPoint("TOPRIGHT",-2,-16)
    scrollbar:SetPoint("BOTTOMRIGHT",-2,16)
    scrollbar:SetWidth(16)
    scrollbar:SetScript("OnValueChanged",nil)
    scrollbar:SetMinMaxValues(0,0)
    scrollbar:SetValueStep(1)
    scrollbar.scrollStep = 1
    scrollbar:SetObeyStepOnDrag(true)
    scrollbar:SetValue(0)
    scrollbar:SetScript("OnValueChanged",function(_,value)
        render("scroll",function() drawRows(value) end)
    end)
    body:EnableMouseWheel(true)
    body:SetScript("OnMouseWheel",scrollWheel)
    emptyState = label(body)
    emptyState:SetPoint("CENTER")
    emptyState:Hide()

    -- Resizing the AH also resizes every column and changes the number of
    -- visible rows. Reuse the existing row buttons when the window shrinks.
    local function layout(_,width,height)
        if width <= 0 or height <= 0 then return end
        visibleRows = math.max(1,math.floor(height/rowHeight))
        alignColumns(header,width-scrollbarGutter,false)
        for i=1,visibleRows do
            controls[i] = controls[i] or createRow(body,i)
            alignColumns(controls[i],width-scrollbarGutter,true)
        end
        UF.draw()
    end
    body:SetScript("OnSizeChanged",layout)
    layout(body,body:GetWidth(),body:GetHeight())
    panel:SetScript("OnShow",function()
        UF.log(UF.currentContext(),"Finder shown")
        goldInput:SetText(UF.db.gold>0 and tostring(UF.db.gold) or "")
        local silver = UF.db.silver or 0
        silverInput:SetText(silver>0 and tostring(silver) or "")
        UF.openMarket()
        UF.draw()
    end)
    panel:SetScript("OnHide",function()
        UF.log(UF.currentContext(),"Finder hidden")
    end)
    local elapsed, tick = 0, 0
    panel:SetScript("OnUpdate",function(_,dt)
        elapsed, tick = elapsed+dt, tick+dt
        if elapsed >= 30 then
            elapsed, tick = 0, 0
            UF.draw()
        elseif not displayFailed and tick >= (track:IsShown() and .05 or 1) then
            tick = 0
            render("status",drawActivity)
        end
    end)
    local tabID = "UpgradeFinder"
    local library = LibStub and LibStub("LibAHTab-1-0",true)
    if library then
        library:CreateTab(tabID,panel,"Upgrade Finder")
        entry = library:GetButton(tabID)
    else
        entry = CreateFrame("Button",nil,ah,"AuctionHouseFrameDisplayModeTabTemplate")
        entry:SetText("Upgrade Finder")
        PanelTemplates_TabResize(entry,20,nil,90)
        entry:SetPoint("TOPLEFT",ah.Tabs[#ah.Tabs],"TOPRIGHT",3,0)
        PanelTemplates_DeselectTab(entry)
        entry:SetScript("OnClick",function()
            ah:SetDisplayMode({})
            ah.displayMode = nil
            for _,tab in ipairs(ah.Tabs) do PanelTemplates_DeselectTab(tab) end
            PanelTemplates_SelectTab(entry)
            ah:SetTitle("Upgrade Finder")
            panel:Show()
        end)
        hooksecurefunc(ah,"SetDisplayMode",function()
            panel:Hide()
            PanelTemplates_DeselectTab(entry)
        end)
    end
    UF.log(UF.currentContext(),"Finder created","tab=%s coinFormatter=%s",
        library and "shared" or "native",coinAPI and "C_CurrencyInfo" or legacyCoinAPI and "global" or "text")
end

function UF.enter()
    if not AuctionHouseFrame then C_AddOns.LoadAddOn("Blizzard_AuctionHouseUI") end
    if not panel then create(AuctionHouseFrame) end
    UF.status = UF.db.cache and "Saved prices available. Select an item to check live listings." or "Scan the market to compare gear."
    entry:Show()
end
function UF.leave()
    if panel then
        panel:Hide()
        entry:Hide()
        scrollbar:SetValue(0)
        selected, sortedSource, sortedRows = nil,nil,nil
    end
end
function UF.visible()
    return panel and panel:IsVisible()
end

local logWindow, logScroll, logEdit
local function showLog()
    if not logWindow then
        logWindow = CreateFrame("Frame","UpgradeFinderLogWindow",UIParent,"BackdropTemplate")
        logWindow:SetSize(660,420)
        logWindow:SetPoint("CENTER")
        logWindow:SetFrameStrata("DIALOG")
        logWindow:EnableMouse(true)
        logWindow:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border",edgeSize=24,
            insets={left=5,right=5,top=5,bottom=5}})
        table.insert(UISpecialFrames,"UpgradeFinderLogWindow")

        local title = label(logWindow,"GameFontNormal")
        title:SetPoint("TOPLEFT",16,-17)
        title:SetText("Upgrade Finder diagnostic log")
        local instructions = label(logWindow,"GameFontHighlightSmall")
        instructions:SetPoint("BOTTOMLEFT",16,21)
        instructions:SetText("Press Ctrl+A, then Ctrl+C to copy the log.")
        local close = button(logWindow,"Close",86,function() logWindow:Hide() end)
        close:SetPoint("BOTTOMRIGHT",-16,15)

        logScroll = CreateFrame("ScrollFrame",nil,logWindow,"UIPanelScrollFrameTemplate")
        logScroll:SetPoint("TOPLEFT",16,-42)
        logScroll:SetPoint("BOTTOMRIGHT",-35,48)
        logEdit = CreateFrame("EditBox",nil,logScroll)
        logEdit:SetWidth(609)
        logEdit:SetMultiLine(true)
        logEdit:SetMaxLetters(0)
        logEdit:SetFontObject("GameFontHighlightSmall")
        logEdit:SetAutoFocus(false)
        logEdit:SetScript("OnEscapePressed",function() logWindow:Hide() end)
        logWindow:SetScript("OnHide",function() logEdit:ClearFocus() end)
        logScroll:SetScrollChild(logEdit)
    end
    logWindow:Show()
    logEdit:SetText(UF.logText())
    logEdit:SetFocus()
    logEdit:SetCursorPosition(0)
    logScroll:SetVerticalScroll(0)
    logEdit:HighlightText()
end

SLASH_UPGRADEFINDER1 = "/upgradefinder"
SlashCmdList.UPGRADEFINDER = function(message)
    if message and message:match("^%s*(%S+)%s*$") == "log" then showLog() return end
    if entry and entry:IsVisible() then
        if panel:IsShown() then closeFinder() else entry:Click() end
    else print("Upgrade Finder: visit an auctioneer to open the finder.") end
end
