-- Leveling stat models for WoW Forever (levels 1-59).
-- Derived from Classic/Forever combat mechanics; licensed under MIT.
local _, UF = ...

local MAX_LEVELING_LEVEL = 59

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

-- Below level 20, low-rank spells incur WoW's sub-20 spell coefficient penalty.
-- Above level 20, base spell damage grows faster than 1 flat Spell Power.
local function casterSpellPowerScore(level)
    if level <= 20 then
        return 1.12 + 1.72 * ((level - 1) / 19) ^ 0.82
    end
    return 2.84 - 1.12 * ((level - 20) / 39) ^ 0.78
end

-- Flat health regen is strongest while health pools are small.
local function healthRegenScore(level)
    local t = (level - 1) / 58
    return 2.55 * (1 - 0.78 * t ^ 0.72)
end

-- MP5 ramps up once sustained grinding and multi-rank spells begin.
local function manaRegenScore(level, scale)
    local curve
    if level <= 24 then
        curve = lerp(1.55, 3.65, ((level - 1) / 23) ^ 0.75)
    else
        curve = lerp(3.65, 3.05, (level - 24) / 35)
    end
    return curve * (scale or 1)
end

-- Mob armor divisor (400 + 85 * level) grows with level, reducing score per armor point.
local function armorScore(level, scale)
    return lerp(0.046, 0.020, (level - 1) / 58) * (scale or 1)
end

-- Agility per 1% physical crit increases with level (~4-6 at lv1 to ~20-29 at lv60).
local function agilityCritShare(level, lv1PerCrit, lv59PerCrit)
    return physicalPercentScore(level) / lerp(lv1PerCrit, lv59PerCrit, (level - 1) / 58)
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
        ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 0.20,
        ITEM_MOD_DODGE_RATING_SHORT = 1.0,
        ITEM_MOD_PARRY_RATING_SHORT = 0,
        ITEM_MOD_BLOCK_RATING_SHORT = 0,
        ITEM_MOD_BLOCK_VALUE_SHORT = 0,
    }
end

local function setPhysicalSecondaries(m, hitScore, critScore, hasteScore)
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
end

local function setSpellSecondaries(m, hitScore, critScore, hasteScore)
    local h, c, s = round(hitScore), round(critScore), round(hasteScore)
    m.ITEM_MOD_HIT_RATING_SHORT = h
    m.ITEM_MOD_HIT_SPELL_RATING_SHORT = h
    m.ITEM_MOD_CRIT_RATING_SHORT = c
    m.ITEM_MOD_CRIT_SPELL_RATING_SHORT = c
    m.ITEM_MOD_HASTE_RATING_SHORT = s
    m.ITEM_MOD_HASTE_SPELL_RATING_SHORT = s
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
        order = {"Balance", "Feral Combat"},
        specs = {
            ["Balance"] = function(level)
                local t = (level - 1) / 58
                local m = newModel("Druid", "Balance", "Spell", level)
                local sp = casterSpellPowerScore(level) * 1.05
                local pct = spellPercentScore(level)
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.82, 0.76, t))
                m.ITEM_MOD_STAMINA_SHORT = round(lerp(0.75, 0.80, t))
                m.ITEM_MOD_SPIRIT_SHORT = round(level <= 22 and lerp(0.72, 0.96, (level - 1) / 21) or lerp(0.96, 0.56, (level - 22) / 37))
                m.ITEM_MOD_AGILITY_SHORT = round(lerp(0.22, 0.08, t))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(manaRegenScore(level, 0.92))
                setSpellPower(m, sp, {"ARCANE", "NATURE"}, 0.12)
                setSpellSecondaries(m, pct * 0.68, pct * 0.92, pct * 0.85)
                return m
            end,
            ["Feral Combat"] = function(level)
                local t = (level - 1) / 58
                if level < 10 then
                    -- Pre-Bear Form: hybrid Wrath + staff melee.
                    local m = newModel("Druid", "Feral Combat", "Spell", level)
                    local sp = casterSpellPowerScore(level) * 0.85
                    local pct = spellPercentScore(level)
                    m.ITEM_MOD_STRENGTH_SHORT = 0.45
                    m.ITEM_MOD_AGILITY_SHORT = 0.35
                    m.ITEM_MOD_INTELLECT_SHORT = 0.95
                    m.ITEM_MOD_STAMINA_SHORT = 0.75
                    m.ITEM_MOD_SPIRIT_SHORT = 0.95
                    m.ITEM_MOD_ATTACK_POWER_SHORT = 0.25
                    m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 2.5
                    m.ITEM_MOD_MANA_REGENERATION_SHORT = round(manaRegenScore(level, 0.85))
                    setSpellPower(m, sp, {"ARCANE", "NATURE"}, 0.10)
                    setSpellSecondaries(m, pct * 0.65, pct * 0.75, pct * 0.65)
                    return m
                end
                local m = newModel("Druid", "Feral Combat", "Melee", level)
                local pct = physicalPercentScore(level)
                -- Bear/Cat paws do not use weapon DPS or weapon speed.
                local heartOfTheWild = level >= 30 and lerp(1.0, 1.12, (level - 30) / 29) or 1.0
                m.ITEM_MOD_STRENGTH_SHORT = round(2.0 * heartOfTheWild)
                if level < 20 then
                    -- Bear Form (10-19): Agility grants crit, dodge and armor, not AP.
                    m.ITEM_MOD_AGILITY_SHORT = round(lerp(0.85, 1.35, (level - 10) / 9))
                    m.ITEM_MOD_STAMINA_SHORT = 1.00
                else
                    -- Cat Form (20+): 1 Agi = 1 AP + high crit + dodge.
                    m.ITEM_MOD_AGILITY_SHORT = round(lerp(1.85, 2.28, (level - 20) / 39))
                    m.ITEM_MOD_STAMINA_SHORT = 0.82
                end
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.55, 0.72, t))
                m.ITEM_MOD_SPIRIT_SHORT = round(lerp(0.75, 0.65, t))
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.0
                m.RESISTANCE0_NAME = round(armorScore(level, 1.45))
                m.ITEM_MOD_DODGE_RATING_SHORT = 2.0
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 0.25
                setPhysicalSecondaries(m, pct * 1.05, pct * 0.96, pct * 0.86)
                return m
            end,
        },
    },
    HUNTER = {
        order = {"Beast Mastery/Marksmanship", "Survival"},
        specs = {
            ["Beast Mastery/Marksmanship"] = function(level)
                local t = (level - 1) / 58
                local m = newModel("Hunter", "Beast Mastery/Marksmanship", "Ranged", level)
                local pct = physicalPercentScore(level)
                m.ITEM_MOD_AGILITY_SHORT = round(2.0 + agilityCritShare(level, 6.5, 48) * 0.85 + 0.15)
                m.ITEM_MOD_STRENGTH_SHORT = 0.15
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.58, 1.15, t ^ 1.2))
                m.ITEM_MOD_STAMINA_SHORT = 0.75
                m.ITEM_MOD_SPIRIT_SHORT = round(level <= 24 and lerp(0.95, 1.30, (level - 1) / 23) or lerp(1.30, 0.72, (level - 24) / 35))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(manaRegenScore(level, 1.0))
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.0
                m.ITEM_MOD_RANGED_ATTACK_POWER_SHORT = 1.0
                -- Melee weapons act primarily as stat sticks, with occasional melee finishes.
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 2.0
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_OH = 1.0
                m.ITEM_MOD_CR_SPEED_SHORT_2H = 0.4
                m.ITEM_MOD_CR_SPEED_SHORT_MH = 0.2
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = 14.0
                m.ITEM_MOD_CR_SPEED_SHORT_RANGED = 2.0
                m.ITEM_MOD_DODGE_RATING_SHORT = 1.6
                m.ITEM_MOD_PARRY_RATING_SHORT = 1.8
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 0.22
                setPhysicalSecondaries(m, pct * 0.92, pct * 0.96, pct * 0.88)
                return m
            end,
            ["Survival"] = function(level)
                local t = (level - 1) / 58
                local m = newModel("Hunter", "Survival", "Ranged", level)
                local pct = physicalPercentScore(level)
                local lightningReflexes = level >= 30 and lerp(1.0, 1.15, (level - 30) / 29) or 1.0
                m.ITEM_MOD_AGILITY_SHORT = round((1.85 + agilityCritShare(level, 6.5, 48) * 0.90 + 0.20) * lightningReflexes)
                m.ITEM_MOD_STRENGTH_SHORT = 0.55
                m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.58, 1.05, t ^ 1.2))
                m.ITEM_MOD_STAMINA_SHORT = 0.85
                m.ITEM_MOD_SPIRIT_SHORT = round(lerp(0.95, 0.68, t))
                m.ITEM_MOD_MANA_REGENERATION_SHORT = round(manaRegenScore(level, 0.95))
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.0
                m.ITEM_MOD_RANGED_ATTACK_POWER_SHORT = 0.88
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 5.5
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_OH = 2.75
                m.ITEM_MOD_CR_SPEED_SHORT_2H = 1.5
                m.ITEM_MOD_CR_SPEED_SHORT_MH = 1.0
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = 12.5
                m.ITEM_MOD_CR_SPEED_SHORT_RANGED = 1.8
                m.ITEM_MOD_DODGE_RATING_SHORT = 2.2
                m.ITEM_MOD_PARRY_RATING_SHORT = 2.8
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 0.25
                setPhysicalSecondaries(m, pct * 1.02, pct * 1.00, pct * 0.90)
                return m
            end,
        },
    },
    MAGE = {
        order = {"Mage", "Arcane Mage", "Fire Mage", "Frost Mage"},
        specs = (function()
            local function buildMage(spec, schools)
                return function(level)
                    local t = (level - 1) / 58
                    local m = newModel("Mage", spec, "Spell", level)
                    local sp = casterSpellPowerScore(level)
                    local pct = spellPercentScore(level)
                    m.ITEM_MOD_INTELLECT_SHORT = round(lerp(0.92, 1.02, math.sin(math.min(1, t * 1.4) * math.pi * 0.5)))
                    m.ITEM_MOD_STAMINA_SHORT = 0.76
                    m.ITEM_MOD_SPIRIT_SHORT = round(level <= 32 and lerp(0.76, 1.52, (level - 1) / 31) or lerp(1.52, 1.12, (level - 32) / 27))
                    m.ITEM_MOD_AGILITY_SHORT = round(lerp(0.18, 0.06, t))
                    m.ITEM_MOD_MANA_REGENERATION_SHORT = round(manaRegenScore(level, 1.05))
                    m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = round(lerp(1.75, 0.85, t ^ 0.85))
                    setSpellPower(m, sp, schools, 0)
                    setSpellSecondaries(m, pct * 0.58, pct * 0.96, pct * 0.96)
                    return m
                end
            end
            return {
                ["Mage"] = buildMage(nil, {"ARCANE", "FIRE", "FROST"}),
                ["Arcane Mage"] = buildMage("Arcane Mage", {"ARCANE"}),
                ["Fire Mage"] = buildMage("Fire Mage", {"FIRE"}),
                ["Frost Mage"] = buildMage("Frost Mage", {"FROST"}),
            }
        end)(),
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
                local t = (level - 1) / 58
                local m = newModel("Warrior", "Arms/Fury", "Melee", level)
                local pct = physicalPercentScore(level)
                m.ITEM_MOD_STRENGTH_SHORT = 2.0
                m.ITEM_MOD_AGILITY_SHORT = round(agilityCritShare(level, 4.8, 21) * 1.05 + 0.25)
                m.ITEM_MOD_STAMINA_SHORT = 0.95
                m.ITEM_MOD_SPIRIT_SHORT = round(lerp(0.38, 0.08, t ^ 0.7))
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.0
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 14.0
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_OH = 7.0
                m.ITEM_MOD_CR_SPEED_SHORT_2H = 3.8
                m.ITEM_MOD_CR_SPEED_SHORT_MH = 2.5
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = 1.2
                m.ITEM_MOD_DODGE_RATING_SHORT = 2.0
                m.ITEM_MOD_PARRY_RATING_SHORT = 3.0
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 0.30
                setPhysicalSecondaries(m, pct * 1.08, pct * 1.18, pct * 1.02)
                return m
            end,
            ["Protection"] = function(level)
                local t = (level - 1) / 58
                local m = newModel("Warrior", "Protection", "Melee", level)
                local pct = physicalPercentScore(level)
                m.ITEM_MOD_STRENGTH_SHORT = 2.05
                m.ITEM_MOD_AGILITY_SHORT = round(agilityCritShare(level, 4.8, 21) * 0.85 + 0.55)
                m.ITEM_MOD_STAMINA_SHORT = round(lerp(1.22, 1.45, t))
                m.ITEM_MOD_SPIRIT_SHORT = round(lerp(0.35, 0.08, t ^ 0.7))
                m.ITEM_MOD_ATTACK_POWER_SHORT = 1.0
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 11.5
                m.ITEM_MOD_CR_SPEED_SHORT_MH = 0.5
                m.ITEM_MOD_DAMAGE_PER_SECOND_SHORT_RANGED = 1.0
                m.RESISTANCE0_NAME = round(armorScore(level, 2.20))
                m.ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 0.42
                m.ITEM_MOD_DODGE_RATING_SHORT = 2.7
                m.ITEM_MOD_PARRY_RATING_SHORT = 3.8
                m.ITEM_MOD_BLOCK_RATING_SHORT = round(lerp(2.4, 3.4, t))
                m.ITEM_MOD_BLOCK_VALUE_SHORT = round(lerp(0.22, 0.45, t))
                setPhysicalSecondaries(m, pct * 1.08, pct * 0.98, pct * 0.88)
                return m
            end,
        },
    },
}

local cache = {}

function UF.levelProfiles(class, level)
    local entry = builders[class]
    if not entry or type(level) ~= "number" or level < 1 or level > MAX_LEVELING_LEVEL then return {} end
    local names = {}
    for i, name in ipairs(entry.order) do names[i] = name end
    return names
end

function UF.levelModel(class, level, name)
    local entry = builders[class]
    if not entry or not name or type(level) ~= "number" or level < 1 or level > MAX_LEVELING_LEVEL then return end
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
