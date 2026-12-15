-- Item usability, talent specialization, and gear scoring for WoW Forever.
-- Licensed under MIT.
local _, UF = ...

-- Left-to-right Forever talent trees mapped to leveling profiles.
-- Trees marked false (pure healing trees) do not force a DPS/tank switch on their own.
local talentMaps = {
    DRUID   = {"Balance", "Feral Combat", false},
    HUNTER  = {"Beast Mastery/Marksmanship", "Beast Mastery/Marksmanship", "Survival"},
    MAGE    = {"Arcane Mage", "Fire Mage", "Frost Mage"},
    PALADIN = {false, "Protection", "Retribution"},
    PRIEST  = {"Discipline", "Discipline", "Shadow"},
    SHAMAN  = {"Elemental", "Enhancement", false},
    WARLOCK = {"Shadow Warlock", "Shadow Warlock", "Fire Warlock"},
    WARRIOR = {"Arms/Fury", "Arms/Fury", "Protection"},
}

local function detectTalentProfile(mapping)
    local id = C_ClassTalents.GetActiveConfigID()
    if not id or id <= 0 then return end
    local config = C_Traits.GetConfigInfo(id)
    local tree = config and config.treeIDs and config.treeIDs[1]
    if not tree then return end
    local groups = C_Traits.GetGroupDisplayInfoByTreeID(tree)
    if not groups or #groups ~= 3 then return end
    local ids, byID = {}, {}
    for i, group in ipairs(groups) do
        local slot = group.orderIndex and group.orderIndex + 1 or i
        if slot < 1 or slot > 3 then return end
        ids[i] = group.groupID
        byID[group.groupID] = slot
    end
    local totals = C_Traits.GetGroupCurrencyInfo(id, ids)
    if not totals then return end
    local pointsByProfile, order = {}, {}
    for _, total in ipairs(totals) do
        local slot = byID[total.traitNodeGroupID]
        local currency = total.currencyInfos and total.currencyInfos[1]
        local spent = currency and currency.spent
        if not slot or type(spent) ~= "number" then return end
        local target = mapping[slot]
        if target and spent > 0 then
            if not pointsByProfile[target] then
                pointsByProfile[target] = 0
                order[#order + 1] = target
            end
            pointsByProfile[target] = pointsByProfile[target] + spent
        end
    end
    local best, maximum = nil, 0
    for _, target in ipairs(order) do
        local spent = pointsByProfile[target]
        if spent > maximum then
            best, maximum = target, spent
        elseif spent == maximum then
            best = nil
        end
    end
    return best
end

function UF.talentProfile(class)
    local mapping = talentMaps[class]
    if not mapping or not C_ClassTalents or not C_Traits then return end
    local ok, detected = pcall(detectTalentProfile, mapping)
    if ok then return detected end
end

function UF.mageModel(base)
    if not base then return end
    local detected = UF.talentProfile("MAGE")
    local specialized = detected and UF.levelModel("MAGE", base.Level, detected)
    if specialized then return specialized, detected end
    return base
end

function UF.warlockModel(base)
    if not base then return end
    local detected = UF.talentProfile("WARLOCK")
    local specialized = detected and UF.levelModel("WARLOCK", base.Level, detected)
    if specialized then return specialized, detected end
    return base
end

-- Proficiency thresholds by character level in WoW Forever.
local weaponNames = {
    [0]="axe", [1]="twoHandAxe", [2]="bow", [3]="gun", [4]="mace", [5]="twoHandMace",
    [6]="polearm", [7]="sword", [8]="twoHandSword", [10]="staff", [13]="fist",
    [15]="dagger", [16]="thrown", [18]="crossbow", [19]="wand",
}
local weapons = {
    Druid   = {mace=1, twoHandMace=1, polearm=20, staff=1, fist=1, dagger=1},
    Hunter  = {axe=1, twoHandAxe=1, bow=1, gun=1, polearm=18, sword=1, twoHandSword=1,
               staff=1, fist=1, dagger=1, thrown=1, crossbow=1},
    Mage    = {sword=1, dagger=1, staff=1, wand=1},
    Paladin = {axe=1, twoHandAxe=1, mace=1, twoHandMace=1, polearm=18, sword=1, twoHandSword=1},
    Priest  = {mace=1, dagger=1, staff=1, wand=1},
    Rogue   = {axe=1, bow=1, gun=1, mace=1, sword=1, fist=1, dagger=1, thrown=1, crossbow=1},
    Shaman  = {axe=1, twoHandAxe=1, mace=1, twoHandMace=1, staff=1, fist=1, dagger=1},
    Warlock = {sword=1, dagger=1, staff=1, wand=1},
    Warrior = {axe=1, twoHandAxe=1, bow=1, gun=1, mace=1, twoHandMace=1, polearm=18,
               sword=1, twoHandSword=1, staff=1, fist=1, dagger=1, thrown=1, crossbow=1},
}

local armorNames = {[2]="leather", [3]="mail", [4]="plate", [6]="shield"}
local armor = {
    Druid   = {leather=1},
    Hunter  = {leather=1, mail=35},
    Mage    = {},
    Paladin = {leather=1, mail=1, plate=35, shield=1},
    Priest  = {},
    Rogue   = {leather=1},
    Shaman  = {leather=1, mail=35, shield=1},
    Warlock = {},
    Warrior = {leather=1, mail=1, plate=35, shield=1},
}
local relicClasses = {[7]="Paladin", [8]="Druid", [9]="Shaman"}

-- Non-combat gathering/crafting tools that occupy a weapon slot.
local tradeTools = {
    [2901]=true, [5956]=true, [6219]=true, [7005]=true,
    [10498]=true, [20815]=true, [20824]=true, [39505]=true,
}

local dualWieldLevels = {Rogue=10, Hunter=18, Warrior=18, Shaman=20}
local rangedSlots = {
    INVTYPE_THROWN      = {Hunter=true, Rogue=true, Warrior=true},
    INVTYPE_RANGED      = {Hunter=true, Rogue=true, Warrior=true},
    INVTYPE_RANGEDRIGHT = {Hunter=true, Mage=true, Priest=true, Rogue=true, Warlock=true, Warrior=true},
    INVTYPE_RELIC       = {Druid=true, Paladin=true, Shaman=true},
}

function UF.levelingUsable(id, loc, classID, subclass, model, level, dual)
    if tradeTools[id] or not model then return false end
    local class = model.Class
    if loc == "INVTYPE_WEAPONOFFHAND" then
        if not dualWieldLevels[class] then return false end
        if dual ~= nil then
            if not dual then return false end
        elseif level < dualWieldLevels[class] then
            return false
        end
    end
    if rangedSlots[loc] and not rangedSlots[loc][class] then return false end
    if classID == 2 then
        local minLevel = subclass == 14 and 1 or (weapons[class] and weapons[class][weaponNames[subclass]])
        return minLevel and level >= minLevel or false
    elseif classID == 4 then
        if subclass == 0 or subclass == 1 then return true end
        if relicClasses[subclass] then return relicClasses[subclass] == class end
        local minLevel = armor[class] and armor[class][armorNames[subclass]]
        return minLevel and level >= minLevel or false
    end
    return false
end

-- Combat rating IDs and level-60 base divisors when running outside the WoW client.
local CR = {
    DEFENSE     = _G.CR_DEFENSE_SKILL or 2,
    DODGE       = _G.CR_DODGE or 3,
    PARRY       = _G.CR_PARRY or 4,
    BLOCK       = _G.CR_BLOCK or 5,
    HIT_MELEE   = _G.CR_HIT_MELEE or 6,
    HIT_RANGED  = _G.CR_HIT_RANGED or 7,
    HIT_SPELL   = _G.CR_HIT_SPELL or 8,
    CRIT_MELEE  = _G.CR_CRIT_MELEE or 9,
    CRIT_RANGED = _G.CR_CRIT_RANGED or 10,
    CRIT_SPELL  = _G.CR_CRIT_SPELL or 11,
    HASTE_MELEE = _G.CR_HASTE_MELEE or 18,
    HASTE_RANGED= _G.CR_HASTE_RANGED or 19,
    HASTE_SPELL = _G.CR_HASTE_SPELL or 20,
}

local baseRating60 = {
    [CR.DEFENSE] = 1.5, [CR.DODGE] = 12.0, [CR.PARRY] = 15.0, [CR.BLOCK] = 5.0,
    [CR.HIT_MELEE] = 10.0, [CR.HIT_RANGED] = 10.0, [CR.HIT_SPELL] = 8.0,
    [CR.CRIT_MELEE] = 14.0, [CR.CRIT_RANGED] = 14.0, [CR.CRIT_SPELL] = 14.0,
    [CR.HASTE_MELEE] = 10.0, [CR.HASTE_RANGED] = 10.0, [CR.HASTE_SPELL] = 10.0,
}

local function ratingBonus(ratingID, amount, level)
    if GetCombatRatingBonusForCombatRatingValue then
        return GetCombatRatingBonusForCombatRatingValue(ratingID, amount)
    end
    local base = baseRating60[ratingID] or 10.0
    local lv = level or 60
    local scale = lv <= 10 and (2 / 52) or ((lv - 8) / 52)
    return amount / (base * scale)
end

local fixedRatings = {
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = CR.DEFENSE,
    ITEM_MOD_DODGE_RATING_SHORT         = CR.DODGE,
    ITEM_MOD_PARRY_RATING_SHORT         = CR.PARRY,
    ITEM_MOD_BLOCK_RATING_SHORT         = CR.BLOCK,
    ITEM_MOD_HIT_MELEE_RATING_SHORT     = CR.HIT_MELEE,
    ITEM_MOD_HIT_RANGED_RATING_SHORT    = CR.HIT_RANGED,
    ITEM_MOD_HIT_SPELL_RATING_SHORT     = CR.HIT_SPELL,
    ITEM_MOD_CRIT_MELEE_RATING_SHORT    = CR.CRIT_MELEE,
    ITEM_MOD_CRIT_RANGED_RATING_SHORT   = CR.CRIT_RANGED,
    ITEM_MOD_CRIT_SPELL_RATING_SHORT    = CR.CRIT_SPELL,
    ITEM_MOD_HASTE_MELEE_RATING_SHORT   = CR.HASTE_MELEE,
    ITEM_MOD_HASTE_RANGED_RATING_SHORT  = CR.HASTE_RANGED,
    ITEM_MOD_HASTE_SPELL_RATING_SHORT   = CR.HASTE_SPELL,
}

local kindRatings = {
    Spell  = {hit = CR.HIT_SPELL,  crit = CR.CRIT_SPELL,  haste = CR.HASTE_SPELL},
    Ranged = {hit = CR.HIT_RANGED, crit = CR.CRIT_RANGED, haste = CR.HASTE_RANGED},
    Melee  = {hit = CR.HIT_MELEE,  crit = CR.CRIT_MELEE,  haste = CR.HASTE_MELEE},
}

local function escape(text)
    return (text:gsub("([^%w%s])", "%%%1"))
end

local function templatePattern(text)
    if not text then return end
    local start, stop = text:find("%%[%d%.]*[dfgs]")
    if not start then return end
    return escape(text:sub(1, start - 1)) .. "(%d+[.,]?%d*)" .. escape(text:sub(stop + 1))
end

local speed = "ITEM_MOD_CR_SPEED_SHORT"
local dps = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT"

local nameFormats = {
    ITEM_MOD_STRENGTH_SHORT             = "ITEM_MOD_STRENGTH",
    ITEM_MOD_AGILITY_SHORT              = "ITEM_MOD_AGILITY",
    ITEM_MOD_INTELLECT_SHORT            = "ITEM_MOD_INTELLECT",
    ITEM_MOD_STAMINA_SHORT              = "ITEM_MOD_STAMINA",
    ITEM_MOD_SPIRIT_SHORT               = "ITEM_MOD_SPIRIT",
    ITEM_MOD_HEALTH_REGEN_SHORT         = "ITEM_MOD_HEALTH_REGEN",
    ITEM_MOD_MANA_REGENERATION_SHORT    = "ITEM_MOD_MANA_REGENERATION",
    ITEM_MOD_RANGED_ATTACK_POWER_SHORT  = "ITEM_MOD_RANGED_ATTACK_POWER",
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "ITEM_MOD_DEFENSE_SKILL_RATING",
    ITEM_MOD_BLOCK_VALUE_SHORT          = "ITEM_MOD_BLOCK_VALUE",
    RESISTANCE0_NAME                    = "ARMOR_TEMPLATE",
}

local patterns = {}
local function addPattern(key, pattern, rawGuards)
    if pattern then patterns[#patterns + 1] = {key=key, pattern=pattern, guards=rawGuards} end
end

for key, global in pairs(nameFormats) do addPattern(key, templatePattern(_G[global])) end
addPattern(speed, escape(_G.ITEM_MOD_CR_SPEED_SHORT or "Speed") .. "%s+(%d+[.,]?%d*)")
addPattern(dps, templatePattern(_G.DPS_TEMPLATE or "(%.1f damage per second)"))
addPattern("ITEM_MOD_ATTACK_POWER_SHORT", "%+(%d+)%s+" .. escape(_G.ITEM_MOD_ATTACK_POWER_SHORT or "Attack Power") .. "%s*%.?%s*$")
addPattern("ITEM_MOD_ATTACK_POWER_SHORT", "Increases attack power by (%d+)%s*%.?%s*$")
addPattern("ITEM_MOD_RANGED_ATTACK_POWER_SHORT", "%+(%d+)%s+Ranged Attack Power%s*%.?%s*$")
addPattern("ITEM_MOD_RANGED_ATTACK_POWER_SHORT", "Increases ranged attack power by (%d+)%s*%.?%s*$")
addPattern("ITEM_MOD_MANA_REGENERATION_SHORT", "Restores (%d+) mana per 5 sec")
addPattern("ITEM_MOD_HEALTH_REGEN_SHORT", "Restores (%d+) health per 5 sec")
addPattern("ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", "Increased Defense %+(%d+)")
addPattern("ITEM_MOD_BLOCK_VALUE_SHORT", "Increases the block value of your shield by (%d+)")
addPattern("ITEM_MOD_BLOCK_VALUE_SHORT", "^(%d+) Block$")

local critGuards  = {"ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_CRIT_MELEE_RATING_SHORT", "ITEM_MOD_CRIT_RANGED_RATING_SHORT", "ITEM_MOD_CRIT_SPELL_RATING_SHORT"}
local hitGuards   = {"ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_HIT_MELEE_RATING_SHORT", "ITEM_MOD_HIT_RANGED_RATING_SHORT", "ITEM_MOD_HIT_SPELL_RATING_SHORT"}
local hasteGuards = {"ITEM_MOD_HASTE_RATING_SHORT", "ITEM_MOD_HASTE_MELEE_RATING_SHORT", "ITEM_MOD_HASTE_RANGED_RATING_SHORT", "ITEM_MOD_HASTE_SPELL_RATING_SHORT"}

if GetLocale and GetLocale() == "frFR" then
    addPattern("ITEM_MOD_CRIT_SPELL_RATING_SHORT", "Augmente vos chances d'infliger un coup critique avec vos sorts de (%d+[.,]?%d*)%%", critGuards)
    addPattern("ITEM_MOD_CRIT_RATING_SHORT", "Augmente vos chances d'infliger un coup critique de (%d+[.,]?%d*)%%%s*%.?$", critGuards)
    addPattern("ITEM_MOD_HIT_SPELL_RATING_SHORT", "Augmente vos chances de toucher avec des sorts de (%d+[.,]?%d*)%%", hitGuards)
    addPattern("ITEM_MOD_HIT_MELEE_RATING_SHORT", "Augmente vos chances de toucher de (%d+[.,]?%d*)%%%s*%.?$", hitGuards)
    addPattern("ITEM_MOD_DODGE_RATING_SHORT", "Augmente vos chances d'esquiver une attaque de (%d+[.,]?%d*)%%")
    addPattern("ITEM_MOD_PARRY_RATING_SHORT", "Augmente vos chances de parer une attaque de (%d+[.,]?%d*)%%")
    addPattern("ITEM_MOD_BLOCK_RATING_SHORT", "Augmente vos chances de bloquer les attaques avec un bouclier de (%d+[.,]?%d*)%%")
else
    addPattern("ITEM_MOD_CRIT_SPELL_RATING_SHORT", "Improves your chance to get a [Cc]ritical [Ss]trike with [Ss]pells by (%d+[.,]?%d*)%%", critGuards)
    addPattern("ITEM_MOD_CRIT_MELEE_RATING_SHORT", "Improves your chance to get a [Cc]ritical [Ss]trike with [Mm]elee and [Rr]anged [Aa]ttacks by (%d+[.,]?%d*)%%", critGuards)
    addPattern("ITEM_MOD_CRIT_RATING_SHORT", "Improves your chance to get a [Cc]ritical [Ss]trike by (%d+[.,]?%d*)%%", critGuards)
    addPattern("ITEM_MOD_HIT_SPELL_RATING_SHORT", "Improves your chance to hit with [Ss]pells by (%d+[.,]?%d*)%%", hitGuards)
    addPattern("ITEM_MOD_HIT_MELEE_RATING_SHORT", "Improves your chance to hit by (%d+[.,]?%d*)%%", hitGuards)
    addPattern("ITEM_MOD_HASTE_SPELL_RATING_SHORT", "Improves your [Ss]pell [Hh]aste by (%d+[.,]?%d*)%%", hasteGuards)
    addPattern("ITEM_MOD_HASTE_MELEE_RATING_SHORT", "Increases your attack speed by (%d+[.,]?%d*)%%", hasteGuards)
    addPattern("ITEM_MOD_DODGE_RATING_SHORT", "Increases your chance to dodge an attack by (%d+[.,]?%d*)%%")
    addPattern("ITEM_MOD_PARRY_RATING_SHORT", "Increases your chance to parry an attack by (%d+[.,]?%d*)%%")
    addPattern("ITEM_MOD_BLOCK_RATING_SHORT", "Increases your chance to block attacks with a shield by (%d+[.,]?%d*)%%")
end

local function isActiveStatLine(text)
    if not text then return false end
    if text:find("Use:", 1, true) or text:find("Chance on hit:", 1, true) then return false end
    return true
end

local function hasRawStat(raw, rule)
    if raw[rule.key] ~= nil then return true end
    if rule.guards then
        for _, key in ipairs(rule.guards) do
            if raw[key] ~= nil then return true end
        end
    end
    return false
end

local function readLine(stats, raw, text)
    if not isActiveStatLine(text) or not text:find("%d") then return end
    for _, rule in ipairs(patterns) do
        if stats[rule.key] == nil and not hasRawStat(raw, rule) then
            local value = text:match(rule.pattern)
            if value then
                stats[rule.key] = tonumber((value:gsub(",", ".")))
            end
        end
    end
end

local schoolKeys = {}
for _, school in ipairs({"Arcane", "Fire", "Frost", "Nature", "Shadow", "Holy"}) do
    schoolKeys[school] = "ITEM_MOD_" .. school:upper() .. "_DAMAGE_DONE_SHORT"
end

-- School-only equip effects can also appear in GetItemStats as generic spell
-- damage. Resolve the tooltip breakdown for all classes so off-school bonuses
-- never leak into generic spell damage and universal bonuses never count twice.
local function readSpellLine(stats, text)
    if not isActiveStatLine(text) or not text:find("[Ss]pell") then return end
    local school, amount = text:match("Increases damage done by (%a+) spells and effects by up to (%d+)")
    if not school then
        amount, school = text:match("%+(%d+) (%a+) Spell Damage")
    end
    local key = school and schoolKeys[school]
    if key then
        stats[key] = (stats[key] or 0) + tonumber(amount)
        stats.hasSchool = true
        return
    end
    local heal, dmg = text:match("Increases healing done by up to (%d+) and damage done by up to (%d+) for all magical spells and effects")
    if heal and dmg then
        stats.generalPower = (stats.generalPower or 0) + tonumber(dmg)
        stats.healingPower = (stats.healingPower or 0) + tonumber(heal)
        return
    end
    local power = text:match("Increases damage and healing done by magical spells and effects by up to (%d+)")
        or text:match("Increases damage done by magical spells and effects by up to (%d+)")
        or text:match("Increases spell power by (%d+)")
        or text:match("%+(%d+) Spell Power")
        or text:match("%+(%d+) Spell Damage")
    if power then
        stats.generalPower = (stats.generalPower or 0) + tonumber(power)
        return
    end
    local pureHeal = text:match("Increases healing done by magical spells and effects by up to (%d+)")
        or text:match("Increases healing done by spells and effects by up to (%d+)")
    if pureHeal then
        stats.healingPower = (stats.healingPower or 0) + tonumber(pureHeal)
    end
end

local speedPattern = escape(_G.ITEM_MOD_CR_SPEED_SHORT or "Speed") .. "%s+(%d+[.,]?%d*)"

local function readTooltip(link, stats, raw, isWeapon)
    local tooltip = C_TooltipInfo.GetHyperlink(link)
    if not tooltip or not tooltip.lines or #tooltip.lines == 0 then return false end
    for _, line in ipairs(tooltip.lines) do
        local left, right = line.leftText, line.rightText
        if issecretvalue and (issecretvalue(left) or issecretvalue(right)) then return false end
        -- Set piece counts introduce conditional bonuses below this line.
        if left and left:find("%(%d+/%d+%)") then break end
        if left then
            readLine(stats, raw, left)
            readSpellLine(stats, left)
        end
        if isWeapon and right and stats[speed] == nil then
            local value = right:match(speedPattern)
            if value then stats[speed] = tonumber((value:gsub(",", "."))) end
        end
    end
    if stats.hasSchool or stats.generalPower then
        stats.ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = nil
        stats.ITEM_MOD_SPELL_POWER_SHORT = stats.generalPower
        if not stats.healingPower then
            stats.ITEM_MOD_SPELL_HEALING_DONE_SHORT = nil
        end
    end
    if stats.healingPower then
        stats.ITEM_MOD_SPELL_HEALING_DONE_SHORT = stats.healingPower
    end
    return true
end

local weaponSlots = {
    INVTYPE_2HWEAPON       = {[16]="2H"},
    INVTYPE_WEAPON         = {[16]="MH", [17]="OH"},
    INVTYPE_WEAPONMAINHAND = {[16]="MH"},
    INVTYPE_WEAPONOFFHAND  = {[17]="OH"},
    INVTYPE_RANGED         = {[18]="RANGED"},
    INVTYPE_RANGEDRIGHT    = {[18]="RANGED"},
    INVTYPE_THROWN         = {[18]="RANGED"},
}

local function roundScore(x)
    return math.floor(x * 1000000 + 0.5) / 1000000
end

function UF.levelScore(link, loc, model)
    if not model then return end
    local raw = C_Item.GetItemStats(link)
    if not raw then return end
    local stats = {}
    local kr = kindRatings[model.Kind] or kindRatings.Melee
    local level = model.Level
    for key, value in pairs(raw) do
        if key == "ITEM_MOD_HIT_RATING_SHORT" then
            stats[key] = ratingBonus(kr.hit, value, level)
        elseif key == "ITEM_MOD_CRIT_RATING_SHORT" then
            stats[key] = ratingBonus(kr.crit, value, level)
        elseif key == "ITEM_MOD_HASTE_RATING_SHORT" then
            stats[key] = ratingBonus(kr.haste, value, level)
        elseif fixedRatings[key] then
            stats[key] = ratingBonus(fixedRatings[key], value, level)
        else
            stats[key] = value
        end
    end
    local slots = weaponSlots[loc]
    if not readTooltip(link, stats, raw, slots ~= nil) then return end

    local base = 0
    for key, value in pairs(stats) do
        if type(value) == "number" and model[key] and key ~= dps then
            base = base + value * model[key]
        end
    end
    base = roundScore(base)

    if not slots then return base end
    if not stats[dps] or not stats[speed] then return end
    local scored = {}
    for slot, hand in pairs(slots) do
        local dpsWeight
        if slot == 18 then
            dpsWeight = model.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED or 0
        elseif slot == 17 then
            dpsWeight = model.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_OH
            if dpsWeight == nil then dpsWeight = (model[dps] or 0) * 0.5 end
        else
            dpsWeight = model[dps] or 0
        end
        local speedWeight = model[speed .. "_" .. hand] or 0
        scored[slot] = roundScore(base + stats[dps] * dpsWeight + stats[speed] * speedWeight)
    end
    return scored
end
