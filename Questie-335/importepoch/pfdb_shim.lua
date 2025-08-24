-- Minimal pfDB shim so Epoch data files can populate tables without pfQuest
if not pfDB then
    pfDB = {}
end

local function ensureNode(key)
    if not pfDB[key] then
        pfDB[key] = {}
    end
    return pfDB[key]
end

-- Core containers used by Epoch data files
ensureNode("items")
ensureNode("quests")
ensureNode("objects")
ensureNode("units")
ensureNode("zones")
ensureNode("professions")
ensureNode("areatrigger")
ensureNode("refloot")

-- Locale containers used by Epoch enUS files
pfDB.locales = pfDB.locales or { enUS = true }
