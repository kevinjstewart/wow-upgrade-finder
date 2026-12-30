-- Run from the repository root with Lua 5.1.
local UF = {}
local function loadModule(file)
    assert(loadfile("UpgradeFinder/" .. file .. ".lua"))("UpgradeFinder",UF)
end
loadModule("Profiles")
loadModule("Leveling")
loadModule("Ranking")
loadModule("Planner")
local n = 0
local function check(name, yes)
    assert(yes, name)
    n=n+1
    print("PASS " .. name)
end
local worn = {[11]={points=9},[12]={points=3}}
local gain,slot,percent = UF.compare("INVTYPE_FINGER",10,worn)
check("compares both rings",gain==7 and slot==12 and math.abs(percent-700/3)<1e-6)
local _,_,emptyPercent = UF.compare("INVTYPE_HEAD",10,{})
check("zero baseline leaves percentage undefined",emptyPercent==nil)
local handGain,hand = UF.compare("INVTYPE_WEAPON",{[16]=8,[17]=11},{[16]={points=7},[17]={points=5}},true)
check("weapon comparison uses the target hand score",handGain==6 and hand==17)
worn[11].group="unique"
gain,slot=UF.compare("INVTYPE_FINGER",10,worn,false,"unique",1)
check("unique ring must replace its own group",gain==1 and slot==11)
worn = {[16]={points=8},[17]={points=7}}
check("two-handed swap pays for both hands",not UF.compare("INVTYPE_2HWEAPON",14,worn))
check("untrained offhand blocked",not UF.compare("INVTYPE_WEAPONOFFHAND",15,worn,false))
worn[16].loc = "INVTYPE_2HWEAPON"
check("offhand blocked with two-handed main",not UF.compare("INVTYPE_SHIELD",10,worn))
local cheap,big={gain=3,price=100,link="a",name="Zeta",slot=10,percent=50},{gain=10,price=1000,link="b",name="Alpha",slot=1,percent=20}
check("value and absolute gain rankings",UF.shortlist({cheap,big},true)[1]==cheap and
    UF.shortlist({cheap,big},false)[1]==big)
check("column sorting supports price, percent, name, and slot",
    UF.shortlist({big,cheap},"price",true)[1]==cheap and
    UF.shortlist({big,cheap},"price",false)[1]==big and
    UF.shortlist({big,cheap},"percent",false)[1]==cheap and
    UF.shortlist({cheap,big},"name",true)[1]==big and
    UF.shortlist({cheap,big},"slot",true)[1]==big)

local now, queue, requests, auctions, requestError = 0,{},0,{},false
local ready = true
function GetTime() return now end
function time() return 20000+now end
date = os.date
function debugprofilestop() return 1000*os.clock() end
C_Timer = {After=function(delay,fn) queue[#queue+1]={at=now+delay,fn=fn} end}
local function advance(seconds)
    local target = now+seconds
    while true do
        table.sort(queue,function(a,b) return a.at<b.at end)
        if not queue[1] or queue[1].at>target then break end
        local event=table.remove(queue,1)
        now=event.at
        event.fn()
    end
    now=target
end
local event
CreateFrame=function() return {RegisterEvent=function() end,SetScript=function(_,_,fn) event=fn end} end
-- Live listings for the Buy tab, and the client's own purchase call.
local listings = {}
hooksecurefunc=function(owner,name,hook)
    local original = owner[name]
    owner[name]=function(...) original(...) hook(...) end
end
C_AuctionHouse={
    PlaceBid=function() end,
    GetAuctionInfoByID=function(id) return listings[id] end,
    IsThrottledMessageSystemReady=function() return ready end,
    ReplicateItems=function() requests=requests+1 if requestError then error("server offline") end end,
    GetNumReplicateItems=function() return #auctions end,
    GetReplicateItemInfo=function(i)
        local a=auctions[i+1]
        return "Ring",0,1,2,a.usable~=false,0,0,0,0,a.price,0,0,0,0,0,0,123
    end,
    GetReplicateItemLink=function(i) return auctions[i+1].link end,
}
local hasDetails,wornLink=true,nil
C_TooltipInfo={GetHyperlink=function(link) return {lines={{leftText=link}}} end}
C_PlayerInfo={CanUseItem=function() return true end}
C_Item={
    GetItemInfoInstant=function() return 123,nil,nil,"INVTYPE_FINGER",nil,4,0 end,
    GetItemUniquenessByID=function() return false end,
    GetItemInfo=function(link) if hasDetails then return link,link,2,30,21,nil,nil,1,"INVTYPE_FINGER" end end,
    GetItemStats=function(link) return {ITEM_MOD_INTELLECT_SHORT= link=="worn" and 50 or 10} end,
}
local mage = UF.levelModel("MAGE",31,"Mage")
local fixtureStats = C_Item.GetItemStats
local fixtureTip = C_TooltipInfo.GetHyperlink
C_Item.GetItemStats=function() return {ITEM_MOD_SPIRIT_SHORT=5} end
check("level 31 Mage scores Spirit from leveling model",
    math.abs(UF.levelScore("robe","INVTYPE_CHEST",mage)-5*mage.ITEM_MOD_SPIRIT_SHORT)<1e-6)
C_Item.GetItemStats=function() return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=19.3} end
C_TooltipInfo.GetHyperlink=function() return {lines={{rightText="Speed 1.80"}}} end
check("mage wand scores ranged DPS without phantom speed bonus",
    math.abs(UF.levelScore("wand","INVTYPE_RANGEDRIGHT",mage)[18]-19.3*mage.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED)<1e-5)
check("statless melee staff earns zero caster score",
    UF.levelScore("staff","INVTYPE_2HWEAPON",mage)[16]==0)

-- Leveling model, usability, rating conversion, tooltip, and weapon rules.
do
    local lv29 = UF.levelModel("MAGE",29,"Mage")
    local lv30 = UF.levelModel("MAGE",30,"Mage")
    local lv31 = UF.levelModel("MAGE",31,"Mage")
    check("per-level scaling interpolates smoothly across level 30 without band plateaus",
        lv29.ITEM_MOD_CRIT_RATING_SHORT < lv30.ITEM_MOD_CRIT_RATING_SHORT and
        lv30.ITEM_MOD_CRIT_RATING_SHORT < lv31.ITEM_MOD_CRIT_RATING_SHORT and
        (lv30.ITEM_MOD_CRIT_RATING_SHORT - lv29.ITEM_MOD_CRIT_RATING_SHORT) < 0.25)

    local warrior = UF.levelModel("WARRIOR",35,"Arms/Fury")
    local protPal = UF.levelModel("PALADIN",35,"Protection")
    local druidFeral = UF.levelModel("DRUID",35,"Feral Cat")
    local enhShaman = UF.levelModel("SHAMAN",35,"Enhancement")
    local rogue = UF.levelModel("ROGUE",35,"Combat")
    local hunterBM = UF.levelModel("HUNTER",35,"Beast Mastery")
    local shadowPriest = UF.levelModel("PRIEST",35,"Shadow")

    check("warrior can use bows as well as guns and crossbows",
        UF.levelingUsable(100,"INVTYPE_RANGED",2,2,warrior,35) and
        UF.levelingUsable(101,"INVTYPE_RANGEDRIGHT",2,3,warrior,35))
    check("dual-wield shaman usability follows actual dual-wield state",
        UF.levelingUsable(102,"INVTYPE_WEAPONOFFHAND",2,0,enhShaman,35,true) and
        not UF.levelingUsable(102,"INVTYPE_WEAPONOFFHAND",2,0,enhShaman,35,false))
    check("relics match their owning class",
        UF.levelingUsable(103,"INVTYPE_RELIC",4,7,protPal,35) and
        not UF.levelingUsable(103,"INVTYPE_RELIC",4,7,druidFeral,35) and
        UF.levelingUsable(104,"INVTYPE_RELIC",4,8,druidFeral,35) and
        UF.levelingUsable(105,"INVTYPE_RELIC",4,9,enhShaman,35))
    check("engineering weapon tools are excluded",
        not UF.levelingUsable(6219,"INVTYPE_WEAPON",2,14,warrior,35) and
        not UF.levelingUsable(10498,"INVTYPE_WEAPON",2,14,warrior,35))

    -- Off-hand DPS discount, MH speed preference, Hunter stat sticks, Feral paws.
    C_Item.GetItemStats=function() return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=20} end
    C_TooltipInfo.GetHyperlink=function() return {lines={{rightText="Speed 2.60"}}} end
    local slowSword = UF.levelScore("sword","INVTYPE_WEAPON",rogue)
    C_TooltipInfo.GetHyperlink=function() return {lines={{rightText="Speed 1.50"}}} end
    local fastDagger = UF.levelScore("dagger","INVTYPE_WEAPON",rogue)
    check("dual-wield offhand discounts weapon DPS and favors slower MH / faster OH",
        slowSword[17] < slowSword[16] * 0.6 and slowSword[16] > fastDagger[16] and fastDagger[17] > slowSword[17])
    C_TooltipInfo.GetHyperlink=function() return {lines={{rightText="Speed 3.40"}}} end
    local slowStaff = UF.levelScore("staff","INVTYPE_2HWEAPON",druidFeral)[16]
    C_TooltipInfo.GetHyperlink=function() return {lines={{rightText="Speed 2.20"}}} end
    local fastStaff = UF.levelScore("staff","INVTYPE_2HWEAPON",druidFeral)[16]
    check("Forever feral scales directly with weapon DPS while ignoring weapon speed",
        slowStaff > 0 and math.abs(slowStaff - fastStaff) < 1e-5 and
        math.abs(slowStaff - 20 * druidFeral.ITEM_MOD_DAMAGE_PER_SECOND_SHORT) < 1e-5)
    C_Item.GetItemStats=function(link)
        if link=="dps2h" then return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=25} end
        return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=19,ITEM_MOD_AGILITY_SHORT=12}
    end
    C_TooltipInfo.GetHyperlink=function() return {lines={{rightText="Speed 3.00"}}} end
    check("BM hunter prefers agility melee stat stick over higher melee DPS",
        UF.levelScore("agistick","INVTYPE_2HWEAPON",hunterBM)[16] > UF.levelScore("dps2h","INVTYPE_2HWEAPON",hunterBM)[16])

    -- Non-mage spell school deduplication and physical vs spell secondary separation.
    C_Item.GetItemStats=function() return {ITEM_MOD_SPELL_DAMAGE_DONE_SHORT=12} end
    C_TooltipInfo.GetHyperlink=function()
        return {lines={{leftText="Equip: Increases damage done by Frost spells and effects by up to 12."}}}
    end
    check("off-school spell damage never leaks into generic spell damage on non-mages",
        UF.levelScore("frostwand","INVTYPE_CLOAK",shadowPriest)==0)
    C_TooltipInfo.GetHyperlink=function()
        return {lines={{leftText="Equip: Increases damage done by Shadow spells and effects by up to 12."}}}
    end
    check("matching school tooltip damage scores once on non-mages",
        math.abs(UF.levelScore("shadowcloak","INVTYPE_CLOAK",shadowPriest)-12*shadowPriest.ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT)<1e-5)

    C_Item.GetItemStats=function() return {} end
    C_TooltipInfo.GetHyperlink=function()
        return {lines={
            {leftText="Equip: Improves your chance to get a critical strike with spells by 2%."},
            {leftText="Equip: Improves your chance to hit with spells by 1%."},
        }}
    end
    check("melee profile ignores spell-only crit and hit tooltips",
        UF.levelScore("casterring","INVTYPE_FINGER",warrior)==0 and
        UF.levelScore("casterring","INVTYPE_FINGER",mage) > 0)
    C_TooltipInfo.GetHyperlink=function()
        return {lines={
            {leftText="Equip: Improves your chance to get a critical strike with melee and ranged attacks by 2%."},
            {leftText="Equip: Improves your chance to hit with melee and ranged attacks by 1%."},
            {leftText="Use: Increases spell power by 50 for 15 sec."},
        }}
    end
    check("caster profile ignores physical-only crit/hit and cooldownless on-use effects",
        UF.levelScore("meleering","INVTYPE_FINGER",mage)==0 and
        UF.levelScore("meleering","INVTYPE_FINGER",warrior) > 0)
    C_TooltipInfo.GetHyperlink=function()
        return {lines={{leftText="Equip: Improves your chance to hit by 1%."}}}
    end
    check("Forever unified hit tooltip applies to both casters and melee",
        math.abs(UF.levelScore("hitring","INVTYPE_FINGER",mage) - mage.ITEM_MOD_HIT_RATING_SHORT) < 1e-5 and
        math.abs(UF.levelScore("hitring","INVTYPE_FINGER",warrior) - warrior.ITEM_MOD_HIT_RATING_SHORT) < 1e-5)

    C_TooltipInfo.GetHyperlink=function()
        return {lines={
            {leftText="Equip: Restores 6 mana per 5 sec."},
            {leftText="Equip: Increases your chance to block attacks with a shield by 2%."},
            {leftText="Equip: Increases the block value of your shield by 15."},
        }}
    end
    local expectedShield = 6*protPal.ITEM_MOD_MANA_REGENERATION_SHORT +
        2*protPal.ITEM_MOD_BLOCK_RATING_SHORT + 15*protPal.ITEM_MOD_BLOCK_VALUE_SHORT
    check("MP5, block chance and block value parse from tooltips",
        math.abs(UF.levelScore("shield","INVTYPE_SHIELD",protPal)-expectedShield)<1e-5)

    local seenRatings = {}
    GetCombatRatingBonusForCombatRatingValue = function(id, val)
        seenRatings[id] = val
        return val / 10
    end
    C_Item.GetItemStats=function() return {ITEM_MOD_HIT_RATING_SHORT=10, ITEM_MOD_HASTE_RATING_SHORT=20, ITEM_MOD_DODGE_RATING_SHORT=15} end
    C_TooltipInfo.GetHyperlink=fixtureTip
    local mageRated = UF.levelScore("ring","INVTYPE_FINGER",mage)
    check("casters convert unified hit and haste with spell combat rating IDs and convert dodge rating",
        seenRatings[8]==10 and seenRatings[20]==20 and seenRatings[3]==15 and
        math.abs(mageRated - (1*mage.ITEM_MOD_HIT_RATING_SHORT + 2*mage.ITEM_MOD_HASTE_RATING_SHORT + 1.5*mage.ITEM_MOD_DODGE_RATING_SHORT))<1e-5)
    GetCombatRatingBonusForCombatRatingValue = nil
end
C_Item.GetItemStats=fixtureStats
C_TooltipInfo.GetHyperlink=fixtureTip
local class,playerLevel="MAGE",32
UnitClass=function() return class,class end
UnitLevel=function() return playerLevel end
GetInventoryItemLink=function(_,s) if s==11 or s==12 then return wornLink end end
UF.draw=function() end
UF.enter=function() end
UF.leave=function() end
UF.visible=function() return true end
local function fire(e,...) event(nil,e,...) end
loadModule("Diagnostics")
loadModule("Auctionator")
loadModule("Market")
UpgradeFinderDB={profile="Caster",gold=30,log={"12:34:56 Previous version entry"}}
fire("ADDON_LOADED","UpgradeFinder")
check("old Caster setting migrates to the Mage table and keeps budget",UF.db.profile=="Mage" and UF.db.gold==30 and UF.db.silver==0)
fire("AUCTION_HOUSE_SHOW")
Auctionator = {
    Constants={SCAN_DAY_0=0}, Utilities={SuffixBonusIDs={[12688]=1}},
    Database={db={
        ["123"]={m=1,h={["0"]=1}},
        ["gr:123:1"]={m=200,h={["0"]=250}},
        ["124"]={m=300,h={["0"]=300}},
        ["125"]={m=50,h={["-7"]=50}},
        ["126"]={m=0,h={["0"]=0}},
        ["p:127"]={m=400,h={["0"]=400}},
    }},
}
for i=1,600 do Auctionator.Database.db["ignore"..i]={} end
hasDetails=false
UF.openMarket()
advance(10)
check("preview continues waiting for missing details",UF.ranking and UF.unresolved==2)
hasDetails=true
fire("ITEM_DATA_LOAD_RESULT",123,true)
advance(2)
check("item notification resolves late preview details",UF.unresolved==0 and #UF.rows==2)
check("Auctionator previews today's gear without saving a snapshot or requesting one",
    #UF.rows==2 and UF.preview.prices["item:124"]==300 and not UF.db.cache and requests==0)
check("random gear uses the suffix price and never the aggregate minimum",
    UF.preview.prices["item:123"..string.rep(":",12).."1:12688"]==200 and not UF.preview.prices["item:123"])
check("same-day exact scans outrank Auctionator estimates",not UF.auctionatorReader({at=time()-1000}))
check("Auctionator history older than a week is ignored",not UF.preview.prices["item:125"])
do
    local function estimates(saved)
        local read = UF.auctionatorReader(saved)
        while true do
            local done, preview, note = read()
            if done then return preview, note end
        end
    end
    local db = Auctionator.Database.db
    local savedPrices = {}
    for i=1,10 do savedPrices["|cnIQ2:|Hitem:" .. (200+i) .. "::::|h[Ring]|h|r"] = 500 end
    local twoDaysAgo = {at=time()-2*86400, prices=savedPrices}
    Auctionator.Database.db = {["301"]={m=90,h={["0"]=90}}}
    local preview, note = estimates(twoDaysAgo)
    check("a few items seen today never replace a much larger saved scan",
        not preview and note:find("cover 1 item but the saved scan covers 10",1,true))
    for i=1,10 do Auctionator.Database.db[tostring(200+i)] = {m=100+i,h={["-1"]=100+i,["-3"]=1}} end
    preview = estimates(twoDaysAgo)
    check("estimates use the newest Auctionator history since the saved scan",
        preview and preview.items==11 and preview.prices["item:205"]==105 and preview.prices["item:301"]==90 and
        preview.newestAge==0 and preview.oldestAge==1)
    preview, note = estimates({at=time()-86400, prices=savedPrices})
    check("history from the saved scan's own day is not newer than it",
        not preview and note:find("cover 1 item but the saved scan covers 10",1,true))
    Auctionator.Database.db = db
end
Auctionator=nil
ready=false
UF.scan()
advance(16)
check("stalled throttle yields retry",not UF.busy and requests==0)
ready=true
UF.scan()
advance(52)
check("late response is still awaited",UF.busy and UF.logText():find("Snapshot still pending",1,true))
do
    local _,tone,started,done = UF.activity()
    check("waiting shows elapsed time without a guessed percentage",tone=="work" and GetTime()-started==52 and not done)
end
auctions={{link="suffix-A",price=500},{link="suffix-A",price=100},{link="suffix-B",price=250},
    {link="other",price=1,usable=false},{link="bid",price=0}}
fire("REPLICATE_ITEM_LIST_UPDATE")
check("snapshot supersedes preview",not UF.preview)
check("late scan completes with exact variants and lowest buyouts",#UF.rows==2 and UF.db.cache.prices["suffix-A"]==100 and not UF.busy)
check("scan elapsed includes the server wait and starts the cooldown at receipt",
    UF.activity()=="Found 2 upgrades in 52.0s" and UF.scanCooldown()==900)
local function shoppingList(copper)
    UF.shoppingPlan(copper)
    advance(0)
    local list, spent, gain, ready = UF.shoppingPlan(copper)
    assert(ready, "planner should finish after draining timers")
    return list,spent,gain
end
local saved = UF.db.cache
check("cache records real second-copy price",saved.secondPrices["suffix-A"]==500 and not saved.secondPrices["suffix-B"])
local purchases, spent = shoppingList(350)
check("budget plans both ring slots from one scan",#purchases==2 and spent==350 and purchases[1].slot~=purchases[2].slot)
UF.shoppingPlan(1000)
purchases,spent = shoppingList(99)
check("new budget invalidates queued calculation",#purchases==0 and spent==0)
local secondPrices=saved.secondPrices
saved.secondPrices=nil
saved.prices["suffix-B"]=nil
UF.rank()
purchases,spent=shoppingList(1000)
check("legacy cache promises one copy per exact link",#purchases==1 and spent==100)
saved.prices["suffix-B"]=250
saved.secondPrices=secondPrices
UF.rank()
fire("AUCTION_HOUSE_CLOSED")
auctions={}
fire("AUCTION_HOUSE_SHOW")
wornLink="worn"
UF.scan()
check("return visit reuses prices and checks changed gear",requests==1 and #UF.rows==0 and saved==UF.db.cache)
wornLink=nil
hasDetails=false
UF.rank()
advance(1)
hasDetails=true
advance(3)
check("uncached item details retry and finish",#UF.rows==2 and UF.unresolved==0)
advance(910)
requestError=true
UF.scan()
check("request failure preserves old results",not UF.busy and saved==UF.db.cache and UF.status:find("server offline"))
requestError=false
UF.scan()
for i=1,2001 do auctions[i]={link="new",price=250} end
fire("REPLICATE_ITEM_LIST_UPDATE")
fire("AUCTION_HOUSE_CLOSED")
advance(1)
check("close mid-read never commits partial prices",saved==UF.db.cache and not UF.busy)
fire("AUCTION_HOUSE_SHOW")
UF.scan()
advance(1)
check("return visit can finish interrupted snapshot",UF.db.cache.prices.new==250 and #UF.rows==1)
advance(910)
UF.scan()
for i=1,20001 do auctions[i]={link="first",price=250} end
auctions[20001]={link="last",price=100}
local reads, classifications = 0, 0
local getRow, getInstant = C_AuctionHouse.GetReplicateItemInfo, C_Item.GetItemInfoInstant
C_AuctionHouse.GetReplicateItemInfo=function(i) reads=reads+1 return getRow(i) end
C_Item.GetItemInfoInstant=function(id)
    if type(id) == "number" then classifications=classifications+1 end
    return getInstant(id)
end
fire("REPLICATE_ITEM_LIST_UPDATE")
do
    local message,tone,started,done=UF.activity()
    check("active scan reports actual row progress",message=="Scanning the Auction House…" and tone=="work" and
        started and done>0 and done<.5)
end
for _=1,80 do fire("REPLICATE_ITEM_LIST_UPDATE") end
advance(1)
check("repeated snapshot notifications do not restart or duplicate reads",reads==20001)
check("20001 auctions sharing an item ID require only one base classification",classifications==1)
C_Item.GetItemInfoInstant=getInstant
C_AuctionHouse.GetReplicateItemInfo=getRow
check("last auction past 20000 included in cache and ranking",UF.db.cache.total==20001 and
    UF.db.cache.prices.last==100 and #UF.rows==2)
playerLevel=40
fire("PLAYER_LEVEL_UP",40)
local found
for _,r in ipairs(UF.rows) do if r.link=="last" then found=r end end
check("level change applies the next band to saved prices",found and
    math.abs(found.gain - 10*UF.levelModel("MAGE",40,"Mage").ITEM_MOD_INTELLECT_SHORT)<1e-5)
playerLevel=60
fire("PLAYER_LEVEL_UP",60)
check("level 60 pre-raid profile is supported",#UF.rows>0 and UF.db.profile=="Mage")
playerLevel=61
fire("PLAYER_LEVEL_UP",61)
check("out-of-range level shown explicitly",#UF.rows==0 and not UF.db.profile and UF.status:find("level 61"))
playerLevel,class=31,"DRUID"
UF.db.profile="Agility"
UF.rank()
check("old druid Agility setting migrates to Feral Cat",UF.db.profile=="Feral Cat" and #UF.profiles==3)
UF.db.profile="Feral Combat"
UF.rank()
check("legacy Feral Combat migrates to Feral Cat",UF.db.profile=="Feral Cat")
UF.db.profile="Tank"
UF.rank()
check("legacy druid Tank migrates to Feral Bear",UF.db.profile=="Feral Bear")
UF.db.profile="Balance"
UF.rank()
check("selected available class spec survives rescore",UF.db.profile=="Balance")
-- Exercise a realistic whole-gold budget from the scanner through the plan.
class,playerLevel="MAGE",31
local offers={
    hood={loc="INVTYPE_HEAD",id=321,int=10,price=100000},
    vest={loc="INVTYPE_CHEST",id=322,int=8,price=60000},
    belt={loc="INVTYPE_WAIST",id=323,int=6,price=40000},
}
C_Item.GetItemInfoInstant=function(link)
    for name,offer in pairs(offers) do
        if name==link or offer.id==link then return offer.id,nil,nil,offer.loc,nil,4,1 end
    end
end
C_Item.GetItemInfo=function(link) return link,link,2,30,20,nil,nil,1,offers[link].loc end
C_Item.GetItemStats=function(link) return {ITEM_MOD_INTELLECT_SHORT=offers[link].int} end
advance(910)
UF.scan()
auctions={}
for link,offer in pairs(offers) do auctions[#auctions+1]={link=link,price=offer.price} end
C_AuctionHouse.GetReplicateItemInfo=function(i)
    local row=auctions[i+1]
    return row.link,0,1,2,true,0,0,0,0,row.price,0,0,0,0,0,0,offers[row.link].id
end
fire("REPLICATE_ITEM_LIST_UPDATE")
purchases,spent,gain=shoppingList(100000)
check("10g buys the 6g vest and 4g belt for a larger combined gain than the 10g hood",
    #purchases==2 and purchases[1].link~="hood" and purchases[2].link~="hood" and spent==100000 and
    math.abs(gain-14*mage.ITEM_MOD_INTELLECT_SHORT)<.000002)
check("clearing budget leaves full individual results available",select(4,UF.shoppingPlan(0)) and #UF.rows==3)
-- The display order and the currency response order can differ.
local points = {0,2,20}
C_ClassTalents={GetActiveConfigID=function() return 77 end}
C_Traits={
    GetConfigInfo=function(id) if id==77 then return {treeIDs={99}} end end,
    GetGroupDisplayInfoByTreeID=function(tree)
        if tree==99 then return {{groupID=9,orderIndex=1},{groupID=8,orderIndex=0},{groupID=7,orderIndex=2}} end
    end,
    GetGroupCurrencyInfo=function(id,ids)
        assert(id==77 and #ids==3)
        return {{traitNodeGroupID=7,currencyInfos={{spent=points[3]}}},
                {traitNodeGroupID=8,currencyInfos={{spent=points[1]}}},
                {traitNodeGroupID=9,currencyInfos={{spent=points[2]}}}}
    end,
}
C_Item.GetItemStats=function(link)
    if link=="hood" then return {ITEM_MOD_FROST_DAMAGE_DONE_SHORT=10} end
    if link=="vest" then return {ITEM_MOD_FIRE_DAMAGE_DONE_SHORT=10} end
    return {ITEM_MOD_SPELL_POWER_SHORT=1}
end
local before = requests
fire("TRAIT_CONFIG_UPDATED",77)
purchases=shoppingList(100000)
check("Frost picks the hood and keeps general spell power",UF.profileLabel=="Frost Mage" and
    #UF.rows==2 and #purchases==1 and purchases[1].link=="hood")
points={0,20,2}
fire("ACTIVE_TALENT_GROUP_CHANGED")
purchases,spent=shoppingList(100000)
check("switching to Fire replans from existing prices",UF.profileLabel=="Fire Mage" and
    #purchases==2 and spent==100000 and requests==before and #UF.rows==2)
points={20,2,0}
fire("TRAIT_CONFIG_UPDATED",77)
check("Arcane ignores both off-school items",UF.profileLabel=="Arcane Mage" and #UF.rows==1 and UF.rows[1].link=="belt")
local arcane=UF.mageModel(mage)
local sp31=arcane.ITEM_MOD_SPELL_POWER_SHORT
C_Item.GetItemStats=function() return {} end
check("school damage can come from a tooltip",
    math.abs(UF.levelScore("Equip: Increases damage done by Arcane spells and effects by up to 5.","INVTYPE_HEAD",arcane)-5*sp31)<1e-5)
do
    local lines={{leftText="Equip: Increases damage done by Arcane spells and effects by up to 10."}}
    C_TooltipInfo.GetHyperlink=function() return {lines=lines} end
    C_Item.GetItemStats=function() return {ITEM_MOD_SPELL_DAMAGE_DONE_SHORT=9} end
    local function score() return UF.levelScore("robe","INVTYPE_CHEST",arcane) end
    check("tooltip and aggregate spell damage count only once",math.abs(score()-10*sp31)<1e-5)
    lines[1].leftText="Equip: Increases damage done by Fire spells and effects by up to 10."
    check("off-school damage cannot leak into generic damage",score()==0)
    lines[2]={leftText="Equip: Increases damage and healing done by magical spells and effects by up to 5."}
    check("separate universal damage on an off-school item survives",math.abs(score()-5*sp31)<1e-5)
    C_Item.GetItemStats=function() return {ITEM_MOD_SPELL_POWER_SHORT=5,ITEM_MOD_SPELL_DAMAGE_DONE_SHORT=5} end
    lines[1]=lines[2]
    lines[2]=nil
    check("one general bonus exposed twice scores once",math.abs(score()-5*sp31)<1e-5)
    C_TooltipInfo.GetHyperlink=fixtureTip
end
points={11,11,0}
check("ties preserve base Mage weights",UF.mageModel(mage)==mage and mage.ITEM_MOD_FIRE_DAMAGE_DONE_SHORT==sp31)
points={0,0,0}
check("no talent points keeps the Mage profile",UF.mageModel(mage)==mage)
C_Traits.GetGroupCurrencyInfo=function() return {{traitNodeGroupID=9,currencyInfos={{spent=1}}}} end
check("unspent trees can be omitted",select(2,UF.mageModel(mage))=="Fire Mage")
C_Traits.GetGroupCurrencyInfo=function()
    return {{traitNodeGroupID=7,currencyInfos={{spent=points[3]}}},
            {traitNodeGroupID=8,currencyInfos={{spent=points[1]}}},
            {traitNodeGroupID=9,currencyInfos={{spent=points[2]}}}}
end
do
    -- Warlock Shadow/Fire specialization and multi-profile talent auto-detection.
    class,playerLevel="WARLOCK",31
    UF.db.profile=nil
    points={8,12,0} -- Affliction + Demonology = 20 Shadow vs 0 Fire
    fire("TRAIT_CONFIG_UPDATED",77)
    check("Affliction/Demonology points combine into Shadow Warlock",
        UF.db.profile=="Warlock" and UF.profileLabel=="Shadow Warlock")
    points={0,5,18}
    fire("TRAIT_CONFIG_UPDATED",77)
    check("Destruction points switch Warlock to Fire",UF.profileLabel=="Fire Warlock")

    class,playerLevel="WARRIOR",31
    UF.db.profile=nil
    points={10,10,0} -- Arms + Fury = 20 vs 0 Protection
    fire("TRAIT_CONFIG_UPDATED",77)
    check("Arms and Fury points combine to select Arms/Fury",UF.db.profile=="Arms/Fury")
    points={5,0,20}
    fire("TRAIT_CONFIG_UPDATED",77)
    check("Protection points auto-switch Warrior profile",UF.db.profile=="Protection")
    UF.db.profile="Arms/Fury"
    UF.db.manualProfile=true
    points={0,0,25}
    fire("TRAIT_CONFIG_UPDATED",77)
    check("manual profile override survives talent edits",UF.db.profile=="Arms/Fury")
    fire("ACTIVE_TALENT_GROUP_CHANGED")
    check("switching talent loadouts clears manual override and follows active tree",
        not UF.db.manualProfile and UF.db.profile=="Protection")
    class,playerLevel="MAGE",31
    UF.db.profile="Mage"
end
C_Traits.GetConfigInfo=function() error("config unavailable") end
check("unavailable trait data keeps the Mage profile",UF.mageModel(mage)==mage)
C_ClassTalents,C_Traits=nil,nil
-- Delayed auction rows must join the same snapshot once, even with duplicate
-- update events. These two listings share a base ID and can occupy both rings.
advance(910)
auctions={{link="ring",price=900},{link="ring",price=700},{link="ring",price=800}}
local start=GetTime()
local fetches, classCalls, initialReads = 0,0,0
C_Item.RequestLoadItemDataByID=function(id) assert(id==123) fetches=fetches+1 end
C_Item.GetItemInfoInstant=function(value)
    if type(value)=="number" then classCalls=classCalls+1 end
    return 123,nil,nil,"INVTYPE_FINGER",nil,4,0
end
C_Item.GetItemInfo=function(link) return link,link,0,10,1,nil,nil,1,"INVTYPE_FINGER" end
C_Item.GetItemStats=function() return {ITEM_MOD_INTELLECT_SHORT=2} end
C_AuctionHouse.GetReplicateItemInfo=function(index)
    if index==0 then initialReads=initialReads+1 end
    local complete=index~=2 or GetTime()-start>=1
    return "Ring",0,1,0,true,1,0,0,0,auctions[index+1].price,0,0,0,0,0,0,123,complete
end
C_AuctionHouse.GetReplicateItemLink=function(index)
    if index==0 or GetTime()-start>=1 then return "ring" end
end
UF.scan()
local requestCount=requests
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(.2)
check("pending rows join the final step",UF.activity():find("Finishing up") and select(2,UF.activity())=="work")
fire("REPLICATE_ITEM_LIST_UPDATE")
advance(2)
check("only incomplete rows are retried; one data request per ID per pass",
    fetches==2 and classCalls==1 and initialReads==1 and requests==requestCount)
check("recovered offers use their real prices with no invented second copy",
    UF.db.cache.prices.ring==700 and UF.db.cache.secondPrices.ring==800 and UF.db.cache.missing==0)
purchases,spent=shoppingList(1500)
check("two recovered low-level gray rings make a 15-silver shopping plan",#purchases==2 and spent==1500)

advance(910)
auctions={{link="ring",price=1000}}
C_AuctionHouse.GetReplicateItemLink=function() return nil end
UF.scan()
fire("REPLICATE_ITEM_LIST_UPDATE")
saved=UF.db.cache
advance(15)
check("missing links keep the last complete scan intact",UF.busy and UF.draft.missing==1 and UF.db.cache==saved)
C_AuctionHouse.GetReplicateItemLink=function() return "ring" end
requestCount=requests
for i=1,100 do fire("REPLICATE_ITEM_LIST_UPDATE") end
advance(2)
check("late snapshot notifications repair missing links automatically",requests==requestCount and not UF.busy and
    UF.db.cache.prices.ring==1000 and not UF.db.cache.secondPrices.ring and UF.db.cache.missing==0)

advance(910)
C_AuctionHouse.GetReplicateItemLink=function() return nil end
saved=UF.db.cache
UF.scan()
fire("REPLICATE_ITEM_LIST_UPDATE")
UF.cancel()
advance(6)
check("cancelled delayed recovery preserves last completed prices",UF.db.cache==saved and not UF.busy)
-- Partial results stay visible without being persisted. Neither event bursts
-- nor the original timer may evaluate a resolved link twice.
do
    local stats, linkAt, info = C_Item.GetItemStats,C_AuctionHouse.GetReplicateItemLink,C_Item.GetItemInfo
    local late, readyReads, lateReads = false,0,0
    C_AuctionHouse.GetReplicateItemLink=function(i) return auctions[i+1].link end
    C_Item.GetItemStats=function(link)
        if link=="known" then readyReads=readyReads+1 end
        if link=="late" then
            lateReads=lateReads+1
            if not late then return end
        end
        return stats(link)
    end
    C_Item.GetItemInfo=function(link)
        if link=="above" then return nil,nil,nil,nil,60 end
        return info(link)
    end
    auctions={{link="known",price=500},{link="late",price=250},{link="above",price=20}}
    advance(910)
    saved=UF.db.cache
    UF.scan()
    fire("REPLICATE_ITEM_LIST_UPDATE")
    advance(15)
    check("resolved upgrades remain visible while only relevant stats are pending",
        UF.busy and UF.ranking and UF.unresolved==1 and #UF.rows==1 and UF.db.cache==saved)
    late=true
    purchases,spent=shoppingList(1000)
    check("provisional plan uses only resolved candidates",#purchases==1 and spent==500)
    local beforeLate=lateReads
    fire("GET_ITEM_INFO_RECEIVED",999,true)
    advance(3)
    check("unrelated item events leave the retry queue asleep",lateReads==beforeLate)
    for i=1,100 do fire("GET_ITEM_INFO_RECEIVED",123,true) end
    advance(35)
    check("late stats complete the scan once without rescoring known variants",
        not UF.busy and not UF.ranking and #UF.rows==2 and UF.db.cache.prices.late==250 and
        readyReads==1 and lateReads==beforeLate+1)
    purchases,spent=shoppingList(1000)
    check("late stats invalidate the provisional plan",#purchases==2 and spent==750)
    C_Item.GetItemInfo=info
    advance(910)
    saved=UF.db.cache
    wornLink="equipped"
    C_Item.GetItemStats=function(link) if link~="equipped" then return stats(link) end end
    auctions={{link="ring",price=650}}
    UF.scan()
    fire("REPLICATE_ITEM_LIST_UPDATE")
    advance(15)
    check("a missing equipped score never becomes an empty slot",#UF.rows==0 and UF.unresolved==1 and UF.db.cache==saved)
    C_Item.GetItemStats=function(link)
        if link=="equipped" then return {ITEM_MOD_INTELLECT_SHORT=1} end
        return stats(link)
    end
    fire("ITEM_DATA_LOAD_RESULT",123,true)
    advance(2)
    check("equipped stats recover automatically",not UF.busy and #UF.rows==1 and UF.db.cache.prices.ring==650)
    wornLink=nil
    advance(910)
    saved=UF.db.cache
    late=false
    C_Item.GetItemStats=function(link) if late or link~="slow" then return stats(link) end end
    auctions={{link="slow",price=100}}
    UF.scan()
    fire("REPLICATE_ITEM_LIST_UPDATE")
    advance(12)
    UF.cancel()
    late=true
    fire("ITEM_DATA_LOAD_RESULT",123,true)
    advance(60)
    check("cancelling a comparison restores saved offers and invalidates delayed work",
        not UF.busy and not UF.draft and UF.db.cache==saved and #UF.rows==1 and UF.rows[1].price==650)
    fire("AUCTION_HOUSE_CLOSED")
    fire("AUCTION_HOUSE_SHOW")
    UF.openMarket()
    check("reopening does not restart an explicitly cancelled comparison",not UF.busy and UF.db.cache==saved)
    advance(910)
    C_AuctionHouse.GetReplicateItemLink=function() return nil end
    UF.scan()
    fire("REPLICATE_ITEM_LIST_UPDATE")
    advance(901)
    check("a permanently unavailable listing stops at expiry without overwriting saved prices",
        not UF.busy and UF.db.cache==saved and UF.scanCooldown()==0 and select(2,UF.activity())=="warning")
    C_Item.GetItemStats,C_AuctionHouse.GetReplicateItemLink=stats,linkAt
end

advance(910)
auctions={}
Auctionator={SavedState={TimeOfLastReplicateScan=time()}, State={FullScanFrameRef={inProgress=true}}}
requestCount=requests
UF.scan()
check("joins a pending Auctionator scan",UF.busy and requests==requestCount)
UF.cancel()
auctions={{link="cancelled",price=100}}
C_AuctionHouse.GetReplicateItemLink=function(i) return auctions[i+1].link end
Auctionator.State.FullScanFrameRef.inProgress=false
fire("REPLICATE_ITEM_LIST_UPDATE")
check("late Auctionator results respect cancellation",not UF.busy and UF.db.cache==saved)
UF.openMarket()
check("reopening keeps the cancelled snapshot suppressed",not UF.busy and UF.db.cache==saved)
UF.scan()
check("explicit scan can use the cancelled snapshot",UF.db.cache.prices.cancelled==100 and requests==requestCount)
saved=UF.db.cache
advance(910)
Auctionator.SavedState.TimeOfLastReplicateScan=time()
Auctionator.State.FullScanFrameRef.inProgress=true
auctions={{link="old",price=1}}
Auctionator.State.FullScanFrameRef.IsEventRegistered=function() return true end
UF.scan()
check("does not date old listings with a pending request's timestamp",UF.busy and UF.db.cache==saved)
auctions={{link="shared",price=200}}
C_AuctionHouse.GetReplicateItemLink=function() return "shared" end
fire("REPLICATE_ITEM_LIST_UPDATE")
check("shared snapshot completes the scan",not UF.busy and UF.db.cache.prices.shared)
advance(910)
Auctionator.State.FullScanFrameRef.inProgress=false
Auctionator.SavedState.TimeOfLastReplicateScan=time()-50
UF.openMarket()
check("newer resident Auctionator snapshot keeps its original age",
    UF.db.cache.at==time()-50 and requests==requestCount)
Auctionator=nil
-- One itemID/itemLevel/suffix group can contain multiple bonus variants.
-- The strongest does not have to be one of the cheapest five.
advance(910)
auctions={}
for i=1,6 do auctions[i]={link="variant"..i,price=i*100} end
auctions[7]={link="future",price=1}
C_AuctionHouse.GetReplicateItemInfo=function(index)
    return "Ring",0,1,2,true,1,0,0,0,auctions[index+1].price,0,0,0,0,0,0,123,true
end
C_AuctionHouse.GetReplicateItemLink=function(index) return auctions[index+1].link end
C_Item.GetItemInfo=function(link)
    return "Ring",link,2,25,link=="future" and 33 or 25,nil,nil,1,"INVTYPE_FINGER"
end
C_Item.GetItemStats=function(link) return {ITEM_MOD_INTELLECT_SHORT=tonumber(link:match("%d+")) or 100} end
UF.scan()
fire("REPLICATE_ITEM_LIST_UPDATE")
local best=UF.shortlist(UF.rows,false)[1]
check("sixth and strongest same-group variant wins; over-level offer excluded",
    #UF.rows==6 and best.link=="variant6" and UF.db.cache.prices.future==1)

local function logged(eventName, detail)
    for _,entry in ipairs(UF.db.log) do
        if entry:find(eventName,1,true) and (not detail or entry:find(detail,1,true)) then return entry end
    end
end
check("saved logs retain legacy entries and correlate the snapshot and comparison",
    logged("Previous version entry") and logged("[session=1 visit=1 scan=2] Snapshot saved","auctions=5") and
    logged("[session=1 visit=1 scan=2 rank=2] Comparison completed","upgrades=2"))
check("logs show waits, reasons for incomplete rows, retries and cancellation",
    logged("Snapshot still pending") and logged("Snapshot read pass completed","missingLink=1") and
    logged("Snapshot retry scheduled") and logged("Scan cancellation requested","Auction House closed"))
check("request failures include a stack trace and the request stage",
    logged("Scan failed","stage=request snapshot") and logged("Scan failed","stack traceback"))

saved=UF.db.cache
advance(910)
UF.scan()
local getLink=C_AuctionHouse.GetReplicateItemLink
C_AuctionHouse.GetReplicateItemLink=function() error("read test error") end
fire("REPLICATE_ITEM_LIST_UPDATE")
check("read failures preserve saved prices and log the failing row and stack",
    UF.db.cache==saved and not UF.busy and logged("Scan failed","auctionIndex=0") and
    logged("Scan failed","read test error") and logged("Scan failed","in function 'readRow'"))
C_AuctionHouse.GetReplicateItemLink=getLink

local getInfo = C_Item.GetItemInfo
UF.openMarket()
C_Item.GetItemInfo=function() error("comparison test error") end
-- Links already read come from memory. Only an unread link asks the client.
UF.db.cache.prices.unread=100
UF.rank()
check("comparison errors retain their phase and Lua stack",
    not UF.ranking and logged("Comparison failed","stage=score items") and
    logged("Comparison failed","comparison test error") and logged("Comparison failed","in function 'evaluate'"))
UF.db.cache.prices.unread=nil
C_Item.GetItemInfo=getInfo
UF.openMarket()
check("reopening retries a failed comparison",#UF.rows==6)
local optimize = UF.plan
UF.plan=function() error("planner test error") end
UF.shoppingPlan(50000)
advance(0)
check("planner errors retain the coroutine stack",
    logged("Plan failed","planner test error") and logged("Plan failed","stack traceback") and
    select(4,UF.shoppingPlan(50000)))
UF.plan=optimize

-- A visit can end during recovery. The snapshot is still resident on
-- return, and no event is required for the periodic fallback to finish.
do
    local savedAuctions, oldLink, oldRow = auctions,C_AuctionHouse.GetReplicateItemLink,C_AuctionHouse.GetReplicateItemInfo
    local available = false
    advance(910)
    auctions={{link="variant6",price=700},{link="variant6",price=150}}
    C_AuctionHouse.GetReplicateItemLink=function(i) if i==0 or available then return "variant6" end end
    UF.scan()
    fire("REPLICATE_ITEM_LIST_UPDATE")
    requestCount=requests
    advance(8)
    fire("AUCTION_HOUSE_CLOSED")
    fire("AUCTION_HOUSE_SHOW")
    UF.openMarket()
    advance(25)
    purchases,spent=shoppingList(1000)
    check("reopening resumes pending auctions and offers a provisional plan",UF.busy and #purchases==1 and spent==700)
    available=true
    advance(31)
    purchases,spent=shoppingList(1000)
    check("timer fallback repairs both prices and replans without an event or new request",
        requests==requestCount and not UF.busy and #purchases==2 and spent==850 and UF.rows[1].price==150)
    auctions,C_AuctionHouse.GetReplicateItemLink,C_AuctionHouse.GetReplicateItemInfo=savedAuctions,oldLink,oldRow
    advance(910)
    UF.scan()
    fire("REPLICATE_ITEM_LIST_UPDATE")
end

-- Replay a busy realm: some listings never load, and Forever repeats its
-- snapshot and item notifications many times a second for the whole scan.
do
    local oldRow, oldLink, oldStats = C_AuctionHouse.GetReplicateItemInfo,C_AuctionHouse.GetReplicateItemLink,C_Item.GetItemStats
    local stuck, stuckReads, storming = {}, 0, false
    local function storm()
        if not storming then return end
        fire("REPLICATE_ITEM_LIST_UPDATE")
        fire("ITEM_DATA_LOAD_RESULT",123,true)
        C_Timer.After(.1,storm)
    end
    local function market(count, missing, priceOf)
        auctions, stuck = {}, {}
        for i=1,count do auctions[i]={link="band"..((i-1)%30+1),price=priceOf and priceOf(i) or 1000+i} end
        for i=1,missing do stuck[i*7] = true end
    end
    C_AuctionHouse.GetReplicateItemInfo=function(index)
        local complete = not stuck[index+1]
        if not complete then stuckReads=stuckReads+1 end
        return "Ring",0,1,2,true,1,0,0,0,auctions[index+1].price,0,0,0,0,0,0,123,complete
    end
    C_AuctionHouse.GetReplicateItemLink=function(index) return auctions[index+1].link end
    local function scan()
        advance(910)
        UF.scan()
        fire("REPLICATE_ITEM_LIST_UPDATE")
        storming = true
        storm()
    end

    market(100,10)
    saved=UF.db.cache
    scan()
    advance(25)
    local before = stuckReads
    advance(60)
    check("notification storms cannot shorten retries once recovery stalls",
        UF.busy and stuckReads-before <= 20 and UF.db.cache==saved)
    check("a scan missing more than 5% of auctions is never saved",UF.draft and UF.draft.missing==10)
    UF.cancel()
    storming = false
    advance(1)

    market(100,3)
    requestCount = requests
    scan()
    advance(30)
    check("a scan missing at most 5% of auctions settles and is saved",
        not UF.busy and UF.db.cache.settled and UF.db.cache.missing==3 and UF.db.cache.prices.band1 and
        logged("Snapshot read settled","unavailable=3") and logged("Snapshot saved","unavailable=3"))
    check("a settled scan ends in one clear result",
        UF.activity():find("^Found %d+ upgrades") and select(2,UF.activity())=="success" and not UF.loading())
    before = stuckReads
    advance(120)
    fire("AUCTION_HOUSE_CLOSED")
    fire("AUCTION_HOUSE_SHOW")
    UF.openMarket()
    advance(5)
    check("a settled scan stops retrying and is not rescanned on return",
        stuckReads==before and not UF.busy and requests==requestCount+1)
    storming = false
    advance(1)

    -- Item data loads and is then evicted, on every second request.
    local calls = {}
    C_Item.GetItemStats=function(link)
        calls[link] = (calls[link] or 0)+1
        if calls[link]%2 == 1 then return end
        return {ITEM_MOD_INTELLECT_SHORT=tonumber(link:match("%d+")) or 1}
    end
    wornLink = "wornband"
    -- Cheaper second copies arrive throughout the scan.
    market(60,0,function(i) return i <= 30 and 5000 or 1000+i end)
    local start = GetTime()+910
    C_AuctionHouse.GetReplicateItemInfo=function(index)
        local complete = index < 30 or GetTime()-start >= (index-29)*1.5
        return "Ring",0,1,2,true,1,0,0,0,auctions[index+1].price,0,0,0,0,0,0,123,complete
    end
    scan()
    storming = false
    advance(5)
    local most, shrank, sampling = 0, false, true
    local function sample()
        if not sampling then return end
        if #UF.rows < most then shrank = true end
        most = math.max(most,#UF.rows)
        C_Timer.After(.25,sample)
    end
    sample()
    advance(150)
    sampling = false
    check("upgrades never disappear while delayed listings and evicted item data recover",
        not shrank and most==29 and #UF.rows==29 and not UF.busy and UF.db.cache.missing==0 and
        UF.db.cache.prices.band30==1060)
    wornLink = nil
    C_AuctionHouse.GetReplicateItemInfo,C_AuctionHouse.GetReplicateItemLink,C_Item.GetItemStats = oldRow,oldLink,oldStats
    advance(910)
    auctions = {}
    for i=1,6 do auctions[i]={link="variant"..i,price=i*100} end
    auctions[7]={link="future",price=1}
    UF.scan()
    fire("REPLICATE_ITEM_LIST_UPDATE")
end

-- Replay a visit where thousands of Auctionator's old items never load.
do
    local info, exists, load = C_Item.GetItemInfo,C_Item.DoesItemExistByID,C_Item.RequestLoadItemDataByID
    local saved = UF.db.cache
    C_Item.GetItemInfo=function(link) if not link:find("dead",1,true) then return info(link) end end
    saved.prices.dead1,saved.prices.dead2 = 10,20
    UF.rank()
    local seen, order, last, backwards = {}, {}, 0, false
    for _=1,400 do
        advance(.1)
        local message,_,started,fraction = UF.activity()
        if not seen[message] then seen[message]=true order[#order+1]=message
        elseif order[#order]~=message then backwards=true end
        if started then
            if (fraction or 0) < last then backwards=true end
            last = fraction or 0
        end
    end
    check("items that never load stop holding up the comparison",not UF.loading() and UF.unresolved==2)
    check("status only moves forward and the bar never resets",not backwards and #order==2 and
        order[1]:find("Finishing up") and order[2]:find("^Found"))
    UF.rank()
    advance(0)
    check("later comparisons do not wait for them again",not UF.loading() and UF.unresolved==2)
    C_Item.GetItemInfo=info
    UF.rank()
    advance(0)
    check("an item that loads later is used again",not UF.loading() and UF.unresolved==0)

    C_Item.GetItemInfo=function(link) if not link:find("gone",1,true) then return info(link) end end
    C_Item.RequestLoadItemDataByID=function() end
    saved.prices.gone1=10
    UF.rank()
    fire("ITEM_DATA_LOAD_RESULT",123,false)
    advance(1.5)
    check("a failed load response ends the wait after one retry",not UF.loading() and UF.unresolved==1)
    fire("ITEM_DATA_LOAD_RESULT",123,true)
    saved.prices.dead1,saved.prices.dead2,saved.prices.gone1 = nil,nil,nil
    C_Item.GetItemInfo,C_Item.DoesItemExistByID,C_Item.RequestLoadItemDataByID=info,exists,load
    UF.rank()
    advance(0)
end

-- Exercise the actual window entry points with the legacy coin global absent.
local scripts, texts = {}, {}
local noop=function() end
local function widget()
    local w = {shown=true,value=0}
    local methods = {
        LockHighlight=function(self) self.locked=true end,
        UnlockHighlight=function(self) self.locked=false end,
        SetScript=function(self,name,fn) scripts[self][name]=fn end,
        SetText=function(self,text) self.text=text texts[text]=true end,
        SetValue=function(self,value) self.value=value end,
        GetValue=function(self) return self.value end,
        SetChecked=function(self,checked) self.checked=checked and true or false end,
        GetChecked=function(self) return self.checked == true end,
        GetWidth=function() return 650 end,
        GetHeight=function() return 70 end,
        SetShown=function(self,shown)
            if self.shown == shown then return end
            self.shown=shown
            local handler=scripts[self][shown and "OnShow" or "OnHide"]
            if handler then handler(self) end
        end,
        IsShown=function(self) return self.shown end,
        IsVisible=function(self) return self.shown end,
        Show=function(self) self:SetShown(true) end,
        Hide=function(self) self:SetShown(false) end,
        Click=function(self, mouseButton) scripts[self].OnClick(self, mouseButton) end,
        CreateFontString=widget,
        CreateTexture=widget,
    }
    scripts[w]={}
    return setmetatable(w,{__index=function(_,name) return methods[name] or noop end})
end
local frames = {}
CreateFrame=function(_,name)
    local frame=widget()
    if name then frames[name]=frame end
    return frame
end
GameTooltip={IsOwned=function() return false end}
local searched
AuctionHouseFrameDisplayMode={Buy="Buy"}
AuctionHouseFrame={Tabs={widget()},SetDisplayMode=noop,SetTitle=noop,
    GetCategoriesList=function() return {SetSelectedCategory=noop} end,
    SetSearchText=function(_,name) searched=name end,SearchBar={StartSearch=noop}}
PanelTemplates_TabResize, PanelTemplates_SelectTab, PanelTemplates_DeselectTab = noop,noop,noop
hooksecurefunc=noop
SlashCmdList, UISpecialFrames = {},{}
local coinError = false
C_CurrencyInfo={GetCoinTextureString=function(amount)
    if coinError then error("coin renderer test error") end
    return ("coins %d"):format(amount)
end}
GetCoinTextureString=nil
CreateColor=function(...) return {...} end
local heard = {}
PlaySoundFile=function(file) heard[file:match("Flight(%a+)%.ogg$")]=true end
fire("AUCTION_HOUSE_CLOSED")
loadModule("ElvUI")
loadModule("Game")
loadModule("Window")
UF.db.gold=0
fire("AUCTION_HOUSE_SHOW")
SlashCmdList.UPGRADEFINDER("")
check("Forever currency API renders auction rows with no coin global",
    texts["coins 600"] and logged("Finder created","coinFormatter=C_CurrencyInfo"))
do
    local shown, right = 0, 0
    for button in pairs(scripts) do
        local row = rawget(button,"data")
        if row and rawget(button,"cost") then
            shown = shown+1
            local copper = math.floor(row.price/row.gain+.5)
            if copper >= 100 then copper = math.floor(copper/100+.5)*100 end
            if button.cost.text == "coins " .. math.max(1,copper) then right = right+1 end
        end
    end
    check("every row shows its cost per point of upgrade score",shown > 0 and right == shown)
end
local slider=frames.UpgradeFinderResultsScrollBar
slider:SetValue(3)
UF.draw()
local function clickResult()
    for button,handlers in pairs(scripts) do
        if handlers.OnClick and rawget(button,"data") then
            button:Click()
            return button
        end
    end
    error("missing result button")
end
local originalRows,shortlist=UF.rows,UF.shortlist
local sorts=0
UF.shortlist=function(...) sorts=sorts+1 return shortlist(...) end
local clicked=clickResult()
check("row opens Buy search",not UF.visible() and searched==clicked.data.name)
SlashCmdList.UPGRADEFINDER("")
check("return from Buy keeps the same rows, scroll and highlight without sorting",
    UF.visible() and UF.rows==originalRows and slider:GetValue()==3 and clicked.locked and sorts==0)
UF.db.byValue=not UF.db.byValue
UF.draw()
check("sort changes invalidate ordering and clear selection",sorts==1 and not clicked.locked)
UF.shortlist=shortlist
clickResult()
fire("PLAYER_EQUIPMENT_CHANGED",11)
local updated=UF.rows
SlashCmdList.UPGRADEFINDER("")
check("gear changes in Buy update comparisons before returning",updated~=originalRows and UF.rows==updated)
UF.db.gold=1
UF.draw()
local pendingPlan=UF.shoppingPlan(10000)
check("plan calculation shows beside the budget, not as another status",
    texts["Building your plan…"] and UF.activity():find("^Found"))
SlashCmdList.UPGRADEFINDER("")
SlashCmdList.UPGRADEFINDER("")
check("switching tabs leaves an in-progress plan intact",
    UF.shoppingPlan(10000)==pendingPlan and not select(4,UF.shoppingPlan(10000)))
advance(0)
local renderedPlan
for text in pairs(texts) do
    if text:find("Total coins 1100",1,true) and text:find("coins 8900 left",1,true) then renderedPlan=true end
end
check("Forever currency API renders spent and remaining shopping budget",renderedPlan)
local readyPlan=UF.shoppingPlan(10000)
local planRow=clickResult()
SlashCmdList.UPGRADEFINDER("")
check("return from Buy reuses the completed shopping plan",
    UF.shoppingPlan(10000)==readyPlan and planRow.locked and select(4,UF.shoppingPlan(10000)))
coinError=true
local previousStatus = UF.status
UF.rank("display error simulation")
advance(0)
check("display errors are logged separately and keep completed comparison results",
    #UF.rows==6 and not UF.ranking and UF.status==previousStatus and logged("Display failed","coin renderer test error"))
coinError=false
UF.draw()
do
    UF.db.gold=0
    local prices=UF.db.cache.prices
    for i=7,1100 do prices["variant"..i]=100 end
    local clock=debugprofilestop
    debugprofilestop=nil
    UF.rank()
    debugprofilestop=clock
    check("comparison shows one step, percentage and timer",
        texts["Checking for upgrades…"] and texts["4%  •  0s"])
    advance(0)
    advance(910)
    UF.scan()
    advance(2)
    for frame,handlers in pairs(scripts) do
        if handlers.OnUpdate then handlers.OnUpdate(frame,.1) end
    end
    check("status ticks during server wait",texts["2s"] and texts["Scanning the Auction House…"])
    UF.cancel()
    check("cancelling clears active progress",texts["Scan cancelled — still showing your previous results."] and select(3,UF.activity())==nil)
    local profileButton
    for button,handlers in pairs(scripts) do
        local caption = rawget(button,"text")
        if handlers.OnClick and type(caption)=="string" and caption:find("Mage  ·  Lv.",1,true) then
            profileButton = button
            break
        end
    end
    assert(profileButton, "missing profile button")
    local function findMenuButton(labelText)
        for btn,handlers in pairs(scripts) do
            if handlers.OnClick and rawget(btn,"text") and type(rawget(btn,"text"))=="table"
                and rawget(rawget(btn,"text"),"text")==labelText and btn:IsShown() then
                return btn
            end
        end
    end
    profileButton:Click()
    check("clicking Profile opens the profile dropdown", frames.UpgradeFinderPopupMenu and frames.UpgradeFinderPopupMenu:IsShown())
    local arcaneItem = findMenuButton("Arcane Mage")
    assert(arcaneItem, "missing Arcane Mage dropdown item")
    arcaneItem:Click()
    check("selecting a profile from dropdown enables manual override",
        UF.db.profile=="Arcane Mage" and UF.db.manualProfile==true and UF.profileLabel=="Arcane Mage" and
        not frames.UpgradeFinderPopupMenu:IsShown())
    profileButton:Click()
    local autoItem = findMenuButton("Auto (from talents)")
    assert(autoItem, "missing Auto dropdown item")
    autoItem:Click()
    advance(0)
    check("selecting Auto restores automatic profile tracking",
        UF.db.profile=="Mage" and not UF.db.manualProfile)

    -- The list on screen must hold still while item details keep arriving.
    do
        local info, prices = C_Item.GetItemInfo, UF.db.cache.prices
        local available = 0
        C_Item.GetItemInfo=function(link)
            local n = tonumber(link:match("^late(%d+)"))
            if n and n > available then return end
            return info(link)
        end
        for i=1,40 do prices["late"..i]=91-i end
        local function visibleList()
            local rows = {}
            for btn,handlers in pairs(scripts) do
                if handlers.OnClick and rawget(btn,"data") and btn:IsShown() then rows[#rows+1]=btn.data.link end
            end
            table.sort(rows)
            return table.concat(rows,",")
        end
        local function countChanges(start)
            local changes, blanks, previous = 0, 0, visibleList()
            start()
            for i=1,300 do
                available = math.floor(i/3)
                advance(.1)
                UF.draw()
                local now = visibleList()
                if now ~= previous then changes, previous = changes+1, now end
                if now == "" then blanks = blanks+1 end
            end
            assert(not UF.loading(),"comparison should have finished")
            return changes, blanks
        end
        UF.db.sortKey,UF.db.sortAsc = "price",true
        UF.draw()
        local changes, blanks = countChanges(function() UF.rank("equipment changed") UF.draw() end)
        check("the list never blanks and changes at most twice while details load",changes<=2 and blanks==0)
        for i=1,40 do prices["late"..i]=nil prices["late"..(i+2000)]=91-i end
        C_Item.GetItemInfo=function(link)
            local n = tonumber(link:match("^late(%d+)"))
            if n and n-2000 > available then return end
            return info(link)
        end
        available = 0
        UF.db.gold = 1
        UF.rank()
        UF.draw()
        advance(0)
        UF.draw()
        changes, blanks = countChanges(function() end)
        check("the budget plan never blanks and changes at most twice while details load",changes<=2 and blanks==0)
        for i=2001,2040 do prices["late"..i]=nil end
        C_Item.GetItemInfo=info
        UF.db.gold = 0
        UF.db.sortKey,UF.db.sortAsc = "gain",false
        UF.rank()
        advance(0)
        UF.draw()
    end

    -- Leaving the tab during a scan, and the optional game.
    do
        local printed, realPrint = {}, print
        print = function(text) printed[#printed+1] = text end
        advance(910)
        UF.scan()
        SlashCmdList.UPGRADEFINDER("")
        fire("REPLICATE_ITEM_LIST_UPDATE")
        advance(60)
        local away = #printed
        SlashCmdList.UPGRADEFINDER("")
        advance(910)
        UF.scan()
        local game, play = frames.UpgradeFinderGame
        for btn in pairs(scripts) do
            if rawget(btn,"text")=="Play Flappy Gryphon" and btn:IsShown() then play = btn end
        end
        local hiddenBefore = not game:IsShown()
        scripts[play].OnClick(play)
        fire("REPLICATE_ITEM_LIST_UPDATE")
        advance(60)
        UF.draw()
        print = realPrint
        check("a scan finishes on another tab and reports once in chat",away==1 and printed[1]:find("found %d+ upgrade"))
        check("no chat message while the finder is open",#printed==1 and not UF.loading())
        check("the game is optional and results never close it",hiddenBefore and game:IsShown() and texts["Scan finished!"])
        -- Fly with simple reflexes: flap whenever the gryphon sinks low in the gap.
        game.GetWidth,game.GetHeight = function() return 770 end,function() return 400 end
        local state, click = game.state, scripts[game].OnMouseDown
        local function fly(seconds, pilot)
            for _=1,seconds*60 do
                if pilot and state.phase=="flying" then
                    local goal = 180
                    for _,pillar in ipairs(state.pillars) do
                        if pillar.x+62 > 150 then
                            -- Hang lower in the gap when its coin is low.
                            local low = pillar.coin and pillar.coin > pillar.top+pillar.gap/2
                            goal = pillar.top+pillar.gap-(low and 26 or 32)
                            break
                        end
                    end
                    if state.y > goal and state.speed > -150 then click(game) end
                end
                scripts[game].OnUpdate(game,1/60)
            end
        end
        game.play()
        fly(5)
        check("the gryphon waits for the first click",state.phase=="ready")
        click(game)
        fly(120,true)
        check("every gap can be flown through, even at top speed",state.phase=="flying" and state.score>=60)
        check("flapping, gates and coins make sounds",heard.Flap and heard.Gate and heard.Coin and not heard.Crash)
        -- Hiding the finder pauses the round, and a click picks it up again.
        local paused, height = state.score, state.y
        game:Hide()
        game:Show()
        fly(5)
        check("a hidden round waits for the player",state.phase=="paused" and state.y==height and state.score==paused)
        click(game)
        fly(5,true)
        check("a paused round can be continued",state.phase=="flying" and state.score>paused)
        -- Space flaps once per press, and other keys are left alone.
        local keys = scripts[game]
        state.speed = 50
        keys.OnKeyDown(game,"W")
        local ignored = state.speed==50
        keys.OnKeyDown(game,"SPACE")
        local flapped = state.speed<0
        state.speed = 50
        keys.OnKeyDown(game,"SPACE")
        check("Space flaps once per press",ignored and flapped and state.speed==50)
        keys.OnKeyUp(game,"SPACE")
        local reached = state.score
        fly(3)
        check("crashing ends the round and saves the best score",state.phase=="crashed" and
            UF.db.flightBest>=reached and texts["New best!"] and heard.Crash)
        click(game)
        check("one click after a crash starts a new round",state.phase=="flying" and state.score==0 and state.speed<0)
        for btn,handlers in pairs(scripts) do
            if rawget(btn,"text")=="Show results" then handlers.OnClick(btn) break end
        end
        check("closing the game returns to the results",not game:IsShown() and UF.visible())
    end

    -- Test Budget Clear button
    UF.db.gold = 2
    UF.db.silver = 50
    UF.draw()
    local clearBudgetBtn
    for btn,handlers in pairs(scripts) do
        if handlers.OnClick and rawget(btn,"text") == "Clear" and btn:IsShown() then
            clearBudgetBtn = btn
            break
        end
    end
    assert(clearBudgetBtn, "missing Clear budget button")
    clearBudgetBtn:Click()
    check("Clear budget button resets gold and silver and hides itself",
        UF.db.gold==0 and UF.db.silver==0 and not clearBudgetBtn:IsShown())

    -- Test Row Click Modifiers: Shift-click (chat link), Ctrl-click (Dressing Room), Right-click (Hide + Restore)
    local linkedItem, previewedItem
    local shiftDown, ctrlDown = false, false
    IsShiftKeyDown = function() return shiftDown end
    IsControlKeyDown = function() return ctrlDown end
    ChatEdit_InsertLink = function(link) linkedItem = link end
    DressUpItemLink = function(link) previewedItem = link end
    local targetRow
    for btn,handlers in pairs(scripts) do
        if handlers.OnClick and rawget(btn,"data") then targetRow = btn break end
    end
    assert(targetRow, "missing result row for modifier test")
    local targetLink = targetRow.data.link
    shiftDown = true
    targetRow:Click("LeftButton")
    shiftDown = false
    check("Shift-click links item in chat without closing finder", linkedItem==targetLink and UF.visible())
    ctrlDown = true
    targetRow:Click("LeftButton")
    ctrlDown = false
    check("Ctrl-click previews item in Dressing Room without closing finder", previewedItem==targetLink and UF.visible())
    targetRow:Click("RightButton")
    check("Right-click hides item and increments hidden count", UF.ignored[targetLink] and UF.ignoredCount==1)
    local restoreBtn
    for btn,handlers in pairs(scripts) do
        local caption = rawget(btn,"text")
        if handlers.OnClick and type(caption)=="string" and caption:find("Hidden (1)",1,true) then
            restoreBtn = btn
            break
        end
    end
    assert(restoreBtn and restoreBtn:IsShown(), "missing Restore hidden button")
    restoreBtn:Click()
    check("Restore button brings back hidden items", UF.ignoredCount==0 and not UF.ignored[targetLink] and not restoreBtn:IsShown())

    -- Test Slot Filter dropdown & Empty-State Card
    local slotBtn
    for btn,handlers in pairs(scripts) do
        local caption = rawget(btn,"text")
        if handlers.OnClick and type(caption)=="string" and caption:find("Slot:",1,true) then
            slotBtn = btn
            break
        end
    end
    assert(slotBtn, "missing Slot filter button")
    slotBtn:Click()
    local weaponsItem = findMenuButton("Weapons")
    assert(weaponsItem, "missing Weapons slot filter item")
    weaponsItem:Click()
    check("filtering to a slot with no upgrades shows the empty-state card",
        frames.UpgradeFinderEmptyState and frames.UpgradeFinderEmptyState:IsShown() and slotBtn.text=="Slot: Weapons")
    local resetBtn
    for btn,handlers in pairs(scripts) do
        if handlers.OnClick and rawget(btn,"text") == "Reset filters" and btn:IsShown() then
            resetBtn = btn
            break
        end
    end
    assert(resetBtn, "missing Reset filters CTA button")
    resetBtn:Click()
    check("Reset filters CTA restores all slots and hides empty-state card",
        not frames.UpgradeFinderEmptyState:IsShown() and slotBtn.text=="Slot: All slots")
end

-- Buying from the finder, and weapon setups, on a level 30 Protection warrior.
do
    local api = {C_Item.GetItemInfoInstant,C_Item.GetItemInfo,C_Item.GetItemStats,C_TooltipInfo.GetHyperlink,
        GetInventoryItemLink,C_ClassTalents,UF.db.cache}
    local load = C_Item.RequestLoadItemDataByID
    C_Item.RequestLoadItemDataByID=function() end
    local gearInfo = {
        [901]={loc="INVTYPE_HEAD",str=2}, [902]={loc="INVTYPE_HEAD",str=20}, [903]={loc="INVTYPE_HEAD",str=12},
        [904]={loc="INVTYPE_WAIST",str=10}, [905]={loc="INVTYPE_FINGER",str=6},
        [906]={loc="INVTYPE_2HWEAPON",str=30,dps=40,sub=8}, [907]={loc="INVTYPE_WEAPON",str=5,dps=20,sub=7},
        [908]={loc="INVTYPE_SHIELD",str=4,class=4,sub=6}, [909]={loc="INVTYPE_HEAD",str=30},
        [910]={loc="INVTYPE_2HWEAPON",str=1,dps=10,sub=8},
    }
    local function link(id) return "item:" .. id end
    local function infoFor(ref) return gearInfo[tonumber(ref) or tonumber(ref:match("item:(%d+)"))],tonumber(tostring(ref):match("(%d+)")) end
    C_Item.GetItemInfoInstant=function(ref)
        local g,id = infoFor(ref)
        return id,nil,nil,g.loc,nil,g.class or g.dps and 2 or 4,g.sub or 1
    end
    C_Item.GetItemInfo=function(ref)
        local g,id = infoFor(ref)
        return "Item " .. id,ref,2,30,20,nil,nil,1,g.loc,1
    end
    C_Item.GetItemStats=function(ref)
        local g = infoFor(ref)
        return {ITEM_MOD_STRENGTH_SHORT=g.str,ITEM_MOD_DAMAGE_PER_SECOND_SHORT=g.dps}
    end
    C_TooltipInfo.GetHyperlink=function() return {lines={{leftText="Item",rightText="Speed 2.00"}}} end
    local wornGear = {[1]=link(901)}
    GetInventoryItemLink=function(_,slot) return wornGear[slot] end
    C_ClassTalents=nil
    class,playerLevel = "WARRIOR",30
    UF.db.profile,UF.db.manualProfile = "Protection",true
    UF.db.cache={at=time(),total=9,missing=0,secondPrices={[link(905)]=5000},prices={
        [link(902)]=60000,[link(903)]=1000,[link(904)]=30050,[link(905)]=4000,[link(906)]=9000,
        [link(907)]=8000,[link(908)]=7000,[link(909)]=900000}}
    local function rerank() UF.rank("test") advance(0) UF.draw() advance(0) end
    local function rowFor(id)
        for _,row in ipairs(UF.rows) do if row.link==link(id) then return row end end
    end
    local function plan()
        local copper = UF.budget()
        UF.shoppingPlan(copper) advance(0)
        return UF.shoppingPlan(copper)
    end
    local function has(rows,id)
        for _,row in ipairs(rows) do if row.link==link(id) then return row end end
    end
    if not UF.visible() then SlashCmdList.UPGRADEFINDER("") end
    UF.setBudget(0)
    rerank()

    check("Protection hides two-handers and shows one-handers and shields",
        not rowFor(906) and rowFor(907) and rowFor(907).slot==16 and rowFor(908))
    UF.setWeaponStyle("2h") advance(0)
    check("two-handed setup hides one-handers and shields",rowFor(906) and not rowFor(907) and not rowFor(908))
    UF.setWeaponStyle("any") advance(0)
    check("any setup shows every usable weapon",rowFor(906) and rowFor(907) and rowFor(908))
    UF.db.profile="Arms/Fury"
    check("each profile keeps its own weapon setup",UF.weaponStyle()=="any" and select(2,UF.weaponStyle()))
    UF.db.profile="Protection"
    wornGear[16]=link(910)
    rerank()
    check("a worn two-hander blocks shields in the any setup",not rowFor(908))
    UF.setWeaponStyle(nil) advance(0)
    check("a worn two-hander outside the setup counts as empty and allows shields",
        rowFor(908) and rowFor(907) and rowFor(907).old==link(910) and not rowFor(907).percent)
    wornGear[16]=nil

    -- The plan is 6g + 3g 0s 50c out of 10g.
    UF.setBudget(100000)
    rerank()
    local function open(id)
        for button,handlers in pairs(scripts) do
            local data = handlers.OnClick and rawget(button,"data")
            if data then
                local real = button.data
                button.data = rowFor(id)
                button:Click("LeftButton")
                button.data = real
                return
            end
        end
        error("no row button")
    end
    local clickTab
    for button,handlers in pairs(scripts) do
        if rawget(button,"text")=="Upgrade Finder" and handlers.OnClick then clickTab=button end
    end
    assert(clickTab,"missing finder tab")
    local function bid(id,auction,price,buyout)
        listings[auction]={auctionID=auction,itemKey={itemID=id},itemLink=link(id),buyoutAmount=buyout}
        C_AuctionHouse.PlaceBid(auction,price)
    end
    local before = rowFor(909).gain
    open(902)
    check("opening an item leaves the finder",not UF.visible())
    bid(902,1,40000,60000)
    fire("AUCTION_HOUSE_PURCHASE_COMPLETED",1)
    advance(0)
    check("a plain bid changes nothing",#UF.db.bought==0 and UF.budget()==100000 and not UF.visible())
    bid(904,2,30050,30050)
    fire("AUCTION_HOUSE_PURCHASE_COMPLETED",2)
    check("buying something else on the Buy tab is not tracked",#UF.db.bought==0)
    bid(902,3,60000,60000)
    fire("AUCTION_HOUSE_PURCHASE_COMPLETED",77)
    advance(0)
    check("an unconfirmed buyout changes nothing",#UF.db.bought==0 and UF.budget()==100000 and rowFor(902))
    fire("AUCTION_HOUSE_PURCHASE_COMPLETED",3)
    advance(0) UF.draw() advance(0) UF.draw()
    check("a confirmed buyout returns to the finder and lowers the budget",
        UF.visible() and #UF.db.bought==1 and UF.budget()==40000)
    check("the bought item replaces worn gear in every comparison",
        not rowFor(902) and not rowFor(903) and rowFor(909).old==link(902) and rowFor(909).gain<before)
    local said
    for text in pairs(texts) do if text:find("^Bought Item 902 for coins 60000%. Next in plan: Item") then said=true end end
    check("the status line names the purchase and the next planned item",said and texts["Bought (1)"])
    -- Row 2 uses a compact Restore button once Bought is showing so Balanced stats has room.
    local savedHidden, hiddenButton, hiddenWidth = UF.ignoredCount
    UF.ignoredCount = 1
    UF.draw()
    for button,handlers in pairs(scripts) do
        if handlers.OnClick and rawget(button,"text")=="Restore (1)" then hiddenButton=button end
    end
    assert(hiddenButton,"missing compact Restore button")
    hiddenButton.SetWidth=function(_,width) hiddenWidth=width end
    UF.draw()
    check("the compact Restore button leaves room for Balanced stats beside Bought",
        hiddenButton:IsShown() and hiddenWidth<=95)
    hiddenButton.SetWidth=nil
    UF.ignoredCount = savedHidden
    UF.draw()
    fire("AUCTION_HOUSE_PURCHASE_COMPLETED",3)
    check("a repeated confirmation counts once",#UF.db.bought==1)

    fire("AUCTION_HOUSE_CLOSED")
    fire("AUCTION_HOUSE_SHOW")
    clickTab:Click()
    advance(0)
    check("the Auction House reopens cleanly with bought items",clickTab:IsShown() and UF.visible())
    check("bought items are remembered on the next visit",#UF.db.bought==1 and not rowFor(903))
    wornGear[1]="item:902:55::::::1234567:30"
    fire("PLAYER_EQUIPMENT_CHANGED",1)
    advance(0)
    check("equipping it, even enchanted, hands over to the real gear",#UF.db.bought==0 and rowFor(909).old==wornGear[1])

    -- Two copies of a ring: buying one leaves the second listing.
    local function buy(id,auction,price)
        open(id)
        bid(id,auction,price,price)
        fire("AUCTION_HOUSE_PURCHASE_COMPLETED",auction)
        advance(0) UF.draw() advance(0) UF.draw()
    end
    buy(905,4,4000)
    check("a second copy stays available at its own price",rowFor(905) and rowFor(905).price==5000)
    buy(905,5,5000)
    check("both copies fill both ring slots",not rowFor(905) and #UF.db.bought==2)
    wornGear[11]=link(905)
    fire("PLAYER_EQUIPMENT_CHANGED",11) advance(0)
    check("equipping one copy leaves the other waiting",#UF.db.bought==1)
    wornGear[12]=link(905)
    fire("PLAYER_EQUIPMENT_CHANGED",12) advance(0)
    check("equipping the second copy clears it",#UF.db.bought==0)

    -- 3g 0s 50c left for a belt that costs exactly that much.
    UF.db.cache.prices[link(907)],UF.db.cache.prices[link(908)] = nil,nil
    UF.setBudget(30050)
    rerank()
    check("leftover copper still pays for an exact match",has(plan(),904))
    buy(904,6,30050)
    check("spending the whole budget keeps the plan open",UF.budget()==0 and UF.db.spentOut and texts["Budget spent"])
    UF.removeBought(UF.db.bought[1]) advance(0)
    check("removing a bought item compares against worn gear again",#UF.db.bought==0)

    -- A shield can't be worn beside a two-hander, but is free to later plans.
    UF.db.cache.prices[link(907)],UF.db.cache.prices[link(908)] = 8000,7000
    gearInfo[907].dps = 60
    wornGear[16]=link(906)
    UF.db.weaponStyles={Protection="any"}
    UF.db.bought={{link=link(908),name="Item 908",price=7000,worn=0,at=time()}}
    UF.setBudget(8000)
    -- A new level discards remembered scores.
    playerLevel=31
    fire("PLAYER_LEVEL_UP",31) advance(0)
    local rows,cost = plan()
    check("a bought shield joins the plan for free once a one-hander fits",
        has(rows,907) and has(rows,908) and has(rows,908).owned and cost==8000)
    UF.draw()
    check("the plan marks it as bought",texts["Bought"])

    UF.db.bought,UF.db.weaponStyles = {},nil
    UF.setBudget(0)
    C_Item.GetItemInfoInstant,C_Item.GetItemInfo,C_Item.GetItemStats,C_TooltipInfo.GetHyperlink,
        GetInventoryItemLink,C_ClassTalents,UF.db.cache = unpack(api,1,7)
    C_Item.RequestLoadItemDataByID=load
    class,playerLevel = "MAGE",31
    UF.db.profile,UF.db.manualProfile = "Mage",nil
    rerank()
end
fire("AUCTION_HOUSE_CLOSED")
SlashCmdList.UPGRADEFINDER(" log ")
check("diagnostics remain accessible after closing the Auction House",
    frames.UpgradeFinderLogWindow:IsShown() and texts[UF.logText()])
fire("PLAYER_LOGOUT")
fire("ADDON_LOADED","UpgradeFinder")
check("logs persist across addon reloads with a new session number",
    logged("[session=1] Session ended") and logged("[session=2] Session started") and logged("Display failed"))
check("logs explain scan reasons, price choices, recovery and visible changes",
    logged("Scan started","reason=scan button saved=") and logged("Comparison started","prices=saved scan from") and
    logged("Using Auctionator estimates","instead of none") and
    logged("Auctionator estimates skipped","reason=Auctionator price data not loaded") and
    logged("Snapshot recovery summary","stillWaiting=3 auctions=100") and
    logged("Upgrades shown","(comparison pass 1 finished)"))
do
    local function count(pattern)
        local found = 0
        for _,entry in ipairs(UF.db.log) do if entry:find(pattern,1,true) then found = found+1 end end
        return found
    end
    UF.log("scan=99","Scan started","reason=retention test")
    for i=1,1000 do UF.progress("scan=99","Snapshot read progress","line=%d",i) end
    check("a long run of progress lines keeps key events and only the newest 300 progress lines",
        logged("[session=2 scan=99] Scan started") and logged("[session=1] Session ended") and
        count("] · ")==300 and logged("Snapshot read progress","line=1000") and not logged("Snapshot read progress","line=700"))
    for _=1,4 do fire("ADDON_LOADED","UpgradeFinder") end
    check("key events are kept for the last five sessions",
        logged("[session=2 scan=99] Scan started") and not logged("[session=1]") and logged("[session=6] Session started"))
    fire("ADDON_LOADED","UpgradeFinder")
    check("older sessions are forgotten",not logged("[session=2"))
    for i=1,2010 do UF.log(nil,"Retention test","entry=%d",i) end
    check("history is bounded and retains the newest entries",
        #UF.db.log==2000 and UF.db.log[1]:match("entry=11$") and UF.db.log[2000]:match("entry=2010$"))
end
do
    local realTime, saved = time, UF.db.cache
    UF.db.cache = {prices={},at=time()}
    local function shows(seconds, expected)
        texts = {}
        time = function() return UF.db.cache.at+seconds end
        UF.draw()
        for text in pairs(texts) do if text:find("Updated " .. expected,1,true) then return true end end
    end
    fire("AUCTION_HOUSE_SHOW")
    SlashCmdList.UPGRADEFINDER("")
    if not UF.visible() then SlashCmdList.UPGRADEFINDER("") end
    advance(0)
    UF.db.cache = {prices={},at=realTime()}
    check("price age uses the largest sensible unit",
        shows(-5,"just now") and shows(59,"just now") and shows(60,"1 minute ago") and
        shows(59*60,"59 minutes ago") and shows(3600,"1 hour ago") and shows(23*3600,"23 hours ago") and
        shows(86400,"1 day ago") and shows(10293*60,"7 days ago") and shows(21*86400,"3 weeks ago"))
    time = realTime
    UF.db.cache = {prices={},at=time(),total=208647,missing=7893,settled=true}
    local wasLoading, unresolved = UF.loading, UF.unresolved
    UF.loading, UF.unresolved = function() return false end, 0
    texts = {}
    UF.draw()
    local footerText
    for text in pairs(texts) do
        if text:find("208,647 auctions scanned  •  7,893 didn't load |T",1,true) then footerText = text end
    end
    check("footer groups digits and invites a click on auctions that didn't load",footerText)
    local card
    local function clickFooter() frames.UpgradeFinderFooter:Click() end
    clickFooter()
    card = frames.UpgradeFinderInfoCard
    check("the footer explains missing auctions as a share of the scan",card:IsShown() and
        card.text.text:find("7,893 of 208,647 auctions (3.8%)",1,true) and not card.text.text:find("Items without stats",1,true))
    clickFooter()
    check("clicking the footer again closes the explanation",not card:IsShown())
    UF.db.cache.missing, UF.unresolved = 0, 1
    clickFooter()
    check("items without stats are explained separately",card.text.text:find("stats of 1 item, so it was left out",1,true) and
        not card.text.text:find("Auctions that didn't load",1,true))
    local activity, cooldown = UF.activity, UF.scanCooldown
    local timer = frames.UpgradeFinderCooldown
    UF.activity = function() return "Idle","idle" end
    UF.scanCooldown = function() return 125 end
    UF.draw()
    timer:Click()
    check("the scan timer replaces the footer explanation with its own",timer:IsShown() and card:IsShown() and
        texts["Fresh scan in 2m 05s |TInterface\\FriendsFrame\\InformationIcon:14:14|t"] and card.text.text:find("once every 15 minutes",1,true))
    timer:Click()
    check("clicking the scan timer again closes its explanation",not card:IsShown())
    UF.activity = function() return "Scanning","work",GetTime() end
    UF.draw()
    check("the running scan's own timer isn't clickable",not timer:IsShown())
    UF.activity, UF.scanCooldown = activity, cooldown
    UF.loading, UF.unresolved = wasLoading, unresolved
    UF.db.cache = saved
    fire("AUCTION_HOUSE_CLOSED")
end
-- A fresh window with ElvUI loaded, with its skin off, on, and broken.
do
    local calls, breakButtons = {}, false
    local function count(name)
        return function() calls[name] = (calls[name] or 0)+1 end
    end
    local S = {HandleIcon=count("icon"),HandleScrollBar=count("scrollbar"),HandleTab=count("tab"),
        HandleCheckBox=count("checkbox"),
        HandleEditBox=function(_,box) calls.input=(calls.input or 0)+1 box.backdrop=widget() end,
        HandleButton=function() calls.button=(calls.button or 0)+1 if breakButtons then error("skin changed") end end}
    local skins = {enable=true,auctionhouse=false}
    ElvUI = {{private={skins={blizzard=skins}},GetModule=function() return S end,
        media={blankTex="blank",rgbvaluecolor={0,.5,1},bordercolor={0,0,0}}}}
    local base = CreateFrame
    CreateFrame = function(...)
        local frame = base(...)
        frame.GetHighlightTexture = widget
        return frame
    end
    local function open()
        calls = {}
        loadModule("ElvUI")
        loadModule("Window")
        fire("AUCTION_HOUSE_SHOW")
        SlashCmdList.UPGRADEFINDER("")
        if not UF.visible() then SlashCmdList.UPGRADEFINDER("") end
        advance(0)
        local visible = UF.visible()
        fire("AUCTION_HOUSE_CLOSED")
        return visible
    end
    check("ElvUI's disabled Auction House skin leaves the finder alone",open() and next(calls) == nil)
    skins.auctionhouse = true
    check("ElvUI skins every kind of control without errors",open() and calls.input == 3 and calls.tab == 1 and
        calls.scrollbar == 1 and calls.checkbox == 1 and calls.button > 5 and calls.icon > 1 and not logged("ElvUI skin failed"))
    breakButtons = true
    check("a changed ElvUI is logged and the finder still opens",
        open() and calls.tab == 1 and logged("ElvUI skin failed","kind=button"))
    ElvUI, CreateFrame = nil, base
end
-- ElvUI + WindTools tab skinning, sizing, shadow, and visual-geometry alignment.
do
    local savedAH = AuctionHouseFrame
    local function makeTabBox(left, top, width, height, insetL, insetR, insetT)
        local box = {left=left, top=top, width=width, height=height, shown=true, points={}}
        box.IsObjectType = function(_, kind) return kind == "Button" end
        box.IsShown = function(self) return self.shown end
        box.GetEffectiveScale = function() return 1 end
        box.GetLeft = function(self) return self.left end
        box.GetRight = function(self) return self.left + self.width end
        box.GetTop = function(self) return self.top end
        box.GetWidth = function(self) return self.width end
        box.SetWidth = function(self, w) self.width = w end
        box.HookScript = function(self, name, fn) self.hooks = self.hooks or {}; self.hooks[name] = fn end
        box.SetPoint = function(self, point, rel, relPoint, x, y)
            self.points[1] = {point, rel, relPoint, x or 0, y or 0}
            if rel and rel.GetRight and relPoint == "TOPRIGHT" then
                self.left = rel:GetRight() + (x or 0)
                self.top = (rel.GetTop and rel:GetTop() or self.top) + (y or 0)
            elseif rel and rel.GetLeft and relPoint == "TOPLEFT" then
                self.left = rel:GetLeft() + (x or 0)
                self.top = (rel.GetTop and rel:GetTop() or self.top) + (y or 0)
            end
        end
        box.GetPoint = function(self, i)
            local p = self.points[i or 1]
            if p then return p[1], p[2], p[3], p[4], p[5] end
        end
        if insetL then
            box.backdrop = {
                GetEffectiveScale = function() return 1 end,
                GetLeft = function() return box.left + insetL end,
                GetRight = function() return box.left + box.width - (insetR or insetL) end,
                GetTop = function() return box.top - (insetT or 0) end,
            }
        end
        return box
    end

    local elvCalls, wtReskin, wtBackdropShadow, wtShadow, breakWT = 0, 0, 0, 0, false
    local S = {
        HandleTab = function(_, tab)
            elvCalls = elvCalls + 1
            tab.isSkinned = true
            -- Modern ElvUI tab backdrop with 2px side insets and 2px top inset.
            tab.backdrop = {
                GetEffectiveScale = function() return 1 end,
                GetLeft = function() return tab.left + 2 end,
                GetRight = function() return tab.left + tab.width - 2 end,
                GetTop = function() return tab.top - 2 end,
            }
        end,
    }
    local WS = {
        ReskinTab = function(_, tab)
            wtReskin = wtReskin + 1
            if breakWT then error("windtools changed") end
            if tab.backdrop then tab.backdrop.shadow = {} end
        end,
        CreateBackdropShadow = function(_, tab)
            wtBackdropShadow = wtBackdropShadow + 1
            if tab.backdrop then tab.backdrop.shadow = {} end
        end,
        CreateShadow = function(_, frame)
            wtShadow = wtShadow + 1
            frame.shadow = {}
        end,
    }
    local wtSkins = {enable=true, shadow=true, blizzard={enable=true, auctionHouse=true}, addons={auctionator=true}}
    ElvUI = {{
        private = {skins={blizzard={enable=true, auctionhouse=true}}, WT={skins=wtSkins}},
        GetModule = function() return S end,
        media = {blankTex="blank", rgbvaluecolor={0,.5,1}, bordercolor={0,0,0}},
    }}
    ElvUI_WindTools = {{GetModule = function(_, name) if name == "Skins" then return WS end end}}

    loadModule("ElvUI")
    -- Native Blizzard tabs: Buy and Sell with 2px insets and a 4px visual gap (Sell starts at Buy.right + 4).
    -- Buy visual: [102..198], Sell visual: [202..298] -> targetGap = 4, refTop = 98.
    local buyTab = makeTabBox(100, 100, 100, 32, 2, 2, 2)
    buyTab.backdrop.shadow = {}
    local sellTab = makeTabBox(200, 100, 100, 32, 2, 2, 2)
    sellTab.backdrop.shadow = {}
    sellTab:SetPoint("TOPLEFT", buyTab, "TOPRIGHT", 0, 0)
    AuctionHouseFrame = {Tabs={buyTab, sellTab}}

    -- 1. Direct native tab: initially overlapping (-5) and shifted vertically (+3) with wider WindTools font.
    local ufTab = makeTabBox(295, 103, 90, 32)
    ufTab.Text = {GetStringWidth = function() return 118 end, SetWidth = function() end}
    ufTab:SetPoint("TOPLEFT", sellTab, "TOPRIGHT", -5, 3)
    UF.skin("tab", ufTab)
    advance(.15)
    check("WindTools skins tab once without doubling, widens for font, and aligns X/Y to native tabs",
        elvCalls == 1 and wtReskin == 1 and ufTab:GetWidth() == 142 and
        math.abs(ufTab.backdrop:GetLeft() - (sellTab.backdrop:GetRight() + 4)) < 1e-6 and
        math.abs(ufTab.backdrop:GetTop() - sellTab.backdrop:GetTop()) < 1e-6)

    -- Re-calling UF.skin("tab", ufTab) on AH reopen never double-skins and causes zero drift.
    local settledLeft, settledTop = ufTab.backdrop:GetLeft(), ufTab.backdrop:GetTop()
    UF.skin("tab", ufTab)
    advance(.15)
    check("re-entering AH keeps WindTools tab idempotent with zero drift",
        elvCalls == 1 and wtReskin == 1 and
        ufTab.backdrop:GetLeft() == settledLeft and ufTab.backdrop:GetTop() == settledTop)

    -- 2. LibAHTab container wrapper (first shared tab beside Sell) aligns cleanly to Sell's visual backdrop.
    local libContainer = {left=303, top=102, shown=true, IsObjectType=function() return false end,
        GetEffectiveScale=function() return 1 end,
        GetLeft=function(self) return self.left end, GetTop=function(self) return self.top end,
        GetPoint=function() return "TOPLEFT", sellTab, "TOPRIGHT", 3, 2 end}
    local sharedTab = makeTabBox(303, 102, 110, 32)
    sharedTab:SetPoint("TOPLEFT", libContainer, "TOPLEFT", 0, 0)
    UF.skin("tab", sharedTab)
    advance(.15)
    check("LibAHTab first tab aligns visually beside Blizzard's last tab instead of overlapping",
        math.abs(sharedTab.backdrop:GetLeft() - (sellTab.backdrop:GetRight() + 4)) < 1e-6 and
        math.abs(sharedTab.backdrop:GetTop() - sellTab.backdrop:GetTop()) < 1e-6)

    -- 3. LibAHTab after Auctionator tabs (with 6px Auctionator tab gap) matches Auctionator's gap and Y line.
    local auct1 = makeTabBox(300, 100, 90, 32, 0, 0, 2)
    local auct2 = makeTabBox(396, 100, 90, 32, 0, 0, 2)
    auct2:SetPoint("TOPLEFT", auct1, "TOPRIGHT", 6, 0)
    local afterAuct = makeTabBox(489, 100, 110, 32)
    afterAuct:SetPoint("TOPLEFT", auct2, "TOPRIGHT", 3, 0)
    UF.skin("tab", afterAuct)
    advance(.15)
    check("LibAHTab tab after Auctionator matches Auctionator tab spacing and vertical line",
        math.abs(afterAuct.backdrop:GetLeft() - (auct2.backdrop:GetRight() + 6)) < 1e-6 and
        math.abs(afterAuct.backdrop:GetTop() - auct2.backdrop:GetTop()) < 1e-6)

    -- 4. Already-skinned tab (e.g. skinned by WindTools Auctionator hook) is not double-skinned.
    local preSkinned = makeTabBox(489, 100, 110, 32, 2, 2, 2)
    preSkinned.isSkinned = true
    preSkinned.backdrop.shadow = {}
    preSkinned:SetPoint("TOPLEFT", auct2, "TOPRIGHT", 3, 0)
    local prevElv, prevWT = elvCalls, wtReskin
    UF.skin("tab", preSkinned)
    advance(.15)
    check("already-skinned WindTools tab skips duplicate HandleTab/ReskinTab while still aligning",
        elvCalls == prevElv and wtReskin == prevWT and
        math.abs(preSkinned.backdrop:GetLeft() - (auct2.backdrop:GetRight() + 6)) < 1e-6)

    -- 5. Fallback to CreateBackdropShadow when WindTools has no ReskinTab, plus menu/dialog shadows.
    local origReskin = WS.ReskinTab
    WS.ReskinTab = nil
    local fallbackTab = makeTabBox(295, 100, 110, 32)
    fallbackTab:SetPoint("TOPLEFT", sellTab, "TOPRIGHT", 3, 0)
    UF.skin("tab", fallbackTab)
    advance(.15)
    local menuFrame = {SetTemplate=function() end}
    local dialogFrame = {StripTextures=function() end, SetTemplate=function() end}
    UF.skin("menu", menuFrame)
    UF.skin("dialog", dialogFrame)
    check("WindTools falls back to CreateBackdropShadow and shadows floating menus and log dialog",
        wtBackdropShadow == 1 and type(fallbackTab.backdrop.shadow) == "table" and
        wtShadow == 2 and type(menuFrame.shadow) == "table" and type(dialogFrame.shadow) == "table")
    WS.ReskinTab = origReskin

    -- 6. Broken WindTools ReskinTab logs once without breaking the addon.
    breakWT = true
    local brokenTab = makeTabBox(295, 100, 110, 32)
    brokenTab:SetPoint("TOPLEFT", sellTab, "TOPRIGHT", 3, 0)
    UF.skin("tab", brokenTab)
    advance(.15)
    check("a broken WindTools tab skin is logged safely without crashing",
        logged("ElvUI skin failed", "kind=tab"))

    ElvUI, ElvUI_WindTools, AuctionHouseFrame = nil, nil, savedAH
    loadModule("ElvUI")
end
-- WoW Forever scoring calibration, parsing, talent-node, cap-aware, enchant, and set-bonus tests.
do
    local api = {C_Item.GetItemInfoInstant,C_Item.GetItemInfo,C_Item.GetItemStats,C_TooltipInfo.GetHyperlink,
        GetInventoryItemLink,C_ClassTalents,C_Traits,UF.db.cache}
    local oldGetRating = GetCombatRatingBonusForCombatRatingValue
    GetCombatRatingBonusForCombatRatingValue = nil

    -- 1. Expertise, Armor Penetration, Spell Piercing, and unified 10-rating Spell Hit fallback.
    local prot60 = UF.levelModel("WARRIOR", 60, "Protection")
    local arcane60 = UF.levelModel("MAGE", 60, "Arcane Mage")
    local fire60 = UF.levelModel("MAGE", 60, "Fire Mage")
    local frost60 = UF.levelModel("MAGE", 60, "Frost Mage")

    C_Item.GetItemStats = function() return {ITEM_MOD_EXPERTISE_RATING_SHORT=10, ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT=10} end
    C_TooltipInfo.GetHyperlink = function() return {lines={{leftText="Ring"}}} end
    local expScore = UF.levelScore("expring", "INVTYPE_FINGER", prot60)
    check("Prot Warrior scores Expertise and Armor Penetration at Forever 10-rating conversion",
        math.abs(expScore - (prot60.ITEM_MOD_EXPERTISE_RATING_SHORT + prot60.ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT)) < 1e-4 and
        prot60.ITEM_MOD_EXPERTISE_RATING_SHORT > prot60.ITEM_MOD_HIT_RATING_SHORT * 1.5)

    C_Item.GetItemStats = function() return {} end
    C_TooltipInfo.GetHyperlink = function()
        return {lines={
            {leftText="Equip: Increases your expertise rating by 20."},
            {leftText="Equip: Increases your armor penetration rating by 10."},
        }}
    end
    check("Expertise and Armor Penetration parse from tooltip fallback",
        math.abs(UF.levelScore("exptip", "INVTYPE_FINGER", prot60) - (2*prot60.ITEM_MOD_EXPERTISE_RATING_SHORT + prot60.ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT)) < 1e-4)

    C_Item.GetItemStats = function() return {ITEM_MOD_HIT_RATING_SHORT=10} end
    C_TooltipInfo.GetHyperlink = function() return {lines={{leftText="Equip: Increases your Spell Piercing by 10."}}} end
    local mageHitPierce = UF.levelScore("piercering", "INVTYPE_FINGER", arcane60)
    check("Mage converts unified Hit at 10 rating/1% and scores Spell Piercing",
        math.abs(mageHitPierce - (arcane60.ITEM_MOD_HIT_RATING_SHORT + 10*arcane60.ITEM_MOD_SPELL_PENETRATION_SHORT)) < 1e-4 and
        arcane60.ITEM_MOD_SPELL_PENETRATION_SHORT > 0)

    -- 2. Shield innate Block Value + Equip Block Value summation (no clobbering!).
    C_Item.GetItemStats = function() return {ITEM_MOD_BLOCK_VALUE_SHORT=15} end
    C_TooltipInfo.GetHyperlink = function()
        return {lines={
            {leftText="28 Block"},
            {leftText="Equip: Increases the block value of your shield by 15."},
        }}
    end
    check("Shield sums innate Block and bonus Block Value even when raw exposes bonus BV",
        math.abs(UF.levelScore("tankshield", "INVTYPE_SHIELD", prot60) - 43*prot60.ITEM_MOD_BLOCK_VALUE_SHORT) < 1e-4)
    C_Item.GetItemStats = function() return {} end
    check("Shield sums innate Block and bonus Block Value from tooltip alone",
        math.abs(UF.levelScore("tankshield", "INVTYPE_SHIELD", prot60) - 43*prot60.ITEM_MOD_BLOCK_VALUE_SHORT) < 1e-4)

    -- 3. On-Use stat trinket scoring vs unscored proc/use metadata flags.
    C_Item.GetItemStats = function() return {ITEM_MOD_SPELL_POWER_SHORT=20} end
    C_TooltipInfo.GetHyperlink = function()
        return {lines={
            {leftText="Use: Increases spell power by 150 for 20 sec. (2 Min Cooldown)"},
        }}
    end
    local trinketScore, trinketMeta = UF.levelScore("sptrinket", "INVTYPE_TRINKET", arcane60)
    local expectedTrinket = (20 + 150 * (20/120) * 1.20) * arcane60.ITEM_MOD_SPELL_POWER_SHORT
    check("On-Use stat trinket scores burst-adjusted uptime alongside passive stats",
        math.abs(trinketScore - expectedTrinket) < 1e-4 and not trinketMeta.hasOnUse)

    C_Item.GetItemStats = function() return {} end
    C_TooltipInfo.GetHyperlink = function()
        return {lines={
            {leftText="When struck in combat has a 3% chance of stealing 35 life from target enemy."},
            {leftText="Use: Reflects the next spell cast on you."},
        }}
    end
    local procScore, procMeta = UF.levelScore("skullflame", "INVTYPE_SHIELD", prot60)
    check("Unscored proc and non-stat Use effects are flagged in metadata",
        procScore == 0 and procMeta.hasProc and procMeta.hasOnUse)

    -- 4. Proportional weapon speed scaling (zero offset at ref speed, scales with DPS).
    C_Item.GetItemStats = function(link)
        return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT = link == "high" and 40 or 20}
    end
    C_TooltipInfo.GetHyperlink = function() return {lines={{rightText="Speed 2.00"}}} end
    check("weapon at reference speed incurs zero speed offset",
        math.abs(UF.levelScore("low", "INVTYPE_WEAPON", prot60)[16] - 20*prot60.ITEM_MOD_DAMAGE_PER_SECOND_SHORT) < 1e-4)
    C_TooltipInfo.GetHyperlink = function() return {lines={{rightText="Speed 2.60"}}} end
    local lowSlow = UF.levelScore("low", "INVTYPE_WEAPON", prot60)[16] - 20*prot60.ITEM_MOD_DAMAGE_PER_SECOND_SHORT
    local highSlow = UF.levelScore("high", "INVTYPE_WEAPON", prot60)[16] - 40*prot60.ITEM_MOD_DAMAGE_PER_SECOND_SHORT
    check("slow weapon bonus scales proportionally with weapon DPS",
        lowSlow > 0 and math.abs(highSlow - 2*lowSlow) < 1e-4)

    -- 5. Prot Warrior Forever mechanics: level-40 Shield Slam BV jump, scaling avoidance/defense, Crit > Haste.
    local prot20 = UF.levelModel("WARRIOR", 20, "Protection")
    local prot39 = UF.levelModel("WARRIOR", 39, "Protection")
    local prot40 = UF.levelModel("WARRIOR", 40, "Protection")
    check("Prot Warrior Block Value jumps sharply at level 40 Shield Slam and reaches ~0.77x Str at 60",
        prot40.ITEM_MOD_BLOCK_VALUE_SHORT > prot39.ITEM_MOD_BLOCK_VALUE_SHORT * 2.2 and
        prot60.ITEM_MOD_BLOCK_VALUE_SHORT / prot60.ITEM_MOD_STRENGTH_SHORT > 0.72)
    check("Prot Warrior avoidance and defense scale with level instead of staying frozen",
        prot60.ITEM_MOD_DODGE_RATING_SHORT > prot20.ITEM_MOD_DODGE_RATING_SHORT * 2 and
        prot60.ITEM_MOD_PARRY_RATING_SHORT > prot60.ITEM_MOD_DODGE_RATING_SHORT and
        prot60.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT > prot20.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT * 2.5)
    check("Prot Warrior values Crit well above Haste (Shield Slam/Revenge CDs + Rage on crit)",
        prot60.ITEM_MOD_CRIT_RATING_SHORT > prot60.ITEM_MOD_HASTE_RATING_SHORT * 1.7)

    -- Prot Warrior Item Duel: level 50 blue tank shield beats higher-armor statless green shield.
    local prot50 = UF.levelModel("WARRIOR", 50, "Protection")
    C_Item.GetItemStats = function(link)
        if link == "greenShield" then return {RESISTANCE0_NAME=2100, ITEM_MOD_SPIRIT_SHORT=8} end
        return {RESISTANCE0_NAME=1750, ITEM_MOD_STAMINA_SHORT=12, ITEM_MOD_STRENGTH_SHORT=10, ITEM_MOD_BLOCK_VALUE_SHORT=15}
    end
    C_TooltipInfo.GetHyperlink = function(link)
        return {lines={{leftText = link == "greenShield" and "26 Block" or "30 Block"}}}
    end
    check("Prot Warrior lv 50 duel: stat+BV blue shield beats higher-armor Spirit green shield",
        UF.levelScore("blueShield", "INVTYPE_SHIELD", prot50) > UF.levelScore("greenShield", "INVTYPE_SHIELD", prot50))

    -- 6. Distinct Arcane / Fire / Frost Mage identities, Hybrid Arcane/Fire, and Wand Taper.
    check("Mage specs have distinct Forever stat priorities at level 60",
        arcane60.ITEM_MOD_INTELLECT_SHORT > fire60.ITEM_MOD_INTELLECT_SHORT * 1.7 and
        arcane60.ITEM_MOD_SPIRIT_SHORT > frost60.ITEM_MOD_SPIRIT_SHORT * 2.0 and
        fire60.ITEM_MOD_CRIT_RATING_SHORT > frost60.ITEM_MOD_CRIT_RATING_SHORT * 1.2 and
        frost60.ITEM_MOD_HASTE_RATING_SHORT > fire60.ITEM_MOD_HASTE_RATING_SHORT * 5.0 and
        frost60.ITEM_MOD_HIT_RATING_SHORT < arcane60.ITEM_MOD_HIT_RATING_SHORT * 0.4)

    -- Mage Item Duels: lv 13 Greater Magic Wand, lv 30 Eagle vs Owl by spec, lv 55 caster wand vs statless wand.
    local frost13 = UF.levelModel("MAGE", 13, "Frost Mage")
    local arcane30 = UF.levelModel("MAGE", 30, "Arcane Mage")
    local frost30 = UF.levelModel("MAGE", 30, "Frost Mage")
    local frost55 = UF.levelModel("MAGE", 55, "Frost Mage")
    C_Item.GetItemStats = function(link)
        if link == "gmw" then return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=17.5}
        elseif link == "weakwand" then return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=11.0, ITEM_MOD_INTELLECT_SHORT=2}
        elseif link == "eagle" then return {ITEM_MOD_INTELLECT_SHORT=10, ITEM_MOD_STAMINA_SHORT=10}
        elseif link == "owl" then return {ITEM_MOD_INTELLECT_SHORT=10, ITEM_MOD_SPIRIT_SHORT=10}
        elseif link == "statless55" then return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=60}
        else return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=35, ITEM_MOD_FROST_DAMAGE_DONE_SHORT=9, ITEM_MOD_INTELLECT_SHORT=4} end
    end
    C_TooltipInfo.GetHyperlink = function() return {lines={{rightText="Speed 1.50"}}} end
    check("Mage lv 13 wand duel: Greater Magic Wand beats low-DPS +Int wand",
        UF.levelScore("gmw", "INVTYPE_RANGEDRIGHT", frost13)[18] > UF.levelScore("weakwand", "INVTYPE_RANGEDRIGHT", frost13)[18])
    check("Mage lv 30 duel: Arcane prefers Owl (Int/Spi) while Frost prefers Eagle (Int/Stam)",
        UF.levelScore("owl", "INVTYPE_CHEST", arcane30) > UF.levelScore("eagle", "INVTYPE_CHEST", arcane30) and
        UF.levelScore("eagle", "INVTYPE_CHEST", frost30) > UF.levelScore("owl", "INVTYPE_CHEST", frost30))
    check("Mage lv 55 wand duel: blue Frost/Int wand beats statless 60-DPS green wand",
        UF.levelScore("bluewand55", "INVTYPE_RANGEDRIGHT", frost55)[18] > UF.levelScore("statless55", "INVTYPE_RANGEDRIGHT", frost55)[18])

    -- Hybrid Arcane/Fire Mage & pre-20 Arcane dip protection.
    local mockTrees = {32, 16, 3}
    C_ClassTalents = {GetActiveConfigID = function() return 88 end}
    C_Traits = {
        GetConfigInfo = function() return {treeIDs={101}} end,
        GetGroupDisplayInfoByTreeID = function() return {{groupID=1,orderIndex=0},{groupID=2,orderIndex=1},{groupID=3,orderIndex=2}} end,
        GetGroupCurrencyInfo = function()
            return {{traitNodeGroupID=1,currencyInfos={{spent=mockTrees[1]}}},
                    {traitNodeGroupID=2,currencyInfos={{spent=mockTrees[2]}}},
                    {traitNodeGroupID=3,currencyInfos={{spent=mockTrees[3]}}}}
        end,
    }
    local hybrid, hybridLabel = UF.mageModel(UF.levelModel("MAGE", 60, "Mage"))
    check("Arcane/Fire 32/16/3 hybrid keeps proportional Fire damage alongside full Arcane",
        hybridLabel == "Arcane/Fire Mage" and
        hybrid.ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT == arcane60.ITEM_MOD_SPELL_POWER_SHORT and
        hybrid.ITEM_MOD_FIRE_DAMAGE_DONE_SHORT > 0 and
        hybrid.ITEM_MOD_FIRE_DAMAGE_DONE_SHORT < hybrid.ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT and
        hybrid.ITEM_MOD_FROST_DAMAGE_DONE_SHORT == 0)
    mockTrees = {3, 1, 0}
    local lv14Base = UF.levelModel("MAGE", 14, "Mage")
    local lv14Res = UF.mageModel(lv14Base)
    check("pre-20 Arcane dip (Wand Spec) does not lock out Fire/Frost spell damage",
        lv14Res == lv14Base and lv14Res.ITEM_MOD_FROST_DAMAGE_DONE_SHORT > 0)

    -- 7. Talent-node & cap-aware customization (Prot Warrior & Mage).
    local protNoSS = UF.customizeModel(prot40, {goal="solo", talents={["Revenge"]=1}})
    local protWithSS = UF.customizeModel(prot40, {goal="solo", talents={["Shield Slam"]=1, ["Master of Defense"]=2, ["Bastion"]=5}})
    check("talent-node check lowers BV without Shield Slam and boosts BV/Str with Shield Slam + Bastion",
        protNoSS.ITEM_MOD_BLOCK_VALUE_SHORT < prot40.ITEM_MOD_BLOCK_VALUE_SHORT * 0.5 and
        protWithSS.ITEM_MOD_BLOCK_VALUE_SHORT > prot40.ITEM_MOD_BLOCK_VALUE_SHORT)

    local protUncapped = UF.customizeModel(prot60, {goal="dungeon", hitPct=2, expertisePct=2, defense=410})
    local protSoftExp = UF.customizeModel(prot60, {goal="dungeon", hitPct=8.5, expertisePct=8.0, defense=445})
    local protHardExp = UF.customizeModel(prot60, {goal="dungeon", hitPct=8.5, expertisePct=15.0, defense=445})
    check("Prot cap-aware tapering discounts Hit past 8%, steps Expertise at 6.5%/14%, drops Def crit premium past 440",
        protSoftExp.ITEM_MOD_HIT_RATING_SHORT < protUncapped.ITEM_MOD_HIT_RATING_SHORT * 0.25 and
        protSoftExp.ITEM_MOD_EXPERTISE_RATING_SHORT < protUncapped.ITEM_MOD_EXPERTISE_RATING_SHORT * 0.65 and
        protSoftExp.ITEM_MOD_EXPERTISE_RATING_SHORT > protHardExp.ITEM_MOD_EXPERTISE_RATING_SHORT * 3 and
        protSoftExp.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT < protUncapped.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT)

    local mageUncapped = UF.customizeModel(arcane60, {goal="dungeon", hitPct=5, spellPower=400})
    local mageCapped = UF.customizeModel(arcane60, {goal="dungeon", hitPct=17.5, spellPower=100})
    local frostShatter = UF.customizeModel(frost60, {goal="dungeon", spellCrit=48})
    local frostNormal = UF.customizeModel(frost60, {goal="dungeon", spellCrit=20})
    check("Mage cap-aware scaling tapers Hit past 17%, boosts Crit with SP, and tapers Frost Crit near Shatter cap",
        mageCapped.ITEM_MOD_HIT_RATING_SHORT < mageUncapped.ITEM_MOD_HIT_RATING_SHORT * 0.20 and
        mageUncapped.ITEM_MOD_CRIT_RATING_SHORT > mageCapped.ITEM_MOD_CRIT_RATING_SHORT and
        frostShatter.ITEM_MOD_CRIT_RATING_SHORT < frostNormal.ITEM_MOD_CRIT_RATING_SHORT * 0.70)

    -- 8. Enchant stripping on worn gear & Set-Bonus activation/break in Market.lua.
    check("stripEnchant removes enchant ID while keeping itemID, suffix, and bonuses",
        UF.stripEnchant("|Hitem:12345:2505:0:0:0:0:-18:0:60:0:0:0:1:400|h[Staff]|h") ==
        "|Hitem:12345::0:0:0:0:-18:0:60:0:0:0:1:400|h[Staff]|h")

    C_ClassTalents, C_Traits = nil, nil
    class, playerLevel = "MAGE", 60
    UF.db.profile, UF.db.manualProfile = "Arcane Mage", true
    local wornStaff = "|Hitem:801:2505::::::0:60|h[Worn Staff]|h"
    local ahStaff = "|Hitem:802:::::::0:60|h[AH Staff]|h"
    local wornHelm = "|Hitem:803:::::::0:60|h[Set Helm]|h"
    local wornChest = "|Hitem:804:::::::0:60|h[Set Chest]|h"
    local ahChest = "|Hitem:805:::::::0:60|h[Plain Chest]|h"
    local ahGloves = "|Hitem:806:::::::0:60|h[Set Gloves]|h"
    local metaMap = {
        [801] = {loc="INVTYPE_2HWEAPON", class=2, sub=10, stats={ITEM_MOD_INTELLECT_SHORT=10, ITEM_MOD_DAMAGE_PER_SECOND_SHORT=30},
            lines={{rightText="Speed 3.00"}}},
        [802] = {loc="INVTYPE_2HWEAPON", class=2, sub=10, stats={ITEM_MOD_INTELLECT_SHORT=12, ITEM_MOD_SPELL_POWER_SHORT=15, ITEM_MOD_DAMAGE_PER_SECOND_SHORT=30},
            lines={{rightText="Speed 3.00"}}},
        [803] = {loc="INVTYPE_HEAD", class=4, sub=1, stats={ITEM_MOD_INTELLECT_SHORT=10},
            lines={{leftText="Magister's Regalia (2/8)"}, {leftText="(2) Set: Increases damage and healing done by magical spells and effects by up to 20."}}},
        [804] = {loc="INVTYPE_CHEST", class=4, sub=1, stats={ITEM_MOD_INTELLECT_SHORT=10},
            lines={{leftText="Magister's Regalia (2/8)"}, {leftText="(2) Set: Increases damage and healing done by magical spells and effects by up to 20."}}},
        [805] = {loc="INVTYPE_CHEST", class=4, sub=1, stats={ITEM_MOD_INTELLECT_SHORT=15},
            lines={{leftText="Plain Chest"}}},
        [806] = {loc="INVTYPE_HAND", class=4, sub=1, stats={ITEM_MOD_INTELLECT_SHORT=5},
            lines={{leftText="Arcanist Regalia (1/8)"}, {leftText="(2) Set: Increases damage and healing done by magical spells and effects by up to 25."}}},
    }
    local function idOf(l) return tonumber(tostring(l):match("item:(%d+)")) end
    C_Item.GetItemInfoInstant = function(l)
        local id = tonumber(l) or idOf(l)
        local m = metaMap[id]
        if m then return id, nil, nil, m.loc, nil, m.class, m.sub end
    end
    C_Item.GetItemInfo = function(l)
        local id = idOf(l)
        local m = metaMap[id]
        if m then return "Item " .. id, l, 3, 60, 55, nil, nil, 1, m.loc, 1 end
    end
    C_Item.GetItemStats = function(l)
        local m = metaMap[idOf(l)]
        return m and m.stats or {}
    end
    C_TooltipInfo.GetHyperlink = function(l)
        local m = metaMap[idOf(l)]
        local lines = {}
        for i, v in ipairs(m and m.lines or {}) do lines[i] = v end
        -- Only the enchanted link (2505) carries +30 Spell Power enchant text.
        if tostring(l):find(":2505:", 1, true) then
            lines[#lines + 1] = {leftText="+30 Spell Power"}
        end
        return {lines=lines}
    end
    local wornSlots = {[1]=wornHelm, [5]=wornChest, [16]=wornStaff}
    GetInventoryItemLink = function(_, slot) return wornSlots[slot] end
    UF.db.cache = {at=time(), total=3, missing=0, prices={[ahStaff]=50000, [ahChest]=20000, [ahGloves]=30000}}
    fire("AUCTION_HOUSE_SHOW")
    UF.rank("forever scoring check")
    advance(0)
    local staffRow, chestRow
    for _, r in ipairs(UF.rows) do
        if r.link == ahStaff then staffRow = r end
        if r.link == ahChest then chestRow = r end
    end
    check("worn +30 Spell Power enchant is stripped so stronger unenchanted AH staff shows as upgrade",
        staffRow ~= nil and staffRow.gain > 15)
    check("breaking an active 2pc set bonus (+20 SP) prevents a small +5 Int chest from looking like an upgrade",
        chestRow == nil)

    -- Completing a 2pc set bonus adds its value and surfaces setNote on the upgrade row.
    metaMap[807] = {loc="INVTYPE_WRIST", class=4, sub=1, stats={ITEM_MOD_INTELLECT_SHORT=5},
        lines={{leftText="Arcanist Regalia (1/8)"}, {leftText="(2) Set: Increases damage and healing done by magical spells and effects by up to 25."}}}
    wornSlots = {[9]="|Hitem:807:::::::0:60|h[Set Wrists]|h", [10]="|Hitem:805:::::::0:60|h[Old Gloves]|h"}
    metaMap[805].loc = "INVTYPE_HAND"
    UF.rank("set activation check")
    advance(0)
    local glovesRow
    for _, r in ipairs(UF.rows) do if r.link == ahGloves then glovesRow = r end end
    check("completing a 2pc set bonus adds its score and attaches setNote",
        glovesRow ~= nil and glovesRow.gain > 15 and glovesRow.setNote and glovesRow.setNote:find("Activates 2pc Arcanist Regalia", 1, true))
    fire("AUCTION_HOUSE_CLOSED")

    GetCombatRatingBonusForCombatRatingValue = oldGetRating
    C_Item.GetItemInfoInstant, C_Item.GetItemInfo, C_Item.GetItemStats, C_TooltipInfo.GetHyperlink,
        GetInventoryItemLink, C_ClassTalents, C_Traits, UF.db.cache = unpack(api, 1, 8)
end
-- WoW Forever Druid (Balance, Feral Cat, Feral Bear) & Hunter (BM, MM, Survival, Survival Melee) calibration suite.
do
    local api = {C_Item.GetItemInfoInstant,C_Item.GetItemInfo,C_Item.GetItemStats,C_TooltipInfo.GetHyperlink,
        GetInventoryItemLink,C_ClassTalents,C_Traits,UF.db.cache}
    local oldGetRating = GetCombatRatingBonusForCombatRatingValue
    GetCombatRatingBonusForCombatRatingValue = nil

    -- 1. Balance Druid: Eclipse Arcane/Nature split (61/39 at 60 vs Nature-heavy pre-20), Haste rating > Crit rating.
    local bal15 = UF.levelModel("DRUID", 15, "Balance")
    local bal60 = UF.levelModel("DRUID", 60, "Balance")
    check("Balance shifts from Nature-dominant pre-20 to 61/39 Arcane/Nature at 60 with universal SP highest",
        bal15.ITEM_MOD_NATURE_DAMAGE_DONE_SHORT > bal15.ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT and
        bal60.ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT > bal60.ITEM_MOD_NATURE_DAMAGE_DONE_SHORT and
        bal60.ITEM_MOD_SPELL_POWER_SHORT > bal60.ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT * 1.5 and
        (bal60.ITEM_MOD_HASTE_RATING_SHORT / 10) > (bal60.ITEM_MOD_CRIT_RATING_SHORT / 14))

    local balUncapped = UF.customizeModel(bal60, {goal="dungeon", hitPct=5, talents={["Nature's Reach"]=2, ["Heart of the Wild"]=5, ["Eclipse"]=1}})
    local balCapped = UF.customizeModel(bal60, {goal="dungeon", hitPct=13.5, talents={["Nature's Reach"]=2}})
    check("Balance Nature's Reach (+4% Hit) counts toward 17% cap and Heart of the Wild boosts Intellect",
        balCapped.ITEM_MOD_HIT_RATING_SHORT < balUncapped.ITEM_MOD_HIT_RATING_SHORT * 0.20 and
        balUncapped.ITEM_MOD_INTELLECT_SHORT > bal60.ITEM_MOD_INTELLECT_SHORT * 1.08)

    -- 2. Feral Attack Power parsing & isolation (Druid Feral only, ignored by Warrior/Hunter).
    local cat60 = UF.levelModel("DRUID", 60, "Feral Cat")
    local bear60 = UF.levelModel("DRUID", 60, "Feral Bear")
    local prot60 = UF.levelModel("WARRIOR", 60, "Protection")
    local mm60 = UF.levelModel("HUNTER", 60, "Marksmanship")
    C_Item.GetItemStats = function() return {} end
    C_TooltipInfo.GetHyperlink = function()
        return {lines={{leftText="Equip: Increases attack power by 120 in Cat, Bear, Dire Bear, and Moonkin forms only."}}}
    end
    check("Feral Attack Power parses from tooltip and scores only for Feral Druids",
        math.abs(UF.levelScore("feralmace", "INVTYPE_FINGER", cat60) - 120) < 1e-4 and
        math.abs(UF.levelScore("feralmace", "INVTYPE_FINGER", bear60) - 120) < 1e-4 and
        UF.levelScore("feralmace", "INVTYPE_FINGER", prot60) == 0 and
        UF.levelScore("feralmace", "INVTYPE_FINGER", mm60) == 0)

    -- 3. Feral Cat vs Feral Bear divergence & cap-aware scaling.
    check("Feral Cat values Agi > Str and Weapon DPS; Feral Bear values Exp #1, Str > Agi, Armor/Stam/Def, no Parry/Block",
        cat60.ITEM_MOD_AGILITY_SHORT > cat60.ITEM_MOD_STRENGTH_SHORT and
        cat60.ITEM_MOD_DAMAGE_PER_SECOND_SHORT >= 12.0 and
        cat60.ITEM_MOD_HIT_RATING_SHORT > cat60.ITEM_MOD_HASTE_RATING_SHORT * 1.8 and
        bear60.ITEM_MOD_EXPERTISE_RATING_SHORT > bear60.ITEM_MOD_HIT_RATING_SHORT * 1.3 and
        bear60.ITEM_MOD_STRENGTH_SHORT > bear60.ITEM_MOD_AGILITY_SHORT and
        bear60.ITEM_MOD_STAMINA_SHORT > cat60.ITEM_MOD_STAMINA_SHORT * 2.5 and
        bear60.RESISTANCE0_NAME > cat60.RESISTANCE0_NAME * 1.7 and
        bear60.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT > 1.2 and
        bear60.ITEM_MOD_PARRY_RATING_SHORT == 0 and bear60.ITEM_MOD_BLOCK_RATING_SHORT == 0)

    local catExpLow = UF.customizeModel(cat60, {goal="dungeon", expertisePct=2})
    local catExpCap = UF.customizeModel(cat60, {goal="dungeon", expertisePct=7.0})
    local bearWithThick = UF.customizeModel(bear60, {goal="dungeon", expertisePct=2, defense=410, talents={["Thick Hide"]=3, ["Natural Reaction"]=3}})
    local bearExpSoft = UF.customizeModel(bear60, {goal="dungeon", expertisePct=8.0, defense=445, talents={["Thick Hide"]=3, ["Natural Reaction"]=3}})
    local bearExpHard = UF.customizeModel(bear60, {goal="dungeon", expertisePct=15.0, defense=445, talents={["Thick Hide"]=3, ["Natural Reaction"]=3}})
    local bearNoThick = UF.customizeModel(bear60, {goal="dungeon", defense=410, talents={["Ferocity"]=5}})
    check("Cat caps Expertise at 6.5% while Bear steps at 6.5%/14%, drops Def crit share past 440, and scales Defense with Thick Hide",
        catExpCap.ITEM_MOD_EXPERTISE_RATING_SHORT < catExpLow.ITEM_MOD_EXPERTISE_RATING_SHORT * 0.20 and
        bearExpSoft.ITEM_MOD_EXPERTISE_RATING_SHORT < bearWithThick.ITEM_MOD_EXPERTISE_RATING_SHORT * 0.65 and
        bearExpSoft.ITEM_MOD_EXPERTISE_RATING_SHORT > bearExpHard.ITEM_MOD_EXPERTISE_RATING_SHORT * 3 and
        bearExpSoft.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT < bearWithThick.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT and
        bearNoThick.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT < bearWithThick.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT * 0.78)

    -- Feral Cat & Bear Item Duels.
    C_Item.GetItemStats = function(link)
        if link == "highDpsPole" then return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=65, ITEM_MOD_AGILITY_SHORT=15}
        elseif link == "statStick" then return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=45, ITEM_MOD_AGILITY_SHORT=25, ITEM_MOD_STRENGTH_SHORT=10}
        elseif link == "bearRing" then return {ITEM_MOD_STAMINA_SHORT=20, RESISTANCE0_NAME=250, ITEM_MOD_DEFENSE_SKILL_RATING_SHORT=15, ITEM_MOD_EXPERTISE_RATING_SHORT=10}
        else return {ITEM_MOD_AGILITY_SHORT=22, ITEM_MOD_CRIT_RATING_SHORT=14, ITEM_MOD_HASTE_RATING_SHORT=10} end
    end
    C_TooltipInfo.GetHyperlink = function() return {lines={{rightText="Speed 3.20"}}} end
    check("Feral Cat lv 60 weapon duel: high Weapon DPS polearm beats lower-DPS stat stick",
        UF.levelScore("highDpsPole", "INVTYPE_2HWEAPON", cat60)[16] > UF.levelScore("statStick", "INVTYPE_2HWEAPON", cat60)[16])
    check("Feral ring duel: Bear prefers Stam/Armor/Def/Exp ring while Cat prefers Agi/Crit/Haste ring",
        UF.levelScore("bearRing", "INVTYPE_FINGER", bear60) > UF.levelScore("catRing", "INVTYPE_FINGER", bear60) and
        UF.levelScore("catRing", "INVTYPE_FINGER", cat60) > UF.levelScore("bearRing", "INVTYPE_FINGER", cat60))

    -- 4. Hunter 4-spec divergence (BM, MM, Survival Weave, Survival Melee).
    local bm60 = UF.levelModel("HUNTER", 60, "Beast Mastery")
    local surv60 = UF.levelModel("HUNTER", 60, "Survival")
    local survMelee60 = UF.levelModel("HUNTER", 60, "Survival Melee")
    check("Hunter specs have distinct Forever priorities across BM, MM, Survival Weave, and Survival Melee",
        mm60.ITEM_MOD_HASTE_RATING_SHORT > bm60.ITEM_MOD_HASTE_RATING_SHORT * 1.25 and
        mm60.ITEM_MOD_STRENGTH_SHORT == 0 and mm60.ITEM_MOD_EXPERTISE_RATING_SHORT == 0 and
        bm60.ITEM_MOD_INTELLECT_SHORT > mm60.ITEM_MOD_INTELLECT_SHORT and
        surv60.ITEM_MOD_MANA_REGENERATION_SHORT > mm60.ITEM_MOD_MANA_REGENERATION_SHORT * 2.5 and
        survMelee60.ITEM_MOD_EXPERTISE_RATING_SHORT > survMelee60.ITEM_MOD_CRIT_RATING_SHORT and
        survMelee60.ITEM_MOD_DAMAGE_PER_SECOND_SHORT > 14 and
        survMelee60.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED <= 1.0 and
        survMelee60.ITEM_MOD_RANGED_ATTACK_POWER_SHORT < 0.15)

    -- Hunter Talent-Node & Cap-Aware customization.
    local mmCareful = UF.customizeModel(mm60, {goal="dungeon", hitPct=2, talents={["Careful Aim"]=3, ["Lone Wolf"]=1, ["Mortal Shots"]=5}})
    local survSureCapped = UF.customizeModel(surv60, {goal="dungeon", hitPct=5.5, expertisePct=7.0, talents={["Surefooted"]=3, ["Lightning Reflexes"]=5}})
    local survMeleePred = UF.customizeModel(survMelee60, {goal="dungeon", hitPct=2, expertisePct=2, talents={["Predator's Edge"]=3, ["Lightning Reflexes"]=5}})
    check("Hunter talents scale Careful Aim (Int), Lone Wolf (RDPS/Haste), Surefooted (+3% Hit cap), and Predator's Edge (OH DPS)",
        mmCareful.ITEM_MOD_INTELLECT_SHORT > mm60.ITEM_MOD_INTELLECT_SHORT * 1.3 and
        mmCareful.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED > mm60.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED and
        survSureCapped.ITEM_MOD_HIT_RATING_SHORT < surv60.ITEM_MOD_HIT_RATING_SHORT * 0.25 and
        survSureCapped.ITEM_MOD_EXPERTISE_RATING_SHORT < surv60.ITEM_MOD_EXPERTISE_RATING_SHORT * 0.20 and
        survMeleePred.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_OH > survMelee60.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_OH * 1.3)

    -- Hunter Item Duels: MM slow xbow vs fast bow; MM melee stat stick; Survival Melee ranged stat stick & slow MH / fast OH.
    C_Item.GetItemStats = function(link)
        if link == "slowXbow" or link == "fastBow" then return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=52}
        elseif link == "rangedStatStick" then return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=38, ITEM_MOD_AGILITY_SHORT=18, ITEM_MOD_CRIT_RATING_SHORT=14}
        elseif link == "statlessBow" then return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=58}
        else return {ITEM_MOD_DAMAGE_PER_SECOND_SHORT=48} end
    end
    C_TooltipInfo.GetHyperlink = function(link)
        if link == "slowXbow" then return {lines={{rightText="Speed 3.20"}}}
        elseif link == "fastBow" then return {lines={{rightText="Speed 1.90"}}}
        elseif link == "slowMH" then return {lines={{rightText="Speed 2.60"}}}
        else return {lines={{rightText="Speed 1.50"}}} end
    end
    check("MM Hunter ranged duel: slow 3.2-speed crossbow beats fast 1.9-speed bow of equal DPS",
        UF.levelScore("slowXbow", "INVTYPE_RANGEDRIGHT", mm60)[18] > UF.levelScore("fastBow", "INVTYPE_RANGEDRIGHT", mm60)[18])
    check("Survival Melee duels: Agi/Crit bow beats statless high-DPS bow, and prefers slow MH / fast OH",
        UF.levelScore("rangedStatStick", "INVTYPE_RANGED", survMelee60)[18] > UF.levelScore("statlessBow", "INVTYPE_RANGED", survMelee60)[18] and
        UF.levelScore("slowMH", "INVTYPE_WEAPON", survMelee60)[16] > UF.levelScore("fastOH", "INVTYPE_WEAPON", survMelee60)[16] and
        UF.levelScore("fastOH", "INVTYPE_WEAPON", survMelee60)[17] > UF.levelScore("slowMH", "INVTYPE_WEAPON", survMelee60)[17])

    -- 5. Sub-spec auto-detection via C_Traits active talent nodes (Feral Bear vs Cat, Survival Melee vs Weave, BM vs MM).
    local mockTrees, mockNodes = {0, 31, 0}, {}
    C_ClassTalents = {GetActiveConfigID = function() return 91 end}
    C_Traits = {
        GetConfigInfo = function() return {treeIDs={202}} end,
        GetGroupDisplayInfoByTreeID = function() return {{groupID=1,orderIndex=0},{groupID=2,orderIndex=1},{groupID=3,orderIndex=2}} end,
        GetGroupCurrencyInfo = function()
            return {{traitNodeGroupID=1,currencyInfos={{spent=mockTrees[1]}}},
                    {traitNodeGroupID=2,currencyInfos={{spent=mockTrees[2]}}},
                    {traitNodeGroupID=3,currencyInfos={{spent=mockTrees[3]}}}}
        end,
        GetTreeNodes = function()
            local ids = {}
            for i = 1, #mockNodes do ids[i] = i end
            return ids
        end,
        GetNodeInfo = function(_, nodeID) return {activeRank = mockNodes[nodeID].rank, entryIDs = {nodeID}} end,
        GetEntryInfo = function(_, entryID) return {definitionID = entryID} end,
        GetDefinitionInfo = function(defID) return {overrideName = mockNodes[defID].name} end,
    }
    mockNodes = {{name="Thick Hide", rank=3}, {name="Natural Reaction", rank=3}}
    check("Druid Feral Bear auto-detects from Thick Hide + Natural Reaction without Savage Roar",
        UF.talentProfile("DRUID") == "Feral Bear")
    mockNodes = {{name="Thick Hide", rank=3}, {name="Natural Reaction", rank=3}, {name="Savage Roar", rank=1}}
    check("Druid Feral Cat auto-detects when Savage Roar is taken",
        UF.talentProfile("DRUID") == "Feral Cat")
    mockTrees, mockNodes = {31, 20, 0}, {}
    check("Hunter auto-detects Beast Mastery when BM tree leads", UF.talentProfile("HUNTER") == "Beast Mastery")
    mockTrees = {5, 31, 15}
    check("Hunter auto-detects Marksmanship when MM tree leads", UF.talentProfile("HUNTER") == "Marksmanship")
    mockTrees, mockNodes = {0, 10, 34}, {{name="Surefooted", rank=3}}
    check("Hunter auto-detects Survival (Weave) by default in Survival tree", UF.talentProfile("HUNTER") == "Survival")
    mockNodes = {{name="Predator's Edge", rank=3}, {name="Lacerating Strikes", rank=2}}
    check("Hunter auto-detects Survival Melee when Predator's Edge / Lacerating Strikes are taken",
        UF.talentProfile("HUNTER") == "Survival Melee")

    GetCombatRatingBonusForCombatRatingValue = oldGetRating
    C_Item.GetItemInfoInstant, C_Item.GetItemInfo, C_Item.GetItemStats, C_TooltipInfo.GetHyperlink,
        GetInventoryItemLink, C_ClassTalents, C_Traits, UF.db.cache = unpack(api, 1, 8)
end

-- Balanced leveling mode: checkbox state, cache key, cap preservation, and all 9 classes.
do
    local function modelPair(cls, lv, spec, extraCtx)
        local base = UF.levelModel(cls, lv, spec)
        local stdCtx, balCtx = {goal = "solo", balanced = false}, {goal = "solo", balanced = true}
        if extraCtx then
            for k, v in pairs(extraCtx) do stdCtx[k] = v; balCtx[k] = v end
        end
        return UF.customizeModel(base, stdCtx), UF.customizeModel(base, balCtx)
    end

    -- Cache key and toggle API
    check("balanced flag changes contextCacheKey",
        UF.contextCacheKey({goal="auto", balanced=false}) ~= UF.contextCacheKey({goal="auto", balanced=true}))
    check("balanced defaults to off and toggles cleanly", not UF.balanced())
    UF.setBalanced(true)
    check("UF.setBalanced(true) persists on UF.db", UF.balanced() and UF.db.balanced == true)
    UF.setBalanced(false)
    check("UF.setBalanced(false) clears UF.db.balanced", not UF.balanced() and UF.db.balanced == nil)

    -- 1. Mage (Frost, Fire, Arcane): Eagle/Owl beat pure glass-cannon Wrath; balanced blue beats both; wand stays relevant.
    local frostStd, frostBal = modelPair("MAGE", 40, "Frost Mage")
    local frozenWrath = {ITEM_MOD_FROST_DAMAGE_DONE_SHORT = 21}
    local eagle = {ITEM_MOD_INTELLECT_SHORT = 9, ITEM_MOD_STAMINA_SHORT = 9}
    local balancedBlue = {ITEM_MOD_INTELLECT_SHORT = 8, ITEM_MOD_STAMINA_SHORT = 7, ITEM_MOD_SPELL_POWER_SHORT = 10}
    check("Frost Mage balanced: Eagle beats pure Frozen Wrath, and balanced dungeon blue beats both",
        UF.scoreStats(frozenWrath, frostStd) > UF.scoreStats(eagle, frostStd) and
        UF.scoreStats(eagle, frostBal) > UF.scoreStats(frozenWrath, frostBal) and
        UF.scoreStats(balancedBlue, frostBal) > UF.scoreStats(eagle, frostBal) and
        frostBal.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED > frostStd.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED)

    local fireStd, fireBal = modelPair("MAGE", 40, "Fire Mage")
    local fieryWrath = {ITEM_MOD_FIRE_DAMAGE_DONE_SHORT = 21}
    local owl = {ITEM_MOD_INTELLECT_SHORT = 9, ITEM_MOD_SPIRIT_SHORT = 9}
    check("Fire Mage balanced: Owl beats pure Fiery Wrath and boosts Spirit/Int/Stam",
        UF.scoreStats(fieryWrath, fireStd) > UF.scoreStats(owl, fireStd) and
        UF.scoreStats(owl, fireBal) > UF.scoreStats(fieryWrath, fireBal))

    local _, frostBalCapped = modelPair("MAGE", 60, "Frost Mage", {goal = "dungeon", hitPct = 17.5})
    local _, frostBalUncapped = modelPair("MAGE", 60, "Frost Mage", {goal = "dungeon", hitPct = 0})
    check("Balanced mode still honors spell hit cap tapering",
        frostBalCapped.ITEM_MOD_HIT_SPELL_RATING_SHORT < frostBalUncapped.ITEM_MOD_HIT_SPELL_RATING_SHORT * 0.2)

    -- 2. Warlock: Stamina (Life Tap) & Spirit/Int Eagle/Whale beat pure Shadow Wrath.
    local lockStd, lockBal = modelPair("WARLOCK", 40, "Shadow Warlock")
    local shadowWrath = {ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT = 21}
    local whale = {ITEM_MOD_STAMINA_SHORT = 9, ITEM_MOD_SPIRIT_SHORT = 9}
    check("Warlock balanced: Eagle and Whale beat pure Shadow Wrath while preserving Life Tap Stam priority",
        UF.scoreStats(shadowWrath, lockStd) > UF.scoreStats(eagle, lockStd) and
        UF.scoreStats(eagle, lockBal) > UF.scoreStats(shadowWrath, lockBal) and
        UF.scoreStats(whale, lockBal) > UF.scoreStats(shadowWrath, lockBal) and
        lockBal.ITEM_MOD_STAMINA_SHORT > lockBal.ITEM_MOD_INTELLECT_SHORT)

    -- 3. Priest: Spirit Tap Owl & Wand DPS beat pure Shadow Wrath.
    local priestStd, priestBal = modelPair("PRIEST", 40, "Shadow")
    check("Priest balanced: Owl beats pure Shadow Wrath and boosts Spirit/Wand/Healing",
        UF.scoreStats(shadowWrath, priestStd) > UF.scoreStats(owl, priestStd) and
        UF.scoreStats(owl, priestBal) > UF.scoreStats(shadowWrath, priestBal) and
        priestBal.ITEM_MOD_SPIRIT_SHORT > priestStd.ITEM_MOD_SPIRIT_SHORT and
        priestBal.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED > priestStd.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED)

    -- 4. Druid: Balance Leather Eagle beats Cloth SP; Feral Cat Monkey/Wolf beat pure Agi/AP; Feral Bear boosts Spirit/HoT sustain.
    local balStd, balBal = modelPair("DRUID", 40, "Balance")
    local clothSP = {ITEM_MOD_SPELL_POWER_SHORT = 20, RESISTANCE0_NAME = 60}
    local leatherEagle = {ITEM_MOD_INTELLECT_SHORT = 9, ITEM_MOD_STAMINA_SHORT = 9, RESISTANCE0_NAME = 140}
    check("Balance Druid balanced: Leather Eagle beats glass-cannon Cloth Spell Power",
        UF.scoreStats(clothSP, balStd) > UF.scoreStats(leatherEagle, balStd) and
        UF.scoreStats(leatherEagle, balBal) > UF.scoreStats(clothSP, balBal))

    local catStd, catBal = modelPair("DRUID", 40, "Feral Cat")
    local agi14 = {ITEM_MOD_AGILITY_SHORT = 14}
    local power28 = {ITEM_MOD_ATTACK_POWER_SHORT = 28}
    local monkey = {ITEM_MOD_AGILITY_SHORT = 9, ITEM_MOD_STAMINA_SHORT = 9}
    local wolf = {ITEM_MOD_AGILITY_SHORT = 9, ITEM_MOD_SPIRIT_SHORT = 9}
    check("Feral Cat balanced: Monkey beats pure Agi, Wolf beats pure AP, and Weapon DPS stays untouched",
        UF.scoreStats(agi14, catStd) > UF.scoreStats(monkey, catStd) and
        UF.scoreStats(monkey, catBal) > UF.scoreStats(agi14, catBal) and
        UF.scoreStats(wolf, catBal) > UF.scoreStats(power28, catBal) and
        catBal.ITEM_MOD_DAMAGE_PER_SECOND_SHORT == catStd.ITEM_MOD_DAMAGE_PER_SECOND_SHORT)

    local bearStd, bearBal = modelPair("DRUID", 40, "Feral Bear")
    check("Feral Bear balanced: boosts Spirit/Int/Stam/Armor/Dodge for zero-downtime HoTs",
        bearBal.ITEM_MOD_SPIRIT_SHORT > bearStd.ITEM_MOD_SPIRIT_SHORT * 2 and
        bearBal.ITEM_MOD_STAMINA_SHORT > bearStd.ITEM_MOD_STAMINA_SHORT and
        bearBal.RESISTANCE0_NAME > bearStd.RESISTANCE0_NAME)

    -- 5. Warrior: Bear beats pure Strength, Boar beats pure AP, Mail/Plate Armor & Spirit HP regen boosted, Weapon DPS untouched.
    local warStd, warBal = modelPair("WARRIOR", 40, "Arms/Fury")
    local str14 = {ITEM_MOD_STRENGTH_SHORT = 14}
    local bear = {ITEM_MOD_STRENGTH_SHORT = 9, ITEM_MOD_STAMINA_SHORT = 9}
    local boar = {ITEM_MOD_STRENGTH_SHORT = 9, ITEM_MOD_SPIRIT_SHORT = 9}
    check("Arms/Fury Warrior balanced: Bear beats pure Str, Boar beats pure AP, Weapon DPS untouched",
        UF.scoreStats(str14, warStd) > UF.scoreStats(bear, warStd) and
        UF.scoreStats(bear, warBal) > UF.scoreStats(str14, warBal) and
        UF.scoreStats(boar, warBal) > UF.scoreStats(power28, warBal) and
        warBal.RESISTANCE0_NAME > warStd.RESISTANCE0_NAME * 1.5 and
        warBal.ITEM_MOD_DAMAGE_PER_SECOND_SHORT == warStd.ITEM_MOD_DAMAGE_PER_SECOND_SHORT)

    local pWarStd, pWarBal = modelPair("WARRIOR", 40, "Protection")
    check("Prot Warrior balanced: boosts Spirit/HP5 regen, Block/Avoidance, and Armor",
        pWarBal.ITEM_MOD_SPIRIT_SHORT > pWarStd.ITEM_MOD_SPIRIT_SHORT * 3 and
        pWarBal.ITEM_MOD_BLOCK_VALUE_SHORT > pWarStd.ITEM_MOD_BLOCK_VALUE_SHORT)

    -- 6. Rogue: Monkey beats pure AP and pure Agi, Parry/Spirit/HP5 boosted, Weapon DPS untouched.
    local rogStd, rogBal = modelPair("ROGUE", 40, "Combat")
    check("Combat Rogue balanced: Monkey beats pure AP and pure Agi, Weapon DPS untouched",
        UF.scoreStats(power28, rogStd) > UF.scoreStats(monkey, rogStd) and
        UF.scoreStats(monkey, rogBal) > UF.scoreStats(power28, rogBal) and
        UF.scoreStats(monkey, rogBal) > UF.scoreStats(agi14, rogBal) and
        rogBal.ITEM_MOD_PARRY_RATING_SHORT > rogStd.ITEM_MOD_PARRY_RATING_SHORT and
        rogBal.ITEM_MOD_DAMAGE_PER_SECOND_SHORT == rogStd.ITEM_MOD_DAMAGE_PER_SECOND_SHORT)

    -- 7. Hunter: Falcon/Monkey beat pure Agi, Spirit/MP5 boosted, Ranged DPS untouched.
    local bmStd, bmBal = modelPair("HUNTER", 40, "Beast Mastery")
    local mmStd, mmBal = modelPair("HUNTER", 40, "Marksmanship")
    local falcon = {ITEM_MOD_AGILITY_SHORT = 9, ITEM_MOD_INTELLECT_SHORT = 9}
    check("Hunter balanced: BM Falcon and MM Monkey beat pure Agility while keeping Ranged DPS untouched",
        UF.scoreStats(agi14, bmStd) > UF.scoreStats(falcon, bmStd) and
        UF.scoreStats(falcon, bmBal) > UF.scoreStats(agi14, bmBal) and
        UF.scoreStats(agi14, mmStd) > UF.scoreStats(monkey, mmStd) and
        UF.scoreStats(monkey, mmBal) > UF.scoreStats(agi14, mmBal) and
        mmBal.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED == mmStd.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED)

    -- 8. Paladin: Bear beats pure Str, Gorilla beats pure AP, Prot boosts Int/Spirit/MP5/Holy.
    local retStd, retBal = modelPair("PALADIN", 40, "Retribution")
    local gorilla = {ITEM_MOD_STRENGTH_SHORT = 9, ITEM_MOD_INTELLECT_SHORT = 9}
    check("Ret Paladin balanced: Bear beats pure Str, Gorilla beats pure AP, boosts Spirit/Armor",
        UF.scoreStats(str14, retStd) > UF.scoreStats(bear, retStd) and
        UF.scoreStats(bear, retBal) > UF.scoreStats(str14, retBal) and
        UF.scoreStats(gorilla, retBal) > UF.scoreStats(power28, retBal) and
        retBal.ITEM_MOD_DAMAGE_PER_SECOND_SHORT == retStd.ITEM_MOD_DAMAGE_PER_SECOND_SHORT)

    local pPalStd, pPalBal = modelPair("PALADIN", 40, "Protection")
    check("Prot Paladin balanced: boosts Int/Spirit/MP5 and Holy/Healing power for AoE sustain",
        pPalBal.ITEM_MOD_INTELLECT_SHORT > pPalStd.ITEM_MOD_INTELLECT_SHORT and
        pPalBal.ITEM_MOD_SPIRIT_SHORT > pPalStd.ITEM_MOD_SPIRIT_SHORT and
        pPalBal.ITEM_MOD_SPELL_POWER_SHORT > pPalStd.ITEM_MOD_SPELL_POWER_SHORT)

    -- 9. Shaman: Elemental Mail Eagle beats Cloth Nature Wrath; Enhancement Bear/Boar beat pure Str/AP.
    local eleStd, eleBal = modelPair("SHAMAN", 40, "Elemental")
    local clothNature = {ITEM_MOD_NATURE_DAMAGE_DONE_SHORT = 21, RESISTANCE0_NAME = 60}
    local mailEagle = {ITEM_MOD_INTELLECT_SHORT = 9, ITEM_MOD_STAMINA_SHORT = 9, RESISTANCE0_NAME = 260}
    check("Elemental Shaman balanced: Mail Eagle beats glass-cannon Cloth Nature Wrath",
        UF.scoreStats(clothNature, eleStd) > UF.scoreStats(mailEagle, eleStd) and
        UF.scoreStats(mailEagle, eleBal) > UF.scoreStats(clothNature, eleBal))

    local enhStd, enhBal = modelPair("SHAMAN", 40, "Enhancement")
    check("Enhancement Shaman balanced: Bear beats pure Str and Boar beats pure AP",
        UF.scoreStats(str14, enhStd) > UF.scoreStats(bear, enhStd) and
        UF.scoreStats(bear, enhBal) > UF.scoreStats(str14, enhBal) and
        UF.scoreStats(boar, enhBal) > UF.scoreStats(power28, enhBal) and
        enhBal.ITEM_MOD_DAMAGE_PER_SECOND_SHORT == enhStd.ITEM_MOD_DAMAGE_PER_SECOND_SHORT)

    -- Tooltip summary coverage for all 9 classes + pre-level-10 Druid accuracy
    for _, cls in ipairs({"DRUID","HUNTER","MAGE","PALADIN","PRIEST","ROGUE","SHAMAN","WARLOCK","WARRIOR"}) do
        local desc = UF.balancedSummary(cls, UF.levelProfiles(cls, 40)[1], 40)
        check("balancedSummary provides class description for " .. cls, type(desc) == "string" and #desc > 20)
    end
    check("pre-level-10 Feral Druid summary uses caster description instead of shift-healing",
        UF.balancedSummary("DRUID", "Feral Cat", 6) == UF.balancedSummary("DRUID", "Balance", 6))

    -- Score-scale parity: Warlock/Priest/Elemental balanced Eagle stays comparable to standard scale
    check("Warlock balanced Eagle keeps comparable score magnitude without score whiplash",
        UF.scoreStats(eagle, lockBal) > 30 and UF.scoreStats(owl, priestBal) > 35 and UF.scoreStats(mailEagle, eleBal) > 45)

    -- Pre-scan toggle feedback and activity indicator
    local savedCache = UF.db.cache
    UF.db.cache = nil
    UF.setBalanced(true)
    check("toggling Balanced before first scan shows helpful status feedback",
        UF.status and UF.status:find("Balanced stats enabled", 1, true) ~= nil)
    UF.setBalanced(false)
    check("disabling Balanced before first scan confirms standard weights",
        UF.status and UF.status:find("Standard throughput weights restored", 1, true) ~= nil)
    UF.db.cache = savedCache
end
print(n .. " checks passed")
