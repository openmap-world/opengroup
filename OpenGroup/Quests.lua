-- Quests: the player's quest log, quest links, and shift-clicking a quest into OpenGroup.
local Q = {}
OpenGroup_Quests = Q

-- { { id, title, level } } from the quest log (the Mainline API where the client has it, else the
-- classic one)
function Q.log()
	local out = {}
	if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
		local n = C_QuestLog.GetNumQuestLogEntries() or 0
		for i = 1, n do
			local ok, info = pcall(C_QuestLog.GetInfo, i)
			if ok and type(info) == "table" and not info.isHeader and info.questID and info.title then
				out[#out + 1] = { id = info.questID, title = info.title, level = info.level or 0 }
			end
		end
	elseif GetNumQuestLogEntries and GetQuestLogTitle then
		local n = GetNumQuestLogEntries() or 0
		for i = 1, n do
			local title, level, _, isHeader, _, _, _, questID = GetQuestLogTitle(i)
			if title and not isHeader and questID then out[#out + 1] = { id = questID, title = title, level = level or 0 } end
		end
	end
	return out
end

-- the quest's level when it's on our log; nil otherwise
function Q.level(id)
	for _, q in ipairs(Q.log()) do if q.id == id then return (q.level or 0) > 0 and q.level or nil end end
	return nil
end

function Q.onLog(id)
	if not id or id <= 0 then return false end
	if C_QuestLog and C_QuestLog.IsOnQuest then
		local ok, on = pcall(C_QuestLog.IsOnQuest, id)
		if ok then return on == true end
	end
	for _, q in ipairs(Q.log()) do if q.id == id then return true end end
	return false
end

-- the quest's name in this client's language when we can find it; nil otherwise
function Q.name(id)
	if C_QuestLog and C_QuestLog.GetTitleForQuestID then
		local ok, t = pcall(C_QuestLog.GetTitleForQuestID, id)
		if ok and type(t) == "string" and t ~= "" then return t end
	end
	for _, q in ipairs(Q.log()) do if q.id == id then return q.title end end
	return nil
end

-- the quest's objectives from the log: { { text = "0/1 Curled Mask", done = false } }
function Q.objectives(id)
	local out = {}
	if not id or id <= 0 then return out end
	if C_QuestLog and C_QuestLog.GetQuestObjectives then
		local ok, objs = pcall(C_QuestLog.GetQuestObjectives, id)
		if ok and type(objs) == "table" then
			for _, o in ipairs(objs) do
				if type(o) == "table" and type(o.text) == "string" and o.text ~= "" then out[#out + 1] = { text = o.text, done = o.finished == true } end
			end
		end
	end
	if #out == 0 and GetQuestLogIndexByID and GetNumQuestLeaderBoards and GetQuestLogLeaderBoard then
		local okI, idx = pcall(GetQuestLogIndexByID, id)
		if okI and idx and idx > 0 then
			for i = 1, (GetNumQuestLeaderBoards(idx) or 0) do
				local text, _, done = GetQuestLogLeaderBoard(i, idx)
				if text then out[#out + 1] = { text = text, done = done and true or false } end
			end
		end
	end
	return out
end

-- "|cffffff00|Hquest:123:45|h[Name]|h|r" -> id, level, name
function Q.fromLink(link)
	if type(link) ~= "string" then return nil end
	local id, level, name = link:match("|Hquest:(%d+):?(%-?%d*)[^|]*|h%[(.-)%]|h")
	if not id then return nil end
	return tonumber(id), tonumber(level) or 0, name
end

-- Is this quest one people group for? An elite, group, dungeon or raid quest always is; otherwise
-- only one with something to kill (talk, explore and deliver quests aren't).
function Q.worthGrouping(id)
	if not id or id <= 0 then return false end
	-- the quest log's suggested group size, and its tag (Elite, Group, Dungeon, Raid)
	if GetQuestLogIndexByID and GetQuestLogTitle then
		local okI, idx = pcall(GetQuestLogIndexByID, id)
		if okI and idx and idx > 0 then
			local _, _, suggested = GetQuestLogTitle(idx)
			if (tonumber(suggested) or 0) > 1 then return true end
		end
	end
	local tag
	if C_QuestLog and C_QuestLog.GetQuestTagInfo then
		local ok, info = pcall(C_QuestLog.GetQuestTagInfo, id)
		if ok and type(info) == "table" then tag = info.tagName end
	elseif GetQuestTagInfo then
		local ok, _, name = pcall(GetQuestTagInfo, id)
		if ok then tag = name end
	end
	if type(tag) == "string" and (tag:find("Elite") or tag:find("Group") or tag:find("Dungeon") or tag:find("Raid")) then return true end
	if C_QuestLog and C_QuestLog.GetQuestObjectives then
		local ok, objs = pcall(C_QuestLog.GetQuestObjectives, id)
		if ok and type(objs) == "table" then
			for _, o in ipairs(objs) do if type(o) == "table" and o.type == "monster" then return true end end
		end
	end
	return false
end

-- A quest just accepted: Q.onAccept gets it (OpenGroup may offer to find a group for it)
Q.onAccept = nil
if CreateFrame then
	local qf = CreateFrame("Frame")
	pcall(qf.RegisterEvent, qf, "QUEST_ACCEPTED")
	qf:SetScript("OnEvent", function(_, _, a1, a2)
		-- (Classic passes the log index and the quest id; later clients the id alone)
		local id = (type(a2) == "number" and a2 > 0) and a2 or a1
		if type(id) ~= "number" or id <= 0 or not Q.onAccept then return end
		-- a moment later, when the log has its objectives
		local function go()
			local title = Q.name(id)
			if title then pcall(Q.onAccept, { id = id, title = title, level = Q.level(id) or 0 }) end
		end
		if C_Timer and C_Timer.After then C_Timer.After(0.5, go) else go() end
	end)
end

-- Shift-clicks. The game hands a quest link to the chat box (when one is open) and toggles quest
-- tracking (when none is). Both are watched, never replaced; while the OpenGroup window is open the
-- quest goes to Q.onPick.
Q.onPick = nil
local function pick(id, title, level)
	if not Q.onPick or not id then return end
	if not (OpenGroupFrame and OpenGroupFrame:IsShown()) then return end
	title = title or Q.name(id)
	if not title then return end
	Q.onPick({ id = id, title = title, level = level or 0 })
end

local recent = 0
local function once(fn)
	-- one shift-click can fire more than one of the hooks; take the first
	if GetTime() - recent < 0.2 then return end
	recent = GetTime()
	fn()
end

if ChatEdit_InsertLink then
	hooksecurefunc("ChatEdit_InsertLink", function(link)
		local id, level, name = Q.fromLink(link)
		if id then once(function() pick(id, name, level) end) end
	end)
end
local function watchHook(arg)
	-- the game also tracks a quest by itself when you accept it: only a shift-click counts here
	if not (IsShiftKeyDown and IsShiftKeyDown()) then return end
	once(function()
		local id = arg
		if GetQuestLogTitle and type(arg) == "number" and arg < 1000 and not (C_QuestLog and C_QuestLog.GetInfo) then
			local _, _, _, _, _, _, _, questID = GetQuestLogTitle(arg)   -- classic passes the log index
			id = questID
		end
		if type(id) == "number" and id > 0 then pick(id) end
	end)
end
for _, fname in ipairs({ "AddQuestWatch", "RemoveQuestWatch" }) do
	if _G[fname] then hooksecurefunc(fname, watchHook) end
end
if C_QuestLog then
	for _, fname in ipairs({ "AddQuestWatch", "RemoveQuestWatch" }) do
		if C_QuestLog[fname] then hooksecurefunc(C_QuestLog, fname, watchHook) end
	end
end

-- --------------------------------------------------------------------------------------------
-- What your quests need a group for: Q.needs() -> { { key, kind = "dungeon"|"raid"|"elite"|"rare"|
-- "group", name, acts = { activityID... }, cat, quests = { { id, title, level } }, from, when } },
-- most pressing first. The quest log alone gives most of it. Where they're installed it also reads
-- (never changes) Polestar's and RestedXP's current and next steps, and Questie's quest database for
-- the dungeon a quest belongs to and the elites and rares it asks for. A dungeon whose quests aren't
-- all picked up yet has missing = { { id, title, level, giver, zone } }; ready = true: they all are.
;(function()
	Q.hidden = {}   -- [key] = true: closed by the player, until the next login
	local cache, cachedAt, dirty = nil, 0, true
	local early, retrying     -- a guide that was still working out its step: ask again in 2 seconds

	-- the quests on the log still to do, with the log's header (the zone or dungeon) and group size
	local function todo()
		local out, zone = {}, nil
		if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
			for i = 1, C_QuestLog.GetNumQuestLogEntries() or 0 do
				local ok, q = pcall(C_QuestLog.GetInfo, i)
				if ok and type(q) == "table" then
					if q.isHeader then zone = q.title
					elseif q.questID and q.title and not q.isHidden then
						local okC, done = pcall(C_QuestLog.IsComplete or function() end, q.questID)
						if not (okC and done == true) then
							out[#out + 1] = { id = q.questID, title = q.title, level = q.level or 0, zone = zone, group = tonumber(q.suggestedGroup) or 0 }
						end
					end
				end
			end
		elseif GetNumQuestLogEntries and GetQuestLogTitle then
			for i = 1, GetNumQuestLogEntries() or 0 do
				local title, level, group, isHeader, _, done, _, id = GetQuestLogTitle(i)
				if isHeader then zone = title
				elseif title and id and done ~= 1 and done ~= true then
					out[#out + 1] = { id = id, title = title, level = level or 0, zone = zone, group = tonumber(group) or 0 }
				end
			end
		end
		return out
	end

	-- "dungeon", "raid", "group" or nil, from the quest's tag (by number, so in any language)
	local TAG = { [1] = "group", [62] = "raid", [81] = "dungeon" }
	local function tagOf(id)
		local tag
		if C_QuestLog and C_QuestLog.GetQuestTagInfo then
			local ok, t = pcall(C_QuestLog.GetQuestTagInfo, id)
			if ok and type(t) == "table" then tag = t.tagID end
		elseif GetQuestTagInfo then
			local ok, t = pcall(GetQuestTagInfo, id)
			if ok then tag = t end
		end
		return TAG[tag]
	end

	-- dungeon and raid activities by name
	local function plain(s) return (tostring(s or ""):lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^the ", "")) end
	local function places()
		local A, W = OpenGroup_Activities, OpenGroup_Widgets
		local out = {}
		for _, c in ipairs(A.load()) do
			local kind = not c.summon and W and W.kindOf(c.name)
			if kind == "dungeon" or kind == "raid" then
				for _, id in ipairs(c.acts) do
					out[#out + 1] = { id = id, cat = c.id, kind = kind, name = plain(A.info[id] and A.info[id].name) }
				end
			end
		end
		return out
	end
	-- the activities a zone's name stands for ("Scarlet Monastery" is four): the ones near your level,
	-- or all of them. nil when it isn't a dungeon.
	local function pickFits(hits, name)
		if #hits == 0 then return nil end
		local lvl, fit = UnitLevel("player") or 0, {}
		for _, p in ipairs(hits) do if OpenGroup_Activities.fits(p.id, lvl) then fit[#fit + 1] = p end end
		local use, acts = #fit > 0 and fit or hits, {}
		for i, p in ipairs(use) do if i <= 4 then acts[i] = p.id end end
		return { acts = acts, cat = use[1].cat, kind = use[1].kind, name = name or OpenGroup_Activities.name(acts[1]), fits = #fit > 0 }
	end
	local function placeByZone(zone, all)
		local z = plain(zone)
		if #z < 5 then return nil end
		if z == "sunken temple" then z = "temple of atal'hakkar" end
		local hits = {}
		for _, p in ipairs(all) do
			if p.name ~= "" and (p.name:find(z, 1, true) or (#p.name >= 7 and z:find(p.name, 1, true))) then hits[#hits + 1] = p end
		end
		return pickFits(hits, zone)
	end
	-- by the dungeon's instance map id
	local function placeByMap(map, all)
		if not map then return nil end
		local hits = {}
		for _, p in ipairs(all) do if OpenGroup_Activities.mapOf(p.id) == map then hits[#hits + 1] = p end end
		return pickFits(hits)
	end
	-- a quest that names a dungeon's boss in what's still to do, or in its title
	local function placeByBoss(q, all)
		local map = OpenGroup_Activities.mapOfBoss(q.title)
		if not map then
			for _, o in ipairs(Q.objectives(q.id)) do
				if not o.done then map = OpenGroup_Activities.mapOfBoss(o.text) if map then break end end
			end
		end
		return placeByMap(map, all)
	end
	-- a dungeon named somewhere in a guide's text
	local function placeInText(text, all)
		local t = plain(text)
		if #t < 7 then return nil end
		for _, p in ipairs(all) do if #p.name >= 7 and t:find(p.name, 1, true) then return pickFits({ p }) end end
	end

	-- Questie's database (its QuestieDB addon), when it's there
	local db, dbTried
	local function questie()
		if not dbTried and type(GetLibQuestieDB) == "function" then
			dbTried = true
			local ok, lib = pcall(GetLibQuestieDB, 8, "OpenGroup")
			if ok and type(lib) == "table" and type(lib.Quest) == "table" and type(lib.Npc) == "table" then db = lib end
		end
		return db
	end
	local function ask(group, field, id)
		local lib = questie()
		if not lib then return nil end
		local ok, v = pcall(function() return lib[group][field](id) end)
		return ok and v or nil
	end
	local RANK = { [1] = "elite", [2] = "rare", [3] = "elite", [4] = "rare" }   -- elite, rare elite, boss, rare
	local function mobKind(id)
		if type(id) ~= "number" or id <= 0 then return nil end
		local kind = RANK[ask("Npc", "rank", id) or 0]
		if kind then return kind, ask("Npc", "name", id) end
	end
	-- the elite or rare this quest has you kill
	local function targetOf(id)
		local objs = ask("Quest", "objectives", id)
		local creatures = type(objs) == "table" and objs[1]
		for _, c in ipairs(type(creatures) == "table" and creatures or {}) do
			local kind, name = mobKind(type(c) == "table" and c[1] or c)
			if kind then return kind, name end
		end
	end
	local function areaOf(id)
		local area = ask("Quest", "zoneOrSort", id)
		if type(area) == "number" and area > 0 and C_Map and C_Map.GetAreaInfo then
			local ok, name = pcall(C_Map.GetAreaInfo, area)
			if ok and type(name) == "string" then return name end
		end
	end

	-- The leveling guides, nearest step first: { { from, when = "now"|"next", away = steps, quest, title,
	-- place = a dungeon's name, kind = "elite"|"rare"|"group", name = who to kill, npc, text } }.
	-- The step now, and up to AHEAD steps on; of those ahead only the first that needs a group is shown.
	local AHEAD, TEXT_AHEAD = 25, 3   -- (a dungeon merely named in a step's text counts for the nearest few)
	local function call(fn, ...)
		if type(fn) ~= "function" then return nil end
		local ok, v = pcall(fn, ...)
		if ok then return v end
	end
	local ERRAND = { accept = true, turnin = true, getfp = true }   -- needs nobody else

	-- Polestar's own snapshot for other addons (newer versions have it): the step now and three titles
	local function snapshot(ps, out)
		local snap = type(ps.API) == "table" and call(ps.API.GetProgressSnapshot)
		if type(snap) ~= "table" then return end
		if snap.state == "not_ready" then early = true end
		if snap.state ~= "active" then return end
		local live = type(snap.live) == "table" and snap.live or {}
		out[#out + 1] = { from = "Polestar", when = "now", away = 0, text = live.title }
		for _, g in ipairs(type(live.goals) == "table" and live.goals or {}) do
			local over = g.status == "done" or g.status == "skipped" or g.status == "not_applicable"
			-- (picking a quest up or handing it in needs nobody else)
			if not over and not ERRAND[g.action or ""] then
				out[#out + 1] = { from = "Polestar", when = "now", away = 0, quest = g.questID, npc = g.npcID, text = g.text }
			end
		end
		for i, s in ipairs(type(snap.upcoming) == "table" and snap.upcoming or {}) do
			out[#out + 1] = { from = "Polestar", when = "next", away = i, text = type(s) == "table" and s.title or nil }
		end
	end

	local function polestar(out)
		local ps = _G.Polestar
		if type(ps) ~= "table" then return end
		-- the loaded guide itself: past what Polestar offers other addons, so every bit is checked, and
		-- without it the snapshot has to do
		local E = type(ps.Engine) == "table" and ps.Engine or {}
		local guide, at = call(E.GetGuide), call(E.GetLiveStep)
		if type(guide) ~= "table" or type(guide.steps) ~= "table" or type(at) ~= "number" or type(E.Applies) ~= "function" then
			return snapshot(ps, out)
		end
		local first = guide.steps[at]
		out[#out + 1] = { from = "Polestar", when = "now", away = 0, text = type(first) == "table" and first.title or nil }
		local status = {}   -- [goal of the step now] = true: over
		for g, goal in ipairs(type(first) == "table" and type(first.goals) == "table" and first.goals or {}) do
			status[g] = call(E.GoalDone, at, g) == true
			if not status[g] and not ERRAND[goal.t or ""] and call(E.Applies, at, g) then
				out[#out + 1] = { from = "Polestar", when = "now", away = 0, quest = tonumber(goal.quest), npc = goal.t == "kill" and tonumber(goal.npc) or nil, text = goal.text }
			end
		end
		local away = 0
		for i = at, #guide.steps do
			local s = guide.steps[i]
			if away > AHEAD or i > at + 150 then break end
			if type(s) == "table" and type(s.goals) == "table" and (i == at or (call(E.Applies, i) and not call(E.IsStepSkipped, i))) then
				local found, errand = {}, false
				for g, goal in ipairs(s.goals) do
					if goal.t == "accept" or goal.t == "turnin" then errand = true end
					local p = type(goal.group) == "table" and goal.group
					-- (near: elites live around there, but the quest isn't about them)
					if p and not p.near and not ERRAND[goal.t or ""] and not (i == at and status[g]) and call(E.Applies, i, g) then
						local e = { from = "Polestar", when = i == at and "now" or "next", away = away, quest = tonumber(goal.quest), title = goal.title }
						if p.kind == "dungeon" or p.kind == "raid" then e.place, e.map = p.name, tonumber(p.map)
						else
							e.kind = (p.kind == "rare" or p.rank == 4) and "rare" or p.kind == "elite" and "elite" or "group"
							e.name = goal.t == "kill" and (goal.npcName or goal.target) or nil
						end
						found[#found + 1] = e
					end
				end
				if not errand then
					for _, w in ipairs(type(s.when) == "table" and s.when or {}) do
						if type(w) == "table" and w.k == "dungeon" and not w.neg then found[#found + 1] = { from = "Polestar", when = i == at and "now" or "next", away = away, place = w.name, map = tonumber(w.map) } end
					end
				end
				if i > at and away <= TEXT_AHEAD and not errand then found[#found + 1] = { from = "Polestar", when = "next", away = away, text = s.title } end
				if #found > 0 and (i == at or not call(E.StepPasses, i)) then
					for _, e in ipairs(found) do out[#out + 1] = e end
				end
				away = away + 1
			end
		end
	end

	local function restedxp(out)
		local r = _G.RXP
		local guide = type(r) == "table" and r.currentGuide
		local steps = type(guide) == "table" and guide.steps
		local at = tonumber(call(type(r) == "table" and r.GetGuideProgress or nil)) or (type(RXPCData) == "table" and tonumber(RXPCData.currentStep))
		if type(steps) ~= "table" or not at then return end
		-- (its loaded steps are already only the ones for this character and the dungeons picked there)
		local accepts = {}   -- [dungeon] = its quests still to pick up on the way
		for i = at, math.min(#steps, at + AHEAD) do
			local s = steps[i]
			if type(s) == "table" and not s.completed and type(s.elements) == "table" then
				local when, away, errand = i == at and "now" or "next", i - at, false
				for _, e in ipairs(s.elements) do if type(e) == "table" and (e.tag == "accept" or e.tag == "turnin") then errand = true end end
				if s.dungeon then
					local a = accepts[s.dungeon] or {}
					accepts[s.dungeon] = a
					for _, e in ipairs(s.elements) do
						if type(e) == "table" and e.tag == "accept" and not e.completed and not e.skip and tonumber(e.questId) and not Q.onLog(tonumber(e.questId)) then
							a[#a + 1] = { id = tonumber(e.questId), title = Q.name(tonumber(e.questId)) or type(e.title) == "string" and e.title or "?", level = 0 }
						end
					end
				end
				if s.dungeon and not errand then
					out[#out + 1] = { pick = { unpack(accepts[s.dungeon]) }, from = "RestedXP", when = when, away = away, place = type(r.dungeons) == "table" and r.dungeons[s.dungeon] or s.dungeon }
				end
				for _, e in ipairs(s.elements) do
					if type(e) == "table" and not e.completed and not e.skip and not ERRAND[e.tag or ""] then
						local id = tonumber(e.questId)
						out[#out + 1] = { from = "RestedXP", when = when, away = away, quest = id, kind = s.group and id and "group" or nil,
							title = type(e.title) == "string" and e.title or nil, text = away <= TEXT_AHEAD and type(e.text) == "string" and e.text or nil }
					end
				end
			end
		end
	end

	-- handed in, or done and only to be handed in
	local function finished(id)
		if not C_QuestLog then return false end
		return call(C_QuestLog.IsQuestFlaggedCompleted, id) == true or call(C_QuestLog.IsComplete, id) == true
	end

	-- Has the player picked up a dungeon's quests? A dungeon is only suggested as ready once they have.
	-- Polestar works out which ones this character can still take now (side, class, level, chains, ones
	-- skipped there); its travel estimates are made a few at a time, so the game doesn't hitch.
	-- -> "checking", { missing = { { id, title, level, giver, zone } }, have = n }, or nil: can't tell
	local plans = {}
	local function onLogSig()
		local ids = { UnitLevel("player") or 0 }
		if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
			for i = 1, C_QuestLog.GetNumQuestLogEntries() or 0 do
				local q = call(C_QuestLog.GetInfo, i)
				if type(q) == "table" and not q.isHeader and q.questID then ids[#ids + 1] = q.questID end
			end
		end
		table.sort(ids)
		return table.concat(ids, ",")
	end
	local function journal()
		local ps = _G.Polestar
		local D = type(ps) == "table" and type(ps.Dungeons) == "table" and ps.Dungeons or nil
		return D and type(D.PickupPlan) == "function" and type(D.Load) == "function" and D or nil
	end
	local function pageOf(D, map, name)
		local key = call(D.Find, name)
		local d = key and call(D.Get, key)
		if type(d) == "table" and d.map == map then return key end
		return call(D.ForMap, map)
	end
	local work
	local function finish(e, r)
		local late = e.later
		e.state = r
		if late then
			dirty = true
			if OpenGroupFrame and OpenGroupFrame:IsShown() and OpenGroup and OpenGroup.onChange then OpenGroup.onChange() end
		end
	end
	local function again(e, secs)
		if not (C_Timer and C_Timer.After) then return finish(e, false) end
		e.later = true
		C_Timer.After(secs, function() if plans[e.map] == e and e.state == nil then work(e) end end)
	end
	work = function(e)
		local D = journal()
		if not D then return finish(e, false) end
		if InCombatLockdown and InCombatLockdown() then return again(e, 3) end
		local okL, loaded = pcall(D.Load)
		local key = okL and loaded and pageOf(D, e.map, e.name)
		if not key then return finish(e, false) end
		local ok, plan, whole
		if type(D.WithKept) == "function" and type(D.Kept) == "function" and call(D.CanBudget) then
			e.kept = e.kept or D.Kept()
			ok, plan, whole = pcall(D.WithKept, e.kept, 3, function() return D.PickupPlan(key, true) end)
			e.tries = (e.tries or 0) + 1
			if ok and not whole and e.tries < 40 then
				pcall(D.PlanQueued, e.kept, 3)
				return again(e, 0.05)
			end
		else ok, plan = pcall(D.PickupPlan, key, true) end
		if not ok or type(plan) ~= "table" or type(plan.take) ~= "table" then return finish(e, false) end
		local missing = {}
		for _, t in ipairs(plan.take) do
			local q = type(t) == "table" and t.quest
			if type(q) == "table" and q.id then
				local g = type(t.giver) == "table" and t.giver or {}
				local info = g.map and C_Map and C_Map.GetMapInfo and call(C_Map.GetMapInfo, g.map)
				missing[#missing + 1] = { id = q.id, title = Q.name(q.id) or q.title or "?", level = tonumber(q.level) or 0, giver = g.name, zone = type(info) == "table" and info.name or nil }
			end
		end
		finish(e, { missing = missing, have = type(plan.carried) == "table" and #plan.carried or 0, key = key })
	end
	local function pickedUp(map, name)
		if not map or not journal() then return nil end
		local sig, t = onLogSig(), GetTime and GetTime() or 0
		local e = plans[map]
		if not e or e.sig ~= sig or (e.state ~= nil and t - e.at > 120) then
			-- (the travel times already worked out still hold)
			local kept = e and e.kept
			if kept then kept.offer, kept.all = {}, {} end
			e = { map = map, name = name, sig = sig, at = t, kept = kept }
			plans[map] = e
			work(e)
		end
		if e.state == nil then return "checking" end
		return e.state or nil
	end
	-- the same for one activity
	function Q.pickedUp(id) return pickedUp(OpenGroup_Activities.mapOf(id), OpenGroup_Activities.name(id)) end
	-- Polestar's own guide to a dungeon's quests, opened for the player (from a click). true if it did.
	function Q.canPickUp(s) local D = journal() return D ~= nil and type(D.PickUp) == "function" and s.pickKey ~= nil end
	function Q.pickUp(s) return Q.canPickUp(s) and call(journal().PickUp, s.pickKey) ~= nil or false end

	local function build()
		local all, byKey, list = places(), {}, {}
		if OpenGroup_Activities.fallback then all = {} end   -- the game's own list isn't in yet
		local function add(key, n, quest)
			local s = byKey[key]
			if not s then
				s = n
				s.key, s.quests = key, {}
				byKey[key] = s
				list[#list + 1] = s
			end
			if quest then
				for _, q in ipairs(s.quests) do if q.id == quest.id then return s end end
				s.quests[#s.quests + 1] = quest
			end
			return s
		end
		local function addPlace(p, quest) return add("place:" .. table.concat(p.acts, ","), { kind = p.kind, name = p.name, acts = p.acts, cat = p.cat, fits = p.fits }, quest) end
		local byQuest = {}
		for _, q in ipairs(todo()) do
			local tag = tagOf(q.id)
			local place = placeByZone(q.zone, all) or placeByZone(areaOf(q.id), all) or placeByBoss(q, all)
			local quest = { id = q.id, title = q.title, level = q.level }
			if place then byQuest[q.id] = addPlace(place, quest)
			else
				local kind, mob = targetOf(q.id)
				kind = kind or tag or (q.group > 1 and "group") or nil
				if kind then byQuest[q.id] = add("quest:" .. q.id, { kind = kind, name = mob, acts = {} }, quest) end
			end
		end
		local steps = {}
		pcall(polestar, steps)
		pcall(restedxp, steps)
		local ahead = {}   -- [guide] = the one step ahead shown for it
		for _, g in ipairs(steps) do
			local s
			if (g.when == "now" or not ahead[g.from] or ahead[g.from] == g.away) and not (g.quest and finished(g.quest)) then
				s = g.quest and byQuest[g.quest]
				if not s then
					local p = placeByMap(g.map, all) or placeByZone(g.place, all) or placeByMap(g.name and OpenGroup_Activities.mapOfBoss(g.name), all) or placeInText(g.text, all)
					if p then s = addPlace(p) end
				end
				if not s and g.quest then
					local kind, mob = g.kind, g.name
					if not kind and g.npc then kind, mob = mobKind(g.npc) end
					local title = kind and (Q.name(g.quest) or g.title ~= "" and g.title or ask("Quest", "name", g.quest))
					if title then
						s = add("quest:" .. g.quest, { kind = kind, name = mob, acts = {} }, { id = g.quest, title = title, level = Q.level(g.quest) or 0 })
						byQuest[g.quest] = s
					end
				end
			end
			if s then
				if g.pick and not s.pick then s.pick = g.pick end
				-- the guide knows who to kill where the log only says "group"
				if g.kind and #s.acts == 0 and s.kind == "group" then s.kind, s.name = g.kind, s.name or g.name end
				if g.when == "next" and s.when ~= "now" then ahead[g.from] = g.away end
				if g.when == "now" and s.when ~= "now" or not s.when then s.from, s.when, s.away = g.from, g.when, g.away end
			end
		end
		-- a dungeon far from your level waits, unless the guide sends you there
		local out = {}
		for i, s in ipairs(list) do
			s.order = i
			if s.when or #s.acts == 0 or s.fits then
				local r = s.kind == "dungeon" and #s.acts > 0 and pickedUp(OpenGroup_Activities.mapOf(s.acts[1]), s.name) or nil
				if type(r) == "table" then
					s.pickKey, s.have = r.key, r.have
					if #r.missing > 0 then s.missing = r.missing elseif r.have > 0 then s.ready = true end
				elseif r == nil and s.pick and #s.pick > 0 then s.missing = s.pick end
				-- (still working it out: not a word until it's known)
				if r ~= "checking" then out[#out + 1] = s end
			end
		end
		local function rank(s) return s.when == "now" and 0 or s.when == "next" and 1 or #s.acts > 0 and 2 or 3 end
		table.sort(out, function(a, b)
			if rank(a) ~= rank(b) then return rank(a) < rank(b) end
			if #a.quests ~= #b.quests then return #a.quests > #b.quests end
			return a.order < b.order
		end)
		return out
	end

	function Q.needs()
		local t = GetTime and GetTime() or 0
		if not cache or dirty or t - cachedAt > 15 or t < cachedAt then
			early = false
			local ok, r = pcall(build)
			cache, cachedAt, dirty = ok and r or {}, t, false
			if not ok then Q.needsError = r end
			if early and not retrying and C_Timer and C_Timer.After then
				retrying = true
				C_Timer.After(2, function()
					retrying, dirty = nil, true
					if OpenGroupFrame and OpenGroupFrame:IsShown() and OpenGroup.onChange then OpenGroup.onChange() end
				end)
			end
		end
		local out = {}
		for _, s in ipairs(cache) do if not Q.hidden[s.key] then out[#out + 1] = s end end
		return out
	end
	function Q.needsChanged() dirty = true end
	-- which of the addons it can read are here, for Settings
	function Q.guides()
		local out = {}
		if type(_G.Polestar) == "table" and (type(_G.Polestar.Engine) == "table" or type(_G.Polestar.API) == "table") then out[#out + 1] = "Polestar" end
		if type(_G.RXP) == "table" and type(RXPCData) == "table" then out[#out + 1] = "RestedXP" end
		if questie() then out[#out + 1] = "Questie" end
		return out
	end

	-- the log or a guide's step changed: look again a moment later, once, if the window is open
	local waiting
	local function poke()
		dirty = true
		if waiting or not (C_Timer and C_Timer.After) then return end
		waiting = true
		C_Timer.After(0.5, function()
			waiting = nil
			dirty = true
			if OpenGroupFrame and OpenGroupFrame:IsShown() and OpenGroup and OpenGroup.onChange then OpenGroup.onChange() end
		end)
	end
	if CreateFrame then
		local f = CreateFrame("Frame")
		for _, ev in ipairs({ "QUEST_LOG_UPDATE", "QUEST_REMOVED", "QUEST_TURNED_IN", "PLAYER_LEVEL_UP", "PLAYER_ENTERING_WORLD" }) do pcall(f.RegisterEvent, f, ev) end
		local hooked
		f:SetScript("OnEvent", function()
			local ps = _G.Polestar
			if not hooked and type(ps) == "table" and type(ps.On) == "function" then
				hooked = true
				pcall(ps.On, "STEP_CHANGED", poke)
				pcall(ps.On, "GUIDE_CHANGED", poke)
			end
			poke()
		end)
	end
end)()
