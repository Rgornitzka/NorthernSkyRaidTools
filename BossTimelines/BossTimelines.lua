local _, NSI = ... -- Internal namespace

--[[
    Boss Timeline Data

    Structure:
    NSI.BossTimelines[encounterID] = {
        difficulty = string,        -- (optional) "Mythic", "Heroic", "Normal", "LFR"
        duration = number,          -- Total fight duration in seconds
        phases = {
            [phaseNum] = {
                start = number,     -- Default phase start time in seconds
                name = string,      -- (optional) Phase display name
                color = {r, g, b},  -- (optional) RGB color for phase (0-1 range)
            },
        },
        abilities = {
            {
                name = string,          -- Ability name
                spellID = number,       -- WoW spell ID for icon lookup
                category = string,      -- Comma-separated keywords (see below)
                phase = number,         -- Phase number (1, 2, 3, etc.)
                times = {number, ...},  -- Array of cast times (seconds from phase start)
                duration = number,      -- Ability duration in seconds (0 if instant)
            },
        },
    }

    Category Keywords (comma-separated, e.g. "raid damage, debuffs"):
    - raid damage / damage: Raid-wide damage requiring healing cooldowns
    - tankbuster / tank: Tank-specific mechanics (busters, swaps)
    - frontal: Frontal cone attacks (often combined with tankbuster)
    - movement: Positioning/movement mechanics
    - soak / group soak: Soak mechanics requiring assignments
    - debuffs: Debuff application mechanics
    - healing absorb: Healing absorption effects
    - knock: Knockback mechanics
    - event: Special event or intermission
    - intermission: Phase transition abilities
]]

-- Initialize the BossTimelines table
NSI.BossTimelines = NSI.BossTimelines or {}

-- Category colors for timeline display
-- Maps category keywords to colors (supports compound categories like "raid damage, debuffs")
NSI.BossTimelineColors = {
    -- Raid Damage categories
    ["raid damage"] = {0.71, 0.33, 0.32},   -- #B65552 Red
    ["raid aoe"] = {0.71, 0.33, 0.32},      -- #B65552 Red
    ["raid dot"] = {0.76, 0.79, 0.29},      -- #c2ca49 Yellow
    ["damage"] = {0.71, 0.33, 0.32},        -- #B65552 (fallback)
    ["singletarget"] = {1.00, 0.45, 0.45},  -- #ff7373 Light Red

    -- Soak categories
    ["raid soak"] = {0.75, 0.34, 0.00},     -- #bf5700 Orange
    ["group soak"] = {0.88, 0.47, 0.19},    -- #e07830 Light Orange
    ["soak"] = {0.50, 0.00, 0.50},          -- #800080 Purple

    -- Debuff categories
    ["raid debuff"] = {0.61, 0.35, 0.71},   -- #9b59b6 Light Purple
    ["healing absorb"] = {0.91, 0.30, 0.24},-- #e74c3c Bright Red
    ["debuffs"] = {0.50, 0.00, 0.50},       -- #800080 Purple
    ["debuff"] = {0.50, 0.00, 0.50},        -- #800080 Purple

    -- Tank categories
    ["tank debuff"] = {0.43, 0.47, 0.74},   -- #6e78bd Deep Blue
    ["tankbuster"] = {0.43, 0.60, 0.74},    -- #6e98bd Medium Blue
    ["tank"] = {0.43, 0.60, 0.74},          -- #6e98bd (fallback)

    -- Movement categories (Green shades)
    ["movement"] = {0.42, 0.66, 0.31},      -- #6aa84f Dark Green
    ["frontal"] = {0.46, 0.74, 0.37},       -- #75bc5f Light Green
    ["knock"] = {0.00, 0.40, 0.00},         -- #006600 Forest Green
    ["spread"] = {0.10, 0.74, 0.61},        -- #1abc9c Teal

    -- Utility categories
    ["dispel"] = {0.00, 0.48, 1.00},        -- #007bff Blue
    ["interrupt"] = {0.00, 0.75, 1.00},     -- #00bfff Light Sky Blue
    ["cc"] = {1.00, 1.00, 1.00},            -- #FFFFFF White

    -- Buff/Amp categories
    ["damage buff"] = {1.00, 0.84, 0.00},   -- #FFD700 Gold
    ["damage amp"] = {0.95, 0.77, 0.06},    -- #f1c40f Bright Gold

    -- Event/Phase categories
    ["add spawn"] = {1.00, 1.00, 1.00},     -- #FFFFFF White
    ["phase change"] = {1.00, 1.00, 1.00},  -- #FFFFFF White
    ["event"] = {1.00, 1.00, 1.00},         -- #FFFFFF White
    ["boss immune"] = {0.58, 0.65, 0.65},   -- #95a5a6 Gray
    ["intermission"] = {0.50, 0.55, 0.55},  -- #7f8c8d Dark Gray
}

-- Category sort priority (lower = higher priority)
NSI.BossTimelineCategoryOrder = {
    -- Damage first
    ["raid damage"] = 1,
    ["raid aoe"] = 1,
    ["raid dot"] = 1,
    ["damage"] = 1,
    ["healing absorb"] = 1,
    ["raid debuff"] = 1,
    -- Then soak
    ["raid soak"] = 2,
    ["group soak"] = 2,
    -- Individual damage
    ["soak"] = 2,
    ["singletarget"] = 2,
    -- Then tank
    ["tank debuff"] = 3,
    ["tankbuster"] = 3,
    ["tank"] = 3,
    ["frontal"] = 3,
    -- Then debuffs
    ["debuffs"] = 4,
    ["debuff"] = 4,
    -- Then movement
    ["movement"] = 5,
    ["knock"] = 5,
    ["spread"] = 5,
    -- Then utility
    ["dispel"] = 6,
    ["interrupt"] = 6,
    ["cc"] = 6,
    -- Then buffs/amps
    ["damage buff"] = 7,
    ["damage amp"] = 7,
    -- Then events/intermission
    ["add spawn"] = 8,
    ["phase change"] = 8,
    ["event"] = 8,
    ["boss immune"] = 8,
    ["intermission"] = 8,
}

-- Parse a compound category string and return color and sort order
-- e.g., "raid damage, debuffs" -> color for "raid damage", order 1
function NSI:ParseCategoryForDisplay(categoryStr)
    if not categoryStr or categoryStr == "" then
        return {0.7, 0.7, 0.7}, 99, "unknown" -- default gray
    end

    local color = nil
    local order = 99
    local primaryCategory = "unknown"

    -- Split by comma and check each keyword
    for keyword in categoryStr:gmatch("([^,]+)") do
        keyword = strtrim(keyword):lower()

        -- Check for color match (use first match found)
        if not color and self.BossTimelineColors[keyword] then
            color = self.BossTimelineColors[keyword]
            primaryCategory = keyword
        end

        -- Check for sort order (use lowest/highest priority found)
        local keywordOrder = self.BossTimelineCategoryOrder[keyword]
        if keywordOrder and keywordOrder < order then
            order = keywordOrder
            if not color then
                primaryCategory = keyword
            end
        end
    end

    return color or {0.7, 0.7, 0.7}, order, primaryCategory
end

-- Encounter name lookup
NSI.BossTimelineNames = {
    [3176] = "Imperator Averzian",
    [3177] = "Vorasius",
    [3178] = "Vaelgor & Ezzorak",
    [3179] = "Fallen King Salhadaar",
    [3180] = "Lightblinded Vanguard",
    [3181] = "Crown of the Cosmos",
    [3182] = "Belo'ren",
    [3183] = "Midnight Falls",
    [3306] = "Chimaerus",
}

--------------------------------------------------------------------------------
-- HELPER FUNCTIONS
--------------------------------------------------------------------------------

-- Get user-adjusted phase start time, or default if not set
function NSI:GetPhaseStart(encounterID, phaseNum)
    -- Phase 1 always starts at 0
    if phaseNum == 1 then return 0 end

    local timeline = self.BossTimelines[encounterID]
    if not timeline or not timeline.phases[phaseNum] then return 0 end

    -- Check for user adjustment
    if NSRT.PhaseTimings and NSRT.PhaseTimings[encounterID] and NSRT.PhaseTimings[encounterID][phaseNum] then
        return NSRT.PhaseTimings[encounterID][phaseNum]
    end

    return timeline.phases[phaseNum].start
end

-- Set user-adjusted phase start time
function NSI:SetPhaseStart(encounterID, phaseNum, time)
    -- Cannot adjust phase 1
    if phaseNum == 1 then return end

    if not NSRT.PhaseTimings then
        NSRT.PhaseTimings = {}
    end
    if not NSRT.PhaseTimings[encounterID] then
        NSRT.PhaseTimings[encounterID] = {}
    end

    NSRT.PhaseTimings[encounterID][phaseNum] = time
end

-- Reset phase timing to default
function NSI:ResetPhaseStart(encounterID, phaseNum)
    if NSRT.PhaseTimings and NSRT.PhaseTimings[encounterID] then
        NSRT.PhaseTimings[encounterID][phaseNum] = nil
    end
end

-- Get all abilities for an encounter with absolute times
function NSI:GetBossTimelineAbilities(encounterID)
    local timeline = self.BossTimelines[encounterID]
    if not timeline then return nil end

    local result = {}

    for i, ability in ipairs(timeline.abilities) do
        local phaseStart = self:GetPhaseStart(encounterID, ability.phase)
        local absoluteTimes = {}

        for _, time in ipairs(ability.times) do
            table.insert(absoluteTimes, phaseStart + time)
        end

        -- Parse compound category for color and sort order
        local color, sortOrder, primaryCategory = self:ParseCategoryForDisplay(ability.category)

        table.insert(result, {
            name = ability.name,
            spellID = ability.spellID,
            category = ability.category,           -- Keep original for tooltip display
            primaryCategory = primaryCategory,     -- Parsed primary category
            sortOrder = sortOrder,                 -- For sorting in timeline
            phase = ability.phase,
            times = absoluteTimes,
            duration = ability.duration,
            color = color,
        })
    end

    -- Build phases with adjusted times
    local phases = {}
    for phaseNum, phaseData in pairs(timeline.phases) do
        phases[phaseNum] = {
            name = phaseData.name,                                  -- May be nil
            start = self:GetPhaseStart(encounterID, phaseNum),
            color = phaseData.color,                                -- May be nil
        }
    end

    return result, timeline.duration, phases, timeline.difficulty
end

-- Get encounter name from ID
function NSI:GetEncounterName(encounterID)
    return self.BossTimelineNames[encounterID] or ("Encounter " .. encounterID)
end
