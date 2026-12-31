-- Item usability, talent specialization, character-aware customization, and gear scoring for WoW Forever.
-- Licensed under MIT.
local _, UF = ...

local function clamp(x, lo, hi)
    if x < lo then return lo end
    if x > hi then return hi end
    return x
end

local function lerp(a, b, t)
    return a + (b - a) * clamp(t, 0, 1)
end

local function round4(x)
    return math.floor(x * 10000 + 0.5) / 10000
end

local function roundScore(x)
    return math.floor(x * 1000000 + 0.5) / 1000000
end

-- Left-to-right Forever talent trees mapped to leveling/endgame profiles.
-- Trees marked false (pure healing trees) do not force a DPS/tank switch on their own.
local talentMaps = {
    DRUID   = {"Balance", "Feral Cat", false},
    HUNTER  = {"Beast Mastery", "Marksmanship", "Survival"},
    MAGE    = {"Arcane Mage", "Fire Mage", "Frost Mage"},
    PALADIN = {false, "Protection", "Retribution"},
    PRIEST  = {"Discipline", "Discipline", "Shadow"},
    SHAMAN  = {"Elemental", "Enhancement", false},
    WARLOCK = {"Shadow Warlock", "Shadow Warlock", "Fire Warlock"},
    WARRIOR = {"Arms/Fury", "Arms/Fury", "Protection"},
}

local function detectTalentTrees()
    if not C_ClassTalents or not C_Traits then return end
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
    local spent = {0, 0, 0}
    for _, total in ipairs(totals) do
        local slot = byID[total.traitNodeGroupID]
        local currency = total.currencyInfos and total.currencyInfos[1]
        local value = currency and currency.spent
        if not slot or type(value) ~= "number" then return end
        spent[slot] = value
    end
    return spent, id, tree
end

function UF.talentTrees()
    local ok, trees = pcall(detectTalentTrees)
    if ok then return trees end
end

local function detectTalentRanks()
    local _, id, tree = detectTalentTrees()
    if not id or not tree or not C_Traits.GetTreeNodes or not C_Traits.GetNodeInfo then return end
    local nodes = C_Traits.GetTreeNodes(tree)
    if not nodes then return end
    local ranks = {}
    local found = false
    for _, nodeID in ipairs(nodes) do
        local info = C_Traits.GetNodeInfo(id, nodeID)
        local active = info and (info.activeRank or info.currentRank or 0) or 0
        if active > 0 then
            local entryID = info.activeEntry and info.activeEntry.entryID or (info.entryIDs and info.entryIDs[1])
            local entry = entryID and C_Traits.GetEntryInfo and C_Traits.GetEntryInfo(id, entryID)
            local def = entry and entry.definitionID and C_Traits.GetDefinitionInfo and C_Traits.GetDefinitionInfo(entry.definitionID)
            local spellID = def and (def.overriddenSpellID or def.spellID)
            local name = def and def.overrideName
            if not name and spellID then
                if C_Spell and C_Spell.GetSpellName then
                    name = C_Spell.GetSpellName(spellID)
                elseif GetSpellInfo then
                    name = GetSpellInfo(spellID)
                end
            end
            if name and name ~= "" then
                ranks[name] = math.max(ranks[name] or 0, active)
                found = true
            end
        end
    end
    if found then return ranks end
end

function UF.talentRanks()
    local ok, ranks = pcall(detectTalentRanks)
    if ok then return ranks end
end

local function detectTalentProfile(mapping, class)
    local spent = detectTalentTrees()
    if not spent then return end
    local pointsByProfile, order = {}, {}
    for slot = 1, 3 do
        local target = mapping[slot]
        local value = spent[slot]
        if target and value > 0 then
            if not pointsByProfile[target] then
                pointsByProfile[target] = 0
                order[#order + 1] = target
            end
            pointsByProfile[target] = pointsByProfile[target] + value
        end
    end
    local best, maximum = nil, 0
    for _, target in ipairs(order) do
        local value = pointsByProfile[target]
        if value > maximum then
            best, maximum = target, value
        elseif value == maximum then
            best = nil
        end
    end
    -- Refine sub-specs using active talent nodes when available.
    if best == "Feral Cat" and class == "DRUID" then
        local ranks = detectTalentRanks()
        if ranks and (ranks["Thick Hide"] or 0) >= 2
            and ((ranks["Natural Reaction"] or 0) >= 1 or (ranks["Feral Instinct"] or 0) >= 2)
            and (ranks["Savage Roar"] or 0) == 0 then
            return "Feral Bear"
        end
    elseif best == "Survival" and class == "HUNTER" then
        local ranks = detectTalentRanks()
        if ranks and ((ranks["Predator's Edge"] or 0) >= 1 or (ranks["Lacerating Strikes"] or 0) >= 1)
            and (ranks["Lone Wolf"] or 0) == 0 then
            return "Survival Melee"
        end
    end
    return best
end

function UF.talentProfile(class)
    local mapping = talentMaps[class]
    if not mapping or not C_ClassTalents or not C_Traits then return end
    local ok, detected = pcall(detectTalentProfile, mapping, class)
    if ok then return detected end
end

local function cloneModel(base)
    local copy = {}
    for k, v in pairs(base) do copy[k] = v end
    return copy
end

local mageSchools = {
    {name = "Arcane", spec = "Arcane Mage", key = "ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT"},
    {name = "Fire",   spec = "Fire Mage",   key = "ITEM_MOD_FIRE_DAMAGE_DONE_SHORT"},
    {name = "Frost",  spec = "Frost Mage",  key = "ITEM_MOD_FROST_DAMAGE_DONE_SHORT"},
}

function UF.mageModel(base)
    if not base then return end
    local trees = UF.talentTrees()
    if not trees then
        local detected = UF.talentProfile("MAGE")
        local specialized = detected and UF.levelModel("MAGE", base.Level, detected)
        if specialized then return specialized, detected end
        return base
    end
    local total = trees[1] + trees[2] + trees[3]
    if total == 0 then return base end
    local firstIdx, firstPts, secondIdx, secondPts = nil, 0, nil, 0
    local tied = false
    for i = 1, 3 do
        local pts = trees[i]
        if pts > firstPts then
            secondIdx, secondPts = firstIdx, firstPts
            firstIdx, firstPts = i, pts
            tied = false
        elseif pts == firstPts and pts > 0 then
            tied = true
        elseif pts > secondPts then
            secondIdx, secondPts = i, pts
        end
    end
    if tied or not firstIdx then return base end
    -- Below level 20, Arcane dips (e.g. Wand Spec) happen before Arcane Blast
    -- unlocks; keep all schools active unless deeply committed.
    if firstIdx == 1 and base.Level < 20 and firstPts < 10 then
        return base
    end
    local primary = mageSchools[firstIdx]
    local specialized = UF.levelModel("MAGE", base.Level, primary.spec)
    if not specialized then return base end
    -- Support Forever hybrid specs (especially Arcane/Fire 32/16/3) by retaining
    -- proportional secondary school damage when meaningfully invested.
    if secondIdx and firstPts >= 10 and secondPts >= 8 and secondPts / total >= 0.25 then
        local secondary = mageSchools[secondIdx]
        local hybrid = cloneModel(specialized)
        local share = clamp((secondPts / (firstPts + secondPts)) * 0.95, 0.20, 0.45)
        hybrid[secondary.key] = round4((specialized.ITEM_MOD_SPELL_POWER_SHORT or 0) * share)
        hybrid.Spec = primary.name .. "/" .. secondary.name .. " Mage"
        return hybrid, hybrid.Spec
    end
    return specialized, primary.spec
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

-- Strip the enchant field from an item link so worn gear compares on base stats.
function UF.stripEnchant(link)
    if type(link) ~= "string" or not link:find("item:", 1, true) then return link end
    return (link:gsub("(item:%d+:)([^:|]*)", "%1", 1))
end

-- Combat rating IDs and level-60 base divisors in WoW Forever (unified 10 rating = 1% hit/haste/exp, 14 = 1% crit).
local CR = {
    DEFENSE           = _G.CR_DEFENSE_SKILL or 2,
    DODGE             = _G.CR_DODGE or 3,
    PARRY             = _G.CR_PARRY or 4,
    BLOCK             = _G.CR_BLOCK or 5,
    HIT_MELEE         = _G.CR_HIT_MELEE or 6,
    HIT_RANGED        = _G.CR_HIT_RANGED or 7,
    HIT_SPELL         = _G.CR_HIT_SPELL or 8,
    CRIT_MELEE        = _G.CR_CRIT_MELEE or 9,
    CRIT_RANGED       = _G.CR_CRIT_RANGED or 10,
    CRIT_SPELL        = _G.CR_CRIT_SPELL or 11,
    HASTE_MELEE       = _G.CR_HASTE_MELEE or 18,
    HASTE_RANGED      = _G.CR_HASTE_RANGED or 19,
    HASTE_SPELL       = _G.CR_HASTE_SPELL or 20,
    EXPERTISE         = _G.CR_EXPERTISE or 24,
    ARMOR_PENETRATION = _G.CR_ARMOR_PENETRATION or 25,
}

local baseRating60 = {
    [CR.DEFENSE] = 1.5, [CR.DODGE] = 12.0, [CR.PARRY] = 15.0, [CR.BLOCK] = 5.0,
    [CR.HIT_MELEE] = 10.0, [CR.HIT_RANGED] = 10.0, [CR.HIT_SPELL] = 10.0,
    [CR.CRIT_MELEE] = 14.0, [CR.CRIT_RANGED] = 14.0, [CR.CRIT_SPELL] = 14.0,
    [CR.HASTE_MELEE] = 10.0, [CR.HASTE_RANGED] = 10.0, [CR.HASTE_SPELL] = 10.0,
    [CR.EXPERTISE] = 10.0, [CR.ARMOR_PENETRATION] = 10.0,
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
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT    = CR.DEFENSE,
    ITEM_MOD_DODGE_RATING_SHORT            = CR.DODGE,
    ITEM_MOD_PARRY_RATING_SHORT            = CR.PARRY,
    ITEM_MOD_BLOCK_RATING_SHORT            = CR.BLOCK,
    ITEM_MOD_HIT_MELEE_RATING_SHORT        = CR.HIT_MELEE,
    ITEM_MOD_HIT_RANGED_RATING_SHORT       = CR.HIT_RANGED,
    ITEM_MOD_HIT_SPELL_RATING_SHORT        = CR.HIT_SPELL,
    ITEM_MOD_CRIT_MELEE_RATING_SHORT       = CR.CRIT_MELEE,
    ITEM_MOD_CRIT_RANGED_RATING_SHORT      = CR.CRIT_RANGED,
    ITEM_MOD_CRIT_SPELL_RATING_SHORT       = CR.CRIT_SPELL,
    ITEM_MOD_HASTE_MELEE_RATING_SHORT      = CR.HASTE_MELEE,
    ITEM_MOD_HASTE_RANGED_RATING_SHORT     = CR.HASTE_RANGED,
    ITEM_MOD_HASTE_SPELL_RATING_SHORT      = CR.HASTE_SPELL,
    ITEM_MOD_EXPERTISE_RATING_SHORT        = CR.EXPERTISE,
    ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT= CR.ARMOR_PENETRATION,
}

local kindRatings = {
    Spell  = {hit = CR.HIT_SPELL,  crit = CR.CRIT_SPELL,  haste = CR.HASTE_SPELL},
    Ranged = {hit = CR.HIT_RANGED, crit = CR.CRIT_RANGED, haste = CR.HASTE_RANGED},
    Melee  = {hit = CR.HIT_MELEE,  crit = CR.CRIT_MELEE,  haste = CR.HASTE_MELEE},
}

-- Snapshot live character stats and talents once per comparison pass for
-- cap-aware and talent-aware marginal weighting (stays additive for Planner).
function UF.playerContext(model, goal, balanced)
    local ctx = {goal = goal or "auto", balanced = balanced and true or false}
    if not model then return ctx end
    ctx.talents = UF.talentRanks()
    if UnitRace then
        local _, race = UnitRace("player")
        if race == "Dwarf" then ctx.racialHit = 1.0 end
    end
    if GetCombatRatingBonus then
        local kr = kindRatings[model.Kind] or kindRatings.Melee
        local okHit, hit = pcall(GetCombatRatingBonus, kr.hit)
        if okHit and type(hit) == "number" then ctx.hitPct = hit end
        if model.Kind == "Melee" or model.Class == "Hunter" then
            local okExp, exp = pcall(GetCombatRatingBonus, CR.EXPERTISE)
            if okExp and type(exp) == "number" then ctx.expertisePct = exp end
        end
    end
    if model.Class == "Warrior" or model.Spec == "Protection" or model.Spec == "Feral Bear" then
        if UnitDefense then
            local ok, baseDef, modDef = pcall(UnitDefense, "player")
            if ok and type(baseDef) == "number" then ctx.defense = baseDef + (modDef or 0) end
        end
        if UnitArmor then
            local ok, _, effArmor = pcall(UnitArmor, "player")
            if ok and type(effArmor) == "number" and effArmor > 0 then ctx.armor = effArmor end
        end
        if UnitHealthMax then
            local ok, hp = pcall(UnitHealthMax, "player")
            if ok and type(hp) == "number" and hp > 0 then ctx.healthMax = hp end
        end
    end
    if model.Kind == "Spell" then
        if GetSpellBonusDamage then
            local bestSP = 0
            for school = 2, 7 do
                local ok, sp = pcall(GetSpellBonusDamage, school)
                if ok and type(sp) == "number" and sp > bestSP then bestSP = sp end
            end
            ctx.spellPower = bestSP
        end
        if GetSpellCritChance then
            local bestCrit = 0
            for school = 2, 7 do
                local ok, crit = pcall(GetSpellCritChance, school)
                if ok and type(crit) == "number" and crit > bestCrit then bestCrit = crit end
            end
            ctx.spellCrit = bestCrit
        end
    end
    return ctx
end

function UF.contextCacheKey(ctx)
    if not ctx then return "base" end
    local function bucket(v, step)
        if type(v) ~= "number" then return "" end
        return tostring(math.floor(v / step + 0.5))
    end
    local tparts = {}
    if ctx.talents then
        for k, v in pairs(ctx.talents) do tparts[#tparts + 1] = k .. "=" .. tostring(v) end
        table.sort(tparts)
    end
    return table.concat({
        ctx.goal or "auto",
        ctx.balanced and "bal" or "std",
        bucket(ctx.hitPct, 0.5),
        bucket(ctx.expertisePct, 0.5),
        bucket(ctx.defense, 5),
        bucket(ctx.armor, 100),
        bucket(ctx.healthMax, 100),
        bucket(ctx.spellPower, 25),
        bucket(ctx.spellCrit, 2),
        bucket(ctx.racialHit, 1),
        table.concat(tparts, ","),
    }, "|")
end

local function scaleHit(m, factor)
    for _, k in ipairs({"ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_HIT_MELEE_RATING_SHORT",
        "ITEM_MOD_HIT_RANGED_RATING_SHORT", "ITEM_MOD_HIT_SPELL_RATING_SHORT"}) do
        if m[k] and m[k] > 0 then m[k] = round4(m[k] * factor) end
    end
end

local function scaleCrit(m, factor)
    for _, k in ipairs({"ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_CRIT_MELEE_RATING_SHORT",
        "ITEM_MOD_CRIT_RANGED_RATING_SHORT", "ITEM_MOD_CRIT_SPELL_RATING_SHORT"}) do
        if m[k] and m[k] > 0 then m[k] = round4(m[k] * factor) end
    end
end

local function scaleHaste(m, factor)
    for _, k in ipairs({"ITEM_MOD_HASTE_RATING_SHORT", "ITEM_MOD_HASTE_MELEE_RATING_SHORT",
        "ITEM_MOD_HASTE_RANGED_RATING_SHORT", "ITEM_MOD_HASTE_SPELL_RATING_SHORT"}) do
        if m[k] and m[k] > 0 then m[k] = round4(m[k] * factor) end
    end
end

local spellPowerKeys = {
    "ITEM_MOD_SPELL_POWER_SHORT", "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT",
    "ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT", "ITEM_MOD_FIRE_DAMAGE_DONE_SHORT",
    "ITEM_MOD_FROST_DAMAGE_DONE_SHORT", "ITEM_MOD_NATURE_DAMAGE_DONE_SHORT",
    "ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT", "ITEM_MOD_HOLY_DAMAGE_DONE_SHORT",
}

local spellSecondaryKeys = {
    "ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_HIT_SPELL_RATING_SHORT",
    "ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_CRIT_SPELL_RATING_SHORT",
    "ITEM_MOD_HASTE_RATING_SHORT", "ITEM_MOD_HASTE_SPELL_RATING_SHORT",
    "ITEM_MOD_SPELL_PENETRATION_SHORT",
}

local physicalSecondaryKeys = {
    "ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_HIT_MELEE_RATING_SHORT", "ITEM_MOD_HIT_RANGED_RATING_SHORT",
    "ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_CRIT_MELEE_RATING_SHORT", "ITEM_MOD_CRIT_RANGED_RATING_SHORT",
    "ITEM_MOD_HASTE_RATING_SHORT", "ITEM_MOD_HASTE_MELEE_RATING_SHORT", "ITEM_MOD_HASTE_RANGED_RATING_SHORT",
    "ITEM_MOD_EXPERTISE_RATING_SHORT", "ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT",
}

local function scaleKeys(m, keys, factor)
    for _, k in ipairs(keys) do
        if m[k] and m[k] > 0 then m[k] = round4(m[k] * factor) end
    end
end

-- Balanced leveling mode trades glass-cannon single-stat output for smoother
-- solo/dungeon sustain, survivability, and class-specific leveling niceties.
local function applyBalancedLeveling(m)
    local level = m.Level or 60
    local t = clamp((level - 1) / 59, 0, 1)
    local cls, spec = m.Class, m.Spec or m.Class

    if cls == "Mage" then
        local isArcane = spec:find("Arcane", 1, true) ~= nil
        m.ITEM_MOD_INTELLECT_SHORT = round4(math.max(m.ITEM_MOD_INTELLECT_SHORT * 1.40, lerp(1.12, 0.96, t)))
        m.ITEM_MOD_STAMINA_SHORT = round4(math.max(m.ITEM_MOD_STAMINA_SHORT * 1.55, lerp(1.04, 0.94, t)))
        m.ITEM_MOD_SPIRIT_SHORT = round4(math.max(m.ITEM_MOD_SPIRIT_SHORT * 1.65,
            isArcane and lerp(1.08, 0.96, t) or lerp(1.02, 0.88, t)))
        m.ITEM_MOD_MANA_REGENERATION_SHORT = round4(math.max(m.ITEM_MOD_MANA_REGENERATION_SHORT * 1.90, lerp(1.85, 2.10, t)))
        m.ITEM_MOD_HEALTH_REGEN_SHORT = round4(m.ITEM_MOD_HEALTH_REGEN_SHORT * 1.35)
        m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * 1.60)
        m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = round4(math.max(m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED * 1.45, lerp(1.85, 0.45, t)))
        scaleKeys(m, spellPowerKeys, 0.80)
        scaleKeys(m, spellSecondaryKeys, 0.78)
    elseif cls == "Warlock" then
        -- Preserve Warlock's higher base SP score scale (~1.35x) so toggling
        -- Balanced does not cause jarring raw-score drops on the AH list.
        local norm = 1.35
        m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.60 * norm)
        m.ITEM_MOD_INTELLECT_SHORT = round4(m.ITEM_MOD_INTELLECT_SHORT * 1.32 * norm)
        m.ITEM_MOD_SPIRIT_SHORT = round4(m.ITEM_MOD_SPIRIT_SHORT * 1.45 * norm)
        m.ITEM_MOD_HEALTH_REGEN_SHORT = round4(m.ITEM_MOD_HEALTH_REGEN_SHORT * 1.50 * norm)
        m.ITEM_MOD_MANA_REGENERATION_SHORT = round4(m.ITEM_MOD_MANA_REGENERATION_SHORT * 1.25 * norm)
        m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * 1.50 * norm)
        m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = round4(m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED * 1.35 * norm)
        scaleKeys(m, spellPowerKeys, 0.46 * norm)
        scaleKeys(m, spellSecondaryKeys, 0.80 * norm)
    elseif cls == "Priest" then
        local norm = 1.35
        m.ITEM_MOD_SPIRIT_SHORT = round4(m.ITEM_MOD_SPIRIT_SHORT * 1.35 * norm)
        m.ITEM_MOD_INTELLECT_SHORT = round4(m.ITEM_MOD_INTELLECT_SHORT * 1.32 * norm)
        m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.55 * norm)
        m.ITEM_MOD_MANA_REGENERATION_SHORT = round4(m.ITEM_MOD_MANA_REGENERATION_SHORT * 1.20 * norm)
        m.ITEM_MOD_HEALTH_REGEN_SHORT = round4(m.ITEM_MOD_HEALTH_REGEN_SHORT * 1.35 * norm)
        m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * 1.50 * norm)
        m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = round4(math.max(m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED * 1.45, lerp(2.50, 1.35, t)) * norm)
        m.ITEM_MOD_SPELL_HEALING_DONE_SHORT = round4(math.max(m.ITEM_MOD_SPELL_HEALING_DONE_SHORT * 2.5, 0.30) * norm)
        scaleKeys(m, spellPowerKeys, 0.48 * norm)
        scaleKeys(m, spellSecondaryKeys, 0.80 * norm)
    elseif cls == "Druid" then
        if spec == "Balance" or level < 10 then
            m.ITEM_MOD_INTELLECT_SHORT = round4(math.max(m.ITEM_MOD_INTELLECT_SHORT * 1.65, lerp(1.08, 0.94, t)))
            m.ITEM_MOD_STAMINA_SHORT = round4(math.max(m.ITEM_MOD_STAMINA_SHORT * 1.65, lerp(1.00, 0.92, t)))
            m.ITEM_MOD_SPIRIT_SHORT = round4(math.max(m.ITEM_MOD_SPIRIT_SHORT * 1.85, lerp(1.02, 0.88, t)))
            m.ITEM_MOD_MANA_REGENERATION_SHORT = round4(math.max(m.ITEM_MOD_MANA_REGENERATION_SHORT * 2.00, lerp(1.85, 2.05, t)))
            m.ITEM_MOD_HEALTH_REGEN_SHORT = round4(m.ITEM_MOD_HEALTH_REGEN_SHORT * 1.35)
            m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * 1.85)
            m.ITEM_MOD_SPELL_HEALING_DONE_SHORT = round4(math.max(m.ITEM_MOD_SPELL_HEALING_DONE_SHORT * 2.5, 0.30))
            scaleKeys(m, spellPowerKeys, 0.80)
            scaleKeys(m, spellSecondaryKeys, 0.78)
        elseif spec == "Feral Cat" then
            local tf = clamp((level - 10) / 50, 0, 1)
            m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.55)
            m.ITEM_MOD_SPIRIT_SHORT = round4(math.max(m.ITEM_MOD_SPIRIT_SHORT * 2.40, lerp(1.15, 0.90, tf)))
            m.ITEM_MOD_INTELLECT_SHORT = round4(math.max(m.ITEM_MOD_INTELLECT_SHORT * 1.80, lerp(0.92, 0.75, tf)))
            m.ITEM_MOD_MANA_REGENERATION_SHORT = round4(math.max(m.ITEM_MOD_MANA_REGENERATION_SHORT, lerp(1.20, 1.50, tf)))
            m.ITEM_MOD_HEALTH_REGEN_SHORT = round4(m.ITEM_MOD_HEALTH_REGEN_SHORT * 1.40)
            m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * 1.65)
            m.ITEM_MOD_DODGE_RATING_SHORT = round4(m.ITEM_MOD_DODGE_RATING_SHORT * 1.35)
            m.ITEM_MOD_AGILITY_SHORT = round4(m.ITEM_MOD_AGILITY_SHORT * 0.88)
            m.ITEM_MOD_STRENGTH_SHORT = round4(m.ITEM_MOD_STRENGTH_SHORT * 0.88)
            m.ITEM_MOD_ATTACK_POWER_SHORT = round4(m.ITEM_MOD_ATTACK_POWER_SHORT * 0.85)
            m.ITEM_MOD_FERAL_ATTACK_POWER_SHORT = round4(m.ITEM_MOD_FERAL_ATTACK_POWER_SHORT * 0.85)
            scaleKeys(m, physicalSecondaryKeys, 0.80)
        elseif spec == "Feral Bear" then
            local tf = clamp((level - 10) / 50, 0, 1)
            m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.15)
            m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * 1.20)
            m.ITEM_MOD_SPIRIT_SHORT = round4(math.max(m.ITEM_MOD_SPIRIT_SHORT * 2.60, lerp(1.05, 0.82, tf)))
            m.ITEM_MOD_INTELLECT_SHORT = round4(math.max(m.ITEM_MOD_INTELLECT_SHORT * 1.70, lerp(0.75, 0.58, tf)))
            m.ITEM_MOD_HEALTH_REGEN_SHORT = round4(m.ITEM_MOD_HEALTH_REGEN_SHORT * 1.45)
            m.ITEM_MOD_DODGE_RATING_SHORT = round4(m.ITEM_MOD_DODGE_RATING_SHORT * 1.15)
            m.ITEM_MOD_STRENGTH_SHORT = round4(m.ITEM_MOD_STRENGTH_SHORT * 0.92)
            m.ITEM_MOD_ATTACK_POWER_SHORT = round4(m.ITEM_MOD_ATTACK_POWER_SHORT * 0.90)
            m.ITEM_MOD_FERAL_ATTACK_POWER_SHORT = round4(m.ITEM_MOD_FERAL_ATTACK_POWER_SHORT * 0.90)
            scaleKeys(m, physicalSecondaryKeys, 0.85)
        end
    elseif cls == "Warrior" then
        if spec == "Protection" then
            m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.15)
            m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * 1.25)
            m.ITEM_MOD_SPIRIT_SHORT = round4(math.max(m.ITEM_MOD_SPIRIT_SHORT * 3.50, lerp(1.05, 0.78, t)))
            m.ITEM_MOD_HEALTH_REGEN_SHORT = round4(m.ITEM_MOD_HEALTH_REGEN_SHORT * 1.55)
            m.ITEM_MOD_DODGE_RATING_SHORT = round4(m.ITEM_MOD_DODGE_RATING_SHORT * 1.15)
            m.ITEM_MOD_PARRY_RATING_SHORT = round4(m.ITEM_MOD_PARRY_RATING_SHORT * 1.15)
            m.ITEM_MOD_BLOCK_RATING_SHORT = round4(m.ITEM_MOD_BLOCK_RATING_SHORT * 1.15)
            m.ITEM_MOD_BLOCK_VALUE_SHORT = round4(m.ITEM_MOD_BLOCK_VALUE_SHORT * 1.15)
            m.ITEM_MOD_STRENGTH_SHORT = round4(m.ITEM_MOD_STRENGTH_SHORT * 0.94)
            m.ITEM_MOD_ATTACK_POWER_SHORT = round4(m.ITEM_MOD_ATTACK_POWER_SHORT * 0.90)
            scaleKeys(m, physicalSecondaryKeys, 0.85)
        else
            m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.48)
            m.ITEM_MOD_SPIRIT_SHORT = round4(math.max(m.ITEM_MOD_SPIRIT_SHORT * 3.50, lerp(1.10, 0.80, t)))
            m.ITEM_MOD_HEALTH_REGEN_SHORT = round4(m.ITEM_MOD_HEALTH_REGEN_SHORT * 1.55)
            m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * 1.85)
            m.ITEM_MOD_DODGE_RATING_SHORT = round4(m.ITEM_MOD_DODGE_RATING_SHORT * 1.35)
            m.ITEM_MOD_PARRY_RATING_SHORT = round4(m.ITEM_MOD_PARRY_RATING_SHORT * 1.35)
            m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round4(m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT * 1.35)
            m.ITEM_MOD_STRENGTH_SHORT = round4(m.ITEM_MOD_STRENGTH_SHORT * 0.92)
            m.ITEM_MOD_AGILITY_SHORT = round4(m.ITEM_MOD_AGILITY_SHORT * 0.92)
            m.ITEM_MOD_ATTACK_POWER_SHORT = round4(m.ITEM_MOD_ATTACK_POWER_SHORT * 0.84)
            scaleKeys(m, physicalSecondaryKeys, 0.82)
        end
    elseif cls == "Rogue" then
        m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.55)
        m.ITEM_MOD_SPIRIT_SHORT = round4(math.max(m.ITEM_MOD_SPIRIT_SHORT * 3.00, lerp(0.85, 0.55, t)))
        m.ITEM_MOD_HEALTH_REGEN_SHORT = round4(m.ITEM_MOD_HEALTH_REGEN_SHORT * 1.55)
        m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * 1.65)
        m.ITEM_MOD_DODGE_RATING_SHORT = round4(m.ITEM_MOD_DODGE_RATING_SHORT * 1.35)
        m.ITEM_MOD_PARRY_RATING_SHORT = round4(m.ITEM_MOD_PARRY_RATING_SHORT * 1.40)
        m.ITEM_MOD_AGILITY_SHORT = round4(m.ITEM_MOD_AGILITY_SHORT * 0.92)
        m.ITEM_MOD_STRENGTH_SHORT = round4(m.ITEM_MOD_STRENGTH_SHORT * 0.88)
        m.ITEM_MOD_ATTACK_POWER_SHORT = round4(m.ITEM_MOD_ATTACK_POWER_SHORT * 0.84)
        scaleKeys(m, physicalSecondaryKeys, 0.82)
    elseif cls == "Hunter" then
        local isMelee = spec == "Survival" or spec == "Survival Melee"
        m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.85)
        m.ITEM_MOD_INTELLECT_SHORT = round4(m.ITEM_MOD_INTELLECT_SHORT * (isMelee and 1.25 or 1.32))
        m.ITEM_MOD_SPIRIT_SHORT = round4(math.max(m.ITEM_MOD_SPIRIT_SHORT * (isMelee and 1.85 or 1.65),
            isMelee and lerp(1.25, 0.95, t) or lerp(1.35, 1.05, t)))
        m.ITEM_MOD_MANA_REGENERATION_SHORT = round4(math.max(m.ITEM_MOD_MANA_REGENERATION_SHORT * (isMelee and 1.45 or 1.55), lerp(2.20, 2.50, t)))
        m.ITEM_MOD_HEALTH_REGEN_SHORT = round4(m.ITEM_MOD_HEALTH_REGEN_SHORT * (isMelee and 1.50 or 1.35))
        m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * (isMelee and 1.75 or 1.50))
        if isMelee then
            m.ITEM_MOD_DODGE_RATING_SHORT = round4(m.ITEM_MOD_DODGE_RATING_SHORT * 1.35)
            m.ITEM_MOD_PARRY_RATING_SHORT = round4(m.ITEM_MOD_PARRY_RATING_SHORT * 1.35)
        end
        m.ITEM_MOD_AGILITY_SHORT = round4(m.ITEM_MOD_AGILITY_SHORT * 0.84)
        m.ITEM_MOD_STRENGTH_SHORT = round4(m.ITEM_MOD_STRENGTH_SHORT * 0.90)
        m.ITEM_MOD_ATTACK_POWER_SHORT = round4(m.ITEM_MOD_ATTACK_POWER_SHORT * 0.84)
        m.ITEM_MOD_RANGED_ATTACK_POWER_SHORT = round4(m.ITEM_MOD_RANGED_ATTACK_POWER_SHORT * 0.84)
        scaleKeys(m, physicalSecondaryKeys, 0.78)
    elseif cls == "Paladin" then
        if spec == "Protection" then
            m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.15)
            m.ITEM_MOD_INTELLECT_SHORT = round4(m.ITEM_MOD_INTELLECT_SHORT * 1.40)
            m.ITEM_MOD_SPIRIT_SHORT = round4(math.max(m.ITEM_MOD_SPIRIT_SHORT * 1.85, lerp(1.10, 0.85, t)))
            m.ITEM_MOD_MANA_REGENERATION_SHORT = round4(m.ITEM_MOD_MANA_REGENERATION_SHORT * 1.35)
            m.ITEM_MOD_HEALTH_REGEN_SHORT = round4(m.ITEM_MOD_HEALTH_REGEN_SHORT * 1.35)
            m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * 1.25)
            m.ITEM_MOD_DODGE_RATING_SHORT = round4(m.ITEM_MOD_DODGE_RATING_SHORT * 1.15)
            m.ITEM_MOD_PARRY_RATING_SHORT = round4(m.ITEM_MOD_PARRY_RATING_SHORT * 1.15)
            m.ITEM_MOD_BLOCK_RATING_SHORT = round4(m.ITEM_MOD_BLOCK_RATING_SHORT * 1.15)
            m.ITEM_MOD_BLOCK_VALUE_SHORT = round4(m.ITEM_MOD_BLOCK_VALUE_SHORT * 1.15)
            scaleKeys(m, spellPowerKeys, 1.20)
            m.ITEM_MOD_SPELL_HEALING_DONE_SHORT = round4(math.max(m.ITEM_MOD_SPELL_HEALING_DONE_SHORT * 2.5, 0.25))
            m.ITEM_MOD_STRENGTH_SHORT = round4(m.ITEM_MOD_STRENGTH_SHORT * 0.92)
            m.ITEM_MOD_ATTACK_POWER_SHORT = round4(m.ITEM_MOD_ATTACK_POWER_SHORT * 0.88)
            scaleKeys(m, physicalSecondaryKeys, 0.85)
        else
            m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.50)
            m.ITEM_MOD_INTELLECT_SHORT = round4(m.ITEM_MOD_INTELLECT_SHORT * 1.55)
            m.ITEM_MOD_SPIRIT_SHORT = round4(math.max(m.ITEM_MOD_SPIRIT_SHORT * 1.70, lerp(1.10, 0.85, t)))
            m.ITEM_MOD_MANA_REGENERATION_SHORT = round4(m.ITEM_MOD_MANA_REGENERATION_SHORT * 1.30)
            m.ITEM_MOD_HEALTH_REGEN_SHORT = round4(m.ITEM_MOD_HEALTH_REGEN_SHORT * 1.35)
            m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * 1.85)
            m.ITEM_MOD_DODGE_RATING_SHORT = round4(m.ITEM_MOD_DODGE_RATING_SHORT * 1.30)
            m.ITEM_MOD_PARRY_RATING_SHORT = round4(m.ITEM_MOD_PARRY_RATING_SHORT * 1.30)
            scaleKeys(m, spellPowerKeys, 1.25)
            m.ITEM_MOD_SPELL_HEALING_DONE_SHORT = round4(math.max(m.ITEM_MOD_SPELL_HEALING_DONE_SHORT * 2.5, 0.25))
            m.ITEM_MOD_STRENGTH_SHORT = round4(m.ITEM_MOD_STRENGTH_SHORT * 0.90)
            m.ITEM_MOD_AGILITY_SHORT = round4(m.ITEM_MOD_AGILITY_SHORT * 0.90)
            m.ITEM_MOD_ATTACK_POWER_SHORT = round4(m.ITEM_MOD_ATTACK_POWER_SHORT * 0.84)
            scaleKeys(m, physicalSecondaryKeys, 0.82)
        end
    elseif cls == "Shaman" then
        if spec == "Elemental" then
            local norm = 1.30
            m.ITEM_MOD_INTELLECT_SHORT = round4(m.ITEM_MOD_INTELLECT_SHORT * 1.35 * norm)
            m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.55 * norm)
            m.ITEM_MOD_SPIRIT_SHORT = round4(m.ITEM_MOD_SPIRIT_SHORT * 1.65 * norm)
            m.ITEM_MOD_MANA_REGENERATION_SHORT = round4(m.ITEM_MOD_MANA_REGENERATION_SHORT * 1.30 * norm)
            m.ITEM_MOD_HEALTH_REGEN_SHORT = round4(m.ITEM_MOD_HEALTH_REGEN_SHORT * 1.35 * norm)
            m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * 1.85 * norm)
            m.ITEM_MOD_BLOCK_RATING_SHORT = round4(m.ITEM_MOD_BLOCK_RATING_SHORT * 1.50 * norm)
            m.ITEM_MOD_BLOCK_VALUE_SHORT = round4(m.ITEM_MOD_BLOCK_VALUE_SHORT * 1.50 * norm)
            m.ITEM_MOD_SPELL_HEALING_DONE_SHORT = round4(math.max(m.ITEM_MOD_SPELL_HEALING_DONE_SHORT * 2.5, 0.30) * norm)
            scaleKeys(m, spellPowerKeys, 0.48 * norm)
            scaleKeys(m, spellSecondaryKeys, 0.78 * norm)
        else
            m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.48)
            m.ITEM_MOD_INTELLECT_SHORT = round4(m.ITEM_MOD_INTELLECT_SHORT * 1.55)
            m.ITEM_MOD_SPIRIT_SHORT = round4(math.max(m.ITEM_MOD_SPIRIT_SHORT * 1.75, lerp(1.15, 0.90, t)))
            m.ITEM_MOD_MANA_REGENERATION_SHORT = round4(m.ITEM_MOD_MANA_REGENERATION_SHORT * 1.30)
            m.ITEM_MOD_HEALTH_REGEN_SHORT = round4(m.ITEM_MOD_HEALTH_REGEN_SHORT * 1.40)
            m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * 1.85)
            m.ITEM_MOD_DODGE_RATING_SHORT = round4(m.ITEM_MOD_DODGE_RATING_SHORT * 1.30)
            m.ITEM_MOD_PARRY_RATING_SHORT = round4(m.ITEM_MOD_PARRY_RATING_SHORT * 1.30)
            m.ITEM_MOD_SPELL_HEALING_DONE_SHORT = round4(math.max(m.ITEM_MOD_SPELL_HEALING_DONE_SHORT * 2.5, 0.25))
            m.ITEM_MOD_STRENGTH_SHORT = round4(m.ITEM_MOD_STRENGTH_SHORT * 0.90)
            m.ITEM_MOD_AGILITY_SHORT = round4(m.ITEM_MOD_AGILITY_SHORT * 0.90)
            m.ITEM_MOD_ATTACK_POWER_SHORT = round4(m.ITEM_MOD_ATTACK_POWER_SHORT * 0.84)
            scaleKeys(m, physicalSecondaryKeys, 0.82)
        end
    end
end

local balancedDescriptions = {
    MAGE = "Favors Intellect, Spirit (in-combat mana regen), Stamina, MP5, and wand DPS over glass-cannon Spell Power so you drink less and survive multi-pulls.",
    WARLOCK = "Favors Stamina (Life Tap & Drain Tanking), Spirit, Intellect, HP5, and wand DPS over pure glass-cannon Shadow/Fire damage for smooth chain pulling.",
    PRIEST = "Favors Spirit (Spirit Tap), Wand DPS, Intellect, Stamina, and healing utility over pure glass-cannon Spell Power for near-zero drinking downtime.",
    DRUID = {
        ["Balance"] = "Favors Spirit, Intellect, Stamina, MP5, Leather Armor, and off-healing over glass-cannon cloth Spell Power.",
        ["Feral Cat"] = "Favors Stamina, Spirit & Intellect (for zero-downtime shift-healing), Armor, and Dodge while keeping Weapon DPS strong.",
        ["Feral Bear"] = "Favors Stamina, Armor, Dodge, and Spirit/Intellect for between-pull HoTs while easing raid-boss threat caps.",
    },
    WARRIOR = {
        ["Protection"] = "Favors Stamina, Armor, Block/Avoidance (Revenge & Shield Slam rage), and Warrior Spirit/HP5 health regen between pulls.",
        default = "Favors Stamina, Mail/Plate Armor, Avoidance, and Warrior Spirit/HP5 health regen between pulls while keeping Weapon DPS #1.",
    },
    ROGUE = "Favors Stamina, Armor, Dodge & Parry (Riposte), and Spirit/HP5 recovery between stealth pulls while keeping Weapon DPS #1.",
    HUNTER = {
        ["Survival"] = "Favors Stamina, Armor, Dodge/Parry, Spirit, MP5, and Intellect for mana-hungry melee weaving without stopping to drink.",
        ["Survival Melee"] = "Favors Stamina, Armor, Dodge/Parry, Spirit, and HP5 for safer melee brawling while keeping Weapon DPS strong.",
        default = "Favors Stamina, Spirit & MP5 (auto-shot regen), and Intellect (Mend Pet & Careful Aim) over pure single-stat Agility while keeping Ranged DPS strong.",
    },
    PALADIN = {
        ["Protection"] = "Favors Intellect, Spirit, MP5, Block/Armor, and Holy/Healing Power for sustained multi-mob tanking without going OOM.",
        default = "Favors Stamina, Mail/Plate Armor, Intellect, Spirit & MP5 (less drinking between seals/self-heals), and off-healing while keeping Weapon DPS strong.",
    },
    SHAMAN = {
        ["Elemental"] = "Favors Intellect, Spirit, MP5, Stamina, Leather/Mail Armor, Shield Block, and off-healing over glass-cannon cloth Spell Power.",
        default = "Favors Stamina, Mail/Leather Armor, Intellect, Spirit & MP5 (mana regen while swinging), and self-healing while keeping Weapon DPS strong.",
    },
}

function UF.balancedSummary(class, spec, level)
    if class == "DRUID" and type(level) == "number" and level < 10 then
        return balancedDescriptions.DRUID["Balance"]
    end
    local entry = balancedDescriptions[class]
    if type(entry) == "table" then
        return entry[spec] or entry.default
    end
    return entry or "Trades pure glass-cannon DPS for balanced survivability, sustain, and smoother leveling."
end

-- Apply goal, talent-node, balanced-leveling, and cap-aware marginal adjustments on a shallow copy.
function UF.customizeModel(base, ctx)
    if not base or not ctx then return base end
    local level = base.Level or 60
    local goal = ctx.goal
    if not goal or goal == "auto" then
        goal = level >= 58 and "dungeon" or "solo"
    end
    local m = cloneModel(base)
    local talents = ctx.talents
    local hasTalents = talents and next(talents) ~= nil
    local talentHit = 0

    -- Stage 1: Content goal and talent-node adjustments.
    if m.Class == "Warrior" and m.Spec == "Protection" then
        if goal == "dungeon" then
            m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.12)
            m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round4(m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT * 1.20)
            m.ITEM_MOD_EXPERTISE_RATING_SHORT = round4(m.ITEM_MOD_EXPERTISE_RATING_SHORT * 1.15)
            m.ITEM_MOD_BLOCK_RATING_SHORT = round4(m.ITEM_MOD_BLOCK_RATING_SHORT * 1.10)
            scaleHit(m, 1.12)
        elseif ctx.goal == "solo" and level >= 55 then
            m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 0.90)
            m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round4(m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT * 0.78)
            m.ITEM_MOD_STRENGTH_SHORT = round4(m.ITEM_MOD_STRENGTH_SHORT * 1.06)
        end

        if hasTalents then
            local ss = talents["Shield Slam"] or 0
            if level >= 40 and ss == 0 and m._bvPre then
                m.ITEM_MOD_BLOCK_VALUE_SHORT = m._bvPre
            elseif level < 40 and ss > 0 and m._bvPost then
                m.ITEM_MOD_BLOCK_VALUE_SHORT = m._bvPost
            end
            if level >= 20 then
                local mod = clamp(talents["Master of Defense"] or 0, 0, 2)
                local avoidFactor = 0.82 + 0.09 * mod
                m.ITEM_MOD_DODGE_RATING_SHORT = round4(m.ITEM_MOD_DODGE_RATING_SHORT * avoidFactor)
                m.ITEM_MOD_PARRY_RATING_SHORT = round4(m.ITEM_MOD_PARRY_RATING_SHORT * avoidFactor)
            end
            if level >= 14 then
                local spec = clamp(talents["Shield Specialization"] or 0, 0, 5)
                m.ITEM_MOD_BLOCK_RATING_SHORT = round4(m.ITEM_MOD_BLOCK_RATING_SHORT * (0.85 + 0.03 * spec))
            end
            local bastion = clamp(talents["Bastion"] or 0, 0, 5)
            if bastion > 0 then
                local mult = 1 + 0.015 * bastion
                m.ITEM_MOD_STRENGTH_SHORT = round4(m.ITEM_MOD_STRENGTH_SHORT * mult)
                m.ITEM_MOD_ATTACK_POWER_SHORT = round4(m.ITEM_MOD_ATTACK_POWER_SHORT * mult)
                m.ITEM_MOD_BLOCK_VALUE_SHORT = round4(m.ITEM_MOD_BLOCK_VALUE_SHORT * mult)
            end
        end
    elseif m.Class == "Mage" then
        local spec = m.Spec or "Mage"
        local isArcane = spec:find("Arcane", 1, true) ~= nil
        local isFire = spec:find("Fire", 1, true) ~= nil
        local isFrost = spec:find("Frost", 1, true) ~= nil

        if goal == "dungeon" then
            scaleHit(m, isFrost and 1.25 or 1.35)
            m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = round4(m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED * 0.50)
            m.ITEM_MOD_SPIRIT_SHORT = round4(m.ITEM_MOD_SPIRIT_SHORT * (isArcane and 0.90 or 0.75))
            m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 0.88)
        elseif ctx.goal == "solo" and level >= 55 then
            scaleHit(m, 0.70)
            m.ITEM_MOD_SPIRIT_SHORT = round4(m.ITEM_MOD_SPIRIT_SHORT * 1.15)
            m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.12)
        end

        if hasTalents then
            local med = clamp(talents["Arcane Meditation"] or 0, 0, 3)
            if med > 0 then
                m.ITEM_MOD_SPIRIT_SHORT = round4(m.ITEM_MOD_SPIRIT_SHORT * (isArcane and (0.88 + 0.05 * med) or (1 + 0.12 * med)))
            elseif isArcane and level >= 25 then
                m.ITEM_MOD_SPIRIT_SHORT = round4(m.ITEM_MOD_SPIRIT_SHORT * 0.85)
            end
            local mind = clamp(talents["Arcane Mind"] or 0, 0, 5)
            if mind > 0 then
                m.ITEM_MOD_INTELLECT_SHORT = round4(m.ITEM_MOD_INTELLECT_SHORT * (1 + 0.03 * mind))
            end
            local res = clamp(talents["Arcane Resilience"] or 0, 0, 3)
            if res > 0 then
                m.ITEM_MOD_INTELLECT_SHORT = round4(m.ITEM_MOD_INTELLECT_SHORT + 0.25 * res * (m.RESISTANCE0_NAME or 0))
            end
            local wand = clamp(talents["Wand Specialization"] or 0, 0, 2)
            if wand > 0 then
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = round4(m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED * (1 + 0.18 * wand))
            end
            local prec = clamp((talents["Elemental Precision"] or 0) + (talents["Precision"] or 0), 0, 3)
            local afocus = clamp(talents["Arcane Focus"] or 0, 0, 5)
            talentHit = prec * 2.0 + (isArcane and afocus * 2.0 or 0)
            if (talents["Heating Up"] or 0) > 0 or (talents["Ignite"] or 0) > 0 then
                if not isFire then scaleCrit(m, 1.08) end
            end
            if (talents["Shatter"] or 0) > 0 or (talents["Fingers of Frost"] or 0) > 0 then
                if not isFrost then scaleHaste(m, 1.08) end
            end
        end
    elseif m.Class == "Druid" then
        if m.Spec == "Balance" then
            if goal == "dungeon" then
                scaleHit(m, 1.35)
                m.ITEM_MOD_SPIRIT_SHORT = round4(m.ITEM_MOD_SPIRIT_SHORT * 0.75)
                m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 0.85)
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round4(m.ITEM_MOD_MANA_REGENERATION_SHORT * 0.80)
            elseif ctx.goal == "solo" and level >= 55 then
                scaleHit(m, 0.72)
                m.ITEM_MOD_INTELLECT_SHORT = round4(m.ITEM_MOD_INTELLECT_SHORT * 1.15)
                m.ITEM_MOD_SPIRIT_SHORT = round4(m.ITEM_MOD_SPIRIT_SHORT * 1.25)
                m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.15)
            end

            if hasTalents then
                local reach = clamp(talents["Nature's Reach"] or 0, 0, 2)
                talentHit = reach * 2.0
                local hotw = clamp(talents["Heart of the Wild"] or 0, 0, 5)
                if hotw > 0 then
                    m.ITEM_MOD_INTELLECT_SHORT = round4(m.ITEM_MOD_INTELLECT_SHORT * (1 + 0.02 * hotw))
                end
                if (talents["Eclipse"] or 0) > 0 then
                    scaleHaste(m, 1.06)
                    local sp = m.ITEM_MOD_SPELL_POWER_SHORT or 0
                    m.ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT = round4(sp * 0.61)
                    m.ITEM_MOD_NATURE_DAMAGE_DONE_SHORT = round4(sp * 0.39)
                end
                if (talents["Omen of Clarity"] or 0) > 0 then
                    m.ITEM_MOD_SPIRIT_SHORT = round4(m.ITEM_MOD_SPIRIT_SHORT * 0.90)
                    m.ITEM_MOD_MANA_REGENERATION_SHORT = round4(m.ITEM_MOD_MANA_REGENERATION_SHORT * 0.90)
                end
            end
        elseif m.Spec == "Feral Cat" and level >= 10 then
            if goal == "dungeon" then
                scaleHit(m, 1.15)
                m.ITEM_MOD_EXPERTISE_RATING_SHORT = round4(m.ITEM_MOD_EXPERTISE_RATING_SHORT * 1.15)
                m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 0.85)
                m.ITEM_MOD_SPIRIT_SHORT = round4(m.ITEM_MOD_SPIRIT_SHORT * 0.70)
            elseif ctx.goal == "solo" and level >= 55 then
                m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.15)
                m.ITEM_MOD_SPIRIT_SHORT = round4(m.ITEM_MOD_SPIRIT_SHORT * 1.20)
            end

            if hasTalents then
                local hotw = clamp(talents["Heart of the Wild"] or 0, 0, 5)
                if hotw > 0 then
                    m.ITEM_MOD_STRENGTH_SHORT = round4(m.ITEM_MOD_STRENGTH_SHORT * (1 + 0.04 * hotw))
                    m.ITEM_MOD_INTELLECT_SHORT = round4(m.ITEM_MOD_INTELLECT_SHORT * (1 + 0.02 * hotw))
                end
                local pf = clamp(talents["Primal Fury"] or 0, 0, 2)
                if pf > 0 then scaleCrit(m, 1 + 0.05 * pf) end
            end
        elseif m.Spec == "Feral Bear" and level >= 10 then
            if goal == "dungeon" then
                m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.12)
                m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * 1.12)
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round4(m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT * 1.20)
                m.ITEM_MOD_EXPERTISE_RATING_SHORT = round4(m.ITEM_MOD_EXPERTISE_RATING_SHORT * 1.15)
                scaleHit(m, 1.12)
            elseif ctx.goal == "solo" and level >= 55 then
                m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 0.90)
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round4(m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT * 0.80)
                m.ITEM_MOD_STRENGTH_SHORT = round4(m.ITEM_MOD_STRENGTH_SHORT * 1.06)
            end

            if hasTalents then
                local thick = clamp(talents["Thick Hide"] or 0, 0, 3)
                if thick > 0 then
                    m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * (1 + 0.05 * thick))
                    if m._thickHideShare then
                        m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round4(m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT + m._thickHideShare * 0.12 * thick)
                    end
                elseif m._thickHideShare then
                    m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round4(math.max(0.15, m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT - m._thickHideShare))
                end
                local nr = clamp(talents["Natural Reaction"] or 0, 0, 3)
                if nr > 0 then
                    m.ITEM_MOD_DODGE_RATING_SHORT = round4(m.ITEM_MOD_DODGE_RATING_SHORT * (1 + 0.08 * nr))
                end
                local hotw = clamp(talents["Heart of the Wild"] or 0, 0, 5)
                if hotw > 0 then
                    m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * (1 + 0.04 * hotw))
                end
                local pf = clamp(talents["Primal Fury"] or 0, 0, 2)
                if pf > 0 then scaleCrit(m, 1 + 0.06 * pf) end
            end
        end
    elseif m.Class == "Hunter" then
        local isMelee = m.Spec == "Survival Melee"
        local isWeave = m.Spec == "Survival"
        if goal == "dungeon" then
            scaleHit(m, (isMelee or isWeave) and 1.15 or 1.25)
            if isMelee or isWeave then
                m.ITEM_MOD_EXPERTISE_RATING_SHORT = round4(m.ITEM_MOD_EXPERTISE_RATING_SHORT * 1.15)
            end
            m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 0.82)
            m.ITEM_MOD_SPIRIT_SHORT = round4(m.ITEM_MOD_SPIRIT_SHORT * 0.70)
        elseif ctx.goal == "solo" and level >= 55 then
            scaleHit(m, 0.75)
            m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * 1.15)
            m.ITEM_MOD_SPIRIT_SHORT = round4(m.ITEM_MOD_SPIRIT_SHORT * 1.25)
        end

        if hasTalents then
            local sure = clamp(talents["Surefooted"] or 0, 0, 3)
            talentHit = sure * 1.0
            local careful = clamp(talents["Careful Aim"] or 0, 0, 3)
            if careful > 0 then
                -- Careful Aim converts up to 100% of Intellect into Ranged Attack Power.
                local rapW = m.ITEM_MOD_RANGED_ATTACK_POWER_SHORT or 1.0
                m.ITEM_MOD_INTELLECT_SHORT = round4(m.ITEM_MOD_INTELLECT_SHORT + (careful / 3) * rapW * 0.50)
            end
            local lr = clamp(talents["Lightning Reflexes"] or 0, 0, 5)
            if lr > 0 and not (isMelee or isWeave) then
                m.ITEM_MOD_AGILITY_SHORT = round4(m.ITEM_MOD_AGILITY_SHORT * (1 + 0.03 * lr))
            elseif (isMelee or isWeave) and level >= 30 and lr == 0 then
                -- Survival models assume Lightning Reflexes at 30+; undo if not taken.
                m.ITEM_MOD_AGILITY_SHORT = round4(m.ITEM_MOD_AGILITY_SHORT / lerp(1.0, 1.15, (level - 30) / 30))
            end
            local mortal = clamp(talents["Mortal Shots"] or 0, 0, 5)
            if mortal > 0 then scaleCrit(m, 1 + 0.025 * mortal) end
            if (talents["Lone Wolf"] or 0) > 0 then
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = round4(m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED * 1.08)
                scaleHaste(m, 1.06)
            end
            local pred = clamp(talents["Predator's Edge"] or 0, 0, 3)
            if pred > 0 and (isMelee or isWeave) then
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_OH = round4((m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_OH or 0) * (1 + 0.12 * pred))
                scaleCrit(m, 1 + 0.04 * pred)
            end
            if (talents["Frenzy"] or 0) > 0 or (talents["Ferocity"] or 0) > 0 then
                scaleCrit(m, 1.05)
            end
        end
    end

    -- Stage 2: Optional balanced leveling distribution across all classes.
    if ctx.balanced then
        applyBalancedLeveling(m)
    end

    -- Stage 3: Cap-aware marginal tapering (always runs after balanced mode so caps hold).
    if m.Class == "Warrior" and m.Spec == "Protection" then
        if type(ctx.hitPct) == "number" then
            local hitCap = goal == "dungeon" and 8.0 or 5.0
            local totalHit = ctx.hitPct + (ctx.racialHit or 0)
            if totalHit >= hitCap then
                scaleHit(m, 0.15)
            elseif totalHit >= hitCap - 1.5 then
                scaleHit(m, lerp(1.0, 0.15, (totalHit - (hitCap - 1.5)) / 1.5))
            end
        end
        if type(ctx.expertisePct) == "number" then
            local softCap = goal == "dungeon" and 6.5 or 5.0
            local hardCap = goal == "dungeon" and 14.0 or 10.0
            if ctx.expertisePct >= hardCap then
                m.ITEM_MOD_EXPERTISE_RATING_SHORT = round4(m.ITEM_MOD_EXPERTISE_RATING_SHORT * 0.10)
            elseif ctx.expertisePct >= softCap then
                -- Past dodge cap: still removes front-facing parries & parry-haste.
                m.ITEM_MOD_EXPERTISE_RATING_SHORT = round4(m.ITEM_MOD_EXPERTISE_RATING_SHORT * 0.55)
            end
        end
        if type(ctx.defense) == "number" and m._defCritShare then
            local defCap = level * 5 + 140
            if ctx.defense >= defCap then
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round4(math.max(0.20, m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT - m._defCritShare))
            end
        end
        -- EHP synergy: EHP = HP * (1 + Armor / (400 + 85*L)).
        if type(ctx.healthMax) == "number" and type(ctx.armor) == "number" and ctx.healthMax > 0 and ctx.armor > 0 then
            local expectedHP = 120 + level * 70
            local expectedArmor = 150 + level * 95
            local hpRatio = clamp(ctx.healthMax / expectedHP, 0.85, 1.20)
            local armorRatio = clamp(ctx.armor / expectedArmor, 0.85, 1.20)
            m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * hpRatio)
            m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * armorRatio)
        end
    elseif m.Class == "Mage" then
        local isFrost = (m.Spec or ""):find("Frost", 1, true) ~= nil
        if type(ctx.hitPct) == "number" then
            local hitCap = goal == "dungeon" and 17.0 or 5.0
            local totalHit = ctx.hitPct + (ctx.racialHit or 0) + talentHit
            if totalHit >= hitCap then
                scaleHit(m, 0.10)
            elseif totalHit >= hitCap - 2.0 then
                scaleHit(m, lerp(1.0, 0.10, (totalHit - (hitCap - 2.0)) / 2.0))
            end
        end
        if type(ctx.spellPower) == "number" and ctx.spellPower > 0 then
            local expectedSP = math.max(30, level * 4.5)
            local spFactor = clamp(0.92 + (ctx.spellPower / expectedSP) * 0.14, 0.92, 1.28)
            scaleCrit(m, spFactor)
            scaleHaste(m, spFactor)
        end
        if isFrost and type(ctx.spellCrit) == "number" and ctx.spellCrit > 38 then
            local taper = lerp(1.0, 0.55, (ctx.spellCrit - 38) / 12)
            scaleCrit(m, taper)
        end
    elseif m.Class == "Druid" then
        if m.Spec == "Balance" then
            if type(ctx.hitPct) == "number" then
                local hitCap = goal == "dungeon" and 17.0 or 5.0
                local totalHit = ctx.hitPct + (ctx.racialHit or 0) + talentHit
                if totalHit >= hitCap then
                    scaleHit(m, 0.10)
                elseif totalHit >= hitCap - 2.0 then
                    scaleHit(m, lerp(1.0, 0.10, (totalHit - (hitCap - 2.0)) / 2.0))
                end
            end
            if type(ctx.spellPower) == "number" and ctx.spellPower > 0 then
                local expectedSP = math.max(30, level * 4.5)
                local spFactor = clamp(0.92 + (ctx.spellPower / expectedSP) * 0.14, 0.92, 1.28)
                scaleCrit(m, spFactor)
                scaleHaste(m, spFactor)
            end
        elseif m.Spec == "Feral Cat" and level >= 10 then
            if type(ctx.hitPct) == "number" then
                local hitCap = goal == "dungeon" and 8.0 or 5.0
                local totalHit = ctx.hitPct + (ctx.racialHit or 0)
                if totalHit >= hitCap then
                    scaleHit(m, 0.12)
                elseif totalHit >= hitCap - 1.5 then
                    scaleHit(m, lerp(1.0, 0.12, (totalHit - (hitCap - 1.5)) / 1.5))
                end
            end
            if type(ctx.expertisePct) == "number" then
                -- Cat attacks from behind: dodge-only cap (6.5% boss / 5% solo).
                local expCap = goal == "dungeon" and 6.5 or 5.0
                if ctx.expertisePct >= expCap then
                    m.ITEM_MOD_EXPERTISE_RATING_SHORT = round4(m.ITEM_MOD_EXPERTISE_RATING_SHORT * 0.10)
                elseif ctx.expertisePct >= expCap - 1.5 then
                    m.ITEM_MOD_EXPERTISE_RATING_SHORT = round4(m.ITEM_MOD_EXPERTISE_RATING_SHORT * lerp(1.0, 0.10, (ctx.expertisePct - (expCap - 1.5)) / 1.5))
                end
            end
        elseif m.Spec == "Feral Bear" and level >= 10 then
            if type(ctx.hitPct) == "number" then
                local hitCap = goal == "dungeon" and 8.0 or 5.0
                local totalHit = ctx.hitPct + (ctx.racialHit or 0)
                if totalHit >= hitCap then
                    scaleHit(m, 0.15)
                elseif totalHit >= hitCap - 1.5 then
                    scaleHit(m, lerp(1.0, 0.15, (totalHit - (hitCap - 1.5)) / 1.5))
                end
            end
            if type(ctx.expertisePct) == "number" then
                local softCap = goal == "dungeon" and 6.5 or 5.0
                local hardCap = goal == "dungeon" and 14.0 or 10.0
                if ctx.expertisePct >= hardCap then
                    m.ITEM_MOD_EXPERTISE_RATING_SHORT = round4(m.ITEM_MOD_EXPERTISE_RATING_SHORT * 0.10)
                elseif ctx.expertisePct >= softCap then
                    m.ITEM_MOD_EXPERTISE_RATING_SHORT = round4(m.ITEM_MOD_EXPERTISE_RATING_SHORT * 0.55)
                end
            end
            if type(ctx.defense) == "number" and m._defCritShare then
                local defCap = level * 5 + 140
                if ctx.defense >= defCap then
                    -- Keep dodge/miss + Thick Hide armor share, drop redundant crit-immunity share.
                    m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round4(math.max(0.20, m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT - m._defCritShare))
                end
            end
            if type(ctx.healthMax) == "number" and type(ctx.armor) == "number" and ctx.healthMax > 0 and ctx.armor > 0 then
                local expectedHP = 150 + level * 85
                local expectedArmor = 200 + level * 140
                local hpRatio = clamp(ctx.healthMax / expectedHP, 0.85, 1.20)
                local armorRatio = clamp(ctx.armor / expectedArmor, 0.85, 1.20)
                m.RESISTANCE0_NAME = round4(m.RESISTANCE0_NAME * hpRatio)
                m.ITEM_MOD_STAMINA_SHORT = round4(m.ITEM_MOD_STAMINA_SHORT * armorRatio)
            end
        end
    elseif m.Class == "Hunter" then
        local isMelee = m.Spec == "Survival Melee"
        local isWeave = m.Spec == "Survival"
        if type(ctx.hitPct) == "number" then
            local hitCap = goal == "dungeon" and 8.0 or 5.0
            local totalHit = ctx.hitPct + (ctx.racialHit or 0) + talentHit
            if totalHit >= hitCap then
                scaleHit(m, 0.12)
            elseif totalHit >= hitCap - 1.5 then
                scaleHit(m, lerp(1.0, 0.12, (totalHit - (hitCap - 1.5)) / 1.5))
            end
        end
        if (isMelee or isWeave) and type(ctx.expertisePct) == "number" then
            local expCap = goal == "dungeon" and 6.5 or 5.0
            if ctx.expertisePct >= expCap then
                m.ITEM_MOD_EXPERTISE_RATING_SHORT = round4(m.ITEM_MOD_EXPERTISE_RATING_SHORT * 0.10)
            elseif ctx.expertisePct >= expCap - 1.5 then
                m.ITEM_MOD_EXPERTISE_RATING_SHORT = round4(m.ITEM_MOD_EXPERTISE_RATING_SHORT * lerp(1.0, 0.10, (ctx.expertisePct - (expCap - 1.5)) / 1.5))
            end
        end
    end
    return m
end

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
    ITEM_MOD_STRENGTH_SHORT                = "ITEM_MOD_STRENGTH",
    ITEM_MOD_AGILITY_SHORT                 = "ITEM_MOD_AGILITY",
    ITEM_MOD_INTELLECT_SHORT               = "ITEM_MOD_INTELLECT",
    ITEM_MOD_STAMINA_SHORT                 = "ITEM_MOD_STAMINA",
    ITEM_MOD_SPIRIT_SHORT                  = "ITEM_MOD_SPIRIT",
    ITEM_MOD_HEALTH_REGEN_SHORT            = "ITEM_MOD_HEALTH_REGEN",
    ITEM_MOD_MANA_REGENERATION_SHORT       = "ITEM_MOD_MANA_REGENERATION",
    ITEM_MOD_RANGED_ATTACK_POWER_SHORT     = "ITEM_MOD_RANGED_ATTACK_POWER",
    ITEM_MOD_FERAL_ATTACK_POWER_SHORT      = "ITEM_MOD_FERAL_ATTACK_POWER",
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT    = "ITEM_MOD_DEFENSE_SKILL_RATING",
    ITEM_MOD_BLOCK_VALUE_SHORT             = "ITEM_MOD_BLOCK_VALUE",
    ITEM_MOD_EXPERTISE_RATING_SHORT        = "ITEM_MOD_EXPERTISE_RATING",
    ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT= "ITEM_MOD_ARMOR_PENETRATION_RATING",
    ITEM_MOD_SPELL_PENETRATION_SHORT       = "ITEM_MOD_SPELL_PENETRATION",
    RESISTANCE0_NAME                       = "ARMOR_TEMPLATE",
}

local patterns = {}
local function addPattern(key, pattern, rawGuards, isRating)
    if pattern then patterns[#patterns + 1] = {key=key, pattern=pattern, guards=rawGuards, isRating=isRating} end
end

for key, global in pairs(nameFormats) do addPattern(key, templatePattern(_G[global])) end
addPattern("ITEM_MOD_STRENGTH_SHORT", "%+(%d+)%s+Strength%s*%.?%s*$")
addPattern("ITEM_MOD_AGILITY_SHORT", "%+(%d+)%s+Agility%s*%.?%s*$")
addPattern("ITEM_MOD_INTELLECT_SHORT", "%+(%d+)%s+Intellect%s*%.?%s*$")
addPattern("ITEM_MOD_STAMINA_SHORT", "%+(%d+)%s+Stamina%s*%.?%s*$")
addPattern("ITEM_MOD_SPIRIT_SHORT", "%+(%d+)%s+Spirit%s*%.?%s*$")
addPattern(speed, escape(_G.ITEM_MOD_CR_SPEED_SHORT or "Speed") .. "%s+(%d+[.,]?%d*)")
addPattern(dps, templatePattern(_G.DPS_TEMPLATE or "(%.1f damage per second)"))
addPattern("ITEM_MOD_ATTACK_POWER_SHORT", "%+(%d+)%s+" .. escape(_G.ITEM_MOD_ATTACK_POWER_SHORT or "Attack Power") .. "%s*%.?%s*$")
addPattern("ITEM_MOD_ATTACK_POWER_SHORT", "Increases attack power by (%d+)%s*%.?%s*$")
addPattern("ITEM_MOD_RANGED_ATTACK_POWER_SHORT", "%+(%d+)%s+Ranged Attack Power%s*%.?%s*$")
addPattern("ITEM_MOD_RANGED_ATTACK_POWER_SHORT", "Increases ranged attack power by (%d+)%s*%.?%s*$")
addPattern("ITEM_MOD_FERAL_ATTACK_POWER_SHORT", "Increases attack power by (%d+) in Cat, Bear")
addPattern("ITEM_MOD_FERAL_ATTACK_POWER_SHORT", "%+(%d+)%s+Feral Attack Power%s*%.?%s*$")
addPattern("ITEM_MOD_MANA_REGENERATION_SHORT", "Restores (%d+) mana per 5 sec")
addPattern("ITEM_MOD_HEALTH_REGEN_SHORT", "Restores (%d+) health per 5 sec")
addPattern("ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", "Increased Defense %+(%d+)")
addPattern("ITEM_MOD_BLOCK_VALUE_SHORT", "Increases the block value of your shield by (%d+)")
addPattern("ITEM_MOD_EXPERTISE_RATING_SHORT", "Increases your expertise rating by (%d+)", nil, true)
addPattern("ITEM_MOD_EXPERTISE_RATING_SHORT", "Increases your expertise by (%d+[.,]?%d*)%%")
addPattern("ITEM_MOD_EXPERTISE_RATING_SHORT", "%+(%d+[.,]?%d*)%%?%s+[Ee]xpertise%s*%.?%s*$")
addPattern("ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT", "Increases your armor penetration rating by (%d+)", nil, true)
addPattern("ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT", "Increases your armor penetration by (%d+[.,]?%d*)%%")
addPattern("ITEM_MOD_SPELL_PENETRATION_SHORT", "Increases your [Ss]pell [Pp]iercing by (%d+)")
addPattern("ITEM_MOD_SPELL_PENETRATION_SHORT", "Increases [Ss]pell [Pp]iercing by (%d+)")
addPattern("ITEM_MOD_SPELL_PENETRATION_SHORT", "%+(%d+)%s+[Ss]pell [Pp]iercing")
addPattern("ITEM_MOD_SPELL_PENETRATION_SHORT", "Decreases the magical resistances of your spell targets by (%d+)")

local critGuards  = {"ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_CRIT_MELEE_RATING_SHORT", "ITEM_MOD_CRIT_RANGED_RATING_SHORT", "ITEM_MOD_CRIT_SPELL_RATING_SHORT"}
local hitGuards   = {"ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_HIT_MELEE_RATING_SHORT", "ITEM_MOD_HIT_RANGED_RATING_SHORT", "ITEM_MOD_HIT_SPELL_RATING_SHORT"}
local hasteGuards = {"ITEM_MOD_HASTE_RATING_SHORT", "ITEM_MOD_HASTE_MELEE_RATING_SHORT", "ITEM_MOD_HASTE_RANGED_RATING_SHORT", "ITEM_MOD_HASTE_SPELL_RATING_SHORT"}

if GetLocale and GetLocale() == "frFR" then
    addPattern("ITEM_MOD_CRIT_SPELL_RATING_SHORT", "Augmente vos chances d'infliger un coup critique avec vos sorts de (%d+[.,]?%d*)%%", critGuards)
    addPattern("ITEM_MOD_CRIT_RATING_SHORT", "Augmente vos chances d'infliger un coup critique de (%d+[.,]?%d*)%%%s*%.?$", critGuards)
    addPattern("ITEM_MOD_HIT_SPELL_RATING_SHORT", "Augmente vos chances de toucher avec des sorts de (%d+[.,]?%d*)%%", hitGuards)
    addPattern("ITEM_MOD_HIT_RATING_SHORT", "Augmente vos chances de toucher de (%d+[.,]?%d*)%%%s*%.?$", hitGuards)
    addPattern("ITEM_MOD_DODGE_RATING_SHORT", "Augmente vos chances d'esquiver une attaque de (%d+[.,]?%d*)%%")
    addPattern("ITEM_MOD_PARRY_RATING_SHORT", "Augmente vos chances de parer une attaque de (%d+[.,]?%d*)%%")
    addPattern("ITEM_MOD_BLOCK_RATING_SHORT", "Augmente vos chances de bloquer les attaques avec un bouclier de (%d+[.,]?%d*)%%")
else
    addPattern("ITEM_MOD_CRIT_SPELL_RATING_SHORT", "Improves your chance to get a [Cc]ritical [Ss]trike with [Ss]pells by (%d+[.,]?%d*)%%", critGuards)
    addPattern("ITEM_MOD_CRIT_MELEE_RATING_SHORT", "Improves your chance to get a [Cc]ritical [Ss]trike with [Mm]elee and [Rr]anged [Aa]ttacks by (%d+[.,]?%d*)%%", critGuards)
    addPattern("ITEM_MOD_CRIT_RATING_SHORT", "Improves your chance to get a [Cc]ritical [Ss]trike by (%d+[.,]?%d*)%%", critGuards)
    addPattern("ITEM_MOD_HIT_SPELL_RATING_SHORT", "Improves your chance to hit with [Ss]pells by (%d+[.,]?%d*)%%", hitGuards)
    addPattern("ITEM_MOD_HIT_MELEE_RATING_SHORT", "Improves your chance to hit with [Mm]elee and [Rr]anged [Aa]ttacks by (%d+[.,]?%d*)%%", hitGuards)
    addPattern("ITEM_MOD_HIT_MELEE_RATING_SHORT", "Improves your chance to hit with [Mm]elee [Aa]ttacks by (%d+[.,]?%d*)%%", hitGuards)
    -- WoW Forever unifies generic Hit across melee, ranged, and spells.
    addPattern("ITEM_MOD_HIT_RATING_SHORT", "Improves your chance to hit by (%d+[.,]?%d*)%%", hitGuards)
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
    if not raw then return false end
    if raw[rule.key] ~= nil then return true end
    if rule.guards then
        for _, key in ipairs(rule.guards) do
            if raw[key] ~= nil then return true end
        end
    end
    return false
end

-- Most tooltip lines ("+5 Stamina", "Requires Level 30") repeat across thousands
-- of items. Remember which rules a line matches, so each distinct line runs
-- through the patterns once. The matches depend only on the text.
local lineMatches, lineCount = {}, 0
local lineLimit = 8000

local function matchLine(text)
    local matches = lineMatches[text]
    if matches ~= nil then return matches end
    matches = false
    for _, rule in ipairs(patterns) do
        local value = text:match(rule.pattern)
        if value then
            matches = matches or {}
            matches[#matches + 1] = {rule = rule, value = tonumber((value:gsub(",", ".")))}
        end
    end
    if lineCount >= lineLimit then lineMatches, lineCount = {}, 0 end
    lineMatches[text], lineCount = matches, lineCount + 1
    return matches
end

local function readLine(stats, raw, text, level)
    if not text:find("%d") or not isActiveStatLine(text) then return end
    -- Innate shield block line ("28 Block") is separate from bonus Block Value
    -- ("Equip: Increases the block value of your shield by 15") and must sum.
    local innateBlock = text:match("^(%d+)%s+Block$")
    if innateBlock then
        stats._innateBlock = (stats._innateBlock or 0) + tonumber(innateBlock)
        return
    end
    local matches = matchLine(text)
    if not matches then return end
    for _, match in ipairs(matches) do
        local rule = match.rule
        if stats[rule.key] == nil and not hasRawStat(raw, rule) then
            local num = match.value
            if rule.isRating and fixedRatings[rule.key] then
                num = ratingBonus(fixedRatings[rule.key], num, level)
            end
            stats[rule.key] = num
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
    if not text:find("[Ss]pell") or not isActiveStatLine(text) then return end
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

-- Parse deterministic On-Use stat trinkets with both duration and cooldown:
-- avg = amount * min(1, duration / cooldown) * 1.20 (burst-alignment factor).
local onUseStatMap = {
    {"spell power",          "ITEM_MOD_SPELL_POWER_SHORT"},
    {"spell damage",         "ITEM_MOD_SPELL_POWER_SHORT"},
    {"damage and healing",   "ITEM_MOD_SPELL_POWER_SHORT"},
    {"attack power",         "ITEM_MOD_ATTACK_POWER_SHORT"},
    {"strength",             "ITEM_MOD_STRENGTH_SHORT"},
    {"agility",              "ITEM_MOD_AGILITY_SHORT"},
    {"intellect",            "ITEM_MOD_INTELLECT_SHORT"},
    {"spirit",               "ITEM_MOD_SPIRIT_SHORT"},
    {"stamina",              "ITEM_MOD_STAMINA_SHORT"},
    {"block value",          "ITEM_MOD_BLOCK_VALUE_SHORT"},
    {"armor",                "RESISTANCE0_NAME"},
    {"defense",              "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT"},
    {"dodge",                "ITEM_MOD_DODGE_RATING_SHORT"},
    {"parry",                "ITEM_MOD_PARRY_RATING_SHORT"},
    {"haste",                "ITEM_MOD_HASTE_RATING_SHORT"},
    {"critical strike",      "ITEM_MOD_CRIT_RATING_SHORT"},
    {"expertise",            "ITEM_MOD_EXPERTISE_RATING_SHORT"},
}

local function parseCooldownSeconds(text)
    if not text then return end
    local mins = text:match("(%d+[.,]?%d*)%s*[Mm]in[a-z]*%s+[Cc]ooldown")
    if mins then return tonumber((mins:gsub(",", "."))) * 60 end
    local secs = text:match("(%d+[.,]?%d*)%s*[Ss]ec[a-z]*%s+[Cc]ooldown")
    if secs then return tonumber((secs:gsub(",", "."))) end
end

local function readOnUseLine(stats, text, nextText, meta, level, kr)
    local lower = text:lower()
    local duration = tonumber(lower:match("for (%d+) sec"))
    local cd = parseCooldownSeconds(text) or parseCooldownSeconds(nextText)
    if duration and cd and cd > 0 then
        local amount = tonumber(lower:match("by up to (%d+)")) or tonumber(lower:match("by (%d+)"))
        if amount then
            for _, pair in ipairs(onUseStatMap) do
                if lower:find(pair[1], 1, true) then
                    local key = pair[2]
                    local val = amount
                    if lower:find("rating", 1, true) then
                        local rid = fixedRatings[key] or (key == "ITEM_MOD_CRIT_RATING_SHORT" and kr.crit)
                            or (key == "ITEM_MOD_HASTE_RATING_SHORT" and kr.haste)
                        if rid then val = ratingBonus(rid, val, level) end
                    end
                    local avg = val * math.min(1, duration / cd) * 1.20
                    if key == "ITEM_MOD_SPELL_POWER_SHORT" then
                        stats._onUseSP = (stats._onUseSP or 0) + avg
                    else
                        stats[key] = (stats[key] or 0) + avg
                    end
                    return true
                end
            end
        end
    end
    meta.hasOnUse = true
    return false
end

local function finalizeSpellStats(stats)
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
    if stats._onUseSP then
        stats.ITEM_MOD_SPELL_POWER_SHORT = (stats.ITEM_MOD_SPELL_POWER_SHORT or 0) + stats._onUseSP
        stats._onUseSP = nil
    end
    if stats._innateBlock then
        stats.ITEM_MOD_BLOCK_VALUE_SHORT = (stats.ITEM_MOD_BLOCK_VALUE_SHORT or 0) + stats._innateBlock
        stats._innateBlock = nil
    end
end

local speedPattern = escape(_G.ITEM_MOD_CR_SPEED_SHORT or "Speed") .. "%s+(%d+[.,]?%d*)"

local function readTooltip(link, stats, raw, isWeapon, level, kr)
    local tooltip = C_TooltipInfo.GetHyperlink(link)
    if not tooltip or not tooltip.lines or #tooltip.lines == 0 then return false end
    local meta = {}
    local inSet = false
    local lines = tooltip.lines
    for i = 1, #lines do
        local line = lines[i]
        local left, right = line.leftText, line.rightText
        if issecretvalue and (issecretvalue(left) or issecretvalue(right)) then return false end
        if left then
            local setTitle = left:match("^(.+)%s+%(%d+/%d+%)$")
            if setTitle then
                inSet = true
                meta.setName = setTitle
            elseif inSet then
                local need, bonusText = left:match("^%(?(%d+)%)?%s*[Ss]et:%s*(.+)$")
                if not need then
                    need, bonusText = left:match("^[Ss]et%s+%((%d+)%):%s*(.+)$")
                end
                if need and bonusText then
                    local bStats = {}
                    readLine(bStats, nil, bonusText, level)
                    readSpellLine(bStats, bonusText)
                    finalizeSpellStats(bStats)
                    meta.setBonuses = meta.setBonuses or {}
                    meta.setBonuses[#meta.setBonuses + 1] = {need = tonumber(need), stats = bStats}
                end
            else
                if left:find("Use:", 1, true) then
                    local nextLeft = lines[i + 1] and lines[i + 1].leftText
                    readOnUseLine(stats, left, nextLeft, meta, level, kr)
                elseif left:find("Chance on hit:", 1, true) or left:find("When struck", 1, true) then
                    meta.hasProc = true
                else
                    readLine(stats, raw, left, level)
                    readSpellLine(stats, left)
                    if left:find("Equip:", 1, true) and left:lower():find("chance", 1, true)
                        and not left:find("critical strike", 1, true) and not left:find("chance to hit", 1, true)
                        and not left:find("dodge", 1, true) and not left:find("parry", 1, true)
                        and not left:find("block", 1, true) then
                        meta.hasProc = true
                    end
                end
            end
        end
        if not inSet and isWeapon and right and stats[speed] == nil then
            local value = right:match(speedPattern)
            if value then stats[speed] = tonumber((value:gsub(",", "."))) end
        end
    end
    finalizeSpellStats(stats)
    return true, meta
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

local refSpeed = {["2H"] = 3.0, ["MH"] = 2.0, ["OH"] = 1.8, ["RANGED"] = 2.6}

function UF.scoreStats(stats, model)
    if not stats or not model then return 0 end
    local total = 0
    for key, value in pairs(stats) do
        if type(value) == "number" and model[key] and key ~= dps then
            total = total + value * model[key]
        end
    end
    return roundScore(total)
end

-- Ratings convert by level and by which kind of attack a profile uses. Stats
-- read under one key stay valid for every model that shares it.
function UF.statsKey(model)
    return (kindRatings[model.Kind] and model.Kind or "Melee") .. ":" .. tostring(model.Level)
end

-- Read an item's stats from the client. This is the slow part of scoring and
-- does not depend on stat weights, so callers can keep the result and score it
-- again for another profile, goal or mode. Returns nil until the item loads.
function UF.readStats(link, loc, model)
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
    local ok, meta = readTooltip(link, stats, raw, slots ~= nil, level, kr)
    if not ok or (slots and (not stats[dps] or not stats[speed])) then return end
    return stats, meta
end

-- Score stats from UF.readStats. Weapons get one score per slot they fit.
function UF.scoreItem(stats, loc, model)
    local slots = weaponSlots[loc]
    local base = UF.scoreStats(stats, model)
    if not slots then return base end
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
        local speedDelta = 0
        if speedWeight ~= 0 then
            speedDelta = (stats[dps] / 20) * (stats[speed] - (refSpeed[hand] or 2.0)) * speedWeight
        end
        scored[slot] = roundScore(base + stats[dps] * dpsWeight + speedDelta)
    end
    return scored
end

function UF.levelScore(link, loc, model)
    if not model then return end
    local stats, meta = UF.readStats(link, loc, model)
    if not stats then return end
    return UF.scoreItem(stats, loc, model), meta
end
