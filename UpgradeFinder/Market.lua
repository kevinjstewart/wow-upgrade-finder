local addon, UF = ...
local AH, item = C_AuctionHouse, C_Item
local lifetime = 900
local events = CreateFrame("Frame")
local job, visit, ranking, marketOpened, previewLoad, flow, estimates
local cancelledAuctionatorStamp, cancelledSnapshot
local db
local market, plan, snapshot, duplicateEvents
local log, progress = UF.log, UF.progress
UF.rows = {}
UF.ignored = {}
UF.ignoredCount = 0
local ignoreVersion = 0

function UF.ignoreItem(row)
    if not row or not row.link or UF.ignored[row.link] then return end
    UF.ignored[row.link] = true
    UF.ignoredCount = UF.ignoredCount + 1
    ignoreVersion = ignoreVersion + 1
    log(UF.currentContext(),"Item hidden","name=%s",tostring(row.name))
    UF.draw()
end

function UF.clearIgnored()
    if UF.ignoredCount == 0 then return end
    UF.ignored = {}
    UF.ignoredCount = 0
    ignoreVersion = ignoreVersion + 1
    log(UF.currentContext(),"Hidden items restored")
    UF.draw()
end

local function ageText(seconds)
    seconds = math.max(0,math.floor(seconds))
    if seconds < 60 then return seconds .. "s" end
    if seconds < 3600 then return math.floor(seconds/60) .. "m" end
    if seconds < 86400 then return ("%dh %dm"):format(seconds/3600,seconds%3600/60) end
    return ("%dd %dh"):format(seconds/86400,seconds%86400/3600)
end

-- Name a price source for the log: where it came from, its age and gaps.
local function describePrices(cache)
    if not cache then return "none" end
    local missing = (cache.missing or 0) > 0 and (", %d auctions unavailable"):format(cache.missing) or ""
    if cache == UF.preview then
        return ("Auctionator estimates (%d items, newest %dd old, oldest %dd old)"):format(
            cache.items or 0,cache.newestAge or 0,cache.oldestAge or 0)
    end
    local kind = cache == UF.draft and "new scan" or "saved scan"
    return ("%s from %s (%s old%s)"):format(kind,date("%Y-%m-%d %H:%M",cache.at),ageText(time()-cache.at),missing)
end

-- Record large changes to the upgrade list, so the log shows what was on
-- screen and why it changed.
local function showRows(rows, context, reason)
    local before, after = #UF.rows, #rows
    UF.rows = rows
    local change = math.abs(after-before)
    if (before == 0) ~= (after == 0) or (change >= 5 and change >= before*.25) then
        log(context,"Upgrades shown","%d -> %d (%s)",before,after,reason)
    end
end
UF.idleStatus = "Click Scan market to find gear upgrades."
UF.status = UF.idleStatus

function UF.currentContext()
    return job and job.context or ranking and ranking.context or market and market.context or visit
end

function UF.currentPrices()
    return UF.draft or UF.preview or db.cache
end

-- A notification can advance a scheduled retry. Only one callback owns the
-- queue, even when many listings finish loading in the same frame.
local function schedule(state, delay, callback)
    local token = {}
    local function resume()
        if state.retry ~= token then return end
        state.retry, state.wake = nil,nil
        callback()
    end
    state.retry = token
    state.wake = function(id)
        -- Forever repeats these notifications constantly. Once retries stop
        -- making progress, only the timed backoff may start the next pass.
        if state.calm or (id and not state.ids[id]) then return end
        local sooner = math.min(delay, state.pass <= 4 and .5 or 2)
        if GetTime()+sooner >= state.due then return end
        state.wake = nil
        C_Timer.After(sooner,resume)
    end
    state.due = GetTime()+delay
    C_Timer.After(delay,resume)
end

-- Finish sooner when the client has frames to spare. Start at 2 ms per frame,
-- grow only while the frame rate holds, and back off as soon as it dips or the
-- player leaves the finder.
local budget = 2
local function frameBudget()
    local fps = GetFramerate and GetFramerate() or 0
    if not UF.visible or not UF.visible() then budget = 2
    elseif fps >= 55 then budget = math.min(10,budget+.5)
    elseif fps < 50 then budget = math.max(2,budget-2) end
    return budget
end

-- Items the client reported it cannot load, and links that never loaded in an
-- earlier comparison. Each new comparison still tries them once, but does not
-- wait for them again.
local failed, stubborn = {}, {}

local function requestData(ids,id)
    if not id or id <= 0 or ids[id] then return false end
    ids[id] = true
    if item.IsItemDataCachedByID and item.IsItemDataCachedByID(id) then return false end
    if item.RequestLoadItemDataByID and (not item.DoesItemExistByID or item.DoesItemExistByID(id)) then
        item.RequestLoadItemDataByID(id)
        return true
    end
    if item.DoesItemExistByID and not item.DoesItemExistByID(id) then failed[id] = true end
    return false
end

-- Notices report how something ended. Progress never goes through here: the
-- status line derives it from the work that is actually running.
local notice, noticeExpires
local function status(message, context, tone, duration)
    UF.status, notice = message, tone or "error"
    noticeExpires = duration and GetTime()+duration
    UF.draw(context)
end

function UF.warn(message)
    status(message, UF.currentContext(), "warning", 6)
end

-- The scan continues on other Auction House tabs, where the status line can't
-- be seen. Say in chat when it is over.
local function tellAway(message)
    if visit and not UF.loading() and not UF.visible() then print("Upgrade Finder: " .. message) end
end

function UF.loading()
    return job ~= nil or ranking ~= nil or previewLoad ~= nil
end

-- Everything from a click (or opening the tab) to the final list is one flow
-- with three steps. Retries and rechecks happen inside a step, so neither the
-- step nor the progress bar ever moves backwards.
local steps = {
    "Scanning the Auction House…",
    "Checking for upgrades…",
    "Finishing up — loading the last item details…",
}
local function flowState()
    if not UF.loading() then flow = nil return end
    flow = flow or {step=1,started=job and job.started or ranking and ranking.since or previewLoad.started}
    flow.scan = flow.scan or job ~= nil or UF.draft ~= nil
    local step, fraction
    if job and (job.pass or 1) == 1 then
        step = 1
        if job.pass and job.total > 0 then fraction = job.read/job.total*.5 end
    else
        step = (previewLoad or ranking and ranking.pass == 1) and 2 or 3
        if ranking and ranking.initial > 0 then
            fraction = ranking.resolved/ranking.initial
            if flow.scan then fraction = .5+fraction*.5 end
        end
    end
    flow.step = math.max(flow.step,step)
    if fraction then flow.fraction = math.max(flow.fraction or 0,math.min(fraction,.99)) end
    return flow
end

-- What the window needs to keep its list still: the running flow (nil when
-- everything is final), whether that flow has a full first list worth showing,
-- and whether the rows on screen still match the current character.
function UF.listState()
    local current = flowState()
    return current, current ~= nil and current.ready == true, market ~= nil
end

-- The window samples this without rebuilding the item list. Returns the
-- message and tone, plus a start time and known fraction while work is running.
function UF.activity()
    local current = flowState()
    if current then return steps[current.step], "work", current.started, current.fraction end
    if notice and noticeExpires and GetTime() >= noticeExpires then notice = nil end
    if notice then return UF.status, notice end
    if market then
        local count = #UF.rows
        local result = count == 0 and "No upgrades found" or ("Found %d upgrade%s"):format(count, count == 1 and "" or "s")
        if market.elapsed then result = result .. (" in %.1fs"):format(market.elapsed) end
        if UF.balanced() then result = result .. "  •  Balanced stats" end
        local cache = UF.currentPrices()
        if UF.preview then
            return result .. "  •  Using Auctionator estimates", "success"
        elseif cache and time()-cache.at >= lifetime then
            return result .. "  •  Prices may be outdated", "warning"
        end
        return result, "success"
    end
    return UF.idleStatus, "idle"
end

function UF.scanCooldown()
    return math.max(0, lifetime - (time() - (db.received or 0)))
end

local function stopPlan(reason)
    if plan and not plan.ready then
        log(plan.context,"Plan cancelled","reason=%s budgetCopper=%d slices=%d elapsed=%.3fs",
            reason,plan.budget,plan.slices,GetTime()-plan.started)
    elseif plan and #plan.rows > 0 then
        log(plan.context,"Plan cleared","reason=%s purchases=%d",reason,#plan.rows)
    end
    plan = nil
end

-- A link's stats and requirements never change, but the client can evict
-- their data while a scan loads thousands of other items. Remember results
-- for one class, profile, level, dual-wield and character context so rechecks
-- cannot stall on data that has already been read once.
local cacheKey, scored, scoredMeta, described = nil, {}, {}, {}
local lastContextKey
local function useCache(key)
    if key ~= cacheKey then cacheKey, scored, scoredMeta, described = key, {}, {}, {} end
end

-- Reading an item from the client costs far more than scoring it. Keep what was
-- read separately from the scores, so a new profile, goal or Balanced choice
-- only applies new weights. Stats also depend on level and rating type.
local basics, itemStats, itemMeta = {}, {}, {}
local wornItems, wornWaiting = {}, {}
local currentModel
local statsKey, statsCount = nil, 0
local statsLimit = 60000

-- Links never change what they describe, so only tests need this.
function UF.forgetItems()
    cacheKey, scored, scoredMeta, described = nil, {}, {}, {}
    basics, itemStats, itemMeta = {}, {}, {}
    wornItems, wornWaiting = {}, {}
    statsKey, statsCount = nil, 0
end

local function statsOf(link, loc, model)
    local key = UF.statsKey(model)
    if key ~= statsKey or statsCount >= statsLimit then
        statsKey, itemStats, itemMeta, statsCount = key, {}, {}, 0
    end
    local known, knownMeta = itemStats[link], itemMeta[link]
    -- A set's tooltip changes with the pieces worn, so read it again. Fall back
    -- to the last reading if the client has dropped the item since.
    if known and not (knownMeta and knownMeta.setName) then return known, knownMeta end
    local stats, meta = UF.readStats(link, loc, model)
    if not stats then return known, knownMeta end
    if not known then statsCount = statsCount+1 end
    itemStats[link], itemMeta[link] = stats, next(meta) and meta or nil
    return stats, meta
end

local function scoreOf(link, loc, model)
    local points = scored[link]
    if points == nil then
        local stats, meta = statsOf(link, loc, model)
        if not stats then return end
        points = UF.scoreItem(stats, loc, model)
        scored[link] = points
        scoredMeta[link] = meta
    end
    return points, scoredMeta[link]
end

-- Content goal controls boss-cap vs solo leveling weights ("auto", "solo", "dungeon").
function UF.goal()
    local g = db and db.goal
    if g == "solo" or g == "dungeon" then return g, false end
    return "auto", true
end

function UF.setGoal(goal)
    if not db then return end
    db.goal = (goal == "solo" or goal == "dungeon") and goal or nil
    UF.rank("goal changed")
end

-- Balanced leveling mode trades pure glass-cannon output for smoother sustain,
-- survivability, and class-specific leveling niceties.
function UF.balanced()
    return db ~= nil and db.balanced == true
end

function UF.setBalanced(enabled)
    if not db then return end
    db.balanced = enabled and true or nil
    if UF.currentPrices() then
        UF.rank("balanced mode changed")
    else
        status(enabled and "Balanced stats enabled — scan the market to compare gear."
            or "Standard throughput weights restored — scan the market to compare gear.",
            UF.currentContext(), "idle", 5)
    end
end

-- Tanks need a shield. Other profiles compare every setup unless the player
-- picks one, and each profile remembers its own choice.
function UF.weaponStyle()
    local chosen = db.weaponStyles and db.weaponStyles[db.profile]
    if chosen then return chosen, false end
    return db.profile == "Protection" and "shield" or "any", true
end

function UF.setWeaponStyle(style)
    if not db.profile then return end
    db.weaponStyles = db.weaponStyles or {}
    db.weaponStyles[db.profile] = style
    UF.rank("weapon choice changed")
end

function UF.budget()
    return db.gold*10000 + (db.silver or 0)*100 + (db.copper or 0)
end

function UF.setBudget(copper)
    db.gold, db.silver, db.copper = math.floor(copper/10000),math.floor(copper/100)%100,copper%100
    db.spentOut = nil
end

-- Two links describe the same item if they share its ID, suffix and bonuses.
-- Enchants, instance IDs and the viewer's level also appear in links.
local function variantKey(link)
    local body = link:match("item:([%-%d:]+)")
    if not body then return link end
    local fields = {}
    for field in (body .. ":"):gmatch("([^:]*):") do fields[#fields+1] = field end
    local key = {fields[1],fields[7] ~= "0" and fields[7] or ""}
    local bonuses = {}
    for i = 14,13+(tonumber(fields[13]) or 0) do bonuses[#bonuses+1] = fields[i] end
    table.sort(bonuses)
    return table.concat(key,":") .. ":" .. table.concat(bonuses,":")
end

local function wornCopies(key)
    local count = 0
    for slot = 1,18 do
        local link = GetInventoryItemLink("player",slot)
        if link and variantKey(link) == key then count = count+1 end
    end
    return count
end

-- Bought items arrive by mail. They count as worn until they are equipped,
-- when the character's real gear takes over.
local function clearEquipped()
    local waiting = {}
    for _, bought in ipairs(db.bought) do
        if wornCopies(variantKey(bought.link)) > bought.worn then
            log(UF.currentContext(),"Bought item equipped","name=%s",tostring(bought.name))
        else
            waiting[#waiting+1] = bought
        end
    end
    db.bought = waiting
end

function UF.removeBought(bought)
    local waiting = {}
    for _, entry in ipairs(db.bought) do
        if bought and entry ~= bought then waiting[#waiting+1] = entry end
    end
    db.bought = waiting
    log(UF.currentContext(),"Bought item removed","name=%s",bought and tostring(bought.name) or "all")
    UF.rank("bought item removed")
    UF.draw()
end

local function limitGroup(link)
    local unique, _, maximum, category = item.GetItemUniquenessByID(link)
    if category and category > 0 then return "category:" .. category, maximum or 1 end
    if unique then return "item:" .. (item.GetItemInfoInstant(link) or link:match("item:(%d+)") or link), 1 end
end

-- While a scan loads thousands of items, the client drops the data of worn
-- gear, and every comparison would wait for it again. Remember each worn item
-- by its item string, since a dropped item's link can lose its name.
local function wornItem(link)
    local key = link:match("item:[%-%d:]+") or link
    local worn = wornItems[key]
    if worn then return worn end
    local id, _, _, loc, _, classID, subID = item.GetItemInfoInstant(link)
    worn = {id=id or tonumber(link:match("item:(%d+)")),loc=loc,classID=classID,subID=subID,
        link=link,base=UF.stripEnchant(link)}
    if loc and not link:find("|h[]|h",1,true) then wornItems[key] = worn end
    return worn
end

-- Only a loaded item reports its equip limits reliably, so keep no others.
local function wornLimit(worn)
    if worn.group ~= nil then return worn.group or nil, worn.limit end
    local group, limit = limitGroup(worn.link)
    if worn.loc and (not item.IsItemDataCachedByID or item.IsItemDataCachedByID(worn.id)) then
        worn.group, worn.limit = group or false,limit
    end
    return group, limit
end

-- Read worn gear as soon as the client has it, before it can be dropped again.
local function readWorn(link)
    local worn = wornItem(link)
    if worn.loc and not UF.slots[worn.loc] then return end
    if worn.loc and currentModel and statsOf(worn.base,worn.loc,currentModel) then
        wornLimit(worn)
        return
    end
    if worn.id then wornWaiting[worn.id] = link end
end

-- Earlier versions persisted a general stat preference. Only carry it forward
-- when we can map its meaning to a profile available to this class and level.
local legacyProfiles = {
    DRUID={Caster="Balance", Agility="Feral Cat", Tank="Feral Bear", ["Feral Combat"]="Feral Cat"},
    HUNTER={Hunter="Beast Mastery", ["Beast Mastery/Marksmanship"]="Beast Mastery"},
    MAGE={Caster="Mage"},
    PALADIN={Strength="Retribution", Tank="Protection"},
    PRIEST={Caster="Shadow", Healer="Discipline"},
    ROGUE={Agility="Combat"},
    SHAMAN={Caster="Elemental", Strength="Enhancement", Agility="Enhancement"},
    WARLOCK={Caster="Warlock"},
    WARRIOR={Strength="Arms/Fury", Tank="Protection"},
}

local function activeModel(level)
    local class = select(2, UnitClass("player"))
    level = level or UnitLevel("player")
    UF.profiles = UF.levelProfiles(class,level)
    local detected = not db.manualProfile and UF.talentProfile(class) or nil
    local saved = db.profile
    local model
    if class ~= "MAGE" and class ~= "WARLOCK" and detected then
        model = UF.levelModel(class,level,detected)
    end
    if not model then
        model = UF.levelModel(class,level,saved)
    end
    if not model then
        local migrated = legacyProfiles[class] and legacyProfiles[class][saved]
        model = UF.levelModel(class,level,migrated) or UF.levelModel(class,level,UF.profiles[1])
    end
    db.profile = model and (model.Spec or model.Class)
    local label
    if model and db.profile == "Mage" then
        model, label = UF.mageModel(model)
    elseif model and db.profile == "Warlock" then
        model, label = UF.warlockModel(model)
    end
    UF.profileLabel = label or db.profile
    if not model then
        lastContextKey = nil
        return nil, level
    end
    local ctx = UF.playerContext(model, UF.goal(), UF.balanced())
    lastContextKey = UF.contextCacheKey(ctx)
    currentModel = UF.customizeModel(model, ctx)
    return currentModel, level, ctx
end

-- Score every slot the item could occupy in a final loadout. A shield or
-- held item can enter the plan if a purchase also replaces a worn two-hander.
local function eligibleScores(points, loc, canUseOffhand, style)
    local scores = {}
    for _,slot in ipairs(UF.slots[loc] or {}) do
        local offhandWeapon = slot == 17 and (loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONOFFHAND")
        if (not offhandWeapon or canUseOffhand) and UF.weaponFits(style,loc,slot) then
            if type(points) == "table" then scores[slot] = points[slot] else scores[slot] = points end
        end
    end
    return scores
end

function UF.shoppingPlan(budget)
    if budget <= 0 then
        stopPlan("budget cleared")
        return {},0,0,true
    end
    if not market then return {},0,0,not UF.ranking end
    if plan and plan.budget == budget and plan.ignoreVersion == ignoreVersion then
        return plan.rows,plan.spent,plan.gain,plan.ready
    end
    stopPlan("budget changed")
    local input = market
    local candidates = input.candidates
    if UF.ignoredCount > 0 or #input.owned > 0 then
        -- A bought item that can't be worn yet, such as a shield beside a
        -- two-hander, is free to any plan that makes room for it.
        candidates = {}
        for _, offer in ipairs(input.owned) do candidates[#candidates+1] = offer end
        for _, offer in ipairs(input.candidates) do
            if not UF.ignored[offer.link] then candidates[#candidates+1] = offer end
        end
    end
    local current = {budget=budget,ignoreVersion=ignoreVersion,rows={},spent=0,gain=0,ready=false,slices=0,
        context=UF.context(input.context,"plan"),started=GetTime()}
    plan = current
    log(current.context,"Plan started","budgetCopper=%d candidates=%d",budget,#candidates)
    local clock = debugprofilestop
    local deadline, calls
    local function yieldWork()
        calls = calls + 1
        if (clock and clock() >= deadline) or (not clock and calls >= 200) then coroutine.yield() end
    end
    local worker = coroutine.create(function()
        return UF.plan(candidates,input.gear,budget,yieldWork)
    end)
    local function resume()
        if plan ~= current or not visit then return end
        current.slices = current.slices+1
        deadline, calls = clock and clock()+2, 0
        local ok, rows, spent, gain = coroutine.resume(worker)
        if not ok then
            current.ready = true
            local trace = UF.trace(rows,worker)
            log(current.context,"Plan failed","slices=%d elapsed=%.3fs\n%s",
                current.slices,GetTime()-current.started,trace)
            status("Couldn't finish your budget plan: " .. UF.errorMessage(trace),current.context)
        elseif coroutine.status(worker) == "dead" then
            current.rows, current.spent, current.gain, current.ready = rows, spent, gain, true
            log(current.context,"Plan completed","purchases=%d spentCopper=%d gain=%.2f slices=%d elapsed=%.3fs",
                #rows,spent,gain,current.slices,GetTime()-current.started)
            UF.draw(current.context)
        else
            C_Timer.After(0,resume)
        end
    end
    C_Timer.After(0,resume)
    return current.rows,0,0,false
end

local function recordSetBonuses(setBonusScore, meta, model)
    if not meta or not meta.setName or not meta.setBonuses then return end
    local byNeed = setBonusScore[meta.setName]
    if not byNeed then
        byNeed = {}
        setBonusScore[meta.setName] = byNeed
    end
    for _, bonus in ipairs(meta.setBonuses) do
        if bonus.need and not byNeed[bonus.need] then
            byNeed[bonus.need] = UF.scoreStats(bonus.stats, model)
        end
    end
end

local function equipment(model, dual, playerLevel, ids, style)
    local gear, pending, count = {}, {}, 0
    local setCounts, setBonusScore = {}, {}
    for slot = 1,18 do
        local link = GetInventoryItemLink("player", slot)
        if link then
            local worn = wornItem(link)
            local id, loc, classID, subID = worn.id, worn.loc, worn.classID, worn.subID
            link = worn.link
            local scores, meta
            if UF.slots[loc] then scores, meta = scoreOf(worn.base, loc, model) end
            local points = scores
            if type(scores) == "table" then points = scores[slot] end
            count = count+1
            if not points and (UF.slots[loc] or not loc) then
                pending[#pending+1] = slot
                requestData(ids,id)
                if id then wornWaiting[id] = link end
            end
            local canUseOffhand = dual and loc == "INVTYPE_WEAPON" and
                UF.levelingUsable(id,"INVTYPE_WEAPONOFFHAND",classID,subID,model,playerLevel,dual)
            local group, limit = wornLimit(worn)
            local setName = meta and meta.setName
            if setName then
                setCounts[setName] = (setCounts[setName] or 0) + 1
                recordSetBonuses(setBonusScore, meta, model)
            end
            gear[slot] = {link=link,group=group,limit=limit,loc=loc,points=points,
                setName=setName,scores=eligibleScores(scores,loc,canUseOffhand,style)}
            -- Worn weapons outside the chosen setup are due to be replaced.
            -- They count as an empty slot and never block the other hand.
            if points and not UF.weaponFits(style,loc,slot) then
                gear[slot].points, gear[slot].loc = 0,nil
            end
        end
    end
    return gear, count, table.concat(pending,","), setCounts, setBonusScore
end

local function effectSummary(meta)
    if not meta then return end
    if meta.hasProc and meta.hasOnUse then return "Also has unscored Use and proc effects" end
    if meta.hasProc then return "Also has an unscored proc effect" end
    if meta.hasOnUse then return "Also has an unscored Use effect" end
end

local function setDeltaForSlot(slot, loc, gear, meta, setCounts, setBonusScore, model)
    local worn = gear[slot]
    local wornSet = worn and worn.setName
    local offSet = loc == "INVTYPE_2HWEAPON" and gear[17] and gear[17].setName or nil
    local candSet = meta and meta.setName
    if not wornSet and not offSet and not candSet then return 0 end
    if candSet then recordSetBonuses(setBonusScore, meta, model) end

    local delta = 0
    local notes = {}
    local removed = {}
    if wornSet and wornSet ~= candSet then removed[wornSet] = (removed[wornSet] or 0) + 1 end
    if offSet and offSet ~= candSet then removed[offSet] = (removed[offSet] or 0) + 1 end
    for name, drop in pairs(removed) do
        local before = setCounts[name] or 0
        local after = before - drop
        local byNeed = setBonusScore[name]
        if byNeed then
            for need, val in pairs(byNeed) do
                if val > 0 and before >= need and after < need then
                    delta = delta - val
                    notes[#notes+1] = ("Breaks %dpc %s bonus (-%.1f)"):format(need, name, val)
                end
            end
        end
    end
    if candSet and candSet ~= wornSet and candSet ~= offSet then
        local before = setCounts[candSet] or 0
        local after = before + 1
        local byNeed = setBonusScore[candSet]
        if byNeed then
            for need, val in pairs(byNeed) do
                if val > 0 and before < need and after >= need then
                    delta = delta + val
                    notes[#notes+1] = ("Activates %dpc %s bonus (+%.1f)"):format(need, candSet, val)
                end
            end
        end
    end
    return delta, #notes > 0 and table.concat(notes, "; ") or nil
end

-- Wear the best combination of bought items on top of the equipped gear.
-- Returns the bought items that had no place in it.
local function wearBought(gear, offers)
    if #offers == 0 then return offers end
    local rows = UF.plan(offers,gear,1)
    for _, row in ipairs(rows) do
        if row.moved then
            local moved = {}
            for key, value in pairs(gear[row.moved.from]) do moved[key] = value end
            moved.points = moved.scores[row.moved.to]
            gear[row.moved.to] = moved
        end
    end
    local placed, left = {}, {}
    for _, row in ipairs(rows) do
        for _, offer in ipairs(offers) do
            if offer.link == row.link and not placed[offer] then
                placed[offer] = true
                gear[row.slot] = {link=offer.link,group=offer.group,limit=offer.limit,loc=offer.loc,
                    points=offer.scores[row.slot],scores=offer.scores}
                if offer.loc == "INVTYPE_2HWEAPON" then gear[17] = nil end
                break
            end
        end
    end
    for _, offer in ipairs(offers) do
        if not placed[offer] then left[#left+1] = offer end
    end
    return left
end

-- Re-evaluate saved prices against today's equipment. Defer uncached variants
-- and give the client several chances to finish loading them.
local function stopRanking(reason)
    if ranking then
        log(ranking.context,"Comparison cancelled","reason=%s pass=%d compared=%d/%d elapsed=%.3fs",
            reason,ranking.pass,ranking.checked,ranking.total,GetTime()-ranking.started)
    end
    ranking, UF.ranking = nil,false
end

local function commitDraft(cache)
    if cache ~= UF.draft or not cache or (cache.missing > 0 and not cache.settled) then return end
    db.cache, UF.draft, UF.busy = cache,nil,false
    local context = cache.context
    cache.context = nil
    log(context,"Snapshot saved","at=%d auctions=%d unavailable=%d",cache.at,cache.total,cache.missing)
end

function UF.rank(reason, level, parent, scanStarted)
    reason = reason or "manual"
    -- New prices from the same scan keep the current upgrades and plan on
    -- screen until the comparison has a complete pass to replace them.
    local keep = reason == "snapshot updated"
    stopRanking(reason)
    if not keep then stopPlan(reason) end
    local cache = UF.currentPrices()
    local current = {context=UF.context(parent or (cache and cache.context) or visit,"rank"),started=GetTime(),pass=1,checked=0,total=0,
        initial=0,resolved=0,stalled=0}
    local context = current.context
    if not keep and not job and not UF.draft then flow = nil end
    current.since = scanStarted or current.started
    current.ids = {}
    local expires = current.started + lifetime
    if UF.draft then
        expires = current.started + math.max(0,cache.at+lifetime-time())
        UF.busy = job ~= nil or cache.missing == 0 or cache.settled == true
    end
    notice = nil
    ranking, UF.ranking = current, cache ~= nil
    if not keep then
        market = nil
        showRows({},context,"comparison restarted: " .. reason)
    end
    UF.unresolved = 0
    log(context,"Comparison started","reason=%s prices=%s",reason,describePrices(cache))
    local model, playerLevel, dual, style
    local owned = {}
    local todo, rows, candidates = {}, {}, {}
    local cursor, pending, results = 1, {}, {}
    local skipped = 0
    local gear, setCounts, setBonusScore, link
    local stage = "prepare"
    local nextProgress = GetTime()+2
    -- Everything here depends only on the link and the cache key.
    local function describe(link)
        local known = described[link]
        if known then return known end
        local basic = basics[link]
        local name, required, loc, icon, _
        if basic then name, required, loc, icon = basic.name, basic.required, basic.loc, basic.icon
        else name, _, _, _, required, _, _, _, loc, icon = item.GetItemInfo(link) end
        if not basic and name and loc and required then
            basic = {name=name,required=required,loc=loc,icon=icon}
            basics[link] = basic
        end
        if loc and not UF.slots[loc] then
            known = {skip="slot"}
        elseif required and required > playerLevel then
            known = {skip="level"}
        elseif not name or not loc or not required then
            return nil,"itemInfo"
        else
            if not basic.id then
                local id, _, _, _, _, classID, subID = item.GetItemInfoInstant(link)
                if not id or not classID or not subID then return nil,"classification" end
                basic.id, basic.classID, basic.subID = id, classID, subID
            end
            local id, classID, subID = basic.id, basic.classID, basic.subID
            if not C_PlayerInfo.CanUseItem(id) or not UF.levelingUsable(id,loc,classID,subID,model,playerLevel,dual) then
                known = {skip="ineligible"}
            else
                local points, meta = scoreOf(link,loc,model)
                if not points then return nil,"stats" end
                if basic.group == nil then
                    local group, limit = limitGroup(link)
                    basic.group, basic.limit = group or false,limit
                end
                known = {id=id,name=name,icon=icon,loc=loc,points=points,meta=meta,
                    group=basic.group or nil,limit=basic.limit,
                    canUseOffhand=dual and UF.levelingUsable(id,"INVTYPE_WEAPONOFFHAND",classID,subID,model,playerLevel,dual)}
            end
        end
        described[link] = known
        return known
    end
    local function makeOffer(link, known, price, secondPrice)
        local scores = eligibleScores(known.points,known.loc,known.canUseOffhand,style)
        if not next(scores) then return end
        return {link=link,name=known.name,icon=known.icon,loc=known.loc,scores=scores,
            group=known.group,limit=known.limit,price=price,secondPrice=secondPrice}
    end
    local function addBought()
        local offers, waiting = {}, {}
        for _, bought in ipairs(db.bought) do
            local known = describe(bought.link)
            if not known then
                local id, _, _, loc = item.GetItemInfoInstant(bought.link)
                requestData(current.ids,id or tonumber(bought.link:match("item:(%d+)")))
                for _, slot in ipairs(UF.slots[loc] or {}) do
                    if UF.weaponFits(style,loc,slot) then waiting[slot] = true end
                end
            elseif not known.skip then
                local offer = makeOffer(bought.link,known,0)
                if offer then
                    offer.owned = true
                    offers[#offers+1] = offer
                end
            end
        end
        owned = wearBought(gear,offers)
        -- Like worn gear with unread stats, an unread bought item holds back
        -- comparisons for its slots until it loads.
        for slot in pairs(waiting) do
            local worn = gear[slot]
            gear[slot] = {link=worn and worn.link,loc=worn and worn.loc}
        end
    end
    local function evaluate(link)
        local known, missing = describe(link)
        if not known then return false,missing end
        if known.skip then return true,known.skip end
        local id, name, icon, loc, points = known.id, known.name, known.icon, known.loc, known.points
        local price = cache.prices[link]
        -- Its last known listing can sell while the comparison is running.
        if not price then return true,"noGain" end
        local offer = makeOffer(link,known,price,cache.secondPrices and cache.secondPrices[link])
        if not offer then return true,"ineligible" end
        local canUseOffhand = known.canUseOffhand and style ~= "shield"
        for _,slot in ipairs(UF.slots[loc]) do
            if gear[slot] and not gear[slot].points then return false,"equippedStats" end
        end
        if loc == "INVTYPE_2HWEAPON" and gear[17] and not gear[17].points then return false,"equippedStats" end
        -- Apply per-slot set-bonus activation/break deltas relative to worn gear.
        local adjustedPoints, setNotes = points, nil
        if setCounts and (next(setCounts) or (known.meta and known.meta.setName)) then
            local perSlot = {}
            local anyDelta = false
            for _, slot in ipairs(UF.slots[loc]) do
                local basePts = type(points) == "table" and points[slot] or points
                if basePts then
                    local delta, note = setDeltaForSlot(slot, loc, gear, known.meta, setCounts, setBonusScore, model)
                    perSlot[slot] = basePts + delta
                    if delta ~= 0 then
                        anyDelta = true
                        if offer.scores[slot] then offer.scores[slot] = offer.scores[slot] + delta end
                    end
                    if note then
                        setNotes = setNotes or {}
                        setNotes[slot] = note
                    end
                end
            end
            if anyDelta then adjustedPoints = perSlot end
        end
        candidates[#candidates+1] = offer
        local gain, slot, percent = UF.compare(loc, adjustedPoints, gear, canUseOffhand, offer.group, offer.limit)
        if gain then
            -- Multiple auction links can differ only in instance ID. Collapse
            -- equivalent choices after scoring the actual variant.
            local key = table.concat({id, name, slot, gain}, "/")
            if not rows[key] or price < rows[key].price then
                rows[key] = {link=link, name=name, icon=icon, price=price, gain=gain, percent=percent, slot=slot,
                    old=gear[slot] and gear[slot].link, off=loc == "INVTYPE_2HWEAPON" and gear[17] and gear[17].link,
                    setNote=setNotes and setNotes[slot], effectNote=effectSummary(known.meta)}
            end
        end
        return true,gain and "upgrade" or "noGain"
    end
    local function publishRows(partial)
        local completed = {}
        for _, row in pairs(rows) do completed[#completed+1] = row end
        -- A partial pass must not hide upgrades that are already shown.
        if partial and keep and #completed < #UF.rows then return end
        showRows(completed,context,partial and ("comparison pass %d in progress"):format(current.pass)
            or ("comparison pass %d finished"):format(current.pass))
    end
    local batch
    local function rankBatch()
        if not gear then
            local equipped, missingSlots
            stage = "read equipment"
            gear, equipped, missingSlots, setCounts, setBonusScore = equipment(model,dual,playerLevel,current.ids,style)
            addBought()
            local write = current.pass == 1 and log or progress
            write(context,"Equipped gear read","pass=%d equipped=%d bought=%d weapons=%s missingScoreSlots=%s",
                current.pass,equipped,#db.bought,style,missingSlots ~= "" and missingSlots or "none")
        end
        stage = "score items"
        -- The frame deadline limits each batch. Without a clock, take 50.
        local deadline = debugprofilestop and debugprofilestop() + frameBudget()
        local last = deadline and #todo or math.min(cursor+49, #todo)
        while cursor <= last do
            link = todo[cursor]
            local resolved, result = evaluate(link)
            results[result] = (results[result] or 0)+1
            if resolved then
                stubborn[link] = nil
            elseif result == "equippedStats" then
                pending[#pending+1] = link
            else
                local id = item.GetItemInfoInstant(link) or tonumber(link:match("item:(%d+)"))
                requestData(current.ids,id)
                if stubborn[link] or (current.pass > 1 and failed[id]) then
                    stubborn[link] = true
                    skipped = skipped+1
                else
                    pending[#pending+1] = link
                end
            end
            cursor = cursor+1
            if deadline and debugprofilestop() >= deadline then break end
        end
        link = nil
        current.checked = cursor-1
        current.resolved = current.initial-#pending-(#todo-current.checked)
        if cursor <= #todo then
            if GetTime() >= nextProgress then
                nextProgress = GetTime()+2
                publishRows(true)
                UF.draw(context)
                progress(context,"Comparison progress","pass=%d compared=%d/%d pending=%d",
                    current.pass,current.checked,current.total,#pending)
            end
            C_Timer.After(0, batch)
            return
        end
        -- The first pass is a key event. Retry passes are routine progress.
        local write = current.pass == 1 and log or progress
        write(context,"Comparison pass completed",
            "pass=%d checked=%d upgrade=%d noGain=%d wrongSlot=%d aboveLevel=%d ineligible=%d pending=%d (itemInfo=%d classification=%d stats=%d equippedStats=%d)",
            current.pass,#todo,results.upgrade or 0,results.noGain or 0,results.slot or 0,results.level or 0,
            results.ineligible or 0,#pending,results.itemInfo or 0,results.classification or 0,
            results.stats or 0,results.equippedStats or 0)
        -- A running plan must never see candidates appended by a later pass.
        stage = "publish results"
        UF.unresolved = #pending+skipped
        if current.pass == 1 or #pending < #todo then
            publishRows()
            stopPlan("comparison updated")
            local offers = candidates
            if #pending > 0 then
                offers = {}
                for i,offer in ipairs(candidates) do offers[i] = offer end
            end
            market = {candidates=offers,gear=gear,owned=owned,context=context}
            -- Without every worn item's score, most upgrades are still absent.
            if #UF.rows > 0 and not results.equippedStats then flowState().ready = true end
        end
        -- Some items never load, mostly old ones in Auctionator's history. Once
        -- two passes in a row recover under 1%, finish with what is known. An
        -- unread equipped item affects every comparison, so keep waiting for it.
        if current.pass > 1 then
            current.stalled = #todo-#pending < math.max(1,#todo*.01) and current.stalled+1 or 0
        end
        local settled = #pending > 0 and current.pass >= 6 and current.stalled >= 2 and not results.equippedStats
        if #pending > 0 and not settled and GetTime() < expires then
            local delay = math.max(0,math.min(current.pass <= 4 and current.pass or 10, expires-GetTime()))
            todo, pending, cursor, results, gear = pending, {}, 1, {}, nil
            current.pass, current.checked, current.total = current.pass+1,0,#todo
            progress(context,"Comparison retry scheduled","pass=%d variants=%d delay=%.1fs sample=%s",
                current.pass,#todo,delay,tostring(todo[1]))
            schedule(current,delay,batch)
            UF.draw(context)
            return
        end
        if #pending == 0 or settled then commitDraft(cache) end
        if UF.draft then UF.busy = job ~= nil end
        if settled then
            for _,late in ipairs(pending) do stubborn[late] = true end
        end
        market.settled = settled or skipped > 0
        market.elapsed = scanStarted and GetTime()-scanStarted
        ranking, UF.ranking = nil,false
        log(context,"Comparison completed","upgrades=%d candidates=%d unresolved=%d settled=%s passes=%d elapsed=%.3fs",
            #UF.rows,#candidates,UF.unresolved,tostring(market.settled),current.pass,GetTime()-current.started)
        UF.draw(context)
        if scanStarted or GetTime()-current.started >= 5 then
            local count = #UF.rows
            tellAway(count == 0 and "finished. No upgrades found." or
                ("found %d upgrade%s. Click Upgrade Finder to see %s."):format(
                    count,count == 1 and "" or "s",count == 1 and "it" or "them"))
        end
    end
    local function run(work)
        local ok, trace = xpcall(work,UF.trace)
        if not ok then
            ranking, UF.ranking, market = nil,false,nil
            stopPlan("comparison failed")
            if UF.draft and not job then UF.busy = false end
            log(context,"Comparison failed","stage=%s pass=%d variant=%d/%d itemID=%s elapsed=%.3fs\n%s",
                stage,current.pass,cursor,#todo,link and link:match("item:(%d+)") or "none",GetTime()-current.started,trace)
            status("Couldn't finish comparing gear: " .. UF.errorMessage(trace),context)
        end
    end
    batch = function()
        if ranking == current and visit then
            if cursor == 1 then current.ids = {} end
            run(rankBatch)
        end
    end
    run(function()
        local ctx
        model, playerLevel, ctx = activeModel(level)
        if not model or not cache then
            ranking, UF.ranking = nil,false
            log(context,"Comparison skipped","reason=%s level=%d",model and "no saved prices" or "no profile",playerLevel)
            if not model then
                commitDraft(cache)
                status("No profile available for level " .. playerLevel .. " (profiles cover levels 1–60).",context)
            else
                UF.draw(context)
            end
            return
        end
        style = UF.weaponStyle()
        dual = (C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(674))
            or (IsPlayerSpell and IsPlayerSpell(674)) or (IsSpellKnown and IsSpellKnown(674))
        useCache(table.concat({select(2,UnitClass("player")),UF.profileLabel,playerLevel,tostring(not not dual),UF.contextCacheKey(ctx)},":"))
        for priceLink in pairs(cache.prices) do todo[#todo+1] = priceLink end
        current.total, current.initial = #todo,#todo
        log(context,"Comparison input","profile=%s level=%d goal=%s balanced=%s dualWield=%s variants=%d snapshotAge=%ds",
            UF.profileLabel,playerLevel,UF.goal(),tostring(UF.balanced()),tostring(not not dual),#todo,time()-cache.at)
        if visit then rankBatch() end
        if ranking == current then UF.draw(context) end
    end)
end

local function discardDraft(restore)
    if not UF.draft then return end
    UF.draft = nil
    stopRanking("snapshot discarded")
    stopPlan("snapshot discarded")
    market, UF.unresolved = nil,0
    showRows({},visit,"unfinished scan discarded")
    if restore and visit and db.cache then UF.rank("restore saved prices") end
end

local function endJob(current, outcome, message, trace)
    job = nil
    if outcome == "Scan failed" or outcome == "Scan cancelled" then discardDraft(true) end
    UF.busy = UF.draft ~= nil and outcome == "Scan completed"
    log(current.context,outcome,"stage=%s pass=%d read=%d/%d elapsed=%.3fs message=%s%s",
        current.stage,current.pass or 0,current.read or 0,current.total or 0,GetTime()-current.started,
        message,trace and "\n" .. trace or "")
    -- One line for the whole retry run, however many passes it took.
    local summary = current.recovery and current.recovery()
    if summary then log(current.context,"Snapshot recovery summary","%s",summary) end
    local tone = outcome == "Scan failed" and "error" or "warning"
    status(message,current.context,tone)
    if outcome == "Scan failed" or outcome == "Scan stopped" then tellAway(message) end
end

function UF.cancel(reason)
    if not reason and (job or UF.draft) then
        cancelledSnapshot = db.received
        cancelledAuctionatorStamp = job and job.auctionatorStamp or nil
    end
    if reason == "Auction House closed" then
        discardDraft(false)
        UF.busy = false
    end
    if not job then
        if UF.draft then
            log(UF.draft.context,"Scan cancellation requested","reason=%s",reason or "scan button")
            UF.busy = false
            discardDraft(true)
            status("Scan cancelled.",visit,"warning")
        end
        return
    end
    log(job.context,"Scan cancellation requested","reason=%s",reason or "scan button")
    endJob(job,"Scan cancelled",market and "Scan cancelled — still showing your previous results." or "Scan cancelled.")
end

local function collect(current, stamp, total)
    local context = current.context
    current.stage, current.total, current.pass, current.read = "read auctions",total,1,0
    if UF.draft then discardDraft(false) end
    current.wake, current.retry, current.calm = nil,nil,nil
    snapshot = {total=total,at=stamp}
    local reading = snapshot
    local prices, secondPrices = {}, {}
    local slotCount, requested = {}, {}
    local cursor, distinct = 0, 0
    local pending, retryRows, initialMissing = {}, nil, 0
    local retryDelays, attempt, stalled = {.5, 1, 3, 6, 12}, 0, 0
    local draft = {context=context,at=stamp,prices=prices,secondPrices=secondPrices,total=total}
    local counts, nextProgress = {}, GetTime()+2
    local rowIndex, sampleID, pricesChanged
    local waiting = 0
    current.recovery = function()
        if attempt == 0 and waiting == 0 then return end
        return ("retryPasses=%d recovered=%d stillWaiting=%d auctions=%d"):format(
            attempt,initialMissing-waiting,waiting,total)
    end

    local function defer(index,id,reason)
        if #pending == 0 then sampleID = id end
        pending[#pending+1] = index
        if requestData(requested,id) then counts.requests = (counts.requests or 0)+1 end
        return reason
    end

    local function readRow(index)
        local _, _, _, _, usable, _, _, _, _, price, _, _, _, _, _, _, id, complete = AH.GetReplicateItemInfo(index)
        if complete ~= false and price == 0 then return "bidOnly" end
        if complete ~= false and usable == false then return "unusable" end
        if not id or id <= 0 then return defer(index,nil,"missingID") end

        -- Equip location is shared by all auctions of a base item. Cache both
        -- gear and known non-gear, but retry an unavailable classification.
        local count = slotCount[id]
        if count == nil then
            local found, _, _, loc = item.GetItemInfoInstant(id)
            if not found or loc == nil then return defer(index,id,"classification") end
            count = UF.slots[loc] and #UF.slots[loc] or 0
            slotCount[id] = count
        end
        if count == 0 then return "nonGear" end
        if complete == false or not price then return defer(index,id,"listing") end
        local link = AH.GetReplicateItemLink(index)
        if not link then return defer(index,id,"missingLink") end

        local first, second = prices[link], secondPrices[link]
        if not first then
            prices[link] = price
            distinct = distinct + 1
        elseif count > 1 then
            if price < first then
                prices[link], secondPrices[link] = price, first
            elseif not secondPrices[link] or price < secondPrices[link] then
                secondPrices[link] = price
            end
        elseif price < first then
            prices[link] = price
        end
        if first ~= prices[link] or second ~= secondPrices[link] then pricesChanged = true end
        return "priced"
    end

    local function step()
        local limit = retryRows and #retryRows or total
        current.stage = "read auctions"
        local slice = frameBudget()
        local deadline = debugprofilestop and debugprofilestop()+slice
        local stop = math.min(cursor+(deadline and 500*slice or 500),limit)
        while cursor < stop do
            rowIndex = retryRows and retryRows[cursor+1] or cursor
            local result = readRow(rowIndex)
            counts[result] = (counts[result] or 0)+1
            cursor = cursor+1
            if deadline and cursor%16 == 0 and debugprofilestop() >= deadline then break end
        end
        rowIndex = nil
        current.read = cursor
        if cursor < limit then
            local now = GetTime()
            if now >= nextProgress then
                nextProgress = now+2
                progress(context,"Snapshot read progress","pass=%d read=%d/%d pending=%d retained=%d",
                    current.pass,cursor,limit,#pending,distinct)
            end
            return 0
        end

        local write = current.pass == 1 and log or progress
        write(context,"Snapshot read pass completed",
            "pass=%d read=%d priced=%d bidOnly=%d unusable=%d nonGear=%d pending=%d (missingID=%d classification=%d listing=%d missingLink=%d) itemRequests=%d",
            current.pass,limit,counts.priced or 0,counts.bidOnly or 0,counts.unusable or 0,counts.nonGear or 0,
            #pending,counts.missingID or 0,counts.classification or 0,
            counts.listing or 0,counts.missingLink or 0,counts.requests or 0)
        if attempt == 0 then initialMissing = #pending end
        waiting = #pending
        draft.missing = #pending
        UF.preview, UF.draft = nil,draft
        if #pending > 0 then
            -- Some listings never load. A retry pass that recovers under 1%
            -- of its rows has stalled. After four retries, the last two of them
            -- stalled, keep the scan if at most 5% of it is missing.
            if retryRows then
                local recovered = #retryRows-#pending
                stalled = recovered < math.max(1,#retryRows*.01) and stalled+1 or 0
            end
            if stalled >= 2 and attempt >= 4 and #pending <= total*.05 then
                draft.settled = true
                log(context,"Snapshot read settled","pass=%d auctions=%d unavailable=%d recovered=%d",
                    current.pass,total,#pending,initialMissing-#pending)
                endJob(current,"Scan completed",("Scanned %d auctions (%d couldn't load)."):format(total,#pending))
                UF.rank("snapshot updated",nil,context,current.started)
                return
            end
            -- Let a large comparison finish its pass before incorporating more
            -- prices. A stream of delayed links must not starve publication.
            if attempt == 0 or (pricesChanged and (not ranking or ranking.retry or time() >= stamp+lifetime)) then
                UF.rank("snapshot updated",nil,context,current.started)
                pricesChanged = false
            end
            local remaining = stamp+lifetime-time()
            if remaining <= 0 then
                endJob(current,"Scan stopped",("Scan timed out with %d auctions still missing. Try scanning again."):format(#pending))
                return
            end
            attempt = attempt+1
            current.calm = attempt > #retryDelays and stalled > 0
            current.ids = requested
            retryRows, pending, requested, cursor, counts = pending, {}, {}, 0, {}
            current.stage, current.pass, current.read, current.total = "wait for row details",attempt+1,0,#retryRows
            local delay = math.min(retryDelays[attempt] or (#retryRows <= total*.05 and 10 or 30),remaining)
            progress(context,"Snapshot retry scheduled","pass=%d rows=%d delay=%.1fs stalled=%d sampleIndex=%d itemID=%s",
                current.pass,#retryRows,delay,stalled,retryRows[1],tostring(sampleID))
            UF.draw(context)
            return delay
        end
        log(context,"Snapshot read completed","at=%d auctions=%d variants=%d recovered=%d",
            stamp,total,distinct,initialMissing)
        endJob(current,"Scan completed",("Scanned %d auctions."):format(total))
        UF.rank("snapshot updated",nil,context,current.started)
    end
    local function batch()
        if job ~= current or snapshot ~= reading then return end
        local ok, delay = xpcall(step,UF.trace)
        if not ok then
            current.read = cursor
            local trace = ("auctionIndex=%s\n%s"):format(tostring(rowIndex),delay)
            endJob(current,"Scan failed","Scan interrupted: " .. UF.errorMessage(delay),trace)
            return
        end
        if job == current and snapshot == reading then
            if delay > 0 then schedule(current,delay,batch) else C_Timer.After(0,batch) end
        end
    end
    log(context,"Snapshot read started","at=%d auctions=%d",stamp,total)
    UF.draw(context)
    batch()
end

local function auctionatorStamp()
    local state = type(Auctionator) == "table" and Auctionator.SavedState
    local stamp = type(state) == "table" and state.TimeOfLastReplicateScan
    if type(stamp) == "number" and stamp <= time() and stamp ~= cancelledAuctionatorStamp then return stamp end
end

function UF.openMarket()
    -- Buy searches hide the tab without ending the visit. Leave comparisons
    -- and plans running, and only reload the preview on first open or expiry.
    if UF.draft then
        marketOpened = true
        if not ranking and not market then UF.rank("retry comparison") end
        return
    end
    local refresh = not marketOpened or (UF.preview and time() >= UF.preview.expires)
    if refresh then
        marketOpened = true
        UF.preview = nil
    elseif not ranking and not previewLoad and (UF.preview or db.cache) and
        (not market or (UF.unresolved > 0 and not market.settled)) then
        UF.rank("retry comparison")
    end
    local function showSaved()
        if refresh then UF.rank("finder shown") end
    end
    local stamp = auctionatorStamp()
    if stamp and stamp ~= cancelledSnapshot and time()-stamp < lifetime and not job and (not db.cache or db.cache.at < stamp) and
        AH.GetNumReplicateItems() > 0 then
        showSaved()
        UF.scan("Auctionator scan is newer than saved prices")
        return
    end
    if refresh and not job and db.received and UF.scanCooldown() > 0 and
        (not db.cache or db.cache.at < db.received or ((db.cache.missing or 0) > 0 and not db.cache.settled)) and
        db.received ~= cancelledSnapshot and not cancelledAuctionatorStamp and AH.GetNumReplicateItems() > 0 then
        showSaved()
        UF.scan("resume an unsaved snapshot from the last 15 minutes")
        return
    end
    if not refresh then return end
    local opened, saved = visit, db.cache
    -- Reuse estimates read in the last 15 minutes, unless Auctionator has
    -- finished a full scan since.
    local known = estimates
    if known and known.saved == saved and known.stamp == stamp and
        time()-known.read < lifetime and time() < known.preview.expires then
        UF.preview = known.preview
        log(opened,"Reusing Auctionator estimates","items=%d",known.preview.items)
        UF.rank("Auctionator estimates")
        return
    end
    local ok, read, why = pcall(UF.auctionatorReader,saved)
    if not ok then
        log(opened,"Auctionator cache unavailable","%s",tostring(read))
        showSaved()
        return
    elseif not read then
        log(opened,"Auctionator estimates skipped","reason=%s saved=%s",why or "unknown",describePrices(saved))
        showSaved()
        return
    end
    -- Choose the price source before comparing anything, so the list is not
    -- built from saved prices and then thrown away for estimates.
    previewLoad = {started=GetTime()}
    local function batch()
        if not opened or visit ~= opened then return end
        if UF.draft or db.cache ~= saved then
            previewLoad = nil
            UF.draw(opened)
            return
        end
        local success, done, preview, note = pcall(read)
        if not success or done then previewLoad = nil end
        if not success then
            log(opened,"Auctionator cache unavailable","%s",tostring(done))
            showSaved()
        elseif not done then
            C_Timer.After(0,batch)
        elseif preview then
            UF.preview = preview
            estimates = {preview=preview,saved=saved,stamp=stamp,read=time()}
            log(opened,"Using Auctionator estimates","items=%d variants=%d newestDay=-%d oldestDay=-%d instead of %s",
                preview.items,preview.variants,preview.newestAge,preview.oldestAge,describePrices(saved))
            UF.rank("Auctionator estimates")
        else
            log(opened,"Auctionator estimates skipped","reason=%s saved=%s",note or "unknown",describePrices(saved))
            showSaved()
        end
    end
    batch()
end

function UF.scan(reason)
    if not visit or job or UF.busy then
        log(UF.currentContext(),"Scan ignored","requested=%s reason=%s",reason or "scan button",visit and "scan already active" or "Auction House closed")
        return
    end
    -- Automatic scans already skip the cancelled request. A button click
    -- can rejoin it or read its resident results.
    discardDraft(true)
    cancelledAuctionatorStamp, cancelledSnapshot = nil,nil
    local context = UF.context(visit,"scan")
    local current = {context=context,started=GetTime(),stage="select snapshot"}
    job, UF.busy, flow = current,true,nil
    log(context,"Scan started","reason=%s saved=%s lastReceived=%s",reason or "scan button",describePrices(db.cache),tostring(db.received))
    local function run(work)
        local ok, trace = xpcall(work,UF.trace)
        if not ok then
            local prefix = current.stage == "request snapshot" and "Couldn't start the scan: " or "Scan interrupted: "
            endJob(current,"Scan failed",prefix .. UF.errorMessage(trace),trace)
        end
    end
    local polls = 0
    local request
    local function requestSnapshot()
        if not AH.IsThrottledMessageSystemReady() then
            polls = polls+1
            if polls == 1 then log(context,"Auction House throttled") end
            if GetTime()-current.started >= 15 then
                endJob(current,"Scan stopped","The Auction House is busy. Wait a moment and try scanning again.")
                return
            end
            C_Timer.After(.5,request)
            return
        end
        current.stage = "request snapshot"
        UF.draw(context)
        log(context,"Requesting snapshot","throttledPolls=%d wait=%.3fs",polls,GetTime()-current.started)
        AH.ReplicateItems()
        if job ~= current or current.stage ~= "request snapshot" then return end
        current.stage = "wait for snapshot"
        log(context,"Snapshot requested")
        C_Timer.After(45,function()
            if job == current and current.stage == "wait for snapshot" then
                log(context,"Snapshot still pending","elapsed=%.3fs",GetTime()-current.started)
            end
        end)
    end
    request = function()
        if job == current and current.stage == "wait for throttle" then run(requestSnapshot) end
    end
    run(function()
        local total
        local stamp = auctionatorStamp()
        current.auctionatorStamp = stamp
        if stamp and time()-stamp < lifetime and stamp > (db.received or 0) then
            -- Auctionator stamps the request before the old rows are replaced.
            -- It unregisters this event as soon as the new rows arrive.
            local frame = Auctionator.State and Auctionator.State.FullScanFrameRef
            total = AH.GetNumReplicateItems()
            if frame and frame.inProgress and (total == 0 or
                (frame.IsEventRegistered and frame:IsEventRegistered("REPLICATE_ITEM_LIST_UPDATE"))) then
                current.stage = "wait for snapshot"
                UF.draw(context)
                return
            end
            if total > 0 then
                db.received = stamp
                log(context,"Using Auctionator snapshot","at=%d auctions=%d",stamp,total)
            end
        end
        if not db.received and not stamp then
            total = AH.GetNumReplicateItems()
            if total > 0 then
                db.received = time()
                log(context,"Found an existing snapshot","auctions=%d",total)
            end
        end
        local age = time() - (db.received or 0)
        if age < lifetime then
            total = total or AH.GetNumReplicateItems()
            log(context,"Snapshot cooldown","age=%ds residentAuctions=%d savedMissing=%d",
                age,total,db.cache and db.cache.missing or 0)
            if db.cache and db.cache.at == db.received and ((db.cache.secondPrices and
                ((db.cache.missing or 0) == 0 or db.cache.settled)) or total == 0) then
                endJob(current,"Scan reused saved prices","Refreshed using your saved prices.")
                UF.rank("saved prices selected",nil,context)
            elseif total > 0 then
                collect(current,db.received,total)
            else
                endJob(current,"Scan stopped","No saved prices available yet. Wait for the cooldown to run a fresh scan.")
            end
            return
        end
        current.stage = "wait for throttle"
        UF.draw(context)
        requestSnapshot()
    end)
end

-- The item search currently on the Buy tab, for auctions the client can't
-- look up by ID alone.
local searchKey
local bids = {}

local function auctionDetails(auctionID)
    local info = AH.GetAuctionInfoByID and AH.GetAuctionInfoByID(auctionID)
    if info and info.itemLink and info.buyoutAmount then return info end
    local key = info and info.itemKey or searchKey
    if key and AH.GetNumItemSearchResults then
        for i = 1,AH.GetNumItemSearchResults(key) or 0 do
            local result = AH.GetItemSearchResultInfo(key,i)
            if result and result.auctionID == auctionID then return result end
        end
    end
    return info
end

-- Buyouts and bids both go through PlaceBid. Remember buyouts of the item the
-- player opened from the finder, and wait for the server to confirm them.
local function bidPlaced(auctionID, amount)
    local row = UF.opened
    if not visit or not row then return end
    local info = auctionDetails(auctionID)
    if not info then
        log(visit,"Purchase not tracked","auctionID=%s reason=no auction details",tostring(auctionID))
        return
    end
    local wanted = item.GetItemInfoInstant(row.link)
    local id = info.itemKey and info.itemKey.itemID or info.itemLink and item.GetItemInfoInstant(info.itemLink)
    if id ~= wanted then return end
    if not info.buyoutAmount or info.buyoutAmount <= 0 or amount < info.buyoutAmount then
        log(visit,"Bid placed","name=%s copper=%d",tostring(row.name),amount)
        return
    end
    bids[auctionID] = {link=info.itemLink or row.link,price=amount,row=row}
    log(visit,"Buyout requested","name=%s copper=%d",tostring(row.name),amount)
end

-- The listing just bought is gone. Offer the next known copy, if any.
local function takeListing(link, paid)
    for _, cache in pairs({db.cache or false,UF.preview or false,UF.draft or false}) do
        local first = cache and cache.prices[link]
        if first and first <= paid then
            local second = cache.secondPrices and cache.secondPrices[link]
            cache.prices[link] = second and (second >= paid or second == first) and second or nil
            if second then cache.secondPrices[link] = nil end
        end
    end
end

local function purchaseCompleted(auctionID)
    -- Without an ID, only an unambiguous request can be the one confirmed.
    if auctionID == nil then
        local only = next(bids)
        if only and next(bids,only) == nil then auctionID = only end
    end
    local bid = auctionID ~= nil and bids[auctionID]
    if not bid then return end
    bids[auctionID] = nil
    local key = variantKey(bid.link)
    local same = key == variantKey(bid.row.link)
    local worn = wornCopies(key)
    for _, bought in ipairs(db.bought) do
        if variantKey(bought.link) == key then worn = worn+1 end
    end
    local bought = {link=bid.link,price=bid.price,worn=worn,at=time(),
        name=same and bid.row.name or item.GetItemInfo(bid.link) or bid.row.name}
    db.bought[#db.bought+1] = bought
    takeListing(same and bid.row.link or bid.link,bid.price)
    local budget = UF.budget()
    if budget > 0 then
        UF.setBudget(math.max(0,budget-bid.price))
        db.spentOut = UF.budget() == 0 or nil
    end
    log(visit,"Item bought","name=%s copper=%d budgetCopper=%d waiting=%d",
        tostring(bought.name),bought.price,UF.budget(),#db.bought)
    if not visit then return end
    UF.rank("item bought")
    if UF.purchased then UF.purchased(bought) end
end

function UF.announce(message)
    status(message, UF.currentContext(), "success", 20)
end

if hooksecurefunc and AH.PlaceBid then
    hooksecurefunc(AH,"PlaceBid",function(auctionID, amount)
        local ok, trace = xpcall(function() bidPlaced(auctionID,amount) end,UF.trace)
        if not ok then log(visit,"Purchase not tracked","%s",trace) end
    end)
end

local function onEvent(event, name, success)
    if event == "ADDON_LOADED" then
        if name ~= addon then return end
        UpgradeFinderDB = UpgradeFinderDB or {}
        db = UpgradeFinderDB
        UF.db = db
        UF.startLog(db)
        activeModel()
        db.gold = db.gold or 0
        db.bought = db.bought or {}
        db.silver = math.max(0,math.min(99,math.floor(tonumber(db.silver) or 0)))
        log(nil,"Saved state loaded","profile=%s budgetCopper=%d cachedSnapshot=%s cachedAuctions=%s",
            db.profile or "none",db.gold*10000+db.silver*100,tostring(db.cache and db.cache.at),
            tostring(db.cache and db.cache.total))
    elseif event == "AUCTION_HOUSE_SHOW" then
        notice = nil
        visit = visit or UF.context(nil,"visit")
        duplicateEvents = 0
        log(visit,"Auction House opened")
        clearEquipped()
        -- Every comparison needs the stats of worn gear. Read them while the
        -- player is still on another tab.
        wornWaiting = {}
        for slot = 1,18 do
            local link = GetInventoryItemLink("player",slot)
            if link then
                requestData({},item.GetItemInfoInstant(link))
                readWorn(link)
            end
        end
        UF.enter()
    elseif event == "AUCTION_HOUSE_CLOSED" then
        log(visit,"Auction House closed","duplicateSnapshotEvents=%d",duplicateEvents or 0)
        UF.cancel("Auction House closed")
        stopRanking("Auction House closed")
        stopPlan("Auction House closed")
        UF.preview = nil
        UF.ignored, UF.ignoredCount, ignoreVersion = {}, 0, 0
        UF.opened, searchKey, bids = nil,nil,{}
        db.spentOut = nil
        if db.gold == 0 and db.silver == 0 then db.copper = nil end
        visit, market, snapshot, marketOpened, previewLoad, flow = nil,nil,nil,nil,nil,nil
        UF.leave()
    elseif event == "ITEM_DATA_LOAD_RESULT" or event == "GET_ITEM_INFO_RECEIVED" then
        if name then failed[name] = success == false or nil end
        local link = name and visit and wornWaiting[name]
        if link then
            wornWaiting[name] = nil
            readWorn(link)
        end
        if job and job.wake then job.wake(name) end
        if ranking and ranking.wake then ranking.wake(name) end
    elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
        if not visit then return end
        local total = AH.GetNumReplicateItems()
        local context = job and job.context or visit
        -- Forever can emit this notification repeatedly as item links load.
        -- Consume the same snapshot once, including while a batch is running.
        if snapshot and snapshot.total == total and time()-snapshot.at < lifetime then
            duplicateEvents = duplicateEvents+1
            if job and job.wake then job.wake() end
            return
        end
        log(context,"Snapshot received","auctions=%d stage=%s wait=%.3fs",total,
            job and job.stage or "no scan",job and GetTime()-job.started or 0)
        if total == 0 then
            if job then
                discardDraft(true)
                endJob(job,"Scan stopped","No auctions were returned. Try scanning again.")
            end
            return
        end
        db.received = time()
        if UF.draft and not job then
            discardDraft(false)
            UF.busy = false
            snapshot = {total=total,at=db.received}
            UF.scan("new snapshot replaced an unfinished scan")
            return
        end
        if job then
            if job.pass then
                log(context,"Snapshot changed during read","previousTotal=%d read=%d/%d newTotal=%d",
                    snapshot.total,job.read,job.total,total)
            end
            collect(job,db.received,total)
        else
            snapshot = {total=total,at=db.received}
            local stamp = auctionatorStamp()
            if stamp and time()-stamp < lifetime and UF.visible() then UF.scan("Auctionator scan arrived") end
        end
    elseif event == "TRAIT_CONFIG_UPDATED" or event == "ACTIVE_TALENT_GROUP_CHANGED" then
        if db then
            if event == "ACTIVE_TALENT_GROUP_CHANGED" then
                db.manualProfile = nil
                local class = select(2, UnitClass("player"))
                if class == "MAGE" then db.profile = "Mage"
                elseif class == "WARLOCK" then db.profile = "Warlock" end
            end
            local prevProfile, prevLabel, prevCtx = db.profile, UF.profileLabel, lastContextKey
            activeModel()
            if (prevProfile ~= db.profile or prevLabel ~= UF.profileLabel or prevCtx ~= lastContextKey) and visit and (marketOpened or UF.visible()) then
                UF.rank("talents changed")
            end
        end
    elseif event == "PLAYER_LEVEL_UP" then
        if visit and (marketOpened or UF.visible()) then
            UF.rank("level changed",name)
        else
            activeModel(name)
        end
    elseif event == "PLAYER_LOGOUT" then
        log(UF.currentContext(),"Session ended","scanStage=%s comparisonActive=%s planActive=%s duplicateSnapshotEvents=%d",
            job and job.stage or "none",tostring(ranking ~= nil),tostring(plan ~= nil and not plan.ready),duplicateEvents or 0)
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
        searchKey = name
    elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
        purchaseCompleted(name)
    elseif event == "PLAYER_EQUIPMENT_CHANGED" and db then
        clearEquipped()
        if visit and (marketOpened or UF.visible()) then UF.rank("equipment changed") end
    end
end

events:SetScript("OnEvent", function(_, event, name, success)
    local ok, trace = xpcall(function() onEvent(event,name,success) end,UF.trace)
    if not ok then
        log(UF.currentContext(),"Event failed","event=%s\n%s",event,trace)
        if job and event == "REPLICATE_ITEM_LIST_UPDATE" then
            endJob(job,"Scan failed","Scan interrupted: " .. UF.errorMessage(trace))
        elseif geterrorhandler then
            geterrorhandler()(trace)
        end
    end
end)
for _,event in ipairs({"ADDON_LOADED","AUCTION_HOUSE_SHOW","AUCTION_HOUSE_CLOSED","REPLICATE_ITEM_LIST_UPDATE",
    "ITEM_DATA_LOAD_RESULT","GET_ITEM_INFO_RECEIVED","TRAIT_CONFIG_UPDATED","ACTIVE_TALENT_GROUP_CHANGED",
    "PLAYER_EQUIPMENT_CHANGED","PLAYER_LEVEL_UP","PLAYER_LOGOUT","ITEM_SEARCH_RESULTS_UPDATED",
    "AUCTION_HOUSE_PURCHASE_COMPLETED"}) do events:RegisterEvent(event) end
