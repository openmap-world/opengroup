-- The hidden channel: one custom chat channel per faction that every OpenGroup joins, so a listing
-- or a server's Group Finder groups reach everyone on every layer in one message, and OpenGroup
-- players find each other without having met. It's kept out of the chat windows.
--
-- It works in one of two ways, whichever the game allows:
--   talking      our own hello came back on it, so messages reach everyone there (C.live)
--   member list  we're in, but the game doesn't carry addon messages on it: the channel still shows
--                who else runs OpenGroup right now, on every layer, and they get a hidden hello (C.list)
-- A name the game won't let us into is left and the next one tried; the lower names are looked at
-- again later, so everyone ends up on the lowest one that lets them in. Hidden whispers go on as
-- before to everyone we don't hear on the channel, so nobody depends on it.
local P, L = OpenGroup_Proto, OpenGroup
local C = {}
L.channel = C

C.NAMES = 5               -- names to try: OpenGroupA1 .. A5 (Alliance), OpenGroupH1 .. H5 (Horde)
local MAX_CHANNELS = 18   -- in this many channels already: leave the rest to the player
local JOIN_WAIT = 10      -- seconds for a join to take
local ECHO_WAIT = 15      -- seconds for our own hello to come back
local READY_AFTER = 10    -- the game's own channels first (they keep /1 and /2), then ours
local READY_LATEST = 60   -- no game channel at all this long after login: join anyway
local SKIP = { 180, 900, 3600 }   -- a name that failed is left alone this long (1st, 2nd, later times)
local HELLO_EVERY = 240   -- our hello on the channel; slower when many are on it
local RETEST = 1800       -- on a member list: does it carry messages now? Asked again this often
local ROSTER_EVERY = 300  -- the member list is read this often
local ROSTER_MAX = 300    -- names read from it
local GREET = 20          -- hellos to new names per read
local LOG_MAX = 60

C.live = nil              -- the name (its number) we talk on: our own hello came back there
C.list = nil              -- the name we're only on the member list of
C.members = nil           -- how many are on it, us included (nil: not read yet)
C.trial = nil             -- { i, at, joined, sentAt, tries } the name being tried
C.heard = {}              -- [short name] = when we last heard them on the live name
C.stats = { sent = 0, got = 0, refused = 0, echoes = 0, joins = 0 }
local skip, fails = {}, {}
local loginAt, listedAt
local hello = nil         -- { text, i, sentAt, tries } our hello on the live name, until it comes back
local nextHello = 0
local retestAt, rosterAt, hold = 0, 0, 0
local greeted = {}        -- [short name] = when they last got a hello from the member list
local lastListing, soon = -1000, false

local function now() return GetTime() end
local function readable(v) return v ~= nil and not (canaccessvalue and not canaccessvalue(v)) end
function C.on() return not (type(OpenGroupDB) == "table" and OpenGroupDB.channel == false) end

function C.name(i)
	local f = L.faction()
	return ("OpenGroup%s%d"):format(f == "Alliance" and "A" or f == "Horde" and "H" or "N", i)
end

-- the number of one of our names ("5. OpenGroupH1" -> 1), nil for any other channel
function C.which(name)
	if not readable(name) or type(name) ~= "string" then return nil end
	name = name:gsub("^%d+%.%s*", ""):lower()
	for i = 1, C.NAMES do if name == C.name(i):lower() then return i end end
	return nil
end

-- what happened, for /og channel and bug reports: kept over a reload, no player names in it
local function log(text)
	if type(OpenGroupDB) ~= "table" then return end
	local t = type(OpenGroupDB.channelLog) == "table" and OpenGroupDB.channelLog or {}
	OpenGroupDB.channelLog = t
	t[#t + 1] = (date and date("%m-%d %H:%M:%S ") or "") .. text
	while #t > LOG_MAX do table.remove(t, 1) end
end

-- the game's number for a name while we're in it
local function index(i)
	if not GetChannelName then return nil end
	local ok, id = pcall(GetChannelName, C.name(i))
	id = ok and tonumber(id) or 0
	return id > 0 and id or nil
end

-- not in instances (the game carries no addon messages there), in combat or while chat is locked:
-- nothing is joined, left or judged then
local function paused()
	if InCombatLockdown and InCombatLockdown() then return true end
	if IsInInstance and IsInInstance() == true then return true end
	if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
		local ok, yes = pcall(C_ChatInfo.InChatMessagingLockdown)
		if ok and yes == true then return true end
	end
	return false
end

-- (a name that refused us stays in the game's list, greyed out, and takes a slot until it's left)
local function listed(i)
	local list = { GetChannelList() }
	for k = 2, #list, 3 do if C.which(list[k]) == i then return true end end
	return index(i) ~= nil
end
local function leave(i)
	if LeaveChannelByName and listed(i) then pcall(LeaveChannelByName, C.name(i)) end
end

-- out of every chat window
local function hide(i)
	for n = 1, NUM_CHAT_WINDOWS or 10 do
		local f = _G["ChatFrame" .. n]
		if f then
			if ChatFrame_RemoveChannel then pcall(ChatFrame_RemoveChannel, f, C.name(i))
			elseif type(f.RemoveChannel) == "function" then pcall(f.RemoveChannel, f, C.name(i)) end
		end
	end
end

local function helloText()
	-- the number at the end tells our own hello from everyone else's when it comes back
	return P.hello(L.shard(), UnitLevel("player")) .. ";" .. math.random(100000, 999999)
end

-- a name didn't work: left, and skipped for a while
local function fail(i, why)
	fails[i] = (fails[i] or 0) + 1
	skip[i] = now() + SKIP[math.min(fails[i], #SKIP)] + math.random(0, 120)
	log(("name %d: %s"):format(i, why))
	leave(i)
	if C.trial and C.trial.i == i then C.trial = nil end
	if C.live == i or C.list == i then
		C.live, C.list, C.members, C.heard, hello = nil, nil, nil, {}, nil
		if L.onChange then pcall(L.onChange) end
	end
end

-- we're in, but messages don't come through: use it as a member list
local function useList(i, why)
	local old = C.live or C.list
	C.trial, C.live, C.list, C.heard, hello = nil, nil, i, {}, nil
	fails[i], skip[i] = nil, nil
	retestAt = now() + RETEST
	if old ~= i then
		C.members, rosterAt = nil, now() + 5
		if old then leave(old) end
	end
	log(("name %d: %s, using it as a member list"):format(i, why))
end

-- it carried messages and stopped: out and in again once, which tells a lost place from a mute
local function rejoin(i, why)
	log(("name %d: %s, joining again"):format(i, why))
	C.live, C.list, C.members, C.heard, hello, C.trial = nil, nil, nil, {}, nil, nil
	hold = now() + 6
	leave(i)
end

local function goLive(i)
	local old = C.live or C.list
	C.trial, C.live, C.list, C.heard, hello = nil, i, nil, {}, nil
	rosterAt = math.min(rosterAt, now() + 5)
	fails[i], skip[i] = nil, nil
	nextHello = now() + HELLO_EVERY
	log(("name %d: our hello came back, using it"):format(i))
	if old and old ~= i then leave(old) end
	-- what we have listed goes out on it now
	C.tellSoon()
	if L.onChange then pcall(L.onChange) end
end

-- the lowest name not skipped; while one works, only the ones below it
local function pick()
	for i = 1, (C.live or C.list or C.NAMES + 1) - 1 do if (skip[i] or 0) <= now() then return i end end
	return nil
end

local function ready()
	loginAt = loginAt or now()
	if not listedAt and select("#", GetChannelList()) > 0 then listedAt = now() end
	return (listedAt and now() - listedAt >= READY_AFTER) or now() - loginAt >= READY_LATEST
end

local function join(i)
	local fn = JoinTemporaryChannel or JoinChannelByName
	if not fn then return false end
	C.stats.joins = C.stats.joins + 1
	log(("name %d: joining"):format(i))
	return pcall(fn, C.name(i))
end

local function stepTrial()
	local t = C.trial
	if not t then
		if now() < hold then return end
		local i = pick()
		-- on a member list: ask now and then whether it carries messages after all
		if not i and C.list and now() >= retestAt then i, retestAt = C.list, now() + RETEST end
		if not i then return end
		if not index(i) then
			if select("#", GetChannelList()) / 3 >= MAX_CHANNELS then
				if not C.full then C.full = true log("too many channels joined already") end
				return
			end
			if not join(i) then return end
		end
		C.full = nil
		C.trial = { i = i, at = now(), tries = 0 }
		return
	end
	if t.refused then
		if t.joined and index(t.i) then return useList(t.i, "the game takes no messages on it") end
		return fail(t.i, t.refused)
	end
	if not t.joined then
		if index(t.i) then
			t.joined = true
			hide(t.i)
		elseif now() - t.at >= JOIN_WAIT then return fail(t.i, "the join didn't take")
		else return end
	end
	if not t.text or (t.sentAt and now() - t.sentAt >= ECHO_WAIT) then
		if t.tries >= 2 then return useList(t.i, "our hello didn't come back") end
		t.tries, t.text, t.sentAt = t.tries + 1, helloText(), nil
		L.sendChannel(t.text, t.i)
	end
end

local function stepLive()
	if not C.live then return end
	local i = C.live
	if not index(i) then
		-- a loading screen can drop it: try it again like a new one
		log(("name %d: gone from the channel list"):format(i))
		C.live, C.heard, C.members, hello = nil, {}, nil, nil
		return
	end
	if hello then
		if hello.sentAt and now() - hello.sentAt >= ECHO_WAIT then
			if hello.tries >= 3 then return rejoin(i, "went silent") end
			hello.text, hello.sentAt, hello.tries = helloText(), nil, hello.tries + 1
			L.sendChannel(hello.text, i)
		end
	elseif now() >= nextHello then
		hello = { text = helloText(), i = i, tries = 1 }
		L.sendChannel(hello.text, i)
	end
end

-- The member list. The game only sends the list of the selected channel, so ours is selected for a
-- moment (never while the player has the Channels window open). Other addons that do the same take
-- turns through this global.
local function display(i)
	if not (GetNumDisplayChannels and GetChannelDisplayInfo) then return nil end
	for k = 1, GetNumDisplayChannels() or 0 do
		local ok, name, header, _, _, count = pcall(GetChannelDisplayInfo, k)
		if ok and not header and C.which(name) == i then return k, tonumber(count) end
	end
	return nil
end

function C.readRoster()
	local i = C.live or C.list
	local k, count = display(i or 0)
	if not k or not count or count < 1 or not (C_ChatInfo and C_ChatInfo.GetChannelRosterInfo) then return false end
	if C.members ~= count then log(("name %d: %d on the member list"):format(i, count)) end
	C.members = count
	local names = {}
	-- a busy channel: a different part of the list each time
	local from = count > ROSTER_MAX and math.random(0, count - ROSTER_MAX) or 0
	for r = from + 1, from + math.min(count, ROSTER_MAX) do
		local ok, name = pcall(C_ChatInfo.GetChannelRosterInfo, k, r)
		if ok and readable(name) and type(name) == "string" and name ~= "" then
			name = L.short(name)
			local p = L.peers[name]
			-- they're online whatever a missed whisper said a while ago; a hello if we don't know them
			-- or haven't heard them for a while (each at most every half hour)
			if not L.isMe(name) and not L.ignored(name) and not C.hears(name)
				and now() - (greeted[name] or -1e9) >= 1800 and (not p or time() - (p.seen or 0) > 600) then
				names[#names + 1] = name
			end
		end
	end
	-- (a random few each time, so newcomers don't all ask the same players)
	for n = 1, math.min(GREET, #names) do
		local pickAt = math.random(n, #names)
		names[n], names[pickAt] = names[pickAt], names[n]
		greeted[names[n]] = now()
		L.stats.probes = (L.stats.probes or 0) + 1
		L.probeWhy = L.probeWhy or {} L.probeWhy.channel = (L.probeWhy.channel or 0) + 1
		L.send(names[n], P.hello(L.shard(), UnitLevel("player")), true)
	end
	return true
end

local function stepRoster()
	local i = C.live or C.list
	if not i then return end
	if C.list and not index(i) then
		log(("name %d: gone from the channel list"):format(i))
		C.list, C.members = nil, nil
		return
	end
	if now() < rosterAt or (tonumber(VoidRosterTurnUntil) or 0) > now() then return end
	local k = display(i)
	if not k or not SetSelectedDisplayChannel or (ChannelFrame and ChannelFrame.IsShown and ChannelFrame:IsShown()) then return end
	VoidRosterTurnUntil = now() + 4
	-- sooner while nobody else has been seen on it
	rosterAt = now() + ((C.members or 0) > 1 and ROSTER_EVERY or 60)
	pcall(SetSelectedDisplayChannel, k)
	if C_Timer and C_Timer.After then C_Timer.After(3, function() pcall(C.readRoster) end) end
end

function C.interval() return math.max(HELLO_EVERY, 2 * L.count(C.heard)) end

-- every 2 seconds
function C.step()
	if not C.on() then
		if C.live or C.list or C.trial then
			for i = 1, C.NAMES do leave(i) end
			C.live, C.list, C.members, C.trial, C.heard, hello = nil, nil, nil, nil, {}, nil
			log("turned off")
		end
		return
	end
	if paused() then
		-- a clock that ran in here says nothing about the name: start it over afterwards
		if C.trial then C.trial.at = now() if C.trial.sentAt then C.trial.sentAt = now() end end
		if hello and hello.sentAt then hello.sentAt = now() end
		return
	end
	if not ready() then return end
	stepLive()
	stepTrial()
	stepRoster()
	local keep = 3 * C.interval()
	for name, at in pairs(C.heard) do if now() - at > keep then C.heard[name] = nil end end
end

-- Core's queue sends it. Returns "sent", "wait" (the game asks us to slow down) or "refused".
function C.transmit(msg, i)
	i = i or C.live
	local id = i and index(i)
	if not id then return "refused" end
	local ok, res = pcall(C_ChatInfo.SendAddonMessage, P.PREFIX, msg, "CHANNEL", id)
	if ok and (res == nil or res == true or res == 0) then
		C.stats.sent = C.stats.sent + 1
		if C.trial and C.trial.text == msg then C.trial.sentAt = now() end
		if hello and hello.text == msg then hello.sentAt = now() end
		return "sent"
	end
	-- 3 and 8: throttled; 11: chat is locked for addons right now
	if ok and (res == 3 or res == 8 or res == 11) then return "wait" end
	C.stats.refused = C.stats.refused + 1
	log(("name %d: a message was refused (%s)"):format(i, tostring(res)))
	if C.trial and C.trial.i == i then C.trial.refused = "messages refused"
	elseif C.live == i then rejoin(i, "messages refused") end
	return "refused"
end

-- the queue is done with a message. One it gave up on (told to wait too often) counts as sent and
-- lost, so a name that never lets us speak is left like a silent one.
function C.gone(msg)
	if C.trial and C.trial.text == msg and not C.trial.sentAt then C.trial.sentAt = now() end
	if hello and hello.text == msg and not hello.sentAt then hello.sentAt = now() end
end

-- something for everyone on the channel; false when there's no working channel right now
function C.tell(msg)
	if not C.live or not C.on() or paused() or not index(C.live) then return false end
	L.sendChannel(msg)
	return true
end

-- does what we say on the channel reach this player? (We hear them there. Everyone else gets whispers.)
function C.hears(name)
	return C.live ~= nil and C.heard[L.short(name)] ~= nil
end

-- our listing on the channel, at most every 30 seconds unless it changed
function C.tellListing(msg)
	if not C.tell(msg) then return false end
	lastListing = now()
	return true
end

-- Someone new is on the channel: what we have goes out again shortly (each player waits a different
-- moment), so they don't look at an empty list until the next round.
function C.tellSoon()
	if soon or not (C_Timer and C_Timer.After) then return end
	soon = true
	-- (told moments ago: once more when 30 seconds have passed, longer with many players on)
	local wait = L.mine and lastListing + 30 + L.count(C.heard) / 2 - now() or 0
	C_Timer.After(math.max(0, wait) + 2 + math.random() * 10, function()
		soon = false
		if L.mine then C.tellListing(P.listing(L.mineForSend())) end
		if L.onChannelNew then pcall(L.onChannelNew) end
	end)
end

function C.receive(msg, sender, i)
	if not readable(msg) or not readable(sender) or type(msg) ~= "string" or type(sender) ~= "string" then return end
	if C.trial and C.trial.text == msg then
		C.stats.echoes = C.stats.echoes + 1
		return goLive(C.trial.i)
	elseif hello and hello.text == msg then
		C.stats.echoes = C.stats.echoes + 1
		hello, nextHello = nil, now() + C.interval() * (0.8 + math.random() * 0.4)
		return
	end
	if L.isMe(sender) then return end
	-- (while a name is tried we may hear two: only the live one counts)
	if not C.live or (i and i ~= C.live) then return end
	if L.ignored(sender) then L.stats.ignored = (L.stats.ignored or 0) + 1 return end
	if not L.spend(sender) then return end
	local kind, d = P.parse(msg)
	if not kind then L.stats.bad = L.stats.bad + 1 return end
	C.stats.got = C.stats.got + 1
	local short = L.short(sender)
	local fresh = C.heard[short] == nil
	C.heard[short] = now()
	if fresh and L.count(C.heard) == 1 then log("heard another player on it") end
	if kind == "H1" then
		-- no answer: everyone here would send one at the same moment
		local isNew = L.peers[sender] == nil
		L.addPeer(sender, d.shard, d.level, d.version)
		L.notePeerVersion(d.version, sender)
		if isNew and L.onPeer then L.onPeer(sender) end
	else
		-- (the wrong spelling of a name can't make a second entry: the game gives us the sender)
		L.peers[sender] = L.peers[sender] or { shard = d.shard or 0, level = 0 }
		L.peers[sender].seen, L.peers[sender].off = time(), nil
	end
	if fresh then C.tellSoon() end
	-- only what players say about themselves or their own server; nothing is passed on
	if kind == "L1" and d.hops == 0 then
		d.leader = sender
		local held = L.listings[sender]
		if P.isNewer(held, d) or P.isRefresh(held, d, time()) or (held and held.unconfirmed and d.seq >= held.seq) then L.store(d, sender) end
	elseif kind == "U1" then
		local held = L.listings[sender]
		if held and d.seq >= held.seq then
			L.listings[sender] = nil
			if L.onChange then L.onChange() end
		end
	elseif kind == "F1" then
		if L.onFinderDigest then pcall(L.onFinderDigest, sender, d) end
	elseif kind == "N1" then
		if L.onAtDungeon then pcall(L.onAtDungeon, sender, d) end
	elseif kind == "R1" then
		if L.onReporter then pcall(L.onReporter, sender, d) end
	end
end

-- the game's own word on a join
function C.notice(kind, channel)
	local i = C.which(channel)
	if not i or not readable(kind) then return end
	if kind == "NOT_ALLOWED_IN_CHANNEL" or kind == "BANNED" or kind == "WRONG_PASSWORD" or kind == "THROTTLED" then
		log(("name %d: %s"):format(i, tostring(kind)))
		if kind == "THROTTLED" then return end
		-- (before we're in: the join was refused; after it: our message was)
		if C.trial and C.trial.i == i then C.trial.refused = "the game refused it" end
	end
end

-- where we stand: "off", "live" (messages go through), "list" (ours don't), "trying", "full" (too
-- many channels), "shut" (the game won't let us in for now) or "wait" (just logged in)
function C.state()
	if not C.on() then return "off" end
	return C.live and "live" or C.list and "list" or C.trial and "trying" or C.full and "full" or next(skip) and "shut" or "wait"
end

-- for /og channel and /og status
function C.status()
	local state
	if not C.on() then state = "off"
	elseif C.live then state = ("working (%s), messages go through; %d other players heard on it"):format(C.name(C.live), L.count(C.heard))
	elseif C.list then state = ("working as a member list (%s), our messages don't come through on it (trial accounts can't send any); %s"):format(C.name(C.list),
		not C.members and "not read yet" or C.members <= 1 and "nobody else on it yet" or (C.members - 1) .. " other players on it")
	elseif C.trial then state = "trying " .. C.name(C.trial.i)
	elseif C.full then state = "not joined: you're in too many channels"
	elseif next(skip) then state = "the game won't let us in right now; trying again later (whispers still work)"
	else state = "not joined yet" end
	local s = C.stats
	return ("hidden channel: %s. Joins %d, sent %d, came back %d, received %d, refused %d"):format(state, s.joins, s.sent, s.echoes, s.got, s.refused)
end

if CreateFrame then
	local f = CreateFrame("Frame")
	for _, ev in ipairs({ "PLAYER_LOGIN", "CHAT_MSG_ADDON", "CHAT_MSG_CHANNEL_NOTICE", "CHANNEL_PASSWORD_REQUEST" }) do pcall(f.RegisterEvent, f, ev) end
	f:SetScript("OnEvent", function(_, ev, a1, a2, a3, a4, ...)
		if ev == "CHAT_MSG_ADDON" then
			if a1 ~= P.PREFIX or a3 ~= "CHANNEL" then return end
			-- the channel's name comes 8th
			local ok, err = pcall(C.receive, a2, a4, C.which((select(4, ...))))
			if not ok then L.stats.bad = L.stats.bad + 1 L.lastError = err end
		elseif ev == "CHAT_MSG_CHANNEL_NOTICE" then
			-- its full name ("5. OpenGroupH1") comes 4th, the plain one 9th
			pcall(C.notice, a1, C.which(a4) and a4 or (select(5, ...)))
		elseif ev == "CHANNEL_PASSWORD_REQUEST" then
			-- someone locked it: no password box for the player, just the next name
			if C.which(a1) then
				pcall(C.notice, "WRONG_PASSWORD", a1)
				if StaticPopup_Hide then pcall(StaticPopup_Hide, "CHAT_CHANNEL_PASSWORD") end
			end
		elseif ev == "PLAYER_LOGIN" then
			loginAt = now()
			if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(2, function() pcall(C.step) end) end
			-- joins, leaves and notices of our channel stay out of chat, and so does anything typed in it
			local function ours(_, _, _, _, _, full, _, _, _, _, base) return (C.which(full) or C.which(base)) ~= nil end
			if ChatFrame_AddMessageEventFilter then
				for _, e in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER", "CHAT_MSG_CHANNEL_JOIN", "CHAT_MSG_CHANNEL_LEAVE" }) do
					pcall(ChatFrame_AddMessageEventFilter, e, ours)
				end
			end
		end
	end)
end
