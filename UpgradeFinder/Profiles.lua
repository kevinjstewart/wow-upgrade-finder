-- Stat models for WoW Forever (levels 1-60).
-- Derived from WoW Forever (1.60.1) combat mechanics and MythicSim EP; licensed under MIT.
local _, UF = ...

local MAX_PROFILE_LEVEL = 60
UF.MAX_PROFILE_LEVEL = MAX_PROFILE_LEVEL

local function clamp(x, lo, hi)
    if x < lo then return lo end
    if x > hi then return hi end
    return x
end

local function lerp(a, b, t)
    return a + (b - a) * clamp(t, 0, 1)
end

local function round(x)
    return math.floor(x * 10000 + 0.5) / 10000
end

-- Physical 1% secondary baseline in Attack Power (1 AP = 1 score).
-- Total effective AP scales smoothly from ~85 at level 1 to ~1100 at level 59.
local function physicalPercentScore(level)
    local d = level - 1
    return 0.85 + 0.205 * d - 0.00055 * d * d
end

-- Caster 1% secondary baseline relative to 1 Intellect ~= 1 score.
local function spellPercentScore(level)
    return 0.72 + 0.155 * (level - 1)
end

-- Mage 1% secondary baseline (calibrated to SP ~= 1.0 EP, matching Forever MythicSim at 60).
local function magePercentScore(level)
    local d = level - 1
    return 0.70 + 0.165 * d + 0.00055 * d * d
end

-- Mage wand DPS weight: critical from lv 5-24, tapers sharply once Evocation,
-- Mana Gems, Ice Lance, and Missile Barrage take over.
local function mageWandScore(level)
    if level <= 20 then
        return lerp(1.85, 1.35, (level - 1) / 19)
    elseif level <= 40 then
        return lerp(1.35, 0.28, (level - 20) / 20)
    end
    return lerp(0.28, 0.10, (level - 40) / 20)
end

-- Below level 20, low-rank spells scale more modestly; Forever lowers base
-- damage and adds early Spell Power on weapons starting around level 10.
local function casterSpellPowerScore(level)
    if level <= 20 then
        return 1.12 + 1.72 * ((level - 1) / 19) ^ 0.82
    end
    return 2.84 - 1.12 * ((level - 20) / 40) ^ 0.78
end

-- Flat health regen is strongest while health pools are small.
local function healthRegenScore(level)
    local t = (level - 1) / 59
    return 2.55 * (1 - 0.78 * t ^ 0.72)
end

-- MP5 ramps up once sustained grinding and multi-rank spells begin.
local function manaRegenScore(level, scale)
    local curve
    if level <= 24 then
        curve = lerp(1.55, 3.65, ((level - 1) / 23) ^ 0.75)
    else
        curve = lerp(3.65, 3.05, (level - 24) / 36)
    end
    return curve * (scale or 1)
end

-- Mob armor divisor (400 + 85 * level) grows with level, reducing score per armor point.
local function armorScore(level, scale)
    return lerp(0.046, 0.020, (level - 1) / 59) * (scale or 1)
end

-- Agility per 1% physical crit increases with level (~4-6 at lv1 to ~20-29 at lv60).
local function agilityCritShare(level, lv1PerCrit, lv60PerCrit)
    return physicalPercentScore(level) / lerp(lv1PerCrit, lv60PerCrit, (level - 1) / 59)
end

local function newModel(class, spec, kind, level)
    return {
        Class = class,
        Spec = spec,
        Kind = kind,
        Level = level,
        ITEM_MOD_STRENGTH_SHORT = 0,
        ITEM_MOD_AGILITY_SHORT = 0,
        ITEM_MOD_INTELLECT_SHORT = 0,
        ITEM_MOD_STAMINA_SHORT = 0,
        ITEM_MOD_SPIRIT_SHORT = 0,
        ITEM_MOD_HEALTH_REGEN_SHORT = round(healthRegenScore(level)),
        ITEM_MOD_MANA_REGENERATION_SHORT = 0,
        RESISTANCE0_NAME = round(armorScore(level, 1)),
        ITEM_MOD_ATTACK_POWER_SHORT = 0,
        ITEM_MOD_RANGED_ATTACK_POWER_SHORT = 0,
        ITEM_MOD_FERAL_ATTACK_POWER_SHORT = 0,
        ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 0,
        ITEM_MOD_DAMAGE_PER_SECOND_SHORT_OH = 0,
        ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = 0,
        ITEM_MOD_CR_SPEED_SHORT_2H = 0,
        ITEM_MOD_CR_SPEED_SHORT_MH = 0,
        ITEM_MOD_CR_SPEED_SHORT_OH = 0,
        ITEM_MOD_CR_SPEED_SHORT_RANGED = 0,
        ITEM_MOD_SPELL_POWER_SHORT = 0,
        ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 0,
        ITEM_MOD_SPELL_HEALING_DONE_SHORT = 0,
        ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT = 0,
        ITEM_MOD_FIRE_DAMAGE_DONE_SHORT = 0,
        ITEM_MOD_FROST_DAMAGE_DONE_SHORT = 0,
        ITEM_MOD_NATURE_DAMAGE_DONE_SHORT = 0,
        ITEM_MOD_SHADOW_DAMAGE_DONE_SHORT = 0,
        ITEM_MOD_HOLY_DAMAGE_DONE_SHORT = 0,
        ITEM_MOD_SPELL_PENETRATION_SHORT = 0,
        ITEM_MOD_HIT_RATING_SHORT = 0,
        ITEM_MOD_HIT_MELEE_RATING_SHORT = 0,
        ITEM_MOD_HIT_RANGED_RATING_SHORT = 0,
        ITEM_MOD_HIT_SPELL_RATING_SHORT = 0,
        ITEM_MOD_CRIT_RATING_SHORT = 0,
        ITEM_MOD_CRIT_MELEE_RATING_SHORT = 0,
        ITEM_MOD_CRIT_RANGED_RATING_SHORT = 0,
        ITEM_MOD_CRIT_SPELL_RATING_SHORT = 0,
        ITEM_MOD_HASTE_RATING_SHORT = 0,
        ITEM_MOD_HASTE_MELEE_RATING_SHORT = 0,
        ITEM_MOD_HASTE_RANGED_RATING_SHORT = 0,
        ITEM_MOD_HASTE_SPELL_RATING_SHORT = 0,
        ITEM_MOD_EXPERTISE_RATING_SHORT = 0,
        ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT = 0,
        ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 0.20,
        ITEM_MOD_DODGE_RATING_SHORT = 1.0,
        ITEM_MOD_PARRY_RATING_SHORT = 0,
        ITEM_MOD_BLOCK_RATING_SHORT = 0,
        ITEM_MOD_BLOCK_VALUE_SHORT = 0,
    }
end

local function setPhysicalSecondaries(m, hitScore, critScore, hasteScore, expertiseScore, arpScore)
    local h, c, s = round(hitScore), round(critScore), round(hasteScore)
    m.ITEM_MOD_HIT_RATING_SHORT = h
    m.ITEM_MOD_HIT_MELEE_RATING_SHORT = h
    m.ITEM_MOD_HIT_RANGED_RATING_SHORT = h
    m.ITEM_MOD_CRIT_RATING_SHORT = c
    m.ITEM_MOD_CRIT_MELEE_RATING_SHORT = c
    m.ITEM_MOD_CRIT_RANGED_RATING_SHORT = c
    m.ITEM_MOD_HASTE_RATING_SHORT = s
    m.ITEM_MOD_HASTE_MELEE_RATING_SHORT = s
    m.ITEM_MOD_HASTE_RANGED_RATING_SHORT = s
    local exp = expertiseScore ~= nil and expertiseScore or (m.Kind == "Melee" and hitScore * 1.15 or 0)
    local arp = arpScore ~= nil and arpScore or (hitScore * 0.45)
    m.ITEM_MOD_EXPERTISE_RATING_SHORT = round(exp)
    m.ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT = round(arp)
end

local function setSpellSecondaries(m, hitScore, critScore, hasteScore, piercingScore)
    local h, c, s = round(hitScore), round(critScore), round(hasteScore)
    m.ITEM_MOD_HIT_RATING_SHORT = h
    m.ITEM_MOD_HIT_SPELL_RATING_SHORT = h
    m.ITEM_MOD_CRIT_RATING_SHORT = c
    m.ITEM_MOD_CRIT_SPELL_RATING_SHORT = c
    m.ITEM_MOD_HASTE_RATING_SHORT = s
    m.ITEM_MOD_HASTE_SPELL_RATING_SHORT = s
    -- Forever's Spell Piercing pushes target resistance below 0 into Spell Vulnerability.
    -- Weighted conservatively (~0.11x 1%-damage baseline) given 1.60.1 scaling quirks.
    local pierce = piercingScore ~= nil and piercingScore or (critScore * 0.11)
    m.ITEM_MOD_SPELL_PENETRATION_SHORT = round(pierce)
end

local function setSpellPower(m, sp, schools, healing)
    local power = round(sp)
    m.ITEM_MOD_SPELL_POWER_SHORT = power
    m.ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = power
    m.ITEM_MOD_SPELL_HEALING_DONE_SHORT = round(healing or 0)
    for _, school in ipairs(schools) do
        m["ITEM_MOD_" .. school .. "_DAMAGE_DONE_SHORT"] = power
    end
end

local builders = {
    DRUID = {
        order = {"Balance", "Feral Cat", "Feral Bear"},
        specs = {
            -- Balance Druid (Forever): Eclipse alternating Wrath/Starfire, Moonkin Form,
            -- Nature's Reach (+4% Spell Hit), Omen of Clarity, Heart of the Wild (+10% Int).
            -- MythicSim 60 EP (SP=1): Hit 11.1, Haste 9.4, Crit 9.94, Arcane 0.61, Nature 0.39.
            ["Balance"] = function(level)
                local t = (level - 1) / 59
                local m = newModel("Druid", "Balance", "Spell", level)
                local sp = round(lerp(0.88, 1.05, t))
                local pct = magePercentScore(level)
                local arcaneShare = level < 20 and 0.45 or lerp(0.45, 0.61, (level - 20) / 40)
                local natureShare = level < 20 and 0.62 or lerp(0.62, 0.39, (level - 20) / 40)
                local hitMult = level >= 55 and lerp(0.68, 0.96, (level - 55) / 5) or lerp(0.48, 0.68, (level - 1) / 54)
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.76, 0.28, t))
                m.ITEM_MOD_STAMINA_SHORT = round(lerp(0.62, 0.48, t))
                m.ITEM_MOD_SPIRIT_SHORT = round(level <= 22 and lerp(0.66, 0.72, (level - 1) / 21) or lerp(0.72, 0.12, (level - 22) / 38))
                m.ITEM_MOD_AGILITY_SHORT = round(lerp(0.16, 0.04, t))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(level <= 24 and lerp(0.85, 0.95, (level - 1) / 23) or lerp(0.95, 0.18, (level - 24) / 36))
                m.ITEM_MOD_SPELL_POWER_SHORT = sp
                m.ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = sp
                m.ITEM_MOD_SPELL_HEALING_DONE_SHORT = 0.10
                m.ITEM_MOD_ARCANE_DAMAGE_DONE_SHORT = round(sp * arcaneShare)
                m.ITEM_MOD_NATURE_DAMAGE_DONE_SHORT = round(sp * natureShare)
                setSpellSecondaries(m, pct * hitMult, pct * lerp(0.68, 0.84, t), pct * lerp(0.62, 0.80, t), pct * 0.11)
                return m
            end,
            -- Feral Cat Druid (Forever): Weapon DPS scales directly in Cat/Bear forms
            -- (normalized 1.0s Cat swing, so weapon speed is ignored).
            -- MythicSim 60 EP (AP=1): Agi 2.78 > Str 2.50 > Crit 30.3 / Hit 22.0 / Exp 21.7 > Haste 10.8.
            ["Feral Cat"] = function(level)
                local t = (level - 1) / 59
                if level < 10 then
                    -- Pre-Bear Form: hybrid Wrath + staff melee.
                    local m = newModel("Druid", "Feral Cat", "Spell", level)
                    local sp = round(lerp(0.80, 0.88, (level - 1) / 8))
                    local pct = magePercentScore(level)
                    m.ITEM_MOD_STRENGTH_SHORT = 0.45
                    m.ITEM_MOD_AGILITY_SHORT = 0.35
                    m.ITEM_MOD_INTELLECT_SHORT = 0.85
                    m.ITEM_MOD_STAMINA_SHORT = 0.70
                    m.ITEM_MOD_SPIRIT_SHORT = 0.82
                    m.ITEM_MOD_ATTACK_POWER_SHORT = 0.25
                    m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 2.5
                    m.ITEM_MOD_MANA_REGENERATION_SHORT = round(lerp(0.85, 0.95, (level - 1) / 8))
                    setSpellPower(m, sp, {"ARCANE", "NATURE"}, 0.10)
                    setSpellSecondaries(m, pct * 0.55, pct * 0.65, pct * 0.55, pct * 0.11)
                    return m
                end
                local m = newModel("Druid", "Feral Cat", "Melee", level)
                local pct = physicalPercentScore(level)
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.0
                m.ITEM_MOD_FERAL_ATTACK_POWER_SHORT = 1.0
                if level < 20 then
                    -- Bear Form (10-19) before Cat unlocks at 20: Weapon DPS scales, Str > Agi.
                    local tb = (level - 10) / 9
                    m.ITEM_MOD_STRENGTH_SHORT = 2.05
                    m.ITEM_MOD_AGILITY_SHORT = round(lerp(1.05, 1.55, tb))
                    m.ITEM_MOD_STAMINA_SHORT = 1.15
                    m.ITEM_MOD_INTELLECT_SHORT = 0.50
                    m.ITEM_MOD_SPIRIT_SHORT = 0.55
                    m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 10.5
                    m.RESISTANCE0_NAME = round(armorScore(level, 1.80))
                    m.ITEM_MOD_DODGE_RATING_SHORT = round(pct * 0.45)
                    m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round(pct * 0.06)
                    setPhysicalSecondaries(m, pct * 1.12, pct * 1.15, pct * 0.82, pct * 1.40, pct * 0.35)
                    return m
                end
                local tc = (level - 20) / 40
                local hitMult = level >= 55 and lerp(1.45, 1.98, (level - 55) / 5) or lerp(1.12, 1.45, (level - 20) / 35)
                local expMult = level >= 55 and lerp(1.42, 1.95, (level - 55) / 5) or lerp(1.10, 1.42, (level - 20) / 35)
                m.ITEM_MOD_AGILITY_SHORT = round(lerp(2.15, 2.78, tc))
                m.ITEM_MOD_STRENGTH_SHORT = round(lerp(2.05, 2.50, tc))
                m.ITEM_MOD_STAMINA_SHORT = round(lerp(0.90, 0.72, tc))
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.52, 0.24, tc))
                m.ITEM_MOD_SPIRIT_SHORT = round(lerp(0.55, 0.14, tc))
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = round(lerp(11.5, 13.0, tc))
                m.RESISTANCE0_NAME = round(armorScore(level, 1.25))
                m.ITEM_MOD_DODGE_RATING_SHORT = round(pct * 0.25)
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round(pct * 0.03)
                setPhysicalSecondaries(m, pct * hitMult, pct * lerp(1.30, 2.75, tc), pct * lerp(0.75, 0.98, tc), pct * expMult, pct * 0.33)
                return m
            end,
            -- Feral Bear Druid (Forever Tank): Weapon DPS scales (normalized 2.5s Bear swing),
            -- Thick Hide converts Defense to Armor, Natural Reaction grants Rage on Dodge,
            -- Heart of the Wild +20% Stam, Primal Fury +5 Rage on crit.
            -- MythicSim 60 EP (AP=1): Exp #1 > Hit > Str > Crit > Agi > Haste (plus Armor/Stam/Def/Dodge).
            ["Feral Bear"] = function(level)
                if level < 10 then
                    local m = newModel("Druid", "Feral Bear", "Spell", level)
                    local sp = round(lerp(0.80, 0.88, (level - 1) / 8))
                    local pct = magePercentScore(level)
                    m.ITEM_MOD_STRENGTH_SHORT = 0.45
                    m.ITEM_MOD_AGILITY_SHORT = 0.35
                    m.ITEM_MOD_INTELLECT_SHORT = 0.85
                    m.ITEM_MOD_STAMINA_SHORT = 0.80
                    m.ITEM_MOD_SPIRIT_SHORT = 0.82
                    m.ITEM_MOD_ATTACK_POWER_SHORT = 0.25
                    m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 2.5
                    m.ITEM_MOD_MANA_REGENERATION_SHORT = round(lerp(0.85, 0.95, (level - 1) / 8))
                    setSpellPower(m, sp, {"ARCANE", "NATURE"}, 0.10)
                    setSpellSecondaries(m, pct * 0.55, pct * 0.65, pct * 0.55, pct * 0.11)
                    return m
                end
                local tb = (level - 10) / 50
                local m = newModel("Druid", "Feral Bear", "Melee", level)
                local pct = physicalPercentScore(level)
                local armor = round(armorScore(level, lerp(2.05, 2.40, tb)))
                local dodge = round(pct * (level >= 25 and 0.78 or 0.52))
                local critImmunity = pct * (level >= 50 and lerp(0.55, 0.95, (level - 50) / 10) or 0.35)
                local defCritShare = round(0.04 * critImmunity)
                local thickHideShare = round(lerp(0.18, 0.42, tb))
                local defAvoidShare = round(0.04 * (dodge + dodge * 0.92))
                local hitMult = level >= 55 and lerp(1.60, 2.45, (level - 55) / 5) or lerp(1.20, 1.60, (level - 10) / 45)
                local expMult = level >= 55 and lerp(2.40, 3.50, (level - 55) / 5) or lerp(1.95, 2.40, (level - 10) / 45)
                m.ITEM_MOD_STRENGTH_SHORT = round(lerp(2.05, 2.22, tb))
                m.ITEM_MOD_AGILITY_SHORT = round(lerp(1.25, 1.32, tb) + dodge / lerp(5.0, 20, tb) + 2 * armor * 1.4)
                m.ITEM_MOD_STAMINA_SHORT = round(lerp(1.62, 2.15, tb))
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.45, 0.18, tb))
                m.ITEM_MOD_SPIRIT_SHORT = round(lerp(0.45, 0.10, tb))
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.0
                m.ITEM_MOD_FERAL_ATTACK_POWER_SHORT = 1.0
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = round(lerp(10.5, 11.8, tb))
                m.RESISTANCE0_NAME = armor
                m.ITEM_MOD_DODGE_RATING_SHORT = dodge
                m.ITEM_MOD_PARRY_RATING_SHORT = 0
                m.ITEM_MOD_BLOCK_RATING_SHORT = 0
                m.ITEM_MOD_BLOCK_VALUE_SHORT = 0
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round(defAvoidShare + defCritShare + thickHideShare)
                m._defCritShare = defCritShare
                m._thickHideShare = thickHideShare
                setPhysicalSecondaries(m, pct * hitMult, pct * lerp(1.25, 2.22, tb), pct * lerp(0.75, 0.98, tb), pct * expMult, pct * 0.38)
                return m
            end,
        },
    },
    HUNTER = {
        order = {"Beast Mastery", "Marksmanship", "Survival", "Survival Melee"},
        specs = {
            -- Beast Mastery Hunter (Forever): Full pet scaling (AP/Crit/Hit), Summon Hawk (lv 25),
            -- Bestial Wrath (lv 40), Frenzy. Universal AP applies to ranged + melee.
            ["Beast Mastery"] = function(level)
                local t = (level - 1) / 59
                local m = newModel("Hunter", "Beast Mastery", "Ranged", level)
                local pct = physicalPercentScore(level)
                local hitMult = level >= 55 and lerp(1.65, 3.05, (level - 55) / 5) or lerp(1.05, 1.65, (level - 1) / 54)
                m.ITEM_MOD_AGILITY_SHORT = round(lerp(2.25, 3.15, t))
                m.ITEM_MOD_STRENGTH_SHORT = 0.25
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.85, 1.65, t))
                m.ITEM_MOD_STAMINA_SHORT = 0.75
                m.ITEM_MOD_SPIRIT_SHORT = round(level <= 24 and lerp(0.85, 1.05, (level - 1) / 23) or lerp(1.05, 0.30, (level - 24) / 36))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(level <= 24 and lerp(1.30, 1.85, (level - 1) / 23) or lerp(1.85, 1.05, (level - 24) / 36))
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.05
                m.ITEM_MOD_RANGED_ATTACK_POWER_SHORT = 1.00
                -- Melee weapons act as stat sticks with minor finish/weave utility.
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 1.5
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_OH = 0.75
                m.ITEM_MOD_CR_SPEED_SHORT_2H = 0.2
                m.ITEM_MOD_CR_SPEED_SHORT_MH = 0.1
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = 14.5
                m.ITEM_MOD_CR_SPEED_SHORT_RANGED = 2.4
                m.ITEM_MOD_DODGE_RATING_SHORT = round(pct * 0.18)
                m.ITEM_MOD_PARRY_RATING_SHORT = round(pct * 0.20)
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round(pct * 0.02)
                setPhysicalSecondaries(m, pct * hitMult, pct * lerp(1.25, 3.45, t), pct * lerp(0.95, 1.45, t), 0, pct * 0.34)
                return m
            end,
            -- Marksmanship Hunter (Forever): Turret / Lone Wolf, Careful Aim (Int -> RAP),
            -- Mortal Shots, Sniper Shot, Trueshot Aura.
            -- MythicSim 60 EP (RAP=1): Hit 33.8, Crit 35.3, Haste 22.1, Agi 2.94, Int 1.15, ArP 4.1.
            ["Marksmanship"] = function(level)
                local t = (level - 1) / 59
                local m = newModel("Hunter", "Marksmanship", "Ranged", level)
                local pct = physicalPercentScore(level)
                local hitMult = level >= 55 and lerp(1.75, 3.06, (level - 55) / 5) or lerp(1.10, 1.75, (level - 1) / 54)
                m.ITEM_MOD_AGILITY_SHORT = round(lerp(2.25, 2.94, t))
                m.ITEM_MOD_STRENGTH_SHORT = 0
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.82, 1.15, t))
                m.ITEM_MOD_STAMINA_SHORT = 0.70
                m.ITEM_MOD_SPIRIT_SHORT = round(level <= 24 and lerp(0.80, 0.95, (level - 1) / 23) or lerp(0.95, 0.22, (level - 24) / 36))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(level <= 24 and lerp(1.25, 1.75, (level - 1) / 23) or lerp(1.75, 0.75, (level - 24) / 36))
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.00
                m.ITEM_MOD_RANGED_ATTACK_POWER_SHORT = 1.00
                -- Pure ranged turret: melee weapons are strictly stat sticks.
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 0.5
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_OH = 0.25
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = 16.0
                m.ITEM_MOD_CR_SPEED_SHORT_RANGED = 3.2
                m.ITEM_MOD_DODGE_RATING_SHORT = round(pct * 0.14)
                m.ITEM_MOD_PARRY_RATING_SHORT = round(pct * 0.16)
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round(pct * 0.02)
                setPhysicalSecondaries(m, pct * hitMult, pct * lerp(1.30, 3.20, t), pct * lerp(1.05, 2.00, t), 0, pct * 0.37)
                return m
            end,
            -- Survival Hunter (Forever Weave): Ranged + Melee weaving (Raptor Strike, Mongoose Bite,
            -- Strider Kick, Clever Traps), Lightning Reflexes (+15% Agi), Surefooted (+3% Hit).
            -- MythicSim 60 Weave EP: Agi > MP5 > Crit ~ Expertise ~ Int > Haste > Str.
            ["Survival"] = function(level)
                local t = (level - 1) / 59
                local m = newModel("Hunter", "Survival", "Ranged", level)
                local pct = physicalPercentScore(level)
                local lightningReflexes = level >= 30 and lerp(1.0, 1.15, (level - 30) / 30) or 1.0
                local hitMult = level >= 55 and lerp(1.30, 2.15, (level - 55) / 5) or lerp(0.95, 1.30, (level - 1) / 54)
                local expMult = level >= 55 and lerp(1.40, 2.20, (level - 55) / 5) or lerp(0.90, 1.40, (level - 1) / 54)
                m.ITEM_MOD_AGILITY_SHORT = round(lerp(2.20, 2.75, t) * lightningReflexes)
                m.ITEM_MOD_STRENGTH_SHORT = 0.68
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.90, 2.25, t))
                m.ITEM_MOD_STAMINA_SHORT = 0.82
                m.ITEM_MOD_SPIRIT_SHORT = round(lerp(0.85, 0.50, t))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(lerp(1.40, 2.70, t))
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.00
                m.ITEM_MOD_RANGED_ATTACK_POWER_SHORT = 0.62
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 7.5
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_OH = 3.8
                m.ITEM_MOD_CR_SPEED_SHORT_2H = 2.4
                m.ITEM_MOD_CR_SPEED_SHORT_MH = 1.6
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = 11.5
                m.ITEM_MOD_CR_SPEED_SHORT_RANGED = 2.2
                m.ITEM_MOD_DODGE_RATING_SHORT = round(pct * 0.24)
                m.ITEM_MOD_PARRY_RATING_SHORT = round(pct * 0.30)
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round(pct * 0.03)
                setPhysicalSecondaries(m, pct * hitMult, pct * lerp(1.30, 3.15, t), pct * lerp(0.95, 1.46, t), pct * expMult, pct * 0.40)
                return m
            end,
            -- Survival Melee Hunter (Forever 7/10/34 Brawler): Full melee with Predator's Edge,
            -- Lacerating Strikes, Raptor Strike, Mongoose Bite, Lightning Reflexes.
            -- MythicSim 60 Melee EP: Expertise #1 (2.13) > Crit (1.06) > Agi (1.00) > Haste (0.83) > Hit (0.79) > Int > Str.
            ["Survival Melee"] = function(level)
                local t = (level - 1) / 59
                local m = newModel("Hunter", "Survival Melee", "Melee", level)
                local pct = physicalPercentScore(level)
                local lightningReflexes = level >= 30 and lerp(1.0, 1.15, (level - 30) / 30) or 1.0
                local hitMult = level >= 55 and lerp(1.25, 1.80, (level - 55) / 5) or lerp(0.95, 1.25, (level - 1) / 54)
                local expMult = level >= 55 and lerp(2.20, 4.40, (level - 55) / 5) or lerp(1.50, 2.20, (level - 1) / 54)
                m.ITEM_MOD_AGILITY_SHORT = round(lerp(2.05, 2.22, t) * lightningReflexes)
                m.ITEM_MOD_STRENGTH_SHORT = 1.09
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.80, 1.35, t))
                m.ITEM_MOD_STAMINA_SHORT = 0.90
                m.ITEM_MOD_SPIRIT_SHORT = round(lerp(0.65, 0.20, t))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(lerp(1.10, 0.45, t))
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.00
                m.ITEM_MOD_RANGED_ATTACK_POWER_SHORT = 0.09
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 14.5
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_OH = 8.5
                m.ITEM_MOD_CR_SPEED_SHORT_2H = 3.2
                m.ITEM_MOD_CR_SPEED_SHORT_MH = 2.8
                m.ITEM_MOD_CR_SPEED_SHORT_OH = -0.6
                -- Ranged weapon acts purely as a stat stick for full melee Survival.
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = 1.0
                m.ITEM_MOD_DODGE_RATING_SHORT = round(pct * 0.26)
                m.ITEM_MOD_PARRY_RATING_SHORT = round(pct * 0.34)
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round(pct * 0.03)
                setPhysicalSecondaries(m, pct * hitMult, pct * lerp(1.45, 3.35, t), pct * lerp(1.05, 1.90, t), pct * expMult, pct * 0.42)
                return m
            end,
        },
    },
    MAGE = {
        order = {"Mage", "Arcane Mage", "Fire Mage", "Frost Mage"},
        specs = {
            -- Unspecialized / early-level / tied Mage: balanced across all 3 schools.
            ["Mage"] = function(level)
                local t = (level - 1) / 59
                local m = newModel("Mage", nil, "Spell", level)
                local sp = round(lerp(0.86, 1.05, t))
                local pct = magePercentScore(level)
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.82, 0.65, t))
                m.ITEM_MOD_STAMINA_SHORT = round(lerp(0.65, 0.54, t))
                m.ITEM_MOD_SPIRIT_SHORT = round(level <= 24 and lerp(0.68, 0.72, (level - 1) / 23) or lerp(0.72, 0.42, (level - 24) / 36))
                m.ITEM_MOD_AGILITY_SHORT = round(lerp(0.14, 0.04, t))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(level <= 24 and lerp(0.92, 1.10, (level - 1) / 23) or lerp(1.10, 0.55, (level - 24) / 36))
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = round(mageWandScore(level))
                setSpellPower(m, sp, {"ARCANE", "FIRE", "FROST"}, 0)
                setSpellSecondaries(m, pct * lerp(0.52, 0.95, t), pct * lerp(0.80, 0.94, t), pct * lerp(0.62, 0.58, t), pct * 0.11)
                return m
            end,
            -- Arcane Mage (Forever): Arcane Blast, Arcane Mind, Arcane Meditation,
            -- Missile Barrage, Arcane Resilience. Highest Intellect & Spirit scaling.
            ["Arcane Mage"] = function(level)
                local t = (level - 1) / 59
                local m = newModel("Mage", "Arcane Mage", "Spell", level)
                local sp = round(lerp(0.86, 1.05, t))
                local pct = magePercentScore(level)
                local hitMult = level >= 55 and lerp(1.00, 1.58, (level - 55) / 5) or lerp(0.55, 0.95, (level - 1) / 54)
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.82, 0.92, t))
                m.ITEM_MOD_STAMINA_SHORT = round(lerp(0.62, 0.50, t))
                m.ITEM_MOD_SPIRIT_SHORT = round(level <= 30 and lerp(0.68, 0.84, (level - 1) / 29) or lerp(0.84, 0.64, (level - 30) / 30))
                m.ITEM_MOD_AGILITY_SHORT = round(lerp(0.14, 0.04, t))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(level <= 30 and lerp(0.95, 1.25, (level - 1) / 29) or lerp(1.25, 0.68, (level - 30) / 30))
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = round(mageWandScore(level))
                setSpellPower(m, sp, {"ARCANE"}, 0)
                setSpellSecondaries(m, pct * hitMult, pct * lerp(0.78, 1.01, t), pct * lerp(0.55, 0.48, t), pct * 0.11)
                return m
            end,
            -- Fire Mage (Forever): Ignite, Critical Mass, Heating Up, Combustion.
            -- Highest Crit weight; low Haste and Spirit relative to Spell Power & Crit.
            ["Fire Mage"] = function(level)
                local t = (level - 1) / 59
                local m = newModel("Mage", "Fire Mage", "Spell", level)
                local sp = round(lerp(0.86, 1.05, t))
                local pct = magePercentScore(level)
                local hitMult = level >= 55 and lerp(0.92, 1.40, (level - 55) / 5) or lerp(0.52, 0.88, (level - 1) / 54)
                local hasteMult = level <= 45 and lerp(0.52, 0.36, (level - 1) / 44) or lerp(0.36, 0.12, (level - 45) / 15)
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.80, 0.46, t))
                m.ITEM_MOD_STAMINA_SHORT = round(lerp(0.62, 0.50, t))
                m.ITEM_MOD_SPIRIT_SHORT = round(level <= 20 and lerp(0.68, 0.60, (level - 1) / 19) or lerp(0.60, 0.28, (level - 20) / 40))
                m.ITEM_MOD_AGILITY_SHORT = round(lerp(0.14, 0.04, t))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(level <= 24 and lerp(0.90, 1.05, (level - 1) / 23) or lerp(1.05, 0.46, (level - 24) / 36))
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = round(mageWandScore(level))
                setSpellPower(m, sp, {"FIRE"}, 0)
                setSpellSecondaries(m, pct * hitMult, pct * lerp(0.85, 1.04, t), pct * hasteMult, pct * 0.11)
                return m
            end,
            -- Frost Mage (Forever): Ice Shards, Precision, Ice Lance, Shatter, Fingers of Frost.
            -- Highest Haste & Stamina; lower Hit while leveling (Precision covers quest mobs).
            ["Frost Mage"] = function(level)
                local t = (level - 1) / 59
                local m = newModel("Mage", "Frost Mage", "Spell", level)
                local sp = round(lerp(0.86, 1.05, t))
                local pct = magePercentScore(level)
                local hitMult
                if level < 20 then
                    hitMult = 0.50
                elseif level >= 55 then
                    hitMult = lerp(0.32, 0.52, (level - 55) / 5)
                else
                    hitMult = 0.28
                end
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.82, 0.52, t))
                m.ITEM_MOD_STAMINA_SHORT = round(lerp(0.68, 0.58, t))
                m.ITEM_MOD_SPIRIT_SHORT = round(level <= 20 and lerp(0.68, 0.58, (level - 1) / 19) or lerp(0.58, 0.26, (level - 20) / 40))
                m.ITEM_MOD_AGILITY_SHORT = round(lerp(0.14, 0.04, t))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(level <= 24 and lerp(0.90, 1.05, (level - 1) / 23) or lerp(1.05, 0.48, (level - 24) / 36))
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = round(mageWandScore(level))
                setSpellPower(m, sp, {"FROST"}, 0)
                setSpellSecondaries(m, pct * hitMult, pct * lerp(0.75, 0.80, t), pct * lerp(0.70, 0.81, t), pct * 0.11)
                return m
            end,
        },
    },
    PALADIN = {
        order = {"Protection", "Retribution"},
        specs = {
            ["Protection"] = function(level)
                local t = (level - 1) / 58
                local m = newModel("Paladin", "Protection", "Melee", level)
                local pct = physicalPercentScore(level)
                m.ITEM_MOD_STRENGTH_SHORT = round(lerp(2.00, 2.15, t))
                m.ITEM_MOD_AGILITY_SHORT = round(agilityCritShare(level, 5.0, 22) * 0.65 + 0.55)
                m.ITEM_MOD_STAMINA_SHORT = round(lerp(1.20, 1.42, t))
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.68, 0.85, t))
                m.ITEM_MOD_SPIRIT_SHORT = round(lerp(0.65, 0.38, t))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(manaRegenScore(level, 0.90))
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.0
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 9.5
                m.ITEM_MOD_CR_SPEED_SHORT_MH = 0.5
                m.RESISTANCE0_NAME = round(armorScore(level, 2.15))
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 0.42
                m.ITEM_MOD_DODGE_RATING_SHORT = 2.7
                m.ITEM_MOD_PARRY_RATING_SHORT = 3.5
                m.ITEM_MOD_BLOCK_RATING_SHORT = round(lerp(2.6, 3.8, t))
                m.ITEM_MOD_BLOCK_VALUE_SHORT = round(lerp(0.22, 0.44, t))
                setSpellPower(m, lerp(0.25, 0.58, t), {"HOLY"}, 0.10)
                setPhysicalSecondaries(m, pct * 1.15, pct * 1.05, pct * 0.95)
                m.ITEM_MOD_HIT_SPELL_RATING_SHORT = round(pct * 0.35)
                return m
            end,
            ["Retribution"] = function(level)
                local t = (level - 1) / 58
                local m = newModel("Paladin", "Retribution", "Melee", level)
                local pct = physicalPercentScore(level)
                m.ITEM_MOD_STRENGTH_SHORT = round(lerp(2.02, 2.20, t))
                m.ITEM_MOD_AGILITY_SHORT = round(agilityCritShare(level, 5.0, 22) * 0.95 + 0.25)
                m.ITEM_MOD_STAMINA_SHORT = 0.90
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.55, 0.65, t))
                m.ITEM_MOD_SPIRIT_SHORT = round(lerp(0.70, 0.45, t))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(manaRegenScore(level, 0.92))
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.0
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 14.0
                m.ITEM_MOD_CR_SPEED_SHORT_2H = 3.6
                m.ITEM_MOD_CR_SPEED_SHORT_MH = 1.8
                m.ITEM_MOD_DODGE_RATING_SHORT = 1.8
                m.ITEM_MOD_PARRY_RATING_SHORT = 2.6
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 0.25
                setSpellPower(m, lerp(0.18, 0.34, t), {"HOLY"}, 0.10)
                setPhysicalSecondaries(m, pct * 1.20, pct * 1.35, pct * 1.18)
                return m
            end,
        },
    },
    PRIEST = {
        order = {"Discipline", "Shadow"},
        specs = {
            ["Discipline"] = function(level)
                local t = (level - 1) / 58
                local m = newModel("Priest", "Discipline", "Spell", level)
                local sp = casterSpellPowerScore(level) * 0.86
                local pct = spellPercentScore(level)
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.88, 0.98, t))
                m.ITEM_MOD_STAMINA_SHORT = 0.78
                m.ITEM_MOD_SPIRIT_SHORT = round(level <= 30 and lerp(1.05, 1.58, (level - 1) / 29) or lerp(1.58, 1.18, (level - 30) / 29))
                m.ITEM_MOD_AGILITY_SHORT = round(lerp(0.18, 0.06, t))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(manaRegenScore(level, 0.95))
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = round(lerp(2.35, 1.00, t ^ 0.8))
                setSpellPower(m, sp, {"HOLY"}, 0.15)
                setSpellSecondaries(m, pct * 0.32, pct * 0.38, pct * 0.35)
                return m
            end,
            ["Shadow"] = function(level)
                local t = (level - 1) / 58
                local m = newModel("Priest", "Shadow", "Spell", level)
                local shadowScale = level >= 40 and 1.14 or lerp(1.00, 1.10, (level - 1) / 39)
                local sp = casterSpellPowerScore(level) * shadowScale
                local pct = spellPercentScore(level)
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.86, 0.96, t))
                m.ITEM_MOD_STAMINA_SHORT = 0.80
                m.ITEM_MOD_SPIRIT_SHORT = round(level <= 30 and lerp(1.05, 1.55, (level - 1) / 29) or lerp(1.55, 1.12, (level - 30) / 29))
                m.ITEM_MOD_AGILITY_SHORT = round(lerp(0.18, 0.06, t))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(manaRegenScore(level, 1.02))
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = round(lerp(2.05, 0.85, t ^ 0.8))
                setSpellPower(m, sp, {"SHADOW"}, 0.08)
                setSpellSecondaries(m, pct * 0.42, pct * 0.34, pct * 0.38)
                return m
            end,
        },
    },
    ROGUE = {
        order = {"Combat"},
        specs = {
            ["Combat"] = function(level)
                local t = (level - 1) / 58
                local m = newModel("Rogue", "Combat", "Melee", level)
                local pct = physicalPercentScore(level)
                m.ITEM_MOD_STRENGTH_SHORT = 1.0
                m.ITEM_MOD_AGILITY_SHORT = round(1.0 + agilityCritShare(level, 5.0, 29) * 0.92 + 0.30)
                m.ITEM_MOD_STAMINA_SHORT = 0.85
                m.ITEM_MOD_SPIRIT_SHORT = round(lerp(0.35, 0.08, t ^ 0.7))
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.0
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 14.0
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_OH = round(level >= 20 and 7.6 or 7.0)
                m.ITEM_MOD_CR_SPEED_SHORT_MH = 3.0
                m.ITEM_MOD_CR_SPEED_SHORT_OH = -0.4
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = 1.2
                m.ITEM_MOD_DODGE_RATING_SHORT = 2.0
                m.ITEM_MOD_PARRY_RATING_SHORT = 3.2
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 0.25
                setPhysicalSecondaries(m, pct * 1.12, pct * 0.94, pct * 0.86)
                return m
            end,
        },
    },
    SHAMAN = {
        order = {"Elemental", "Enhancement"},
        specs = {
            ["Elemental"] = function(level)
                local t = (level - 1) / 58
                local m = newModel("Shaman", "Elemental", "Spell", level)
                local sp = casterSpellPowerScore(level)
                local pct = spellPercentScore(level)
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.90, 1.02, t))
                m.ITEM_MOD_STAMINA_SHORT = 0.85
                m.ITEM_MOD_SPIRIT_SHORT = round(lerp(0.85, 0.62, t))
                m.ITEM_MOD_AGILITY_SHORT = round(lerp(0.20, 0.08, t))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(manaRegenScore(level, 1.05))
                m.RESISTANCE0_NAME = round(armorScore(level, 1.25))
                m.ITEM_MOD_BLOCK_RATING_SHORT = 0.8
                m.ITEM_MOD_BLOCK_VALUE_SHORT = 0.06
                setSpellPower(m, sp, {"NATURE"}, 0.12)
                setSpellSecondaries(m, pct * 0.95, pct * 1.00, pct * 0.96)
                return m
            end,
            ["Enhancement"] = function(level)
                local t = (level - 1) / 58
                local m = newModel("Shaman", "Enhancement", "Melee", level)
                local pct = physicalPercentScore(level)
                m.ITEM_MOD_STRENGTH_SHORT = 2.0
                m.ITEM_MOD_AGILITY_SHORT = round(agilityCritShare(level, 5.0, 22) * 1.02 + 0.30)
                m.ITEM_MOD_STAMINA_SHORT = 0.95
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.62, 0.72, t))
                m.ITEM_MOD_SPIRIT_SHORT = round(lerp(0.72, 0.48, t))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(manaRegenScore(level, 1.00))
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.0
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 14.0
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_OH = 7.5
                m.ITEM_MOD_CR_SPEED_SHORT_2H = 3.5
                m.ITEM_MOD_CR_SPEED_SHORT_MH = 2.8
                m.ITEM_MOD_CR_SPEED_SHORT_OH = 0.6
                m.ITEM_MOD_DODGE_RATING_SHORT = 2.4
                m.ITEM_MOD_PARRY_RATING_SHORT = 2.8
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 0.30
                setSpellPower(m, lerp(0.38, 0.58, t), {"NATURE", "FIRE", "FROST"}, 0.10)
                setPhysicalSecondaries(m, pct * 1.25, pct * 1.20, pct * 1.02)
                return m
            end,
        },
    },
    WARLOCK = {
        order = {"Warlock", "Shadow Warlock", "Fire Warlock"},
        specs = (function()
            local function buildWarlock(spec, schools)
                return function(level)
                    local t = (level - 1) / 58
                    local m = newModel("Warlock", spec, "Spell", level)
                    local sp = casterSpellPowerScore(level)
                    local pct = spellPercentScore(level)
                    -- Life Tap converts health directly into mana while leveling.
                    m.ITEM_MOD_STAMINA_SHORT = round(lerp(0.84, 0.96, t))
                    m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.84, 0.88, t))
                    m.ITEM_MOD_SPIRIT_SHORT = round(lerp(0.88, 0.68, t))
                    m.ITEM_MOD_AGILITY_SHORT = round(lerp(0.18, 0.06, t))
                    m.ITEM_MOD_HEALTH_REGEN_SHORT = round(healthRegenScore(level) * 1.20)
                    m.ITEM_MOD_MANA_REGENERATION_SHORT = round(manaRegenScore(level, 1.00))
                    m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = round(lerp(1.80, 0.80, t ^ 0.85))
                    setSpellPower(m, sp, schools, 0)
                    setSpellSecondaries(m, pct * 0.38, pct * 0.34, pct * 0.34)
                    return m
                end
            end
            return {
                ["Warlock"] = buildWarlock(nil, {"FIRE", "SHADOW"}),
                ["Shadow Warlock"] = buildWarlock("Shadow Warlock", {"SHADOW"}),
                ["Fire Warlock"] = buildWarlock("Fire Warlock", {"FIRE"}),
            }
        end)(),
    },
    WARRIOR = {
        order = {"Arms/Fury", "Protection"},
        specs = {
            ["Arms/Fury"] = function(level)
                local t = (level - 1) / 59
                local m = newModel("Warrior", "Arms/Fury", "Melee", level)
                local pct = physicalPercentScore(level)
                m.ITEM_MOD_STRENGTH_SHORT = 2.0
                m.ITEM_MOD_AGILITY_SHORT = round(agilityCritShare(level, 4.8, 21) * 1.05 + 0.25)
                m.ITEM_MOD_STAMINA_SHORT = round(lerp(0.95, 1.10, t))
                m.ITEM_MOD_SPIRIT_SHORT = round(lerp(0.38, 0.08, t ^ 0.7))
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.0
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 14.0
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_OH = 7.0
                m.ITEM_MOD_CR_SPEED_SHORT_2H = 3.8
                m.ITEM_MOD_CR_SPEED_SHORT_MH = 2.5
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = 1.2
                m.ITEM_MOD_DODGE_RATING_SHORT = round(pct * 0.28)
                m.ITEM_MOD_PARRY_RATING_SHORT = round(pct * 0.36)
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round(pct * 0.04)
                setPhysicalSecondaries(m, pct * 1.12, pct * 1.22, pct * 1.02, pct * lerp(1.30, 1.55, t), pct * 0.70)
                return m
            end,
            -- Protection Warrior (Forever): Shield Spec (+5 Rage/block, lv 10-14),
            -- AP-scaling Revenge (lv 14), 2-charge Shield Block (lv 16), Master of
            -- Defense (+5 Rage/dodge or parry, lv 20-21), Bastion (lv 35-39),
            -- buffed Shield Slam (lv 40, 1:1 BV), 15 HP/Stam, Expertise #1 threat stat.
            ["Protection"] = function(level)
                local t = (level - 1) / 59
                local m = newModel("Warrior", "Protection", "Melee", level)
                local pct = physicalPercentScore(level)
                local armor = round(armorScore(level, level >= 35 and 1.30 or 1.48))
                local block = round(pct * (level >= 14 and 0.65 or 0.45))
                local dodge = round(pct * (level >= 20 and 0.62 or 0.42))
                local parry = round(pct * (level >= 20 and 0.78 or 0.55))
                local critImmunity = pct * (level >= 50 and lerp(0.55, 0.95, (level - 50) / 10) or 0.35)
                local defCritShare = round(0.04 * critImmunity)
                local defAvoidShare = round(0.04 * (dodge + parry + block + dodge * 0.92))
                local bvPre = round(lerp(0.28, 0.50, clamp((level - 1) / 38, 0, 1)))
                local bvPost = round(lerp(1.28, 1.68, clamp((level - 40) / 20, 0, 1)))
                local critMult = level >= 40 and lerp(1.32, 1.65, (level - 40) / 20) or lerp(1.05, 1.28, (level - 1) / 39)
                local hitMult = level >= 55 and lerp(1.22, 1.48, (level - 55) / 5) or lerp(1.12, 1.22, (level - 1) / 54)
                local expMult = level >= 55 and lerp(2.25, 2.85, (level - 55) / 5) or lerp(1.95, 2.25, (level - 1) / 54)
                m.ITEM_MOD_STRENGTH_SHORT = level >= 40 and round(lerp(2.08, 2.18, (level - 40) / 20)) or 2.05
                m.ITEM_MOD_AGILITY_SHORT = round(agilityCritShare(level, 4.8, 21) * critMult + dodge / lerp(4.8, 20, t) + 2 * armor)
                m.ITEM_MOD_STAMINA_SHORT = round(lerp(1.42, 1.85, t))
                m.ITEM_MOD_SPIRIT_SHORT = round(lerp(0.32, 0.06, t ^ 0.7))
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.0
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = round(lerp(11.5, 9.0, clamp((level - 14) / 46, 0, 1)))
                m.ITEM_MOD_CR_SPEED_SHORT_MH = round(lerp(0.6, 2.2, t))
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = 0.8
                m.RESISTANCE0_NAME = armor
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = round(defAvoidShare + defCritShare)
                m.ITEM_MOD_DODGE_RATING_SHORT = dodge
                m.ITEM_MOD_PARRY_RATING_SHORT = parry
                m.ITEM_MOD_BLOCK_RATING_SHORT = block
                m.ITEM_MOD_BLOCK_VALUE_SHORT = level >= 40 and bvPost or bvPre
                m._bvPre = bvPre
                m._bvPost = bvPost
                m._defCritShare = defCritShare
                setPhysicalSecondaries(m, pct * hitMult, pct * critMult, pct * 0.82, pct * expMult, pct * 0.65)
                return m
            end,
        },
    },
}

local cache = {}

function UF.levelProfiles(class, level)
    local entry = builders[class]
    if not entry or type(level) ~= "number" or level < 1 or level > MAX_PROFILE_LEVEL then return {} end
    local names = {}
    for i, name in ipairs(entry.order) do names[i] = name end
    return names
end

function UF.levelModel(class, level, name)
    local entry = builders[class]
    if not entry or not name or type(level) ~= "number" or level < 1 or level > MAX_PROFILE_LEVEL then return end
    local build = entry.specs[name]
    if not build then return end
    level = math.floor(level)
    cache[class] = cache[class] or {}
    cache[class][name] = cache[class][name] or {}
    local model = cache[class][name][level]
    if not model then
        model = build(level)
        cache[class][name][level] = model
    end
    return model
end
