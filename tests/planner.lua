-- Run from the repository root: lua5.1 tests/planner.lua
local UF = {}
assert(loadfile("UpgradeFinder/Ranking.lua"))("UpgradeFinder", UF)
assert(loadfile("UpgradeFinder/Planner.lua"))("UpgradeFinder", UF)

local function auction(name, loc, scores, price, secondPrice, group, limit)
    return {name=name, link=name, loc=loc, scores=scores, price=price, secondPrice=secondPrice,
        group=group, limit=limit}
end

local function worn(name, loc, points, group, limit, scores)
    return {link=name, loc=loc, points=points, group=group, limit=limit, scores=scores}
end

-- Independent scoring of a final outfit. Nothing here ranks candidates, prunes
-- by price or compares individual improvements. Check stock and group limits
-- against the whole outfit, including retained pieces.
local function valueOf(outfit, gear, budget)
    local main = outfit[16]
    if main and main.item.loc == "INVTYPE_2HWEAPON" and outfit[17] then return end
    local groups, copies, usedWorn = {}, {}, {}
    local price, gain = 0, 0
    for slot, pick in pairs(outfit) do
        local item = pick.item
        if pick.from then
            if usedWorn[pick.from] then return end
            usedWorn[pick.from] = true
            if pick.from == slot then
                gain = gain + (item.points or 0)
            else
                local replacement = outfit[pick.from]
                if not replacement or replacement.from then return end
                gain = gain + item.scores[slot]
            end
        else
            local n = (copies[item] or 0) + 1
            copies[item] = n
            if n > 2 or (n == 2 and not item.secondPrice) then return end
            price = price + (n == 1 and item.price or item.secondPrice)
            gain = gain + item.scores[slot]
        end
        if item.group then
            local group = groups[item.group] or {count=0, limit=item.limit or 1}
            group.count = group.count + 1
            group.limit = math.min(group.limit, item.limit or 1)
            groups[item.group] = group
        end
    end
    if price > budget then return end
    for _,group in pairs(groups) do
        if group.count > group.limit then return end
    end
    for slot,item in pairs(gear) do
        if not item.points and (not outfit[slot] or outfit[slot].from ~= slot) then return end
        gain = gain - (item.points or 0)
    end
    return gain, price
end

local function exhaustive(auctions, gear, budget)
    local options = {}
    for slot,item in pairs(gear) do options[slot] = {{item=item, from=slot}} end
    for _,item in ipairs(auctions) do
        for slot in pairs(item.scores) do
            options[slot] = options[slot] or {false}
            table.insert(options[slot], {item=item})
        end
    end
    for slot=16,17 do
        local item, other = gear[slot], 33-slot
        if item and item.loc == "INVTYPE_WEAPON" and item.scores and item.scores[other] then
            options[other] = options[other] or {false}
            table.insert(options[other], {item=item, from=slot})
        end
    end
    if gear[17] then table.insert(options[17], false) end -- A new two-hander can clear this slot.
    local slots = {}
    for slot in pairs(options) do slots[#slots+1] = slot end
    table.sort(slots)
    local bestGain, bestPrice = 0, 0
    local outfit = {}
    local function visit(index)
        local slot = slots[index]
        if slot then
            for _,pick in ipairs(options[slot]) do
                outfit[slot] = pick or nil
                visit(index+1)
            end
            outfit[slot] = nil
        else
            if gear[17] and not outfit[17] and not (outfit[16] and outfit[16].item.loc == "INVTYPE_2HWEAPON") then return end
            local gain,price = valueOf(outfit,gear,budget)
            if gain and (gain > bestGain or (gain == bestGain and price < bestPrice)) then
                bestGain, bestPrice = gain, price
            end
        end
    end
    visit(1)
    return bestGain, bestPrice
end

local function close(a,b)
    return type(a)=="number" and type(b)=="number" and math.abs(a-b)<1e-6
end

-- Check the actionable shopping rows as well as the optimizer's claimed totals.
local function verifyRows(rows, auctions, gear, budget, spent, gain)
    local byLink, outfit, boughtSlots = {}, {}, {}
    for _,item in ipairs(auctions) do byLink[item.link] = item end
    for slot,item in pairs(gear) do outfit[slot] = {item=item,from=slot} end
    for _,r in ipairs(rows) do
        if r.moved then
            local move = r.moved
            assert(gear[move.from] and gear[move.from].link==move.link, "move references unknown equipment")
            outfit[move.to] = {item=gear[move.from],from=move.from}
            outfit[move.from] = nil
        end
    end
    local cost, displayedGain = 0, 0
    for _,r in ipairs(rows) do
        local item = assert(byLink[r.link], "shopping row missing auction")
        assert(not boughtSlots[r.slot] and item.scores[r.slot], "incompatible purchase slot")
        boughtSlots[r.slot] = true
        cost = cost + r.price
        displayedGain = displayedGain + r.gain
        if item.loc == "INVTYPE_2HWEAPON" then outfit[17] = nil end
        outfit[r.slot] = {item=item}
    end
    local actualGain, actualPrice = valueOf(outfit,gear,budget)
    assert(actualGain, "infeasible shopping list")
    assert(cost==spent and actualPrice==spent and close(actualGain,gain) and close(displayedGain,gain),
        "shopping rows disagree with totals")
end

local checked = 0
local function verify(label, auctions, gear, budget, expectedGain, expectedPrice, skipOracle)
    local referenceGain, referencePrice = expectedGain, expectedPrice
    if not skipOracle then
        referenceGain,referencePrice = exhaustive(auctions,gear,budget)
        if expectedGain then
            assert(close(referenceGain,expectedGain) and referencePrice==expectedPrice, "fixture mismatch: " .. label)
        end
    end
    local rows, spent, gain
    if skipOracle then
        -- This is the in-game execution pattern. A scan can take several frames.
        local pauses = 0
        local worker = coroutine.create(function()
            return UF.plan(auctions,gear,budget,function()
                pauses = pauses + 1
                if pauses == 1 then coroutine.yield() end
            end)
        end)
        repeat
            local ok
            ok,rows,spent,gain = coroutine.resume(worker)
            assert(ok,tostring(rows))
        until coroutine.status(worker)=="dead"
        assert(pauses>0,"large planner run never yielded control")
    else
        rows,spent,gain = UF.plan(auctions,gear,budget,function() end)
    end
    assert(close(gain,referenceGain) and spent==referencePrice,
        ("%s: actual %s score / %s copper, optimal %s score / %s copper"):format(label,tostring(gain),
            tostring(spent),tostring(referenceGain),tostring(referencePrice)))
    local ok,err = pcall(verifyRows,rows,auctions,gear,budget,spent,gain)
    assert(ok,label .. ": " .. tostring(err))
    checked = checked+1
end

local function ring(name, score, price, secondPrice, group, limit)
    return auction(name,"INVTYPE_FINGER",{[11]=score,[12]=score},price,secondPrice,group,limit)
end
local function trinket(name, score, price, secondPrice, group, limit)
    return auction(name,"INVTYPE_TRINKET",{[13]=score,[14]=score},price,secondPrice,group,limit)
end
local function head(name, score, price, group, limit)
    return auction(name,"INVTYPE_HEAD",{[1]=score},price,nil,group,limit)
end
local function chest(name, score, price, group, limit)
    return auction(name,"INVTYPE_CHEST",{[5]=score},price,nil,group,limit)
end
local function weapon(name, main, off, price)
    return auction(name,"INVTYPE_WEAPON",{[16]=main,[17]=off},price)
end
local function twoHand(name, score, price)
    return auction(name,"INVTYPE_2HWEAPON",{[16]=score},price)
end
local function shield(name, score, price)
    return auction(name,"INVTYPE_SHIELD",{[17]=score},price)
end
verify("empty budget",{head("cap",10,1)}, {},0,0,0)
verify("two upgrades beat the highest points-per-copper choice",{
    head("cap",8,5),chest("robe",9,6),auction("greaves","INVTYPE_LEGS",{[7]=9},6)
}, {},12,18,12)
verify("two upgrades beat the highest single gain",{
    head("cap",12,8),chest("robe",9,6),auction("greaves","INVTYPE_LEGS",{[7]=9},6)
}, {},12,18,12)
verify("same score takes lower buyout",{head("silk",10,22),head("linen",10,9)}, {},24,10,9)
verify("retain zero gain upgrade",{head("new",12,4)},{[1]=worn("old","INVTYPE_HEAD",12)},4,0,0)
verify("missing equipped item details lock its slot",{head("cap",10,4)},{[1]=worn("unknown","INVTYPE_HEAD",nil)},4,0,0)
verify("one ring listing fills only one finger",{ring("only",9,2)}, {},8,9,2)
verify("second cheap variant beats expensive second copy",{ring("first",10,2,8),ring("other",9,4)}, {},7,19,6)
verify("pay actual second-copy price",{ring("pair",10,2,7)}, {},9,20,9)
verify("group count applies to both trinket copies",{trinket("idol",7,3,3,"idol",1)}, {},6,7,3)
verify("two copies allowed by group of two",{trinket("charm",5,2,3,"set",2)}, {},5,10,5)
verify("retained unique ring blocks a cross-slot purchase",{head("lion",12,3,"lion",1)},
    {[11]=worn("mark","INVTYPE_FINGER",8,"lion",1)},6,0,0)
verify("small loss releases unique group for bigger upgrade",{head("lion",12,3,"lion",1),chest("plain",4,1)},
    {[5]=worn("hide","INVTYPE_CHEST",5,"lion",1)},4,11,4)
verify("two new unique pieces fight over a shared group",{chest("chest",7,3,"alpha",1),head("helm",8,2,"alpha",1)},
    {},5,8,2)
verify("two-hander displaces both hands",{twoHand("staff",15,6)},
    {[16]=worn("sword","INVTYPE_WEAPONMAINHAND",9),[17]=worn("shield","INVTYPE_SHIELD",7)},6,0,0)
verify("new one-hand and shield can beat worn two-hander",{weapon("sword",8,nil,3),shield("buckler",9,3)},
    {[16]=worn("staff","INVTYPE_2HWEAPON",12)},6,5,6)
verify("shield alone cannot share worn two-hander",{shield("buckler",40,3)},
    {[16]=worn("staff","INVTYPE_2HWEAPON",12)},3,0,0)
verify("best pair beats equally priced two-hander",{weapon("axe",13,nil,4),shield("wall",12,3),twoHand("staff",23,7)},
    {},7,25,7)
verify("move equipped main weapon to offhand",{weapon("keen",16,nil,7)},
    {[16]=worn("old","INVTYPE_WEAPON",13,nil,nil,{[16]=13,[17]=7}),[17]=worn("guard","INVTYPE_SHIELD",2)},7,8,7)

-- Small, repeatable markets cover combinations of hand swaps, paired slots,
-- group limits and prices that are less obvious than the hand-built fixtures.
local seed = 8507
local function pick(n)
    seed = seed * 48271 % 2147483647
    return 1 + seed % n
end
local function optionalGroup()
    local g=pick(5)
    return g<=2 and ("category"..g) or nil
end
for trial=1,140 do
    local offers,gear = {},{}
    for i=1,8 do
        local kind,ep,price = pick(7),pick(25)/2,pick(14)
        local group = optionalGroup()
        local name = "item"..i
        if kind==1 then offers[i]=head(name,ep,price,group,1)
        elseif kind==2 then offers[i]=chest(name,ep,price,group,1)
        elseif kind==3 then offers[i]=ring(name,ep,price,pick(2)==1 and price+pick(5) or nil,group,1)
        elseif kind==4 then offers[i]=trinket(name,ep,price,nil,group,1)
        elseif kind==5 then offers[i]=weapon(name,ep,pick(12)/2,price)
        elseif kind==6 then offers[i]=twoHand(name,ep,price)
        else offers[i]=shield(name,ep,price) end
    end
    gear[11]=worn("worn ring","INVTYPE_FINGER",pick(8),optionalGroup(),1)
    if pick(2)==1 then gear[16]=worn("worn staff","INVTYPE_2HWEAPON",pick(12)) end
    verify("random market "..trial,offers,gear,pick(26))
end

-- Duplicate and dominated listings are common on busy markets. This known
-- optimum is cheap to verify even with thousands of inputs.
local large = {}
for i=1,1000 do
    large[#large+1]=head("cap"..i,10,1+i)
    large[#large+1]=chest("robe"..i,9,1+i)
    large[#large+1]=ring("band"..i,8,1+i)
end
local start = os.clock()
verify("3,000 prices",large,{},3000,35,9,true)
print(("%d planner checks passed. 3,000-price market in %.2fs."):format(checked,os.clock()-start))
