-- The OpenGroup window, laid out like the game's own Looking For Group window: a portrait frame with
-- side tabs (Browse, List a group, Network), Category / activity dropdowns, Groups and Players
-- sections, round role buttons, category banners and a typed dungeon search.
local L = OpenGroup
local P = OpenGroup_Proto
local A = OpenGroup_Activities
local W = OpenGroup_Widgets
local Q = OpenGroup_Quests
local SUMMON_ICON = "Interface\\Icons\\Spell_Shadow_Twilight"
local BGQ_ICON = (UnitFactionGroup("player") == "Horde") and "Interface\\Icons\\INV_BannerPVP_01" or "Interface\\Icons\\INV_BannerPVP_02"
local function isBGQ(cat) return P.isBGQ(cat) end
local function bgNames(l)
	local out = {}
	for _, id in ipairs(l.acts or {}) do out[#out + 1] = A.name(id) or "?" end
	if #out == 0 then out[1] = (l.title ~= "" and l.title) or "a battleground" end
	return table.concat(out, ", ")
end
local function coins(copper)
	if not copper or copper <= 0 then return "Free" end
	if GetCoinTextureString then return GetCoinTextureString(copper) end
	return ("%dg %ds"):format(math.floor(copper / 10000), math.floor(copper / 100) % 100)
end
local GOLD, GREY, GREEN, WHITE = W.GOLD, W.GREY, W.GREEN, W.WHITE

local WIDTH, HEIGHT = 600, 660
local ROW_H, HEAD_H = 46, 30
local COMPACT_ROW_H, COMPACT_HEAD_H = 24, 26
local ROLES = { P.TANK, P.HEALER, P.DAMAGE }

local function has(bits, b) return (bits or 0) % (b * 2) >= b end
local function ago(sec) sec = math.max(0, sec) return sec < 60 and (sec .. "s") or (math.floor(sec / 60) .. "m") end
-- (the game builds the Filter menu once while this file loads, before the saved settings exist)
local function db() return OpenGroupDB or {} end
-- the roles we play: our solo listing's, else the ones last picked for a solo listing (0 = let
-- our class decide)
local function myRoles()
	if L.mine and GetNumGroupMembers() <= 1 then return L.mine.need or 0 end
	local d = db() and db().draft
	return type(d) == "table" and P.int(d.need, 0, 7) or 0
end
-- the open spot we'd fit best, or nil
local function myFit(spots)
	if GetNumGroupMembers() > 1 then return nil end
	local i = P.bestSpot(spots, select(2, UnitClass("player")), UnitLevel("player"), myRoles())
	return i
end

-- --------------------------------------------------------------------------------------------
-- frame

local win = CreateFrame("Frame", "OpenGroupFrame", UIParent, "PortraitFrameTemplate")
win:SetSize(WIDTH, HEIGHT)
win:SetPoint("CENTER")
win:SetFrameStrata("HIGH")
win:SetToplevel(true)
win:SetMovable(true)
win:SetClampedToScreen(true)
win:EnableMouse(true)
win:RegisterForDrag("LeftButton")
win:SetScript("OnDragStart", win.StartMoving)
local function savePlace()
	local x, y = win:GetCenter()
	local ux, uy = UIParent:GetCenter()
	if x and ux then db().pos = { x - ux, y - uy } end
end
win:SetScript("OnDragStop", function(self)
	self:StopMovingOrSizing()
	savePlace()
end)

-- drag the bottom-right corner to resize; the default size is also the smallest
local MAX_W, MAX_H = 1100, 1000
win:SetResizable(true)
if win.SetResizeBounds then win:SetResizeBounds(WIDTH, HEIGHT, MAX_W, MAX_H)
elseif win.SetMinResize then win:SetMinResize(WIDTH, HEIGHT) win:SetMaxResize(MAX_W, MAX_H) end
local grip = CreateFrame("Button", nil, win)
grip:SetSize(16, 16)
grip:SetPoint("BOTTOMRIGHT", -4, 4)
grip:SetFrameLevel(win:GetFrameLevel() + 30)
grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
grip:SetScript("OnMouseDown", function(_, button)
	if button ~= "LeftButton" then return end
	-- pin the top-left corner first: sizing a frame anchored by its centre grows it both ways at once
	local l, t = win:GetLeft(), win:GetTop()
	if l and t then win:ClearAllPoints() win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t) end
	win.sizing = true
	win:StartSizing("BOTTOMRIGHT")
end)
grip:SetScript("OnMouseUp", function()
	win:StopMovingOrSizing()
	win.sizing = nil
	-- lay out once at the new size (not on every pixel of the drag)
	if win.afterSizing then win.afterSizing() end
	if db().tab == "chat" and L.onChange then L.onChange() end   -- its cards wrap to the width
	local w, h = win:GetSize()
	if w and h then db().size = { math.floor(w + 0.5), math.floor(h + 0.5) } end
	savePlace()
end)
local function restoreSize()
	local sz = db().size
	local w, h = type(sz) == "table" and tonumber(sz[1]), type(sz) == "table" and tonumber(sz[2])
	if w and h and w == w and h == h then
		win:SetSize(math.min(math.max(w, WIDTH), MAX_W), math.min(math.max(h, HEIGHT), MAX_H))
	end
end
win:Hide()
tinsert(UISpecialFrames, "OpenGroupFrame")
if win.SetTitle then win:SetTitle("OpenGroup  |cff9d9d9d" .. L.VERSION .. "|r") end
pcall(function() win:SetPortraitToAsset(L.ICON) end)
if win.CloseButton then win.CloseButton:SetScript("OnClick", function() win:Hide() end) end

-- the body well every tab draws into (the Group Finder's inset, below a header strip)
local HEADER_H = 84
local body = CreateFrame("Frame", nil, win, "InsetFrameTemplate")
body:SetPoint("TOPLEFT", 4, -(24 + HEADER_H))
body:SetPoint("BOTTOMRIGHT", -6, 40)
-- the game's Group Finder look (read off its window with /og art): a header strip behind the top
-- of each page, and the inset's own background and ornate border. Kept as the template is where
-- the client lacks them.
if W.hasAtlas("groupfinder-background") and W.hasAtlas("common-insideframe") then
	if body.Bg then body.Bg:Hide() end
	if body.NineSlice then body.NineSlice:Hide() end
	body.customBG = body:CreateTexture(nil, "BACKGROUND")
	body.customBG:SetPoint("TOPLEFT", 2, -3)
	body.customBG:SetPoint("BOTTOMRIGHT", -2, 3)
	body.customBG:SetAtlas("groupfinder-background")
	body.border = body:CreateTexture(nil, "BORDER")
	body.border:SetPoint("TOPLEFT", 0, 0)
	body.border:SetPoint("BOTTOMRIGHT", 0, 0)
	body.border:SetAtlas("common-insideframe")
end
local strip = win:CreateTexture(nil, "BORDER")
strip:SetPoint("TOPLEFT", 2, -21)
strip:SetPoint("BOTTOMRIGHT", body, "TOPRIGHT", 4, -2)
if W.hasAtlas("groupfinder-roles-background") then strip:SetAtlas("groupfinder-roles-background") else strip:Hide() end

local pages, tabs = {}, {}
local function page(key)
	local header = CreateFrame("Frame", nil, win)
	header:SetPoint("TOPLEFT", 60, -24)
	header:SetPoint("TOPRIGHT", -8, -24)
	header:SetHeight(HEADER_H)
	local content = CreateFrame("Frame", nil, body)
	content:SetPoint("TOPLEFT", 0, 0)
	content:SetPoint("BOTTOMRIGHT", 0, 0)
	local footer = CreateFrame("Frame", nil, win)
	footer:SetPoint("BOTTOMLEFT", 6, 6)
	footer:SetPoint("BOTTOMRIGHT", -24, 6)
	footer:SetHeight(30)
	local pg = { key = key, header = header, content = content, footer = footer }
	pages[key] = pg
	return pg
end

-- while listed, the queued banner sits at the top of the body and every page starts below it
local QBAR_H = 0
local function placeContent()
	for _, pg in pairs(pages) do
		pg.content:ClearAllPoints()
		pg.content:SetPoint("TOPLEFT", 0, -QBAR_H)
		pg.content:SetPoint("BOTTOMRIGHT", 0, 0)
	end
end

local function showPage(key)
	body:SetPoint("TOPLEFT", 4, -(24 + (pages[key].headerH or HEADER_H)))
	body:SetPoint("BOTTOMRIGHT", -6, pages[key].bodyBottom or 40)
	for k, pg in pairs(pages) do
		local on = k == key
		pg.header:SetShown(on) pg.content:SetShown(on) pg.footer:SetShown(on)
		if tabs[k] and tabs[k].SetChecked then tabs[k]:SetChecked(on) end
	end
	local changed = db().tab ~= key
	db().tab = key
	if pages[key].onShow then pages[key].onShow() end
	if changed and win:IsShown() then
		W.fadeIn(pages[key].header, 0.2) W.fadeIn(pages[key].content, 0.25)
		W.sound("IG_CHARACTER_INFO_TAB")
	end
end

-- side tabs, the game's own (LargeSideTabButtonTemplate), with a plain fallback
local function sideTab(key, icon, tip, prev)
	local ok, t = pcall(CreateFrame, "Frame", nil, win, "LargeSideTabButtonTemplate")
	if ok and t and t.Icon then
		t.Icon:SetTexture(icon)
		t.Icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		t.Icon:SetSize(30, 30)
		if t.SetFillToInterior then t:SetFillToInterior(true) end
		t.tooltipText = tip
		t:SetCustomOnMouseUpHandler(function(_, button, up) if button == "LeftButton" and up then showPage(key) end end)
	else
		t = CreateFrame("CheckButton", nil, win)
		t:SetSize(40, 40)
		local tex = t:CreateTexture(nil, "ARTWORK") tex:SetAllPoints() tex:SetTexture(icon)
		t:SetCheckedTexture("Interface\\Buttons\\CheckButtonHilight", "ADD")
		t:SetScript("OnClick", function() showPage(key) end)
		t:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_RIGHT") GameTooltip:SetText(tip) GameTooltip:Show() end)
		t:SetScript("OnLeave", GameTooltip_Hide)
	end
	if prev then t:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -4) else t:SetPoint("TOPLEFT", win, "TOPRIGHT", 0, -60) end
	tabs[key] = t
	return t
end

-- --------------------------------------------------------------------------------------------
-- BROWSE

local browse = page("browse")
browse.headerH = 66
browse.header:SetHeight(66)
local filterCat = nil         -- category id, nil = all
local filterActs = {}         -- [activityID] = true
local selected = nil          -- leader name of the selected row
local collapsed = {}          -- ["groups"|"players"] = true
local asked = {}              -- [leader] = true

-- Search: the game's red button. One click = one Group Finder search (the category Browse is
-- filtered to, else dungeons and the rest in turn), and it asks the OpenGroup players you know
-- what's listed. Reads "Search Group Finder" while its results are missing or old.
local refreshBtn = CreateFrame("Button", nil, browse.header, "UIPanelButtonTemplate")
refreshBtn:SetSize(156, 24)
refreshBtn:SetText("Search Group Finder")
-- (the search is the first thing the click does: the game only takes it straight from one)
function browse.searchClick()
	-- one click-only call per click: the Group Finder search, else (too soon) a /who
	-- picked activities: search for exactly those (one category a search: the first one's)
	local cat, acts = filterCat, nil
	for _, id in ipairs(browse.pickedActivities()) do
		local i = A.get(id)
		if i and i.cat and (cat == nil or i.cat == cat) then cat = i.cat acts = acts or {} acts[#acts + 1] = id end
	end
	L.scan.auto(true, true, true, cat, acts)
	L.askAll()
	L.onChange()
	W.sound("U_CHAT_SCROLL_BUTTON")
end
refreshBtn:SetScript("OnClick", function() browse.searchClick() end)
refreshBtn:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
	GameTooltip:SetText(self:GetText())
	GameTooltip:AddLine("Searches the game's Group Finder on your server, one category per click, and asks the OpenGroup players you know what's listed. The game only lets addons search when you click.", 1, 1, 1, true)
	GameTooltip:Show()
end)
refreshBtn:SetScript("OnLeave", GameTooltip_Hide)

-- two rows: the search box and Search Group Finder; under them the switches people use most (groups or
-- players, your level or all, rows or cards) and the Filter menu for the rest, with a red X while any
-- of its filters is set.
browse.WHERE = { { "all", "All" }, { "other", "Other servers" }, { "mine", "Your server" }, { "finder", "Group Finder" }, { "chat", "LFG chat" }, { "og", "OpenGroup players" } }
browse.GROUPS = { { "act", "Activity" }, { "shard", "Server" }, { "off", "Off" } }
browse.search = ""
browse.HEADER_H = 66

function browse.filtersActive()
	local d = db() or {}
	return filterCat ~= nil or next(filterActs) ~= nil or (d.where or "all") ~= "all"
end
-- a section header clicked: only that activity (again: all of them); shift: add it to the ones shown
function browse.pickActivity(id, add)
	if add then
		filterActs[id] = (not filterActs[id]) or nil
	else
		local only = filterActs[id] and next(filterActs, nil) == id and next(filterActs, id) == nil
		filterActs = {}
		if not only then filterActs[id] = true end
	end
	collapsed = {}
	W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	L.onChange()
end
function browse.clearActivities() filterActs = {} L.onChange() end
function browse.pickedActivities()
	local out = {}
	for id in pairs(filterActs) do out[#out + 1] = id end
	table.sort(out)
	return out
end
-- show this player's listing in Browse: selected, its section open, scrolled to; false if there's none
function browse.focus(name)
	name = L.short(name)
	if not (L.listings[name] or L.nearby[name] or (L.remote and L.remote[name])) then return false end
	selected = name
	collapsed = {}
	if not win:IsShown() then win:Show() end
	showPage("browse")
	L.onChange()
	local b = browse.box
	if b and b.ScrollToElementDataByPredicate then
		pcall(b.ScrollToElementDataByPredicate, b, function(d) return d.l and d.l.leader == name end, ScrollBoxConstants and ScrollBoxConstants.AlignCenter)
	end
	return true
end
function browse.setShow(kind)
	db().showKind = kind
	if browse.showBtn then browse.showBtn:Paint() end
	L.onChange()
end
function browse.resetFilters()
	filterCat, filterActs = nil, {}
	db().where = "all"
	W.sound("IG_MAINMENU_OPTION_CHECKBOX_OFF")
	L.onChange()
end
-- the menu; submenus where the client's menus have them, else titled sections
function browse.buildFilter(root)
	local function section(text)
		if root.CreateButton then
			local ok, b = pcall(root.CreateButton, root, text)
			if ok and type(b) == "table" and b.CreateRadio then return b end
		end
		if root.CreateTitle then root:CreateTitle(text) end
		return root
	end
	local c = section("Category")
	c:CreateRadio("All categories", function() return filterCat == nil end, function() filterCat = nil filterActs = {} L.onChange() end)
	for _, cat in ipairs(A.load()) do
		c:CreateRadio(cat.name, function() return filterCat == cat.id end, function() filterCat = cat.id filterActs = {} L.onChange() end)
	end
	local a = section("Activity")
	if a ~= root and a.SetScrollMode then pcall(a.SetScrollMode, a, 420) end
	local lvl = UnitLevel("player")
	-- (buttons inside this scrolling submenu drew on top of each other on Forever: the quick picks
	-- live in the activity picker, opened by its own entry below the submenu)
	for _, cat in ipairs(A.load()) do
		if (not filterCat or cat.id == filterCat) and #cat.acts > 0 then
			if not filterCat and a.CreateTitle then a:CreateTitle(cat.name) end
			for _, id in ipairs(cat.acts) do
				a:CreateCheckbox(W.levelText(id, lvl), function() return filterActs[id] == true end,
					function() filterActs[id] = (not filterActs[id]) or nil L.onChange() end)
			end
		end
	end
	if root.CreateButton then
		root:CreateButton("Pick activities (press and drag)...", function() if browse.openActivityPicker then browse.openActivityPicker() end end)
	end
	local w = section("Where")
	for _, o in ipairs(browse.WHERE) do
		w:CreateRadio(o[2], function() return (db().where or "all") == o[1] end, function()
			db().where = o[1]
			if o[1] == "finder" or o[1] == "chat" or o[1] == "all" then db().nearby = nil end
			L.onChange()
		end)
	end
	-- the Group Finder search's languages (Search sends them; results don't say which they are)
	local Nb = OpenGroup_Nearby
	local lg = section("Language")
	lg:CreateCheckbox("All languages", function() return Nb.allLanguages() end, function() db().langAll = not Nb.allLanguages() L.onChange() end)
	local locked = Nb.lockedLanguages()
	for _, code in ipairs(Nb.offeredLanguages()) do
		if locked[code] then
			lg:CreateCheckbox(Nb.languageName(code) .. GREY .. " (always)|r", function() return true end, function() end)
		else
			lg:CreateCheckbox(Nb.languageName(code), function() return Nb.allLanguages() or (type(db().langs) == "table" and db().langs[code] == true) end, function()
				if Nb.allLanguages() then
					-- unticking one from All: keep the rest
					db().langAll = false
					db().langs = {}
					for _, c2 in ipairs(Nb.offeredLanguages()) do if c2 ~= code then db().langs[c2] = true end end
				else
					db().langs = type(db().langs) == "table" and db().langs or {}
					db().langs[code] = (not db().langs[code]) or nil
				end
				L.onChange()
			end)
		end
	end
	local g = section("Group by")
	for _, o in ipairs(browse.GROUPS) do
		g:CreateRadio(o[2], function() return (db().groupBy or "act") == o[1] end, function() db().groupBy = o[1] collapsed = {} L.onChange() end)
	end
	if root.CreateDivider then root:CreateDivider() end
	root:CreateCheckbox("Compact rows", function() return db().compact == true end, function() db().compact = not db().compact L.onChange() end)
end

local searchBox = CreateFrame("EditBox", nil, browse.header, "SearchBoxTemplate")
searchBox:SetHeight(22)
searchBox:SetAutoFocus(false)
W.hint(searchBox, "Search a dungeon, player or note")
searchBox:HookScript("OnTextChanged", function(self)
	local t = (self:GetText() or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	if t ~= browse.search then browse.search = t L.onChange() end
end)
searchBox:SetScript("OnEnterPressed", searchBox.ClearFocus)
browse.searchBox = searchBox

local okF, filterBtn = pcall(CreateFrame, "DropdownButton", nil, browse.header, "WowStyle1FilterDropdownTemplate")
if okF and filterBtn and filterBtn.SetupMenu then
	filterBtn:SetupMenu(function(_, root) browse.buildFilter(root) end)
	if filterBtn.SetIsDefaultCallback then filterBtn:SetIsDefaultCallback(function() return not browse.filtersActive() end) end
	if filterBtn.SetDefaultCallback then filterBtn:SetDefaultCallback(browse.resetFilters) end
else
	filterBtn = W.dropdown(browse.header, 94, "Filter", browse.buildFilter)
end
filterBtn:SetWidth(94)
-- the red X to clear filters, where the template doesn't bring its own
if not filterBtn.ResetButton then
	local x = CreateFrame("Button", nil, filterBtn)
	x:SetSize(18, 18)
	x:SetPoint("CENTER", filterBtn, "TOPRIGHT", -4, -4)
	x:SetFrameLevel(filterBtn:GetFrameLevel() + 5)
	if W.hasAtlas("auctionhouse-ui-filter-redx") then x:SetNormalAtlas("auctionhouse-ui-filter-redx")
	else x.t = x:CreateFontString(nil, "OVERLAY", "GameFontNormal") x.t:SetPoint("CENTER") x.t:SetText("|cffff4040x|r") end
	x:SetScript("OnClick", browse.resetFilters)
	x:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_TOP") GameTooltip:SetText("Clear filters") GameTooltip:Show() end)
	x:SetScript("OnLeave", GameTooltip_Hide)
	x:Hide()
	browse.filterX = x
end
browse.filterBtn = filterBtn

refreshBtn:ClearAllPoints()
refreshBtn:SetPoint("TOPRIGHT", -2, -6)
filterBtn:SetPoint("TOPRIGHT", -2, -37)
searchBox:SetPoint("LEFT", browse.header, "TOPLEFT", 12, -18)
searchBox:SetPoint("RIGHT", refreshBtn, "LEFT", -10, 0)

-- shift-clicked quest: only people on it
local questFilter = nil
local chip = CreateFrame("Button", nil, browse.header)
chip:Hide()


-- the activities picked (a section header clicked, or the Filter menu), with an x to clear them
browse.actLine = CreateFrame("Frame", nil, browse.content)
browse.actLine:SetHeight(26)
browse.actLine.bg = browse.actLine:CreateTexture(nil, "BACKGROUND")
browse.actLine.bg:SetAllPoints()
W.gradient(browse.actLine.bg, 0.3, 0.22, 0.08, 0.95, 0.16, 0.11, 0.05, 0.95)
W.edge(browse.actLine, 0.62, 0.48, 0.22, 1)
browse.actLine.text = browse.actLine:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
browse.actLine.text:SetPoint("LEFT", 8, 0)
browse.actLine.text:SetPoint("RIGHT", -26, 0)
browse.actLine.text:SetJustifyH("LEFT")
browse.actLine.text:SetWordWrap(false)
browse.actLine.x = CreateFrame("Button", nil, browse.actLine, "UIPanelCloseButton")
browse.actLine.x:SetSize(22, 22)
browse.actLine.x:SetPoint("RIGHT", 0, 0)
browse.actLine.x:SetScript("OnClick", function() if browse.clearActivities then browse.clearActivities() end end)
browse.actLine:Hide()

local box = CreateFrame("Frame", nil, browse.content, "WowScrollBoxList")
browse.box = box
box:SetPoint("TOPLEFT", 6, -24)
box:SetPoint("BOTTOMRIGHT", -24, 6)

-- the column headers above the list: click one to sort by it, again to reverse, a third time for
-- the default order (what suits you best first)
browse.COL_LABELS = { cls = "", lvl = "Lvl", leader = "Leader", act = "Activity", levels = "Levels", size = "Size", needs = "Group", where = "Where", age = "Age" }
browse.colHead = CreateFrame("Frame", nil, browse.content)
browse.colHead:SetHeight(18)
browse.colButtons = {}
for _, c in ipairs(L.COLUMNS) do
	if c.key ~= "cls" then
		local b = CreateFrame("Button", nil, browse.colHead)
		b:SetHeight(18)
		b.text = b:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
		b.text:SetPoint("LEFT", 0, 0)
		b.text:SetText(browse.COL_LABELS[c.key])
		b.arrow = b:CreateTexture(nil, "ARTWORK")
		b.arrow:SetSize(9, 8)
		b.arrow:SetPoint("LEFT", b.text, "RIGHT", 3, 0)
		b.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
		b.arrow:Hide()
		b.hl = b:CreateTexture(nil, "HIGHLIGHT")
		b.hl:SetAllPoints()
		b.hl:SetColorTexture(1, 0.82, 0, 0.08)
		b.key = c.key
		b:SetScript("OnClick", function(self)
			local d = db()
			if d.sortKey ~= self.key then d.sortKey, d.sortDesc = self.key, false
			elseif not d.sortDesc then d.sortDesc = true
			else d.sortKey, d.sortDesc = nil, nil end
			W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			L.onChange()
		end)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText("Sort by " .. browse.COL_LABELS[self.key]:lower())
			GameTooltip:AddLine("Click again to reverse, a third time to go back to what suits you best.", 1, 1, 1, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", GameTooltip_Hide)
		browse.colButtons[c.key] = b
	end
end
-- the row's inside starts 10 px in; the headers line up with it
function browse.layoutColumns(cols)
	for key, b in pairs(browse.colButtons) do
		local at = cols.at[key]
		if key == "lvl" and cols.at.cls then at = { x = cols.at.cls.x, w = cols.at.cls.w + L.COL_GAP + cols.at.lvl.w } end
		if at then
			b:ClearAllPoints()
			b:SetPoint("LEFT", browse.colHead, "LEFT", 10 + at.x, 0)
			b:SetWidth(math.max(12, at.w))
			b:Show()
		else
			b:Hide()
		end
		local on = db().sortKey == key
		b.text:SetTextColor(on and 1 or 0.85, on and 1 or 0.72, on and 1 or 0.3)
		b.arrow:SetShown(on)
		if on then if db().sortDesc then b.arrow:SetTexCoord(0, 0.5625, 1, 0) else b.arrow:SetTexCoord(0, 0.5625, 0, 1) end end
	end
end

-- the quest card: when a quest is picked (shift-click), it sits above the list like a page from
-- the quest log: the quest's level and name in its difficulty colour, your objectives, how many
-- people are on it, and a button to list yourself for it
local qcard = CreateFrame("Frame", nil, browse.content)
qcard:SetPoint("TOPLEFT", 8, -8)
qcard:SetPoint("TOPRIGHT", -8, -8)
qcard:SetHeight(76)
qcard.bg = qcard:CreateTexture(nil, "BACKGROUND")
qcard.bg:SetAllPoints()
W.gradient(qcard.bg, 0.22, 0.17, 0.08, 0.97, 0.1, 0.08, 0.04, 0.97)
qcard.border = CreateFrame("Frame", nil, qcard, BackdropTemplateMixin and "BackdropTemplate" or nil)
qcard.border:SetPoint("TOPLEFT", -5, 5) qcard.border:SetPoint("BOTTOMRIGHT", 5, -5)
if qcard.border.SetBackdrop then
	qcard.border:SetBackdrop({ edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 16 })
	qcard.border:SetBackdropBorderColor(0.8, 0.65, 0.4, 1)
end
qcard.icon = qcard:CreateTexture(nil, "ARTWORK")
qcard.icon:SetSize(32, 32)
qcard.icon:SetPoint("TOPLEFT", 10, -10)
qcard.icon:SetTexture("Interface\\GossipFrame\\ActiveQuestIcon")
qcard.title = qcard:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
qcard.title:SetPoint("TOPLEFT", qcard.icon, "TOPRIGHT", 8, -2)
qcard.title:SetJustifyH("LEFT")
qcard.title:SetWordWrap(false)
qcard.objs = qcard:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
qcard.objs:SetPoint("TOPLEFT", qcard.title, "BOTTOMLEFT", 0, -5)
qcard.objs:SetJustifyH("LEFT")
qcard.objs:SetSpacing(2)
qcard.close = CreateFrame("Button", nil, qcard, "UIPanelCloseButton")
qcard.close:SetSize(24, 24)
qcard.close:SetPoint("TOPRIGHT", -2, -2)
qcard.list = CreateFrame("Button", nil, qcard, "UIPanelButtonTemplate")
qcard.list:SetSize(130, 22)
qcard.list:SetPoint("BOTTOMRIGHT", -10, 8)
qcard.list:SetText("List me for it")
-- a quest just accepted, offered: show the groups for it only when asked
qcard.show = CreateFrame("Button", nil, qcard, "UIPanelButtonTemplate")
qcard.show:SetSize(150, 22)
qcard.show:SetPoint("RIGHT", qcard.list, "LEFT", -6, 0)
qcard.show:SetText("Show groups for it")
qcard.count = qcard:CreateFontString(nil, "ARTWORK", "GameFontNormal")
qcard.count:SetPoint("BOTTOMRIGHT", qcard.list, "TOPRIGHT", 0, 6)
qcard.title:SetPoint("RIGHT", qcard.close, "LEFT", -6, 0)
qcard.objs:SetPoint("RIGHT", qcard.show, "LEFT", -10, 0)
qcard:Hide()
local bar = CreateFrame("EventFrame", nil, browse.content, "MinimalScrollBar")
bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, 0)
bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 6, 0)

local emptyArt = browse.content:CreateTexture(nil, "ARTWORK")
emptyArt:SetSize(72, 72)
emptyArt:SetPoint("CENTER", 0, 92)
emptyArt:SetTexture(L.ICON)
emptyArt:SetDesaturated(true)
emptyArt:SetAlpha(0.35)
W.pulse(emptyArt, 0.12, 1.6):Play()
-- in the empty list: the same search, in reach
local emptySearch = CreateFrame("Button", nil, browse.content, "UIPanelButtonTemplate")
emptySearch:SetSize(170, 26)
emptySearch:SetText("Search Group Finder")
emptySearch:SetScript("OnClick", function() browse.searchClick() end)
emptySearch:Hide()
browse.emptySearch = emptySearch
-- and the /who that finds OpenGroup players on every server (the same as Settings' Find players)
local emptyWho = CreateFrame("Button", nil, browse.content, "UIPanelButtonTemplate")
emptyWho:SetSize(170, 26)
emptyWho:SetText("Find OpenGroup players")
emptyWho:SetScript("OnClick", function() L.scan.click() end)
emptyWho:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
	GameTooltip:SetText(self:GetText())
	GameTooltip:AddLine("Runs one /who, which sees players on every server, and says a hidden hello to the names it finds. Only OpenGroup players answer. Each click asks the next level range.", 1, 1, 1, true)
	if L.scan.status then GameTooltip:AddLine(L.scan.status, 1, .82, 0, true) end
	GameTooltip:Show()
end)
emptyWho:SetScript("OnLeave", GameTooltip_Hide)
emptyWho:Hide()
browse.emptyWho = emptyWho
-- with a dungeon picked: make the group yourself
browse.emptyMake = CreateFrame("Button", nil, browse.content, "UIPanelButtonTemplate")
browse.emptyMake:SetSize(170, 26)
browse.emptyMake:SetText("Make a group")
browse.emptyMake:SetScript("OnClick", function()
	local acts = browse.pickedActivities()
	local i = acts[1] and A.get(acts[1])
	if i then browse.needMake({ acts = acts, quests = {}, cat = i.cat }) end
end)
browse.emptyMake:Hide()
local empty = browse.content:CreateFontString(nil, "ARTWORK", "GameFontDisable")
empty:SetPoint("CENTER", 0, 20)
empty:SetWidth(400)
empty:SetSpacing(4)

local function listingTitle(l) return L.titleOf(l) end

-- Listings that fit what we're listed for: the same dungeon (any overlap), the same quest, or the
-- same Custom title. A group leader sees matching players; a solo player sees matching groups.
local function sameThing(m, l)
	if (m.quest or 0) > 0 then return l.quest == m.quest end
	for _, a in ipairs(m.acts or {}) do for _, b in ipairs(l.acts or {}) do if a == b then return true end end end
	if #(m.acts or {}) == 0 and (m.title or "") ~= "" then return (l.title or ""):lower() == m.title:lower() end
	return false
end
local function iAmLeader() return GetNumGroupMembers() > 1 end
local function matchesMine(l)
	local m = L.mine
	if not m or m.cat == P.SUMMON_CAT or l.cat == P.SUMMON_CAT or L.isMe(l.leader) then return false end
	-- battleground queues: offers match requests for the same battleground, and the other way round
	if isBGQ(m.cat) or isBGQ(l.cat) then
		if not (isBGQ(m.cat) and isBGQ(l.cat) and m.cat ~= l.cat) then return false end
		if #(m.acts or {}) == 0 or #(l.acts or {}) == 0 then return true end
		return sameThing(m, l)
	end
	if iAmLeader() ~= (l.size <= 1) then return false end   -- leaders want players, players want groups
	return sameThing(m, l)
end
-- does this listing bring (or want) a role we want (or bring)?
local function roleFit(l)
	local m = L.mine
	if not m then return false end
	for _, r in ipairs(ROLES) do if has(m.need, r) and has(l.need, r) then return true end end
	return false
end

local function buildRow(row)
	-- header parts: the profession-window bar (dark brown, bronze edge, gold title, minus/plus)
	row.head = CreateFrame("Frame", nil, row)
	row.head:SetPoint("TOPLEFT", 2, -3) row.head:SetPoint("BOTTOMRIGHT", -2, 3)
	W.bar(row.head)
	row.headText = row.head:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	row.headText:SetPoint("LEFT", 12, 0)
	row.headText:SetPoint("RIGHT", -40, 0)
	row.headText:SetJustifyH("LEFT")
	row.headText:SetWordWrap(false)
	row.headSign = row.head:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
	row.headSign:SetPoint("RIGHT", -14, 1)
	row.headBar = row.head:CreateTexture(nil, "ARTWORK")
	row.headBar:SetSize(18, 4)
	row.headBar:SetPoint("RIGHT", -14, 0)
	row.headBar:SetColorTexture(1, 0.82, 0, 1)
	row.headBar2 = row.head:CreateTexture(nil, "ARTWORK")
	row.headBar2:SetSize(4, 18)
	row.headBar2:SetPoint("CENTER", row.headBar, "CENTER")
	row.headBar2:SetColorTexture(1, 0.82, 0, 1)
	-- the - / + at the right folds the section; the rest of the bar picks the activity
	row.headFold = CreateFrame("Button", nil, row.head)
	row.headFold:SetSize(40, 26)
	row.headFold:SetPoint("RIGHT", 0, 0)
	row.headFold:SetScript("OnClick", function()
		local d = row.data
		if d and d.header then collapsed[d.header] = not collapsed[d.header] W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON") L.onChange() end
	end)
	row.headFold:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_TOP") GameTooltip:SetText("Fold this section") GameTooltip:Show() end)
	row.headFold:SetScript("OnLeave", GameTooltip_Hide)
	-- listing parts: a dark panel with a thin edge, warm and gold-underlined when selected
	row.panel = CreateFrame("Frame", nil, row)
	row.panel:SetPoint("TOPLEFT", 2, -2) row.panel:SetPoint("BOTTOMRIGHT", -2, 2)
	row.panel:SetFrameLevel(math.max(0, row:GetFrameLevel() - 1))
	row.panel.bg = row.panel:CreateTexture(nil, "BACKGROUND")
	row.panel.bg:SetAllPoints()
	W.gradient(row.panel.bg, 0.11, 0.08, 0.05, 0.95, 0.06, 0.045, 0.035, 0.95)
	W.edge(row.panel, 0.36, 0.29, 0.2, 1)
	row.mark = W.selectMark(row.panel)
	row.accent = row.panel:CreateTexture(nil, "ARTWORK")
	row.accent:SetPoint("TOPLEFT", 1, -1) row.accent:SetPoint("BOTTOMLEFT", 1, 1)
	row.accent:SetWidth(3)
	row.bg = row.panel   -- shown/hidden with the listing parts
	row.sel = row:CreateTexture(nil, "BACKGROUND")   -- kept for setListingShown; the mark carries selection
	row.sel:SetColorTexture(0, 0, 0, 0)
	row.hl = row:CreateTexture(nil, "HIGHLIGHT")
	row.hl:SetPoint("TOPLEFT", 5, -5) row.hl:SetPoint("BOTTOMRIGHT", -5, 5)
	row.hl:SetColorTexture(1, 0.9, 0.6, 0.06)
	row.hl:SetBlendMode("ADD")
	-- one part per column; each is placed from the column layout (browse.cols)
	local function fs(font, justify)
		local f = row:CreateFontString(nil, "ARTWORK", font)
		f:SetJustifyH(justify or "LEFT")
		f:SetWordWrap(false)
		return f
	end
	row.class = row:CreateTexture(nil, "ARTWORK")
	row.class:SetSize(16, 16)
	row.level = fs("GameFontHighlightSmall", "RIGHT")
	row.name = fs("GameFontNormal")
	row.act = fs("GameFontHighlight")
	row.levels = fs("GameFontHighlightSmall")
	row.size = fs("GameFontHighlightSmall")
	row.shard = fs("GameFontNormalSmall")
	row.age = fs("GameFontDisableSmall", "RIGHT")
	row.note = fs("GameFontNormalSmall")
	row.note:SetTextColor(0.25, 1, 0.25)
	row.rolesLabel = fs("GameFontHighlight")   -- the summons / queue icon in the Needs column
	row.roles = {}
	-- the Group column: five slots, members (class icon, a small role badge) then open spots
	-- (the role wanted, with a green +)
	row.plus, row.badge, row.glow = {}, {}, {}
	for i = 1, 5 do
		row.roles[i] = row:CreateTexture(nil, "ARTWORK")
		-- a needed slot glows (green, gold when it wants a role you play), softly pulsing
		-- a soft round glow, a little larger than the icon (no square fill)
		row.glow[i] = row:CreateTexture(nil, "BORDER")
		row.glow[i]:SetTexture(DISC)
		row.glow[i]:SetPoint("CENTER", row.roles[i], "CENTER", 0, 0)
		row.glow[i]:SetSize(30, 30)
		row.glow[i]:Hide()
		if row.glow[i].CreateAnimationGroup then
			local g = row.glow[i]:CreateAnimationGroup()
			local a = g:CreateAnimation("Alpha")
			a:SetFromAlpha(1) a:SetToAlpha(0.45) a:SetDuration(0.9)
			if g.SetLooping then g:SetLooping("BOUNCE") end
			row.glow[i].pulse = g
		end
		row.badge[i] = row:CreateTexture(nil, "OVERLAY")
		-- the member's role, small, tucked into the icon's bottom-right corner
		row.badge[i]:SetSize(9, 9)
		row.badge[i]:SetPoint("BOTTOMRIGHT", row.roles[i], "BOTTOMRIGHT", 1, -1)
		row.badge[i]:Hide()
		row.plus[i] = row:CreateFontString(nil, "OVERLAY", "GameFontGreenSmall")
		row.plus[i]:SetPoint("CENTER", row.roles[i], "BOTTOMRIGHT", -1, 2)
		row.plus[i]:SetText("+")
		row.plus[i]:Hide()
	end
	row.askCheck = row:CreateTexture(nil, "OVERLAY")
	row.askCheck:SetSize(14, 14)
	row.askCheck:SetAtlas("groupfinder-icon-greencheckmark")

	-- new-listing entrance: slide in from the right, fade up, a gold flash that fades out
	row.flash = row:CreateTexture(nil, "OVERLAY")
	row.flash:SetPoint("TOPLEFT", 3, -3) row.flash:SetPoint("BOTTOMRIGHT", -3, 1)
	row.flash:SetColorTexture(1, 0.82, 0.2, 1)
	row.flash:SetBlendMode("ADD")
	row.flash:SetAlpha(0)
	local fg = row.flash:CreateAnimationGroup()
	local fa = fg:CreateAnimation("Alpha") fa:SetFromAlpha(0.45) fa:SetToAlpha(0) fa:SetDuration(1.2) fa:SetSmoothing("OUT")
	row.flashAnim = fg
	local eg = row:CreateAnimationGroup()
	local t1 = eg:CreateAnimation("Translation") t1:SetOffset(24, 0) t1:SetDuration(0) t1:SetOrder(1)
	local t2 = eg:CreateAnimation("Translation") t2:SetOffset(-24, 0) t2:SetDuration(0.28) t2:SetOrder(2) t2:SetSmoothing("OUT")
	local a1 = eg:CreateAnimation("Alpha") a1:SetFromAlpha(0) a1:SetToAlpha(1) a1:SetDuration(0.28) a1:SetOrder(2)
	row.enterAnim = eg

	row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	row:SetScript("OnClick", function(self, button)
		local d = self.data
		if not d then return end
		if button == "RightButton" then
			if d.l then selected = d.l.leader L.onChange() browse.personMenu(self, d.l.leader, d.l) end
			return
		end
		if d.header then
			local id = tonumber(tostring(d.header):match("^a(%d+)$"))
			if id and button ~= "RightButton" then browse.pickActivity(id, IsShiftKeyDown and IsShiftKeyDown()) return end
			collapsed[d.header] = not collapsed[d.header] W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON") L.onChange() return
		end
		if not d.l then return end
		selected = d.l.leader
		W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		L.onChange()
	end)
	row:SetScript("OnDoubleClick", function(self)
		local d = self.data
		if d and d.l then selected = d.l.leader browse.primary() end
	end)
	row:SetScript("OnEnter", function(self)
		local d = self.data
		if d and d.header and tostring(d.header):match("^a%d+$") then
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText("Click to show only this")
			GameTooltip:AddLine("Shift-click to add it to what's shown. Click again to show everything. The - at the right folds the section.", 1, 1, 1, true)
			GameTooltip:Show()
			return
		end
		if not d or not d.l then return end
		local l, r = d.l, d.r
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine(listingTitle(l), 1, 1, 1, true)
		if #(l.acts or {}) > 1 then
			GameTooltip:AddLine("Queued for:", 1, .82, 0)
			for _, id in ipairs(l.acts) do GameTooltip:AddLine("  " .. (A.name(id) or ("activity " .. id)) .. (r and id == r.act and "  <" or ""), .8, .8, .8) end
		end
		if r and r.min > 0 then GameTooltip:AddLine(("Levels %s"):format(r.min == r.max and r.min or (r.min .. " to " .. r.max)), .8, .8, .8) end
		if l.note ~= "" then GameTooltip:AddLine(l.note, .25, 1, .25, true) end
		-- the Roles column, in words: what a group still needs, what a solo player plays
		if r and r.kind ~= "summon" and r.kind ~= "bgq" and (l.need or 0) > 0 then
			local names = {}
			for _, b in ipairs(ROLES) do if has(l.need, b) then names[#names + 1] = W.ROLE_NAME[b] end end
			GameTooltip:AddLine((r.kind == "group" and "Looking for: " or "Queued as: ") .. table.concat(names, ", "), .8, .8, .8)
			if r.kind == "group" then
				for _, sl in ipairs(browse.slotsOf(l, r)) do
					if browse.slotWantsMe(sl) then GameTooltip:AddLine("This group needs you (" .. W.ROLE_NAME[sl.role] .. ")", 1, .82, .2) break end
				end
			end
		end
		if l.size > 1 and type(l.spots) == "table" and #l.spots > 0 then
			GameTooltip:AddLine(" ")
			GameTooltip:AddLine(myFit(l.spots) and "Open spots (you fit one)" or "Open spots", 1, .82, 0)
			for _, sp in ipairs(l.spots) do GameTooltip:AddLine("  " .. W.spotText(sp), .9, .9, .9) end
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(("%s%s|r%s"):format(W.classColor(l.class), L.short(l.leader), l.level > 0 and ("  level " .. l.level) or ""))
		GameTooltip:AddLine(("%s   |   %s"):format(OpenGroup_Nearby.whereTip(l.shard), l.size <= 1 and "solo" or l.sizeGuess and "a group" or (l.size .. " in group")), .8, .8, .8)
		if l.src == "remote" then GameTooltip:AddLine(("Seen in the Group Finder%s by %s, %s ago"):format((l.shard or 0) > 0 and (" on " .. L.chanText(l.shard)) or "", l.reporter or "?", ago(time() - (l.got or time()))), .5, .5, .5, true)
		elseif l.src == "remotechat" then GameTooltip:AddLine(("Posted in LookingForGroup%s, passed on by %s, %s ago"):format((l.shard or 0) > 0 and (" on " .. L.CHAN .. " " .. l.shard) or "", l.reporter or "?", ago(time() - (l.got or time()))), .5, .5, .5, true)
		elseif l.src == "finder" then GameTooltip:AddLine("Listed in the game's Group Finder (your server only)", .5, .5, .5)
		elseif l.src == "chat" then GameTooltip:AddLine(("Posted in %s chat (your server only)"):format(l.chan or "a"), .5, .5, .5)
		else GameTooltip:AddLine(l.hops == 0 and "Heard from them directly" or ("Passed on by %s"):format(L.short(l.via)), .5, .5, .5) end
		local layer = L.layerOf(l.leader)
		if layer == "same" then GameTooltip:AddLine("On your layer: you saw them in the last few minutes.", .4, .85, .4, true)
		elseif layer == "other" then GameTooltip:AddLine("On another layer.", 1, .65, .2) end
		if l.unconfirmed then GameTooltip:AddLine("Not confirmed by the leader yet. OpenGroup is checking with them.", 1, .6, .2, true) end
		if r and r.dim then GameTooltip:AddLine(l.size >= 5 and "This group is full." or "Doesn't need your role.", 1, .5, .3) end
		GameTooltip:AddLine(l.size > 1 and "Double-click to ask to join." or "Double-click to invite.", 0, 1, 0)
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", GameTooltip_Hide)
	row.built = true
end

-- place the parts on the columns. Roomy rows: one line of columns with the note under the activity;
-- compact rows: the line alone. Rows are recycled, so this runs on each fill (cheap when unchanged).
local function at(r, ...) r:ClearAllPoints() r:SetPoint(...) end
local function layoutRow(row, compact)
	local cols = browse.cols
	local sig = (cols and cols.sig or "") .. (compact and "c" or "r")
	if row.layoutSig == sig or not cols then return end
	row.layoutSig = sig
	local y = compact and 0 or 8
	local function put(part, key, justify)
		local c = cols.at[key]
		if not c then part:Hide() part.colHidden = true return end
		part.colHidden = nil
		at(part, "LEFT", row, "LEFT", 10 + c.x, y)
		if part.SetWidth and part.GetObjectType and part:GetObjectType() == "FontString" then part:SetWidth(c.w) end
	end
	row.name:SetFontObject(compact and "GameFontNormal" or "GameFontNormalLarge")
	row.act:SetFontObject(compact and "GameFontHighlight" or "GameFontHighlightLarge")
	row.class:SetSize(compact and 14 or 16, compact and 14 or 16)
	put(row.class, "cls") put(row.level, "lvl") put(row.name, "leader") put(row.act, "act")
	put(row.levels, "levels") put(row.size, "size") put(row.shard, "where") put(row.age, "age")
	local needs = cols.at.needs
	local s = compact and 18 or 22
	for i, t in ipairs(row.roles) do
		t:SetSize(s, s)
		at(t, "LEFT", row, "LEFT", 10 + needs.x + (i - 1) * (s + 3), y)
	end
	at(row.rolesLabel, "LEFT", row, "LEFT", 10 + needs.x, y)
	local actCol = cols.at.act
	at(row.note, "TOPLEFT", row, "LEFT", 10 + actCol.x, y - 8)
	local noteRight = cols.at.where or cols.at.needs
	row.note:SetWidth(math.max(60, (noteRight.x + noteRight.w) - actCol.x))
end

local QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
-- a plain white disc (the round portrait mask every client has): tinted, it's the needed-slot ring
-- behind a round role icon, and the dim round empty slot
local DISC = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
-- what goes in the Group column: { {kind = "member"|"unknown"|"open"|"any", class, role}, text = "solo"|"12/40"|nil }
function browse.slotsOf(l, r)
	local out = {}
	if r.kind == "summon" or r.kind == "bgq" then return out end
	local size = l.size or 1
	if size > 5 then
		out.text = ("%d/%d"):format(size, size <= 10 and 10 or size <= 20 and 20 or 40)
		return out
	end
	if r.kind == "player" then
		-- a solo player: "LFG" and the roles they play, big
		for _, b in ipairs(ROLES) do if has(l.need or 0, b) then out[#out + 1] = { kind = "play", role = b } end end
		out.text = "LFG"
		return out
	end
	-- members: who we know, else the leader and "?" for the rest
	local members = type(l.members) == "table" and l.members or nil
	if members then
		for _, m in ipairs(members) do if #out < 5 then out[#out + 1] = { kind = m.class and "member" or "unknown", class = m.class, role = m.role } end end
	else
		out[1] = { kind = "member", class = l.class, role = 0 }
		for _ = 2, math.min(size, 5) do out[#out + 1] = { kind = "unknown" } end
	end
	-- open spots: the ones set; else, when we know the members' roles, what a party of 1 tank,
	-- 1 healer and 3 damage is short of (two damage missing: two slots); else one per role wanted
	local spots = (type(l.spots) == "table" and #l.spots > 0) and l.spots or nil
	if spots then
		for _, sp in ipairs(spots) do if #out < 5 then out[#out + 1] = { kind = "open", role = sp.role, class = sp.class } end end
	else
		local have, known = { [1] = 0, [2] = 0, [4] = 0 }, members ~= nil
		for _, m in ipairs(members or {}) do
			if (m.role or 0) > 0 and have[m.role] then have[m.role] = have[m.role] + 1 else known = false end
		end
		if known then
			local want = { [1] = 1 - have[1], [2] = 1 - have[2], [4] = 3 - have[4] }
			for _, b in ipairs(ROLES) do for _ = 1, math.max(0, want[b]) do if #out < 5 then out[#out + 1] = { kind = "open", role = b } end end end
		else
			for _, b in ipairs(ROLES) do if has(l.need or 0, b) and #out < 5 then out[#out + 1] = { kind = "open", role = b } end end
		end
	end
	while #out < 5 do out[#out + 1] = { kind = "any" } end
	-- in words: "Needs Heal, 2 DPS"
	local n = { [1] = 0, [2] = 0, [4] = 0 }
	for _, sl in ipairs(out) do if sl.kind == "open" and n[sl.role or 0] then n[sl.role] = n[sl.role] + 1 end end
	local words = {}
	for _, b in ipairs(ROLES) do
		if n[b] > 0 then words[#words + 1] = (n[b] > 1 and (n[b] .. " ") or "") .. (b == 1 and "Tank" or b == 2 and "Heal" or "DPS") end
	end
	out.needs = #words > 0 and ("Needs " .. table.concat(words, ", ")) or nil
	return out
end
-- does this open slot want a role we play?
function browse.slotWantsMe(sl)
	return sl and sl.kind == "open" and (sl.role or 0) > 0 and has(myRoles(), sl.role)
end

local function setListingShown(row, on)
	for _, r in ipairs({ row.bg, row.name, row.level, row.act, row.levels, row.size, row.note, row.shard, row.rolesLabel, row.age }) do r:SetShown(on) end
	for _, t in ipairs(row.roles) do t:SetShown(on) end
	if not on then for _, p in ipairs(row.plus or {}) do p:Hide() end for _, b in ipairs(row.badge or {}) do b:Hide() end for _, g in ipairs(row.glow or {}) do g:Hide() end end
	if row.subText then row.subText:Hide() end
	if not on then row.class:Hide() row.sel:Hide() row.askCheck:Hide() row.hl:SetAlpha(0) else row.hl:SetAlpha(0.5) end
	row.head:SetShown(not on)
	row.headSign:Hide() row.headBar2:SetShown(false)
	row:SetAlpha(1)
end

local function rangeText(r, hex)
	if r.min <= 0 then return "" end
	return hex .. (r.min == r.max and tostring(r.min) or (r.min .. "-" .. r.max)) .. "|r"
end

local function fillRow(row, d)
	if not row.built then buildRow(row) end
	row.data = d
	if d.header then
		setListingShown(row, false)
		row.headText:SetText(d.text .. "  " .. GREY .. "(" .. d.count .. ")|r")
		row.headBar2:SetShown(collapsed[d.header] == true)
		row.hl:SetAlpha(0.3)
		return
	end
	if d.sub then
		setListingShown(row, false)
		row.head:Hide()
		if not row.subText then
			row.subText = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
			row.subText:SetPoint("LEFT", 16, 0)
		end
		row.subText:SetText(d.sub)
		row.subText:Show()
		return
	end
	setListingShown(row, true)
	local compact = db().compact == true
	layoutRow(row, compact)
	local l, r, myShard = d.l, d.r, L.shard()
	local lvl = UnitLevel("player")
	row.name:SetText(W.classColor(l.class) .. L.short(l.leader) .. "|r")
	row.level:SetText(l.level > 0 and tostring(l.level) or "")
	local atlas = W.classAtlas(l.class)
	if atlas and not row.class.colHidden then row.class:SetAtlas(atlas) row.class:Show() else row.class:Hide() end
	local acts = l.acts or {}
	local summon, bgq, quest = r.kind == "summon", r.kind == "bgq", (l.quest or 0) > 0
	-- the activity's colour: the game's difficulty colour for the range (white when there is none)
	local hex = WHITE
	if r.act then hex = A.levelColor(r.act, lvl)
	elseif quest and r.min > 0 and GetQuestDifficultyColor then
		local c = GetQuestDifficultyColor(r.min)
		if c then hex = ("|cff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255) end
	end
	local note = l.note or ""
	if bgq then
		row.act:SetText((l.cat == P.BGQ_OFFER and "|cffff7060Can queue you for|r " or "|cffff7060Wants a queue for|r ") .. bgNames(l))
	elseif summon then
		row.act:SetText("|cffc8a0ffSummon to|r " .. l.title)
		note = GOLD .. coins(l.price) .. "|r" .. (note ~= "" and (GREY .. "  -  " .. note .. "|r") or "")
	elseif quest then
		row.act:SetText("|TInterface\\GossipFrame\\ActiveQuestIcon:14|t " .. hex .. listingTitle(l) .. "|r")
		if Q.onLog(l.quest) then note = "You're on this quest" .. (note ~= "" and ("  -  " .. note) or "") end
	elseif #acts > 1 and r.act then
		row.act:SetText(hex .. (A.name(r.act) or "?") .. "|r " .. GREY .. "+" .. (#acts - 1) .. "|r")
	elseif r.act then
		row.act:SetText(hex .. (A.name(r.act) or "?") .. "|r")
	else
		row.act:SetText(listingTitle(l))
	end
	row.levels:SetText(summon and (GOLD .. coins(l.price) .. "|r") or rangeText(r, hex))
	row.size:SetText(r.kind == "group" and (l.sizeGuess and (GREY .. "group|r") or (l.size .. "/5")) or r.kind == "player" and (GREY .. "solo|r") or "")
	row.note:SetText(note)
	row.note:SetShown(not compact and note ~= "")
	row.shard:SetText((r.where == "finder" and (GREY .. "Group Finder|r") or r.where == "chat" and (GREY .. (l.chan or "LFG chat") .. "|r")
		or r.where == "mine" and (GREY .. "Your server|r") or (GOLD .. OpenGroup_Nearby.whereText(l.shard) .. "|r"))
		.. (r.gf and (GREY .. " GF|r") or ""))
	if r.chatPost then row.shard:SetText(GOLD .. "LFG" .. ((l.shard or 0) > 0 and (" " .. l.shard) or " chat") .. "|r") end
	local layer = L.layerOf(l.leader)
	if layer then row.shard:SetText(layer == "same" and (GREEN .. "Your layer|r") or "|cffffa633Other layer|r") end
	-- Group: up to five slots. Members first (the leader, then the others: class icon with a role
	-- badge, "?" where we don't know who), then the open spots (the role wanted, with a green +),
	-- then any other free places (dim). A solo player: one slot and "solo". Raids: "12/40".
	local slots = browse.slotsOf(l, r)
	local calm = db().reduceMotion == true
	for k, t in ipairs(row.roles) do
		local sl = slots[k]
		local badge, plus, glow = row.badge[k], row.plus[k], row.glow[k]
		badge:Hide() plus:Hide() glow:Hide()
		plus:SetText("+") plus:SetTextColor(0.25, 1, 0.25) plus:ClearAllPoints() plus:SetPoint("CENTER", t, "BOTTOMRIGHT", -1, 2)
		if glow.pulse then glow.pulse:Stop() end
		if sl then
			t:SetTexCoord(0, 1, 0, 1) t:SetDesaturated(false) t:SetVertexColor(1, 1, 1) t:SetAlpha(1)
			if sl.kind == "member" then
				if sl.class and W.setClassIcon(t, sl.class) then
					t:SetAlpha(0.6)
				else
					-- a member whose class we don't know (the leader of a passed-on group): the dim round "?"
					t:SetTexture(DISC) t:SetVertexColor(0.45, 0.42, 0.38) t:SetAlpha(0.3)
					plus:SetText("?") plus:SetTextColor(0.7, 0.7, 0.7) plus:ClearAllPoints() plus:SetPoint("CENTER", t, "CENTER", 0, 0) plus:Show()
				end
				if (sl.role or 0) > 0 and W.ROLE_ATLAS[sl.role] then badge:SetAtlas(W.ROLE_ATLAS[sl.role]) badge:Show() end
			elseif sl.kind == "unknown" then
				-- someone we don't know yet: a dim round slot with a faint grey "?"
				t:SetTexture(DISC) t:SetVertexColor(0.45, 0.42, 0.38) t:SetAlpha(0.3)
				plus:SetText("?") plus:SetTextColor(0.7, 0.7, 0.7) plus:ClearAllPoints() plus:SetPoint("CENTER", t, "CENTER", 0, 0) plus:Show()
			elseif sl.kind == "play" then
				t:SetAtlas(W.ROLE_ATLAS[sl.role])
			elseif sl.kind == "open" then
				W.spotIcon(t, sl.role, sl.class)
				local mine = browse.slotWantsMe(sl)
				glow:SetVertexColor(mine and 1 or 0.3, mine and 0.8 or 1, mine and 0.2 or 0.35, 1)
				glow:SetSize(compact and 24 or 29, compact and 24 or 29)
				glow:Show()
				if glow.pulse and not calm then glow.pulse:Play() end
			else
				-- a free place anyone could take: a dim round slot
				t:SetTexture(DISC) t:SetVertexColor(0.45, 0.42, 0.38) t:SetAlpha(0.18)
			end
			t:Show()
		else
			t:Hide()
		end
	end
	-- the note line starts with what the group needs, in words
	if slots.needs and not compact then
		row.note:SetText(GREEN .. slots.needs .. "|r" .. (note ~= "" and (GREY .. "  -  |r" .. note) or ""))
		row.note:Show()
	end
	row.size:SetText("")
	if summon or bgq then
		row.rolesLabel:SetText(("|T%s:16|t"):format(summon and SUMMON_ICON or BGQ_ICON))
		row.rolesLabel:Show()
	elseif slots.text then
		-- after the slots in use ("solo"), or alone ("12/40")
		local n = #slots
		row.rolesLabel:ClearAllPoints()
		if n > 0 then row.rolesLabel:SetPoint("LEFT", row.roles[n], "RIGHT", 6, 0) else row.rolesLabel:SetPoint("LEFT", row.roles[1], "LEFT", 0, 0) end
		row.rolesLabel:SetText(GREY .. slots.text .. "|r")
		row.rolesLabel:Show()
	else
		row.rolesLabel:Hide()
	end
	row.age:SetText(ago(time() - l.got))
	row.age:SetShown(not row.age.colHidden)
	row.size:SetShown(not row.size.colHidden)
	row.shard:SetShown(not row.shard.colHidden)
	local isSel = selected == l.leader
	row.mark:SetShown(isSel)
	row.panel:SetEdgeColor(isSel and 0.85 or 0.36, isSel and 0.68 or 0.29, isSel and 0.3 or 0.2, 1)
	-- the strip on the left: a match for your listing or a spot you fit (green), summons (purple),
	-- queues (red), your server's Group Finder and chat (blue), another shard (gold), yours (grey)
	if d.match then row.accent:SetColorTexture(0.25, 1, 0.25, 0.95)
	elseif r.fit then row.accent:SetColorTexture(0.4, 0.85, 0.4, 0.8)
	elseif summon then row.accent:SetColorTexture(0.62, 0.4, 1, 0.9)
	elseif bgq then row.accent:SetColorTexture(1, 0.35, 0.25, 0.9)
	elseif l.src then row.accent:SetColorTexture(0.45, 0.6, 0.8, 0.7)
	elseif l.shard ~= myShard then row.accent:SetColorTexture(1, 0.78, 0.2, 0.9)
	else row.accent:SetColorTexture(0.5, 0.5, 0.5, 0.6) end
	-- asked already: a small check after the name
	row.askCheck:ClearAllPoints()
	row.askCheck:SetPoint("LEFT", row.name, "LEFT", math.min(row.name:GetStringWidth() or 0, row.name:GetWidth() or 0) + 3, 0)
	row.askCheck:SetShown(asked[l.leader] == true)
	-- a group we can't join sits at the bottom, greyed
	row:SetAlpha(r.dim and 0.5 or 1)
	-- first time this listing (this version of it) is drawn while fresh: the entrance
	local key = l.leader .. ":" .. l.seq
	browse.seen = browse.seen or {}
	if not browse.seen[key] then
		browse.seen[key] = true
		if time() - l.got < 10 and browse.ready then
			row.enterAnim:Stop() row.enterAnim:Play()
			row.flashAnim:Stop() row.flashAnim:Play()
		end
	end
end

local view = CreateScrollBoxListLinearView()
view:SetElementExtentCalculator(function(_, d)
	local c = db().compact == true
	if d.header then return c and COMPACT_HEAD_H or HEAD_H end
	if d.sub then return 18 end
	return c and COMPACT_ROW_H or ROW_H
end)
view:SetElementInitializer("Button", fillRow)
ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)

-- footer: Send Message | Ask to Join / Group Invite
local sendBtn = CreateFrame("Button", nil, browse.footer, "UIPanelButtonTemplate")
sendBtn:SetSize(150, 24)
sendBtn:SetPoint("LEFT", 0, 0)
sendBtn:SetText("Send Message")
local actBtn = CreateFrame("Button", nil, browse.footer, "UIPanelButtonTemplate")
actBtn:SetSize(150, 24)
actBtn:SetPoint("RIGHT", 0, 0)
local countText = browse.footer:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
countText:SetPoint("LEFT", sendBtn, "RIGHT", 8, 0)
countText:SetPoint("RIGHT", actBtn, "LEFT", -8, 0)
countText:SetWordWrap(false)

local function selectedListing() return selected and (L.listings[selected] or L.nearby[selected] or (L.remote and L.remote[selected])) end

local function openWhisper(name, text)
	-- in combat, leave the chat box alone: OpenGroup's own Whispers tab instead
	if InCombatLockdown and InCombatLockdown() then
		if browse.openWhisper then browse.openWhisper(name) end
		return
	end
	local tell = ChatFrame_SendTell or (ChatFrameUtil and ChatFrameUtil.SendTell)
	if tell then
		tell(name)
		if text then
			local eb = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()
			if eb then eb:Insert(text) end
		end
	end
end

sendBtn:SetScript("OnClick", function() local l = selectedListing() if l and browse.openWhisper then browse.openWhisper(l.leader) end end)

function browse.primary()
	local l = selectedListing()
	if not l then return end
	if l.cat == P.BGQ_OFFER then
		local text = ("Hi! Could you invite me and queue us for %s? (OpenGroup)"):format(bgNames(l))
		local ok = pcall(C_ChatInfo.SendChatMessage or SendChatMessage, text, "WHISPER", nil, l.leader)
		if not ok then openWhisper(l.leader, text) end
		asked[l.leader] = true
	elseif l.cat == P.BGQ_WANT then
		local inv = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
		if inv then pcall(inv, l.leader) end
		asked[l.leader] = true
	elseif l.cat == P.SUMMON_CAT then
		local g, sv = math.floor(l.price / 10000), math.floor(l.price / 100) % 100
		local price = l.price <= 0 and "free" or (g > 0 and (g .. "g" .. (sv > 0 and (" " .. sv .. "s") or "")) or (sv .. "s"))
		local text = ("Hi! Could I get a summon to %s? %s works for me (OpenGroup)"):format(l.title, price)
		local ok = pcall(C_ChatInfo.SendChatMessage or SendChatMessage, text, "WHISPER", nil, l.leader)
		if not ok then openWhisper(l.leader, text) end
		asked[l.leader] = true
	elseif l.size > 1 then
		local text = ("Hi! Inv please for %s (OpenGroup%s)"):format(listingTitle(l), L.shard() > 0 and (", " .. L.chanText(L.shard())) or "")
		if l.src then
			-- they may not have OpenGroup, and they're on our shard anyway
			local what = (#(l.acts or {}) > 0) and listingTitle(l) or "your group"
			text = ("Hi! Inv please for %s, I'm a level %d %s"):format(what, UnitLevel("player"), UnitClass("player") or "")
		end
		local ok = pcall(C_ChatInfo.SendChatMessage or SendChatMessage, text, "WHISPER", nil, l.leader)
		if not ok then openWhisper(l.leader, text) end
		-- an OpenGroup leader also gets our class, level and roles, so their auto invite can act on it
		if not l.src then
			local roles = myRoles()
			-- a group with open spots: ask as the role of the spot we fit best
			if type(l.spots) == "table" and #l.spots > 0 then
				local _, r = P.bestSpot(l.spots, select(2, UnitClass("player")), UnitLevel("player"), roles)
				if r then roles = r end
			end
			L.send(l.leader, P.join(select(2, UnitClass("player")), UnitLevel("player"), roles))
		end
		asked[l.leader] = true
	else
		local inv = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
		if inv then pcall(inv, l.leader) end
		asked[l.leader] = true
	end
	W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	W.bounce(actBtn, 1.06)
	-- asks that go out as a whisper open that conversation (invites don't)
	if l.cat == P.BGQ_OFFER or l.cat == P.SUMMON_CAT or (l.size > 1 and not isBGQ(l.cat)) then
		if browse.openWhisper then browse.openWhisper(l.leader) end
	end
	L.onChange()
end
actBtn:SetScript("OnClick", browse.primary)

-- Right-click on a person (a Browse row or a Whispers contact): Whisper, Invite, Ask to Join (when
-- they lead a group with room), Open in Whispers, Add friend, Ignore. Each runs from the menu click.
function browse.personItems(name, l)
	local items = {}
	local function add(key, text, fn) items[#items + 1] = { key = key, text = text, fn = fn } end
	if not name or L.isMe(name) then return items end
	add("whisper", "Whisper", function() openWhisper(name) end)
	add("invite", "Invite", function()
		local inv = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
		if inv then inv(name) end
	end)
	if l and (l.size or 1) > 1 and (l.size or 1) < 5 and l.cat ~= P.SUMMON_CAT and not isBGQ(l.cat) then
		add("ask", "Ask to Join", function() selected = l.leader browse.primary() end)
	end
	if l and browse.entranceOf and browse.entranceOf(l.acts) then add("map", "Show on map", function() browse.showOnMap(l.acts) end) end
	add("open", "Open in Whispers", function() if browse.openWhisper then browse.openWhisper(name) end end)
	add("friend", "Add friend", function()
		if C_FriendList and C_FriendList.AddFriend then C_FriendList.AddFriend(name) elseif AddFriend then AddFriend(name) end
	end)
	add("ignore", "Ignore", function()
		if C_FriendList and C_FriendList.AddIgnore then C_FriendList.AddIgnore(name) elseif AddIgnore then AddIgnore(name) end
	end)
	return items
end
function browse.personMenu(owner, name, l)
	local items = browse.personItems(name, l)
	if #items == 0 then return end
	if MenuUtil and MenuUtil.CreateContextMenu then
		MenuUtil.CreateContextMenu(owner, function(_, root)
			root:CreateTitle(W.classColor(l and l.class) .. L.short(name) .. "|r")
			for _, it in ipairs(items) do root:CreateButton(it.text, it.fn) end
		end)
	else
		local list = {}
		for _, it in ipairs(items) do list[#list + 1] = { text = it.text, value = it.fn } end
		W.popup():Open(owner, list, function(fn) fn() end, 160)
	end
end

local function matchesFilter(l)
	if questFilter and l.quest ~= questFilter.id then return false end
	if filterCat and l.cat ~= filterCat then
		-- older or fallback listings may carry no category: match by activity
		local hit = false
		for _, id in ipairs(l.acts or {}) do if A.get(id) and A.get(id).cat == filterCat then hit = true end end
		if not hit then return false end
	end
	if next(filterActs) then
		for _, id in ipairs(l.acts or {}) do if filterActs[id] then return true end end
		-- free-text listings: match the picked names in the title
		local t = (l.title or ""):lower()
		for id in pairs(filterActs) do local n = A.name(id) if n and t:find(n:lower(), 1, true) then return true end end
		return false
	end
	return true
end

-- what we are, for fitting rows: class, level, the roles we play, and our listing's needs
function browse.me()
	return { class = select(2, UnitClass("player")), level = UnitLevel("player") or 0, roles = myRoles(),
		grouped = GetNumGroupMembers() > 1, need = L.mine and L.mine.need or 0 }
end

function browse.refresh()
	local d0 = L.migrateBrowse(db())
	local myShard = L.shard()
	if browse.filterX then browse.filterX:SetShown(browse.filtersActive()) end
	if browse.filterBtn.ValidateResetState then pcall(browse.filterBtn.ValidateResetState, browse.filterBtn) end

	-- every listing, OpenGroup's and your server's (Group Finder, chat), as one kind of row
	local lvl, me = UnitLevel("player") or 0, browse.me()
	local rows, matches, total, outside = {}, {}, 0, 0
	-- someone queued for several: show them under the one you filtered or searched for
	local q0 = browse.search or ""
	local function prefer(id)
		if filterActs[id] then return true end
		if q0 == "" then return false end
		return A.searchText(id):find(q0, 1, true) ~= nil
	end
	local function consider(l)
		if L.ignored(l.leader) then return end
		total = total + 1
		local r = L.rowOf(l, myShard, prefer)
		r.dist = L.levelDistance(r, lvl)
		r.fit, r.dim = L.rowFit(r, me)
		if not L.whereOK(r, d0.where) or not matchesFilter(l) then return end
		-- Show: groups only, or players looking for a group only
		local show = d0.showKind
		if (show == "groups" and r.kind == "player") or (show == "players" and r.kind ~= "player") then return end
		-- the search box: names, activities and notes (searching looks at every level)
		local q = browse.search or ""
		if q ~= "" and not (r.leader .. " " .. tostring(r.title) .. " " .. tostring(r.groupName) .. " " .. (r.actNames or "") .. " " .. r.note):lower():find(q, 1, true) then return end
		if matchesMine(l) then matches[#matches + 1] = r return end
		if not d0.allLevels and q == "" and not questFilter and not filterActs[r.act or 0] and not L.inBand(r, lvl) then outside = outside + 1 return end
		rows[#rows + 1] = r
	end
	for _, l in pairs(L.listings) do consider(l) end
	for name, l in pairs(L.nearby) do
		if not L.listings[name] and not L.isMe(name) then consider(l) end
	end
	-- other servers' Group Finder groups
	for name, l in pairs(L.remote or {}) do
		if not L.listings[name] and not L.nearby[name] and not L.isMe(name) then consider(l) end
	end
	L.sortRows(rows, d0.sortKey, d0.sortDesc)
	L.sortRows(matches, nil, false)
	browse.matchCount = #matches

	local items = {}
	local function header(key, text, count) items[#items + 1] = { header = key, text = text, count = count } end
	local function add(list, match) for _, r in ipairs(list) do items[#items + 1] = { l = r.l, r = r, match = match } end end
	if #matches > 0 then
		local title = L.mine and isBGQ(L.mine.cat) and ((L.mine.cat == P.BGQ_OFFER and "Wanting a queue for " or "Can queue you for ") .. bgNames(L.mine))
			or ((iAmLeader() and "Players for " or "Groups for ") .. (L.mine and L.titleOf(L.mine) or ""))
		header("matches", title, #matches)
		if not collapsed.matches then add(matches, true) end
	end
	local groups = L.groupRows(rows, d0.groupBy)
	if groups then
		for _, g in ipairs(groups) do
			local text = g.text
			-- activity headers: the name and range in the game's difficulty colour
			local r1 = g.rows[1]
			if d0.groupBy == "act" and r1 and r1.act then
				local hex = A.levelColor(r1.act, lvl)
				text = hex .. g.text .. "|r" .. (r1.min > 0 and ("  " .. hex .. (r1.min == r1.max and r1.min or (r1.min .. "-" .. r1.max)) .. "|r") or "")
			end
			header(g.key, text, #g.rows)
			if not collapsed[g.key] then
				-- groups first, then players looking for a group, each under a thin label when both are there
				local grp, solo = {}, {}
				for _, rr in ipairs(g.rows) do if rr.kind == "player" then solo[#solo + 1] = rr else grp[#grp + 1] = rr end end
				if #grp > 0 and #solo > 0 then
					items[#items + 1] = { sub = "Groups" }
					add(grp)
					items[#items + 1] = { sub = "Looking for a group" }
					add(solo)
				else
					add(g.rows)
				end
			end
		end
	else
		add(rows)
	end
	browse.cols = browse.cols or L.columns(440)
	-- rows or cards (the same items)
	local cards = browse.cardsOn and browse.cardsOn() or false
	if browse.showCards then browse.showCards(items, cards) end
	if not cards then box:SetDataProvider(CreateDataProvider(items), ScrollBoxConstants.RetainScrollPosition) end

	local peers = L.count(L.peers)
	local shown = #rows + #matches
	if shown > 0 then empty:Hide()
	elseif questFilter then
		empty:SetText("Nobody is listed for this quest yet.\n\nList yourself and anyone on any server who picks it will find you.")
		empty:Show()
	elseif next(filterActs) then
		-- what was picked, by name, and whether the Group Finder is still being asked
		local ids = browse.pickedActivities()
		local what = #ids == 1 and A.name(ids[1]) or "these dungeons"
		local Nb = OpenGroup_Nearby
		if Nb and Nb.searching() then empty:SetText(("%sSearching for %s groups...|r"):format(GOLD, #ids == 1 and what or "matching"))
		elseif Nb and not Nb.stale(ids) then empty:SetText(("%sNo groups for %s right now|r\n\nNothing in the Group Finder and nobody on OpenGroup. Make one and they can find you."):format(GOLD, what))
		else empty:SetText(("%sNo groups for %s yet|r\n\nThe Group Finder hasn't been searched for it. Click %sSearch Group Finder|r."):format(GOLD, what, GOLD)) end
		empty:Show()
	elseif outside > 0 then empty:SetText(("Nothing at your level right now. %d %s outside it: click %sAll levels|r above to see them."):format(outside, outside == 1 and "listing is" or "listings are", GOLD)) empty:Show()
	elseif total > 0 then empty:SetText("No groups match your filters.") empty:Show()
	elseif peers == 0 then
		empty:SetText(GOLD .. "No OpenGroup players found yet|r\n\nOpenGroup looks for them as you use it (friends, guild, group, " ..
			"whispers, players around you). " .. GOLD .. "Find OpenGroup players|r looks for more on every server. Anything they list shows up here.")
		empty:Show()
	else
		empty:SetText(("%sNobody is listed right now|r\n\nBe the first: open %sList a group|r on the right. %d OpenGroup %s will see it."):format(GOLD, GOLD, peers, peers == 1 and "player" or "players"))
		empty:Show()
	end
	local shardText
	if myShard > 0 then shardText = "You're on " .. L.CHAN .. " " .. GOLD .. myShard .. "|r"
	else shardText = ("%d OpenGroup %s known"):format(peers, peers == 1 and "player" or "players") end
	if total == 0 then countText:SetText(shardText)
	elseif outside > 0 then countText:SetText(("%s   %d shown, %d outside your level"):format(shardText, shown, outside))
	else countText:SetText(shardText .. "   " .. shown .. " of " .. total) end

	local l = selectedListing()
	if selected and not l then selected = nil end
	sendBtn:SetEnabled(l ~= nil)
	actBtn:SetEnabled(l ~= nil)
	actBtn:SetText(l and l.cat == P.BGQ_OFFER and (asked[l.leader] and "Ask Again" or "Ask for a Queue")
		or l and l.cat == P.BGQ_WANT and "Invite to Queue"
		or l and l.cat == P.SUMMON_CAT and (asked[l.leader] and "Ask Again" or "Request Summon")
		or l and l.size <= 1 and "Group Invite" or (l and asked[l.leader] and "Ask Again" or "Ask to Join"))
	chip:Hide()
	local promptQ = not questFilter and browse.questPrompt or nil
	qcard:SetShown(questFilter ~= nil or promptQ ~= nil)
	local top = (questFilter or promptQ) and -92 or -4
	-- what your quests need a group for, when no quest card is up and no activity is picked
	if browse.paintNeeds then top = top - browse.paintNeeds(questFilter ~= nil or promptQ ~= nil or next(filterActs) ~= nil) end
	-- "Only Blackmaw Hold, Blackrock Depths  x": the activities picked, above the list
	local picked = browse.pickedActivities()
	browse.actLine:SetShown(#picked > 0)
	if #picked > 0 then
		local names = {}
		for _, id in ipairs(picked) do names[#names + 1] = A.name(id) or ("activity " .. id) end
		browse.actLine.text:SetText(GOLD .. "Showing only:|r " .. table.concat(names, ", "))
		browse.actLine:ClearAllPoints()
		browse.actLine:SetPoint("TOPLEFT", 6, top)
		browse.actLine:SetPoint("RIGHT", box, "RIGHT", 0, 0)
		top = top - 30
	end
	browse.colHead:ClearAllPoints()
	browse.colHead:SetPoint("TOPLEFT", 6, top)
	browse.colHead:SetPoint("RIGHT", box, "RIGHT", 0, 0)
	box:ClearAllPoints()
	box:SetPoint("TOPLEFT", 6, top - 20)
	box:SetPoint("BOTTOMRIGHT", -24, 6)
	browse.layoutColumns(browse.cols)
	if questFilter or promptQ then
		local q = questFilter or promptQ
		local qlvl = ((q.level or 0) > 0 and q.level) or Q.level(q.id) or 0
		local c = qlvl > 0 and GetQuestDifficultyColor and GetQuestDifficultyColor(qlvl)
		local hex = c and ("|cff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255) or GOLD
		qcard.title:SetText(hex .. (qlvl > 0 and ("[" .. qlvl .. "] ") or "") .. q.title .. "|r")
		local lines = {}
		for i, o in ipairs(Q.objectives(q.id)) do
			if i > 3 then break end
			lines[#lines + 1] = (o.done and GREEN or WHITE) .. "- " .. o.text .. "|r"
		end
		if #lines == 0 then lines[1] = GREY .. (Q.onLog(q.id) and "On your quest log" or "Not on your quest log") .. "|r" end
		qcard.objs:SetText(table.concat(lines, "\n"))
		local onIt = shown
		if promptQ then
			-- offered, not filtering: count who's listed for it anywhere
			onIt = 0
			for _, src in ipairs({ L.listings, L.nearby, L.remote or {} }) do
				for _, l in pairs(src) do if l.quest == q.id then onIt = onIt + 1 end end
			end
		end
		qcard.count:SetText(onIt == 0 and (GREY .. "Nobody listed yet|r") or (GREEN .. onIt .. (onIt == 1 and " player" or " players") .. " on this quest|r"))
		qcard.show:SetShown(promptQ ~= nil)
		qcard.list:SetEnabled(not (L.mine and L.mine.quest == q.id))
		qcard.list:SetText(L.mine and L.mine.quest == q.id and "You're listed" or "List me for it")
	end
	emptyArt:SetShown(empty:IsShown())
	-- Group Finder results missing or old: say Search, and offer it in an empty list
	local Nb = OpenGroup_Nearby
	local stale = Nb and not Nb.searching() and Nb.stale(picked) or false
	refreshBtn:SetText(stale and "Search Group Finder" or "Refresh")
	local wantsFinder = d0.where == "all" or d0.where == "finder" or d0.where == "mine"
	browse.emptySearch:ClearAllPoints()
	browse.emptySearch:SetPoint("TOP", empty, "BOTTOM", 0, -14)
	browse.emptySearch:SetShown(empty:IsShown() and stale and wantsFinder and not questFilter)
	browse.emptyWho:ClearAllPoints()
	browse.emptyWho:SetPoint("TOP", browse.emptySearch:IsShown() and browse.emptySearch or empty, "BOTTOM", 0, browse.emptySearch:IsShown() and -6 or -14)
	browse.emptyWho:SetShown(empty:IsShown() and total == 0 and not questFilter and #picked == 0)
	browse.emptyMake:ClearAllPoints()
	browse.emptyMake:SetPoint("TOP", browse.emptySearch:IsShown() and browse.emptySearch or empty, "BOTTOM", 0, browse.emptySearch:IsShown() and -6 or -14)
	browse.emptyMake:SetShown(empty:IsShown() and #picked > 0 and not questFilter and not L.mine)
	if browse.paintSwitches then browse.paintSwitches() end
	browse.ready = true
end
-- the columns follow the list's width (the window can be resized)
box:HookScript("OnSizeChanged", function(self, w)
	if win.sizing then return end   -- done once when the drag ends
	w = (w or self:GetWidth() or 0) - 20
	if w <= 0 then return end
	local cols = L.columns(w)
	local sig = {}
	for _, c in ipairs(cols.order) do sig[#sig + 1] = c.key .. c.x .. ":" .. c.w end
	cols.sig = table.concat(sig, ",")
	if browse.cols and browse.cols.sig == cols.sig then return end
	browse.cols = cols
	if browse.colHead then browse.layoutColumns(cols) end
	if win:IsShown() then L.onChange() end
end)
win.afterSizing = function()
	local w = (box:GetWidth() or 0) - 20
	if w > 0 then
		local cols = L.columns(w)
		local sig = {}
		for _, c in ipairs(cols.order) do sig[#sig + 1] = c.key .. c.x .. ":" .. c.w end
		cols.sig = table.concat(sig, ",")
		browse.cols = cols
		if browse.colHead then browse.layoutColumns(cols) end
	end
	if pages.list and pages.list.layoutBanners and pages.list.content:IsVisible() then pages.list.layoutBanners() end
	L.onChange()
end
function browse.setQuest(q) questFilter = q collapsed = {} L.onChange() end
browse.onShow = function() L.migrateBrowse(db()) end

-- --------------------------------------------------------------------------------------------
-- LIST A GROUP

local list = page("list")
list.footer:SetHeight(54)
list.bodyBottom = 64
local draft = { cat = nil, acts = {}, need = 0, note = "", title = "", quest = nil, mode = "quests", dest = "", gold = 0, silver = 0, bgMode = "group" }
local function isWarlock() return select(2, UnitClass("player")) == "WARLOCK" end
local function catKind(c) return c and (c.summon and "summon" or W.kindOf(c.name)) or "custom" end

-- a category you describe in your own words: no activities, or Custom's single one, which is only
-- called "Custom" and says nothing
function list.freeText(c) return not c or not c.summon and (#c.acts == 0 or (catKind(c) == "custom" and #c.acts == 1)) end

local step2 -- the category page, built below
-- header: the role buttons
local roleTitle = list.header:CreateFontString(nil, "ARTWORK", "GameFontNormal")
roleTitle:SetPoint("TOPLEFT", 4, -4)
local roleButtons = {}
for i, r in ipairs(ROLES) do
	local b = W.roleButton(list.header, r, 44, function(role, on)
		draft.need = on and (has(draft.need, role) and draft.need or draft.need + role) or (has(draft.need, role) and draft.need - role or draft.need)
	end)
	b:SetPoint("TOPLEFT", roleTitle, "BOTTOMLEFT", 16 + (i - 1) * 72, -6)
	roleButtons[r] = b
end
local roleHint = list.header:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
roleHint:SetPoint("TOPLEFT", roleButtons[P.DAMAGE], "TOPRIGHT", 22, -2)
roleHint:SetWidth(170)
roleHint:SetJustifyH("LEFT")

-- the open spots and auto invite controls (their own scope: the file is near Lua's 200 locals)
local paintSpots, paintAuto, chips, groupSpots
do
	-- a group's open spots: one chip each (5 minus the group, at least 1). Click a chip to set its
	-- role, class and level; right-click resets it to any. Saved in OpenGroupDB.spots.
	local PARTY = 5
	local function openCount() return math.max(1, PARTY - math.max(1, GetNumGroupMembers())) end
	local function copySpots(list)
		local out = {}
		for _, sp in ipairs(list or {}) do out[#out + 1] = P.spot(sp.role, sp.class, sp.min, sp.max) end
		return out
	end
	-- the spots on show: the live listing's while listed as a group, else the draft
	local function spotList()
		if L.mine and GetNumGroupMembers() > 1 and type(L.mine.spots) == "table" and #L.mine.spots > 0 then return L.mine.spots end
		if type(draft.spots) ~= "table" then
			local saved = db() and db().spots
			draft.spots = type(saved) == "table" and #saved > 0 and copySpots(saved) or P.spotsFromNeed(draft.need, openCount())
		end
		-- as many as there are open spots: the last ones go when the group grows, damage is added when it shrinks
		local n = openCount()
		while #draft.spots > n do table.remove(draft.spots) end
		while #draft.spots < n do draft.spots[#draft.spots + 1] = P.spot(P.DAMAGE) end
		return draft.spots
	end
	local function spotsChanged(list)
		if db() then db().spots = copySpots(list) end
		if list ~= draft.spots then draft.spots = copySpots(list) end
		draft.need = P.needOfSpots(list)
		if L.mine and GetNumGroupMembers() > 1 then L.setSpots(list) end
		paintSpots()
	end

	chips = {}
	for i = 1, P.MAX_SPOTS do
		local c = CreateFrame("Button", nil, list.header)
		c:SetSize(42, 42)
		c:SetPoint("TOPLEFT", roleTitle, "BOTTOMLEFT", 16 + (i - 1) * 62, -6)
		c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		W.roleArt(c, 42)
		c.hl = c:CreateTexture(nil, "HIGHLIGHT")
		c.hl:SetAllPoints(c.icon)
		c.hl:SetColorTexture(1, 0.9, 0.6, 0.12)
		c.hl:SetBlendMode("ADD")
		c.any = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		c.any:SetPoint("CENTER", 0, 0)
		c.any:SetText("Any")
		c.class = c:CreateTexture(nil, "OVERLAY")
		c.class:SetSize(20, 20)
		c.class:SetPoint("BOTTOMRIGHT", 4, -4)
		c.level = c:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
		c.level:SetPoint("BOTTOM", c, "BOTTOM", 0, -2)
		c.index = i
		c:Hide()
		chips[i] = c
	end

	-- the editor: a small card under the chip that was clicked. A live summary as its title, then a
	-- label column (Role, Class, Level) with the controls on the same lines; one button size and
	-- one selected look throughout. Escape or a click elsewhere closes it.
	local ed = CreateFrame("Frame", "OpenGroupSpotEditor", list.header, BackdropTemplateMixin and "BackdropTemplate" or nil)
	ed:SetSize(330, 172)
	ed:SetFrameStrata("DIALOG")
	ed:SetClampedToScreen(true)
	ed:EnableMouse(true)
	ed:Hide()
	if W.hasAtlas(W.TILE_CARD) then
		ed.bg = ed:CreateTexture(nil, "BACKGROUND")
		ed.bg:SetAllPoints()
		ed.bg:SetAtlas(W.TILE_CARD)
	else
		ed.bg = ed:CreateTexture(nil, "BACKGROUND")
		ed.bg:SetPoint("TOPLEFT", 4, -4) ed.bg:SetPoint("BOTTOMRIGHT", -4, 4)
		W.gradient(ed.bg, 0.16, 0.12, 0.07, 0.98, 0.07, 0.055, 0.04, 0.98)
		if ed.SetBackdrop then
			ed:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14 })
			ed:SetBackdropBorderColor(0.8, 0.65, 0.4, 1)
		end
	end
	tinsert(UISpecialFrames, "OpenGroupSpotEditor")   -- Escape closes it
	ed.title = ed:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	ed.title:SetPoint("TOPLEFT", 16, -14)
	ed.title:SetPoint("RIGHT", -16, 0)
	ed.title:SetJustifyH("LEFT")
	ed.title:SetWordWrap(false)
	local function editing() return ed.list and ed.list[ed.index] end

	local LABEL_X, CTRL_X, SIZE, STEP = 16, 70, 28, 32
	local function rowLabel(text, y)
		local t = ed:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
		t:SetPoint("LEFT", ed, "TOPLEFT", LABEL_X, y)
		t:SetText(text)
		return t
	end
	-- one round button style for roles and classes: same size, a gold ring when picked
	local function pick(x, y, tip)
		local b = CreateFrame("Button", nil, ed)
		b:SetSize(SIZE, SIZE)
		b:SetPoint("LEFT", ed, "TOPLEFT", x, y)
		b.ring = b:CreateTexture(nil, "OVERLAY")
		b.ring:SetPoint("TOPLEFT", -7, 7) b.ring:SetPoint("BOTTOMRIGHT", 7, -7)
		b.ring:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
		b.ring:SetBlendMode("ADD")
		b.ring:SetVertexColor(1, 0.82, 0.2)
		b.ring:Hide()
		b.hl = b:CreateTexture(nil, "HIGHLIGHT")
		b.hl:SetAllPoints()
		b.hl:SetColorTexture(1, 0.9, 0.6, 0.15)
		b.hl:SetBlendMode("ADD")
		b:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_TOP") GameTooltip:SetText(tip) GameTooltip:Show() end)
		b:SetScript("OnLeave", GameTooltip_Hide)
		function b:SetPicked(on)
			self.ring:SetShown(on)
			self:SetAlpha(on and 1 or 0.6)
		end
		return b
	end
	local function anyLabel(b)
		local t = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		t:SetPoint("CENTER")
		t:SetText("Any")
	end

	-- Role: Any, Tank, Healer, Damage
	local ROW_ROLE, ROW_CLASS, ROW_LEVEL = -52, -90, -128
	rowLabel("Role", ROW_ROLE)
	ed.roles = {}
	for k, r in ipairs({ 0, P.TANK, P.HEALER, P.DAMAGE }) do
		local b = pick(CTRL_X + (k - 1) * STEP, ROW_ROLE, W.ROLE_NAME[r])
		W.roleArt(b, SIZE * 0.85)
		b:SetRole(r, true)
		if r == 0 then anyLabel(b) end
		b.role = r
		b:SetScript("OnClick", function()
			local sp = editing()
			if sp then sp.role = r W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON") spotsChanged(ed.list) end
		end)
		ed.roles[k] = b
	end

	-- Class: Any, then the classes this faction can play, in the game's order
	rowLabel("Class", ROW_CLASS)
	ed.classes = {}
	local CLASS_LIST = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
	local function buildClassButtons()
		if #ed.classes > 0 then return end
		local fac = UnitFactionGroup("player")
		local list2 = { false }
		for _, cls in ipairs(CLASS_LIST) do
			if not ((cls == "PALADIN" and fac == "Horde") or (cls == "SHAMAN" and fac == "Alliance")) then list2[#list2 + 1] = cls end
		end
		for k, cls in ipairs(list2) do
			cls = cls or nil
			local b = pick(CTRL_X + (k - 1) * STEP, ROW_CLASS, W.className(cls))
			b.icon = b:CreateTexture(nil, "ARTWORK")
			b.icon:SetAllPoints()
			if cls then W.setClassIcon(b.icon, cls)
			else
				b.icon:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
				b.icon:SetVertexColor(0.25, 0.2, 0.12)
				anyLabel(b)
			end
			b.cls = cls
			b:SetScript("OnClick", function()
				local sp = editing()
				if sp then sp.class = cls W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON") spotsChanged(ed.list) end
			end)
			ed.classes[k] = b
		end
		ed:SetWidth(math.max(330, CTRL_X + #list2 * STEP + 12))
	end

	-- Level: two boxes with a dash, "any" inside them when blank
	rowLabel("Level", ROW_LEVEL)
	local function levelBox(x)
		local e = CreateFrame("EditBox", nil, ed, "InputBoxTemplate")
		e:SetSize(36, 20)
		e:SetPoint("LEFT", ed, "TOPLEFT", x, ROW_LEVEL)
		e:SetAutoFocus(false) e:SetNumeric(true) e:SetMaxLetters(2)
		e:SetScript("OnEscapePressed", e.ClearFocus) e:SetScript("OnEnterPressed", e.ClearFocus)
		e.ph = e:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
		e.ph:SetPoint("CENTER")
		e.ph:SetText("any")
		e:HookScript("OnTextChanged", function(self) self.ph:SetShown(self:GetText() == "") end)
		return e
	end
	ed.min = levelBox(CTRL_X + 6)
	ed.dash = ed:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	ed.dash:SetPoint("LEFT", ed.min, "RIGHT", 6, 0)
	ed.dash:SetText("-")
	ed.max = levelBox(CTRL_X + 6 + 36 + 22)
	local function levelChanged()
		local sp = editing()
		if not sp or ed.painting then return end
		sp.min, sp.max = P.int(ed.min:GetText(), 1, 200), P.int(ed.max:GetText(), 1, 200)
		spotsChanged(ed.list)
	end
	ed.min:HookScript("OnTextChanged", levelChanged)
	ed.max:HookScript("OnTextChanged", levelChanged)

	ed.done = CreateFrame("Button", nil, ed, "UIPanelButtonTemplate")
	ed.done:SetSize(72, 22)
	ed.done:SetPoint("BOTTOMRIGHT", -14, 14)
	ed.done:SetText("Done")
	ed.done:SetScript("OnClick", function() ed:Hide() end)
	-- look for someone to fill this spot with /who
	ed.find = CreateFrame("Button", nil, ed, "UIPanelButtonTemplate")
	ed.find:SetSize(110, 22)
	ed.find:SetPoint("RIGHT", ed.done, "LEFT", -6, 0)
	ed.find:SetText("Find players")
	ed.find:SetScript("OnClick", function()
		local sp = editing()
		ed:Hide()
		if OpenGroup_UI and OpenGroup_UI.find then OpenGroup_UI.find.open(sp) end
	end)

	function ed:Paint()
		local sp = editing()
		if not sp then self:Hide() return end
		self.painting = true
		local lv = W.levelRange(sp.min, sp.max)
		self.title:SetText(("Spot %d:  %s%s, %s, %s|r"):format(self.index, WHITE, W.ROLE_NAME[sp.role or 0],
			sp.class and W.className(sp.class) or "any class", lv ~= "" and ("level " .. lv) or "any level"))
		for _, b in ipairs(self.roles) do b:SetPicked((sp.role or 0) == b.role) end
		for _, b in ipairs(self.classes) do b:SetPicked(sp.class == b.cls) end
		if not self.min:HasFocus() then self.min:SetText(sp.min and tostring(sp.min) or "") end
		if not self.max:HasFocus() then self.max:SetText(sp.max and tostring(sp.max) or "") end
		self.painting = false
	end

	-- a click anywhere else closes it
	pcall(ed.RegisterEvent, ed, "GLOBAL_MOUSE_DOWN")
	ed:SetScript("OnEvent", function(self)
		if self:IsShown() and not self:IsMouseOver() and not (self.chip and self.chip:IsMouseOver()) then self:Hide() end
	end)
	ed:SetScript("OnHide", function(self) self.min:ClearFocus() self.max:ClearFocus() end)

	local function openEditor(chip)
		if ed:IsShown() and ed.chip == chip then ed:Hide() return end
		buildClassButtons()
		ed.chip, ed.index, ed.list = chip, chip.index, spotList()
		ed:ClearAllPoints()
		ed:SetPoint("TOPLEFT", chip, "BOTTOMLEFT", -6, -18)
		ed:Show()
		ed:Paint()
	end

	for _, c in ipairs(chips) do
		c:SetScript("OnClick", function(self, button)
			local lst = spotList()
			local sp = lst[self.index]
			if not sp then return end
			if button == "RightButton" then
				lst[self.index] = P.spot(0)
				W.sound("IG_MAINMENU_OPTION_CHECKBOX_OFF")
				spotsChanged(lst)
				return
			end
			W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			openEditor(self)
		end)
		c:SetScript("OnEnter", function(self)
			local sp = spotList()[self.index]
			if not sp then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(("Open spot %d"):format(self.index))
			GameTooltip:AddLine(W.spotText(sp), 1, 1, 1)
			GameTooltip:AddLine("Click to change it. Right-click to make it any.", 0, 1, 0, true)
			GameTooltip:Show()
		end)
		c:SetScript("OnLeave", GameTooltip_Hide)
	end

	-- shown: true while listing a group (not solo, summons or queues)
	paintSpots = function(shown)
		if shown == nil then shown = chips.shown end
		chips.shown = shown
		local lst = shown and spotList() or {}
		for i, c in ipairs(chips) do
			local sp = lst[i]
			if sp then
				c:SetRole(sp.role, true)
				c.any:SetShown((sp.role or 0) == 0)
				c.class:SetShown(sp.class ~= nil)
				if sp.class then W.setClassIcon(c.class, sp.class) end
				c.level:SetText(W.levelRange(sp.min, sp.max))
				c:Show()
			else
				c:Hide()
			end
		end
		if not shown then ed:Hide() elseif ed:IsShown() then ed.list = lst ed:Paint() end
		if shown then draft.need = P.needOfSpots(lst) end
	end

	-- "Auto invite": invite people who fit an open spot while listed; the gear opens its options
	local autoCheck = CreateFrame("CheckButton", nil, list.footer, "UICheckButtonTemplate")
	autoCheck:SetSize(22, 22)
	autoCheck:SetPoint("TOPLEFT", list.footer, "TOPLEFT", 4, 0)
	local autoLabel = list.footer:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	autoLabel:SetPoint("LEFT", autoCheck, "RIGHT", 2, 1)
	autoLabel:SetText("Auto invite")
	local autoGear = CreateFrame("Button", nil, list.footer)
	autoGear:SetSize(16, 16)
	autoGear:SetPoint("LEFT", autoLabel, "RIGHT", 6, 0)
	autoGear:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
	autoGear:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	autoGear:SetScript("OnClick", function(self) if OpenGroup_AutoInvite then OpenGroup_AutoInvite.options(self) end end)
	autoGear:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Auto invite options")
		GameTooltip:AddLine("Who to invite from, and whether to invite extras.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	autoGear:SetScript("OnLeave", GameTooltip_Hide)
	autoCheck:SetScript("OnClick", function(self)
		local AI = OpenGroup_AutoInvite
		if not AI then return end
		if self:GetChecked() then AI.start() else AI.stop() end
	end)
	autoCheck:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Auto invite")
		GameTooltip:AddLine("While your group is listed, OpenGroup invites people who fit one of your open spots, one every 2 seconds, until the group is full. Then it delists.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	autoCheck:SetScript("OnLeave", GameTooltip_Hide)
	paintAuto = function(shown)
		autoCheck:SetShown(shown) autoLabel:SetShown(shown) autoGear:SetShown(shown)
		local AI = OpenGroup_AutoInvite
		autoCheck:SetChecked(AI and AI.on or false)
		if not shown and AI and AI.frame then AI.frame:Hide() end
	end
	groupSpots = function() return GetNumGroupMembers() > 1 and copySpots(spotList()) or nil end
end

-- "Tell my party": when a group lists, its members hear about it in party chat (on by default)
local tellParty = CreateFrame("CheckButton", nil, list.footer, "UICheckButtonTemplate")
tellParty:SetSize(22, 22)
tellParty:SetPoint("TOPRIGHT", list.footer, "TOP", 150, 0)
local tellLabel = list.footer:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
tellLabel:SetPoint("LEFT", tellParty, "RIGHT", 2, 1)
tellLabel:SetText("Tell my party")
tellParty:SetScript("OnClick", function(self) db().tellParty = self:GetChecked() and true or false end)
tellParty:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText("Tell my party")
	GameTooltip:AddLine("When you list a group, OpenGroup says so in party chat: what it's listed for and which roles it's looking for.", 1, 1, 1, true)
	GameTooltip:Show()
end)
tellParty:SetScript("OnLeave", GameTooltip_Hide)

-- "Also list in Group Finder": the List click lists you in the game's own Group Finder too (dungeon
-- and other activities the game knows), so players without OpenGroup see it (on by default)
local lfgPost = CreateFrame("CheckButton", nil, list.footer, "UICheckButtonTemplate")
lfgPost:SetSize(22, 22)
lfgPost:SetPoint("TOP", list.footer, "TOP", -36, 0)
local lfgPostLabel = list.footer:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
lfgPostLabel:SetPoint("LEFT", lfgPost, "RIGHT", 2, 1)
lfgPostLabel:SetText("Also list in Group Finder")
lfgPost:SetScript("OnClick", function(self) db().gameList = self:GetChecked() and true or false end)
lfgPost:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText("Also list in the game's Group Finder")
	GameTooltip:AddLine("When you list for a dungeon or another activity the game knows, OpenGroup lists you in the game's own Group Finder too, so players without the addon on your server see it. Leave takes it down again. Solo or as the group's leader only; quests, summons and battleground queues stay OpenGroup-only.", 1, 1, 1, true)
	GameTooltip:AddLine("To post a line in LookingForGroup chat, click Post in LFG on the listed bar.", .7, .7, .7, true)
	GameTooltip:Show()
end)
lfgPost:SetScript("OnLeave", GameTooltip_Hide)

local function paintRoles()
	local c = draft.cat and A.category(draft.cat)
	local bgqMode = step2 and step2:IsShown() and catKind(c) == "battle" and draft.bgMode ~= "group"
	local summonMode = (step2 and step2:IsShown() and c and c.summon) or bgqMode
	-- the game's finder has no room for your own words: a bare "Custom" there helps nobody
	local own = step2 and step2:IsShown() and list.freeText(c) or false
	lfgPost:SetShown(not own) lfgPostLabel:SetShown(not own)
	for _, b in pairs(roleButtons) do b:SetAlpha(summonMode and 0.25 or 1) b:EnableMouse(not summonMode) b.check:EnableMouse(not summonMode) end
	if bgqMode then
		roleTitle:SetText(draft.bgMode == "offer" and "Queueing people" or "Asking for a queue")
		roleHint:SetText(draft.bgMode == "offer"
			and "Stand at a battlemaster. Invite whoever asks and click Join as Group; their queue pops wherever they are."
			or "Someone at a battlemaster invites you and queues the group, so you can stay out in the world.")
		tellParty:Hide() tellLabel:Hide()
		lfgPost:SetChecked(db().gameList ~= false)
		for _, b in pairs(roleButtons) do b:Show() end
		paintSpots(false) paintAuto(false)
		roleHint:ClearAllPoints() roleHint:SetPoint("TOPLEFT", roleButtons[P.DAMAGE], "TOPRIGHT", 22, -2)  roleHint:SetWidth(300) roleHint:SetWordWrap(true)
		return
	end
	if summonMode then
		for _, b in pairs(roleButtons) do b:Show() end
		paintSpots(false) paintAuto(false)
		roleHint:ClearAllPoints() roleHint:SetPoint("TOPLEFT", roleButtons[P.DAMAGE], "TOPRIGHT", 22, -2)  roleHint:SetWidth(300) roleHint:SetWordWrap(true)
		roleTitle:SetText("Warlock summons")
		roleHint:SetText("Roles don't apply to summons. Set where you're summoning to and your price below.")
		return
	end
	local solo = GetNumGroupMembers() <= 1
	tellParty:SetShown(not solo) tellLabel:SetShown(not solo)
	tellParty:SetChecked(db().tellParty ~= false)
	lfgPost:SetChecked(db().gameList ~= false)
	-- alone there's nothing left of it, so it starts the row
	lfgPost:ClearAllPoints()
	if solo then lfgPost:SetPoint("TOPLEFT", list.footer, "TOPLEFT", 4, 0) else lfgPost:SetPoint("TOP", list.footer, "TOP", -36, 0) end
	roleTitle:SetText(solo and "Your roles" or "Looking for")
	if step2 and step2.noteLabel then
		step2.noteLabel:SetText(solo and "About you" or "Note")
		step2.noteHint:SetText(solo and "e.g. casual noob, 500 dps pumper, first time in here" or "e.g. Lava run, have key, quick clear")
	end
	roleHint:SetText(solo and "Pick every role you'll play. Leaders on any server see you under Players."
		or "Click a spot to set its role, class and level. Right-click makes it any.")
	for _, b in pairs(roleButtons) do b:SetShown(solo) end
	paintSpots(not solo) paintAuto(not solo)
	roleHint:ClearAllPoints()
	roleHint:SetPoint("TOPLEFT", roleTitle, "BOTTOMLEFT", 4, -54)
	roleHint:SetPoint("RIGHT", list.header, "RIGHT", -8, 0)
	roleHint:SetWordWrap(false)
	if solo then for r, b in pairs(roleButtons) do b:SetOn(has(draft.need, r)) end end
end

-- step 1: category banners, with a typed search above them
local step1 = CreateFrame("Frame", nil, list.content)
step1:SetAllPoints()
step1:SetScript("OnSizeChanged", function() if not win.sizing and step1:IsVisible() and list.layoutBanners then list.layoutBanners() end end)
local quick = CreateFrame("EditBox", nil, step1, "SearchBoxTemplate")
quick:SetSize(300, 22)
quick:SetPoint("TOPLEFT", 17, -14)
quick:SetPoint("RIGHT", step1, "RIGHT", -12, 0)   -- edges in line with the tiles
quick:SetAutoFocus(false)
W.hint(quick, "Type a dungeon (BRD, Strat, UBRS...)")

local function openCategory(catID) end   -- replaced below

local function quickItems(text)
	local items = {}
	if (text or "") == "" then return items end
	for _, id in ipairs(A.search(text, nil, 8)) do
		local c = A.category(A.info[id].cat)
		items[#items + 1] = { text = W.levelText(id) .. "  " .. GREY .. (c and c.name or "") .. "|r", value = id }
	end
	return items
end
W.autocomplete(quick, quickItems, function(id)
	quick:SetText("")
	quick:ClearFocus()
	draft.acts = { id }
	openCategory(A.info[id].cat)
end, 340)

local banners = {}
-- step 1 is a 2 x 2 grid of category tiles (2 x 3 with Warlock Summons), then quick picks in the
-- space under it: your recent listings and dungeons that suit your level
local function layoutBanners()
	local cats = {}
	for _, c in ipairs(A.load()) do if not c.summon or isWarlock() then cats[#cats + 1] = c end end
	local wAll, hAll = step1:GetWidth(), step1:GetHeight()
	if not wAll or wAll < 100 then wAll = 440 end
	if not hAll or hAll < 100 then hAll = 420 end
	-- the tiles share the height between the search box and the quick picks: equal 10 px gutters,
	-- edges in line with the search box, never taller than 150
	local gap, cols, margin, top = 10, 2, 12, 46
	local rows = math.ceil(#cats / cols)
	local picksH = list.layoutPicks and list.layoutPicks(nil, wAll) or 0
	local tw = math.floor((wAll - 2 * margin - gap) / cols)
	local th = math.floor((hAll - top - 10 - picksH - (rows - 1) * gap) / math.max(1, rows))
	th = math.max(70, math.min(150, th))
	local NOUN = { dungeon = "dungeons", battle = "battlegrounds", raid = "raids" }
	for i, c in ipairs(cats) do
		local b = banners[i]
		if not b then b = W.tile(step1) banners[i] = b end
		local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
		-- an odd one out at the end spans the full width
		local wide = i == #cats and #cats % cols == 1
		b:SetSize(wide and (wAll - 2 * margin) or tw, th)
		b:ClearAllPoints()
		b:SetPoint("TOPLEFT", margin + col * (tw + gap), -top - row * (th + gap))
		local n, kind = #c.acts, catKind(c)
		local sub = n > 0 and (n .. " " .. (NOUN[kind] or (n == 1 and "activity" or "activities"))) or ""
		if c.summon then sub = "Sell summons on every server" end
		if kind == "custom" and not c.summon then sub = "Anything else, in your own words" end
		if kind == "quest" then sub = (n > 0 and (n .. " zones, ") or "") .. "or any quest in your log" end
		b:SetCategory(c.name, sub, c.summon and SUMMON_ICON or nil)
		b:SetScript("OnClick", function() W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON") openCategory(c.id) end)
		b:Show()
	end
	for i = #cats + 1, #banners do banners[i]:Hide() end
	if list.layoutPicks then list.layoutPicks(-top - rows * (th + gap) - 2, wAll) end
end
list.layoutBanners = layoutBanners
list.tiles = banners

-- Quick picks: the last 3 listings (one click lists again, after a yes) and up to 6 dungeons for
-- your level (one click opens that dungeon's form). A section with nothing in it is hidden.
;(function()
	local pool = { titles = {}, buttons = {} }
	list.picks = pool
	local function title(i)
		local t = pool.titles[i]
		if not t then
			t = step1:CreateFontString(nil, "ARTWORK", "GameFontNormal")
			t:SetJustifyH("LEFT")
			pool.titles[i] = t
		end
		return t
	end
	local function button(i)
		local b = pool.buttons[i]
		if not b then
			b = CreateFrame("Button", nil, step1)
			b:SetHeight(24)
			b.bg = b:CreateTexture(nil, "BACKGROUND")
			b.bg:SetAllPoints()
			W.gradient(b.bg, 0.16, 0.12, 0.07, 0.95, 0.09, 0.07, 0.05, 0.95)
			W.edge(b, 0.45, 0.36, 0.2, 1)
			b.hl = b:CreateTexture(nil, "HIGHLIGHT")
			b.hl:SetAllPoints()
			b.hl:SetColorTexture(1, 0.85, 0.5, 0.12)
			b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			b.text:SetPoint("LEFT", 8, 0)
			b.text:SetPoint("RIGHT", -8, 0)
			b.text:SetJustifyH("LEFT")
			b.text:SetWordWrap(false)
			pool.buttons[i] = b
		end
		return b
	end
	-- "Tank, Healer, 3 Damage" from a listing's spots or roles
	local function whoFor(e)
		local counts, order = {}, {}
		for _, sp in ipairs(e.spots or {}) do
			local key = sp.class and W.className(sp.class) or W.ROLE_NAME[sp.role or 0]
			if not counts[key] then order[#order + 1] = key end
			counts[key] = (counts[key] or 0) + 1
		end
		if #order == 0 then
			local names = {}
			for _, r in ipairs(ROLES) do if has(e.need or 0, r) then names[#names + 1] = W.ROLE_NAME[r] end end
			return table.concat(names, ", ")
		end
		local out = {}
		for _, k in ipairs(order) do out[#out + 1] = (counts[k] > 1 and (counts[k] .. " ") or "") .. k end
		return table.concat(out, ", ")
	end
	if StaticPopupDialogs then
		StaticPopupDialogs.OPENGROUP_RELIST = {
			text = "List again for %s?", button1 = YES or "Yes", button2 = NO or "No",
			OnAccept = function(_, e) list.relist(e) end,
			timeout = 0, whileDead = 1, hideOnEscape = 1,
		}
	end
	function list.relist(e)
		local grouped = GetNumGroupMembers() > 1
		L.post(e.title or "", e.note or "", e.need or 0, e.cat or 0, e.acts or {}, 0, e.quest or 0, grouped and e.spots or nil)
	end
	-- y nil: just measure, returning the height the picks need
	function list.layoutPicks(y, wAll)
		local measure = y == nil
		local startY = y or 0
		y = startY
		local ti, bi = 0, 0
		local function section(text)
			ti = ti + 1
			if measure then y = y - 18 return end
			local t = title(ti)
			t:ClearAllPoints()
			t:SetPoint("TOPLEFT", 16, y)
			t:SetText(text)
			t:Show()
			y = y - 18
		end
		-- what your quests need a group for: a click opens the form for it
		local needs = {}
		for _, s in ipairs(browse.needs and browse.needs() or {}) do if not s.missing then needs[#needs + 1] = s end end
		if #needs > 0 then
			section("For your quests")
			for i = 1, math.min(3, #needs) do
				local s = needs[i]
				bi = bi + 1
				if not measure then
					local b = button(bi)
					b:ClearAllPoints()
					b:SetPoint("TOPLEFT", 14, y)
					b:SetPoint("RIGHT", step1, "RIGHT", -14, 0)
					b.text:SetText(GOLD .. browse.needTitle(s) .. "|r   " .. browse.needLine(s))
					b:SetScript("OnClick", function() browse.needMake(s) end)
					b:Show()
				end
				y = y - 28
			end
			y = y - 6
		end
		-- your recent listings
		local recent = type(db().recent) == "table" and db().recent or {}
		if #recent > 0 then
			section("Your recent listings")
			for i = 1, math.min(3, #recent) do
				local e = recent[i]
				bi = bi + 1
				if not measure then
				local b = button(bi)
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", 14, y)
				b:SetPoint("RIGHT", step1, "RIGHT", -14, 0)
				b.text:SetText(GOLD .. L.titleOf(e) .. "|r" .. GREY .. "   " .. whoFor(e) .. "|r")
				b:SetScript("OnClick", function()
					if StaticPopup_Show and StaticPopupDialogs and StaticPopupDialogs.OPENGROUP_RELIST then
						local dlg = StaticPopup_Show("OPENGROUP_RELIST", L.titleOf(e))
						if dlg then dlg.data = e end
					else
						list.relist(e)
					end
				end)
				b:Show()
				end
				y = y - 28
			end
			y = y - 6
		end
		-- dungeons for your level, nearest first
		local lvl = UnitLevel("player") or 0
		local picks = {}
		for _, c in ipairs(A.load()) do
			if catKind(c) == "dungeon" then
				for _, id in ipairs(c.acts) do
					local i = A.get(id)
					if i and (i.min or 0) > 0 and A.fits(id, lvl) then
						local mid = ((i.min or 0) + (i.max or i.min)) / 2
						picks[#picks + 1] = { id = id, cat = c.id, d = math.abs(mid - lvl) }
					end
				end
			end
		end
		table.sort(picks, function(x, z) if x.d ~= z.d then return x.d < z.d end return x.id < z.id end)
		if #picks > 0 and measure then
			section("Good for your level")
			y = y - math.ceil(math.min(6, #picks) / 3) * 28
		elseif #picks > 0 then
			section("Good for your level")
			local per, gap = 3, 6
			local w = math.floor(((wAll or 440) - 28 - (per - 1) * gap) / per)
			for i = 1, math.min(6, #picks) do
				local pk = picks[i]
				bi = bi + 1
				local b = button(bi)
				local col, row = (i - 1) % per, math.floor((i - 1) / per)
				b:ClearAllPoints()
				b:SetPoint("TOPLEFT", 14 + col * (w + gap), y - row * 28)
				b:SetWidth(w)
				-- the full name if it fits, else the short one; the level range is never cut
				b.text:SetText(W.levelText(pk.id, lvl))
				local info = A.get(pk.id)
				if info and b.text.GetStringWidth and (b.text:GetStringWidth() or 0) > w - 16 and info.short and info.short ~= info.name then
					local r = A.range(pk.id)
					b.text:SetText(A.levelColor(pk.id, lvl) .. info.short .. (r ~= "" and ("  " .. r) or "") .. "|r")
				end
				b:SetScript("OnClick", function()
					W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
					draft.acts = { pk.id }
					openCategory(pk.cat)
				end)
				b:Show()
			end
		end
		if measure then return startY - y end
		for i = ti + 1, #pool.titles do pool.titles[i]:Hide() end
		for i = bi + 1, #pool.buttons do pool.buttons[i]:Hide() end
		return startY - y
	end
end)()

-- step 2: the chosen category: search, activity checklist (or a title for Custom), note
step2 = CreateFrame("Frame", nil, list.content)
step2:SetAllPoints()
step2:Hide()
local back2 = CreateFrame("Button", nil, step2)
back2:SetSize(26, 26)
back2:SetPoint("TOPLEFT", 10, -10)
back2:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up")
back2:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Down")
back2:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
local catTitle = step2:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
catTitle:SetPoint("LEFT", back2, "RIGHT", 6, 0)
local pickedText = step2:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
pickedText:SetPoint("TOPRIGHT", -16, -16)

local filterBox = CreateFrame("EditBox", nil, step2, "SearchBoxTemplate")
filterBox:SetSize(250, 22)
filterBox:SetPoint("TOPRIGHT", step2, "TOPRIGHT", -24, -44)
filterBox:SetPoint("TOPLEFT", back2, "BOTTOMLEFT", 8, -8)
filterBox:SetAutoFocus(false)
W.hint(filterBox, "Type to find...")
local showAll = CreateFrame("CheckButton", nil, step2, "UICheckButtonTemplate")
showAll:SetSize(22, 22)
showAll:SetPoint("LEFT", filterBox, "RIGHT", 10, 0)
local showAllLabel = step2:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
showAllLabel:SetPoint("LEFT", showAll, "RIGHT", 2, 1)
showAllLabel:SetText("All levels")

local actBox = CreateFrame("Frame", nil, step2, "WowScrollBoxList")
actBox:SetPoint("TOPLEFT", filterBox, "BOTTOMLEFT", -10, -4)
actBox:SetPoint("BOTTOMRIGHT", -24, 74)
local actBar = CreateFrame("EventFrame", nil, step2, "MinimalScrollBar")
actBar:SetPoint("TOPLEFT", actBox, "TOPRIGHT", 6, 0)
actBar:SetPoint("BOTTOMLEFT", actBox, "BOTTOMRIGHT", 6, 0)

local function isPicked(id) for _, v in ipairs(draft.acts) do if v == id then return true end end return false end
local function togglePick(id)
	for i, v in ipairs(draft.acts) do if v == id then table.remove(draft.acts, i) return end end
	if #draft.acts < P.MAX_ACTS then draft.acts[#draft.acts + 1] = id end
end

local refreshActs
local actView = CreateScrollBoxListLinearView()
actView:SetElementExtent(21)
actView:SetElementInitializer("Button", function(row, id)
	if not row.built then
		row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
		row.check:SetSize(20, 20)
		row.check:SetPoint("LEFT", 2, 0)
		row.check:EnableMouse(false)
		row.range = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		row.range:SetPoint("RIGHT", -6, 0)
		row.range:SetJustifyH("RIGHT")
		row.text = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		row.text:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
		row.text:SetPoint("RIGHT", row.range, "LEFT", -6, 0)
		row.text:SetJustifyH("LEFT")
		row.text:SetWordWrap(false)
		row.hl = row:CreateTexture(nil, "HIGHLIGHT")
		row.hl:SetAllPoints()
		row.hl:SetColorTexture(1, 0.82, 0, 0.1)
		row.mark = W.selectMark(row)
		row:SetScript("OnClick", function(self) togglePick(self.id) W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON") refreshActs() end)
		row.built = true
	end
	row.id = id
	row.check:SetChecked(isPicked(id))
	row.mark:SetShown(isPicked(id))
	local hex = A.levelColor(id, UnitLevel("player"))
	row.text:SetText(hex .. (A.name(id) or "?") .. "|r")
	row.range:SetText(hex .. A.range(id) .. "|r")
end)
ScrollUtil.InitScrollBoxListWithScrollBar(actBox, actBar, actView)

-- Custom (or no activities): a free-text title instead of the list
local titleLabel = step2:CreateFontString(nil, "ARTWORK", "GameFontNormal")
titleLabel:SetPoint("TOPLEFT", back2, "BOTTOMLEFT", 8, -14)
titleLabel:SetText("What's the group for?")
local titleBox = CreateFrame("EditBox", nil, step2, "InputBoxTemplate")
titleBox:SetHeight(24)
titleBox:SetPoint("TOPLEFT", titleLabel, "BOTTOMLEFT", 6, -6)
titleBox:SetPoint("RIGHT", step2, "RIGHT", -18, 0)
list.titleBox = titleBox
do
	local hint = titleBox:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	hint:SetPoint("LEFT", 2, 0)
	hint:SetText("e.g. Hogger, fishing in Stranglethorn, Timbermaw rep")
	titleBox:HookScript("OnTextChanged", function(self) hint:SetShown(self:GetText() == "") end)
	list.titleTip = step2:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	list.titleTip:SetPoint("TOPLEFT", titleBox, "BOTTOMLEFT", -4, -5)
	list.titleTip:SetText("This is the name people see in Browse.")
end
titleBox:SetAutoFocus(false)
titleBox:SetMaxLetters(P.TITLE_LEN)
titleBox:SetScript("OnEscapePressed", titleBox.ClearFocus)
titleBox:SetScript("OnEnterPressed", titleBox.ClearFocus)
titleBox:HookScript("OnTextChanged", function(self) draft.title = self:GetText() end)

local noteLabel = step2:CreateFontString(nil, "ARTWORK", "GameFontNormal")
noteLabel:SetPoint("BOTTOMLEFT", 16, 46)
noteLabel:SetText("Note")
local noteBox = CreateFrame("EditBox", nil, step2, "InputBoxTemplate")
noteBox:SetPoint("BOTTOMLEFT", 22, 18)
noteBox:SetPoint("RIGHT", -18, 0)
noteBox:SetHeight(24)
noteBox:SetAutoFocus(false)
noteBox:SetMaxLetters(P.NOTE_LEN)
noteBox:SetScript("OnEscapePressed", noteBox.ClearFocus)
noteBox:SetScript("OnEnterPressed", noteBox.ClearFocus)
noteBox:HookScript("OnTextChanged", function(self) draft.note = self:GetText() end)
local noteHint = noteBox:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
noteHint:SetPoint("LEFT", 2, 0)
noteHint:SetText("e.g. Lava run, have key, quick clear")
step2.noteLabel, step2.noteHint = noteLabel, noteHint
noteBox:HookScript("OnTextChanged", function(self) noteHint:SetShown(self:GetText() == "") end)

-- Quests & Zones: a Quests / Zones switch; Quests lists the player's quest log
local modeQuests = CreateFrame("Button", nil, step2, "UIPanelButtonTemplate")
modeQuests:SetSize(80, 22)
modeQuests:SetText("Quests")
local modeZones = CreateFrame("Button", nil, step2, "UIPanelButtonTemplate")
modeZones:SetSize(80, 22)
modeZones:SetText("Zones")
modeZones:SetPoint("TOPRIGHT", -16, -12)
modeQuests:SetPoint("RIGHT", modeZones, "LEFT", -4, 0)

-- Battlegrounds: list a group as usual, ask for a queue, or offer to queue people
local bgModes = {}
for i, spec in ipairs({ { "offer", "I can queue" }, { "want", "Queue me" }, { "group", "Group" } }) do
	local b = CreateFrame("Button", nil, step2, "UIPanelButtonTemplate")
	b:SetSize(92, 22)
	b:SetText(spec[2])
	if i == 1 then b:SetPoint("TOPRIGHT", -16, -12) else b:SetPoint("RIGHT", bgModes[i - 1], "LEFT", -4, 0) end
	b.mode = spec[1]
	b:SetScript("OnClick", function(self) draft.bgMode = self.mode W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON") refreshActs() if list.refresh then list.refresh() end end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(spec[2])
		GameTooltip:AddLine(self.mode == "offer" and "You're at a battlemaster: list the battlegrounds you'll queue people for. They ask, you invite and click Join as Group."
			or self.mode == "want" and "Ask someone at a battlemaster to invite you and queue you, so you don't have to travel there."
			or "List a group for a battleground, with roles, like any other activity.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", GameTooltip_Hide)
	bgModes[i] = b
end

local questBox = CreateFrame("Frame", nil, step2, "WowScrollBoxList")
questBox:SetPoint("TOPLEFT", filterBox, "BOTTOMLEFT", -10, -4)
questBox:SetPoint("BOTTOMRIGHT", -24, 74)
local questBar = CreateFrame("EventFrame", nil, step2, "MinimalScrollBar")
questBar:SetPoint("TOPLEFT", questBox, "TOPRIGHT", 6, 0)
questBar:SetPoint("BOTTOMLEFT", questBox, "BOTTOMRIGHT", 6, 0)
-- "Pick one" for quests, left of the Quests / Zones switch (where the dungeons say "Tick one or more")
local questHint = step2:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
questHint:SetPoint("RIGHT", modeQuests, "LEFT", -10, 0)
local questEmpty = step2:CreateFontString(nil, "ARTWORK", "GameFontDisable")
questEmpty:SetPoint("CENTER", questBox, "CENTER")
questEmpty:SetText("Your quest log is empty.")

local questView = CreateScrollBoxListLinearView()
questView:SetElementExtent(21)
questView:SetElementInitializer("Button", function(row, q)
	if not row.built then
		row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
		row.check:SetSize(20, 20)
		row.check:SetPoint("LEFT", 2, 0)
		row.check:EnableMouse(false)
		row.range = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		row.range:SetPoint("RIGHT", -6, 0)
		row.range:SetJustifyH("RIGHT")
		row.text = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		row.text:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
		row.text:SetPoint("RIGHT", row.range, "LEFT", -6, 0)
		row.text:SetJustifyH("LEFT")
		row.text:SetWordWrap(false)
		row.hl = row:CreateTexture(nil, "HIGHLIGHT")
		row.hl:SetAllPoints()
		row.hl:SetColorTexture(1, 0.82, 0, 0.1)
		row.mark = W.selectMark(row)
		row:SetScript("OnClick", function(self)
			draft.quest = self.q
			W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			refreshActs()
		end)
		row.built = true
	end
	row.q = q
	local on = draft.quest and draft.quest.id == q.id
	row.check:SetChecked(on)
	row.mark:SetShown(on)
	local color = GetQuestDifficultyColor and GetQuestDifficultyColor(q.level or 0)
	local hex = color and ("|cff%02x%02x%02x"):format(color.r * 255, color.g * 255, color.b * 255) or WHITE
	row.text:SetText(hex .. (q.title or "?") .. "|r")
	row.range:SetText((q.level or 0) > 0 and (hex .. "(" .. q.level .. ")|r") or "")
end)
ScrollUtil.InitScrollBoxListWithScrollBar(questBox, questBar, questView)
modeQuests:SetScript("OnClick", function() draft.mode = "quests" refreshActs() end)
modeZones:SetScript("OnClick", function() draft.mode = "zones" refreshActs() end)

-- Warlock Summons: where to, and for how much
local summonPanel = CreateFrame("Frame", nil, step2)
summonPanel:SetPoint("TOPLEFT", back2, "BOTTOMLEFT", 0, -10)
summonPanel:SetPoint("RIGHT", -16, 0)
summonPanel:SetHeight(260)
local sIcon = summonPanel:CreateTexture(nil, "ARTWORK")
sIcon:SetSize(54, 54)
sIcon:SetPoint("TOPRIGHT", 0, -4)
sIcon:SetTexture(SUMMON_ICON)
local destLabel = summonPanel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
destLabel:SetPoint("TOPLEFT", 8, -6)
destLabel:SetText("Summoning to")
local destBox = CreateFrame("EditBox", nil, summonPanel, "InputBoxTemplate")
destBox:SetSize(260, 24)
destBox:SetPoint("TOPLEFT", destLabel, "BOTTOMLEFT", 6, -4)
destBox:SetAutoFocus(false)
destBox:SetMaxLetters(P.TITLE_LEN)
destBox:HookScript("OnTextChanged", function(self) draft.dest = self:GetText() end)
W.autocomplete(destBox, function(text)
	local items = {}
	for _, spot in ipairs(A.spots(text)) do items[#items + 1] = { text = spot, value = spot } end
	return items
end, function(v) destBox:SetText(v) destBox:ClearFocus() end, 268)
local hereBtn = CreateFrame("Button", nil, summonPanel, "UIPanelButtonTemplate")
hereBtn:SetSize(110, 22)
hereBtn:SetPoint("LEFT", destBox, "RIGHT", 8, 0)
hereBtn:SetText("Where I am")
hereBtn:SetScript("OnClick", function()
	local sub, zone = GetSubZoneText and GetSubZoneText() or "", GetZoneText and GetZoneText() or ""
	destBox:SetText(zone ~= "" and zone or sub)
	W.bounce(hereBtn, 1.06)
end)

local priceLabel = summonPanel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
priceLabel:SetPoint("TOPLEFT", destBox, "BOTTOMLEFT", -6, -14)
priceLabel:SetText("Price")
local function moneyBox(anchor, icon, x)
	local e = CreateFrame("EditBox", nil, summonPanel, "InputBoxTemplate")
	e:SetSize(60, 24)
	e:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", x, -4)
	e:SetAutoFocus(false)
	e:SetNumeric(true)
	e:SetMaxLetters(4)
	e:SetJustifyH("RIGHT")
	e:SetScript("OnEscapePressed", e.ClearFocus)
	e:SetScript("OnEnterPressed", e.ClearFocus)
	local t = summonPanel:CreateTexture(nil, "ARTWORK")
	t:SetSize(14, 14)
	t:SetPoint("LEFT", e, "RIGHT", 4, 0)
	t:SetTexture(icon)
	return e, t
end
local goldBox, goldIcon = moneyBox(priceLabel, "Interface\\MoneyFrame\\UI-GoldIcon", 6)
local silverBox = moneyBox(priceLabel, "Interface\\MoneyFrame\\UI-SilverIcon", 96)
silverBox:SetMaxLetters(2)
goldBox:HookScript("OnTextChanged", function(self) draft.gold = tonumber(self:GetText()) or 0 end)
silverBox:HookScript("OnTextChanged", function(self) draft.silver = math.min(99, tonumber(self:GetText()) or 0) end)
local presets = { { "Free", 0 }, { "50s", 50 }, { "1g", 100 }, { "2g", 200 }, { "5g", 500 } }
local prevPreset
for _, pr in ipairs(presets) do
	local b = CreateFrame("Button", nil, summonPanel, "UIPanelButtonTemplate")
	b:SetSize(48, 20)
	if prevPreset then b:SetPoint("LEFT", prevPreset, "RIGHT", 4, 0) else b:SetPoint("LEFT", silverBox, "RIGHT", 30, 0) end
	b:SetText(pr[1])
	b:SetScript("OnClick", function()
		goldBox:SetText(tostring(math.floor(pr[2] / 100))) silverBox:SetText(tostring(pr[2] % 100))
		W.bounce(b, 1.1)
	end)
	prevPreset = b
end
local sHelp = summonPanel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
sHelp:SetPoint("TOPLEFT", goldBox, "BOTTOMLEFT", -6, -16)
sHelp:SetWidth(440)
sHelp:SetJustifyH("LEFT")
sHelp:SetSpacing(3)
sHelp:SetText(GREY .. "Players on every server see \"Summon to <place>\" with your price and can request one. They'll whisper you; invite them, and remember the Ritual of Summoning needs two helpers to click. Put \"have clickers\" in the note if you do.|r")

refreshActs = function()
	local c = draft.cat and A.category(draft.cat)
	local kind = catKind(c)
	local summon = kind == "summon"
	local questMode = kind == "quest" and draft.mode == "quests"
	local custom = not summon and not questMode and list.freeText(c)
	local listMode = not summon and not questMode and not custom
	summonPanel:SetShown(summon)
	modeQuests:SetShown(kind == "quest") modeZones:SetShown(kind == "quest")
	for _, b in ipairs(bgModes) do b:SetShown(kind == "battle") b:SetEnabled(draft.bgMode ~= b.mode) end
	if kind == "battle" or kind == "quest" then pickedText:SetAlpha(0) else pickedText:SetAlpha(1) end
	modeQuests:SetEnabled(not questMode) modeZones:SetEnabled(questMode)
	questBox:SetShown(questMode) questBar:SetShown(questMode) questHint:SetShown(questMode)
	filterBox:SetShown(listMode or questMode) showAll:SetShown(false) showAllLabel:SetShown(false)
	if filterBox.Instructions then
		filterBox.Instructions:SetText(questMode and "Type to find, or shift-click a quest in your log" or "Type to find...")
	end
	actBox:SetShown(listMode) actBar:SetShown(listMode)
	titleLabel:SetShown(custom) titleBox:SetShown(custom) list.titleTip:SetShown(custom)
	-- in your own words: the note comes right under the name, else it's at the foot, under the list
	noteLabel:ClearAllPoints() noteBox:ClearAllPoints()
	if custom then
		noteLabel:SetPoint("TOPLEFT", list.titleTip, "BOTTOMLEFT", -2, -16)
		noteBox:SetPoint("TOPLEFT", noteLabel, "BOTTOMLEFT", 6, -6)
	else
		noteLabel:SetPoint("BOTTOMLEFT", 16, 46)
		noteBox:SetPoint("BOTTOMLEFT", 22, 18)
	end
	noteBox:SetPoint("RIGHT", step2, "RIGHT", -18, 0)
	questEmpty:Hide()
	if questMode then
		local log = Q.log()
		local find = (filterBox:GetText() or ""):lower()
		local shown = {}
		for _, q in ipairs(log) do
			if find == "" or (q.title or ""):lower():find(find, 1, true) then shown[#shown + 1] = q end
		end
		questBox:SetDataProvider(CreateDataProvider(shown), ScrollBoxConstants.RetainScrollPosition)
		questEmpty:SetText(#log == 0 and "Your quest log is empty." or "No quest matches.")
		questEmpty:SetShown(#shown == 0)
		questHint:SetText(draft.quest and (GREEN .. "Quest picked|r") or (GREY .. "Pick one|r"))
		pickedText:SetShown(false)
		return
	end
	pickedText:SetShown(true)
	if summon then pickedText:SetText("") return end
	if custom then pickedText:SetText("") return end
	local text = filterBox:GetText() or ""
	local ids
	if text ~= "" then ids = A.search(text, c.id, 200) else ids = c.acts end
	local lvl, out = UnitLevel("player"), {}
	for _, id in ipairs(ids) do
		out[#out + 1] = id   -- every level, coloured; the list opens at the ones that fit you
	end
	actBox:SetDataProvider(CreateDataProvider(out), ScrollBoxConstants.RetainScrollPosition)
	if step2.scrollToFit and text == "" then
		step2.scrollToFit = nil
		-- at what's ticked, else at the ones that fit you
		local picked = false
		for _, id in ipairs(out) do if isPicked(id) then picked = true end end
		for i, id in ipairs(out) do
			if isPicked(id) or (not picked and A.fits(id, lvl)) then
				if actBox.ScrollToElementDataIndex then pcall(actBox.ScrollToElementDataIndex, actBox, i, ScrollBoxConstants.AlignBegin) end
				break
			end
		end
	end
	local n = #draft.acts
	pickedText:SetText(n == 0 and (GREY .. "Tick one or more|r") or (GREEN .. (n == 1 and A.name(draft.acts[1]) or n) .. " selected|r"))
end
filterBox:HookScript("OnTextChanged", function() refreshActs() end)
filterBox:SetScript("OnEnterPressed", function(self)
	-- Enter ticks the best match (in Quests, picks the first quest that matches)
	local c = draft.cat and A.category(draft.cat)
	if catKind(c) == "quest" and draft.mode == "quests" then
		local find = (self:GetText() or ""):lower()
		for _, q in ipairs(Q.log()) do
			if find ~= "" and (q.title or ""):lower():find(find, 1, true) then draft.quest = q break end
		end
		self:SetText("")
		self:ClearFocus()
		refreshActs()
		return
	end
	local best = c and A.search(self:GetText(), c.id, 1)[1]
	if best and not isPicked(best) then togglePick(best) end
	self:SetText("")
	self:ClearFocus()
	refreshActs()
end)
showAll:SetScript("OnClick", function() refreshActs() end)

openCategory = function(catID)
	if draft.cat ~= catID then
		-- keep picks that belong to the new category (the quick search already put one in)
		local keep = {}
		for _, id in ipairs(draft.acts) do if A.info[id] and A.info[id].cat == catID then keep[#keep + 1] = id end end
		draft.acts = keep
	end
	draft.cat = catID
	local c = A.category(catID)
	catTitle:SetText(c and c.name or "Custom")
	if catKind(c) == "summon" then
		destBox:SetText(draft.dest or "")
		goldBox:SetText(tostring(draft.gold or 0)) silverBox:SetText(tostring(draft.silver or 0))
	end
	W.fadeIn(step2, 0.2)
	step2.scrollToFit = true
	step1:Hide() step2:Show()
	noteBox:SetText(draft.note or "")
	titleBox:SetText(draft.title or "")
	refreshActs()
	if list.refresh then list.refresh() end
end
back2:SetScript("OnClick", function() step2:Hide() step1:Show() W.fadeIn(step1, 0.2) if list.refresh then list.refresh() end end)

-- footer: Back | status | Delist | List Group
local backBtn = CreateFrame("Button", nil, list.footer, "UIPanelButtonTemplate")
backBtn:SetSize(110, 24)
backBtn:SetPoint("BOTTOMLEFT")
backBtn:SetText("Back")
backBtn:SetScript("OnClick", function() back2:Click() end)
local listBtn = CreateFrame("Button", nil, list.footer, "UIPanelButtonTemplate")
listBtn:SetSize(140, 24)
listBtn:SetPoint("BOTTOMRIGHT")
local delistBtn = CreateFrame("Button", nil, list.footer, "UIPanelButtonTemplate")
delistBtn:SetSize(90, 24)
delistBtn:SetPoint("RIGHT", listBtn, "LEFT", -6, 0)
delistBtn:SetText("Delist")
delistBtn:SetScript("OnClick", function() if OpenGroup_Nearby then OpenGroup_Nearby.gameUnlist() end L.delist() end)
local listStatus = list.footer:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
listStatus:SetPoint("LEFT", backBtn, "RIGHT", 10, 0)
listStatus:SetPoint("RIGHT", delistBtn, "LEFT", -10, 0)
listStatus:SetJustifyH("LEFT")
listStatus:SetWordWrap(false)

-- the List click: our listing (hidden whispers, no click needed) and, for activities the game knows,
-- the game's own Group Finder listing: the click's one restricted call, so nothing else here
-- (no /who, no chat channel post)
listBtn:SetScript("OnClick", function()
	noteBox:ClearFocus() titleBox:ClearFocus() destBox:ClearFocus()
	local cc = draft.cat and A.category(draft.cat)
	local kind = catKind(cc)
	if kind == "summon" then
		local dest = P.clean(draft.dest or "", P.TITLE_LEN)
		if dest == "" then destBox:SetFocus() UIErrorsFrame:AddMessage("Where are you summoning to?", 1, .1, .1) return end
		local price = (draft.gold or 0) * 10000 + (draft.silver or 0) * 100
		if L.post(dest, draft.note, 0, P.SUMMON_CAT, {}, price) then
			db().summon = { dest = dest, gold = draft.gold, silver = draft.silver }
		end
		return
	end
	if kind == "battle" and draft.bgMode ~= "group" then
		local cAll = draft.cat and A.category(draft.cat)
		if cAll and #cAll.acts > 0 and #draft.acts == 0 then UIErrorsFrame:AddMessage("Tick at least one battleground.", 1, .1, .1) return end
		local title = (cAll and #cAll.acts > 0) and "" or (draft.title ~= "" and draft.title or "Battleground")
		L.post(title, draft.note, 0, draft.bgMode == "offer" and P.BGQ_OFFER or P.BGQ_WANT, draft.acts)
		return
	end
	if kind == "quest" and draft.mode == "quests" then
		if not draft.quest then UIErrorsFrame:AddMessage("Pick a quest, or shift-click one in your quest log.", 1, .1, .1) return end
		local gs = groupSpots()
		if gs then draft.need = P.needOfSpots(gs) end
		if draft.need == 0 then UIErrorsFrame:AddMessage("Pick at least one role.", 1, .1, .1) return end
		L.post(draft.quest.title, draft.note, draft.need, cc and not cc.fallback and cc.id or 0, {}, 0, draft.quest.id, gs)
		return
	end
	local gs = groupSpots()
	if gs then draft.need = P.needOfSpots(gs) end
	if draft.need == 0 then
		UIErrorsFrame:AddMessage(GetNumGroupMembers() <= 1 and "Pick at least one role you can play." or "Pick at least one role you need.", 1, .1, .1)
		return
	end
	local c = draft.cat and A.category(draft.cat)
	local title = draft.title or ""
	local own = list.freeText(c)
	title = own and P.clean(title, P.TITLE_LEN) or ""
	if own and title == "" then titleBox:SetFocus() UIErrorsFrame:AddMessage("Say what the group is for.", 1, .1, .1) return end
	-- (without the "Custom" activity, or players would see that name and not yours)
	if own then draft.acts = {} end
	if not own and #draft.acts == 0 then UIErrorsFrame:AddMessage("Tick at least one activity.", 1, .1, .1) return end
	local wireCat = (c and not c.fallback) and c.id or 0
	if L.post(title, draft.note, draft.need, wireCat, draft.acts, nil, nil, gs) then
		db().draft = { cat = draft.cat, acts = { unpack(draft.acts) }, need = draft.need, note = draft.note, title = draft.title }
		if c and not c.fallback and #draft.acts > 0 and OpenGroup_Nearby then
			OpenGroup_Nearby.gameList(draft.acts, draft.need, GetNumGroupMembers() <= 1)
		end
	end
end)

list.listBtn = listBtn
list.openCategory = function(id) openCategory(id) end
function list.setNeed(n) draft.need = n end
list.draft = draft
-- a fresh listing for these activities: ticked and in view, the last one's words gone
function list.start(cat, acts)
	draft.acts = { unpack(acts) }
	draft.note, draft.title = "", ""
	filterBox:SetText("")
	openCategory(cat)
	-- (again once the page is laid out: the list can't scroll before that)
	C_Timer.After(0, function() step2.scrollToFit = true refreshActs() end)
end
function list.refresh()
	paintRoles()
	local inStep2 = step2:IsShown()
	backBtn:SetEnabled(inStep2)
	listBtn:SetEnabled(inStep2 or L.mine ~= nil)
	listBtn:SetText(L.mine and "Update Listing" or "List Group")
	delistBtn:SetShown(L.mine ~= nil)
	listStatus:ClearAllPoints()
	listStatus:SetPoint("LEFT", backBtn, "RIGHT", 10, 0)
	listStatus:SetPoint("RIGHT", L.mine and delistBtn or listBtn, "LEFT", -10, 0)
	local peers = L.count(L.peers)
	local g = not L.mine and L.groupListing
	if g and not (UnitIsGroupLeader and UnitIsGroupLeader("player")) then
		-- our leader is listing the group: read only here
		listBtn:SetEnabled(false)
		listStatus:SetText(GREEN .. g.leader .. " is listing this group|r" .. GREY .. "  for " .. L.titleOf(g.l) .. "|r")
	elseif L.mine then
		local inGame = OpenGroup_Nearby and OpenGroup_Nearby.game.listed
		listStatus:SetText(GREEN .. "Listed|r" .. GREY .. "  on every server you can reach" .. (inGame and ", and in the game's Group Finder" or "") .. "|r")
	elseif peers == 0 then
		listStatus:SetText(GREY .. "No OpenGroup players known yet: see Settings.|r")
	else
		listStatus:SetText(GREY .. "Seen by " .. peers .. (peers == 1 and " OpenGroup player" or " OpenGroup players") .. "|r")
	end
end
-- the game's real activity list replaced the built-in one: drop picks of the stand-in ids
A.onReload = function()
	filterActs = {}
	local keep = {}
	for _, id in ipairs(draft.acts) do if A.info[id] then keep[#keep + 1] = id end end
	draft.acts = keep
	if win:IsShown() then
		if list.content:IsShown() then layoutBanners() end
		L.onChange()
	end
end

list.onShow = function()
	local saved = db().draft
	if type(saved) == "table" and not draft.loaded then
		draft.cat, draft.need, draft.note, draft.title = saved.cat, P.int(saved.need, 0, 7) or 0, saved.note or "", saved.title or ""
		draft.acts = {}
		for _, id in ipairs(type(saved.acts) == "table" and saved.acts or {}) do if A.info[id] then draft.acts[#draft.acts + 1] = id end end
	end
	local sm = db().summon
	if type(sm) == "table" and not draft.summonLoaded then
		draft.dest, draft.gold, draft.silver = sm.dest or "", P.int(sm.gold, 0, 9999) or 0, P.int(sm.silver, 0, 99) or 0
	end
	draft.summonLoaded = true
	draft.loaded = true
	layoutBanners()
	list.refresh()
end

-- --------------------------------------------------------------------------------------------
-- NETWORK

local net = page("network")
net.headerH = 58
local netTitle = net.header:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
netTitle:SetPoint("TOPLEFT", 4, -10)
netTitle:SetText("Settings")
local netSub = net.header:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
netSub:SetPoint("TOPLEFT", netTitle, "BOTTOMLEFT", 0, -6)
netSub:SetPoint("RIGHT", net.header, "RIGHT", -10, 0)
netSub:SetWordWrap(false)
netSub:SetJustifyH("LEFT")
netSub:SetText("How OpenGroup finds players and what it shares. Nothing shows in anyone's chat.")

-- top card: are we connected, and how many others are on
local card = CreateFrame("Frame", nil, net.content)
card:SetPoint("TOPLEFT", 10, -10) card:SetPoint("TOPRIGHT", -10, -10)
card:SetHeight(74)
card.bg = card:CreateTexture(nil, "BACKGROUND")
card.bg:SetAllPoints()
W.gradient(card.bg, 0.16, 0.1, 0.04, 0.9, 0.07, 0.05, 0.03, 0.9)
W.edge(card, 0.62, 0.48, 0.22, 1)
local cardIcon = card:CreateTexture(nil, "ARTWORK")
cardIcon:SetSize(50, 50)
cardIcon:SetPoint("LEFT", 12, 0)
cardIcon:SetTexture(L.ICON)
local shardBig = card:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
shardBig:SetPoint("TOPLEFT", cardIcon, "TOPRIGHT", 14, -2)
local peersText = card:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
peersText:SetPoint("TOPLEFT", shardBig, "BOTTOMLEFT", 0, -6)
peersText:SetPoint("RIGHT", card, "RIGHT", -12, 0)
peersText:SetJustifyH("LEFT")
peersText:SetWordWrap(false)
net.light = card:CreateTexture(nil, "ARTWORK")
net.light:SetSize(10, 10)
net.light:SetPoint("TOPRIGHT", -14, -14)
if net.light.SetMask then pcall(net.light.SetMask, net.light, "Interface\\CharacterFrame\\TempPortraitAlphaMask") end
net.number = card:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
net.number:SetPoint("RIGHT", net.light, "LEFT", -8, 0)
shardBig:SetPoint("RIGHT", net.number, "LEFT", -10, 0)
shardBig:SetJustifyH("LEFT")
shardBig:SetWordWrap(false)
-- the numbers for troubleshooting, out of the way
card:EnableMouse(true)
card:SetScript("OnEnter", function(self)
	local st = L.stats
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
	GameTooltip:SetText("Connection")
	GameTooltip:AddLine(("Messages sent %d, received %d, refused %d"):format(st.sent, st.got, st.refused), 1, 1, 1)
	GameTooltip:AddLine(("Hellos %d, players others told you about %d, waiting to go out %d"):format(st.probes or 0, st.learned or 0, L.queued()), 1, 1, 1)
	GameTooltip:AddLine("/og channel and /og status say more.", .6, .6, .6)
	GameTooltip:Show()
end)
card:SetScript("OnLeave", GameTooltip_Hide)

local function sectionBar(anchor, text, y)
	local f = CreateFrame("Frame", nil, net.content)
	f:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y or -14)
	f:SetPoint("RIGHT", net.content, "RIGHT", -10, 0)
	f:SetHeight(28)
	W.bar(f)
	f.text = f:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	f.text:SetPoint("LEFT", 10, 0)
	f.text:SetText(text)
	return f
end

-- settings: everything you can switch, in one place (two columns)
do
	local bar = sectionBar(card, "Settings")
	net.settingsBar = bar
	local Nb = OpenGroup_Nearby
	local function on(key) return db()[key] ~= false end
	local function set(key) return function(v) db()[key] = v and true or false end end
	local items = {
		{ "Share LFG chat", function() return Nb.shareChat() end, set("shareChat"),
			"LookingForGroup chat is per chat number. When you're the OpenGroup player passing on yours, its group posts go to OpenGroup players on every other number (the poster's name, the post and its age). Where the game shows no number, yours are still passed on." },
		{ "Share Trade chat", function() return Nb.shareTrade() end, set("shareTrade"),
			"When you're in a city and passing on your chat number's lines, its trade ads and crafter posts go to OpenGroup players everywhere (World chat). Chatter, gold sellers, boosts and websites are never passed on." },
		{ "List in the game's finder", function() return on("gameList") end, set("gameList"),
			"When you list for a dungeon or another activity the game knows, OpenGroup lists you in the game's own Group Finder too, so players without the addon see it. Solo or as leader only." },
		{ "Tell my party", function() return on("tellParty") end, set("tellParty"),
			"When you list a group, OpenGroup says so in party chat: what it's listed for and which roles it's looking for." },
		{ "Say hello to players nearby", function() return on("nearHello") end, set("nearHello"),
			"Players you mouse over or walk past get a quiet, hidden hello (one every 2 seconds, each at most once a session), so OpenGroup finds the users around you. Nobody sees anything." },
		{ "Hidden channel", function() return on("channel") end, set("channel"),
			"OpenGroup joins one chat channel you never see, so your listing and other servers' groups reach every OpenGroup player at once instead of a few at a time. It takes one of your channel slots. Turned off, everything goes by hidden whispers." },
		{ "Search all languages", function() return Nb.allLanguages() end, function(v) db().langAll = v and true or false end,
			"The game's search only shows your own language unless asked for more. Pick single languages in Browse's Filter menu." },
		{ "Ask about new quests", function() return on("questPrompt") end, set("questPrompt"),
			"When you accept a quest people group for (elite, group or dungeon quests, or ones with something to kill), Browse offers to list you for it or show the groups for it. The list doesn't change until you ask." },
		{ "Tell me about matches", function() return on("matchAlerts") end, set("matchAlerts"),
			"While you're listed, a popup tells you when someone turns up for the same thing who fits: players with a role your group needs, or groups that need a role you play. From OpenGroup, LFG chat and the Group Finder." },
		{ "Popups near dungeons", function() return on("nearPopups") end, set("nearPopups"),
			"At a dungeon's entrance, a card shows a group there that needs a role you can play. While you list a group, a card shows players who fit and are at the dungeon or right by you. When you're listed on your own, this also tells other OpenGroup players that you're at that dungeon's entrance (nothing else about where you are)." },
		{ "Alert sound", function() return on("matchSound") end, set("matchSound"),
			"The match popup plays the game's alert sound." },
		{ "Suggest groups for quests", function() return on("questNeeds") end, set("questNeeds"),
			"Shows when a quest you're on needs a dungeon, an elite or a rare, with Find groups and Make a group. It reads your quest log, and Polestar, RestedXP and Questie if you have them." },
		{ "Show groups as cards", function() return browse.cardsOn and browse.cardsOn() end, function(v) if browse.setCards then browse.setCards(v) end end,
			"Two groups per line, with each slot spelled out (Tank, need heal, open) and Ask to join and Whisper on the card. The Cards / Rows button next to Filter switches too." },
	}
	-- three groups side by side; each label ends where its column does
	local byName = {}
	for _, it in ipairs(items) do byName[it[1]] = it end
	local groups = {
		{ "Sharing", { "Share LFG chat", "Share Trade chat", "List in the game's finder", "Tell my party" } },
		{ "Finding players", { "Hidden channel", "Say hello to players nearby", "Search all languages", "Suggest groups for quests" } },
		{ "Alerts and looks", { "Tell me about matches", "Popups near dungeons", "Alert sound", "Ask about new quests", "Show groups as cards" } },
	}
	local area = CreateFrame("Frame", nil, net.content)
	area:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -8)
	area:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
	area:SetHeight(144)
	net.boxes = {}
	for g, group in ipairs(groups) do
		local col = CreateFrame("Frame", nil, area)
		col:SetHeight(144)
		group.col = col
		local head = col:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		head:SetPoint("TOPLEFT", 6, 0)
		head:SetText(group[1])
		for i, name in ipairs(group[2]) do
			local it = byName[name]
			local cb = CreateFrame("CheckButton", nil, col, "UICheckButtonTemplate")
			cb:SetSize(22, 22)
			cb:SetPoint("TOPLEFT", 2, -18 - (i - 1) * 24)
			local lbl = col:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
			lbl:SetPoint("LEFT", cb, "RIGHT", 2, 1)
			lbl:SetPoint("RIGHT", col, "RIGHT", -4, 0)
			lbl:SetJustifyH("LEFT")
			lbl:SetWordWrap(false)
			lbl:SetText(it[1])
			-- the label clicks too
			cb:SetHitRectInsets(0, -140, 0, 0)
			cb:SetScript("OnShow", function(self) self:SetChecked(it[2]()) end)
			cb:SetScript("OnClick", function(self) it[3](self:GetChecked()) L.onChange() end)
			cb:SetScript("OnEnter", function(self)
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetText(it[1])
				GameTooltip:AddLine(it[4], 1, 1, 1, true)
				GameTooltip:Show()
			end)
			cb:SetScript("OnLeave", GameTooltip_Hide)
			net.boxes[name] = cb
		end
	end
	-- a third of the width each, whatever size the window is
	local function place()
		local w = (area:GetWidth() or 0) / 3
		if w < 60 then return end
		for g, group in ipairs(groups) do
			group.col:ClearAllPoints()
			group.col:SetPoint("TOPLEFT", (g - 1) * w, 0)
			group.col:SetWidth(w)
		end
	end
	area:SetScript("OnSizeChanged", place)
	area:SetScript("OnShow", place)
	place()
	net.settingsLast = area
end
-- finding players: mostly automatic; the footer's Find players runs one more /who search
local scanBtn = CreateFrame("Button", nil, net.footer, "UIPanelButtonTemplate")
scanBtn:SetSize(130, 24)
scanBtn:SetText("Find players")
scanBtn:SetScript("OnClick", function() L.scan.click() end)
scanBtn:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText("Find players")
	GameTooltip:AddLine("OpenGroup grows by itself: it quietly says hello to your friends, guild, group, anyone you whisper and players around you, and every OpenGroup player you meet shares who they know. This runs one more /who search for OpenGroup players (it sees everyone).", 1, 1, 1, true)
	GameTooltip:Show()
end)
scanBtn:SetScript("OnLeave", GameTooltip_Hide)
local scanSpin = W.spinner(net.footer, 18)
scanSpin:SetPoint("RIGHT", scanBtn, "LEFT", -6, 0)
local scanText = net.content:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
scanText:SetPoint("BOTTOMLEFT", 14, 10)
scanText:SetPoint("RIGHT", net.content, "RIGHT", -16, 0)
scanText:SetJustifyH("LEFT")
scanText:SetWordWrap(false)

-- who you know, by shard, newest first
local peersBar = sectionBar(net.settingsLast, "Players", -8)
local shardChips = net.content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
shardChips:SetPoint("TOPLEFT", peersBar, "BOTTOMLEFT", 6, -8)
shardChips:SetPoint("RIGHT", net.content, "RIGHT", -16, 0)
-- hover the shard counts: how much of each shard's Group Finder matches yours (shared or not)
do
	local hover = CreateFrame("Frame", nil, net.content)
	hover:SetPoint("TOPLEFT", shardChips, "TOPLEFT", 0, 2)
	hover:SetPoint("BOTTOMRIGHT", shardChips, "BOTTOMRIGHT", 0, -2)
	hover:EnableMouse(true)
	hover:SetScript("OnEnter", function(self)
		local Nb = OpenGroup_Nearby
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText(L.CHAN .. " numbers and servers")
		GameTooltip:AddLine("The number the game puts after Trade, LookingForGroup and General (Trade - City 47) isn't a server. Several numbers can share one hidden server, and with it one Group Finder, LookingForGroup channel and Trade chat. OpenGroup shows it as " .. L.CHAN .. " 47.", 1, 1, 1, true)
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Your server: " .. (Nb and Nb.serverName() or "?"), .25, 1, .25, true)
		local ov = Nb and Nb.overlapText and Nb.overlapText()
		if ov then
			GameTooltip:AddLine("How much of each number's Group Finder you already see in yours:", 1, 1, 1, true)
			for part in ov:gmatch("[^,]+") do GameTooltip:AddLine("  " .. part:gsub("^%s+", ""), .9, .9, .9) end
			GameTooltip:AddLine("Close to 100% means the same server as you; close to 0% another server.", .6, .6, .6, true)
		else
			GameTooltip:AddLine("Nothing passed on from another number yet, so OpenGroup can't tell which share your server.", .8, .8, .8, true)
		end
		GameTooltip:Show()
	end)
	hover:SetScript("OnLeave", GameTooltip_Hide)
end
shardChips:SetJustifyH("LEFT")
local peerRows = {}
for i = 1, 8 do
	local r = CreateFrame("Frame", nil, net.content)
	r:SetHeight(20)
	r:SetPoint("TOPLEFT", i == 1 and shardChips or peerRows[i - 1], "BOTTOMLEFT", 0, i == 1 and -8 or -1)
	r:SetPoint("RIGHT", net.content, "RIGHT", -16, 0)
	r.dot = r:CreateTexture(nil, "ARTWORK")
	r.dot:SetSize(8, 8)
	r.dot:SetPoint("LEFT", 2, 0)
	r.name = r:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	r.name:SetPoint("LEFT", r.dot, "RIGHT", 8, 0)
	r.info = r:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	r.info:SetPoint("RIGHT", 0, 0)
	peerRows[i] = r
end

-- footer: the cross-shard test
local pingBtn = CreateFrame("Button", nil, net.footer, "UIPanelButtonTemplate")
pingBtn:SetSize(130, 24)
pingBtn:SetPoint("RIGHT")
scanBtn:SetPoint("RIGHT", pingBtn, "LEFT", -6, 0)
pingBtn:SetText("Test my target")
pingBtn:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText("Test my target")
	GameTooltip:AddLine("Target a player who runs OpenGroup and click: chat says whether hidden messages reach them and come back.", 1, 1, 1, true)
	GameTooltip:Show()
end)
pingBtn:SetScript("OnLeave", GameTooltip_Hide)
pingBtn:SetScript("OnClick", function()
	local name = L.unitName("target")
	if not name or not UnitIsPlayer("target") then UIErrorsFrame:AddMessage("Target a player who runs OpenGroup first.", 1, .1, .1) return end
	L.ping(name)
end)
local versionText = net.footer:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
versionText:SetPoint("LEFT", 6, 0)
versionText:SetPoint("RIGHT", scanBtn, "LEFT", -28, 0)
versionText:SetJustifyH("LEFT")
versionText:SetWordWrap(false)

function net.refresh()
	local myShard = L.shard()
	local peers, shards, online = L.count(L.peers), {}, 0
	local live = L.live()
	for name, p in pairs(L.peers) do
		if p.shard and p.shard > 0 then shards[p.shard] = (shards[p.shard] or 0) + 1 end
		if live[name] and time() - (p.seen or 0) < 900 then online = online + 1 end
	end
	-- the card: the state in a few words, what it means under it, and a light in its colour
	local others = online == 0 and "Nobody else is on right now." or ("%d OpenGroup %s on right now."):format(online, online == 1 and "player is" or "players are")
	local state = L.channel.state()
	local HEAD = {
		live = { "Connected", others, 0.3, 0.9, 0.3 },
		list = { "Receiving only", "Your messages don't get through. Trial accounts can't send any.", 1, 0.65, 0.2 },
		trying = { "Connecting...", "This can take a minute after you log in.", 1, 0.82, 0.2 },
		wait = { "Connecting...", "This can take a minute after you log in.", 1, 0.82, 0.2 },
		full = { "Slower connection", "You're in too many chat channels, so players are found by whisper.", 1, 0.65, 0.2 },
		shut = { "Slower connection", "The hidden channel isn't letting you in, so players are found by whisper.", 1, 0.65, 0.2 },
		off = { "Hidden channel off", "Players are found by whisper only, which is slower.", 0.6, 0.6, 0.6 },
	}
	local h = HEAD[state]
	net.headline = h[1]
	shardBig:SetText(GOLD .. h[1] .. "|r")
	peersText:SetText(h[2])
	net.light:SetColorTexture(h[3], h[4], h[5], 1)
	net.number:SetText(myShard > 0 and (L.CHAN .. " " .. myShard) or "")
	local s = L.scan
	scanText:SetText(s.status or "")
	scanBtn:SetEnabled(not s.inFlight)
	if s.inFlight and not scanSpin:IsShown() then scanSpin:Start() elseif not s.inFlight and scanSpin:IsShown() then scanSpin:Stop() end
	local keys = {}
	for k in pairs(shards) do keys[#keys + 1] = k end
	table.sort(keys, function(a, b) return shards[a] > shards[b] end)
	local parts = {}
	for i, k in ipairs(keys) do
		if i > 10 then parts[#parts + 1] = GREY .. "+" .. (#keys - 10) .. " more|r" break end
		parts[#parts + 1] = ("%s" .. L.CHAN .. " %d|r %s%d|r"):format(OpenGroup_Nearby.sameServer(k) and GREEN or GOLD, k, GREY, shards[k])
	end
	shardChips:SetText(#parts > 0 and table.concat(parts, "    ") or peers == 0 and (GREY .. "Nobody yet. Players appear here as OpenGroup finds them.|r") or " ")
	local recent = L.recent(#peerRows)
	for i, r in ipairs(peerRows) do
		local name = recent[i]
		if name then
			local p = L.peers[name]
			local fresh = live[name] and time() - (p.seen or 0) < 900
			r.dot:SetColorTexture(fresh and 0.25 or 0.4, fresh and 1 or 0.4, fresh and 0.25 or 0.4, 1)
			r.name:SetText(L.short(name) .. (p.level and p.level > 0 and (GREY .. "  " .. p.level .. "|r") or ""))
			-- (without a number, only when we last heard them)
			local shardText = (p.shard or 0) > 0 and (L.CHAN .. " " .. p.shard) or ""
			r.info:SetText(("%s%s|r   %s"):format(((p.shard or 0) > 0 and OpenGroup_Nearby.sameServer(p.shard)) and GREEN or (p.shard or 0) > 0 and GOLD or GREY, shardText,
				live[name] and (ago(time() - (p.seen or 0)) .. " ago") or "offline"))
			-- a short window: rows that would run into the search line stay hidden
			local bottom, floor = r:GetBottom(), scanText:GetTop()
			r:SetShown(not (type(bottom) == "number" and type(floor) == "number" and bottom < floor + 4))
		else r:Hide() end
	end
	versionText:SetText("OpenGroup " .. L.VERSION .. (L.newest and ("   |cffff8040" .. L.newest .. " is out|r") or ""))
end

-- --------------------------------------------------------------------------------------------
-- the "Listed" light on the title bar, and the toast when a listing goes out

local listedLight = CreateFrame("Frame", nil, win)
listedLight:SetSize(90, 18)
listedLight:SetPoint("TOPRIGHT", -34, -3)
listedLight:SetFrameLevel(win:GetFrameLevel() + 10)
local dot = listedLight:CreateTexture(nil, "OVERLAY")
dot:SetSize(16, 16)
dot:SetPoint("LEFT")
dot:SetAtlas("groupfinder-icon-greencheckmark")
local dotText = listedLight:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
dotText:SetPoint("LEFT", dot, "RIGHT", 3, 0)
dotText:SetText(GREEN .. "Listed|r")
W.pulse(dot, 0.3, 0.8):Play()
listedLight:Hide()

-- the queue eye: while listed, the game's Looking For Group eye turns over the portrait
do
	local holder = CreateFrame("Frame", nil, win)
	holder:SetSize(60, 60)
	local portrait = win.GetPortrait and win:GetPortrait() or win.portrait
	if portrait then holder:SetPoint("CENTER", portrait, "CENTER") else holder:SetPoint("TOPLEFT", -5, 7) end
	holder:SetFrameLevel(win:GetFrameLevel() + 20)
	local eye = holder:CreateTexture(nil, "OVERLAY")
	eye:SetAllPoints()
	eye:SetTexture("Interface\\LFGFrame\\LFG-Eye")
	eye:SetTexCoord(0, 0.125, 0, 0.25)
	holder:Hide()
	local animate = AnimateTexCoords
	holder:SetScript("OnUpdate", function(_, el)
		if animate then pcall(animate, eye, 512, 256, 64, 64, 29, el, 0.08) end
	end)
	local fadeIn = holder:CreateAnimationGroup()
	local a = fadeIn:CreateAnimation("Alpha") a:SetFromAlpha(0) a:SetToAlpha(1) a:SetDuration(0.4)
	local sc = fadeIn:CreateAnimation("Scale")
	if sc.SetScaleFrom then sc:SetScaleFrom(0.6, 0.6) sc:SetScaleTo(1, 1) else sc:SetScale(1, 1) end
	sc:SetDuration(0.4) sc:SetSmoothing("OUT")
	win.eyeStart = function() holder:Show() fadeIn:Stop() fadeIn:Play() end
	win.eyeStop = function() holder:Hide() end
	holder:EnableMouse(true)
	holder:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Listed")
		if L.mine then GameTooltip:AddLine(L.titleOf(L.mine), 1, 1, 1) end
		GameTooltip:AddLine("OpenGroup players on every server can see you.", .8, .8, .8, true)
		GameTooltip:Show()
	end)
	holder:SetScript("OnLeave", GameTooltip_Hide)
	holder:SetScript("OnMouseUp", function() showPage("list") end)
end
listedLight:SetScript("OnMouseUp", function() showPage("list") end)
listedLight:EnableMouse(true)

local toast = CreateFrame("Frame", nil, win)
toast:SetSize(360, 96)
toast:SetPoint("CENTER", body, "CENTER", 0, 40)
toast:SetFrameLevel(win:GetFrameLevel() + 40)
toast.bg = toast:CreateTexture(nil, "BACKGROUND")
toast.bg:SetAllPoints()
toast.bg:SetColorTexture(0, 0, 0, 0.82)
toast.edge = toast:CreateTexture(nil, "BORDER")
toast.edge:SetPoint("TOPLEFT", -1, 1) toast.edge:SetPoint("BOTTOMRIGHT", 1, -1)
toast.edge:SetColorTexture(1, 0.82, 0, 0.6)
toast.edge:SetDrawLayer("BACKGROUND", -1)
toast.glow = toast:CreateTexture(nil, "ARTWORK")
toast.glow:SetPoint("TOPLEFT", -40, 30) toast.glow:SetPoint("BOTTOMRIGHT", 40, -30)
toast.glow:SetTexture("Interface\\Cooldown\\star4")
toast.glow:SetBlendMode("ADD")
toast.glow:SetVertexColor(1, 0.8, 0.3, 0.5)
toast.icon = toast:CreateTexture(nil, "OVERLAY")
toast.icon:SetSize(52, 52)
toast.icon:SetPoint("LEFT", 18, 0)
toast.icon:SetAtlas("groupfinder-icon-greencheckmark")
toast.title = toast:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
toast.title:SetPoint("TOPLEFT", toast.icon, "TOPRIGHT", 14, -4)
toast.sub = toast:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
toast.sub:SetPoint("TOPLEFT", toast.title, "BOTTOMLEFT", 0, -6)
toast.sub:SetWidth(260)
toast.sub:SetJustifyH("LEFT")
toast:Hide()
do
	local g = toast:CreateAnimationGroup()
	local s1 = g:CreateAnimation("Scale")
	if s1.SetScaleFrom then s1:SetScaleFrom(0.7, 0.7) s1:SetScaleTo(1, 1) else s1:SetScale(1, 1) end
	s1:SetDuration(0.22) s1:SetSmoothing("OUT") s1:SetOrder(1)
	local a1 = g:CreateAnimation("Alpha") a1:SetFromAlpha(0) a1:SetToAlpha(1) a1:SetDuration(0.18) a1:SetOrder(1)
	local hold = g:CreateAnimation("Alpha") hold:SetFromAlpha(1) hold:SetToAlpha(1) hold:SetDuration(1.6) hold:SetOrder(2)
	local a2 = g:CreateAnimation("Alpha") a2:SetFromAlpha(1) a2:SetToAlpha(0) a2:SetDuration(0.45) a2:SetOrder(3)
	g:SetScript("OnFinished", function() toast:Hide() end)
	toast.anim = g
	local gg = toast.glow:CreateAnimationGroup()
	local r = gg:CreateAnimation("Rotation") r:SetDegrees(90) r:SetDuration(2.4)
	local ga = gg:CreateAnimation("Alpha") ga:SetFromAlpha(0.9) ga:SetToAlpha(0) ga:SetDuration(2.2) ga:SetSmoothing("IN")
	toast.glowAnim = gg
end
local function showToast(title, sub, icon)
	toast.title:SetText(title)
	toast.sub:SetText(sub)
	if icon then toast.icon:SetTexture(icon) toast.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	else toast.icon:SetAtlas("groupfinder-icon-greencheckmark") toast.icon:SetTexCoord(0, 1, 0, 1) end
	toast:Show()
	toast.anim:Stop() toast.anim:Play()
	toast.glowAnim:Stop() toast.glowAnim:Play()
end

-- --------------------------------------------------------------------------------------------
-- the queued banner: while listed, every tab shows what you're queued for at the top, with the
-- turning eye, a soft glow on its edge and a light that sweeps across it now and then

local ROLE_NAMES = { [1] = "Tank", [2] = "Healer", [4] = "Damage" }
local function roleNames(need)
	local out = {}
	for _, r in ipairs({ 1, 2, 4 }) do if need % (r * 2) >= r then out[#out + 1] = ROLE_NAMES[r] end end
	return #out > 0 and table.concat(out, ", ") or "any role"
end
local function clock(sec)
	sec = math.max(0, math.floor(sec))
	if sec >= 3600 then return ("%d:%02d:%02d"):format(sec / 3600, (sec % 3600) / 60, sec % 60) end
	return ("%d:%02d"):format(sec / 60, sec % 60)
end

local qbar = CreateFrame("Button", nil, body)
qbar:SetPoint("TOPLEFT", 6, -6)
qbar:SetPoint("TOPRIGHT", -6, -6)
qbar:SetHeight(60)
qbar:SetFrameLevel(body:GetFrameLevel() + 15)
qbar.bg = qbar:CreateTexture(nil, "BACKGROUND")
qbar.bg:SetAllPoints()
W.gradient(qbar.bg, 0.2, 0.14, 0.05, 0.98, 0.09, 0.065, 0.035, 0.98)
qbar.wash = qbar:CreateTexture(nil, "BACKGROUND", nil, 1)
qbar.wash:SetPoint("TOPLEFT") qbar.wash:SetPoint("BOTTOMLEFT")
qbar.wash:SetWidth(180)
W.gradient(qbar.wash, 0.3, 1, 0.3, 0.16, 0.3, 1, 0.3, 0)
-- the game's own dialog border (the classic bevelled edge), warming slowly between bronze and gold
qbar.border = CreateFrame("Frame", nil, qbar, BackdropTemplateMixin and "BackdropTemplate" or nil)
qbar.border:SetPoint("TOPLEFT", -5, 5) qbar.border:SetPoint("BOTTOMRIGHT", 5, -5)
qbar.border:SetFrameLevel(qbar:GetFrameLevel() + 3)
if qbar.border.SetBackdrop then
	qbar.border:SetBackdrop({ edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 16 })
	qbar.border:SetBackdropBorderColor(0.8, 0.65, 0.4, 1)
else
	W.edge(qbar, 0.62, 0.48, 0.22, 1)
end
qbar.sheen = W.sheen(qbar, 70, 3.5)

qbar.eyeGlow = qbar:CreateTexture(nil, "ARTWORK")
qbar.eyeGlow:SetTexture("Interface\\Cooldown\\star4")
qbar.eyeGlow:SetBlendMode("ADD")
qbar.eyeGlow:SetVertexColor(0.4, 1, 0.4, 1)
qbar.eyeGlow:SetSize(70, 70)
qbar.eyeGlow:SetPoint("CENTER", qbar, "LEFT", 35, 0)
W.pulse(qbar.eyeGlow, 0.25, 2.2):Play()   -- a slow breath, no spin
qbar.eye = qbar:CreateTexture(nil, "OVERLAY")
qbar.eye:SetSize(46, 46)
qbar.eye:SetPoint("LEFT", 12, 0)
qbar.eye:SetTexture("Interface\\LFGFrame\\LFG-Eye")
qbar.eye:SetTexCoord(0, 0.125, 0, 0.25)

qbar.top = qbar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
qbar.top:SetPoint("TOPLEFT", qbar.eye, "TOPRIGHT", 12, -2)
qbar.title = qbar:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
qbar.title:SetPoint("TOPLEFT", qbar.top, "BOTTOMLEFT", 0, -4)
qbar.title:SetJustifyH("LEFT")
qbar.title:SetWordWrap(false)

qbar.leave = CreateFrame("Button", nil, qbar, "UIPanelButtonTemplate")
qbar.leave:SetSize(72, 22)
qbar.leave:SetPoint("RIGHT", -10, 0)
qbar.leave:SetText("Leave")
qbar.leave:SetScript("OnClick", function() if OpenGroup_Nearby then OpenGroup_Nearby.gameUnlist() end L.delist() end)
-- auto invite: turns it on and off (groups only); the label says whether it's running
qbar.auto = CreateFrame("Button", nil, qbar, "UIPanelButtonTemplate")
qbar.auto:SetSize(92, 22)
qbar.auto:SetPoint("RIGHT", qbar.leave, "LEFT", -6, 0)
qbar.auto:SetText("Auto Invite")
qbar.auto:SetScript("OnClick", function() if OpenGroup_AutoInvite then OpenGroup_AutoInvite.toggle() end end)
-- find players for the first open spot (groups only)
qbar.find = CreateFrame("Button", nil, qbar, "UIPanelButtonTemplate")
qbar.find:SetSize(92, 22)
qbar.find:SetPoint("RIGHT", qbar.auto, "LEFT", -6, 0)
-- one line in LookingForGroup chat, its own click (the game wants one for chat channels)
qbar.lfg = CreateFrame("Button", nil, qbar, "UIPanelButtonTemplate")
qbar.lfg:SetSize(92, 22)
qbar.lfg:SetText("Post in LFG")
qbar.lfg:SetScript("OnClick", function() if L.postLFGNow then L.postLFGNow() end end)
qbar.lfg:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	GameTooltip:SetText("Post in LFG chat")
	GameTooltip:AddLine("Posts one line about your listing in your LookingForGroup channel, so players without OpenGroup see it. Each click posts once.", 1, 1, 1, true)
	GameTooltip:Show()
end)
qbar.lfg:SetScript("OnLeave", GameTooltip_Hide)
qbar.find:SetText("Find players")
qbar.find:SetScript("OnClick", function()
	local spots = L.mine and type(L.mine.spots) == "table" and L.mine.spots or {}
	if OpenGroup_UI and OpenGroup_UI.find then OpenGroup_UI.find.open(spots[1] or P.spot(0)) end
end)
qbar.roles = {}
for i = 3, 1, -1 do
	local t = qbar:CreateTexture(nil, "OVERLAY")
	t:SetSize(26, 26)
	if i == 3 then t:SetPoint("RIGHT", qbar.lfg, "LEFT", -10, 0) else t:SetPoint("RIGHT", qbar.roles[i + 1], "LEFT", -2, 0) end
	qbar.roles[i] = t
end
qbar.title:SetPoint("RIGHT", qbar.roles[1], "LEFT", -10, 0)
qbar:Hide()

do
	local g = qbar:CreateAnimationGroup()
	local t1 = g:CreateAnimation("Translation") t1:SetOffset(0, 14) t1:SetDuration(0) t1:SetOrder(1)
	local t2 = g:CreateAnimation("Translation") t2:SetOffset(0, -14) t2:SetDuration(0.35) t2:SetOrder(2) t2:SetSmoothing("OUT")
	local a = g:CreateAnimation("Alpha") a:SetFromAlpha(0) a:SetToAlpha(1) a:SetDuration(0.35) a:SetOrder(2)
	qbar.enter = g
end

local function paintQueueBar()
	local m = L.mine
	-- a party member: our leader's listing, shown read only
	local member = not m and L.groupListing
	if member then m = member.l m.at = member.at end
	if not m then return end
	local summon = m.cat == P.SUMMON_CAT
	local solo = GetNumGroupMembers() <= 1
	local bgq = isBGQ(m.cat)
	local what = summon and "Selling summons" or m.cat == P.BGQ_OFFER and "Queueing people for" or m.cat == P.BGQ_WANT and "Waiting for a queue"
		or solo and ("Queued as " .. roleNames(m.need or 0)) or ("Looking for " .. roleNames(m.need or 0))
	local n = browse.matchCount or 0
	local noun = m.cat == P.BGQ_OFFER and (n == 1 and " player wants one" or " players want one")
		or m.cat == P.BGQ_WANT and (n == 1 and " player can queue you" or " players can queue you")
		or iAmLeader() and (n == 1 and " player for you" or " players for you") or (n == 1 and " group for you" or " groups for you")
	local found = summon and "" or ("   " .. (n > 0 and GOLD or GREY) .. n .. noun .. "|r")
	qbar.top:SetText(GREEN .. what .. "|r" .. GREY .. "   " .. clock(time() - m.at) .. "|r" .. found)
	qbar.title:SetText((bgq and bgNames(m) or L.titleOf(m)) .. (summon and ("  " .. GOLD .. coins(m.price) .. "|r") or ""))
	local slots = {}
	if summon then slots[1] = "summon" elseif bgq then slots[1] = "bgq" else for _, r in ipairs(ROLES) do if has(m.need, r) then slots[#slots + 1] = r end end end
	for i = 1, 3 do
		local t = qbar.roles[3 - #slots + i]
		local r = slots[i]
		if t and (r == "summon" or r == "bgq") then t:SetTexture(r == "summon" and SUMMON_ICON or BGQ_ICON) t:SetTexCoord(0.07, 0.93, 0.07, 0.93) t:Show()
		elseif t and r then t:SetAtlas(W.ROLE_ATLAS[r]) t:SetTexCoord(0, 1, 0, 1) t:Show() end
	end
	for i = 1, 3 - #slots do qbar.roles[i]:Hide() end
	local AI = OpenGroup_AutoInvite
	if member then qbar.top:SetText(GREEN .. "Your group is listed|r" .. GREY .. "   by " .. member.leader .. "   " .. clock(time() - (member.at or time())) .. "|r") end
	qbar.leave:SetShown(not member)
	qbar.auto:SetShown(not summon and not bgq and not solo and not member)
	qbar.find:SetShown(not summon and not bgq and not solo and not member)
	qbar.lfg:ClearAllPoints()
	qbar.lfg:SetPoint("RIGHT", qbar.find:IsShown() and qbar.find or qbar.auto:IsShown() and qbar.auto or qbar.leave, "LEFT", -6, 0)
	qbar.lfg:SetShown(not member)
	qbar.auto:SetText(AI and AI.on and (GREEN .. "Auto: On|r") or "Auto Invite")
end

local qTick = 0
qbar:SetScript("OnUpdate", function(_, el)
	if AnimateTexCoords then pcall(AnimateTexCoords, qbar.eye, 512, 256, 64, 64, 29, el, 0.08) end
	if qbar.border.SetBackdropBorderColor then
		local w = (math.sin(GetTime() * 2.6) + 1) / 2
		qbar.border:SetBackdropBorderColor(0.72 + 0.28 * w, 0.56 + 0.26 * w, 0.32 + 0.12 * w, 1)
	end
	qTick = qTick + el
	if qTick > 1 then qTick = 0 paintQueueBar() end
end)
qbar:SetScript("OnClick", function() showPage((browse.matchCount or 0) > 0 and "browse" or "list") end)
qbar:SetScript("OnEnter", function(self)
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
	GameTooltip:SetText("You're listed")
	GameTooltip:AddLine("OpenGroup players on every server can see you. Your listing is re-sent every 90 seconds while you're online.", 1, 1, 1, true)
	GameTooltip:AddLine((browse.matchCount or 0) > 0 and "Click to see who fits (top of Browse)." or "Click to change it.", 0, 1, 0)
	GameTooltip:Show()
end)
qbar:SetScript("OnLeave", GameTooltip_Hide)

local function updateQueueBar(animate)
	local on = L.mine ~= nil or L.groupListing ~= nil
	QBAR_H = on and 70 or 0
	placeContent()
	qbar:SetShown(on)
	if on then
		paintQueueBar()
		if animate then qbar.enter:Stop() qbar.enter:Play() end
		qbar.sheen:Play()
	else
		qbar.sheen:Stop()
	end
end

-- someone new fits what we're listed for: a line in chat and a chime (once per player per listing)
local told = {}
L.onNewListing = function(l)
	if not matchesMine(l) then return end
	local key = l.leader .. ":" .. (L.mine.seq or 0)
	if told[key] then return end
	told[key] = true
	local roles = {}
	for _, r in ipairs(ROLES) do if has(l.need, r) then roles[#roles + 1] = W.ROLE_NAME[r] end end
	local who = W.classColor(l.class) .. L.short(l.leader) .. "|r"
	if isBGQ(l.cat) then
		L.print(("%s %s %s, " .. L.CHAN .. " %d."):format(who, l.cat == P.BGQ_OFFER and "can queue you for" or "wants a queue for", bgNames(l), l.shard))
	elseif iAmLeader() then
		L.print(("%s (%s, %d) wants %s, " .. L.CHAN .. " %d.%s"):format(who, #roles > 0 and table.concat(roles, "/") or "any role", l.level,
			L.titleOf(l), l.shard, l.note ~= "" and (" \"" .. l.note .. "\"") or ""))
	else
		L.print(("%s's group wants %s for %s, " .. L.CHAN .. " %d."):format(who, #roles > 0 and table.concat(roles, "/") or "players", L.titleOf(l), l.shard))
	end
	W.sound("UI_GROUP_FINDER_RECEIVE_APPLICATION", 47615)
	if OpenGroup_Minimap and OpenGroup_Minimap.flash then OpenGroup_Minimap.flash() end
end

-- one line in party (or raid) chat when a group first lists, unless switched off or chat is locked
-- what we're listed for, the way people write it in chat: "UBRS / LBRS", "SM Library", up to three
local CHAT_ABBR = {
	["Ragefire Chasm"] = "RFC", ["Wailing Caverns"] = "WC", ["Shadowfang Keep"] = "SFK", ["Blackfathom Deeps"] = "BFD",
	["The Stockade"] = "Stockades", ["Razorfen Kraul"] = "RFK", ["Scarlet Monastery"] = "SM", ["Razorfen Downs"] = "RFD",
	["Zul'Farrak"] = "ZF", ["Sunken Temple"] = "ST", ["Blackrock Depths"] = "BRD", ["Lower Blackrock Spire"] = "LBRS",
	["Upper Blackrock Spire"] = "UBRS", ["Dire Maul"] = "DM", ["Scholomance"] = "Scholo", ["Stratholme"] = "Strat",
	["The Deadmines"] = "Deadmines",
}
local function chatName(id)
	local i = A.get(id)
	if not i then return nil end
	local name = i.name
	if (GetLocale and GetLocale() or "enUS"):find("^en") then
		for full, abbr in pairs(CHAT_ABBR) do
			if name == full then return abbr end
			-- wings: "Scarlet Monastery - Library" -> "SM Library"
			if name:sub(1, #full) == full then return abbr .. " " .. name:sub(#full + 1):gsub("^[%s%-:,]+", "") end
		end
	end
	return (i.short ~= "" and i.short) or name
end
local function chatTitle(m)
	local acts = m.acts or {}
	if (m.quest or 0) > 0 or #acts == 0 then return L.titleOf(m) end
	local names = {}
	for k, id in ipairs(acts) do
		if k > 3 then break end
		names[#names + 1] = chatName(id) or A.name(id) or "?"
	end
	return table.concat(names, " / ") .. (#acts > 3 and (" +" .. (#acts - 3) .. " more") or "")
end
local function chatRoles(need)
	local out = {}
	for _, r in ipairs({ { P.TANK, "Tank" }, { P.HEALER, "Healer" }, { P.DAMAGE, "DPS" } }) do
		if has(need or 0, r[1]) then out[#out + 1] = r[2] end
	end
	return #out > 0 and table.concat(out, ", ") or nil
end

local function announceToGroup()
	if GetNumGroupMembers() <= 1 or db().tellParty == false or not L.mine or isBGQ(L.mine.cat) then return end
	if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
		local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
		if ok and locked then return end
	end
	local m = L.mine
	local what = m.cat == P.SUMMON_CAT and ("summons to " .. (m.title or "?")) or chatTitle(m)
	local need = m.cat ~= P.SUMMON_CAT and chatRoles(m.need) or nil
	local text = ("[OpenGroup] Listed for %s%s. Anyone with OpenGroup on any server can find us."):format(
		what, need and (", need " .. need) or "")
	local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
	local ok = send and pcall(send, text, (IsInRaid and IsInRaid()) and "RAID" or "PARTY")
	if not ok then L.print("couldn't post in party chat (the game blocked it); your listing is out anyway.") end
end
L.announceToGroup = announceToGroup

-- the line for LookingForGroup chat, in the shape people already read there
local function lfgLine(m)
	local tag = " (OpenGroup)"
	if m.cat == P.SUMMON_CAT then
		return ("WTS summons to %s, %s. Whisper me!%s"):format(m.title or "?", coins(m.price or 0), tag)
	elseif m.cat == P.BGQ_OFFER then
		return ("Queueing people for %s, whisper me for an invite!%s"):format(bgNames(m), tag)
	elseif m.cat == P.BGQ_WANT then
		return ("LF someone at a battlemaster to queue me for %s, whisper me!%s"):format(bgNames(m), tag)
	end
	local roles = chatRoles(m.need)
	if GetNumGroupMembers() <= 1 then
		return ("LFG %s%s, whisper me!%s"):format(chatTitle(m), roles and (" as " .. roles) or "", tag)
	end
	return ("LFM %s%s, whisper me!%s"):format(chatTitle(m), roles and (", need " .. roles) or "", tag)
end
-- from the Post in LFG click only
local function postToLFG()
	if not L.mine or not OpenGroup_Nearby then return end
	local ok, why = OpenGroup_Nearby.post(lfgLine(L.mine))
	if ok then L.print("posted in LookingForGroup.") elseif why then L.print(why) end
end
L.postLFGNow = postToLFG

local lastTitle
local function rememberListing(m)
	if not m or m.cat == P.SUMMON_CAT or isBGQ(m.cat) then return end
	local e = { title = m.title, note = m.note, need = m.need, cat = m.cat, acts = { unpack(m.acts or {}) }, quest = m.quest, spots = {} }
	for _, sp in ipairs(m.spots or {}) do e.spots[#e.spots + 1] = P.spot(sp.role, sp.class, sp.min, sp.max) end
	local key = L.titleOf(e)
	local keep = { e }
	for _, old in ipairs(type(db().recent) == "table" and db().recent or {}) do
		if #keep < 3 and L.titleOf(old) ~= key then keep[#keep + 1] = old end
	end
	db().recent = keep
end
L.onListed = function(first)
	if first then pcall(rememberListing, L.mine) end
	local bgq = L.mine and isBGQ(L.mine.cat)
	local peers, shards = L.count(L.peers), {}
	for _, p in pairs(L.peers) do if p.shard and p.shard > 0 then shards[p.shard] = true end end
	local summon = L.mine and L.mine.cat == P.SUMMON_CAT
	local title = first and (summon and "Summons listed!" or "Group listed!") or "Listing updated"
	local sub = peers == 0 and "Nobody to tell yet: find OpenGroup players in Network."
		or ("Sent to %d %s on %d %s."):format(math.min(25, peers), peers == 1 and "player" or "players", L.count(shards), L.count(shards) == 1 and (L.CHAN .. " number") or (L.CHAN .. " numbers"))
	local quest = L.mine and (L.mine.quest or 0) > 0
	if first then
		announceToGroup()
		OpenGroup_Alert.show({
			head = "OpenGroup",
			small = summon and "Summons listed" or bgq and (L.mine.cat == P.BGQ_OFFER and "Offering battleground queues" or "Asked for a battleground queue")
				or (GetNumGroupMembers() <= 1 and "Queued as " or "Looking for ") .. roleNames(L.mine and L.mine.need or 0),
			name = bgq and bgNames(L.mine) or L.titleOf(L.mine),
			roles = not summon and not bgq and L.mine and L.mine.need or nil,
			class = summon and "WARLOCK" or nil,
			icon = summon and SUMMON_ICON or bgq and BGQ_ICON or quest and "Interface\\Icons\\INV_Misc_Note_01" or L.ICON,
			onClick = function() win:Show() showPage("list") end,
		})
	else
		OpenGroup_Alert.show({
			head = "OpenGroup", small = "Listing updated", name = bgq and bgNames(L.mine) or L.titleOf(L.mine),
			roles = not summon and not bgq and L.mine and L.mine.need or nil, class = summon and "WARLOCK" or nil,
			icon = summon and SUMMON_ICON or bgq and BGQ_ICON or L.ICON,
			quiet = true, sound = "IG_MAINMENU_OPTION_CHECKBOX_ON", tint = { 0.5, 0.38, 0.12 }, hold = 2.5,
		})
	end
	if win.eyeStart then win.eyeStart() end
	listedLight:Show()
	W.fadeIn(listedLight, 0.4)
	updateQueueBar(first)
	lastTitle = bgq and bgNames(L.mine) or L.titleOf(L.mine)
	if OpenGroup_Minimap then OpenGroup_Minimap.update() end
end
-- our party leader listed or unlisted the group: the listed bar, light and minimap follow it
L.onGroupListing = function()
	local on = L.mine ~= nil or L.groupListing ~= nil
	listedLight:SetShown(on)
	updateQueueBar(L.groupListing ~= nil)
	if OpenGroup_Minimap then OpenGroup_Minimap.update() end
end
L.onDelisted = function()
	listedLight:Hide()
	if win.eyeStop then win.eyeStop() end
	updateQueueBar(false)
	if OpenGroup_Minimap then OpenGroup_Minimap.update() end
	W.sound("IG_CHARACTER_INFO_CLOSE")
	OpenGroup_Alert.show({
		head = "OpenGroup", small = "Delisted on every server", name = lastTitle or "You're off the list",
		icon = L.ICON, grey = true,
		quiet = true, sound = "IG_CHARACTER_INFO_CLOSE", tint = { 0.42, 0.12, 0.1 }, hold = 2.5,
	})
end

-- shift-clicked quests: Browse filters to the quest; any other tab lists it
local function listForQuest(q)
	local qc
	for _, c in ipairs(A.load()) do if catKind(c) == "quest" then qc = c end end
	draft.quest, draft.mode = q, "quests"
	showPage("list")
	openCategory(qc and qc.id or nil)
	W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
end
Q.onPick = function(q)
	if (db().tab or "browse") == "browse" then
		browse.setQuest(q)
		W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
		return
	end
	listForQuest(q)
end
qcard.list:SetScript("OnClick", function() local q = questFilter or browse.questPrompt if q then browse.questPrompt = nil listForQuest(q) end end)
qcard.close:SetScript("OnClick", function() questFilter = nil browse.questPrompt = nil L.onChange() end)
qcard.show:SetScript("OnClick", function() local q = browse.questPrompt browse.questPrompt = nil if q then browse.setQuest(q) end end)
-- a quest just accepted: offer it (the list stays as it is), if it's one people group for and the
-- player hasn't turned the offer off
Q.onAccept = function(q)
	if db().questPrompt == false or not Q.worthGrouping(q.id) then return end
	browse.questPrompt = q
	L.onChange()
end

-- --------------------------------------------------------------------------------------------
-- What your quests need a group for (Q.needs): a bar on top of Browse, one at a time, and a section
-- on List a group. Find groups shows who's listed for it; Make a group opens the form filled in.
;(function()
	local KIND = { dungeon = "Dungeon", raid = "Raid", elite = "Elite", rare = "Rare", group = "Group quest" }
	local ICON = { dungeon = "Interface\\Icons\\INV_Misc_Key_03", raid = "Interface\\Icons\\INV_Misc_Head_Dragon_01",
		elite = "Interface\\Icons\\Ability_Warrior_Challange", rare = "Interface\\Icons\\INV_Misc_Spyglass_03", group = "Interface\\Icons\\INV_Misc_Note_01" }
	-- "The Deadmines" / "Hogger (elite)" / the quest's own name
	function browse.needTitle(s)
		if #s.acts > 0 then return s.name or "?" end
		local q = s.quests[1]
		return q and q.title or s.name or "?"
	end
	function browse.needLine(s)
		if s.missing then
			local t = {}
			for _, q in ipairs(s.missing) do t[#t + 1] = q.title .. (q.zone and (GREY .. " (" .. q.zone .. ")|r") or "") end
			return GOLD .. (#t == 1 and "Get this quest first:|r " or ("Get these " .. #t .. " quests first:|r ")) .. table.concat(t, ", ")
		end
		local names = {}
		for _, q in ipairs(s.quests) do names[#names + 1] = q.title end
		local bits = {}
		if s.when == "now" then bits[1] = GREEN .. "Your " .. s.from .. " step now|r"
		elseif s.when == "next" then bits[1] = GOLD .. ((s.away or 1) <= 1 and "Next step" or ("In about " .. s.away .. " steps")) .. " (" .. s.from .. ")|r" end
		if s.ready then bits[#bits + 1] = GREEN .. "You have all its quests|r" end
		if #s.acts > 0 then
			if #names > 0 then bits[#bits + 1] = (#names == 1 and "For your quest " or ("For " .. #names .. " quests: ")) .. table.concat(names, ", ") end
		else
			local what = s.kind == "elite" and "an elite" or s.kind == "rare" and "a rare" or nil
			bits[#bits + 1] = s.name and what and ("You need to kill " .. s.name .. ", " .. what) or (s.kind == "elite" and "Has an elite to kill" or "Made for a group")
		end
		return table.concat(bits, GREY .. "  -  |r")
	end
	local function fits(s, l)
		if #s.acts == 0 then return l.quest and l.quest > 0 and s.quests[1] and l.quest == s.quests[1].id end
		for _, a in ipairs(l.acts or {}) do for _, b in ipairs(s.acts) do if a == b then return true end end end
		return false
	end
	-- groups and single players listed for it, anywhere
	function browse.needCount(s)
		local groups, players, seen = 0, 0, {}
		for _, src in ipairs({ L.listings, L.nearby, L.remote or {} }) do
			for name, l in pairs(src) do
				if not seen[name] and fits(s, l) then
					seen[name] = true
					if (l.size or 1) > 1 then groups = groups + 1 else players = players + 1 end
				end
			end
		end
		return groups, players
	end
	-- the first of these activities whose way in is known: its id, zone map, x, y
	function browse.entranceOf(acts)
		for _, id in ipairs(acts or {}) do
			local ui, x, y = A.entrance(id)
			if ui then return id, ui, x, y end
		end
	end
	-- a waypoint at the entrance, and the map open there (OpenMap's glides to it, when that's the map)
	function browse.showOnMap(acts)
		local id, ui, x, y = browse.entranceOf(acts)
		if not id then return end
		local set = false
		if C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
			local okC, can = pcall(C_Map.CanSetUserWaypointOnMap or function() return true end, ui)
			if okC and can then
				set = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(ui, x, y))
				if set and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true) end
			end
		end
		local info = C_Map.GetMapInfo and C_Map.GetMapInfo(ui)
		L.print(("%s: %s%d, %d%s"):format(A.name(id) or "?", info and info.name and (info.name .. " ") or "", math.floor(x * 100 + 0.5), math.floor(y * 100 + 0.5), set and ". Waypoint set." or ""))
		-- (the map can't be opened by an addon in a fight)
		if InCombatLockdown and InCombatLockdown() or not WorldMapFrame then return end
		if not WorldMapFrame:IsShown() and ToggleWorldMap then pcall(ToggleWorldMap) end
		pcall(function() WorldMapFrame:SetMapID(ui) end)
		local OM = OpenMapAPI
		if type(OM) == "table" and OM.major == 1 and OM.WorldFromMap and OM.ShowWorld and C_Timer and C_Timer.After then
			-- a moment later, when its map is up
			C_Timer.After(0.2, function()
				local ok, u, v = pcall(OM.WorldFromMap, ui, x, y)
				if ok and u then pcall(OM.ShowWorld, u, v, 8) end
			end)
		end
	end

	-- OpenMap's card for a dungeon: who's listed for it
	function browse.mapActs(info)
		local acts, seen = {}, {}
		for _, inst in ipairs(type(info) == "table" and type(info.instances) == "table" and info.instances or {}) do
			local n = tostring(inst.name or ""):lower():gsub("^the ", ""):gsub("[^%w\128-\255]", "")
			local maps = A.mapsNamed(inst.name) or {}
			for _, c in ipairs(A.load()) do
				local kind = catKind(c)
				if kind == "dungeon" or kind == "raid" then
					local exact, near = {}, {}
					for _, id in ipairs(c.acts) do
						local a = (A.name(id) or ""):lower():gsub("^the ", ""):gsub("[^%w\128-\255]", "")
						if a == n then exact[#exact + 1] = id elseif maps[A.mapOf(id) or 0] then near[#near + 1] = id end
					end
					-- (a wing's own card shows that wing, not the whole place)
					for _, id in ipairs(#exact > 0 and exact or near) do if not seen[id] then seen[id] = true acts[#acts + 1] = id end end
				end
			end
		end
		return #acts > 0 and acts or nil
	end
	function browse.mapListed(info)
		local acts = browse.mapActs(info)
		if not acts then return nil end
		local s, groups, players, done = { acts = acts, quests = {} }, {}, {}, {}
		for _, src in ipairs({ L.listings, L.nearby, L.remote or {} }) do
			for name, l in pairs(src) do
				if not done[name] and fits(s, l) and not L.ignored(name) then
					done[name] = true
					local t = (l.size or 1) > 1 and groups or players
					t[#t + 1] = l
				end
			end
		end
		local function byName(a, b) return tostring(a.leader) < tostring(b.leader) end
		table.sort(groups, byName) table.sort(players, byName)
		return acts, groups, players
	end
	local function mapLine(l, verb)
		return W.classColor(l.class) .. tostring(l.leader) .. "|r" .. ((l.level or 0) > 0 and (" " .. l.level) or "")
			.. ((l.need or 0) > 0 and (GREY .. verb .. "|r" .. roleNames(l.need)) or "")
	end
	function browse.mapCard(info)
		local acts, groups, players = browse.mapListed(info)
		if not acts then return nil end
		if #groups + #players == 0 then return "OpenGroup", { GREY .. "Nobody listed right now. /og lists you.|r" } end
		local lines = {}
		local function add(list, what, verb)
			if #list > 0 then lines[#lines + 1] = GREEN .. #list .. " " .. what .. (#list == 1 and "" or "s") .. " listed|r" end
			for i, l in ipairs(list) do
				if i > 6 then lines[#lines + 1] = GREY .. "and " .. (#list - 6) .. " more|r" break end
				lines[#lines + 1] = mapLine(l, verb)
			end
		end
		add(groups, "group", "  needs ")
		add(players, "player", "  plays ")
		return "OpenGroup", lines
	end
	do
		local ev = CreateFrame("Frame")
		pcall(ev.RegisterEvent, ev, "PLAYER_LOGIN")
		ev:SetScript("OnEvent", function()
			local OM = OpenMapAPI
			if type(OM) == "table" and OM.major == 1 and type(OM.RegisterDungeonSection) == "function" then
				pcall(OM.RegisterDungeonSection, "OpenGroup", function(info) return browse.mapCard(info) end)
			end
		end)
		browse.mapLogin = ev
	end

	-- A panel of our own on OpenMap's dungeon map, at its bottom left: OpenMap keeps other addons' lines
	-- at the end of its Bosses tab, behind the quest log. Who's listed, Find groups and Make a group;
	-- a click on its title folds it. (OpenMapDungeonView is OpenMap's frame, inst = { map id, name, ... })
	local mp
	local function buildMapPanel(view)
		mp = CreateFrame("Frame", nil, view)
		browse.mapPanel = mp
		mp:SetPoint("BOTTOMLEFT", view.port or view, "BOTTOMLEFT", 10, 10)
		mp:SetSize(270, 120)
		mp:SetFrameLevel(math.min((view:GetFrameLevel() or 1) + 25, 9900))
		mp:EnableMouse(true)
		mp.bg = mp:CreateTexture(nil, "BACKGROUND")
		mp.bg:SetAllPoints()
		W.gradient(mp.bg, 0.16, 0.1, 0.04, 0.97, 0.07, 0.05, 0.03, 0.97)
		W.edge(mp, 0.62, 0.48, 0.22, 1)
		mp.head = CreateFrame("Button", nil, mp)
		mp.head:SetPoint("TOPLEFT") mp.head:SetPoint("TOPRIGHT")
		mp.head:SetHeight(28)
		mp.head.hl = mp.head:CreateTexture(nil, "HIGHLIGHT")
		mp.head.hl:SetAllPoints()
		mp.head.hl:SetColorTexture(1, 0.85, 0.5, 0.08)
		mp.icon = mp.head:CreateTexture(nil, "ARTWORK")
		mp.icon:SetSize(18, 18)
		mp.icon:SetPoint("LEFT", 8, 0)
		mp.icon:SetTexture(L.ICON)
		mp.fold = mp.head:CreateTexture(nil, "ARTWORK")
		mp.fold:SetSize(14, 14)
		mp.fold:SetPoint("RIGHT", -8, 0)
		mp.title = mp.head:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		mp.title:SetPoint("LEFT", mp.icon, "RIGHT", 6, 0)
		mp.title:SetPoint("RIGHT", mp.fold, "LEFT", -6, 0)
		mp.title:SetJustifyH("LEFT")
		mp.title:SetWordWrap(false)
		mp.lines = {}
		for i = 1, 5 do
			local t = mp:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
			t:SetPoint("TOPLEFT", 10, -32 - (i - 1) * 16)
			t:SetPoint("RIGHT", -10, 0)
			t:SetJustifyH("LEFT")
			t:SetWordWrap(false)
			mp.lines[i] = t
		end
		local function button(text, side, x, fn)
			local b = CreateFrame("Button", nil, mp, "UIPanelButtonTemplate")
			b:SetSize(122, 22)
			b:SetPoint(side, x, 8)
			b:SetText(text)
			b:SetScript("OnClick", function()
				if not mp.need then return end
				fn(mp.need)
				if not win:IsShown() then win:Show() end
				if win.Raise then win:Raise() end
				-- the map closes a frame later, out of the click the search needs (and never in a fight)
				C_Timer.After(0, function()
					if not (InCombatLockdown and InCombatLockdown()) and WorldMapFrame and WorldMapFrame:IsShown() and ToggleWorldMap then pcall(ToggleWorldMap) end
				end)
			end)
			return b
		end
		mp.find = button("Find groups", "BOTTOMLEFT", 9, function(s) browse.needFind(s) end)
		mp.make = button("Make a group", "BOTTOMRIGHT", -9, function(s) browse.needMake(s) end)
		mp.head:SetScript("OnClick", function() db().mapFolded = not db().mapFolded or nil browse.paintMapPanel(view) end)
		-- another dungeon picked, or someone listed, while it's up
		mp:SetScript("OnUpdate", function(self, el)
			self.wait = (tonumber(self.wait) or 0) + el
			if self.wait < 1 and self.inst == view.inst then return end
			self.wait = 0
			browse.paintMapPanel(view)
		end)
	end
	function browse.paintMapPanel(view)
		local inst = type(view.inst) == "table" and view.inst or nil
		if not mp then buildMapPanel(view) end
		mp.inst = view.inst
		local acts, groups, players
		if inst then acts, groups, players = browse.mapListed({ instances = { { name = inst[2] } } }) end
		mp.need = acts and { acts = acts, quests = {}, cat = A.get(acts[1]) and A.get(acts[1]).cat } or false
		groups, players = groups or {}, players or {}
		local g, p = #groups, #players
		local open = not db().mapFolded
		mp.title:SetText("OpenGroup  " .. ((g + p) == 0 and (GREY .. "nobody listed|r") or
			(GREEN .. (g > 0 and (g .. (g == 1 and " group" or " groups")) or "") .. (g > 0 and p > 0 and ", " or "") .. (p > 0 and (p .. (p == 1 and " player" or " players")) or "") .. "|r")))
		mp.fold:SetTexture(open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
		local out = {}
		for _, l in ipairs(groups) do out[#out + 1] = mapLine(l, "  needs ") end
		for _, l in ipairs(players) do out[#out + 1] = mapLine(l, "  plays ") end
		if not acts then out[1] = GREY .. "The game's group finder doesn't have this one.|r"
		elseif #out == 0 then out[1] = GREY .. "Be the first: list yourself or your group.|r" end
		if #out > 5 then out[5] = GREY .. "and " .. (#out - 4) .. " more|r" end
		local n = open and math.min(5, #out) or 0
		for i, t in ipairs(mp.lines) do t:SetText(out[i] or "") t:SetShown(i <= n) end
		local btns = open and acts ~= nil
		mp.find:SetShown(btns) mp.make:SetShown(btns)
		mp:SetHeight(open and (32 + n * 16 + (btns and 38 or 8)) or 28)
	end
	-- How many groups are listed, on OpenMap's dungeon entrances: a small gold-edged number on the icon,
	-- nothing when there are none; its tooltip adds the players looking. OpenMap offers no list of its
	-- icons, so they're found once among the map's frames (instances = { { map id, name, ... }, ... }).
	do
		local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
		local pins = {}
		browse.mapPins = pins
		local function find(f, depth)
			if depth > 8 or not f.GetChildren then return end
			for _, c in ipairs({ f:GetChildren() }) do
				if not (c.IsForbidden and c:IsForbidden()) and c ~= _G.OpenMapDungeonView then
					if type(c.instances) == "table" and c.levelText and c.HookScript then pins[#pins + 1] = c
					else find(c, depth + 1) end
				end
			end
		end
		local function dress(pin)
			-- (textures, not a frame: nothing new to click, and fine in a fight)
			local function disc(size, sub, r, g, b)
				local t = pin:CreateTexture(nil, "OVERLAY", nil, sub)
				t:SetTexture(DISC)
				t:SetVertexColor(r, g, b, 1)
				t:SetSize(size, size)
				t:SetPoint("CENTER", pin, "TOPRIGHT", -2, -3)
				return t
			end
			pin.ogRim = disc(18, 5, 0.85, 0.66, 0.3)
			pin.ogDisc = disc(15, 6, 0.09, 0.06, 0.03)
			pin.ogText = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall", 7)
			pin.ogText:SetPoint("CENTER", pin.ogDisc, "CENTER", 0, 0)
			pin.ogText:SetTextColor(0.45, 1, 0.45)
			pin:HookScript("OnEnter", function(self)
				local g, p = self.ogGroups or 0, self.ogPlayers or 0
				if g + p == 0 then return end
				local t = {}
				if g > 0 then t[#t + 1] = g .. (g == 1 and " group" or " groups") end
				if p > 0 then t[#t + 1] = p .. (p == 1 and " player looking" or " players looking") end
				GameTooltip:AddLine("OpenGroup: " .. table.concat(t, ", "), 0.45, 1, 0.45)
				GameTooltip:Show()
			end)
		end
		function browse.paintMapPins()
			-- everyone listed, by activity
			local by, seen = {}, {}
			for _, src in ipairs({ L.listings, L.nearby, L.remote or {} }) do
				for name, l in pairs(src) do
					if not seen[name] and not L.ignored(name) then
						seen[name] = true
						for _, id in ipairs(l.acts or {}) do by[id] = by[id] or {} by[id][name] = l end
					end
				end
			end
			for _, pin in ipairs(pins) do
				if not pin.ogText then dress(pin) end
				local acts = pin.ogActs
				if not acts then
					local info = { instances = {} }
					for _, inst in ipairs(pin.instances) do info.instances[#info.instances + 1] = { name = inst[2] } end
					acts = browse.mapActs(info) or {}
					if not A.fallback then pin.ogActs = acts end   -- (the game's own list is in: this won't change)
				end
				local g, p, counted = 0, 0, {}
				for _, id in ipairs(acts) do
					for name, l in pairs(by[id] or {}) do
						if not counted[name] then
							counted[name] = true
							if (l.size or 1) > 1 then g = g + 1 else p = p + 1 end
						end
					end
				end
				pin.ogGroups, pin.ogPlayers = g, p
				pin.ogText:SetText(g > 99 and "99" or g)
				pin.ogText:SetShown(g > 0) pin.ogDisc:SetShown(g > 0) pin.ogRim:SetShown(g > 0)
			end
		end
		local tick = CreateFrame("Frame")
		browse.mapTick = tick
		tick.wait, tick.tries = 0, 0
		tick:SetScript("OnUpdate", function(self, el)
			self.wait = self.wait + el
			if self.wait < 1 then return end
			self.wait = 0
			local map = _G.WorldMapFrame
			if type(_G.OpenMapAPI) ~= "table" or not map or not map:IsShown() then self.tries = 0 return end
			if #pins == 0 then
				if self.tries >= 10 then return end   -- (none here: not again until the map is next opened)
				self.tries = self.tries + 1
				find(map.ScrollContainer or map, 1)
			end
			if #pins > 0 then browse.paintMapPins() end
		end)
	end

	-- OpenMap makes that frame the first time a dungeon is opened: look for it until then
	do
		local look = CreateFrame("Frame")
		browse.mapLook = look
		look.wait = 0
		look:SetScript("OnUpdate", function(self, el)
			self.wait = self.wait + el
			if self.wait < 0.3 then return end
			self.wait = 0
			local view = _G.OpenMapDungeonView
			if type(view) ~= "table" or not view.HookScript then return end
			self:Hide()
			view:HookScript("OnShow", function() browse.paintMapPanel(view) end)
			if view:IsShown() then browse.paintMapPanel(view) end
		end)
	end

	function browse.needFind(s)
		if #s.acts > 0 then
			-- this dungeon and nothing else in the way, and the Group Finder search before anything is
			-- shown, hidden or sent (it's only allowed straight from the click)
			filterCat, filterActs = nil, {}
			db().where, db().showKind = "all", nil
			browse.search = ""
			for _, id in ipairs(s.acts) do filterActs[id] = true end
			collapsed = {}
			browse.searchClick()
			browse.setQuest(nil)
			if browse.searchBox:GetText() ~= "" then browse.searchBox:SetText("") end
			showPage("browse")
			return
		elseif s.quests[1] then browse.setQuest(s.quests[1]) end
		showPage("browse")
	end
	function browse.needMake(s)
		if #s.acts == 0 then if s.quests[1] then listForQuest(s.quests[1]) end return end
		-- the page first: opening it the first time brings back your last listing, which would replace the pick
		if not win:IsShown() then win:Show() end
		showPage("list")
		list.start(s.cat, s.acts)
		W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
	end
	function browse.needs()
		if db().questNeeds == false then return {} end
		local out = {}
		for _, s in ipairs(Q.needs()) do if not (L.mine and fits(s, L.mine)) then out[#out + 1] = s end end
		return out
	end

	local f = CreateFrame("Frame", nil, browse.content)
	browse.needBar = f
	f.at = 1 f.need = false
	f:SetPoint("TOPLEFT", 8, -8)
	f:SetPoint("TOPRIGHT", -8, -8)
	f:SetHeight(76)
	f.bg = f:CreateTexture(nil, "BACKGROUND")
	f.bg:SetAllPoints()
	W.gradient(f.bg, 0.24, 0.16, 0.06, 0.97, 0.09, 0.07, 0.04, 0.97)
	W.edge(f, 0.62, 0.48, 0.22, 1)
	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetSize(34, 34)
	f.icon:SetPoint("TOPLEFT", 9, -8)
	f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	f.close:SetSize(22, 22)
	f.close:SetPoint("TOPRIGHT", -2, -2)
	f.title = f:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 9, -1)
	f.map = CreateFrame("Button", nil, f)
	f.map:SetSize(20, 20)
	f.map:SetPoint("RIGHT", f.close, "LEFT", -2, 0)
	f.map:SetNormalTexture("Interface\\Icons\\INV_Misc_Map_01")
	f.map:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	f.map:SetScript("OnClick", function() if f.need then browse.showOnMap(f.need.acts) end end)
	f.map:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Show on map")
		GameTooltip:AddLine("Opens the map at the entrance and sets a waypoint there.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	f.map:SetScript("OnLeave", GameTooltip_Hide)
	f.title:SetPoint("RIGHT", f.map, "LEFT", -6, 0)
	f.title:SetJustifyH("LEFT")
	f.title:SetWordWrap(false)
	f.line = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	f.line:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
	f.line:SetPoint("RIGHT", f, "RIGHT", -12, 0)
	f.line:SetJustifyH("LEFT")
	f.line:SetWordWrap(false)
	local function button(text, w)
		local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
		b:SetSize(w, 22)
		b:SetText(text)
		return b
	end
	f.make = button("Make a group", 110)
	f.make:SetPoint("BOTTOMRIGHT", -8, 6)
	f.find = button("Find groups", 110)
	f.find:SetPoint("RIGHT", f.make, "LEFT", -4, 0)
	f.more = button("Next", 60)
	f.more:SetPoint("RIGHT", f.find, "LEFT", -4, 0)
	-- quests to get first: Polestar guides you to them, in place of the two group buttons
	f.pick = button("Get the quests", 130)
	f.pick:SetPoint("BOTTOMRIGHT", -8, 6)
	f.pick:SetScript("OnClick", function()
		if not f.need then return end
		if Q.pickUp(f.need) then L.print("Polestar is guiding you to the quests for " .. browse.needTitle(f.need) .. ".")
		else L.print("Polestar couldn't open its guide to those quests.") end
	end)
	f.pick:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Get the quests")
		GameTooltip:AddLine("Opens Polestar's guide to picking them up, in a new tab there.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	f.pick:SetScript("OnLeave", GameTooltip_Hide)
	f.count = f:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	f.count:SetPoint("BOTTOMLEFT", 52, 11)
	f.count:SetPoint("RIGHT", f.more, "LEFT", -6, 0)
	f.count:SetJustifyH("LEFT")
	f.count:SetWordWrap(false)
	f:EnableMouse(true)
	f:SetScript("OnEnter", function(self)
		local s = self.need
		if not s then return end
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText(browse.needTitle(s))
		for _, q in ipairs(s.missing or {}) do
			GameTooltip:AddDoubleLine(((q.level or 0) > 0 and ("[" .. q.level .. "] ") or "") .. q.title, (q.giver or "") .. (q.zone and ((q.giver and ", " or "") .. q.zone) or ""), 1, .82, 0, .7, .7, .7)
		end
		if s.missing and #s.quests > 0 then GameTooltip:AddLine("Picked up already:", .6, .6, .6) end
		for _, q in ipairs(s.quests) do GameTooltip:AddLine(((q.level or 0) > 0 and ("[" .. q.level .. "] ") or "") .. q.title, 1, 1, 1, true) end
		GameTooltip:AddLine("The x hides this one until you log in again. Settings turns these off.", .6, .6, .6, true)
		GameTooltip:Show()
	end)
	f:SetScript("OnLeave", GameTooltip_Hide)
	f.make:SetScript("OnClick", function() if f.need then browse.needMake(f.need) end end)
	f.find:SetScript("OnClick", function() if f.need then browse.needFind(f.need) end end)
	f.more:SetScript("OnClick", function() f.at = (f.at or 1) + 1 L.onChange() end)
	f.close:SetScript("OnClick", function() if f.need then Q.hidden[f.need.key] = true end L.onChange() end)
	f:Hide()

	-- shows the bar (unless something else is up there) and returns the height it takes
	function browse.paintNeeds(blocked)
		local needs = not blocked and browse.needs() or {}
		if #needs == 0 then f.need = false f:Hide() return 0 end
		if (f.at or 1) > #needs then f.at = 1 end
		local s = needs[f.at or 1]
		f.need = s
		f.icon:SetTexture(ICON[s.kind] or ICON.group)
		f.title:SetText(GOLD .. browse.needTitle(s) .. "|r  " .. GREY .. (KIND[s.kind] or "") .. "|r")
		f.line:SetText(browse.needLine(s))
		local g, p = browse.needCount(s)
		local t = {}
		if g > 0 then t[#t + 1] = g .. (g == 1 and " group" or " groups") end
		if p > 0 then t[#t + 1] = p .. (p == 1 and " player" or " players") end
		f.count:SetText(#t > 0 and (GREEN .. table.concat(t, ", ") .. " listed|r") or (GREY .. "Nobody listed yet|r"))
		local wait = s.missing ~= nil
		if wait then f.count:SetText(s.have and (GREY .. ("You have %d of its %d quests|r"):format(s.have, s.have + #s.missing)) or "") end
		f.find:SetShown(not wait) f.make:SetShown(not wait)
		f.pick:SetShown(wait and Q.canPickUp(s))
		f.map:SetShown(not wait and browse.entranceOf(s.acts) ~= nil)
		f.more:SetShown(#needs > 1)
		f.more:ClearAllPoints()
		f.more:SetPoint("RIGHT", wait and f.pick or f.find, "LEFT", -4, 0)
		f.more:SetText(("%d / %d"):format(f.at or 1, #needs))
		f:Show()
		return 88
	end
end)()

-- --------------------------------------------------------------------------------------------
-- tabs, refresh, slash

-- --------------------------------------------------------------------------------------------
-- WHISPERS: conversations since login. People on the left (OpenGroup's first), the conversation on
-- the right with a reply box, and Invite / Ask to Join / Whisper buttons.

local whispers = page("whispers")
whispers.headerH = 58
whispers.header:SetHeight(58)
-- its own function: the file is at Lua's limit of 200 locals
;(function()
	local W_ = whispers
	local sel                         -- the name being read
	local title = W_.header:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 4, -10)
	title:SetText("Whispers")
	local sub = W_.header:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
	sub:SetJustifyH("LEFT")
	sub:SetWordWrap(false)
	sub:SetText("Your whispers since you logged in, OpenGroup players first.")
	local ogOnly = W.segments(W_.header, { { "all", "Everyone", 70 }, { "og", "OpenGroup", 80 } },
		function() return db().whispersOG == true and "og" or "all" end,
		function(k) db().whispersOG = k == "og" W_.refresh() end,
		function(k)
			if k == "og" then return "OpenGroup", "Only people you met through OpenGroup." end
			return "Everyone", "Everybody you've whispered with."
		end)
	ogOnly:SetPoint("TOPRIGHT", -4, -10)
	sub:SetPoint("RIGHT", W_.header, "RIGHT", -8, 0)

	-- left: the people
	local listBox = CreateFrame("Frame", nil, W_.content, "WowScrollBoxList")
	listBox:SetPoint("TOPLEFT", 6, -6)
	listBox:SetPoint("BOTTOMLEFT", 6, 6)
	listBox:SetWidth(178)
	local listBar = CreateFrame("EventFrame", nil, W_.content, "MinimalScrollBar")
	listBar:SetPoint("TOPLEFT", listBox, "TOPRIGHT", 4, 0)
	listBar:SetPoint("BOTTOMLEFT", listBox, "BOTTOMRIGHT", 4, 0)
	local divider = W_.content:CreateTexture(nil, "ARTWORK")
	divider:SetColorTexture(0.55, 0.45, 0.3, 0.5)
	divider:SetWidth(1)
	divider:SetPoint("TOPLEFT", listBox, "TOPRIGHT", 16, 0)
	divider:SetPoint("BOTTOMLEFT", listBox, "BOTTOMRIGHT", 16, 0)

	-- right: who, the buttons, the conversation and the reply box
	local right = CreateFrame("Frame", nil, W_.content)
	right:SetPoint("TOPLEFT", divider, "TOPRIGHT", 8, 0)
	right:SetPoint("BOTTOMRIGHT", -8, 6)
	local who = right:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	who:SetPoint("TOPLEFT", 0, -2)
	who:SetJustifyH("LEFT")
	local whoClass = right:CreateTexture(nil, "ARTWORK")
	whoClass:SetSize(18, 18)
	whoClass:SetPoint("LEFT", who, "RIGHT", 6, 0)
	local whoLine = right:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	whoLine:SetPoint("TOPLEFT", who, "BOTTOMLEFT", 0, -4)
	whoLine:SetPoint("RIGHT", 0, 0)
	whoLine:SetJustifyH("LEFT")
	whoLine:SetWordWrap(false)
	local function button(text, w)
		local b = CreateFrame("Button", nil, right, "UIPanelButtonTemplate")
		b:SetSize(w, 22)
		b:SetText(text)
		return b
	end
	local inviteBtn = button("Invite", 70)
	inviteBtn:SetPoint("TOPRIGHT", 0, 0)
	local askBtn = button("Ask to Join", 96)
	askBtn:SetPoint("RIGHT", inviteBtn, "LEFT", -4, 0)
	local chatBtn = button("Whisper", 72)
	chatBtn:SetPoint("RIGHT", askBtn, "LEFT", -4, 0)
	who:SetPoint("RIGHT", chatBtn, "LEFT", -30, 0)

	local msgs = CreateFrame("ScrollingMessageFrame", nil, right)
	msgs:SetPoint("TOPLEFT", 0, -46)
	msgs:SetPoint("BOTTOMRIGHT", 0, 34)
	msgs:SetFontObject(ChatFontNormal or GameFontHighlight)
	msgs:SetJustifyH("LEFT")
	msgs:SetFading(false)
	msgs:SetMaxLines(200)
	msgs:SetInsertMode(SCROLLING_MESSAGE_FRAME_INSERT_MODE_BOTTOM or "BOTTOM")
	msgs:EnableMouseWheel(true)
	msgs:SetScript("OnMouseWheel", function(self, d) if d > 0 then self:ScrollUp() else self:ScrollDown() end end)
	local msgsBg = right:CreateTexture(nil, "BACKGROUND")
	msgsBg:SetPoint("TOPLEFT", msgs, "TOPLEFT", -4, 4)
	msgsBg:SetPoint("BOTTOMRIGHT", msgs, "BOTTOMRIGHT", 4, -4)
	msgsBg:SetColorTexture(0, 0, 0, 0.25)

	local reply = CreateFrame("EditBox", nil, right, "InputBoxTemplate")
	reply:SetPoint("BOTTOMLEFT", 6, 4)
	reply:SetPoint("BOTTOMRIGHT", 0, 4)
	reply:SetHeight(24)
	reply:SetAutoFocus(false)
	reply:SetMaxLetters(255)
	local replyHint = reply:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	replyHint:SetPoint("LEFT", 2, 0)
	replyHint:SetText("Type a reply and press Enter")
	reply:HookScript("OnTextChanged", function(self) replyHint:SetShown(self:GetText() == "") end)
	reply:SetScript("OnEscapePressed", reply.ClearFocus)
	-- Enter in the box is the player's own key press, so the whisper goes out as theirs
	reply:SetScript("OnEnterPressed", function(self)
		local text = self:GetText()
		if sel and text ~= "" then
			local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
			if send then send(text, "WHISPER", nil, sel) end
			self:SetText("")
		end
	end)

	local empty = right:CreateFontString(nil, "ARTWORK", "GameFontDisable")
	empty:SetPoint("CENTER", msgs, "CENTER")
	empty:SetWidth(260)
	empty:SetSpacing(4)

	local count = W_.footer:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	count:SetPoint("CENTER")

	-- no whispers at all: one message in the middle and a way on, not an empty list with dead buttons
	local none = CreateFrame("Frame", nil, W_.content)
	none:SetAllPoints()
	none.art = none:CreateTexture(nil, "ARTWORK")
	none.art:SetSize(64, 64)
	none.art:SetPoint("CENTER", 0, 86)
	none.art:SetTexture("Interface\\Icons\\INV_Letter_15")
	none.art:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	none.art:SetAlpha(0.8)
	none.text = none:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	none.text:SetPoint("TOP", none.art, "BOTTOM", 0, -14)
	none.text:SetWidth(360)
	none.text:SetSpacing(4)
	none.text:SetText(GOLD .. "No whispers yet|r\n\nWhisper someone from Browse and the conversation shows up here next to what they're listed for, with Invite and Ask to Join in reach.")
	none.go = CreateFrame("Button", nil, none, "UIPanelButtonTemplate")
	none.go:SetSize(150, 26)
	none.go:SetPoint("TOP", none.text, "BOTTOM", 0, -14)
	none.go:SetText("Open Browse")
	none.go:SetScript("OnClick", function() showPage("browse") end)
	W_.none = none

	local function listingOf(name) return (L.listings and L.listings[name]) or (L.nearby and L.nearby[name]) end
	local function hhmm(t) return date and date("%H:%M", t) or "" end

	-- one person per row: class colour, the listing line or the last message, unread count
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(38)
	view:SetElementInitializer("Button", function(row, c)
		if not row.built then
			row.bg = row:CreateTexture(nil, "BACKGROUND")
			row.bg:SetPoint("TOPLEFT", 1, -1) row.bg:SetPoint("BOTTOMRIGHT", -1, 1)
			row.bg:SetColorTexture(0.11, 0.08, 0.05, 0.9)
			row.sel = row:CreateTexture(nil, "BORDER")
			row.sel:SetAllPoints(row.bg)
			row.sel:SetColorTexture(1, 0.82, 0, 0.14)
			row.hl = row:CreateTexture(nil, "HIGHLIGHT")
			row.hl:SetAllPoints(row.bg)
			row.hl:SetColorTexture(1, 0.9, 0.6, 0.07)
			row.cls = row:CreateTexture(nil, "ARTWORK")
			row.cls:SetSize(14, 14)
			row.cls:SetPoint("TOPLEFT", 6, -5)
			row.og = row:CreateTexture(nil, "ARTWORK")
			row.og:SetSize(12, 12)
			row.og:SetTexture(L.ICON)
			row.name = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
			row.name:SetPoint("TOPLEFT", 24, -5)
			row.name:SetPoint("RIGHT", -50, 0)
			row.name:SetJustifyH("LEFT")
			row.name:SetWordWrap(false)
			row.line = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
			row.line:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
			row.line:SetPoint("RIGHT", -6, 0)
			row.line:SetJustifyH("LEFT")
			row.line:SetWordWrap(false)
			row.unread = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
			row.unread:SetPoint("TOPRIGHT", -6, -6)
			row.og:SetPoint("RIGHT", row.unread, "LEFT", -4, 0)
			row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			row:SetScript("OnClick", function(self, button)
				if button == "RightButton" then browse.personMenu(self, self.c.name, listingOf(self.c.name)) return end
				W_.open(self.c.name) W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			end)
			row.built = true
		end
		row.c = c
		local l = listingOf(c.name)
		local pi = L.personInfo(c.name)
		row.og:SetShown(c.linked == true)
		if pi.class and W.setClassIcon(row.cls, pi.class) then row.cls:Show() else row.cls:Hide() end
		row.name:SetText(W.classColor(pi.class) .. c.name .. "|r")
		local last = c.msgs[#c.msgs]
		local preview = l and (GOLD .. L.titleOf(l) .. "|r") or (last and (last.hidden and "(hidden by the game)" or ((last.out and "You: " or "") .. (last.text or "")))) or ""
		local who = L.personLine(c.name)
		row.line:SetText((who ~= "" and (GREY .. who .. "|r" .. (preview ~= "" and "  " or "")) or "") .. preview)
		row.unread:SetText((c.unread or 0) > 0 and ("|cffffd100" .. c.unread .. "|r") or (GREY .. hhmm(c.last) .. "|r"))
		row.sel:SetShown(sel == c.name)
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(listBox, listBar, view)

	local function paintConversation()
		local c = sel and L.whispers[sel]
		msgs:Clear()
		local l = sel and listingOf(sel)
		inviteBtn:SetEnabled(sel ~= nil)
		chatBtn:SetEnabled(sel ~= nil)
		askBtn:SetEnabled(l ~= nil and (l.size or 1) > 1 and not l.src)
		reply:SetShown(sel ~= nil)
		if not sel then
			who:SetText("") whoLine:SetText("") whoClass:Hide()
			empty:SetText(next(L.whispers) and "Pick someone on the left." or "")
			empty:Show()
			return
		end
		empty:Hide()
		local pi = L.personInfo(sel)
		who:SetText(W.classColor(pi.class) .. sel .. "|r")
		if pi.class and W.setClassIcon(whoClass, pi.class) then whoClass:Show() else whoClass:Hide() end
		local bits = {}
		local pl = L.personLine(sel)
		if pl ~= "" then bits[#bits + 1] = pl end
		local peer = L.peers and L.peers[sel]
		local shard = l and not l.src and l.shard or (peer and (peer.shard or 0) > 0 and peer.shard) or nil
		if l and l.src == "finder" then bits[#bits + 1] = "Group Finder" elseif l and l.src == "chat" then bits[#bits + 1] = "LFG chat"
		elseif shard then bits[#bits + 1] = L.CHAN .. " " .. shard end
		if not l and L.whisperLinked(sel) then bits[#bits + 1] = "through OpenGroup" end
		whoLine:SetText((l and (GOLD .. L.titleOf(l) .. "|r  ") or "") .. GREY .. table.concat(bits, ", ") .. "|r")
		local function hex(kind, fallback)
			local t = ChatTypeInfo and ChatTypeInfo[kind]
			if t and t.r then return ("|cff%02x%02x%02x"):format(t.r * 255, t.g * 255, t.b * 255) end
			return fallback
		end
		local inC, outC = hex("WHISPER", "|cffff80ff"), hex("WHISPER_INFORM", "|cffff80ff")
		for _, m in ipairs(c and c.msgs or {}) do
			local whoText = m.out and (outC .. "You|r") or (W.classColor(pi.class) .. sel .. "|r")
			local body = m.hidden and (GREY .. "(the game hid this message)|r") or ((m.out and outC or inC) .. m.text .. "|r")
			msgs:AddMessage(("%s[%s]|r %s%s:|r %s"):format(GREY, hhmm(m.at), whoText, m.out and outC or inC, body))
		end
		msgs:ScrollToBottom()
	end

	function W_.refresh()
		local any = next(L.whispers) ~= nil or sel ~= nil
		none:SetShown(not any)
		for _, x in ipairs({ listBox, listBar, divider, right, ogOnly }) do x:SetShown(any) end
		ogOnly:Paint()
		local list = L.whisperList(db().whispersOG == true)
		listBox:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)
		paintConversation()
		local n = 0 for _ in pairs(L.whispers) do n = n + 1 end
		count:SetText(n == 0 and "" or (n .. (n == 1 and " conversation" or " conversations") ..
			((L.whisperHidden or 0) > 0 and (", " .. L.whisperHidden .. " hidden by the game") or "")))
	end
	function W_.open(name)
		if not name then return end
		name = L.short(name)
		sel = name
		local c = L.whispers[name]
		if c then c.unread = 0 end
		L.whisperViewing = name
		W_.refresh()
		if W_.badge then W_.badge() end
	end
	W_.onShow = function() if sel then L.whisperViewing = sel local c = L.whispers[sel] if c then c.unread = 0 end end W_.refresh() if W_.badge then W_.badge() end end
	W_.content:HookScript("OnHide", function() L.whisperViewing = nil end)

	inviteBtn:SetScript("OnClick", function()
		if not sel then return end
		local inv = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
		if inv then inv(sel) end
	end)
	chatBtn:SetScript("OnClick", function() if sel then openWhisper(sel) end end)
	askBtn:SetScript("OnClick", function()
		if not sel then return end
		selected = sel
		browse.primary()
	end)
	L.onWhisper = function()
		if W_.content:IsShown() then W_.refresh() end
		if W_.badge then W_.badge() end
	end
end)()

-- --------------------------------------------------------------------------------------------

browse.openTell = openWhisper

-- --------------------------------------------------------------------------------------------
-- FIND PLAYERS: who's online right now, listed or not. Say what you need (a role or some classes),
-- your levels and maybe a zone, and Search; invite them, or whisper them with your message filled in
-- (you press Enter). It's a /who underneath: one class a search, one search a click, 50 names at most.

local finder = page("find")
finder.headerH = 104
;(function()
	local F = finder
	F.header:SetHeight(104)
	F.role = "any"          -- "any", "tank", "heal", "dps", or "own" once classes are picked by hand
	F.classes = {}          -- class tokens to search, taking turns one per Search click
	F.turn = 0
	F.results = {}
	F.asked = {}            -- [name] = time we whispered them (this session)
	F.invited = {}          -- [name] = time we invited them
	F.pending = nil         -- the name whose whisper box we last opened
	F.total = 0
	F.covered = {}          -- { { class, n (how many matched) } } in search order
	local BITS = { tank = 1, heal = 2, dps = 4 }
	local function label(parent, text, font)
		local t = parent:CreateFontString(nil, "ARTWORK", font or "GameFontNormalSmall")
		t:SetText(text)
		return t
	end
	local function button(parent, text, w, h)
		local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
		b:SetSize(w, h or 22)
		b:SetText(text)
		return b
	end
	local function tip(b, title, text)
		b:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
			GameTooltip:SetText(type(title) == "function" and title() or title)
			if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", GameTooltip_Hide)
	end

	-- the classes searched for a role; none = every class (they can all do damage)
	function F.classesFor(role)
		if role == "any" or role == "own" or role == "dps" then return {} end
		return L.roleClasses(BITS[role], UnitFactionGroup("player"))
	end
	-- the message, unless you've written your own
	function F.autoMsg()
		local who = "player"
		if F.role == "tank" then who = "tank" elseif F.role == "heal" then who = "healer" elseif F.role == "dps" then who = "damage dealer"
		elseif #F.classes == 1 then who = W.className(F.classes[1]) end
		if L.mine then return ("Hi, we're looking for a %s for %s. Want to join?"):format(who, L.titleOf(L.mine)) end
		return ("Hi, we're looking for a %s. Want to join?"):format(who)
	end
	local function changed()
		F.turn = 0
		if (db().findMsg or "") == "" then F.msg:SetText(F.autoMsg()) end
		F.paint()
	end
	function F.setRole(role)
		F.role, F.classes = role, F.classesFor(role)
		changed()
	end
	function F.toggleClass(cls)
		F.role = "own"
		for i, c in ipairs(F.classes) do
			if c == cls then
				table.remove(F.classes, i)
				if #F.classes == 0 then F.role = "any" end
				return changed()
			end
		end
		F.classes[#F.classes + 1] = cls
		changed()
	end

	-- first row: the role, and Search
	local need = label(F.header, "I need")
	need:SetPoint("TOPLEFT", 6, -13)
	F.roles = W.segments(F.header, { { "any", "Anyone", 62 }, { "tank", "Tank", 52 }, { "heal", "Healer", 58 }, { "dps", "Damage", 64 } },
		function() return F.role end, F.setRole,
		function(k)
			if k == "any" then return "Anyone", "Every class." end
			if k == "dps" then return "Damage", "Every class can do it, so this looks for all of them. Click class icons below for only some." end
			return k == "tank" and "Tank" or "Healer", "Picks the classes that can do it. Click the class icons below to change them."
		end)
	F.roles:SetPoint("TOPLEFT", 52, -8)
	local search = button(F.header, "Search", 156, 24)
	search:SetPoint("TOPRIGHT", -4, -7)
	F.searchBtn = search
	tip(search, function() return search:GetText() end, "Looks for players who are online right now, listed or not. The game searches one class per click and shows 50 names at most, so with several classes each click does the next one.")

	-- second row: the classes, as icons
	F.classBtns = {}
	local function buildClasses()
		for i, cls in ipairs(L.roleClasses(0, UnitFactionGroup("player"))) do
			local b = CreateFrame("Button", nil, F.header)
			b:SetSize(28, 28)
			b:SetPoint("TOPLEFT", 6 + (i - 1) * 33, -38)
			b.cls = cls
			b.icon = b:CreateTexture(nil, "ARTWORK")
			b.icon:SetPoint("TOPLEFT", 2, -2) b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
			W.setClassIcon(b.icon, cls)
			-- (round, like the icons: a gold disc behind, showing as a thin ring)
			b.ring = b:CreateTexture(nil, "BACKGROUND")
			b.ring:SetAllPoints()
			b.ring:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
			b.ring:SetVertexColor(1, 0.78, 0.2, 1)
			b.hl = b:CreateTexture(nil, "HIGHLIGHT")
			b.hl:SetAllPoints()
			b.hl:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
			b.hl:SetVertexColor(1, 0.9, 0.6, 0.2)
			b:SetScript("OnClick", function(self) W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON") F.toggleClass(self.cls) end)
			tip(b, W.classColor(cls) .. W.className(cls) .. "|r", "Click to add or remove.")
			F.classBtns[i] = b
		end
		F.names = label(F.header, "", "GameFontHighlightSmall")
		F.names:SetPoint("LEFT", F.classBtns[#F.classBtns], "RIGHT", 10, 0)
		F.names:SetPoint("RIGHT", F.header, "RIGHT", -6, 0)
		F.names:SetJustifyH("LEFT")
		F.names:SetWordWrap(false)
	end

	-- third row: levels, zone, name
	local function box(w, hint)
		local e = CreateFrame("EditBox", nil, F.header, "InputBoxTemplate")
		e:SetSize(w, 20)
		e:SetAutoFocus(false)
		e:SetScript("OnEscapePressed", e.ClearFocus)
		e:SetScript("OnEnterPressed", function(self) self:ClearFocus() F.searchClick() end)
		e.ph = e:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
		e.ph:SetPoint("LEFT", 2, 0)
		e.ph:SetText(hint)
		e:HookScript("OnTextChanged", function(self) self.ph:SetShown(self:GetText() == "") F.paint() end)
		return e
	end
	local lvlLabel = label(F.header, "Level")
	lvlLabel:SetPoint("TOPLEFT", 6, -80)
	F.min = box(28, "")
	F.min:SetPoint("LEFT", lvlLabel, "RIGHT", 10, 0)
	F.min:SetNumeric(true) F.min:SetMaxLetters(2)
	local to = label(F.header, "to")
	to:SetPoint("LEFT", F.min, "RIGHT", 5, 0)
	F.max = box(28, "")
	F.max:SetPoint("LEFT", to, "RIGHT", 10, 0)
	F.max:SetNumeric(true) F.max:SetMaxLetters(2)
	F.zone = box(118, "Any zone")
	F.zone:SetPoint("LEFT", F.max, "RIGHT", 20, 0)
	local function myZone() F.zone:SetText(GetZoneText and GetZoneText() or "") end
	local here = button(F.header, "My zone", 66, 20)
	here:SetPoint("LEFT", F.zone, "RIGHT", 4, 0)
	here:SetScript("OnClick", myZone)
	F.name = box(110, "Any name")
	F.name:SetPoint("LEFT", here, "RIGHT", 16, 0)

	-- the query for the next Search click: one class at a time when several are ticked
	function F.nextClass() return #F.classes > 0 and F.classes[(F.turn % #F.classes) + 1] or nil end
	function F.query()
		local cls = F.nextClass()
		return L.whoQuery({ class = cls and W.className(cls) or nil, min = F.min:GetText(), max = F.max:GetText(), zone = F.zone:GetText(), name = F.name:GetText() })
	end

	-- above the list: how many, and how to narrow it when the game cut it off at 50
	F.notice = label(F.content, "")
	F.notice:SetPoint("TOPLEFT", 14, -11)
	F.notice:SetPoint("RIGHT", F.content, "RIGHT", -220, 0)
	F.notice:SetJustifyH("LEFT")
	F.notice:SetWordWrap(false)
	local clearBtn = button(F.content, "Clear", 56, 20)
	clearBtn:SetPoint("TOPRIGHT", -10, -6)
	clearBtn:SetScript("OnClick", function() F.clear() end)
	local narrowLvl = button(F.content, "Fewer levels", 92, 20)
	narrowLvl:SetPoint("RIGHT", clearBtn, "LEFT", -4, 0)
	narrowLvl:SetScript("OnClick", function()
		local lo, hi = P.int(F.min:GetText(), 1, 200), P.int(F.max:GetText(), 1, 200)
		if lo and hi and hi > lo then F.max:SetText(tostring(math.floor((lo + hi) / 2))) end
	end)
	tip(narrowLvl, "Fewer levels", "Halves the level range, so the next search shows people this one cut off.")
	local list = CreateFrame("Frame", nil, F.content, "WowScrollBoxList")
	list:SetPoint("TOPLEFT", 6, -32)
	list:SetPoint("BOTTOMRIGHT", -24, 6)
	local bar = CreateFrame("EventFrame", nil, F.content, "MinimalScrollBar")
	bar:SetPoint("TOPLEFT", list, "TOPRIGHT", 6, 0)
	bar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 6, 0)
	F.none = CreateFrame("Frame", nil, F.content)
	F.none:SetAllPoints()
	F.none.art = F.none:CreateTexture(nil, "ARTWORK")
	F.none.art:SetSize(64, 64)
	F.none.art:SetPoint("CENTER", 0, 70)
	F.none.art:SetTexture("Interface\\Icons\\INV_Misc_Spyglass_03")
	F.none.art:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	F.none.art:SetAlpha(0.8)
	F.empty = F.none:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	F.empty:SetPoint("TOP", F.none.art, "BOTTOM", 0, -14)
	F.empty:SetWidth(380)
	F.empty:SetSpacing(4)

	-- footer, once there's someone to write to: the message, and the next person on the list
	local msgLabel = label(F.footer, "Message")
	msgLabel:SetPoint("LEFT", 6, 0)
	F.msg = CreateFrame("EditBox", nil, F.footer, "InputBoxTemplate")
	F.msg:SetPoint("LEFT", msgLabel, "RIGHT", 12, 0)
	F.msg:SetPoint("RIGHT", F.footer, "RIGHT", -140, 0)
	F.msg:SetHeight(22)
	F.msg:SetAutoFocus(false)
	F.msg:SetMaxLetters(200)
	F.msg:SetScript("OnEscapePressed", F.msg.ClearFocus)
	F.msg:SetScript("OnEnterPressed", F.msg.ClearFocus)
	F.msg:HookScript("OnTextChanged", function(self, user) if user then db().findMsg = self:GetText() end end)
	local nextBtn = button(F.footer, "Whisper next", 126, 24)
	nextBtn:SetPoint("RIGHT", 0, 0)
	tip(nextBtn, "Whisper next", "Opens a whisper to the next person on the list with this message in it. Press Enter to send it.")

	-- who's worth whispering: not you, not ignored, not asked yet, not an OpenGroup player
	-- (they already get your listing)
	function F.skip(info)
		local name = L.short(info.fullName)
		return L.isMe(name) or L.ignored(name) or F.asked[name] ~= nil or (L.peers[name] ~= nil)
	end
	function F.nextTarget()
		for _, info in ipairs(F.results) do if not F.skip(info) then return info end end
		return nil
	end
	-- open the chat box on them with the message; the player presses Enter
	function F.whisper(info)
		local name = L.short(info.fullName)
		F.pending = name
		if browse.openTell then browse.openTell(name, F.msg:GetText()) end
		F.paint()
	end
	function F.invite(info)
		local inv = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
		if not inv then return end
		inv(info.fullName)
		F.invited[L.short(info.fullName)] = time()
		F.paint()
	end
	L.onWhisperSent = function(name)
		if F.pending and L.short(name) == F.pending then F.pending = nil end
		for _, info in ipairs(F.results) do
			if L.short(info.fullName) == L.short(name) then F.asked[L.short(name)] = time() end
		end
		if F.content:IsShown() then F.paint() end
	end

	-- a card per player: class, name and level, where they are; Invite and Whisper
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(44)
	view:SetElementInitializer("Button", function(row, info)
		if not row.built then
			row.bg = row:CreateTexture(nil, "BACKGROUND")
			row.bg:SetPoint("TOPLEFT", 0, -1) row.bg:SetPoint("BOTTOMRIGHT", 0, 1)
			W.gradient(row.bg, 0.14, 0.1, 0.055, 0.92, 0.07, 0.055, 0.04, 0.92)
			row.hl = row:CreateTexture(nil, "HIGHLIGHT")
			row.hl:SetAllPoints(row.bg)
			row.hl:SetColorTexture(1, 0.9, 0.6, 0.08)
			row.cls = row:CreateTexture(nil, "ARTWORK")
			row.cls:SetSize(28, 28)
			row.cls:SetPoint("LEFT", 9, 0)
			row.tell = button(row, "Whisper", 74)
			row.tell:SetPoint("RIGHT", -8, 0)
			row.tell:SetScript("OnClick", function(self) F.whisper(self:GetParent().info) end)
			row.inv = button(row, "Invite", 62)
			row.inv:SetPoint("RIGHT", row.tell, "LEFT", -4, 0)
			row.inv:SetScript("OnClick", function(self) F.invite(self:GetParent().info) end)
			row.badge = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
			row.badge:SetPoint("RIGHT", row.inv, "LEFT", -10, 0)
			row.name = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
			row.name:SetPoint("TOPLEFT", 46, -7)
			row.name:SetPoint("RIGHT", row.badge, "LEFT", -8, 0)
			row.name:SetJustifyH("LEFT")
			row.name:SetWordWrap(false)
			row.sub = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
			row.sub:SetPoint("BOTTOMLEFT", 46, 8)
			row.sub:SetPoint("RIGHT", row.badge, "LEFT", -8, 0)
			row.sub:SetJustifyH("LEFT")
			row.sub:SetWordWrap(false)
			row:RegisterForClicks("RightButtonUp")
			row:SetScript("OnClick", function(self) if browse.personMenu then browse.personMenu(self, L.short(self.info.fullName), nil) end end)
			row.built = true
		end
		row.info = info
		local name = L.short(info.fullName)
		local me = L.isMe(name)
		row.cls:SetShown(W.setClassIcon(row.cls, info.filename) and true or false)
		row.name:SetText(W.classColor(info.filename) .. name .. "|r")
		local guild = info.fullGuildName
		row.sub:SetText(("Level %s %s"):format(tostring(info.level or "?"), info.classStr or "") .. GREY
			.. ((info.area or "") ~= "" and ("   " .. info.area) or "") .. ((guild or "") ~= "" and ("   <" .. guild .. ">") or "") .. "|r")
		local badge = ""
		if me then badge = GREY .. "you|r"
		elseif F.pending == name then badge = GOLD .. "press Enter to send|r"
		elseif F.invited[name] then badge = GREEN .. "invited|r"
		elseif F.asked[name] then badge = GREY .. "whispered " .. date("%H:%M", F.asked[name]) .. "|r"
		elseif L.peers[name] then badge = GREEN .. "has OpenGroup|r" end
		row.badge:SetText(badge)
		row.inv:SetShown(not me) row.tell:SetShown(not me)
		row:SetAlpha((me or (F.asked[name] and not F.invited[name])) and 0.6 or 1)
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(list, bar, view)

	local function coveredClass(cls)
		for _, c in ipairs(F.covered) do if c.class == cls then return c end end
	end
	function F.paint()
		if #F.classBtns == 0 then buildClasses() end
		F.roles:Paint()
		local names, any = {}, #F.classes == 0
		for _, b in ipairs(F.classBtns) do
			local on = false
			for _, c in ipairs(F.classes) do if c == b.cls then on = true end end
			if on then names[#names + 1] = W.className(b.cls) end
			b.ring:SetShown(on)
			b.icon:SetDesaturated(not on and not any)
			b.icon:SetAlpha((on or any) and 1 or 0.4)
		end
		F.names:SetText(any and (GREY .. "Every class|r") or table.concat(names, ", "))
		-- with several classes each click takes the next: say which
		local left = 0
		for _, c in ipairs(F.classes) do if not coveredClass(c) then left = left + 1 end end
		search:SetText(F.searching and "Searching..." or #F.covered == 0 and "Search"
			or (left > 0 and #F.classes > 1 and ("Next: " .. W.className(F.nextClass()))) or "Search again")
		local shown = {}
		for _, info in ipairs(F.results) do if not L.ignored(L.short(info.fullName)) then shown[#shown + 1] = info end end
		list:SetDataProvider(CreateDataProvider(shown), ScrollBoxConstants.RetainScrollPosition)
		local full = F.total >= 50
		local parts = {}
		for _, c in ipairs(F.covered) do
			parts[#parts + 1] = (c.class and W.className(c.class) or "Everyone") .. " " .. (c.n >= 50 and (GOLD .. "50+|r") or tostring(c.n))
		end
		F.notice:SetText(#shown == 0 and ""
			or #parts > 1 and (table.concat(parts, ", "))
			or full and (GOLD .. "50 shown, the most the game gives|r")
			or (#shown .. (#shown == 1 and " player online" or " players online")))
		narrowLvl:SetShown(#shown > 0 and full and not F.searching)
		clearBtn:SetShown(#shown > 0)
		F.none:SetShown(#shown == 0)
		if F.searching then F.empty:SetText(GOLD .. "Searching...|r")
		elseif F.failed then F.empty:SetText(GOLD .. "The game didn't answer|r\n\nIt only allows a search every few seconds. Wait a moment and click Search again.")
		elseif #F.covered > 0 then
			F.empty:SetText(GOLD .. "Nobody online matches|r\n\n" .. (left > 0 and #F.classes > 1 and ("Click " .. GOLD .. "Next: " .. W.className(F.nextClass()) .. "|r to look for the next class.")
				or "Try more levels, another class, or any zone."))
		else F.empty:SetText(GOLD .. "Find players for your group|r\n\nPick a role or some classes and click Search. It finds people who are online right now, even if they aren't looking for a group anywhere.") end
		F.footer:SetShown(#shown > 0 and db().tab == "find")
		local nxt = F.nextTarget()
		nextBtn:SetEnabled(nxt ~= nil)
		nextBtn:SetText(nxt and "Whisper next" or "Nobody left")
	end

	-- Changing the levels, zone, name or classes starts a new list at the next search; so does Clear.
	function F.base()
		local cls = {}
		for _, c in ipairs(F.classes) do cls[#cls + 1] = c end
		table.sort(cls)
		return table.concat({ F.min:GetText(), F.max:GetText(), F.zone:GetText(), F.name:GetText(), table.concat(cls, ",") }, "|")
	end
	function F.clear() F.results, F.total, F.covered, F.lastBase, F.turn, F.failed = {}, 0, {}, nil, 0, nil F.paint() end
	function F.merge(list2, n, cls)
		local seen = {}
		for _, info in ipairs(F.results) do seen[info.fullName] = true end
		for _, info in ipairs(list2 or {}) do
			if not seen[info.fullName] then seen[info.fullName] = true F.results[#F.results + 1] = info end
		end
		local c = coveredClass(cls)
		if c then c.n = n or 0 else F.covered[#F.covered + 1] = { class = cls, n = n or 0 } end
		F.total = n or 0
	end
	function F.searchClick()
		if InCombatLockdown and InCombatLockdown() then UIErrorsFrame:AddMessage("Not in combat.", 1, .1, .1) return end
		local base = F.base()
		if base ~= F.lastBase then F.results, F.covered, F.lastBase, F.total = {}, {}, base, 0 end
		local q = F.query()
		local cls = F.nextClass()
		F.searching, F.failed = true, nil
		-- one click-only call: this click's /who (no Group Finder search alongside)
		local ok = L.scan.find(q, function(list2, n)
			F.searching = false
			if base ~= F.lastBase then F.paint() return end   -- (cleared or changed meanwhile)
			if list2 == nil then
				-- no answer: this class is still to do
				F.failed = true
				if #F.classes > 1 and F.turn > 0 then F.turn = F.turn - 1 end
				F.paint()
				return
			end
			F.merge(list2, n, cls)
			-- quietly ask who runs OpenGroup (within the usual hello limits)
			for _, info in ipairs(list2) do L.probe(L.short(info.fullName), "find") end
			F.paint()
		end)
		if not ok then
			F.searching = false
			UIErrorsFrame:AddMessage("A search is already running.", 1, .82, 0)
		elseif #F.classes > 1 then F.turn = F.turn + 1 end
		F.paint()
	end
	search:SetScript("OnClick", F.searchClick)
	nextBtn:SetScript("OnClick", function() local info = F.nextTarget() if info then F.whisper(info) end end)

	-- the levels of what you're listing, else yours give or take 3
	local function levels()
		local lvl = UnitLevel("player") or 1
		local acts = (L.mine and L.mine.acts) or {}
		local i = acts[1] and A.get(acts[1])
		if i and (i.min or 0) > 0 then return i.min, i.max end
		return math.max(1, lvl - 3), math.min(60, lvl + 3)
	end
	-- open on a spot: its class (or its role's), its levels, and a message from your listing
	function F.open(spot)
		if spot then
			F.role = spot.class and "own" or spot.role == 1 and "tank" or spot.role == 2 and "heal" or spot.role == 4 and "dps" or "any"
			F.classes = spot.class and { spot.class } or F.classesFor(F.role)
			F.turn = 0
		end
		local lo, hi = levels()
		if spot and (spot.min or spot.max) then lo, hi = spot.min or lo, spot.max or hi end
		F.min:SetText(tostring(lo)) F.max:SetText(tostring(hi))
		if spot or (db().findMsg or "") == "" then F.msg:SetText(F.autoMsg()) end
		if not win:IsShown() then win:Show() end
		showPage("find")
		F.paint()
	end
	F.onShow = function()
		if F.msg:GetText() == "" then F.msg:SetText((db().findMsg or "") ~= "" and db().findMsg or F.autoMsg()) end
		if F.min:GetText() == "" then
			local lo, hi = levels()
			F.min:SetText(tostring(lo)) F.max:SetText(tostring(hi))
		end
		F.paint()
	end
end)()

-- --------------------------------------------------------------------------------------------
-- WORLD CHAT: the useful LookingForGroup and Trade lines from every chat number OpenGroup users
-- are on, newest first (Nearby.lua's World chat section collects and relays them).

local chatPage = page("chat")
;(function()
	local C = chatPage
	local Nb = OpenGroup_Nearby
	-- two header rows: the search box, then what to show; the count is in the footer
	C.headerH = 66
	C.header:SetHeight(66)
	C.search = ""
	local function flag(key, default) local v = db()[key] if v == nil then return default end return v end

	local box = CreateFrame("EditBox", nil, C.header, "SearchBoxTemplate")
	box:SetHeight(22)
	box:SetPoint("TOPLEFT", 12, -7)
	box:SetPoint("RIGHT", C.header, "RIGHT", -4, 0)
	box:SetAutoFocus(false)
	W.hint(box, "Search an item, a dungeon or a player")
	box:HookScript("OnTextChanged", function(self)
		local t = (self:GetText() or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
		if t ~= C.search then C.search = t C.refresh() end
	end)
	C.kinds = W.segments(C.header, { { "all", "All", 46 }, { "l", "Groups", 60 }, { "t", "Trade", 56 } },
		function()
			local lfg, trade = flag("chatShowLFG", true), flag("chatShowTrade", true)
			return lfg == trade and "all" or lfg and "l" or "t"
		end,
		function(k) db().chatShowLFG, db().chatShowTrade = k ~= "t", k ~= "l" C.refresh() end,
		function(k)
			if k == "l" then return "Groups", "LookingForGroup chat, and group posts made in Trade." end
			if k == "t" then return "Trade", "Things for sale, things wanted and crafters." end
			return "All", "Group posts and trade."
		end)
	C.kinds:SetPoint("TOPLEFT", 6, -37)
	C.whose = W.segments(C.header, { { "all", "All chats", 72 }, { "other", "Not in my chat", 98 } },
		function() return flag("chatShowMine", true) and "all" or "other" end,
		function(k) db().chatShowMine = k == "all" C.refresh() end,
		function(k)
			if k == "other" then return "Not in my chat", "Hides the lines you already get in your own chat window." end
			return "All chats", "Your own chat's lines too."
		end)
	C.whose:SetPoint("LEFT", C.kinds, "RIGHT", 10, 0)
	C.status = C.footer:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	C.status:SetPoint("LEFT", 8, 0)
	C.status:SetPoint("RIGHT", -8, 0)
	C.status:SetWordWrap(false)

	local list = CreateFrame("Frame", nil, C.content, "WowScrollBoxList")
	list:SetPoint("TOPLEFT", 6, -6)
	list:SetPoint("BOTTOMRIGHT", -24, 6)
	local bar = CreateFrame("EventFrame", nil, C.content, "MinimalScrollBar")
	bar:SetPoint("TOPLEFT", list, "TOPRIGHT", 6, 0)
	bar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 6, 0)
	C.none = CreateFrame("Frame", nil, C.content)
	C.none:SetAllPoints()
	C.none.art = C.none:CreateTexture(nil, "ARTWORK")
	C.none.art:SetSize(64, 64)
	C.none.art:SetPoint("CENTER", 0, 86)
	C.none.art:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
	C.none.art:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	C.none.art:SetAlpha(0.8)
	C.empty = C.none:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	C.empty:SetPoint("TOP", C.none.art, "BOTTOM", 0, -14)
	C.empty:SetWidth(380)
	C.empty:SetSpacing(4)
	C.none.all = CreateFrame("Button", nil, C.none, "UIPanelButtonTemplate")
	C.none.all:SetSize(150, 26)
	C.none.all:SetPoint("TOP", C.empty, "BOTTOM", 0, -14)
	C.none.all:SetText("Show everything")
	C.none.all:SetScript("OnClick", function()
		db().chatShowLFG, db().chatShowTrade, db().chatShowMine = nil, nil, nil
		C.search = ""
		box:SetText("")
		C.refresh()
	end)

	-- each line is a small card: who, what kind and from where on top, the whole message under it
	local function where(e)
		local from = e.mine and "your chat" or (tonumber(e.chan) or 0) > 0 and (L.CHAN .. " " .. e.chan) or "another chat"
		return (e.group and (GOLD .. "Group|r") or e.kind == "t" and "|cffffc0a0Trade|r" or "|cffa0d0ffLFG|r") .. GREY .. "  " .. from .. "|r"
	end
	-- a card is as tall as its message needs (three lines at most), measured once per width
	local ruler = C.content:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	ruler:SetPoint("TOPLEFT", C.content, "BOTTOMLEFT", 0, -2000)
	ruler:SetAlpha(0)
	ruler:SetJustifyH("LEFT")
	if ruler.SetMaxLines then ruler:SetMaxLines(3) end
	local heights, heightsFor = setmetatable({}, { __mode = "k" }), nil
	local function textWidth() local w = list:GetWidth() return (type(w) == "number" and w > 100 and w or 540) - 24 end
	function C.cardHeight(e)
		local w = textWidth()
		if w ~= heightsFor then
			heightsFor = w
			for k in pairs(heights) do heights[k] = nil end
			ruler:SetWidth(w)
		end
		if not heights[e] then
			ruler:SetText(Nb.unpackLinks(e.text))
			local h = ruler:GetStringHeight()
			heights[e] = 32 + math.ceil(type(h) == "number" and h > 0 and h or 14)
		end
		return heights[e]
	end
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtentCalculator(function(_, e) return C.cardHeight(e) end)
	view:SetElementInitializer("Button", function(row, e)
		if not row.built then
			row.bg = row:CreateTexture(nil, "BACKGROUND")
			row.bg:SetPoint("TOPLEFT", 0, -1) row.bg:SetPoint("BOTTOMRIGHT", 0, 1)
			W.gradient(row.bg, 0.14, 0.1, 0.055, 0.92, 0.07, 0.055, 0.04, 0.92)
			row.hl = row:CreateTexture(nil, "HIGHLIGHT")
			row.hl:SetAllPoints(row.bg)
			row.hl:SetColorTexture(1, 0.9, 0.6, 0.08)
			-- the bar at the left: gold for a group post
			row.gbar = row:CreateTexture(nil, "ARTWORK")
			row.gbar:SetPoint("TOPLEFT", row.bg, "TOPLEFT") row.gbar:SetPoint("BOTTOMLEFT", row.bg, "BOTTOMLEFT")
			row.gbar:SetWidth(3)
			row.cls = row:CreateTexture(nil, "ARTWORK")
			row.cls:SetSize(14, 14)
			row.cls:SetPoint("TOPLEFT", 12, -7)
			row.name = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
			row.where = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
			row.where:SetPoint("LEFT", row.name, "RIGHT", 10, 0)
			row.where:SetWordWrap(false)
			row.age = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
			row.age:SetPoint("TOPRIGHT", -10, -8)
			row.act = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
			row.act:SetPoint("TOPRIGHT", -10, -8)
			row.act:Hide()
			row.text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
			row.text:SetPoint("TOPLEFT", 12, -24)
			row.text:SetPoint("RIGHT", -12, 0)
			row.text:SetJustifyH("LEFT")
			if row.text.SetMaxLines then row.text:SetMaxLines(3) end
			row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			row:SetScript("OnClick", function(self, button)
				local x = self.e
				if not x then return end
				if button == "RightButton" then if browse.personMenu then browse.personMenu(self, x.leader, nil) end return end
				-- a group post: to that group in Browse; anything else: whisper them
				if x.group and browse.focus and browse.focus(x.leader) then return end
				if browse.openTell then browse.openTell(x.leader, "") end
			end)
			row:SetScript("OnEnter", function(self)
				local x = self.e
				if not x then return end
				self.age:Hide() self.act:Show()
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				local item = Nb.firstItem(x.text)
				local link = item and GetItemInfo and select(2, GetItemInfo(item))
				if link then GameTooltip:SetHyperlink(link) GameTooltip:AddLine(" ") end
				GameTooltip:AddLine(x.leader, 1, .82, 0)
				GameTooltip:AddLine(Nb.unpackLinks(x.text), 1, 1, 1, true)
				GameTooltip:AddLine((x.mine and "Your own chat" or ((x.kind == "t" and "Trade" or "LookingForGroup") .. ", " .. ((tonumber(x.chan) or 0) > 0 and (L.CHAN .. " " .. x.chan) or "another chat")))
					.. (x.relay and (", relayed by " .. x.relay) or ""), .6, .6, .6, true)
				GameTooltip:AddLine(x.group and "Click to see this group in Browse. Right-click for more." or "Click to whisper. Right-click for more.", 0, 1, 0)
				GameTooltip:Show()
			end)
			row:SetScript("OnLeave", function(self) self.act:Hide() self.age:Show() GameTooltip_Hide() end)
			row.built = true
		end
		row.e = e
		row.act:Hide() row.age:Show()
		local secs = math.max(0, time() - e.got)
		row.age:SetText(secs < 60 and "now" or secs < 3600 and (math.floor(secs / 60) .. " min ago") or (math.floor(secs / 3600) .. "h ago"))
		row.act:SetText(e.group and "Click to see the group" or "Click to whisper")
		local icon = e.class and W.setClassIcon(row.cls, e.class) and true or false
		row.cls:SetShown(icon)
		row.name:ClearAllPoints()
		row.name:SetPoint("TOPLEFT", icon and 31 or 12, -7)
		row.name:SetText(W.classColor(e.class) .. e.leader .. "|r")
		row.where:SetText(where(e))
		row.text:SetText(Nb.unpackLinks(e.text))
		row.text:SetTextColor(Nb.channelColour(e.kind))
		if e.group then row.gbar:SetColorTexture(1, 0.78, 0.2, 0.9)
		elseif e.kind == "t" then row.gbar:SetColorTexture(0.7, 0.42, 0.28, 0.8)
		else row.gbar:SetColorTexture(0.35, 0.5, 0.65, 0.8) end
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(list, bar, view)

	-- (the cards wrap to the window's width: measure again when it changes)
	list:HookScript("OnSizeChanged", function() if not win.sizing and C.content:IsShown() and textWidth() ~= heightsFor then C.refresh() end end)

	function C.rows()
		local out = {}
		local q = C.search or ""
		for _, e in ipairs(Nb.feed or {}) do
			local kind = C.kinds and C.kinds.get() or "all"
			local ok = kind == "all" or kind == e.kind or (kind == "l" and e.group == true)
			if ok and e.mine and not flag("chatShowMine", true) then ok = false end
			if ok and L.ignored(e.leader) then ok = false end
			if ok and q ~= "" and not Nb.searchText(e):find(q, 1, true) then ok = false end
			if ok then out[#out + 1] = e end
		end
		table.sort(out, function(a, b) return a.got > b.got end)
		return out
	end
	function C.refresh()
		if not C.content:IsShown() then return end
		local rows = C.rows()
		list:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
		C.kinds:Paint() C.whose:Paint()
		local nums, others = {}, 0
		for _, e in ipairs(Nb.feed or {}) do
			if not e.mine and not nums[e.chan] then nums[e.chan] = true others = others + 1 end
		end
		C.status:SetText(#rows == 0 and "" or ("%d %s from the last 3 hours, %s"):format(#rows, #rows == 1 and "line" or "lines",
			others == 0 and "only from your own chat so far" or others == 1 and "with 1 other chat" or ("with " .. others .. " other chats")))
		local any = Nb.feed and #Nb.feed > 0
		C.none:SetShown(#rows == 0)
		C.none.all:SetShown(any and true or false)
		C.empty:SetText(any and (GOLD .. "Nothing matches|r\n\nTry other words, or show everything again.") or
			(GOLD .. "Nothing here yet|r\n\nGroup posts and trade ads from other layers show up here when an OpenGroup player there passes them on. They stay for 3 hours, so you can search what you missed."))
	end
	C.onShow = function()
		if Nb.bindHistory then Nb.bindHistory() end
		-- just logged in: ask someone for the last hour
		if Nb.askBacklog then pcall(Nb.askBacklog) end
		C.refresh()
	end

	-- (sharing your chat number's Trade lines is switched in Settings)
end)()

-- --------------------------------------------------------------------------------------------
-- Report a problem: addons can't open a browser or send anything, so this shows a link to copy.
-- It opens OpenGroup's issue form on GitHub with the version and the game details filled in
-- (client, language, chat number, how many OpenGroup players you know, the settings, the last
-- error). No character or player names go in it.

;(function()
	local REPO = "https://github.com/openmap-world/opengroup/issues/new"
	local function enc(s)
		return (tostring(s or ""):gsub("\n", "\r\n"):gsub("([^%w%-%.%_%~ ])", function(c) return ("%%%02X"):format(c:byte()) end):gsub(" ", "+"))
	end
	local function onOff(v) return v and "on" or "off" end
	-- the game details, plain text, no names
	function L.reportDetails()
		local Nb = OpenGroup_Nearby
		local version, build, _, toc = "?", "?", nil, "?"
		if GetBuildInfo then version, build, _, toc = GetBuildInfo() end
		local live, n = L.live(), 0
		for _ in pairs(live) do n = n + 1 end
		local err = L.lastError and tostring(L.lastError):gsub("[\r\n]+", " "):sub(1, 200) or "none"
		local lines = {
			("OpenGroup %s"):format(L.VERSION),
			("Client %s, build %s, interface %s, language %s"):format(tostring(version), tostring(build), tostring(toc), GetLocale and GetLocale() or "?"),
			("%s %s"):format(L.CHAN, L.shard() > 0 and tostring(L.shard()) or "unknown"),
			("OpenGroup players known %d, heard from lately %d"):format(L.count(L.peers), n),
			("Messages sent %d, received %d, refused %d, bad %d"):format(L.stats.sent or 0, L.stats.got or 0, L.stats.refused or 0, L.stats.bad or 0),
			("Settings: share LFG chat %s, share Trade chat %s, list in the game's Group Finder %s, tell my party %s, hello to players around me %s, all languages %s"):format(
				onOff(Nb and Nb.shareChat()), onOff(Nb and Nb.shareTrade()), onOff(db().gameList ~= false), onOff(db().tellParty ~= false),
				onOff(db().nearHello ~= false), onOff(Nb and Nb.allLanguages())),
			(L.channel.status():gsub("^h", "H")),
			("World chat lines %d, in Trade %s"):format(Nb and Nb.feed and #Nb.feed or 0, onOff(Nb and Nb.inTrade and Nb.inTrade())),
			("Last error: %s"):format(err),
		}
		return table.concat(lines, "\n")
	end
	function L.reportURL(kind)
		if kind == "idea" then
			return REPO .. "?template=feature.yml&version=" .. enc(L.VERSION)
		end
		return REPO .. "?template=from-game.yml&title=" .. enc("Problem in " .. L.VERSION .. ": ")
			.. "&version=" .. enc(L.VERSION) .. "&status=" .. enc(L.reportDetails())
	end

	local frame
	function L.showReport()
		if not frame then
			frame = CreateFrame("Frame", "OpenGroupReport", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
			frame:SetSize(560, 190)
			frame:SetPoint("CENTER")
			frame:SetFrameStrata("DIALOG")
			frame:EnableMouse(true)
			frame:SetMovable(true)
			frame:SetClampedToScreen(true)
			frame:RegisterForDrag("LeftButton")
			frame:SetScript("OnDragStart", frame.StartMoving)
			frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
			if frame.SetBackdrop then
				frame:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
					tile = true, tileSize = 32, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } })
			end
			tinsert(UISpecialFrames, "OpenGroupReport")
			local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
			title:SetPoint("TOP", 0, -16)
			title:SetText("Report a problem")
			local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
			close:SetPoint("TOPRIGHT", -4, -4)
			local function field(label, y)
				local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
				fs:SetPoint("TOPLEFT", 20, y)
				fs:SetText(label)
				local box = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
				box:SetSize(510, 22)
				box:SetPoint("TOPLEFT", 26, y - 18)
				box:SetAutoFocus(false)
				box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
				box:SetScript("OnEscapePressed", function() frame:Hide() end)
				-- read only: typing puts the link back
				box:SetScript("OnTextChanged", function(self, user) if user then self:SetText(self.value or "") self:HighlightText() end end)
				return box
			end
			frame.bug = field("A problem: copy this link (Ctrl+C), then paste it in your browser", -48)
			frame.idea = field("An idea:", -102)
			local tip = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			tip:SetPoint("BOTTOMLEFT", 20, 18)
			tip:SetWidth(520)
			tip:SetJustifyH("LEFT")
			tip:SetText("The problem link fills in your version and game details (no character names). You need a GitHub account to post.")
		end
		frame.bug.value, frame.idea.value = L.reportURL("bug"), L.reportURL("idea")
		frame.bug:SetText(frame.bug.value)
		frame.idea:SetText(frame.idea.value)
		frame:Show()
		frame.bug:SetFocus()
		frame.bug:HighlightText()
	end

	-- on the Settings bar, at the right
	local btn = CreateFrame("Button", nil, net.content, "UIPanelButtonTemplate")
	btn:SetSize(140, 20)
	btn:SetPoint("RIGHT", net.settingsBar, "RIGHT", -8, 0)
	btn:SetFrameLevel(net.settingsBar:GetFrameLevel() + 2)
	btn:SetText("Report a problem")
	btn:SetScript("OnClick", function() L.showReport() end)
end)()

-- --------------------------------------------------------------------------------------------
-- Browse as cards: two per line, the same sections, sorting and filters as the rows. A card has the
-- activity, its levels, where and how long ago on top; the leader; the five slots big, each with
-- a word under it ("Tank", "need heal", "open"); the note; and Ask to join (Invite for a solo
-- player) and Whisper. The Rows / Cards switch above the list; Settings has it too.

;(function()
	local CARD_H, GAP = 150, 8
	local ROLE_WORD = { [1] = "Tank", [2] = "Heal", [4] = "DPS" }
	function browse.cardsOn() return type(db()) == "table" and db().browseView == "cards" end
	function browse.setCards(on)
		db().browseView = on and "cards" or nil
		if browse.viewBtn then browse.viewBtn:Paint() end
		L.onChange()
	end

	-- the switches under the search box
	local kinds = W.segments(browse.header, { { "all", "All", 46 }, { "groups", "Groups", 58 }, { "players", "Players", 58 } },
		function() return db().showKind or "all" end,
		function(k) browse.setShow(k ~= "all" and k or nil) end,
		function(k)
			if k == "groups" then return "Groups", "Only groups looking for more players." end
			if k == "players" then return "Players", "Only players looking for a group." end
			return "All", "Groups, and players looking for one."
		end)
	kinds:SetPoint("TOPLEFT", 6, -37)
	browse.showBtn = kinds
	local levels = W.segments(browse.header, { { "mine", "My level", 66 }, { "all", "All levels", 70 } },
		function() return db().allLevels == true and "all" or "mine" end,
		function(k) db().allLevels = k == "all" L.onChange() end,
		function(k)
			if k == "all" then return "All levels", "Everything that's listed, whatever its level." end
			return "My level", "Only what suits your level."
		end)
	levels:SetPoint("LEFT", kinds, "RIGHT", 10, 0)
	browse.levelBtn = levels
	local views = W.segments(browse.header, { { "rows", "Rows", 48 }, { "cards", "Cards", 48 } },
		function() return browse.cardsOn() and "cards" or "rows" end,
		function(k) browse.setCards(k == "cards") end,
		function(k)
			if k == "cards" then return "Cards", "Two groups per line, with each slot spelled out and the buttons on the card." end
			return "Rows", "One line per group."
		end)
	views:SetPoint("LEFT", levels, "RIGHT", 10, 0)
	browse.viewBtn = views
	function browse.paintSwitches() kinds:Paint() levels:Paint() views:Paint() end

	local list = CreateFrame("Frame", nil, browse.content, "WowScrollBoxList")
	list:SetPoint("TOPLEFT", box, "TOPLEFT")
	list:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT")
	local cbar = CreateFrame("EventFrame", nil, browse.content, "MinimalScrollBar")
	cbar:SetPoint("TOPLEFT", list, "TOPRIGHT", 6, 0)
	cbar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 6, 0)
	list:Hide() cbar:Hide()

	local function card(parent)
		local c = CreateFrame("Button", nil, parent)
		c.bg = c:CreateTexture(nil, "BACKGROUND")
		c.bg:SetAllPoints()
		c.bg:SetColorTexture(0.13, 0.1, 0.06, 0.92)
		W.edge(c, 0.36, 0.29, 0.2, 1)
		c.hl = c:CreateTexture(nil, "HIGHLIGHT")
		c.hl:SetAllPoints()
		c.hl:SetColorTexture(1, 0.9, 0.6, 0.06)
		local function fs(font) local f = c:CreateFontString(nil, "ARTWORK", font) f:SetJustifyH("LEFT") f:SetWordWrap(false) return f end
		c.act = fs("GameFontNormal")
		c.act:SetPoint("TOPLEFT", 10, -9)
		c.meta = fs("GameFontDisableSmall")
		c.meta:SetJustifyH("RIGHT")
		c.meta:SetPoint("TOPRIGHT", -10, -10)
		c.act:SetPoint("RIGHT", c.meta, "LEFT", -6, 0)
		c.cls = c:CreateTexture(nil, "ARTWORK")
		c.cls:SetSize(14, 14)
		c.cls:SetPoint("TOPLEFT", 10, -30)
		c.who = fs("GameFontHighlightSmall")
		c.who:SetPoint("LEFT", c.cls, "RIGHT", 5, 0)
		c.who:SetPoint("RIGHT", c, "RIGHT", -10, 0)
		c.slots, c.words, c.badges, c.plus = {}, {}, {}, {}
		for i = 1, 5 do
			local t = c:CreateTexture(nil, "ARTWORK")
			t:SetSize(26, 26)
			t:SetPoint("TOPLEFT", 12 + (i - 1) * 46, -52)
			local b = c:CreateTexture(nil, "OVERLAY")
			b:SetSize(12, 12)
			b:SetPoint("CENTER", t, "BOTTOMRIGHT", -1, 1)
			local p = c:CreateFontString(nil, "OVERLAY", "GameFontGreen")
			p:SetPoint("CENTER", t, "BOTTOMRIGHT", -1, 2)
			p:SetText("+")
			local gl = c:CreateTexture(nil, "BORDER")
			gl:SetTexture(DISC)
			gl:SetPoint("CENTER", t, "CENTER", 0, 0)
			gl:SetSize(34, 34)
			gl:Hide()
			c.glows = c.glows or {}
			c.glows[i] = gl
			local w = c:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
			w:SetPoint("TOP", t, "BOTTOM", 0, -3)
			w:SetWidth(46)
			w:SetWordWrap(false)
			c.slots[i], c.badges[i], c.plus[i], c.words[i] = t, b, p, w
		end
		c.extra = fs("GameFontDisableSmall")
		c.extra:SetPoint("LEFT", c.slots[1], "RIGHT", 8, 0)
		c.note = fs("GameFontNormalSmall")
		c.note:SetTextColor(0.25, 1, 0.25)
		c.note:SetPoint("TOPLEFT", 10, -100)
		c.note:SetPoint("RIGHT", c, "RIGHT", -10, 0)
		c.ask = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
		c.ask:SetSize(100, 20)
		c.ask:SetPoint("BOTTOMLEFT", 8, 8)
		c.tell = CreateFrame("Button", nil, c, "UIPanelButtonTemplate")
		c.tell:SetSize(80, 20)
		c.tell:SetPoint("LEFT", c.ask, "RIGHT", 6, 0)
		c.tell:SetText("Whisper")
		c.mark = c:CreateTexture(nil, "OVERLAY")
		c.mark:SetPoint("TOPLEFT", 1, -1) c.mark:SetPoint("BOTTOMRIGHT", -1, 1)
		c.mark:SetColorTexture(1, 0.82, 0.2, 0.08)
		c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		c:SetScript("OnClick", function(self, button)
			local d = self.d
			if not d then return end
			selected = d.l.leader
			if button == "RightButton" then L.onChange() browse.personMenu(self, d.l.leader, d.l) return end
			W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
			L.onChange()
		end)
		c:SetScript("OnDoubleClick", function(self) if self.d then selected = self.d.l.leader browse.primary() end end)
		c.ask:SetScript("OnClick", function(self) local d = self:GetParent().d if d then selected = d.l.leader browse.primary() end end)
		c.tell:SetScript("OnClick", function(self) local d = self:GetParent().d if d and browse.openWhisper then browse.openWhisper(d.l.leader) end end)
		c:SetScript("OnEnter", function(self)
			local d = self.d
			if not d then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(listingTitle(d.l), 1, 1, 1, true)
			for _, sl in ipairs(self.slotList or {}) do
				if sl.kind == "member" then GameTooltip:AddLine((W.className(sl.class) or "?") .. ((sl.role or 0) > 0 and (", " .. W.ROLE_NAME[sl.role]) or ""), .9, .9, .9)
				elseif sl.kind == "open" then GameTooltip:AddLine("Looking for: " .. W.ROLE_NAME[sl.role or 0], .25, 1, .25)
				elseif sl.kind == "unknown" then GameTooltip:AddLine("Someone in the group", .6, .6, .6) end
			end
			GameTooltip:AddLine("Click to select, double-click to ask. Right-click for more.", 0, 1, 0, true)
			GameTooltip:Show()
		end)
		c:SetScript("OnLeave", GameTooltip_Hide)
		return c
	end

	local function paint(c, d)
		c.d = d
		local l, r = d.l, d.r
		local lvl = UnitLevel("player")
		local hex = r.act and A.levelColor(r.act, lvl) or WHITE
		local title = (r.act and (A.name(r.act) or "?")) or listingTitle(l)
		c.act:SetText(hex .. title .. "|r" .. ((r.min or 0) > 0 and ("  " .. hex .. (r.min == r.max and r.min or (r.min .. "-" .. r.max)) .. "|r") or ""))
		local where = (r.where == "finder" and "Group Finder") or (r.where == "chat" and (l.chan or "LFG chat"))
			or (r.chatPost and ("LFG" .. ((l.shard or 0) > 0 and (" " .. l.shard) or " chat"))) or L.chanText(l.shard)
		c.meta:SetText(where .. "  " .. ago(time() - (l.got or time())))
		if not W.setClassIcon(c.cls, l.class) then c.cls:SetTexture(QUESTION_ICON) end
		c.who:SetText(W.classColor(l.class) .. L.short(l.leader) .. "|r" .. ((l.level or 0) > 0 and (GREY .. "  " .. l.level .. "|r") or ""))
		local slots = browse.slotsOf(l, r)
		c.slotList = slots
		for i = 1, 5 do
			local t, b, p, w, sl = c.slots[i], c.badges[i], c.plus[i], c.words[i], slots[i]
			b:Hide() p:Hide() c.glows[i]:Hide()
			if sl then
				t:SetTexCoord(0, 1, 0, 1) t:SetDesaturated(false) t:SetVertexColor(1, 1, 1) t:SetAlpha(1)
				if sl.kind == "member" then
					if not (sl.class and W.setClassIcon(t, sl.class)) then t:SetTexture(DISC) t:SetVertexColor(0.45, 0.42, 0.38) t:SetAlpha(0.3) end
					if (sl.role or 0) > 0 and W.ROLE_ATLAS[sl.role] then b:SetAtlas(W.ROLE_ATLAS[sl.role]) b:Show() end
					w:SetText(ROLE_WORD[sl.role or 0] or (sl.class and W.className(sl.class)) or "")
				elseif sl.kind == "unknown" then
					t:SetTexture(DISC) t:SetVertexColor(0.45, 0.42, 0.38) t:SetAlpha(0.3) w:SetText(GREY .. "member ?|r")
				elseif sl.kind == "play" then
					t:SetAtlas(W.ROLE_ATLAS[sl.role]) w:SetText(ROLE_WORD[sl.role] or "")
				elseif sl.kind == "open" then
					W.spotIcon(t, sl.role, sl.class)
					local mine = browse.slotWantsMe(sl)
					c.glows[i]:SetVertexColor(mine and 1 or 0.3, mine and 0.8 or 1, mine and 0.2 or 0.35, 1)
					c.glows[i]:Show()
					w:SetText((mine and GOLD or GREEN) .. "need " .. ((ROLE_WORD[sl.role or 0] or "any"):lower()) .. "|r")
				else
					t:SetTexture(DISC) t:SetVertexColor(0.45, 0.42, 0.38) t:SetAlpha(0.18) w:SetText(GREY .. "open|r")
				end
				t:Show() w:Show()
			else
				t:Hide() w:Hide()
			end
		end
		c.extra:SetText(slots.text and (GREY .. slots.text .. "|r") or "")
		c.extra:ClearAllPoints()
		if #slots > 0 then c.extra:SetPoint("LEFT", c.slots[#slots], "RIGHT", 8, 0) else c.extra:SetPoint("LEFT", c.slots[1], "LEFT", 0, 0) end
		c.note:SetText((slots.needs and (GREEN .. slots.needs .. "|r" .. ((l.note or "") ~= "" and (GREY .. "  -  |r") or "")) or "") .. (l.note or ""))
		local summon, bgq = r.kind == "summon", r.kind == "bgq"
		c.ask:SetText(summon and "Request summon" or bgq and "Ask" or r.kind == "player" and "Invite" or "Ask to join")
		c.ask:SetShown(not L.isMe(l.leader))
		c.mark:SetShown(selected == l.leader)
		c.bg:SetColorTexture(d.match and 0.1 or 0.13, d.match and 0.16 or 0.1, d.match and 0.07 or 0.06, 0.92)
	end

	local view = CreateScrollBoxListLinearView()
	view:SetElementExtentCalculator(function(_, e) return e.header and 30 or (CARD_H + GAP) end)
	view:SetElementInitializer("Frame", function(line, e)
		if not line.built then
			line.head = line:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
			line.head:SetPoint("LEFT", 10, 0)
			line.headHit = CreateFrame("Button", nil, line)
			line.headHit:SetAllPoints()
			line.headHit:SetScript("OnClick", function(self)
				local k = self:GetParent().headKey
				if k then collapsed[k] = not collapsed[k] W.sound("IG_MAINMENU_OPTION_CHECKBOX_ON") L.onChange() end
			end)
			line.cards = { card(line), card(line) }
			line.built = true
		end
		line.headKey = e.header
		line.head:SetShown(e.header ~= nil)
		line.headHit:SetShown(e.header ~= nil)
		if e.header then
			line.head:SetText(e.text .. "  " .. GREY .. "(" .. e.count .. ")|r")
			for _, c in ipairs(line.cards) do c:Hide() end
			return
		end
		local w = math.max(200, (line:GetWidth() or 600) - GAP) / 2
		for k, c in ipairs(line.cards) do
			local d = e.pair[k]
			c:ClearAllPoints()
			c:SetPoint("TOPLEFT", (k - 1) * (w + GAP), 0)
			c:SetSize(w, CARD_H)
			if d then paint(c, d) c:Show() else c:Hide() end
		end
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(list, cbar, view)

	-- the rows' items -> lines of up to two cards (a header has a line of its own)
	function browse.cardLines(items)
		local out, pend = {}, nil
		for _, it in ipairs(items) do
			if it.header then
				if pend then out[#out + 1] = { pair = pend } pend = nil end
				out[#out + 1] = it
			else
				if pend then pend[2] = it out[#out + 1] = { pair = pend } pend = nil else pend = { it } end
			end
		end
		if pend then out[#out + 1] = { pair = pend } end
		return out
	end
	function browse.showCards(items, on)
		list:SetShown(on) cbar:SetShown(on)
		box:SetShown(not on) bar:SetShown(not on)
		if on then list:SetDataProvider(CreateDataProvider(browse.cardLines(items)), ScrollBoxConstants.RetainScrollPosition) end
	end
	browse.cardPaint = paint
	browse.newCard = card
end)()

-- --------------------------------------------------------------------------------------------
-- The activity picker: Browse's Activity filter as a checklist that stays open. Press a box and
-- drag over others to give them all the same state (ticked or not, whichever the first press
-- made it). Quick picks at the top; grouped by category, level-coloured like the menu. Closes on
-- Esc or a click outside.

;(function()
	local panel = CreateFrame("Frame", "OpenGroupActivityPicker", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	panel:SetSize(300, 420)
	panel:SetFrameStrata("DIALOG")
	panel:EnableMouse(true)
	panel:SetClampedToScreen(true)
	if panel.SetBackdrop then
		panel:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
		panel:SetBackdropColor(0.06, 0.05, 0.03, 0.97)
		panel:SetBackdropBorderColor(0.62, 0.48, 0.22, 1)
	end
	panel:Hide()
	tinsert(UISpecialFrames, "OpenGroupActivityPicker")
	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	title:SetPoint("TOPLEFT", 12, -10)
	title:SetText("Activities")
	local hint = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	hint:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
	hint:SetText("Press a box and drag to tick several.")
	local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 0, 0)

	local lvl = UnitLevel and UnitLevel("player") or 60
	local function pickAll(test)
		for k in pairs(filterActs) do filterActs[k] = nil end
		for _, cat in ipairs(A.load()) do for _, id in ipairs(cat.acts) do if test(cat, id) then filterActs[id] = true end end end
		L.onChange()
		panel.refresh()
	end
	local quick = {
		{ "For my level", function() pickAll(function(_, id) local i = A.get(id) return i and (i.min or 0) > 0 and lvl >= i.min - 3 and lvl <= (i.max or 60) + 3 end) end },
		{ "Dungeons", function() pickAll(function(cat) return W.kindOf(cat.name) == "dungeon" end) end },
		{ "Raids", function() pickAll(function(cat) return W.kindOf(cat.name) == "raid" end) end },
		{ "Clear", function() pickAll(function() return false end) end },
	}
	local prev
	for i, q in ipairs(quick) do
		local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
		b:SetSize(i == 1 and 86 or 64, 20)
		if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 10, -46) end
		b:SetText(q[1])
		b:SetScript("OnClick", q[2])
		prev = b
	end

	-- painting: the state the first press gave, while the button is held
	local painting
	local function setOne(id, on)
		filterActs[id] = on or nil
	end
	local list = CreateFrame("Frame", nil, panel, "WowScrollBoxList")
	list:SetPoint("TOPLEFT", 8, -72)
	list:SetPoint("BOTTOMRIGHT", -26, 10)
	local sbar = CreateFrame("EventFrame", nil, panel, "MinimalScrollBar")
	sbar:SetPoint("TOPLEFT", list, "TOPRIGHT", 6, 0)
	sbar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 6, 0)
	local view = CreateScrollBoxListLinearView()
	view:SetElementExtent(20)
	view:SetElementInitializer("Button", function(row, e)
		if not row.built then
			row.check = row:CreateTexture(nil, "ARTWORK")
			row.check:SetSize(16, 16)
			row.check:SetPoint("LEFT", 4, 0)
			row.label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
			row.label:SetPoint("LEFT", 24, 0)
			row.label:SetPoint("RIGHT", -4, 0)
			row.label:SetJustifyH("LEFT")
			row.label:SetWordWrap(false)
			row.hl = row:CreateTexture(nil, "HIGHLIGHT")
			row.hl:SetAllPoints()
			row.hl:SetColorTexture(1, 0.9, 0.6, 0.08)
			row:SetScript("OnMouseDown", function(self, button)
				if button ~= "LeftButton" or not self.e or not self.e.id then return end
				painting = not filterActs[self.e.id]
				setOne(self.e.id, painting)
				panel.paintRow(self)
				L.onChange()
			end)
			row:SetScript("OnEnter", function(self)
				if painting ~= nil and self.e and self.e.id and IsMouseButtonDown and IsMouseButtonDown("LeftButton") then
					setOne(self.e.id, painting)
					panel.paintRow(self)
					L.onChange()
				end
			end)
			row:SetScript("OnMouseUp", function() painting = nil end)
			row.built = true
		end
		row.e = e
		panel.paintRow(row)
	end)
	ScrollUtil.InitScrollBoxListWithScrollBar(list, sbar, view)
	function panel.paintRow(row)
		local e = row.e
		if not e then return end
		if e.title then
			row.check:Hide()
			row.label:SetPoint("LEFT", 4, 0)
			row.label:SetText(GOLD .. e.title .. "|r")
			return
		end
		row.label:SetPoint("LEFT", 24, 0)
		row.check:Show()
		row.check:SetTexture(filterActs[e.id] and "Interface\\Buttons\\UI-CheckBox-Check" or "Interface\\Buttons\\UI-CheckBox-Up")
		row.label:SetText(W.levelText(e.id, lvl))
	end
	function panel.items()
		local out = {}
		for _, cat in ipairs(A.load()) do
			local kind = W.kindOf(cat.name)
			if #cat.acts > 0 and (kind == "dungeon" or kind == "raid" or kind == "custom" or kind == "battle") then
				out[#out + 1] = { title = cat.name }
				for _, id in ipairs(cat.acts) do out[#out + 1] = { id = id } end
			end
		end
		return out
	end
	function panel.refresh()
		lvl = UnitLevel and UnitLevel("player") or lvl
		list:SetDataProvider(CreateDataProvider(panel.items()), ScrollBoxConstants.RetainScrollPosition)
	end
	-- the button released anywhere ends a drag; a click outside closes
	panel:SetScript("OnUpdate", function() if painting ~= nil and IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then painting = nil end end)
	pcall(panel.RegisterEvent, panel, "GLOBAL_MOUSE_DOWN")
	panel:SetScript("OnEvent", function(self) if self:IsShown() and not self:IsMouseOver() then self:Hide() end end)

	function browse.openActivityPicker(anchor)
		panel:ClearAllPoints()
		panel:SetPoint("TOPLEFT", anchor or browse.filterBtn, "BOTTOMLEFT", 0, -4)
		panel.refresh()
		panel:Show()
	end
	browse.activityPicker = panel
	browse.pickerPaint = function(id, on) setOne(id, on) end
end)()

-- --------------------------------------------------------------------------------------------
-- Matches while you're listed: a popup when someone turns up for the same thing who fits. A group
-- leader hears about players who play a role the group still needs; a solo player about groups
-- that need a role they play (or don't say). Every source counts: OpenGroup listings and chat
-- posts arrive as they happen, the game's Group Finder ones when anyone runs a search. Each
-- person is announced once per listing, at most one popup every 15 seconds (several at once:
-- "3 new for Blackrock Depths"), none in combat (they wait until after).

;(function()
	local seen, queue, lastAt = {}, {}, -1000
	local GAP = 15
	local function where(l)
		if l.src == "finder" or l.src == "remote" then return "Group Finder" end
		if l.src == "chat" or l.src == "remotechat" then return "LFG chat" end
		return "OpenGroup"
	end
	-- does this listing want us, or bring what we want?
	function browse.wantsUs(l)
		if not matchesMine(l) then return false end
		return (l.need or 0) == 0 or roleFit(l)
	end
	function browse.checkMatches()
		local m = L.mine
		if not m or db().matchAlerts == false then return 0 end
		local title = L.titleOf(m)
		for _, src in ipairs({ L.listings, L.nearby, L.remote or {} }) do
			for name, l in pairs(src) do
				local key = L.short(name) .. "|" .. title
				if not seen[key] and not (L.ignored and L.ignored(name)) and browse.wantsUs(l) then
					seen[key] = true
					queue[#queue + 1] = l
				end
			end
		end
		return browse.flushMatches()
	end
	function browse.flushMatches()
		if #queue == 0 or not L.mine then return 0 end
		if InCombatLockdown and InCombatLockdown() then return 0 end
		local t = GetTime()
		if t - lastAt < GAP then return 0 end
		lastAt = t
		local list = queue
		queue = {}
		local title = L.titleOf(L.mine)
		local leaderCase = iAmLeader()
		local sound = db().matchSound ~= false
		local l = list[1]
		local who = W.classColor(l.class) .. L.short(l.leader) .. "|r"
		local small
		if #list > 1 then
			small = ("%d new for %s"):format(#list, title)
		elseif leaderCase then
			small = ((l.need or 0) > 0 and roleNames(l.need) or "A player") .. " for " .. title .. " (" .. where(l) .. ")"
		else
			small = "A group for " .. title .. " wants you (" .. where(l) .. ")"
		end
		OpenGroup_Alert.show({
			head = "OpenGroup", small = small, name = #list > 1 and (who .. " and " .. (#list - 1) .. " more") or who,
			roles = (l.need or 0) > 0 and l.need or nil, class = l.class, icon = L.ICON,
			quiet = not sound,
			onClick = function() if browse.focus then browse.focus(l.leader) end end,
		})
		L.print(("%s %s: %s. Click the popup or open Browse to %s."):format(#list > 1 and (#list .. " new") or "new", leaderCase and "players" or "group",
			#list > 1 and (L.short(l.leader) .. " and " .. (#list - 1) .. " more") or L.short(l.leader), leaderCase and "invite" or "ask to join"))
		if OpenGroup_Minimap and OpenGroup_Minimap.flash then OpenGroup_Minimap.flash() end
		return #list
	end
	function browse.resetMatches() seen, queue, lastAt = {}, {}, -1000 end
	if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(3, function() pcall(browse.checkMatches) end) end
end)()

-- --------------------------------------------------------------------------------------------
-- At a dungeon: near an entrance and in no group, a card says which listed group there wants a role you
-- can play, with Ask to join and Whisper. While you list a group, a card says when a player who fits is at
-- that dungeon's entrance or right by you, with Invite and Whisper. The game doesn't say where other
-- players are: OpenGroup players listed on their own say so themselves (N1, "I'm at this entrance"), and
-- anyone listed whom this client sees (nameplate, mouseover, target) is right here. Each person once in
-- half an hour, one card at a time, none in a fight, none for a dungeon whose quests you still have to get.

;(function()
	local IN, OUT = 300, 400                 -- yards: at the entrance, and away from it again
	local AGAIN, GAP, STAY, SEEN = 1800, 20, 25, 90
	local told, here, snoozed, seen = {}, {}, {}, {}
	local lastAt, shown = -1000, nil
	local lastSaid, lastSaidAt = 0, -1000
	L.atDungeon = {}                         -- [name] = { map, got }: said by the player
	browse.nearTold = told
	local function on() return db().nearPopups ~= false end
	local function fighting() return InCombatLockdown and InCombatLockdown() end
	local function grouped() return GetNumGroupMembers() > 1 end

	-- which entrances we're at: { [instance map] = true }
	function browse.updateHere()
		local dist = A.entrancesNear(OUT)
		for map in pairs(here) do if not dist[map] then here[map], snoozed[map] = nil, nil end end
		for map, d in pairs(dist) do if d <= IN then here[map] = true end end
		return here
	end
	local function mapsOf(acts)
		local out = {}
		for _, id in ipairs(acts or {}) do local m = A.mapOf(id) if m then out[m] = id end end
		return out
	end

	-- the card
	local card
	local function build()
		card = CreateFrame("Frame", "OpenGroupNearFrame", UIParent)
		browse.nearCard = card
		card:SetSize(390, 92)
		card:SetPoint("TOP", UIParent, "TOP", 0, -150)
		card:SetFrameStrata("HIGH")
		card:EnableMouse(true)
		card.bg = card:CreateTexture(nil, "BACKGROUND")
		card.bg:SetAllPoints()
		W.gradient(card.bg, 0.2, 0.135, 0.055, 0.97, 0.08, 0.06, 0.035, 0.97)
		W.edge(card, 0.62, 0.48, 0.22, 1)
		card.icon = card:CreateTexture(nil, "ARTWORK")
		card.icon:SetSize(40, 40)
		card.icon:SetPoint("TOPLEFT", 11, -10)
		card.close = CreateFrame("Button", nil, card, "UIPanelCloseButton")
		card.close:SetSize(22, 22)
		card.close:SetPoint("TOPRIGHT", -2, -2)
		card.title = card:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
		card.title:SetPoint("TOPLEFT", 62, -11)
		card.title:SetPoint("RIGHT", card.close, "LEFT", -4, 0)
		card.text = card:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		card.text:SetPoint("TOPLEFT", 62, -33)
		card.text:SetPoint("RIGHT", -12, 0)
		for _, t in ipairs({ card.title, card.text }) do t:SetJustifyH("LEFT") t:SetWordWrap(false) end
		local function button(text, w)
			local b = CreateFrame("Button", nil, card, "UIPanelButtonTemplate")
			b:SetSize(w, 22)
			b:SetText(text)
			return b
		end
		card.whisper = button("Whisper", 90)
		card.whisper:SetPoint("BOTTOMRIGHT", -9, 8)
		card.main = button("Invite", 110)
		card.main:SetPoint("RIGHT", card.whisper, "LEFT", -4, 0)
		card.more = button("See all", 80)
		card.more:SetPoint("RIGHT", card.main, "LEFT", -4, 0)
		local function hide() shown = nil card:Hide() end
		browse.nearHide = hide
		-- the x: nothing more about this dungeon until you've left and come back
		card.close:SetScript("OnClick", function() if shown then for map in pairs(shown.maps) do snoozed[map] = true end end hide() end)
		card.main:SetScript("OnClick", function()
			local s = shown
			hide()
			if not s then return end
			if s.kind == "player" then
				local inv = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
				if inv then inv(s.l.leader) end
			else
				for _, it in ipairs(browse.personItems(s.l.leader, s.l)) do if it.key == "ask" then it.fn() return end end
				browse.openTell(s.l.leader, s.say)
			end
		end)
		card.whisper:SetScript("OnClick", function() local s = shown hide() if s then browse.openTell(s.l.leader, s.say) end end)
		card.more:SetScript("OnClick", function()
			local s = shown
			hide()
			if not s then return end
			if not win:IsShown() then win:Show() end
			browse.clearActivities()
			db().showKind = s.kind == "player" and "players" or "groups"
			for _, id in pairs(s.maps) do browse.pickActivity(id, true) end
			showPage("browse")
		end)
		card:SetScript("OnUpdate", function(self, el)
			if self:IsMouseOver() then return end
			self.left = (tonumber(self.left) or STAY) - el
			if self.left <= 0 then hide() end
		end)
		card:Hide()
	end
	local function show(s)
		if not card then build() end
		shown = s
		card.left = STAY
		if not (s.kind == "player" and W.setClassIcon(card.icon, s.l.class)) then
			card.icon:SetTexture(L.ICON)
			card.icon:SetTexCoord(0, 1, 0, 1)
		end
		card.title:SetText(s.title)
		card.text:SetText(s.text)
		card.main:SetText(s.kind == "player" and "Invite" or "Ask to join")
		card.more:SetShown(s.count > 1)
		card.more:SetText("See all " .. s.count)
		card:Show()
		W.fadeIn(card, 0.25)
		lastAt = GetTime()
	end

	local ROLE = { [1] = "a tank", [2] = "a healer", [4] = "damage" }
	local function has(bits, r) return bits % (r * 2) >= r end
	-- the role of ours this group is missing: its text, or nil when it has no place for us
	function browse.nearRole(l)
		local cls, lvl = select(2, UnitClass("player")), UnitLevel("player") or 0
		local mine = P.CLASS_ROLES[cls] or 7
		if type(l.spots) == "table" and #l.spots > 0 then
			local _, r = P.bestSpot(l.spots, cls, lvl, mine)
			if not r then return nil end
			return ROLE[r] or "one more"
		end
		local need = l.need or 0
		if need == 0 then return "more players" end
		for _, r in ipairs({ 2, 1, 4 }) do if has(need, r) and has(mine, r) then return ROLE[r] end end
	end
	local RANGED = { HUNTER = "ranged", MAGE = "ranged", WARLOCK = "ranged", ROGUE = "melee", WARRIOR = "melee" }
	-- what a listed player brings that our group needs: "a healer", "a ranged damage dealer"
	function browse.nearBrings(l)
		local want, can = L.mine and L.mine.need or 0, l.need or 0
		for _, r in ipairs({ 2, 1, 4 }) do
			if has(can, r) and (want == 0 or has(want, r)) then
				if r ~= 4 then return ROLE[r] end
				return RANGED[l.class or ""] and ("a " .. RANGED[l.class] .. " damage dealer") or "a damage dealer"
			end
		end
		return "a player"
	end
	local function each(fn)
		local done = {}
		for _, src in ipairs({ L.listings, L.nearby, L.remote or {} }) do
			for name, l in pairs(src) do
				local n = L.short(name)
				if not done[n] and not L.isMe(name) and not L.ignored(name) then done[n] = true fn(n, l) end
			end
		end
	end
	local function fresh(n, map) return not told[n .. map] or GetTime() - told[n .. map] > AGAIN end
	local function who(l) return W.classColor(l.class) .. L.short(l.leader) .. "|r" .. ((l.level or 0) > 0 and (" (" .. l.level .. ")") or "") end

	-- we're at a dungeon, on our own: the groups there that want us
	local function groups()
		local found, lvl = {}, UnitLevel("player") or 0
		each(function(n, l)
			if (l.size or 1) <= 1 or l.size >= 5 or l.cat == P.SUMMON_CAT or isBGQ(l.cat) then return end
			for map, id in pairs(mapsOf(l.acts)) do
				if here[map] and not snoozed[map] and A.fits(id, lvl) and fresh(n, map) then
					local role = browse.nearRole(l)
					local r = role and Q.pickedUp(id)
					if role and r ~= "checking" and not (type(r) == "table" and #r.missing > 0) then
						found[#found + 1] = { n = n, l = l, map = map, id = id, role = role }
					end
					return
				end
			end
		end)
		if #found == 0 then return end
		-- a group that says what it's missing first, then the fullest
		table.sort(found, function(a, b)
			local x, y = a.role ~= "more players", b.role ~= "more players"
			if x ~= y then return x end
			if a.l.size ~= b.l.size then return a.l.size > b.l.size end
			return a.n < b.n
		end)
		local f, maps, count = found[1], nil, 0
		maps = { [f.map] = f.id }
		for _, x in ipairs(found) do if x.map == f.map then told[x.n .. x.map] = GetTime() count = count + 1 end end
		show({ kind = "group", l = f.l, maps = maps, count = count, title = GOLD .. (A.name(f.id) or "?") .. "|r" .. GREY .. "  you're right by it|r",
			text = who(f.l) .. "'s group needs " .. f.role .. GREY .. "  " .. f.l.size .. "/5|r",
			say = ("Hi! I'm at %s, room for a level %d %s?"):format(A.name(f.id) or "the dungeon", lvl, UnitClass("player") or "player") })
	end
	-- we list a group: players who fit, at its dungeon or by us
	local function players()
		local maps, found = mapsOf(L.mine.acts), {}
		each(function(n, l)
			if (l.size or 1) > 1 or not browse.wantsUs(l) then return end
			local at = L.atDungeon[n]
			local map = at and time() - at.got < 300 and maps[at.map] and at.map or nil
			local close = seen[n] and GetTime() - seen[n] < SEEN
			if not (map or close) then return end
			map = map or next(maps) or 0
			if not snoozed[map] and fresh(n, map) then found[#found + 1] = { n = n, l = l, map = map, close = close } end
		end)
		if #found == 0 then return end
		table.sort(found, function(a, b) if a.close ~= b.close then return a.close and true or false end return a.n < b.n end)
		local f = found[1]
		for _, x in ipairs(found) do told[x.n .. x.map] = GetTime() end
		local brings = browse.nearBrings(f.l)
		local title = L.titleOf(L.mine)
		show({ kind = "player", l = f.l, maps = maps, count = #found, title = who(f.l),
			text = brings:gsub("^%l", string.upper) .. " for " .. title .. (f.close and ", right by you" or ", already at the entrance"),
			say = ("Hi! We need %s for %s and you're right there. Want to join?"):format((brings:gsub("^a player$", "one more")), title) })
	end

	-- listed on our own, at that dungeon's entrance: say so (and that we've left)
	local function tellOthers()
		local map = 0
		if L.mine and not grouped() then for m in pairs(mapsOf(L.mine.acts)) do if here[m] then map = m end end end
		local t = GetTime()
		if map == lastSaid and (map == 0 or t - lastSaidAt < 120) then return end
		lastSaid, lastSaidAt = map, t
		local msg = P.atDungeon(map)
		L.channel.tell(msg)
		-- leaders of groups for it whom the channel doesn't reach
		local n = 0
		for name, l in pairs(L.listings) do
			if n < 10 and L.mine and (l.size or 1) > 1 and matchesMine(l) and not L.channel.hears(name) then n = n + 1 L.send(name, msg, true) end
		end
	end
	L.onAtDungeon = function(sender, d)
		L.atDungeon[L.short(sender)] = d.map > 0 and { map = d.map, got = time() } or nil
	end

	function browse.nearTick()
		if IsInInstance and IsInInstance() then
			if shown then browse.nearHide() end
			return
		end
		browse.updateHere()
		if not on() then
			if shown then browse.nearHide() end
			-- (switched off while others think we're there: say we've left)
			if lastSaid ~= 0 then lastSaid = 0 L.channel.tell(P.atDungeon(0)) end
			return
		end
		tellOthers()
		if shown then
			-- they delisted, or we joined or listed something meanwhile
			local n, still = L.short(shown.l.leader), false
			each(function(x) if x == n then still = true end end)
			if not still or (shown.kind == "group" and (grouped() or L.mine)) or (shown.kind == "player" and not L.mine) then browse.nearHide() end
			return
		end
		if fighting() or GetTime() - lastAt < GAP then return end
		if L.mine then
			if iAmLeader() and not (OpenGroup_AutoInvite and OpenGroup_AutoInvite.on) then players() end
		elseif not grouped() and next(here) then groups() end
	end
	function browse.nearSeen(unit)
		if not (L.mine and UnitIsPlayer and UnitIsPlayer(unit)) then return end
		local name = L.unitName(unit)
		if name and not (canaccessvalue and not canaccessvalue(name)) then seen[L.short(name)] = GetTime() end
	end
	function browse.nearReset() for _, t in ipairs({ told, here, snoozed, seen, L.atDungeon }) do for k in pairs(t) do t[k] = nil end end lastAt, lastSaid, lastSaidAt = -1000, 0, -1000 if shown then browse.nearHide() end end
	local ev = CreateFrame("Frame")
	for _, e in ipairs({ "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED", "PLAYER_TARGET_CHANGED" }) do pcall(ev.RegisterEvent, ev, e) end
	ev:SetScript("OnEvent", function(_, e, unit) pcall(browse.nearSeen, e == "UPDATE_MOUSEOVER_UNIT" and "mouseover" or e == "PLAYER_TARGET_CHANGED" and "target" or unit) end)
	if C_Timer and C_Timer.NewTicker then
		C_Timer.NewTicker(3, function()
			local ok, err = pcall(browse.nearTick)
			if not ok then browse.nearError = err end
		end)
	end
end)()

local sideTabs = {}
sideTabs[1] = sideTab("browse", "Interface\\Icons\\INV_Misc_GroupLooking", "Browse groups")
sideTabs[2] = sideTab("list", "Interface\\Icons\\INV_Misc_GroupNeedMore", "List a group", sideTabs[1])
sideTabs[3] = sideTab("chat", "Interface\\Icons\\INV_Misc_Coin_02", "World chat", sideTabs[2])
sideTabs[4] = sideTab("find", "Interface\\Icons\\INV_Misc_Spyglass_03", "Find players", sideTabs[3])
sideTabs[5] = sideTab("whispers", "Interface\\Icons\\INV_Letter_15", "Whispers", sideTabs[4])
sideTabs[6] = sideTab("network", "Interface\\Icons\\INV_Misc_Gear_01", "Settings and network", sideTabs[5])
do
	-- unread whispers: a gold count on the tab
	local badge = sideTabs[5]:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	badge:SetPoint("BOTTOMRIGHT", -4, 4)
	whispers.badge = function() local n = L.whisperUnread() badge:SetText(n > 0 and ("|cffffd100" .. n .. "|r") or "") end
	whispers.badge()
end
browse.openWhisper = function(name)
	if not name then return end
	L.whisperLinks[L.short(name)] = true
	if not win:IsShown() then win:Show() end
	showPage("whispers")
	whispers.open(name)
end

local function refresh()
	if not win:IsShown() then return end
	local cur = db().tab or "browse"
	if pages[cur] and pages[cur].refresh then pages[cur].refresh() end
	if cur ~= "browse" then browse.refresh() end
end
L.onChange = refresh
browse.content:HookScript("OnShow", browse.refresh)

win:SetScript("OnShow", function()
	restoreSize()
	local pos = db().pos
	if type(pos) == "table" and tonumber(pos[1]) and tonumber(pos[2]) and pos[1] == pos[1] and pos[2] == pos[2]
		and math.abs(pos[1]) < 4000 and math.abs(pos[2]) < 4000 then
		win:ClearAllPoints()
		win:SetPoint("CENTER", UIParent, "CENTER", pos[1], pos[2])
	end
	A.load()
	showPage(pages[db().tab or ""] and db().tab or "browse")
	refresh()
end)
C_Timer.NewTicker(2, refresh)

OpenGroup_UI = { list = list, net = net, browse = browse, personItems = function(n, l) return browse.personItems(n, l) end, win = win, lastTab = sideTabs[6], find = finder, chat = chatPage, whisper = function(name) browse.openWhisper(name) end, showPage = showPage, qbar = qbar, toggle = function(tab)
	if win:IsShown() and (not tab or db().tab == tab) then win:Hide() return end
	if tab then db().tab = tab end
	win:Show()
	if tab then showPage(tab) end
end }

SLASH_OPENGROUP1 = "/og"
SLASH_OPENGROUP2 = "/opengroup"
SlashCmdList.OPENGROUP = function(msg)
	local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
	cmd = cmd:lower()
	if cmd == "post" or cmd == "list" then
		L.post(rest, "", 0)
	elseif cmd == "delist" then
		L.delist()
	elseif cmd == "bug" or cmd == "report" then
		L.showReport()
	elseif cmd == "who2" then
		-- debug: does one /who with two classes return both? (from this command's keypress)
		local q = 'c-"Warrior" c-"Mage" 58-60'
		L.print("/who " .. q .. " ...")
		local ok = L.scan.find(q, function(list, n)
			local seen = {}
			for _, info in ipairs(list or {}) do local c = info.classStr or info.filename or "?" seen[c] = (seen[c] or 0) + 1 end
			local parts = {}
			for c, k in pairs(seen) do parts[#parts + 1] = c .. " " .. k end
			L.print(("/who two classes: %d matched; came back: %s"):format(n or 0, #parts > 0 and table.concat(parts, ", ") or "nobody"))
		end)
		if not ok then L.print("a /who is already running, try again in a moment.") end
	elseif cmd == "chatlog" then
		-- debug, off by default: keep the last 300 LookingForGroup / Trade lines and what the parser
		-- made of them in SavedVariables (OpenGroupDB.chatlog), to tune it against real chat
		local Nb = OpenGroup_Nearby
		if rest == "on" then db().chatlog = { on = true, lines = (type(db().chatlog) == "table" and db().chatlog.lines) or {} } L.print("chat log on: the last 300 LFG/Trade lines are kept until /og chatlog off. /reload or log out to write them to disk.")
		elseif rest == "off" then if type(db().chatlog) == "table" then db().chatlog.on = false end L.print("chat log off (lines kept; /og chatlog clear removes them).")
		elseif rest == "clear" then db().chatlog = nil L.print("chat log cleared.")
		else
			local c = type(db().chatlog) == "table" and db().chatlog or {}
			local n, hit = 0, 0
			for _, e in ipairs(c.lines or {}) do n = n + 1 if e.got ~= "" then hit = hit + 1 end end
			L.print(("chat log %s: %d lines, %d parsed as a group or player. /og chatlog on | off | clear"):format(c.on and "on" or "off", n, hit))
		end
	elseif cmd == "ping" and rest ~= "" then
		L.ping(rest)
	elseif cmd == "auto" then
		if OpenGroup_AutoInvite then OpenGroup_AutoInvite.toggle() end
	elseif cmd == "compact" then
		db().compact = not db().compact
		L.print(db().compact and "compact rows on." or "compact rows off.")
		L.onChange()
	elseif cmd == "minimap" then
		if OpenGroup_Minimap then OpenGroup_Minimap.toggle() end
	elseif cmd == "art" then
		-- what a game window is drawn with, saved for matching its look: the Group Finder by
		-- default, or a window by name (/og art ProfessionsFrame)
		local root, rname
		local names = rest ~= "" and { rest } or { "LFGParentFrame", "PVEFrame", "GroupFinderFrame" }
		for _, n in ipairs(names) do
			local f = _G[n]
			if type(f) == "table" and f.IsShown and f:IsShown() then root, rname = f, n break end
		end
		if not root then
			L.print(rest ~= "" and ("no open window called " .. rest .. ". Open it first, then type /og art " .. rest .. " again.")
				or "open the game's Group Finder window first (its List page, the one with the role buttons), then type /og art again.")
			return
		end
		local ok, res = pcall(W.dumpArt, root, rname)
		if not ok then L.print("couldn't read the window: " .. tostring(res)) return end
		if rest ~= "" then
			db().artDumps = type(db().artDumps) == "table" and db().artDumps or {}
			db().artDumps[rname] = res
		else
			db().art = res
		end
		local n = 0 for _, it in ipairs(res.items) do if it.kind == "tex" then n = n + 1 end end
		L.print(("saved %d textures from %s. Type /reload to write them to disk."):format(n, rname))
	elseif cmd == "shard" then
		for _, line in ipairs(L.shardReport()) do L.print(line) end
	elseif cmd == "channel" then
		if rest == "on" or rest == "off" then
			db().channel = rest == "on"
			L.print("hidden channel " .. rest .. ".")
			return
		end
		L.print(L.channel.status())
		local lines = type(db().channelLog) == "table" and db().channelLog or {}
		for i = math.max(1, #lines - 11), #lines do L.print("  " .. lines[i]) end
	elseif cmd == "status" then
		local s = L.stats
		L.print(("%s, %d players known, %d groups, sent %d, refused %d (%s), received %d, bad %d%s"):format(
			OpenGroup_Nearby and OpenGroup_Nearby.serverName() or (L.CHAN .. " " .. L.shard()), L.count(L.peers), L.count(L.listings), s.sent, s.refused, tostring(L.lastRefusal or "-"),
			s.got, s.bad, L.lastError and (", last error: " .. tostring(L.lastError)) or ""))
		L.print(L.channel.status())
		local why = {}
		for k, v in pairs(L.probeWhy or {}) do why[#why + 1] = k .. " " .. v end
		table.sort(why)
		L.print(("hellos %d (%s); people around you waiting %d, asked this session %d"):format(s.probes or 0,
			#why > 0 and table.concat(why, ", ") or "none yet", #(L.nearQueue or {}), L.count(L.nearAsked or {})))
		local Nf = OpenGroup_Nearby
		if Nf and Nf.feed then
			local st = Nf.stats
			L.print(("World chat: %d lines kept; sent %d, received %d, passed on %d, left out by the budget %d, backlogs answered %d, repairs asked %d, resent after someone left %d; in Trade: %s; sharing LFG %s, Trade %s"):format(
				#Nf.feed, st.feedOut or 0, st.feedIn or 0, st.feedFwd or 0, st.feedDropped or 0, st.backlogs or 0, st.repairs or 0, st.failovers or 0,
				Nf.inTrade() and "yes" or "no", Nf.shareChat() and "on" or "off", Nf.shareTrade() and "on" or "off"))
		end
		local found = {}
		for _, n in ipairs({ "LFGParentFrame", "PVEFrame", "GroupFinderFrame", "LFGListingFrame" }) do if _G[n] then found[#found + 1] = n end end
		L.print("Group Finder tab on: " .. tostring(OpenGroup_GroupFinderTab and OpenGroup_GroupFinderTab.attach() and "yes" or "not yet") ..
			" (frames seen: " .. (#found > 0 and table.concat(found, ", ") or "none") .. ")")
		local Nb = OpenGroup_Nearby
		if Nb then
			L.print(("your server: %d from the Group Finder, %d from chat (%d chat posts read, %d searches, %d posted to LookingForGroup, channel %s)"):format(
				Nb.count("finder"), Nb.count("chat"), Nb.stats.chat, Nb.stats.searches, Nb.stats.posted, tostring(Nb.lfgChannel() or "not joined")))
			if Nb.blocked then L.print(("blocked by the game this session: %s (%d times)"):format(Nb.blocked, Nb.blockedCount or 1) .. (Nb.noSearch and " (Group Finder searches paused)" or "")) end
			local by = {}
			for shard, n in pairs(Nb.stats.remoteBy or {}) do by[#by + 1] = ("shard %d: %d"):format(shard, n) end
			table.sort(by)
			local tot, seen = Nb.stats.overlapTotal or 0, Nb.stats.overlapSeen or 0
			local ov = Nb.overlapText and Nb.overlapText()
			if ov then L.print("Group Finder matches yours: " .. ov) end
			L.print(("other servers' Group Finder: %d groups from here to share, %d sent so far; received %s%s"):format(
				Nb.stats.harvested or 0, Nb.stats.reported or 0, #by > 0 and table.concat(by, ", ") or "none yet",
				tot > 0 and ("; %d%% of received were already in your own results (%d of %d)"):format(math.floor(100 * seen / tot + 0.5), seen, tot) or ""))
			local cb2 = {}
			for shard, n in pairs(Nb.stats.chatBy or {}) do cb2[#cb2 + 1] = ("shard %d: %d"):format(shard, n) end
			table.sort(cb2)
			L.print(("other servers' LFG chat: sharing %s, %d posts sent so far; received %s"):format(
				Nb.shareChat() and "on" or "off", Nb.stats.chatShared or 0, #cb2 > 0 and table.concat(cb2, ", ") or "none yet"))
			if Nb.blockedFrom then
				L.print(("the search was %.2fs before the block, called from:"):format(Nb.blockedAfter or -1))
				for line in tostring(Nb.blockedFrom):gmatch("[^\n]+") do L.print("  " .. (line:gsub("Interface[/\\]AddOns[/\\]", ""))) end
			end
		end
		if IsInGroup and IsInGroup() then
			local gs = L.groupStats or {}
			L.print(("party: leader %s%s; party messages sent %d%s, received %d, ignored %d%s; %s"):format(
				tostring(L.groupLeader and L.groupLeader() or "?"), (UnitIsGroupLeader and UnitIsGroupLeader("player")) and " (you)" or "",
				gs.sent or 0, gs.lastSent and (" (last " .. gs.lastSent .. ")") or "", gs.got or 0, gs.ignored or 0,
				gs.lastIgnored and (" (last " .. gs.lastIgnored .. ")") or "",
				L.mine and ("you're listed for " .. L.titleOf(L.mine)) or L.groupListing and ("your group is listed by " .. L.groupListing.leader) or "not listed"))
		end
		local art = {}
		for _, c in ipairs(A.load()) do art[#art + 1] = c.name .. "=" .. tostring((W.bannerAtlas(c.name))) end
		L.print("activities: " .. (A.fallback and "built-in list (the game's not ready yet)" or "the game's list") .. "; banner art: " .. table.concat(art, ", "))
		local tiles = {}
		for _, k in ipairs({ "dungeon", "quest", "battle", "custom" }) do
			local f = W.tileArt(k)
			tiles[#tiles + 1] = k .. "=" .. (f and f:match("([^\\]+)$") or "banner")
		end
		L.print("tile pictures: " .. table.concat(tiles, ", "))
	else
		win:SetShown(not win:IsShown())
		-- (no search on opening: the game only allows them from a button, and never in combat)
	end
end
