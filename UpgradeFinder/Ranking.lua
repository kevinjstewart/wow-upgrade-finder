local _, UF = ...

local slots = {
    INVTYPE_HEAD={1}, INVTYPE_NECK={2}, INVTYPE_SHOULDER={3}, INVTYPE_CHEST={5}, INVTYPE_ROBE={5},
    INVTYPE_WAIST={6}, INVTYPE_LEGS={7}, INVTYPE_FEET={8}, INVTYPE_WRIST={9}, INVTYPE_HAND={10},
    INVTYPE_FINGER={11,12}, INVTYPE_TRINKET={13,14}, INVTYPE_CLOAK={15}, INVTYPE_WEAPON={16,17},
    INVTYPE_2HWEAPON={16}, INVTYPE_WEAPONMAINHAND={16}, INVTYPE_WEAPONOFFHAND={17}, INVTYPE_SHIELD={17},
    INVTYPE_HOLDABLE={17}, INVTYPE_RANGED={18}, INVTYPE_RANGEDRIGHT={18}, INVTYPE_THROWN={18}, INVTYPE_RELIC={18},
}
UF.slots = slots
UF.slotNames = {"Head","Neck","Shoulders","Shirt","Chest","Waist","Legs","Feet","Wrists","Hands","Ring 1","Ring 2",
    "Trinket 1","Trinket 2","Back","Main hand","Off hand","Ranged"}

-- Weapon setups a player can ask for. "shield" is a one-hander with a shield.
function UF.weaponFits(style, loc, slot)
    if style == "any" or (slot ~= 16 and slot ~= 17) then return true end
    if style == "2h" then return loc == "INVTYPE_2HWEAPON" end
    if loc == "INVTYPE_2HWEAPON" then return false end
    return style ~= "shield" or slot == 16 or loc == "INVTYPE_SHIELD"
end

-- Missing stats for occupied slots block that comparison until item data loads.
local function exceedsLimit(equipped, group, limit, slot, twoHand)
    if not group then return false end
    local count = 0
    for index, worn in pairs(equipped) do
        if index ~= slot and not (twoHand and index == 17) and worn.group == group then
            count = count + 1
        end
    end
    return count >= limit
end

function UF.compare(loc, points, equipped, dualWield, group, limit)
    local best, target, percent
    for _, slot in ipairs(slots[loc] or {}) do
        local old = equipped[slot]
        local main = equipped[16]
        local off = equipped[17]
        local blocked = slot == 17 and ((main and main.loc == "INVTYPE_2HWEAPON") or
            ((loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONOFFHAND") and not dualWield))
        if not blocked and (not old or old.points) and not exceedsLimit(equipped, group, limit, slot, loc == "INVTYPE_2HWEAPON") then
            local cost = old and old.points or 0
            if loc == "INVTYPE_2HWEAPON" and off then
                cost = off.points and cost + off.points
            end
            if cost then
                local score = points
                if type(points) == "table" then score = points[slot] end
                local gain = score and score - cost
                if gain and gain > 0 and (not best or gain > best) then
                    best, target = gain, slot
                    percent = cost > 0 and gain * 100 / cost or nil
                end
            end
        end
    end
    return best, target, percent
end

function UF.shortlist(rows, sortKey, ascending)
    if sortKey == true then
        sortKey, ascending = "value", false
    elseif sortKey == false or sortKey == nil then
        sortKey, ascending = "gain", false
    elseif ascending == nil then
        ascending = sortKey == "price" or sortKey == "name" or sortKey == "slot"
    end
    local result = {}
    for _, row in ipairs(rows) do
        result[#result+1] = row
    end
    table.sort(result, function(a,b)
        if sortKey == "percent" then
            if (a.percent == nil) ~= (b.percent == nil) then return a.percent ~= nil end
            if a.percent and b.percent and a.percent ~= b.percent then
                if ascending then return a.percent < b.percent end
                return a.percent > b.percent
            end
        elseif sortKey == "price" then
            if a.price ~= b.price then
                if ascending then return a.price < b.price end
                return a.price > b.price
            end
        elseif sortKey == "name" then
            local la, lb = (a.name or ""):lower(), (b.name or ""):lower()
            if la ~= lb then
                if ascending then return la < lb end
                return la > lb
            end
        elseif sortKey == "slot" then
            if a.slot ~= b.slot then
                if ascending then return a.slot < b.slot end
                return a.slot > b.slot
            end
        else
            local left = sortKey == "value" and a.gain/a.price or a.gain
            local right = sortKey == "value" and b.gain/b.price or b.gain
            if left ~= right then
                if ascending then return left < right end
                return left > right
            end
        end
        if a.gain ~= b.gain then return a.gain > b.gain end
        if a.price ~= b.price then return a.price < b.price end
        return a.link < b.link
    end)
    return result
end
