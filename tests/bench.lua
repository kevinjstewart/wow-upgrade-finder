-- Time the comparison pipeline on a synthetic market with a simulated client.
-- Run from the repository root: lua5.1 tests/bench.lua [addon directory]
-- Client calls are nearly free here, so times cover the addon's own Lua. The
-- call counts show the client work, which only the game can time.
local root = arg and arg[1] or "UpgradeFinder"
local UF, items, auctions, queue, calls, now = {}, {}, {}, {}, {}, 0
math.randomseed(7)

local function called(name) calls[name] = (calls[name] or 0)+1 end
local gear = {
    {"INVTYPE_HEAD",4,1},{"INVTYPE_CHEST",4,1},{"INVTYPE_LEGS",4,1},{"INVTYPE_FEET",4,1},{"INVTYPE_HAND",4,1},
    {"INVTYPE_WRIST",4,1},{"INVTYPE_WAIST",4,1},{"INVTYPE_SHOULDER",4,1},{"INVTYPE_CLOAK",4,1},
    {"INVTYPE_FINGER",4,0},{"INVTYPE_NECK",4,0},{"INVTYPE_TRINKET",4,0},
    {"INVTYPE_WEAPON",2,15},{"INVTYPE_2HWEAPON",2,10},{"INVTYPE_RANGEDRIGHT",2,19},
}
local stats = {Strength="STRENGTH",Agility="AGILITY",Intellect="INTELLECT",Stamina="STAMINA",Spirit="SPIRIT"}
local statNames = {"Strength","Agility","Intellect","Stamina","Spirit"}
local effects = {
    "Equip: Increases damage and healing done by magical spells and effects by up to %d.",
    "Equip: Increases damage done by Frost spells and effects by up to %d.",
    "Equip: Improves your chance to get a critical strike with spells by %d%%.",
    "Equip: Improves your chance to hit by %d%%.",
    "Equip: Restores %d mana per 5 sec.",
    "Use: Increases spell power by %d for 15 sec. (2 Min Cooldown)",
    "Chance on hit: Blasts the enemy for %d damage.",
}
for i = 1,10000 do
    local kind = gear[math.random(#gear)]
    local link = ("|cnIQ2:|Hitem:%d::::::::43:1482:::1:%d::::::|h[Item %d]|h|r"):format(1000+i,12000+i%700,i)
    local raw, name = {}, "Item of the Bear"
    local lines = {{leftText=name},{leftText="Binds when equipped"},{leftText="Slot",rightText="Cloth"}}
    local function line(text, right) lines[#lines+1] = {leftText=text,rightText=right} end
    if kind[2] == 2 then
        local dps = math.random(80,450)/10
        raw.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = dps
        line(("%d - %d Damage"):format(dps*1.4,dps*2.6),("Speed %.2f"):format(math.random(13,38)/10))
        line(("(%.1f damage per second)"):format(dps))
    else
        local value = math.random(10,300)
        raw.RESISTANCE0_NAME = value
        line(value .. " Armor")
    end
    for _ = 1,math.random(1,3) do
        local stat, value = statNames[math.random(5)], math.random(1,25)
        raw["ITEM_MOD_" .. stats[stat] .. "_SHORT"] = value
        line(("+%d %s"):format(value,stat))
    end
    if math.random() < .35 then line(effects[math.random(#effects)]:format(math.random(1,30))) end
    line(("Durability %d / %d"):format(60,60))
    line("Requires Level " .. math.random(15,40))
    line("Item Level " .. math.random(20,45))
    items[link] = {id=1000+i,name=name,level=i%3 == 0 and 60 or 30,loc=kind[1],class=kind[2],sub=kind[3],raw=raw,tip={lines=lines}}
    auctions[#auctions+1] = {link=link,price=math.random(100,900000)}
end
for i = 1,30000 do auctions[#auctions+1] = {link=auctions[math.random(10000)].link,price=math.random(100,900000)} end
local byID = {}
for _, data in pairs(items) do byID[data.id] = data end

GetTime = function() return now end
time = function() return 1700000000+math.floor(now) end
date = os.date
debugprofilestop = function() return os.clock()*1000 end
GetFramerate = function() return 60 end
C_Timer = {After=function(delay,fn) queue[#queue+1] = {at=now+delay,fn=fn} end}
local event
CreateFrame = function() return {RegisterEvent=function() end,SetScript=function(_,_,fn) event = fn end} end
UnitClass = function() return "Mage","MAGE" end
UnitLevel = function() return 43 end
local wornSlots = {INVTYPE_HEAD=1,INVTYPE_NECK=2,INVTYPE_CHEST=5,INVTYPE_LEGS=7,INVTYPE_FINGER=11,INVTYPE_WEAPON=16}
local worn = {}
for i = 1,400 do
    local slot = wornSlots[items[auctions[i].link].loc]
    if slot then worn[slot] = worn[slot] or auctions[i].link end
end
GetInventoryItemLink = function(_,slot) return worn[slot] end
C_PlayerInfo = {CanUseItem=function() called("CanUseItem") return true end}
C_TooltipInfo = {GetHyperlink=function(link) called("GetHyperlink") return items[link] and items[link].tip end}
C_Item = {
    GetItemInfoInstant=function(value)
        local data = items[value] or byID[value]
        if data then return data.id,nil,nil,data.loc,1,data.class,data.sub end
    end,
    GetItemInfo=function(link) called("GetItemInfo") local d = items[link] return d.name,link,2,30,d.level,nil,nil,1,d.loc,1 end,
    GetItemStats=function(link) called("GetItemStats") return items[link] and items[link].raw end,
    GetItemUniquenessByID=function() called("GetItemUniquenessByID") return false end,
}
C_AuctionHouse = {
    IsThrottledMessageSystemReady=function() return true end,
    ReplicateItems=function() end,
    GetNumReplicateItems=function() return #auctions end,
    GetReplicateItemInfo=function(i)
        local a = auctions[i+1]
        return "Item",1,1,2,true,1,"",0,0,a.price,0,false,"","","",0,items[a.link].id,true
    end,
    GetReplicateItemLink=function(i) return auctions[i+1].link end,
}
UF.draw, UF.enter, UF.leave, UF.visible = function() end,function() end,function() end,function() return true end
for _, file in ipairs({"Profiles","Leveling","Ranking","Planner","Diagnostics","Auctionator","Market"}) do
    assert(loadfile(root .. "/" .. file .. ".lua"))("UpgradeFinder",UF)
end
UpgradeFinderDB = {}
event(nil,"ADDON_LOADED","UpgradeFinder")
event(nil,"AUCTION_HOUSE_SHOW")

local function measure(name, start)
    collectgarbage() collectgarbage()
    calls, queue = {}, {}
    local frames, cpu = 0, os.clock()
    start()
    while UF.loading() do
        frames, now = frames+1, now+1/60
        local due = queue
        queue = {}
        for _, timer in ipairs(due) do
            if timer.at <= now then timer.fn() else queue[#queue+1] = timer end
        end
    end
    cpu = os.clock()-cpu
    collectgarbage() collectgarbage()
    local sum = 0
    for _, row in ipairs(UF.rows) do sum = sum+row.gain end
    print(("%-24s %7.1f ms  %4d frames  %5.1f MB  upgrades=%d gain=%.3f"):format(
        name,cpu*1000,frames,collectgarbage("count")/1024,#UF.rows,sum))
    local names = {}
    for call, count in pairs(calls) do names[#names+1] = call .. "=" .. count end
    table.sort(names)
    print("    " .. table.concat(names,"  "))
end
measure("Scan and compare",function() UF.scan() event(nil,"REPLICATE_ITEM_LIST_UPDATE") end)
measure("Balanced on",function() UF.setBalanced(true) end)
measure("Balanced off",function() UF.setBalanced(false) end)
measure("Goal: dungeon",function() UF.setGoal("dungeon") end)
measure("Compare again (cached)",function() UF.rank("equipment changed") end)
