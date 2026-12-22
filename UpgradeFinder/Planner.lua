local _, UF = ...

-- Solve rings, trinkets, and both hands together. All other slots form a
-- single-choice group. A group can always keep the current equipment.
local blocks = {{1},{2},{3},{4},{5},{6},{7},{8},{9},{10},{11,12},{13,14},{15},{16,17},{18}}
local blockOf = {}
for index, slots in ipairs(blocks) do
    for _, slot in ipairs(slots) do blockOf[slot] = index end
end

-- Lua 5.1 cannot yield through table.sort's comparison callback. Sort small
-- runs natively and allow cooperative scheduling while merging larger runs.
local function sortArray(values, less, tick)
    local n = #values
    local width = 128
    if n <= width then table.sort(values, less) return end
    for start = 1, n, width do
        local part = {}
        for i = start, math.min(start + width - 1, n) do part[#part + 1] = values[i] end
        table.sort(part, less)
        for i, value in ipairs(part) do values[start + i - 1] = value end
        tick(width)
    end
    local source, dest = values, {}
    while width < n do
        for start = 1, n, width * 2 do
            local middle = math.min(start + width, n + 1)
            local stop = math.min(start + 2 * width - 1, n)
            local left, right = start, middle
            for i = start, stop do
                if right <= stop and (left >= middle or less(source[right], source[left])) then
                    dest[i] = source[right]
                    right = right + 1
                else
                    dest[i] = source[left]
                    left = left + 1
                end
                tick(1)
            end
        end
        source, dest = dest, source
        width = width * 2
    end
    if source ~= values then
        for i = 1, n do values[i] = source[i] tick(1) end
    end
end

local function cheaper(a,b) return a < b end
local function purchaseOrder(a,b)
    if a.price ~= b.price then return a.price < b.price end
    if a.points ~= b.points then return a.points > b.points end
    return a.buy.link < b.buy.link
end

-- Within one slot, two cheaper, stronger choices from different item families
-- cannot both be blocked by the item selected in its paired slot. A family
-- shares either a unique category or the same physical auction stock. Keep
-- separate frontiers for restrictions that other equipment blocks can see.
local function keepChoice(front, family, points, needTwo)
    if front.first and not needTwo and front.first.points >= points then return false end
    if front.second and front.second.points >= points then return false end
    if front.first and front.first.family == family then
        front.first.points = math.max(front.first.points,points)
    elseif not front.first or points > front.first.points then
        front.second, front.first = front.first, {family=family,points=points}
    elseif not front.second or points > front.second.points then
        front.second = {family=family,points=points}
    end
    return true
end

local function prunePurchases(options, paired, tick)
    sortArray(options, purchaseOrder, tick)
    local result, fronts = {}, {}
    for _, opt in ipairs(options) do
        local group = opt.group
        local partition = group and group.shared and group.id or 0
        -- Two-handers and one-handers have different offhand compatibility.
        if opt.loc == "INVTYPE_2HWEAPON" then partition = -partition - 1 end
        local front = fronts[partition]
        if not front then
            front = {groups={}}
            fronts[partition] = front
        end
        -- All variants in a category face the same unique limit. A unique
        -- ring with limit one can always substitute for a worse ring in the
        -- same category, since that category cannot occupy the other finger.
        local keep = true
        if group then
            local localFront = front.groups[group]
            if not localFront then localFront = {} front.groups[group] = localFront end
            keep = keepChoice(localFront, opt.buy, opt.points, paired and group.limit > 1)
        end
        if keep and keepChoice(front,group or opt.buy,opt.points,paired) then
            result[#result+1] = opt
        end
        tick(1)
    end
    return result
end

-- Collapse equal costs first. For identical remaining unique-category counts,
-- higher cost can improve the answer only if it buys strictly more score.
local function offer(buckets, key, cost, gain, counts, parent, first, second)
    local bucket = buckets[key]
    if not bucket then bucket = {} buckets[key] = bucket end
    local previous = bucket[cost]
    if not previous or gain > previous.gain then
        bucket[cost] = {cost=cost,gain=gain,counts=counts,parent=parent,first=first,second=second}
    end
end

local function frontiers(buckets, tick)
    local result = {}
    for _, bucket in pairs(buckets) do
        local costs = {}
        for cost in pairs(bucket) do costs[#costs+1] = cost tick(1) end
        sortArray(costs, cheaper, tick)
        local maxGain = -math.huge
        for _, cost in ipairs(costs) do
            local entry = bucket[cost]
            if entry.gain > maxGain then
                result[#result+1] = entry
                maxGain = entry.gain
            end
            tick(1)
        end
    end
    return result
end

local function countKey(counts)
    if not counts then return "" end
    local ids = {}
    for id in pairs(counts) do ids[#ids+1] = id end
    table.sort(ids)
    for i,id in ipairs(ids) do ids[i] = id .. "=" .. counts[id] end
    return table.concat(ids,",")
end

local function kept(slot, item)
    return {slot=slot, source=slot, loc=item and item.loc, points=item and item.points or 0, price=0}
end

local function blockChoices(slots, choices, gear, budget, tick)
    local firstSlot, secondSlot = slots[1], slots[2]
    local base = gear[firstSlot] and gear[firstSlot].points or 0
    if secondSlot then base = base + (gear[secondSlot] and gear[secondSlot].points or 0) end
    local buckets = {}
    local function consider(a,b)
        tick(1)
        if b and a.source and a.source == b.source then return end
        -- Moving retained items is permitted as part of a purchase. A free
        -- stand-alone weapon rearrangement is outside a shopping plan.
        if not a.buy and (not b or not b.buy) and
            (a.source ~= firstSlot or (b and b.source ~= secondSlot)) then return end
        local cost = a.price + (b and b.price or 0)
        if b and a.buy and a.buy == b.buy then
            if not a.buy.secondPrice then return end
            cost = a.price + a.buy.secondPrice
        end
        if cost > budget then return end
        local ag, bg = a.group, b and b.group
        if ag and ag == bg and ag.limit < 2 then return end
        local counts
        if ag and ag.shared then counts = {[ag.id]=1} end
        if bg and bg.shared then
            counts = counts or {}
            counts[bg.id] = (counts[bg.id] or 0) + 1
        end
        offer(buckets, countKey(counts), cost, a.points + (b and b.points or 0) - base, counts, nil, a, b)
    end
    for _,a in ipairs(choices[firstSlot]) do
        if not secondSlot then
            consider(a)
        elseif a.loc == "INVTYPE_2HWEAPON" then
            if not gear[17] or gear[17].points ~= nil then consider(a) end
        else
            for _,b in ipairs(choices[secondSlot]) do consider(a,b) end
        end
    end
    return frontiers(buckets,tick)
end

-- Forget a unique category after its last equipment block. This keeps states
-- with no outstanding restrictions on a single price/gain frontier.
local function joinCounts(old, incoming, groups, block)
    if not old and not incoming then return true,nil end
    local active
    if old then
        for id,n in pairs(old) do
            if groups[id].last > block then
                active = active or {}
                active[id] = n
            end
        end
    end
    if incoming then
        for id,n in pairs(incoming) do
            local total = n + (old and old[id] or 0)
            if total > groups[id].limit then return false end
            if groups[id].last > block then
                active = active or {}
                active[id] = total
            end
        end
    end
    return true,active
end

local function appendRows(rows, first, second, gear)
    local added = {}
    for _,opt in ipairs({first,second}) do
        if opt.buy then
            local item, slot = opt.buy, opt.slot
            local worn = gear[slot]
            local baseline = worn and worn.points or 0
            local off
            if opt.loc == "INVTYPE_2HWEAPON" and gear[17] then
                baseline = baseline + gear[17].points
                off = gear[17].link
            end
            local price = opt.price
            if opt == second and first.buy == item then price = item.secondPrice end
            local row = {link=item.link,name=item.name,icon=item.icon,price=price,slot=slot,owned=item.owned,
                gain=opt.points-baseline,old=worn and worn.link,off=off}
            rows[#rows+1] = row
            added[#added+1] = row
        end
    end
    for _,opt in ipairs({first,second}) do
        if opt.source and opt.source ~= opt.slot then
            -- With two hands, a move accompanies exactly one purchase. Show
            -- the net change across both hands on that purchase's row.
            local row = added[1]
            local baseline = (gear[16] and gear[16].points or 0) + (gear[17] and gear[17].points or 0)
            row.gain = first.points + second.points - baseline
            row.percent = baseline > 0 and 100*row.gain/baseline or nil
            row.moved = {link=gear[opt.source].link,from=opt.source,to=opt.slot}
            return
        end
    end
    for _,row in ipairs(added) do
        local baseline = gear[row.slot] and gear[row.slot].points or 0
        if row.off then baseline = baseline + gear[17].points end
        row.percent = baseline > 0 and 100*row.gain/baseline or nil
    end
end

function UF.plan(candidates, gear, budget, yieldWork)
    if budget <= 0 or #candidates == 0 then return {},0,0 end
    local work = 0
    local function tick(units)
        work = work + units
        if work >= 128 then
            work = 0
            if yieldWork then yieldWork() end
        end
    end
    local groups, byName = {}, {}
    local function groupFor(item,slot)
        if not item or not item.group then return end
        local block = blockOf[slot]
        local group = byName[item.group]
        if not group then
            group = {id=#groups+1,first=block,last=block,limit=item.limit or 1}
            groups[group.id] = group
            byName[item.group] = group
        else
            group.first = math.min(group.first,block)
            group.last = math.max(group.last,block)
            group.shared = group.first ~= group.last
            group.limit = math.min(group.limit,item.limit or 1)
        end
        return group
    end
    local choices = {}
    for slot = 1,18 do choices[slot] = {} end
    for _,item in ipairs(candidates) do
        if item.price <= budget then
            for slot,points in pairs(item.scores) do
                if choices[slot] and (not gear[slot] or gear[slot].points ~= nil) then
                    local opts = choices[slot]
                    opts[#opts+1] = {buy=item,slot=slot,loc=item.loc,points=points,price=item.price,
                        group=groupFor(item,slot)}
                end
            end
        end
        tick(1)
    end
    local incumbents = {}
    for slot = 1,18 do
        local opt = kept(slot,gear[slot])
        opt.group = groupFor(gear[slot],slot)
        incumbents[slot] = opt
    end
    for slot = 1,18 do
        choices[slot] = prunePurchases(choices[slot],#blocks[blockOf[slot]] == 2,tick)
        choices[slot][#choices[slot]+1] = incumbents[slot]
    end
    for slot = 16,17 do
        local worn, other = gear[slot], 33-slot
        if worn and worn.points and worn.loc == "INVTYPE_WEAPON" and worn.scores and worn.scores[other]
            and (not gear[other] or gear[other].points ~= nil) then
            local opt = {slot=other,source=slot,points=worn.scores[other],price=0,loc=worn.loc,
                group=incumbents[slot].group}
            choices[other][#choices[other]+1] = opt
        end
    end
    local frontier = {{cost=0,gain=0}}
    for index,slots in ipairs(blocks) do
        local options = blockChoices(slots,choices,gear,budget,tick)
        local buckets = {}
        for _,state in ipairs(frontier) do
            for _,opt in ipairs(options) do
                local cost = state.cost + opt.cost
                if cost <= budget then
                    local valid, counts = joinCounts(state.counts,opt.counts,groups,index)
                    if valid then
                        offer(buckets,countKey(counts),cost,state.gain+opt.gain,counts,state,opt.first,opt.second)
                    end
                end
                tick(1)
            end
        end
        frontier = frontiers(buckets,tick)
    end
    local best = frontier[#frontier]
    if not best or best.gain <= 0 then return {},0,0 end
    local rows, state = {}, best
    while state.parent do
        appendRows(rows,state.first,state.second,gear)
        state = state.parent
    end
    table.sort(rows,function(a,b) return a.slot < b.slot end)
    return rows,best.cost,best.gain
end
