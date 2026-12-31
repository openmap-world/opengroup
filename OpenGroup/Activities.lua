-- Dungeons and the rest, straight from the game's Group Finder data (C_LFGList), so names
-- come out in the player's own language and every client agrees on the ids. A built-in list of
-- classic dungeons stands in when the client has no Group Finder data.
local A = {}
OpenGroup_Activities = A

local FALLBACK = {
	{ id = -1, name = "Dungeons", acts = {
		"Ragefire Chasm", "Wailing Caverns", "The Deadmines", "Shadowfang Keep", "Blackfathom Deeps",
		"The Stockade", "Gnomeregan", "Razorfen Kraul", "Scarlet Monastery", "Razorfen Downs",
		"Uldaman", "Zul'Farrak", "Maraudon", "Sunken Temple", "Blackrock Depths",
		"Lower Blackrock Spire", "Upper Blackrock Spire", "Dire Maul", "Scholomance", "Stratholme" } },
	{ id = -3, name = "Custom", acts = {} },
}

A.categories = nil   -- { { id, name, acts = { activityID... } } }
A.info = {}          -- [activityID] = { id, name, short, min, max, cat }

local function api() return C_LFGList and C_LFGList.GetAvailableCategories and C_LFGList.GetAvailableActivities end

local function infoFrom(aid, t, cid)
	return { id = aid, name = t.fullName, short = (t.shortName ~= "" and t.shortName) or t.fullName,
		min = t.minLevelSuggestion or t.minLevel or 0, max = t.maxLevelSuggestion or t.maxLevel or 0, cat = cid or t.categoryID,
		map = type(t.mapID) == "number" and OpenGroup_Activities.PLACES[t.mapID] and t.mapID or nil }
end

-- The game only has its Group Finder data once Blizzard's Group Finder has loaded, a moment after
-- login. Until then A.load hands out the built-in list (A.fallback) and tries again on later calls
-- and on the events at the bottom; A.onReload runs once the real list is in.
A.fallback = nil
local triedAt
local function now() return GetTime and GetTime() or 0 end

function A.load(force)
	if A.categories and not A.fallback then return A.categories end
	if A.categories and not force and triedAt and now() - triedAt < 2 then return A.categories end
	triedAt = now()
	local cats = {}
	local info = {}
	if api() then
		local ok, ids = pcall(C_LFGList.GetAvailableCategories)
		for _, cid in ipairs(ok and type(ids) == "table" and ids or {}) do
			local okI, ci = pcall(C_LFGList.GetLfgCategoryInfo, cid)
			local okA, acts = pcall(C_LFGList.GetAvailableActivities, cid)
			if okI and type(ci) == "table" and okA and type(acts) == "table" then
				local c = { id = cid, name = ci.name or ("Category " .. cid), acts = {} }
				for _, aid in ipairs(acts) do
					local okT, t = pcall(C_LFGList.GetActivityInfoTable, aid)
					if okT and type(t) == "table" and type(t.fullName) == "string" then
						info[aid] = infoFrom(aid, t, cid)
						c.acts[#c.acts + 1] = aid
					end
				end
				-- highest level first, as the game's own list orders them
				table.sort(c.acts, function(a, b)
					local x, y = info[a], info[b]
					if x.min ~= y.min then return x.min > y.min end
					if x.max ~= y.max then return x.max > y.max end
					return x.name < y.name
				end)
				-- a category with nothing in it yet (Forever has no raids open) is left out; Custom
				-- has no activities by design and stays
				if #c.acts > 0 or tostring(c.name):lower():find("custom") then cats[#cats + 1] = c end
			end
		end
	end
	local wasFallback = A.fallback
	if #cats == 0 then
		-- no Group Finder data (yet): the built-in list, negative ids that never go on the wire
		if A.categories then return A.categories end
		A.fallback = true
		local n = 0
		for _, fc in ipairs(FALLBACK) do
			local c = { id = fc.id, name = fc.name, acts = {}, fallback = true }
			for _, name in ipairs(fc.acts) do
				n = n - 1
				info[n] = { id = n, name = name, short = name, min = 0, max = 0, cat = fc.id }
				c.acts[#c.acts + 1] = n
			end
			cats[#cats + 1] = c
		end
	else
		A.fallback = nil
	end
	-- activities looked up one at a time (A.name) stay known
	for id, i in pairs(A.info) do if id > 0 and not info[id] then info[id] = i end end
	A.info = info
	-- warlock summons: our own category, no activities, always last
	cats[#cats + 1] = { id = OpenGroup_Proto.SUMMON_CAT, name = "Warlock Summons", acts = {}, summon = true }
	A.categories = cats
	if wasFallback and not A.fallback and A.onReload then pcall(A.onReload) end
	return cats
end

function A.category(id)
	for _, c in ipairs(A.load()) do if c.id == id then return c end end
end

-- Places people pay to be summoned to (typed suggestions for the warlock form; any text works)
A.SUMMON_SPOTS = {
	"Blackrock Mountain", "Dire Maul", "Stratholme", "Scholomance", "Zul'Gurub", "Molten Core",
	"Onyxia's Lair", "Blackwing Lair", "Ahn'Qiraj", "Naxxramas", "Winterspring", "Silithus",
	"Felwood", "Un'Goro Crater", "Eastern Plaguelands", "Western Plaguelands", "Burning Steppes",
	"Searing Gorge", "Azshara", "Feralas", "Tanaris", "Stranglethorn Vale", "Badlands", "Desolace",
	"Orgrimmar", "Undercity", "Thunder Bluff", "Stormwind City", "Ironforge", "Darnassus",
	"Booty Bay", "Gadgetzan", "Everlook", "Cenarion Hold",
}
function A.spots(text)
	text = (text or ""):lower()
	local out = {}
	local here = GetZoneText and GetZoneText() or nil
	if here and here ~= "" and (text == "" or here:lower():find(text, 1, true)) then out[#out + 1] = here end
	for _, s in ipairs(A.SUMMON_SPOTS) do
		if #out >= 8 then break end
		if s ~= here and (text == "" or s:lower():sub(1, #text) == text or s:lower():find(text, 1, true)) then out[#out + 1] = s end
	end
	return out
end

-- An activity's info, asking the game for one it didn't list for this character (another
-- player's listing can name any activity).
function A.get(id)
	local i = A.info[id]
	if i or type(id) ~= "number" or id <= 0 or not (C_LFGList and C_LFGList.GetActivityInfoTable) then return i end
	local ok, t = pcall(C_LFGList.GetActivityInfoTable, id)
	if ok and type(t) == "table" and type(t.fullName) == "string" and t.fullName ~= "" then
		i = infoFrom(id, t)
		A.info[id] = i
	end
	return i
end

function A.name(id) local i = A.get(id) return i and i.name end

-- "Blackrock Depths", "BRD", "black" all find Blackrock Depths. Initials count too.
local function initials(s)
	local out = ""
	for w in s:gmatch("[%w']+") do if w:lower() ~= "the" and w:lower() ~= "of" then out = out .. w:sub(1, 1) end end
	return out:lower()
end

-- Activities matching typed text, best first: prefix of the name, initials, then anywhere.
function A.search(text, catID, max)
	A.load()
	text = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	local scored = {}
	for id, i in pairs(A.info) do
		if not catID or i.cat == catID then
			local name = i.name:lower()
			local score
			if text == "" then score = 3
			elseif name:sub(1, #text) == text or i.short:lower():sub(1, #text) == text then score = 0
			elseif initials(i.name) == text or initials(i.name):sub(1, #text) == text then score = 1
			elseif name:find(text, 1, true) then score = 2 end
			if score then scored[#scored + 1] = { id = id, s = score, min = i.min, name = i.name } end
		end
	end
	table.sort(scored, function(a, b)
		if a.s ~= b.s then return a.s < b.s end
		if a.min ~= b.min then return a.min < b.min end
		return a.name < b.name
	end)
	local out = {}
	for k = 1, math.min(max or 8, #scored) do out[k] = scored[k].id end
	return out
end

-- Is the activity right for this level? (the suggested range, when there is one)
function A.fits(id, level)
	local i = A.get(id)
	if not i then return true end
	return not ((i.min > 0 and level < i.min - 3) or (i.max > 0 and level > i.max + 3))
end

-- The Group Finder's colouring: by the activity's lowest suggested level against yours
-- (red / orange / yellow / green / grey), using the game's quest difficulty colours.
function A.levelColor(id, level)
	local i = A.get(id)
	if not i or (i.min or 0) <= 0 then return "|cffffd100" end
	local c = GetQuestDifficultyColor and GetQuestDifficultyColor(i.min)
	if c then return ("|cff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255) end
	local d = i.min - (level or 1)
	if d >= 5 then return "|cffff1a1a" elseif d >= 3 then return "|cffff8040" elseif d >= -2 then return "|cffffff00"
	elseif d >= -8 then return "|cff40c040" end
	return "|cff808080"
end

function A.range(id)
	local i = A.get(id)
	if not i or (i.min or 0) <= 0 or (i.max or 0) <= 0 then return "" end
	return ("(%d - %d)"):format(i.min, i.max)
end

function A.label(id)
	local i = A.get(id)
	if not i then return "?" end
	if i.min > 0 and i.max > 0 and i.max ~= i.min then return ("%s  |cff8f8f8f%d-%d|r"):format(i.name, i.min, i.max) end
	return i.name
end

-- try again for the real list when Blizzard's Group Finder loads or the game says it changed
if CreateFrame then
	local f = CreateFrame("Frame")
	for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "ADDON_LOADED", "LFG_LIST_AVAILABILITY_UPDATE" }) do pcall(f.RegisterEvent, f, ev) end
	f:SetScript("OnEvent", function(_, ev, name)
		if ev == "ADDON_LOADED" and not (type(name) == "string" and name:find("^Blizzard_")) then return end
		if ev == "PLAYER_ENTERING_WORLD" and C_LFGList and C_LFGList.RequestAvailableActivities then pcall(C_LFGList.RequestAvailableActivities) end
		if A.categories and not A.fallback then f:UnregisterAllEvents() return end
		A.load(true)
		if not A.fallback then f:UnregisterAllEvents() end
	end)
end

-- --------------------------------------------------------------------------------------------
-- The short names players type for dungeons, for the search box. Matched against the activity's
-- (English) full name; each entry adds its words to that activity's searchable text.
local ALIASES = {
	{ "Scholomance", "scholo scholomance" }, { "Stratholme", "strat" }, { "Main Gate", "live" }, { "Service Gate", "ud dead" },
	{ "Upper Blackrock Spire", "ubrs" }, { "Lower Blackrock Spire", "lbrs" }, { "Blackrock Depths", "brd" },
	{ "Dire Maul", "dm" }, { "Dire Maul (East)", "dme" }, { "Dire Maul (West)", "dmw" }, { "Dire Maul (North)", "dmn tribute" },
	{ "Sunken Temple", "st" }, { "Atal'Hakkar", "st sunken" }, { "Maraudon", "mara" }, { "Zul'Farrak", "zf" },
	{ "Scarlet Monastery", "sm" }, { "Graveyard", "gy" }, { "Library", "lib" }, { "Armory", "arm" }, { "Cathedral", "cath" },
	{ "Razorfen Downs", "rfd" }, { "Razorfen Kraul", "rfk" }, { "Uldaman", "ulda" }, { "Blackfathom", "bfd" },
	{ "Wailing Caverns", "wc" }, { "Shadowfang", "sfk" }, { "Stockade", "stocks" }, { "Gnomeregan", "gnomer" },
	{ "Ragefire", "rfc" }, { "Deadmines", "vc" }, { "Blackmaw Hold", "blackmaw" },
}
-- "scholo scholomance" for Scholomance, "" for anything without one. Lower case.
function A.aliases(id)
	local i = A.get(id)
	local n = i and i.name or ""
	local out = {}
	for _, e in ipairs(ALIASES) do if n:find(e[1], 1, true) then out[#out + 1] = e[2] end end
	return table.concat(out, " ")
end
-- every name a search might use for it: full, short and the aliases, lower case
function A.searchText(id)
	local i = A.get(id)
	if not i then return "" end
	return (i.name .. " " .. (i.short or "") .. " " .. A.aliases(id)):lower()
end

-- --------------------------------------------------------------------------------------------
-- Where dungeons and raids are, and who lives in them. Entrances and boss names are from OpenMap
-- (github.com/openmap-world/openmap, OpenMap/Data/Forever/Places.lua), Copyright (c) 2026 OpenMap
-- contributors, MIT licence (the same text as OpenGroup's LICENSE).
--   [instance map id] = { names, ui = the zone's map, x, y on it (0..1) or wx, wy in world yards }
A.PLACES = {
	[33] = { "Shadowfang Keep", ui = 1421, wx = -231.0, wy = 1571.6 },
	[34] = { "Stormwind Stockade", ui = 1453, wx = -8762.4, wy = 848.0 },
	[36] = { "Deadmines", ui = 1436, wx = -11207.8, wy = 1681.2 },
	[43] = { "Wailing Caverns", ui = 1413, wx = -751.1, wy = -2209.2 },
	[47] = { "Razorfen Kraul", ui = 1413, wx = -4459.4, wy = -1660.2 },
	[48] = { "Blackfathom Deeps", ui = 1440, wx = 4249.1, wy = 748.4 },
	[70] = { "Uldaman", ui = 1418, wx = -6060.2, wy = -2955.0 },
	[90] = { "Gnomeregan", ui = 1426, wx = -5162.7, wy = 931.6 },
	[109] = { "Sunken Temple", ui = 1435, wx = -10170.1, wy = -3996.0 },
	[129] = { "Razorfen Downs", ui = 1413, wx = -4662.9, wy = -2535.9 },
	[189] = { "Scarlet Monastery - Graveyard", "Scarlet Monastery - Library", "Scarlet Monastery - Armory", "Scarlet Monastery - Cathedral", ui = 1420, wx = 2892.2, wy = -811.3 },
	[209] = { "Zul'Farrak", ui = 1446, wx = -6790.6, wy = -2891.3 },
	[229] = { "Lower Blackrock Spire", "Upper Blackrock Spire", ui = 1428, wx = -7522.5, wy = -1233.0 },
	[230] = { "Blackrock Depths", ui = 1427, wx = -7178.1, wy = -928.6 },
	[249] = { "Onyxia's Lair", ui = 1445, wx = -4753.3, wy = -3752.4 },
	[289] = { "Scholomance", ui = 1422, wx = 1274.8, wy = -2552.6 },
	[309] = { "Zul'Gurub", ui = 1434, wx = -11916.1, wy = -1224.6 },
	[329] = { "Stratholme", ui = 1423, wx = 3392.3, wy = -3378.5 },
	[349] = { "Maraudon", ui = 1443, wx = -1432.7, wy = 2925.0 },
	[389] = { "Ragefire Chasm", ui = 1454, wx = 1816.8, wy = -4423.4 },
	[409] = { "Molten Core", ui = 1428, wx = -7522.5, wy = -1233.0 },
	[429] = { "Dire Maul - East", "Dire Maul - West", "Dire Maul - North", ui = 1444, wx = -3908.0, wy = 1130.0 },
	[469] = { "Blackwing Lair", ui = 1428, wx = -7522.5, wy = -1233.0 },
	[509] = { "Ruins of Ahn'Qiraj", ui = 1451, wx = -8114.5, wy = 1526.4 },
	[531] = { "Ahn'Qiraj Temple", ui = 1451, wx = -8114.5, wy = 1526.4 },
	[2959] = { "City of Dalaran", ui = 1416, x = 0.085, y = 0.593 },
	[2970] = { "The Drowned City", ui = 1434, x = 0.213, y = 0.278 },
	[2974] = { "Blackmaw Hold", ui = 1447, x = 0.386, y = 0.332 },
	[2981] = { "Hyjal Summit", ui = 2482, x = 0.898, y = 0.327 },
	[2994] = { "Alcaz Prison", ui = 1445, x = 0.753, y = 0.141 },
	[2998] = { "Excavation Site: Wetlands", ui = 1437, x = 0.478, y = 0.562 },
	[2999] = { "Ruins of Lordaeron", ui = 1458, x = 0.725, y = 0.114 },
	[3001] = { "Shaper's Terrace", ui = 1449, x = 0.481, y = 0.061 },
	[3039] = { "Krol'dok Stronghold", ui = 2548, x = 0.375, y = 0.373 },
	[3052] = { "The Barrow Deeps", ui = 2482, x = 0.689, y = 0.625 },
	[3065] = { "The Hall of Thanes", ui = 1455, x = 0.277, y = 0.479 },
}
-- (names too short or too common to tell a dungeon by are left out)
A.BOSSES = {
	[33] = { "Rethilgore", "Razorclaw the Butcher", "Baron Silverlaine", "Commander Springvale", "Odo the Blindwatcher", "Fenrus the Devourer", "Wolf Master Nandos", "Archmage Arugal" },
	[34] = { "Targorr the Dread", "Kam Deepfury", "Dextren Ward", "Bazil Thredd" },
	[36] = { "Rhahk'Zor", "Miner Johnson", "Captain Greenskin", "Mr. Smite", "Edwin VanCleef" },
	[43] = { "Lady Anacondra", "Lord Cobrahn", "Lord Pythas", "Lord Serpentis", "Verdan the Everliving", "Mutanus the Devourer" },
	[47] = { "Aggem Thorncurse", "Death Speaker Jargba", "Overlord Ramtusk", "Agathelos the Raging", "Charlga Razorflank" },
	[48] = { "Ghamoo-ra", "Lady Sarevess", "Geilhast", "Lorgus Jett", "Old Serra'kis", "Twilight Lord Kelris", "Baron Aquanis", "Gelihast" },
	[70] = { "Revelosh", "Ancient Stone Keeper", "Galgann Firehammer", "Archaedas" },
	[90] = { "Viscous Fallout", "Electrocutioner 6000", "Crowd Pummeler 9-60", "Mekgineer Thermaplugg" },
	[109] = { "Avatar of Hakkar", "Atal'alarion", "Jammal'an the Prophet", "Dreamscythe", "Festering Rotslime", "Shade of Eranikus", "Dreamscythe and Weaver", "Jammal'an and Ogom", "Morphaz and Hazzas" },
	[129] = { "Tuten'kash", "Plaguemaw the Rotting", "Mordresh Fire Eye", "Ragglesnout", "Amnennar the Coldbringer" },
	[189] = { "Interrogator Vishas", "Bloodmage Thalnos", "Houndmaster Loksey", "Arcanist Doan", "High Inquisitor Fairbanks", "High Inquisitor Whitemane" },
	[209] = { "Hydromancer Velratha", "Gahz'rilla", "Antu'sul", "Theka the Martyr", "Witch Doctor Zum'rah", "Nekrum Gutchewer", "Shadowpriest Sezz'ziz", "Chief Ukorz Sandscalp" },
	[229] = { "Highlord Omokk", "Shadow Hunter Vosh'gajin", "War Master Voone", "Mother Smolderweb", "Urok Doomhowl", "Quartermaster Zigris", "Gizrul the Slavener", "Overlord Wyrmthalak", "Pyroguard Emberseer", "Warchief Rend Blackhand", "General Drakkisath", "Lord Valthalak" },
	[230] = { "High Interrogator Gerstahn", "Lord Roccor", "Houndmaster Grebmar", "Pyromancer Loregrain", "Lord Incendius", "Warder Stilgiss", "Fineous Darkvire", "Bael'Gar", "General Angerforge", "Golem Lord Argelmach", "Hurley Blackbreath", "Ribbly Screwspigot", "Plugger Spazzring", "Ambassador Flamelash", "Princess Moira Bronzebeard", "Emperor Dagran Thaurissan" },
	[289] = { "Kirtonos", "Jandice Barov", "Rattlegore", "Marduk Blackpool", "Ras Frostwhisperer", "Instructor Malicia", "Doctor Theolen Krastinov", "Lorekeeper Polkelt", "The Ravenian", "Lord Alexei Barov", "Lady Illucia Barov", "Darkmaster Gandling" },
	[309] = { "High Priestess Jeklik", "High Priest Venoxis", "High Priestess Mar'li", "Bloodlord Mandokir", "High Priest Thekal", "Gahz'ranka", "High Priestess Arlokk", "Jin'do the Hexxer" },
	[329] = { "Hearthsinger Forresten", "Timmy the Cruel", "Malor the Zealous", "Cannon Master Willey", "Archivist Galford", "Balnazzar", "The Unforgiven", "Baroness Anastari", "Nerub'enkan", "Maleki the Pallid", "Magistrate Barthilas", "Ramstein the Gorger", "Baron Rivendare", "Black Guard Swordsmith", "Crimson Hammersmith", "Ezra Grimm", "Postmaster Malown", "Stonespine" },
	[349] = { "Razorlash", "Tinkerer Gizlock", "Lord Vyletongue", "Celebras the Cursed", "Princess Theradras" },
	[389] = { "Oggleflint", "Taragaman the Hungerer", "Jergosh the Invoker", "Bazzalan" },
	[409] = { "Lucifron", "Magmadar", "Gehennas", "Shazzrah", "Baron Geddon", "Sulfuron Harbinger", "Golemagg the Incinerator", "Majordomo Executus", "Ragnaros" },
	[429] = { "Zevrim Thornhoof", "Hydrospawn", "Lethtendris", "Pusillin", "Alzzin the Wildshaper", "Tendris Warpwood", "Illyanna Ravenoak", "Magister Kalendris", "Immol'thar", "Prince Tortheldrin", "Guard Mol'dar", "Stomper Kreeg", "Guard Fengus", "Guard Slip'kik", "Captain Kromcrush", "Cho'Rush the Observer", "King Gordok", "Lord Hel'nurath" },
	[469] = { "Razorgore the Untamed", "Vaelastrasz the Corrupt", "Broodlord Lashlayer", "Flamegor", "Chromaggus", "Nefarian" },
	[509] = { "Kurinnaxx", "General Rajaxx", "Buru the Gorger", "Ayamiss the Hunter", "Ossirian the Unscarred" },
	[531] = { "The Prophet Skeram", "Battleguard Sartura", "Fankriss the Unyielding", "Viscidus", "Princess Huhuran" },
	[2959] = { "Fel Ancient", "Shade of the Archmage", "Lyn the Ignored", "Atrexis the Grave Knight" },
	[2970] = { "Zul'Alai", "Var'Taka", "Captain Dreadrise", "Min'loth the Serpent" },
	[2974] = { "Withermaw", "Impaan the Imprisoner", "Elder Shaman Bloodmane", "Bonesnout the Unbroken", "Varrox Bleakhoof", "Blackmaw Behemoth" },
	[2994] = { "Overseer Wrex", "Tidemistress Ca'zass", "Katerina the Cleaner", "The Questioner", "Blazeroar" },
	[2998] = { "Saltspine", "Shadetooth" },
	[2999] = { "Witherfang", "Rath'mael", "Viktor the Vile" },
	[3001] = { "Venomridge", "Direhorn Matriarch", "Snowtalon" },
	[3039] = { "Slavecrusher Grox", "Twilight Commander Zarmok", "Handler Ashka", "Nar'gurk", "Overseer Mugg" },
	[3065] = { "Faldrim Anvilmar", "Infurnus", "Durgen Dirgehammer" },
}

local function bare(s) return (tostring(s or ""):lower():gsub("^the ", ""):gsub("[^%w\128-\255]", "")) end
-- the instance map ids a name stands for: { [mapID] = true }, nil for none
function A.mapsNamed(name)
	local n, out = bare(name), nil
	if #n < 6 then return nil end
	for map, p in pairs(A.PLACES) do
		for _, x in ipairs(p) do
			local b = bare(x)
			if b:find(n, 1, true) or n:find(b, 1, true) or (map == 34 and n == "stockade") then out = out or {} out[map] = true end
		end
	end
	return out
end
-- the instance map id of an activity: the game's own when it says, else by its name
function A.mapOf(id)
	local i = A.get(id)
	if not i then return nil end
	if i.map == nil then
		local maps = A.mapsNamed(i.name)
		i.map = maps and next(maps) or false
	end
	return i.map or nil
end
-- the dungeon a boss lives in, from any text that names one ("Edwin VanCleef slain: 0/1")
function A.mapOfBoss(text)
	local t = tostring(text or ""):lower()
	if #t < 8 then return nil end
	for map, list in pairs(A.BOSSES) do
		for _, b in ipairs(list) do if t:find(b:lower(), 1, true) then return map, b end end
	end
end
-- the way in: the zone's map id and x, y on it (0..1); nil when it isn't known
function A.entrance(id)
	local p = A.PLACES[A.mapOf(id) or 0]
	if not p then return nil end
	if p.x then return p.ui, p.x, p.y end
	if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
	-- world yards to a place on the zone's map, from where its corners are
	local ok0, _, a = pcall(C_Map.GetWorldPosFromMapPos, p.ui, CreateVector2D(0, 0))
	local ok1, _, b = pcall(C_Map.GetWorldPosFromMapPos, p.ui, CreateVector2D(1, 1))
	if not (ok0 and ok1 and a and b and a.x and b.x) or a.x == b.x or a.y == b.y then return nil end
	local x, y = (a.y - p.wy) / (a.y - b.y), (a.x - p.wx) / (a.x - b.x)
	if x < 0 or x > 1 or y < 0 or y > 1 then return nil end
	return p.ui, x, y
end

-- the dungeon entrances around the player: { [instance map id] = yards }, those within so many yards.
-- Empty inside an instance or while the game won't say where we are.
local doors   -- [map] = { continent, x, y } in world yards, or false: can't tell
local function doorOf(map, p)
	if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
	local ok, cont, v = pcall(C_Map.GetWorldPosFromMapPos, p.ui, CreateVector2D(p.x or 0.5, p.y or 0.5))
	if not (ok and cont and v) then return false end
	return { cont, p.wx or v.x, p.wy or v.y }
end
function A.entrancesNear(yards)
	local out = {}
	if not UnitPosition then return out end
	local ok, x, y, _, cont = pcall(UnitPosition, "player")
	local function plain(v) return type(v) == "number" and not (canaccessvalue and not canaccessvalue(v)) end
	if not ok or not plain(x) or not plain(y) or not plain(cont) then return out end
	doors = doors or {}
	for map, p in pairs(A.PLACES) do
		if doors[map] == nil then doors[map] = doorOf(map, p) end
		local d = doors[map]
		if d and d[1] == cont then
			local far = math.sqrt((d[2] - x) ^ 2 + (d[3] - y) ^ 2)
			if far <= yards then out[map] = far end
		end
	end
	return out
end
