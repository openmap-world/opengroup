# The hidden channel, offline: one Lua state per player running the real Core / Channel / Nearby code
# against a fake game server (custom channels with refusals, silent names, kicks, passwords, a limit
# per sender, member lists, whispers). "mute" is what other addon authors measured on live Forever: a send
# answers 0, the game says NOT_ALLOWED_IN_CHANNEL and nothing arrives, but the member list works. Usage: python tools/channel_sim.py OpenGroup
import os, sys
from lupa.lua51 import LuaRuntime
D = sys.argv[1]
FILES = ["Proto.lua", "Activities.lua", "Quests.lua", "Core.lua", "Channel.lua", "Scan.lua", "Nearby.lua"]
SRC = {f: open(os.path.join(D, f), encoding="utf-8").read() for f in FILES}

ENV = r'''
CLOCK = 1000
function time() return 1700000000 + math.floor(CLOCK) end
function GetTime() return CLOCK end
function date() return "" end
function UnitName() return ME end
function UnitLevel() return 58 end
function UnitClass() return "Mage", "MAGE" end
function UnitFactionGroup() return FACTION end
function GetNumGroupMembers() return 1 end
function IsInInstance() return INSTANCE == true end
function InCombatLockdown() return COMBAT == true end
function strjoin(sep, ...) return table.concat({ ... }, sep) end
function tostringall(...) return ... end
function hooksecurefunc() end
DEFAULT_CHAT_FRAME = { AddMessage = function() end }
SlashCmdList = {}
FILTERS = {}
function ChatFrame_AddMessageEventFilter(ev, f) FILTERS[ev] = f end
HIDDEN, POPUPS = {}, 0
function StaticPopup_Hide(which) if which == "CHAT_CHANNEL_PASSWORD" then POPUPS = POPUPS + 1 end end
ChatFrame1 = {}
function ChatFrame_RemoveChannel(_, name) HIDDEN[name] = true end
GREY, SELECTED = {}, nil
function GetNumDisplayChannels() return 20 end
function GetChannelDisplayInfo(i) return CHANS[i], CHANS[i] == nil, false, i, SELECTED == i and SERVER.count(CHANS[i]) or nil end
function SetSelectedDisplayChannel(i) SELECTED = i end
CHANS = {}      -- index -> name
if not NOGAMECHANNELS then CHANS[1] = "General" CHANS[2] = SHARD > 0 and "Trade " .. SHARD or "Trade" end
function GetChannelList()
  local out = {}
  for i = 1, 20 do if CHANS[i] then out[#out+1] = i out[#out+1] = CHANS[i] out[#out+1] = false end end
  return unpack(out)
end
function GetChannelName(n)
  -- (a name that refused us stays listed, greyed out, and has no number)
  if GREY[n] then return 0 end
  if type(n) == "number" then if CHANS[n] then return n, CHANS[n] end return 0 end
  for i, name in pairs(CHANS) do if name == n then return i, name end end
  return 0
end
function JoinTemporaryChannel(name) SERVER.join(ME, name) end
function LeaveChannelByName(name) SERVER.leave(ME, name) end
TICKS, AFTERS = {}, {}
C_Timer = { NewTicker = function(s, f) TICKS[#TICKS+1] = { every = s, at = CLOCK + s, f = f } return {} end,
  After = function(s, f) AFTERS[#AFTERS+1] = { at = CLOCK + s, f = f } end }
C_ChatInfo = { GetChannelRosterInfo = function(i, r) if SELECTED == i then return SERVER.member(CHANS[i], r) end end,
  RegisterAddonMessagePrefix = function() end,
  SendAddonMessage = function(p, m, ch, to) return SERVER.send(ME, m, ch, ch == "CHANNEL" and CHANS[to] or to) end }
C_FriendList = {}
FRAMES = {}
function CreateFrame() local f = { ev = {} }
  function f:RegisterEvent(e) self.ev[e] = true end
  function f:SetScript(n, h) self[n] = h end
  FRAMES[#FRAMES+1] = f return f end
function FIRE(ev, ...) for _, f in ipairs(FRAMES) do if f.ev[ev] and f.OnEvent then f.OnEvent(f, ev, ...) end end end
function RUN(t)
  CLOCK = t
  for _, k in ipairs(TICKS) do if t >= k.at then k.at = t + k.every k.f() end end
  local due = {} for i = #AFTERS, 1, -1 do if AFTERS[i].at <= t then due[#due+1] = table.remove(AFTERS, i) end end
  for _, a in ipairs(due) do a.f() end
end
'''

class World:
    def __init__(self):
        self.players, self.members, self.refuse, self.silent, self.locked = {}, {}, set(), set(), set()
        self.mute = set()
        self.kicked, self.t, self.mail = set(), 1000.0, []
        self.sent, self.tokens, self.joins = {"CHANNEL": 0, "WHISPER": 0}, {}, []
    def add(self, name, shard, channel=True, faction="Horde", old=False):
        rt = LuaRuntime()
        g = rt.globals()
        g.ME, g.FACTION, g.SHARD = name, faction, shard
        g.SERVER = rt.table(join=self.join, leave=self.leave, send=self.send,
            count=lambda n: len(self.members.get(n, ())), member=lambda n, r: sorted(self.members.get(n, ()))[int(r) - 1])
        rt.execute(ENV); g.CLOCK = self.t
        for f in FILES:
            if not (old and f == "Channel.lua"): rt.execute(SRC[f])
        # (groups from players without a chat number are for 0.6.4 and later)
        rt.execute('OpenGroup_Proto.VERSION = "0.6.4-dev"')
        rt.execute("OpenGroupDB = { nearHello = false, channel = %s }" % ("nil" if channel else "false"))
        self.players[name] = rt
        self.tokens[name] = 10.0
        rt.globals().FIRE("ADDON_LOADED", "OpenGroup"); rt.globals().FIRE("PLAYER_LOGIN")
        rt.execute("math.randomseed(%d)" % (sum(map(ord, name)) * 7919))
        return rt
    def join(self, who, name):
        self.joins.append((self.t, who, name)); self.mail.append((self.t + 1, "join", who, name))
    def leave(self, who, name): self.mail.append((self.t + 0.5, "leave", who, name))
    def send(self, who, msg, ch, to):
        if len(msg) > 255: raise Exception("message too long")
        if self.tokens[who] < 1: return 3
        self.tokens[who] -= 1
        self.sent[ch] = self.sent.get(ch, 0) + 1
        if ch == "CHANNEL":
            if to in self.refuse or who not in self.members.get(to, set()) and (who, to) not in self.kicked: return 7
            if to in self.mute:
                self.mail.append((self.t + 0.3, "muted", who, to)); return 0
            if to in self.silent or (who, to) in self.kicked: return 0
            for m in list(self.members[to]): self.mail.append((self.t + 0.3, "msg", m, who, msg, "CHANNEL", to))
        elif ch == "WHISPER" and to in self.players:
            self.mail.append((self.t + 0.3, "msg", to, who, msg, "WHISPER", None))
        return 0
    def deliver(self, m):
        kind, who = m[1], m[2]
        if who not in self.players: return
        rt = self.players[who]; g = rt.globals()
        if kind == "msg":
            _, _, _, frm, msg, ch, chan = m
            g.FIRE("CHAT_MSG_ADDON", "OpenGroup", msg, ch, frm, "", 0, 0, chan, 0)
            return
        name = m[3]
        if kind == "muted":
            g.FIRE("CHAT_MSG_CHANNEL_NOTICE", "NOT_ALLOWED_IN_CHANNEL", "", "", name, "", "", 0, 5, name); return
        if kind == "join":
            if name in self.locked: g.FIRE("CHANNEL_PASSWORD_REQUEST", name); return
            free = next(i for i in range(1, 21) if g.CHANS[i] is None)
            g.CHANS[free] = name
            full = "%d. %s" % (free, name)
            g.GREY[name] = name in self.refuse or None
            if name in self.refuse:
                g.FIRE("CHAT_MSG_CHANNEL_NOTICE", "NOT_ALLOWED_IN_CHANNEL", "", "", full, "", "", 0, free, name); return
            self.members.setdefault(name, set()).add(who)
        else:
            for i in range(1, 21):
                if g.CHANS[i] == name: g.CHANS[i] = None
            g.GREY[name] = None
            self.members.get(name, set()).discard(who)
    def run(self, seconds):
        end = self.t + seconds
        while self.t < end:
            self.t += 0.25
            for n in self.tokens: self.tokens[n] = min(10.0, self.tokens[n] + 0.25)
            due = [m for m in self.mail if m[0] <= self.t]; self.mail = [m for m in self.mail if m[0] > self.t]
            for m in due: self.deliver(m)
            for rt in list(self.players.values()): rt.globals().RUN(self.t)
    def list(self, n): return self.players[n].eval("OpenGroup.channel.list")
    def live(self, n): return self.players[n].eval("OpenGroup.channel.live")
    def ev(self, n, code): return self.players[n].eval(code)
    def errors(self):
        for n, rt in self.players.items():
            e = rt.eval("OpenGroup.lastError")
            if e: return "%s: %s" % (n, e)

bad = 0
def check(what, ok, more=""):
    global bad
    print(("PASS " if ok else "FAIL ") + what + (" " + str(more) if not ok else ""))
    bad += not ok
def post(w, n, title): w.players[n].execute('OpenGroup.post("%s", "", 7, 0, {})' % title)
def sees(w, n, who): return w.ev(n, 'OpenGroup.listings["%s"] ~= nil' % who)

# nobody knows anybody, everyone on another server: the channel alone must connect them
w = World(); names = ["Player N%d" % i for i in range(12)]
for i, n in enumerate(names): w.add(n, 40 + i)
w.run(8); check("waits for the game's own channels", not w.joins)
w.run(60)
check("everyone is on the first name", all(w.live(n) == 1 for n in names), [w.live(n) for n in names])
check("it's hidden from the chat windows", w.ev(names[0], 'HIDDEN["OpenGroupH1"] == true'))
check("its lines stay out of chat, others don't", w.ev(names[0], 'FILTERS.CHAT_MSG_CHANNEL_NOTICE(nil,"x","YOU_CHANGED","","","5. OpenGroupH1","","",0,5,"OpenGroupH1") == true and FILTERS.CHAT_MSG_CHANNEL(nil,"x","hi","","","2. Trade 47","","",0,2,"Trade 47") == false'))
post(w, names[0], "Strat run"); w.run(5)
seen = sum(bool(sees(w, n, names[0])) for n in names[1:])
check("strangers on 11 other servers see a new listing within 5 s", seen == 11, seen)
slow = []
for k in range(4):
    n = "Late L" + "abcd"[k]; w.add(n, 70 + k); t0 = w.t
    while not sees(w, n, names[0]) and w.t - t0 < 120: w.run(1)
    slow.append(round(w.t - t0)); w.run(7)
check("someone logging in later sees it within 45 s", max(slow) <= 45, slow)
print("seconds from login to the first listing:", slow)
w.players[names[0]].execute("OpenGroup.delist()"); w.run(5)
check("unlisting reaches everyone", not any(sees(w, n, names[0]) for n in names[1:] + ["Late La"]))
# the Group Finder groups of one server
w.players[names[1]].execute('''OpenGroup_Nearby.resultsAt = GetTime()
for i = 1, 20 do local n = "Fin F" .. i OpenGroup.nearby[n] = { leader = n, src = "finder", got = time(), acts = { 30 }, size = 2, need = 3 } end''')
w.run(100)
got = [w.ev(n, 'OpenGroup.count(OpenGroup.remote)') for n in names[2:] + ["Late La"]]
check("a server's 20 Group Finder groups reach everyone in one round", all(g == 20 for g in got), got)
before = dict(w.sent); w.run(600)
per = {k: round((w.sent[k] - before.get(k, 0)) / len(w.players) / 10, 2) for k in w.sent}
print("messages per player per minute when settled:", per)
check("quiet when nothing happens", per["CHANNEL"] < 3 and per["WHISPER"] < 3, per)
check("no errors", not w.errors(), w.errors())

# the first name is refused, the second is locked
w = World(); w.refuse.add("OpenGroupH1"); w.locked.add("OpenGroupH2")
for i in range(4): w.add("Walker W%d" % i, 40 + i)
w.run(150)
check("refused and locked names are passed over", all(w.live(n) == 3 for n in w.players), [w.live(n) for n in w.players])
check("no password box stays open", w.ev("Walker W0", "POPUPS >= 1"))
check("failed names are left", w.ev("Walker W0", '(function() for _, c in pairs(CHANS) do if c == "OpenGroupH1" or c == "OpenGroupH2" then return false end end return true end)()'))
w.refuse.clear(); w.run(1200)
check("back to the lowest name once it works", all(w.live(n) == 1 for n in w.players), [w.live(n) for n in w.players])
check("the higher name is left then", w.ev("Walker W0", 'GetChannelName("OpenGroupH3") == 0'))

# the game takes no messages on custom channels: everyone stays on the first name, finds each other on
# its member list and talks by whisper. Nobody's chat number shows, as in most zones
for how in ("mute", "silent"):
    w = World(); getattr(w, how).update("OpenGroupH%d" % i for i in range(1, 6))
    names = ["Mute M%s" % "abcdefghij"[i] for i in range(10)]
    for n in names: w.add(n, 0)
    w.run(150)
    check(how + ": no chat number shows", w.ev(names[0], "OpenGroup.shard()") == 0)
    check(how + ": all on the first name as a member list", all(w.list(n) == 1 and w.live(n) is None for n in names), [(w.list(n), w.live(n)) for n in names])
    check(how + ": strangers found each other", all(w.ev(n, "OpenGroup.count(OpenGroup.peers)") == 9 for n in names), [w.ev(n, "OpenGroup.count(OpenGroup.peers)") for n in names])
    check(how + ": status says so", "member list" in w.ev(names[0], "OpenGroup.channel.status()") and "9 other players" in w.ev(names[0], "OpenGroup.channel.status()"), w.ev(names[0], "OpenGroup.channel.status()"))
    post(w, names[0], "ZF"); w.run(15)
    check(how + ": a listing reaches all of them within 15 s", all(sees(w, n, names[0]) for n in names[1:]))
    check(how + ": without a chat number it isn't called your server", w.ev(names[1], '(function() local r = OpenGroup.rowOf(OpenGroup.listings["%s"], 0) return r.where end)()' % names[0]) == "other")
    w.players[names[1]].execute('OpenGroup_Nearby.resultsAt = GetTime() for i = 1, 5 do local n = "Fin F" .. i OpenGroup.nearby[n] = { leader = n, src = "finder", got = time(), acts = { 30 }, size = 2, need = 3 } end')
    w.run(200)
    got = [w.ev(n, "OpenGroup.count(OpenGroup.remote)") for n in names[2:]]
    check(how + ": Group Finder groups travel without a chat number", all(g == 5 for g in got), got)
    w.joins.clear(); b4 = w.sent["WHISPER"]; w.run(1500)
    check(how + ": it stays put", not w.joins, w.joins[:3])
    print("  %s: whispers per player per minute when settled: %.1f" % (how, (w.sent["WHISPER"] - b4) / len(names) / 25))
    getattr(w, how).clear(); w.run(2000)
    check(how + ": talks again once the game lets it", all(w.live(n) == 1 for n in names), [w.live(n) for n in names])
    check(how + ": no errors", not w.errors(), w.errors())

w = World(); w.refuse.add("OpenGroupH1"); w.add("Ann A", 41); w.run(30)
check("a refusal moves on at once", w.live("Ann A") == 2, w.live("Ann A"))

# nothing works at all: whispers carry on, and the game isn't asked over and over
w = World(); w.refuse.update("OpenGroupH%d" % i for i in range(1, 6))
a, b = w.add("Ann A", 41), w.add("Bob B", 42)
a.execute('OpenGroup.addPeer("Bob B", 42, 58)'); w.run(60); post(w, "Ann A", "UBRS"); w.run(100)
check("with every name refused, whispers still deliver", w.live("Ann A") is None and sees(w, "Bob B", "Ann A"))
w.joins.clear(); w.run(3600)
mine = [j for j in w.joins if j[1] == "Ann A"]
check("at most 30 tries an hour then", 0 < len(mine) <= 30, len(mine))

# a loading screen drops the channel; a kick gives no notice, only silence
w = World()
for n, s in (("Ann A", 41), ("Bob B", 42)): w.add(n, s)
w.run(60); w.leave("Ann A", "OpenGroupH1"); w.run(40)
check("dropped by a loading screen: joined again", w.live("Ann A") == 1)
w.kicked.add(("Ann A", "OpenGroupH1")); w.members["OpenGroupH1"].discard("Ann A"); w.run(300)
w.kicked.clear(); w.run(2200)
check("kicked without a word: gets back in", w.live("Ann A") == 1, w.live("Ann A"))
# in an instance nothing is judged
w.players["Bob B"].globals().INSTANCE = True; n0 = len(w.joins); w.silent.add("OpenGroupH1"); w.run(900)
check("in an instance nothing is joined or given up", w.live("Bob B") == 1 and not [j for j in w.joins[n0:] if j[1] == "Bob B"])

# a player with the channel off and one with an OpenGroup that has no channel
w = World()
w.add("New N", 41); w.add("Off O", 42, channel=False); w.add("Old O", 43, old=True); w.add("New M", 44)
w.players["New N"].execute('OpenGroup.addPeer("Off O", 42, 58) OpenGroup.addPeer("Old O", 43, 58)')
w.run(60); post(w, "New N", "BRD"); w.run(20)
check("players without the channel still get listings by whisper", sees(w, "Off O", "New N") and sees(w, "Old O", "New N"))
check("the one on it doesn't need a whisper", sees(w, "New M", "New N") and w.ev("New N", 'OpenGroup.channel.hears("New M") and not OpenGroup.channel.hears("Old O")'))
check("turned off, it never joins", not [j for j in w.joins if j[1] == "Off O"])
w.players["New N"].execute("OpenGroupDB.channel = false"); w.run(5)
check("turning it off leaves it", w.live("New N") is None and w.ev("New N", 'GetChannelName("OpenGroupH1") == 0'))

# nobody can list or unlist in someone else's name there
w = World()
for n, s in (("Ann A", 41), ("Bob B", 42), ("Eve E", 43)): w.add(n, s)
w.run(60); post(w, "Ann A", "Scholo"); w.run(5)
w.run(35)
w.players["Bob B"].execute('GONE = false local r = OpenGroup.channel.receive OpenGroup.channel.receive = function(...) r(...) if not OpenGroup.listings["Ann A"] then GONE = true end end')
w.players["Eve E"].execute('OpenGroup.sendChannel("U1;Ann A;99999") OpenGroup.sendChannel(OpenGroup_Proto.listing({ leader = "Bob B", seq = 5, shard = 42, level = 60, size = 1, age = 0, hops = 0, class = "MAGE", need = 1, cat = 0, acts = {}, title = "fake", note = "" }))')
w.run(5)
check("a listing always carries its sender's name", sees(w, "Bob B", "Ann A") and not w.ev("Bob B", "GONE") and not sees(w, "Ann A", "Bob B") and sees(w, "Ann A", "Eve E"))
# factions
w = World(); w.add("Hor H", 41); w.add("All A", 42, faction="Alliance"); w.run(60)
check("each faction has its own", w.members.get("OpenGroupH1") == {"Hor H"} and w.members.get("OpenGroupA1") == {"All A"})
check("no errors at the end", not w.errors(), w.errors())
print("channel sim: " + ("ALL OK" if not bad else "%d FAILED" % bad))
sys.exit(1 if bad else 0)
