local _, UF = ...
local panel, entry, scan, profile, sort, goldInput, silverInput, clearBudget
local weaponButton, boughtButton, balancedCheck
local slotButton, searchInput, searchPlaceholder, clearSearch, restoreHidden
local summary, footer, scrollbar, header, planSummary
local emptyCard, emptyIcon, emptyTitle, emptyBody, emptyAction
local detail, track, fill, displayFailed
local popupMenu, popupOwner
local footerButton, cooldownButton, infoCard
-- Marks small print that explains itself when clicked.
local infoIcon = " |TInterface\\FriendsFrame\\InformationIcon:14:14|t"
local popupItems = {}
local showingPlan = false
local selected, sortedSource, sortedCacheKey, sortedRows
local body, game, playButton
local shownRows, shownSource, shownFlow, shownPlan = {}, ""
local slotFilter, searchQuery = "all", ""
local lastByValue
local controls, results = {}, {}
local visibleRows = 1
local rowHeight = 28
local scrollbarGutter = 22
-- Blizzard shows the player's gold in the bottom left corner on every tab.
-- ElvUI keeps it there and only removes the border.
local bottomRow = {gold=164, play=160}
local coinAPI = C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString
local legacyCoinAPI = GetCoinTextureString

local function coinText(copper)
    if coinAPI then return coinAPI(copper) end
    if legacyCoinAPI then return legacyCoinAPI(copper) end
    return ("%dg %ds %dc"):format(math.floor(copper/10000),math.floor(copper/100)%100,copper%100)
end

-- What one point of upgrade score costs, rounded to fit its narrow column.
local function costText(row)
    local copper = math.floor(row.price/row.gain+.5)
    local unit = copper >= 1000000 and 10000 or copper >= 100 and 100 or 1
    copper = math.floor(copper/unit+.5)*unit
    return coinText(math.max(1,copper))
end

local function button(parent, caption, width, callback)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width,24)
    b:SetText(caption)
    b:SetScript("OnClick",callback)
    UF.skin("button",b)
    return b
end

local function label(parent, font)
    local f = parent:CreateFontString(nil,"OVERLAY",font or "GameFontHighlight")
    f:SetJustifyH("LEFT")
    f:SetWordWrap(false)
    return f
end

local function hint(control, title, text)
    -- Hooks keep the hover effect ElvUI adds to its buttons.
    control:HookScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:SetText(title)
        GameTooltip:AddLine(text,1,1,1,true)
        GameTooltip:Show()
    end)
    control:HookScript("OnLeave",function() GameTooltip:Hide() end)
end

local slotFilters = {
    {id="all", label="All slots"},
    {id="weapons", label="Weapons", slots={[16]=true,[17]=true,[18]=true}},
    {id="armor", label="Armor", slots={[1]=true,[3]=true,[5]=true,[6]=true,[7]=true,[8]=true,[9]=true,[10]=true,[15]=true}},
    {id="jewelry", label="Jewelry & Trinkets", slots={[2]=true,[11]=true,[12]=true,[13]=true,[14]=true}},
    {divider=true},
    {id="1", label="Head", slots={[1]=true}},
    {id="2", label="Neck", slots={[2]=true}},
    {id="3", label="Shoulders", slots={[3]=true}},
    {id="15", label="Back", slots={[15]=true}},
    {id="5", label="Chest", slots={[5]=true}},
    {id="9", label="Wrists", slots={[9]=true}},
    {id="10", label="Hands", slots={[10]=true}},
    {id="6", label="Waist", slots={[6]=true}},
    {id="7", label="Legs", slots={[7]=true}},
    {id="8", label="Feet", slots={[8]=true}},
    {id="rings", label="Rings", slots={[11]=true,[12]=true}},
    {id="trinkets", label="Trinkets", slots={[13]=true,[14]=true}},
    {id="16", label="Main hand", slots={[16]=true}},
    {id="17", label="Off hand", slots={[17]=true}},
    {id="18", label="Ranged", slots={[18]=true}},
}
local slotFilterById = {}
for _, f in ipairs(slotFilters) do
    if f.id then slotFilterById[f.id] = f end
end

local function hidePopup()
    if popupMenu then popupMenu:Hide() end
    if infoCard then infoCard:Hide() end
    popupOwner = nil
end

local function showPopup(owner, items, width)
    if infoCard then infoCard:Hide() end
    if popupMenu and popupMenu:IsShown() and popupOwner == owner then
        hidePopup()
        return
    end
    if not popupMenu then
        popupMenu = CreateFrame("Frame","UpgradeFinderPopupMenu",UIParent,"BackdropTemplate")
        popupMenu:SetFrameStrata("FULLSCREEN_DIALOG")
        popupMenu:EnableMouse(true)
        popupMenu:SetClampedToScreen(true)
        popupMenu:SetBackdrop({
            bgFile="Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize=14,
            insets={left=3,right=3,top=3,bottom=3},
        })
        popupMenu:SetBackdropColor(.08,.07,.06,.96)
        popupMenu:SetBackdropBorderColor(.7,.56,.34,1)
        UF.skin("menu",popupMenu)
        popupMenu:SetScript("OnHide",function() popupOwner = nil end)
    end
    popupOwner = owner
    local y = -6
    width = width or 176
    for _, btn in ipairs(popupItems) do btn:Hide() end
    for i, item in ipairs(items) do
        local btn = popupItems[i]
        if not btn then
            btn = CreateFrame("Button",nil,popupMenu)
            btn:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
            UF.skin("highlight",btn)
            btn.check = label(btn,"GameFontNormalSmall")
            btn.check:SetPoint("LEFT",8,0)
            btn.check:SetWidth(14)
            btn.text = label(btn,"GameFontHighlightSmall")
            btn.text:SetPoint("LEFT",22,0)
            btn.text:SetPoint("RIGHT",-8,0)
            btn.line = btn:CreateTexture(nil,"ARTWORK")
            btn.line:SetHeight(1)
            btn.line:SetPoint("LEFT",8,0)
            btn.line:SetPoint("RIGHT",-8,0)
            btn.line:SetColorTexture(.45,.36,.24,.65)
            UF.skin("line",btn.line)
            popupItems[i] = btn
        end
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT",4,y)
        btn:SetPoint("TOPRIGHT",-4,y)
        if item.divider then
            btn:SetHeight(8)
            btn:EnableMouse(false)
            btn.check:Hide()
            btn.text:Hide()
            btn.line:Show()
            btn:SetScript("OnClick",nil)
            y = y - 8
        else
            btn:SetHeight(20)
            btn:EnableMouse(true)
            btn.line:Hide()
            btn.check:SetText(item.checked and "*" or "")
            btn.check:SetTextColor(1,.82,.2)
            btn.check:Show()
            btn.text:SetText(item.label)
            if item.checked then
                btn.text:SetTextColor(1,.88,.45)
            else
                btn.text:SetTextColor(.95,.92,.86)
            end
            btn.text:Show()
            btn:SetScript("OnClick",function()
                hidePopup()
                item.onClick()
            end)
            y = y - 20
        end
        btn:Show()
    end
    popupMenu:SetSize(width, -y + 6)
    popupMenu:ClearAllPoints()
    popupMenu:SetPoint("TOPLEFT",owner,"BOTTOMLEFT",0,-2)
    popupMenu:Show()
end

local function setEntryActive(active)
    if not entry then return end
    if active then
        if type(entry.LockHighlight) == "function" then entry:LockHighlight() end
    else
        if type(entry.UnlockHighlight) == "function" then entry:UnlockHighlight() end
    end
end

local function closeFinder()
    hidePopup()
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
    panel:Hide()
    setEntryActive(false)
end

local function openAuction(row)
    if not C_AuctionHouse.IsThrottledMessageSystemReady() then
        UF.warn("The Auction House is busy right now. Click the item again in a moment.")
        return
    end
    selected = row
    UF.opened = row
    closeFinder()
    local ah = AuctionHouseFrame
    ah:GetCategoriesList():SetSelectedCategory(nil)
    ah:SetSearchText(row.name)
    ah.SearchBar:StartSearch()
end

local function handleRowClick(row, mouseButton)
    if not row then return end
    hidePopup()
    if row.owned and not (IsShiftKeyDown and IsShiftKeyDown()) and not (IsControlKeyDown and IsControlKeyDown()) then
        UF.warn("You already bought this item. It's part of the plan at no extra cost.")
        return
    end
    if mouseButton == "RightButton" then
        UF.ignoreItem(row)
        return
    end
    if IsShiftKeyDown and IsShiftKeyDown() and ChatEdit_InsertLink then
        ChatEdit_InsertLink(row.link)
        return
    end
    if IsControlKeyDown and IsControlKeyDown() and DressUpItemLink then
        DressUpItemLink(row.link)
        return
    end
    openAuction(row)
end

local function tooltip(b)
    if not b.data then return end
    local r = b.data
    GameTooltip:SetOwner(b,"ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(r.link)
    GameTooltip:AddLine(" ")
    local waiting = false
    for _, bought in ipairs(UF.db.bought) do waiting = waiting or bought.link == r.old end
    GameTooltip:AddLine("Replaces: " .. (r.old or "Empty slot") .. (waiting and " (bought, not equipped yet)" or ""), 1,.82,.4,true)
    if r.off then GameTooltip:AddLine("Also unequips: " .. r.off, 1,.82,.4,true) end
    if r.moved then
        GameTooltip:AddLine(("Moves %s from %s to %s"):format(r.moved.link,
            UF.slotNames[r.moved.from],UF.slotNames[r.moved.to]),1,.82,.4,true)
    end
    local modeTag = UF.balanced() and " · Balanced stats" or ""
    GameTooltip:AddLine(("%+.2f upgrade score (%s%s)"):format(r.gain, UF.profileLabel or "", modeTag),.4,1,.5)
    if r.percent then
        GameTooltip:AddLine(("%+.1f%% stronger than replaced gear"):format(r.percent),.4,1,.5)
    end
    if r.setNote then
        local color = r.setNote:find("Breaks", 1, true) and {1,.65,.25} or {.4,1,.5}
        GameTooltip:AddLine(r.setNote, color[1], color[2], color[3], true)
    end
    if r.effectNote then
        GameTooltip:AddLine(r.effectNote, 1,.82,.4, true)
    end
    if r.owned then
        GameTooltip:AddLine("Already bought. Equip it with the rest of this plan.",.8,.8,.8,true)
        GameTooltip:Show()
        return
    end
    GameTooltip:AddLine("Cost per point: " .. costText(r),.8,.8,.8)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Left-click: Search on Buy tab", .8,.8,.8)
    GameTooltip:AddLine("Shift-click: Link in chat  •  Ctrl-click: Preview", .7,.7,.7)
    GameTooltip:AddLine("Right-click: Hide item", .7,.7,.7)
    GameTooltip:Show()
end

local function activeSort(db)
    if lastByValue ~= nil and db.byValue ~= lastByValue then
        db.sortKey = db.byValue and "value" or "gain"
        db.sortAsc = false
    end
    lastByValue = db.byValue
    local key = db.sortKey or (db.byValue and "value" or "gain")
    local asc = db.sortAsc
    if asc == nil then asc = key == "price" or key == "name" or key == "slot" end
    return key, asc
end

local function matchesFilters(row)
    if UF.ignored and UF.ignored[row.link] then return false end
    local sf = slotFilterById[slotFilter]
    if sf and sf.slots and not sf.slots[row.slot] then return false end
    if searchQuery ~= "" then
        local name = (row.name or ""):lower()
        if not name:find(searchQuery, 1, true) then return false end
    end
    return true
end

-- Comparisons and plans publish new row tables. A tab switch or footer
-- refresh only needs to repaint the visible buttons.
local function ordered(rows, sortKey, sortAsc)
    local cacheKey = table.concat({
        sortKey, tostring(sortAsc), slotFilter, searchQuery, tostring(UF.ignoredCount or 0)
    }, "\0")
    if rows ~= sortedSource or cacheKey ~= sortedCacheKey then
        local filtered = {}
        for _, row in ipairs(rows) do
            if matchesFilters(row) then filtered[#filtered+1] = row end
        end
        sortedRows = UF.shortlist(filtered, sortKey, sortAsc)
        -- New results for the same view keep the clicked item highlighted.
        local link = selected and cacheKey == sortedCacheKey and selected.link
        selected = nil
        for _, row in ipairs(link and sortedRows or {}) do
            if row.link == link then selected = row break end
        end
        sortedSource, sortedCacheKey = rows, cacheKey
    end
    return sortedRows
end

local function setEmptyState(title, bodyText, actionLabel, actionCallback, iconPath)
    emptyTitle:SetText(title)
    emptyBody:SetText(bodyText)
    emptyIcon:SetTexture(iconPath or "Interface\\AddOns\\UpgradeFinder\\Icon")
    if actionLabel and actionCallback then
        emptyAction:SetText(actionLabel)
        emptyAction:SetScript("OnClick", actionCallback)
        emptyAction:Show()
    else
        emptyAction:Hide()
    end
    emptyCard:Show()
end

local function showBudget()
    local gold, silver = UF.db.gold, UF.db.silver or 0
    goldInput:SetText(gold > 0 and tostring(gold) or "")
    silverInput:SetText(silver > 0 and tostring(silver) or "")
end

local function clearBudgetValues()
    UF.setBudget(0)
    showBudget()
    goldInput:ClearFocus()
    silverInput:ClearFocus()
    UF.log(UF.currentContext(),"Budget cleared")
    scrollbar:SetValue(0)
    UF.draw()
end

local function resetAllFilters()
    slotFilter = "all"
    searchQuery = ""
    if searchInput then
        searchInput:SetText("")
        searchInput:ClearFocus()
    end
    if UF.ignoredCount > 0 then
        UF.clearIgnored()
    else
        scrollbar:SetValue(0)
        UF.draw()
    end
end

local function hasActiveFilter()
    return slotFilter ~= "all" or searchQuery ~= "" or (UF.ignoredCount or 0) > 0
end

local function grouped(number)
    local text = tostring(number):reverse():gsub("(%d%d%d)","%1,"):reverse()
    return (text:gsub("^,",""))
end

local function agoText(seconds)
    local minutes = math.floor(math.max(0,seconds)/60)
    if minutes < 1 then return "just now" end
    local count, unit = minutes, "minute"
    if minutes >= 14*1440 then count, unit = math.floor(minutes/10080), "week"
    elseif minutes >= 1440 then count, unit = math.floor(minutes/1440), "day"
    elseif minutes >= 60 then count, unit = math.floor(minutes/60), "hour" end
    return ("%d %s%s ago"):format(count,unit,count == 1 and "" or "s")
end

local function priceSource()
    local cache = UF.currentPrices()
    if not cache then return UF.loading() and "" or "No saved scan yet" end
    local text
    if UF.preview then
        local function day(age)
            return age == 0 and "today" or age == 1 and "yesterday" or ("%d days ago"):format(age)
        end
        local newest, oldest = UF.preview.newestAge or 0, UF.preview.oldestAge or 0
        text = "Estimated from Auctionator (" .. (newest == oldest and day(newest) or
            day(oldest) .. " to " .. day(newest)) .. ")"
    else
        text = "Updated " .. agoText(time()-cache.at)
    end
    if cache.total then text = text .. ("  •  %s auctions scanned"):format(grouped(cache.total)) end
    local missing = (UF.unresolved or 0) + (cache.missing or 0)
    if missing > 0 and not UF.loading() then text = text .. ("  •  %s didn't load"):format(grouped(missing)) end
    return text
end

-- Plain-language version of everything the footer says.
local function footerDetails()
    local parts = {}
    local cache = UF.currentPrices()
    if not cache then return "Scan the market to load prices." end
    if UF.preview then
        parts[#parts+1] = "|cffffd100Estimated prices|r\nThese come from Auctionator's price history, not live listings. Scan the market for current prices."
    else
        parts[#parts+1] = ("|cffffd100Saved prices|r\nYour last scan was %s. Some items may have sold since then. Click an item to see its live listings."):format(
            agoText(time()-cache.at))
    end
    if not showingPlan and #results ~= #shownRows then
        parts[#parts+1] = ("|cffffd100Filtered list|r\nShowing %s of %s upgrades because of your slot filter, search or hidden items."):format(
            grouped(#results),grouped(#shownRows))
    end
    if not UF.loading() then
        local missing, total = cache.missing or 0, cache.total or 0
        if missing > 0 and total > 0 then
            local share = missing/total*100
            parts[#parts+1] = ("|cffffd100Auctions that didn't load|r\nThe game server never sent full details for %s of %s auctions (%s), even after several tries. This is common in big scans and doesn't mean the addon is broken. The rest loaded normally.\n\nAn upgrade could be among the missing ones. A later scan may load them."):format(
                grouped(missing),grouped(total),share < .1 and "under 0.1%" or ("%.1f%%"):format(share))
        end
        local unresolved = UF.unresolved or 0
        if unresolved > 0 then
            parts[#parts+1] = ("|cffffd100Items without stats|r\nThe game didn't load the stats of %s item%s, so %s left out of the list. Upgrade Finder tries again the next time it compares gear."):format(
                grouped(unresolved),unresolved == 1 and "" or "s",unresolved == 1 and "it was" or "they were")
        end
    end
    return table.concat(parts,"\n\n")
end

local cooldownDetails = "|cffffd100Why is there a timer?|r\nA fresh scan downloads every auction on the Auction House again, so you get current prices and new listings. Blizzard only allows a full scan about once every 15 minutes, and scans by other addons such as Auctionator count too. Upgrade Finder can't skip the wait.\n\n|cffffd100What can I do meanwhile?|r\nYour current list still works. Clicking an item always shows its live listings. Clicking Scan market before the timer ends compares your gear using the last download instead of getting new prices."

-- Explain a line of small print next to it. Clicking it again closes the card.
local function toggleInfo(owner, text)
    local open = infoCard and infoCard:IsShown() and infoCard.owner == owner
    hidePopup()
    if open then return end
    if not infoCard then
        infoCard = CreateFrame("Frame","UpgradeFinderInfoCard",panel,"BackdropTemplate")
        infoCard:SetFrameStrata("FULLSCREEN_DIALOG")
        infoCard:SetClampedToScreen(true)
        infoCard:EnableMouse(true)
        infoCard:SetBackdrop({
            bgFile="Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize=14,
            insets={left=3,right=3,top=3,bottom=3},
        })
        infoCard:SetBackdropColor(.08,.07,.06,.96)
        infoCard:SetBackdropBorderColor(.7,.56,.34,1)
        UF.skin("menu",infoCard)
        infoCard:SetWidth(360)
        infoCard.text = label(infoCard,"GameFontHighlightSmall")
        infoCard.text:SetWordWrap(true)
        infoCard.text:SetPoint("TOPLEFT",12,-12)
        infoCard.text:SetWidth(336)
        infoCard:SetScript("OnMouseDown",hidePopup)
    end
    infoCard.owner = owner
    infoCard:ClearAllPoints()
    if owner == footerButton then infoCard:SetPoint("BOTTOMRIGHT",owner,"TOPRIGHT",0,4)
    else infoCard:SetPoint("TOPRIGHT",owner,"BOTTOMRIGHT",0,-4) end
    infoCard.text:SetText(text)
    infoCard:SetHeight((infoCard.text:GetStringHeight() or 0)+24)
    infoCard:Show()
end

-- Comparisons publish rows many times while item details load. Showing each
-- one would move items around under the cursor. The list on screen changes at
-- most twice per flow: once for the first full list, and once when it is final.
local function holdRows()
    local flow, ready = UF.listState()
    if not flow or (ready and shownFlow ~= flow) then
        shownRows, shownFlow, shownSource = UF.rows, flow, priceSource()
    end
end

local function visibleOffers(db)
    holdRows()
    -- Spending the whole budget keeps the plan open instead of listing
    -- every upgrade the player has no gold left for.
    local available = UF.budget()
    local planning = available > 0 or db.spentOut == true
    if showingPlan ~= planning then
        showingPlan = planning
        if not planning then
            UF.shoppingPlan(0)
            shownPlan = nil
        end
        planSummary:SetShown(planning)
        local top = planning and -108 or -84
        header:SetPoint("TOPLEFT",0,top)
        header:SetPoint("TOPRIGHT",0,top)
    end
    emptyCard:Hide()
    local loading = UF.loading()
    local function showLoading()
        setEmptyState("Looking for upgrades…",
            "This can take a minute. You can use the other Auction House tabs, and a chat message will tell you when it's done.",
            "Play Flappy Gryphon", function() game.play() end, "Interface\\Icons\\INV_Misc_PocketWatch_01")
    end
    local sortKey, sortAsc = activeSort(db)
    if not planning then
        local list = ordered(shownRows, sortKey, sortAsc)
        if #list == 0 then
            if not db.profile then
                setEmptyState("No profile available",
                    "Profiles cover levels 1–60. Switch to a character in that range to compare gear.",
                    nil, nil, "Interface\\Icons\\INV_Misc_Book_09")
            elseif #shownRows == 0 and loading then
                showLoading()
            elseif not UF.currentPrices() then
                setEmptyState("Ready to find upgrades",
                    "Scan the Auction House to compare listed gear against what you're wearing.",
                    "Scan market", function() UF.scan() end, "Interface\\AddOns\\UpgradeFinder\\Icon")
            elseif #shownRows > 0 then
                setEmptyState("No matching upgrades",
                    "None of the available upgrades match your current slot filter, search, or hidden items.",
                    "Reset filters", resetAllFilters, "Interface\\Icons\\INV_Misc_Spyglass_03")
            elseif (UF.unresolved or 0) > 0 then
                setEmptyState("No upgrades found",
                    "Nothing beats your equipped gear so far, but some items couldn't be checked. Reopen the Auction House to try them again.",
                    nil, nil, "Interface\\Icons\\INV_Misc_Spyglass_03")
            else
                setEmptyState("Your gear is looking great!",
                    "No listed items beat your currently equipped gear for this profile.",
                    nil, nil, "Interface\\Icons\\Spell_Holy_GreaterBlessingofKings")
            end
        end
        return list
    end

    if not db.profile or (not UF.currentPrices() and not loading) then
        shownPlan = nil
        planSummary:SetText(db.profile and "Scan the market first to build a shopping plan."
            or "No leveling profile is available for this character.")
        if db.profile then
            setEmptyState("Scan to build your plan",
                "Run a market scan first so Upgrade Finder can pick the strongest combo for your budget.",
                "Scan market", function() UF.scan() end, "Interface\\AddOns\\UpgradeFinder\\Icon")
        end
        return {}
    end
    -- Plans follow the same rule as the list: one early plan per flow, then the
    -- final one. Until a replacement is ready, the current plan stays put.
    local flow, ready = UF.listState()
    local ignored = UF.ignoredCount or 0
    local same = shownPlan and shownPlan.budget == available and shownPlan.ignored == ignored
    if not (flow and same and shownPlan.flow == flow) and (not flow or ready) then
        local plan, spent, gain, done = UF.shoppingPlan(available)
        if done then
            shownPlan = {rows=plan,spent=spent,gain=gain,budget=available,ignored=ignored,flow=flow}
            same = true
        end
    end
    if not same then planSummary:SetText("Building your plan…") end
    if not shownPlan then
        if loading then showLoading() end
        return {}
    end
    if same then
        planSummary:SetText(("%s   •   Total %s   •   +%.1f score   •   %s left"):format(
            loading and "Draft plan" or "Best plan", coinText(shownPlan.spent), shownPlan.gain,
            coinText(available-shownPlan.spent)))
    end
    local list = ordered(shownPlan.rows, sortKey, sortAsc)
    if #shownPlan.rows == 0 then
        if loading then
            showLoading()
        elseif same and db.spentOut then
            setEmptyState("Budget spent",
                "Raise your budget to plan more purchases, or clear it to browse all individual upgrades.",
                "Clear budget", clearBudgetValues, "Interface\\Icons\\INV_Misc_Coin_02")
        elseif same then
            setEmptyState("No upgrades fit your budget",
                "Try raising your budget, or clear it to browse all individual upgrades.",
                "Clear budget", clearBudgetValues, "Interface\\Icons\\INV_Misc_Coin_02")
        end
    elseif #list == 0 and hasActiveFilter() then
        setEmptyState("No planned items match filter",
            "Your budget plan has items, but they are hidden by your current slot or search filter.",
            "Reset filters", resetAllFilters, "Interface\\Icons\\INV_Misc_Spyglass_03")
    end
    return list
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
            b.price:SetText(r.owned and "Bought" or coinText(r.price))
            b.cost:SetText(r.owned and "—" or costText(r))
            b:Show()
            if refreshTip then tooltip(b) end
        else
            b:Hide()
            if refreshTip then GameTooltip:Hide() end
        end
    end
end

local colors = {
    work={1,.82,.2}, success={.4,1,.5},
    warning={1,.65,.25}, error={1,.35,.3}, idle={1,1,1},
}

local lastActivityMsg, lastActivityTone, lastDetailText
local purchaseMessage
local function drawActivity()
    local message, tone, started, progress = UF.activity()
    if purchaseMessage and message == purchaseMessage and showingPlan and shownPlan and shownPlan.budget == UF.budget() then
        for _, row in ipairs(results) do
            if not row.owned then
                message = ("%s Next in plan: %s, %s."):format(message,row.name,coinText(row.price))
                break
            end
        end
    end
    local color = colors[tone]
    if message ~= lastActivityMsg then
        lastActivityMsg = message
        summary:SetText(message)
    end
    if tone ~= lastActivityTone then
        lastActivityTone = tone
        summary:SetTextColor(unpack(color))
        fill:SetColorTexture(color[1],color[2],color[3],1)
    end
    track:SetShown(started ~= nil)
    cooldownButton:SetShown(not started and UF.scanCooldown() > 0)
    if started then
        local elapsed = GetTime()-started
        local width = track:GetWidth()
        local offset, fraction, prefix = 0, .2, ""
        if progress then
            fraction = progress
            prefix = ("%d%%  •  "):format(math.floor(fraction*100))
        else
            offset = (1-fraction) * (.5-.5*math.cos(elapsed*3))
        end
        local nextDetail = prefix .. ("%ds"):format(elapsed)
        if nextDetail ~= lastDetailText then
            lastDetailText = nextDetail
            detail:SetText(nextDetail)
        end
        fill:SetPoint("LEFT",track,"LEFT",width*offset,0)
        fill:SetWidth(math.max(1,width*fraction))
        fill:SetShown(fraction > 0)
    else
        local wait = UF.scanCooldown()
        local nextDetail = wait > 0 and ("Fresh scan in %dm %02ds"):format(math.floor(wait/60),wait%60) .. infoIcon or ""
        if nextDetail ~= lastDetailText then
            lastDetailText = nextDetail
            detail:SetText(nextDetail)
        end
    end
end

local columns = {
    {key="name", sort="name", title="Item", fraction=.40},
    {key="slot", sort="slot", title="Replaces", fraction=.14},
    {key="points", sort="gain", title="Score", fraction=.10},
    {key="percent", sort="percent", title="Upgrade", fraction=.11},
    {key="price", sort="price", title="Buyout", fraction=.15},
    {key="cost", sort="value", title="Cost/pt", fraction=.10,
        help="Gold paid for each point of upgrade score. Lower is better. Click to put the best value first. Click again to reverse the order."},
}

local weaponCaptions = {any="Any", ["1h"]="1H", ["2h"]="2H", shield="1H + shield"}

local function updateHeaderArrows(sortKey, sortAsc)
    for _, col in ipairs(columns) do
        local cell = header[col.key]
        if cell and cell.arrow then
            if col.sort == sortKey then
                cell.arrow:Show()
                -- Best value first means the lowest cost per point on top.
                if sortAsc ~= (col.sort == "value") then
                    cell.arrow:SetTexCoord(0, 0.5625, 1, 0)
                else
                    cell.arrow:SetTexCoord(0, 0.5625, 0, 1)
                end
                cell.label:SetTextColor(1,.95,.7)
            else
                cell.arrow:Hide()
                cell.label:SetTextColor(1,.82,0)
            end
        end
    end
end

local function draw()
    local db = UF.db
    local profileCaption = db.profile and ("%s  ·  Lv. %d"):format(UF.profileLabel,UnitLevel("player")) or "No profile available"
    profile:SetText(profileCaption)
    profile:SetEnabled(db.profile ~= nil)
    if profile.arrow then profile.arrow:SetShown(db.profile ~= nil) end

    local sortKey, sortAsc = activeSort(db)
    sort:SetText(sortKey == "value" and "Sort: Best value" or "Sort: Top gain")
    updateHeaderArrows(sortKey, sortAsc)

    local hasBudget = UF.budget() > 0 or db.spentOut == true
    clearBudget:SetShown(hasBudget)

    local sf = slotFilterById[slotFilter]
    slotButton:SetText("Slot: " .. (sf and sf.label or "All slots"))
    if searchPlaceholder then searchPlaceholder:SetShown(searchQuery == "") end
    clearSearch:SetShown(searchQuery ~= "")
    weaponButton:SetShown(db.profile ~= nil and select(2,UnitClass("player")) ~= "ROGUE")
    weaponButton:SetText("Weapons: " .. weaponCaptions[UF.weaponStyle()])
    if balancedCheck then
        local showBalanced = db.profile ~= nil
        local isBalanced = UF.balanced()
        balancedCheck:SetShown(showBalanced)
        balancedCheck:SetChecked(isBalanced)
        if balancedCheck.text then
            if isBalanced then balancedCheck.text:SetTextColor(1,.82,.2)
            else balancedCheck.text:SetTextColor(.92,.90,.86) end
        end
        if balancedCheck.sep then
            balancedCheck.sep:SetShown(showBalanced)
            balancedCheck.sep:ClearAllPoints()
            balancedCheck.sep:SetPoint("LEFT",weaponButton:IsShown() and weaponButton or searchInput,"RIGHT",8,0)
        end
        balancedCheck:ClearAllPoints()
        balancedCheck:SetPoint("LEFT",balancedCheck.sep or (weaponButton:IsShown() and weaponButton or searchInput),"RIGHT",6,0)
    end
    local bought = #db.bought
    boughtButton:SetShown(bought > 0)
    boughtButton:SetText(("Bought (%d)"):format(bought))
    local hidden = UF.ignoredCount or 0
    restoreHidden:ClearAllPoints()
    restoreHidden:SetPoint("TOPRIGHT",bought > 0 and -114 or -4,-30)
    -- Beside Bought, use a compact action caption so it never crowds Balanced stats.
    restoreHidden:SetWidth(bought > 0 and 90 or 142)
    restoreHidden:SetShown(hidden > 0)
    if hidden > 0 then
        restoreHidden:SetText((bought > 0 and "Restore (%d)" or "Hidden (%d) · Restore"):format(hidden))
    end

    scan:SetText(UF.busy and "Cancel scan" or "Scan market")
    results = visibleOffers(db)
    local maxOffset = math.max(0,#results-visibleRows)
    local offset = math.min(scrollbar:GetValue(),maxOffset)
    scrollbar:SetMinMaxValues(0,maxOffset)
    scrollbar:SetValue(offset)
    scrollbar:SetShown(maxOffset > 0)
    -- The status line already counts every upgrade. Only add what it doesn't say.
    local count = ""
    if showingPlan then
        count = ("%d planned item%s"):format(#results,#results == 1 and "" or "s")
    elseif #results ~= #shownRows then
        count = ("Showing %d of %d"):format(#results,#shownRows)
    end
    footer:SetText(count .. (count ~= "" and shownSource ~= "" and "  •  " or "") .. shownSource .. (shownSource ~= "" and infoIcon or ""))
    footerButton:SetShown(shownSource ~= "")
    footerButton:SetWidth(math.max(1,math.min(footer:GetWidth(),footer:GetStringWidth() or 0)))
    local offerGame = UF.loading() and not game:IsShown() and not emptyCard:IsShown()
    playButton:SetShown(offerGame)
    footer:SetPoint("BOTTOMLEFT",bottomRow.gold+(offerGame and bottomRow.play+8 or 0),6)
    if game:IsShown() then game.refresh() end
    -- Rows waiting to be replaced after a gear or profile change are dimmed.
    local flow, _, current = UF.listState()
    body:SetAlpha(flow and not current and #results > 0 and .5 or 1)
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
    lastActivityMsg, lastActivityTone, lastDetailText = nil, nil, nil
    track:Hide()
    detail:SetText("")
    summary:SetTextColor(unpack(colors.error))
    summary:SetText("Something went wrong updating the list. Type /upgradefinder log for details.")
end

function UF.draw(context)
    if panel and panel:IsShown() then render("draw",draw,context) end
end

local function scrollWheel(_,delta)
    scrollbar:SetValue(scrollbar:GetValue()-delta)
end

local function createRow(body,index)
    local row = CreateFrame("Button",nil,body)
    row:SetPoint("TOPLEFT",0,-(index-1)*rowHeight)
    row:SetPoint("TOPRIGHT",-scrollbarGutter,-(index-1)*rowHeight)
    row:SetHeight(rowHeight)
    row:RegisterForClicks("LeftButtonUp","RightButtonUp")
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel",scrollWheel)
    local background = row:CreateTexture(nil,"BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(.8,.64,.39,index%2 == 0 and .09 or .03)
    UF.skin("stripe",background,index)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    UF.skin("highlight",row)
    row.icon = row:CreateTexture(nil,"ARTWORK")
    row.icon:SetPoint("LEFT",4,0)
    row.icon:SetSize(22,22)
    UF.skin("icon",row.icon)
    for _,column in ipairs(columns) do row[column.key] = label(row) end
    row.points:SetTextColor(.45,1,.5)
    row.percent:SetTextColor(.45,1,.5)
    row:SetScript("OnEnter",tooltip)
    row:SetScript("OnLeave",function() GameTooltip:Hide() end)
    row:SetScript("OnClick",function(self, mouseButton) handleRowClick(self.data, mouseButton) end)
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
        if cell.SetJustifyH then cell:SetJustifyH(i>=3 and "RIGHT" or "LEFT") end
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
    UF.skin("input",input)
    input:SetScript("OnTextChanged",function(self,userInput)
        if not userInput then return end
        local text = self:GetText()
        local number = tonumber(text) or 0
        local value = math.min(maximum,math.max(0,math.floor(number)))
        if text ~= "" and (number ~= value or not text:match("^%d+$")) then
            self:SetText(tostring(value))
        end
        UF.db[unit] = value
        UF.db.copper, UF.db.spentOut = nil,nil
        UF.log(UF.currentContext(),"Budget edited","gold=%d silver=%d",UF.db.gold,UF.db.silver)
        scrollbar:SetValue(0)
        UF.draw()
    end)
    input:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    input:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    hint(input,"Budget (" .. unit .. ")","Enter how much you want to spend to get the best combo of upgrades. Leave both blank to browse all upgrades.")
    return input
end

local function openProfileMenu(owner)
    if not UF.db.profile then return end
    local class = select(2, UnitClass("player"))
    local items = {}
    if #UF.profiles > 1 then
        items[#items+1] = {
            label = "Auto (from talents)",
            checked = not UF.db.manualProfile,
            onClick = function()
                UF.db.manualProfile = nil
                if class == "MAGE" then UF.db.profile = "Mage"
                elseif class == "WARLOCK" then UF.db.profile = "Warlock"
                else UF.db.profile = UF.talentProfile(class) or UF.profiles[1] end
                scrollbar:SetValue(0)
                UF.rank("profile selected")
                UF.draw()
            end,
        }
        items[#items+1] = {divider = true}
        for _, p in ipairs(UF.profiles) do
            local isAutoBase = (p == "Mage" or p == "Warlock")
            if not isAutoBase then
                local target = p
                items[#items+1] = {
                    label = target,
                    checked = UF.db.manualProfile and UF.db.profile == target,
                    onClick = function()
                        UF.db.profile = target
                        UF.db.manualProfile = true
                        scrollbar:SetValue(0)
                        UF.rank("profile selected")
                        UF.draw()
                    end,
                }
            end
        end
        items[#items+1] = {divider = true}
    end
    local goal, autoGoal = UF.goal()
    local function addGoal(id, caption, checked)
        items[#items+1] = {
            label = caption,
            checked = checked,
            onClick = function()
                scrollbar:SetValue(0)
                UF.setGoal(id)
                UF.draw()
            end,
        }
    end
    addGoal(nil, "Goal: Auto (by level)", autoGoal)
    addGoal("solo", "Goal: Solo & Questing", not autoGoal and goal == "solo")
    addGoal("dungeon", "Goal: Dungeon & Raid (boss caps)", not autoGoal and goal == "dungeon")
    showPopup(owner, items, 224)
end

local shieldClasses = {PALADIN=true, SHAMAN=true, WARRIOR=true}
local function openWeaponMenu(owner)
    local style, automatic = UF.weaponStyle()
    local items = {
        {label=UF.db.profile == "Protection" and "Auto (one-hand + shield)" or "Auto (any weapon)",
            checked=automatic, onClick=function() UF.setWeaponStyle(nil) UF.draw() end},
        {divider=true},
    }
    local function add(id, caption)
        items[#items+1] = {label=caption, checked=not automatic and style == id, onClick=function()
            UF.setWeaponStyle(id)
            UF.draw()
        end}
    end
    if shieldClasses[select(2,UnitClass("player"))] then add("shield","One-hand + shield") end
    add("1h","One-handed only")
    add("2h","Two-handed only")
    add("any","Any weapon")
    showPopup(owner,items,190)
end

local function openBoughtMenu(owner)
    local items = {}
    for _, bought in ipairs(UF.db.bought) do
        items[#items+1] = {label="Remove " .. bought.name, onClick=function() UF.removeBought(bought) end}
    end
    if #items > 1 then
        items[#items+1] = {divider=true}
        items[#items+1] = {label="Remove all", onClick=function() UF.removeBought() end}
    end
    showPopup(owner,items,280)
end

local function openSlotMenu(owner)
    local items = {}
    for _, f in ipairs(slotFilters) do
        if f.divider then
            items[#items+1] = {divider = true}
        else
            local id = f.id
            items[#items+1] = {
                label = f.label,
                checked = slotFilter == id,
                onClick = function()
                    slotFilter = id
                    scrollbar:SetValue(0)
                    UF.draw()
                end,
            }
        end
    end
    showPopup(owner, items)
end

-- Separate from create, which is at Lua's limit of 60 upvalues.
local function createFooter(content)
    local sep = content:CreateTexture(nil,"ARTWORK")
    sep:SetSize(1,16)
    sep:SetColorTexture(.45,.36,.24,.65)
    UF.skin("line",sep)

    local function showBalancedTooltip(self)
        local class = select(2,UnitClass("player"))
        local level = UnitLevel("player")
        local goal = UF.goal()
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:SetText("Balanced stats")
        GameTooltip:AddLine(UF.balancedSummary(class, UF.profileLabel, level),1,1,1,true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Unchecked: pure throughput weights. Checked: favors sustain, survival, and leveling niceties while keeping weapon upgrades strong.",.8,.8,.8,true)
        if UF.balanced() and (goal == "dungeon" or (goal == "auto" and level >= 58)) then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Note: Balanced stats is still active alongside Dungeon & Raid caps. Uncheck it when shopping for pure raid DPS.",1,.65,.25,true)
        end
        GameTooltip:Show()
    end

    balancedCheck = CreateFrame("CheckButton",nil,content,"UICheckButtonTemplate")
    balancedCheck:SetSize(24,24)
    balancedCheck:SetPoint("LEFT",sep,"RIGHT",6,0)
    UF.skin("checkbox",balancedCheck)
    local balancedText = label(balancedCheck,"GameFontHighlightSmall")
    balancedText:SetPoint("LEFT",balancedCheck,"RIGHT",2,0)
    balancedText:SetText("Balanced stats")
    balancedCheck.text = balancedText
    balancedCheck.sep = sep
    balancedCheck:SetHitRectInsets(0,-math.max(92,math.ceil((balancedText:GetStringWidth() or 86)+8)),0,0)
    balancedCheck:SetScript("OnClick",function(self)
        hidePopup()
        UF.setBalanced(self:GetChecked())
        scrollbar:SetValue(0)
        UF.draw()
        if GameTooltip:IsOwned(self) then showBalancedTooltip(self) end
    end)
    balancedCheck:HookScript("OnEnter",showBalancedTooltip)
    balancedCheck:HookScript("OnLeave",function() GameTooltip:Hide() end)

    boughtButton.arrow = boughtButton:CreateTexture(nil,"OVERLAY")
    boughtButton.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    boughtButton.arrow:SetTexCoord(0, 0.5625, 0, 1)
    boughtButton.arrow:SetSize(8,6)
    boughtButton.arrow:SetPoint("RIGHT",-7,0)

    profile:HookScript("OnEnter",function(self)
        if UF.balanced() and GameTooltip:IsOwned(self) then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Balanced stats is on — favoring sustain & survival.",1,.82,.2,true)
            GameTooltip:Show()
        end
    end)

    footer = label(content)
    footer:SetPoint("BOTTOMLEFT",bottomRow.gold,6)
    footer:SetPoint("BOTTOMRIGHT",-4,6)
    footer:SetJustifyH("RIGHT")
    local function explain(name, text, getDetails)
        local control = CreateFrame("Button",name,content)
        control:SetScript("OnClick",function(self) toggleInfo(self,getDetails()) end)
        control:SetScript("OnEnter",function() text:SetTextColor(1,.82,0) end)
        control:SetScript("OnLeave",function() text:SetTextColor(1,1,1) end)
        control:SetScript("OnHide",function() text:SetTextColor(1,1,1) end)
        return control
    end
    footerButton = explain("UpgradeFinderFooter",footer,footerDetails)
    footerButton:SetPoint("BOTTOMRIGHT",-4,2)
    footerButton:SetHeight(24)
    cooldownButton = explain("UpgradeFinderCooldown",detail,function() return cooldownDetails end)
    cooldownButton:SetPoint("TOPRIGHT",detail,"TOPRIGHT",0,3)
    cooldownButton:SetSize(210,20)
    playButton = button(content,"Play Flappy Gryphon",bottomRow.play,function()
        hidePopup()
        game.play()
        UF.draw()
    end)
    playButton:SetPoint("BOTTOMLEFT",bottomRow.gold,2)
    playButton:Hide()
    hint(playButton,"Flappy Gryphon","A quick game while you wait. Click or press Space to flap, fly through the gaps and grab coins. Your results stay put until you close it.")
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
    content:SetScript("OnMouseDown",hidePopup)

    -- Row 1: Profile dropdown, Sort toggle, Budget + Clear, Scan market
    local profileLabel = label(content,"GameFontNormal")
    profileLabel:SetText("Profile")
    profileLabel:SetPoint("TOPLEFT",4,-7)
    profile = button(content,"",186,function(self)
        openProfileMenu(self)
    end)
    profile:SetPoint("LEFT",profileLabel,"RIGHT",8,0)
    profile.arrow = profile:CreateTexture(nil,"OVERLAY")
    profile.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    profile.arrow:SetTexCoord(0, 0.5625, 0, 1)
    profile.arrow:SetSize(8,6)
    profile.arrow:SetPoint("RIGHT",-8,0)

    sort = button(content,"",122,function()
        hidePopup()
        local key = activeSort(UF.db)
        if key == "value" then
            UF.db.byValue = false
            UF.db.sortKey = "gain"
        else
            UF.db.byValue = true
            UF.db.sortKey = "value"
        end
        UF.db.sortAsc = false
        lastByValue = UF.db.byValue
        scrollbar:SetValue(0)
        UF.draw()
    end)
    sort:SetPoint("LEFT",profile,"RIGHT",10,0)

    local budgetLabel = label(content,"GameFontNormal")
    budgetLabel:SetText("Budget")
    budgetLabel:SetPoint("LEFT",sort,"RIGHT",14,0)
    goldInput = budgetField(content,budgetLabel,"gold","Interface\\MoneyFrame\\UI-GoldIcon",58,7,9999999)
    silverInput = budgetField(content,goldInput,"silver","Interface\\MoneyFrame\\UI-SilverIcon",28,2,99)
    goldInput:SetScript("OnTabPressed",function() silverInput:SetFocus() end)
    silverInput:SetScript("OnTabPressed",function() goldInput:SetFocus() end)
    clearBudget = button(content,"Clear",46,clearBudgetValues)
    clearBudget:SetPoint("LEFT",silverInput,"RIGHT",6,0)
    clearBudget:Hide()
    hint(clearBudget,"Clear budget","Remove your budget limit to browse all individual upgrades.")

    hint(profile,"Character profile","Automatically matches your class, level, and talents. Click to choose a profile or return to Auto.")
    hint(sort,"Sort order","Toggle between Top gain (largest power increase) and Best value (most power per gold). You can also click any column heading.")
    scan = button(content,"Scan market",116,function()
        hidePopup()
        if UF.busy then UF.cancel() else UF.scan() end
    end)
    scan:SetPoint("TOPRIGHT",-4,0)

    -- Row 2: Slot filter dropdown, Item search box, Weapon setup | Balanced stats, Hidden/Bought
    slotButton = button(content,"Slot: All slots",144,function(self)
        openSlotMenu(self)
    end)
    slotButton:SetPoint("TOPLEFT",4,-30)
    slotButton.arrow = slotButton:CreateTexture(nil,"OVERLAY")
    slotButton.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    slotButton.arrow:SetTexCoord(0, 0.5625, 0, 1)
    slotButton.arrow:SetSize(8,6)
    slotButton.arrow:SetPoint("RIGHT",-8,0)
    hint(slotButton,"Slot filter","Show only upgrades for a specific gear slot or category.")

    searchInput = CreateFrame("EditBox",nil,content,"InputBoxTemplate")
    searchInput:SetSize(134,24)
    searchInput:SetPoint("LEFT",slotButton,"RIGHT",8,0)
    searchInput:SetAutoFocus(false)
    searchInput:SetMaxLetters(60)
    searchInput:SetTextInsets(0,18,0,0)
    UF.skin("input",searchInput)
    searchPlaceholder = label(searchInput,"GameFontDisableSmall")
    searchPlaceholder:SetPoint("LEFT",4,0)
    searchPlaceholder:SetText("Filter by item name…")
    searchInput:SetScript("OnTextChanged",function(self, userInput)
        local text = self:GetText() or ""
        searchQuery = text:lower():match("^%s*(.-)%s*$") or ""
        if searchPlaceholder then searchPlaceholder:SetShown(text == "") end
        if clearSearch then clearSearch:SetShown(text ~= "") end
        if userInput then
            scrollbar:SetValue(0)
            UF.draw()
        end
    end)
    searchInput:SetScript("OnEnterPressed",function(self) self:ClearFocus() end)
    searchInput:SetScript("OnEscapePressed",function(self)
        if self:GetText() ~= "" then
            self:SetText("")
            searchQuery = ""
            scrollbar:SetValue(0)
            UF.draw()
        end
        self:ClearFocus()
    end)
    hint(searchInput,"Search upgrades","Filter the results by item name.")

    clearSearch = CreateFrame("Button",nil,searchInput)
    clearSearch:SetSize(18,18)
    clearSearch:SetPoint("RIGHT",searchInput,"RIGHT",-2,0)
    clearSearch:SetFrameLevel((searchInput:GetFrameLevel() or 0) + 2)
    local clearGlyph = label(clearSearch,"GameFontHighlightSmall")
    clearGlyph:SetPoint("CENTER",0,0)
    clearGlyph:SetJustifyH("CENTER")
    clearGlyph:SetText("×")
    clearGlyph:SetTextColor(.75,.70,.62)
    clearSearch:SetScript("OnClick",function()
        searchInput:SetText("")
        searchInput:ClearFocus()
        searchQuery = ""
        scrollbar:SetValue(0)
        UF.draw()
    end)
    clearSearch:SetScript("OnEnter",function() clearGlyph:SetTextColor(1,.82,.2) end)
    clearSearch:SetScript("OnLeave",function() clearGlyph:SetTextColor(.75,.70,.62) end)
    clearSearch:Hide()
    hint(clearSearch,"Clear search","Show all items.")

    weaponButton = button(content,"Weapons: Any",142,function(self) openWeaponMenu(self) end)
    weaponButton:SetPoint("LEFT",searchInput,"RIGHT",8,0)
    hint(weaponButton,"Weapon setup","Choose which weapons to show. Worn weapons that don't fit your choice count as an empty slot. Each profile remembers its own setting.")

    boughtButton = button(content,"Bought (0)",104,function(self) openBoughtMenu(self) end)
    boughtButton:SetPoint("TOPRIGHT",-4,-30)
    boughtButton:Hide()
    hint(boughtButton,"Bought, not equipped yet","These items count as worn until you equip them. Click to remove one you resold or won't use.")

    restoreHidden = button(content,"Hidden (0) · Restore",142,function()
        hidePopup()
        UF.clearIgnored()
    end)
    restoreHidden:SetPoint("TOPRIGHT",-4,-30)
    restoreHidden:Hide()
    hint(restoreHidden,"Restore hidden items","Bring back all items you hid with right-click during this visit.")

    -- Row 3: Status line & progress bar
    summary = label(content)
    detail = label(content)
    detail:SetPoint("TOPRIGHT",-4,-58)
    detail:SetJustifyH("RIGHT")
    detail:SetWidth(235)
    summary:SetPoint("TOPLEFT",4,-58)
    summary:SetPoint("TOPRIGHT",detail,"TOPLEFT",-10,0)
    track = CreateFrame("Frame",nil,content)
    track:SetPoint("TOPLEFT",4,-76)
    track:SetPoint("TOPRIGHT",-4,-76)
    track:SetHeight(3)
    local background = track:CreateTexture(nil,"BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(.28,.23,.16,.8)
    UF.skin("line",background)
    fill = track:CreateTexture(nil,"ARTWORK")
    fill:SetHeight(3)
    track:Hide()

    planSummary = label(content,"GameFontNormal")
    planSummary:SetPoint("TOPLEFT",4,-84)
    planSummary:SetPoint("TOPRIGHT",-4,-84)
    planSummary:Hide()

    header = CreateFrame("Frame",nil,content)
    header:SetPoint("TOPLEFT",0,-84)
    header:SetPoint("TOPRIGHT",0,-84)
    header:SetHeight(24)
    local headerBackground = header:CreateTexture(nil,"BACKGROUND")
    headerBackground:SetAllPoints()
    headerBackground:SetColorTexture(.29,.22,.14,.8)
    UF.skin("panel",header)
    for i,col in ipairs(columns) do
        local btn = CreateFrame("Button",nil,header)
        btn:SetHeight(24)
        btn:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        UF.skin("highlight",btn)
        local text = label(btn,"GameFontNormal")
        text:SetPoint("TOPLEFT",0,0)
        text:SetPoint("BOTTOMRIGHT",i >= 3 and -12 or -12,0)
        text:SetJustifyH(i >= 3 and "RIGHT" or "LEFT")
        text:SetText(col.title)
        local arrow = btn:CreateTexture(nil,"OVERLAY")
        arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
        arrow:SetSize(8,6)
        arrow:SetPoint("RIGHT",-2,0)
        arrow:Hide()
        btn.label = text
        btn.arrow = arrow
        btn:SetScript("OnClick",function()
            hidePopup()
            local currentKey, currentAsc = activeSort(UF.db)
            if currentKey == col.sort then
                UF.db.sortAsc = not currentAsc
            else
                UF.db.sortKey = col.sort
                UF.db.sortAsc = col.sort == "price" or col.sort == "name" or col.sort == "slot"
            end
            UF.db.byValue = UF.db.sortKey == "value"
            lastByValue = UF.db.byValue
            scrollbar:SetValue(0)
            UF.draw()
        end)
        hint(btn,"Sort by " .. col.title,col.help or "Click to sort by " .. col.title:lower() .. ". Click again to reverse the order.")
        header[col.key] = btn
    end

    createFooter(content)
    body = CreateFrame("Frame",nil,content,"AuctionHouseBackgroundTemplate")
    body:SetPoint("TOPLEFT",header,"BOTTOMLEFT")
    body:SetPoint("BOTTOMRIGHT",0,32)
    UF.skin("panel",body)
    scrollbar = CreateFrame("Slider","UpgradeFinderResultsScrollBar",body,"UIPanelScrollBarTemplate")
    scrollbar:SetPoint("TOPRIGHT",-2,-16)
    scrollbar:SetPoint("BOTTOMRIGHT",-2,16)
    scrollbar:SetWidth(16)
    UF.skin("scrollbar",scrollbar)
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

    -- Styled empty-state card with emblem, title, description, and CTA button
    emptyCard = CreateFrame("Frame","UpgradeFinderEmptyState",body,"BackdropTemplate")
    emptyCard:SetSize(360,148)
    emptyCard:SetPoint("CENTER",0,4)
    emptyCard:SetBackdrop({
        bgFile="Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile="Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize=14,
        insets={left=4,right=4,top=4,bottom=4},
    })
    emptyCard:SetBackdropColor(.09,.07,.06,.92)
    emptyCard:SetBackdropBorderColor(.65,.5,.3,.85)
    UF.skin("panel",emptyCard)
    emptyIcon = emptyCard:CreateTexture(nil,"ARTWORK")
    emptyIcon:SetSize(30,30)
    emptyIcon:SetPoint("TOP",0,-16)
    UF.skin("icon",emptyIcon)
    emptyTitle = label(emptyCard,"GameFontNormalLarge")
    emptyTitle:SetPoint("TOP",emptyIcon,"BOTTOM",0,-8)
    emptyTitle:SetJustifyH("CENTER")
    emptyTitle:SetWidth(320)
    emptyBody = label(emptyCard,"GameFontHighlightSmall")
    emptyBody:SetPoint("TOP",emptyTitle,"BOTTOM",0,-6)
    emptyBody:SetJustifyH("CENTER")
    emptyBody:SetWordWrap(true)
    emptyBody:SetWidth(310)
    emptyBody:SetTextColor(.82,.77,.68)
    emptyAction = button(emptyCard,"Scan market",170,function() UF.scan() end)
    emptyAction:SetHeight(26)
    emptyAction:SetPoint("BOTTOM",0,14)
    emptyCard:Hide()

    game = UF.createGame(content,body,button,label)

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
        showBudget()
        UF.openMarket()
        UF.draw()
    end)
    panel:SetScript("OnHide",function()
        hidePopup()
        UF.log(UF.currentContext(),"Finder hidden")
    end)
    local elapsed, tick = 0, 0
    panel:SetScript("OnUpdate",function(_,dt)
        elapsed, tick = elapsed+dt, tick+dt
        if elapsed >= 30 then
            elapsed, tick = 0, 0
            UF.draw()
        elseif not displayFailed and tick >= (track:IsShown() and .1 or 1) then
            tick = 0
            render("status",drawActivity)
        end
    end)
end

local function setTabSelected(tab, isSelected)
    if type(tab.SetTabSelected) == "function" then
        tab:SetTabSelected(isSelected)
    elseif isSelected then
        PanelTemplates_SelectTab(tab)
    else
        PanelTemplates_DeselectTab(tab)
    end
end

local function fitEntryWidth(btn)
    local fs = type(btn.GetFontString) == "function" and btn:GetFontString()
    local width = fs and type(fs.GetStringWidth) == "function" and fs:GetStringWidth()
    if type(width) == "number" and width > 0 then
        btn:SetWidth(math.max(128, math.ceil(width + 24)))
    end
end

local function createEntryButton(ah)
    local function openFinder()
        ah:SetDisplayMode({})
        ah.displayMode = nil
        if ah.Tabs then
            for _,tab in ipairs(ah.Tabs) do setTabSelected(tab,false) end
        end
        ah:SetTitle("Upgrade Finder")
        panel:Show()
        setEntryActive(true)
    end

    -- Sit flush above the Auction House's top-right edge so the button stays
    -- within the window width and never collides with bottom tabs or bags.
    entry = CreateFrame("Button","UpgradeFinderButton",ah,"UIPanelButtonTemplate")
    entry:SetSize(132,24)
    entry:SetText("Upgrade Finder")
    entry:SetPoint("BOTTOMRIGHT",ah,"TOPRIGHT",0,3)
    entry:SetScript("OnClick",function()
        if panel:IsShown() then
            closeFinder()
        else
            openFinder()
        end
    end)
    UF.skin("toggle",entry)
    fitEntryWidth(entry)
    entry:HookScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_TOP")
        GameTooltip:SetText("Upgrade Finder")
        GameTooltip:AddLine(
            panel:IsShown()
                and "Click to return to the Auction House."
                or "Click to scan for gear upgrades and plan your budget.",
            1,1,1,true)
        GameTooltip:Show()
    end)
    entry:HookScript("OnLeave",function() GameTooltip:Hide() end)
    hooksecurefunc(ah,"SetDisplayMode",function()
        panel:Hide()
        setEntryActive(false)
    end)
    UF.log(UF.currentContext(),"Finder created","entry=top-button coinFormatter=%s",
        coinAPI and "C_CurrencyInfo" or legacyCoinAPI and "global" or "text")
end

function UF.enter()
    if not AuctionHouseFrame then C_AddOns.LoadAddOn("Blizzard_AuctionHouseUI") end
    if not panel then
        create(AuctionHouseFrame)
        createEntryButton(AuctionHouseFrame)
    end
    UF.idleStatus = UF.db.cache and "Showing saved prices. Click any item to check live listings." or "Click Scan market to find gear upgrades."
    entry:Show()
end
function UF.leave()
    hidePopup()
    if panel then
        panel:Hide()
        entry:Hide()
        setEntryActive(false)
        game:Hide()
        scrollbar:SetValue(0)
        slotFilter, searchQuery = "all", ""
        if searchInput then searchInput:SetText("") end
        selected, sortedSource, sortedCacheKey, sortedRows = nil,nil,nil,nil
        shownRows, shownSource, shownFlow, shownPlan = {}, "", nil, nil
    end
end
-- The server confirmed a purchase. Return to the list for the next one once
-- Blizzard's own Buy tab has handled the same event.
function UF.purchased(bought)
    purchaseMessage = ("Bought %s for %s."):format(bought.name,coinText(bought.price))
    UF.announce(purchaseMessage)
    C_Timer.After(0,function()
        if not entry or not entry:IsVisible() then return end
        if panel:IsShown() then
            showBudget()
            UF.draw()
        else
            entry:Click()
        end
    end)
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
        UF.skin("dialog",logWindow)
        table.insert(UISpecialFrames,"UpgradeFinderLogWindow")

        local title = label(logWindow,"GameFontNormal")
        title:SetPoint("TOPLEFT",16,-17)
        title:SetText("Upgrade Finder Log")
        local instructions = label(logWindow,"GameFontHighlightSmall")
        instructions:SetPoint("BOTTOMLEFT",16,21)
        instructions:SetText("Press Ctrl+A, then Ctrl+C to copy this log for bug reports.")
        local close = button(logWindow,"Close",86,function() logWindow:Hide() end)
        close:SetPoint("BOTTOMRIGHT",-16,15)

        logScroll = CreateFrame("ScrollFrame",nil,logWindow,"UIPanelScrollFrameTemplate")
        logScroll:SetPoint("TOPLEFT",16,-42)
        logScroll:SetPoint("BOTTOMRIGHT",-35,48)
        UF.skin("scrollbar",logScroll.ScrollBar)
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
        entry:Click()
    else print("Upgrade Finder: talk to an auctioneer first to open Upgrade Finder.") end
end
