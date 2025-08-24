---@class EpochOverrides
local EpochOverrides = QuestieLoader:CreateModule("EpochOverrides")

---@type QuestieDB
local QuestieDB = QuestieLoader:ImportModule("QuestieDB")

-- Helpers to map pfDB structures to Questie overrides
local QK = QuestieDB.questKeys
local NK = QuestieDB.npcKeys
local OK = QuestieDB.objectKeys
---@type QuestieCorrections
local QuestieCorrections = QuestieLoader:ImportModule("QuestieCorrections")

local function mapRaceMask(mask)
    -- pfDB/Ascension often uses 77 for Alliance, 178 for Horde; Questie accepts same Classic masks
    return mask
end

local function mapClassMask(mask)
    return mask
end

local function levelRangeToMinMax(lvl)
    if type(lvl) == "string" then
        local a,b = lvl:match("^(%d+)%-(%d+)$")
        if a and b then return tonumber(a), tonumber(b) end
    end
    if type(lvl) == "number" then
        return lvl, lvl
    end
    return nil, nil
end

local function add(tbl, id, data)
    if not tbl[id] then tbl[id] = data; return end
    for k,v in pairs(data) do tbl[id][k] = v end
end

local function ensureLocaleName(id, name)
    if not name or name == "" then return end
    add(QuestieDB.npcDataOverrides, id, { [NK.name] = name })
end

local function convertPfCoordsToSpawns(coords)
    -- pfDB coords: array of {x, y, mapId, radius?}
    -- Questie spawns: {[zoneID] = { {x,y}, ... }} where zoneID == mapId for 3.3.5 world maps
    local spawns = {}
    if type(coords) ~= "table" then return nil end
    for _, c in pairs(coords) do
        local x, y, map = c[1], c[2], c[3]
        -- Apply known Epoch coordinate offsets (mirrors importepoch/patchtable.lua)
        if map == 139 then -- Eastern Plaguelands
            x = x + -5.3; y = y + -4.9
        elseif map == 1519 then -- Stormwind City
            x = x + 6.8; y = y + 10.1
        end
        if map and x and y then
            spawns[map] = spawns[map] or {}
            table.insert(spawns[map], {x, y})
        end
    end
    return next(spawns) and spawns or nil
end

local function importNPCs()
    if not pfDB or not pfDB.units or not pfDB.units["data-epoch"] then return end
    for id, data in pairs(pfDB.units["data-epoch"]) do
        if data ~= "_" then
            local minL, maxL = levelRangeToMinMax(data.lvl)
            local npc = {}
            if minL then npc[NK.minLevel] = minL end
            if maxL then npc[NK.maxLevel] = maxL end
            if data.fac == "A" or data.fac == "H" then
                npc[NK.friendlyToFaction] = data.fac
            end
            local spawns = convertPfCoordsToSpawns(data.coords)
            if spawns then npc[NK.spawns] = spawns end
            if next(npc) then add(QuestieDB.npcDataOverrides, id, npc) end
        end
    end
    -- Localized NPC names
    if pfDB.units["enUS-epoch"] then
        for id, name in pairs(pfDB.units["enUS-epoch"]) do
            ensureLocaleName(id, name)
        end
    end
end

local function mapQuestObjectives(obj)
    if type(obj) ~= "table" then return nil end
    local objectives = {}
    -- Items
    if obj.I then
        objectives[3] = {}
        for _, itemId in ipairs(obj.I) do
            table.insert(objectives[3], { itemId })
        end
    end
    -- Creatures
    if obj.U then
        objectives[1] = {}
        for _, npcId in ipairs(obj.U) do
            table.insert(objectives[1], { npcId })
        end
    end
    -- Objects
    if obj.O then
        objectives[2] = {}
        for _, objId in ipairs(obj.O) do
            table.insert(objectives[2], { objId })
        end
    end
    if objectives[1] or objectives[2] or objectives[3] then
        return objectives
    end
    return nil
end

local function mapQuestGivers(startOrEnd)
    if type(startOrEnd) ~= "table" then return nil end
    local out = {}
    if startOrEnd.U then out[1] = startOrEnd.U end
    if startOrEnd.O then out[2] = startOrEnd.O end
    if startOrEnd.I then out[3] = startOrEnd.I end
    return next(out) and out or nil
end

local function importQuestItemReq()
    local reqs = {}
    if pfDB["quests-itemreq"] and pfDB["quests-itemreq"]["data-epoch"] then
        for qid, items in pairs(pfDB["quests-itemreq"]["data-epoch"]) do
            local list = {}
            for itemId, _ in pairs(items) do
                if type(itemId) == "number" and itemId > 0 then -- ignore pfQuest synthetic negative IDs
                    table.insert(list, itemId)
                end
            end
            if #list > 0 then reqs[qid] = list end
        end
    end
    return reqs
end

local function importQuests()
    if not pfDB or not pfDB.quests or not pfDB.quests["data-epoch"] then return end
    local locale = pfDB.quests["enUS-epoch"] or {}
    local requiredItemReq = importQuestItemReq()
    for qid, q in pairs(pfDB.quests["data-epoch"]) do
        if q == "_" then
            -- Effectively hide removed quests by making them unavailable for all player levels
            add(QuestieDB.questDataOverrides, qid, { [QK.requiredMaxLevel] = 0 })
        else
            local ov = {}
            local loc = locale[qid]
            if loc and loc.T then ov[QK.name] = loc.T end
            if loc and loc.O then ov[QK.objectivesText] = { loc.O } end
            -- Starts/Ends
            if q["start"] then ov[QK.startedBy] = mapQuestGivers(q["start"]) end
            if q["end"] then ov[QK.finishedBy] = mapQuestGivers(q["end"]) end
            -- Levels
            if q.min then ov[QK.requiredLevel] = q.min end
            if q.lvl then ov[QK.questLevel] = q.lvl end
            -- Race/Class
            if q.race then ov[QK.requiredRaces] = mapRaceMask(q.race) end
            if q.class then ov[QK.requiredClasses] = mapClassMask(q.class) end
            -- Skill
            if q.skill then ov[QK.requiredSkill] = { q.skill, 1 } end
            -- Chain
            if q.pre then ov[QK.preQuestSingle] = q.pre end
            if q.next then ov[QK.nextQuestInChain] = type(q.next) == "table" and q.next[1] or q.next end
            -- Objectives
            if q.obj then ov[QK.objectives] = mapQuestObjectives(q.obj) end
            -- Source items (if any) & required source items
            if requiredItemReq[qid] then ov[QK.requiredSourceItems] = requiredItemReq[qid] end

            if next(ov) then add(QuestieDB.questDataOverrides, qid, ov) end
        end
    end
end

local function importObjects()
    if not pfDB or not pfDB.objects or not pfDB.objects["data-epoch"] then return end
    for id, data in pairs(pfDB.objects["data-epoch"]) do
        if data ~= "_" then
            local spawns = convertPfCoordsToSpawns(data.coords)
            if spawns then
                add(QuestieDB.objectDataOverrides, id, { [OK.spawns] = spawns })
            end
        end
    end
    -- Localized names if present
    if pfDB.objects["enUS-epoch"] then
        for id, name in pairs(pfDB.objects["enUS-epoch"]) do
            if name and name ~= "" then
                add(QuestieDB.objectDataOverrides, id, { [OK.name] = name })
            end
        end
    end
end

function EpochOverrides:Load()
    if not pfDB then return end
    importNPCs()
    importObjects()
    importQuests()
end

return EpochOverrides
