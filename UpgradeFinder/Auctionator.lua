local _, UF = ...

-- Ignore Auctionator history older than this many days before today.
local maxAge = 6

local function newestDay(history, today)
    local best
    for day in pairs(history) do
        day = tonumber(day)
        if day and day <= today and (not best or day > best) then best = day end
    end
    return best
end

-- Auctionator's API looks up individual prices but doesn't enumerate items.
-- Read the active realm's decoded Forever database without modifying it.
-- The reader runs in batches. It finishes with the estimates, or with no
-- estimates and a note saying why they were not used.
function UF.auctionatorReader(saved)
    local a = Auctionator
    local records = a and a.Database and a.Database.db
    local epoch = a and a.Constants and a.Constants.SCAN_DAY_0
    if type(records) ~= "table" or type(epoch) ~= "number" then return nil, "Auctionator price data not loaded" end
    local today = math.floor((time()-epoch)/86400)
    local start = epoch + today*86400
    -- Daily history can't order observations within one day. Only days after
    -- the saved scan's day are newer than it.
    local after = today - maxAge - 1
    if saved then
        if saved.at >= start then return nil, "saved scan is from today" end
        if time()-saved.at < 900 then return nil, "saved scan is under 15 minutes old" end
        after = math.max(after, math.floor((saved.at-epoch)/86400))
    end

    local bonuses, variants, prices = {}, {}, {}
    for bonus,label in pairs(a.Utilities and a.Utilities.SuffixBonusIDs or {}) do
        bonuses[tostring(label)] = bonus
    end
    local items, newest, oldest = 0, nil, nil
    local savedIDs, savedItems = {}, 0
    local key, record, link
    local reading = true

    local function finish()
        local ids, variantCount = {}, 0
        for entry in pairs(prices) do
            variantCount = variantCount+1
            local id = entry:match("^item:(%d+)")
            if not ids[id] then ids[id], items = true, items+1 end
        end
        if items == 0 then return true, nil, "Auctionator has no gear prices newer than the saved scan" end
        -- A few items seen this morning must not hide a full saved scan.
        if items*2 < savedItems then
            return true, nil, ("estimates cover %d item%s but the saved scan covers %d, newest data %dd old"):format(
                items,items == 1 and "" or "s",savedItems,today-newest)
        end
        return true, {prices=prices, at=epoch+newest*86400, expires=start+86400,
            newestAge=today-newest, oldestAge=today-oldest, items=items, variants=variantCount}
    end

    local function read()
        for _=1,500 do
            if reading then
                key, record = next(records,key)
                if not key then
                    -- A base key also includes the cheapest random suffix.
                    for id in pairs(variants) do prices["item:" .. id] = nil end
                    reading = false
                    if not saved then return finish() end
                elseif type(key) == "string" and type(record) == "table" then
                    local id,label = key:match("^gr:(%d+):(%d+)$")
                    if id then variants[id] = true else id = key:match("^%d+$") end
                    local price = record.m
                    local day = id and (not label or bonuses[label]) and type(price) == "number" and
                        price > 0 and price < math.huge and type(record.h) == "table" and newestDay(record.h,today)
                    if day and day > after then
                        local _,_,_,loc = C_Item.GetItemInfoInstant(tonumber(id))
                        if UF.slots[loc] then
                            local entry = "item:" .. id
                            if label then entry = entry .. string.rep(":",12) .. "1:" .. bonuses[label] end
                            prices[entry] = math.ceil(price)
                            newest = math.max(newest or day, day)
                            oldest = math.min(oldest or day, day)
                        end
                    end
                end
            else
                -- Count the saved scan's base items to compare coverage.
                link = next(saved.prices,link)
                if not link then return finish() end
                local id = link:match("item:(%d+)")
                if id and not savedIDs[id] then savedIDs[id], savedItems = true, savedItems+1 end
            end
        end
        return false
    end
    return read
end
