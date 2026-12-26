local ADDON, ns = ...
local L = ns.L

----------------------------------------------------------------------
-- Client / API compatibility
----------------------------------------------------------------------
-- WoW Forever runs Classic content on the Midnight (12.x) client. It reports a
-- Classic WOW_PROJECT_ID but ships the modern addon API, so project id alone
-- can't identify it — the interface number can (Forever is the 160xx range).
local INTERFACE = select(4, GetBuildInfo()) or 0
local IS_FOREVER = INTERFACE >= 16000 and INTERFACE < 20000

-- Retail has none of the baked Classic tables: creature loot comes from the
-- WhatItDrops_Retail pack (TrinityCore TDB) and item names/quality from the client.
-- Forever reports a Classic project id, so it never matches this.
local IS_RETAIL = WOW_PROJECT_ID ~= nil and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE and not IS_FOREVER

-- Midnight hands addon-tainted code "secret" values for some unit info. A secret
-- can be stored and passed around, but string and ordering operations on one throw.
-- Older Classic clients have no secrets and no issecretvalue.
local issecret = _G.issecretvalue
local function IsSecret(v)
	return issecret ~= nil and issecret(v)
end

-- Midnight removed the loose item globals; everything lives under C_Item there.
-- The older Classic clients still have both, so prefer the namespaced form and
-- fall back for anything that predates it.
local GetItemInfo     = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
local getItemIcon     = (C_Item and C_Item.GetItemIconByID) or _G.GetItemIcon

-- Quest items that never resolved to an ID reach the renderer with a nil id. The
-- old GetItemIcon global tolerated that; C_Item.GetItemIconByID raises on it.
local function ItemIcon(id)
	if not id or not getItemIcon then return nil end
	return getItemIcon(id)
end

-- Pick the correct Wowhead database for whatever flavor we're running on,
-- so the same file produces the right link on Retail, TBC, Wrath, Era, etc.
-- Retail uses no branch prefix ("wowhead.com/npc="); Classic flavors use one.
local function DetectBranch()
	-- Wowhead keeps WoW Forever apart from Classic Era (it has its own /forever/ section), and the two
	-- databases differ, so the link must say which one it means.
	if IS_FOREVER then return "forever" end
	local p = WOW_PROJECT_ID
	if not p then return "" end -- very old client; assume mainline-style
	if p == WOW_PROJECT_MAINLINE then return "" end
	if p == WOW_PROJECT_CLASSIC then return "classic" end
	if WOW_PROJECT_BURNING_CRUSADE_CLASSIC and p == WOW_PROJECT_BURNING_CRUSADE_CLASSIC then return "tbc" end
	if WOW_PROJECT_WRATH_CLASSIC and p == WOW_PROJECT_WRATH_CLASSIC then return "wotlk" end
	if WOW_PROJECT_CATACLYSM_CLASSIC and p == WOW_PROJECT_CATACLYSM_CLASSIC then return "cata" end
	if WOW_PROJECT_MISTS_CLASSIC and p == WOW_PROJECT_MISTS_CLASSIC then return "mop-classic" end
	return "" -- unknown/new flavor: fall back to retail database
end

local WOWHEAD_BRANCH = DetectBranch()

local function BuildURL(npcID)
	local branch = WOWHEAD_BRANCH ~= "" and (WOWHEAD_BRANCH .. "/") or ""
	return ("https://www.wowhead.com/%snpc=%d#drops"):format(branch, npcID)
end

local function BuildItemURL(itemID)
	local branch = WOWHEAD_BRANCH ~= "" and (WOWHEAD_BRANCH .. "/") or ""
	return ("https://www.wowhead.com/%sitem=%d"):format(branch, itemID)
end

-- Pull the NPC ID out of a unit GUID.
-- Creature/Vehicle/Pet GUIDs look like: "Creature-0-1234-5-6789-NPCID-SPAWN"
--
-- Midnight can hand addon-tainted code a "secret" GUID, which strsplit refuses to
-- touch. WoW: Forever does that for every creature inside a dungeon or raid (its name
-- is secret there too), so the second return value says "secret" and the callers offer
-- the instance's creature list instead. Anywhere else it is unexpected: say so once.
local warnedSecret = false
local function GetNpcID(unit)
	local guid = UnitGUID(unit)
	if IsSecret(guid) then
		if IsInInstance and IsInInstance() then return nil, "secret" end
		if not warnedSecret then
			warnedSecret = true
			DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffWhatItDrops|r: " .. L["this client won't let addons read unit IDs, so loot lookup by target is unavailable. %s still works."]:format("|cffffd100/loot browse|r"))
		end
		return nil, "secret"
	end
	if not guid then return end
	local kind, _, _, _, _, npcID = strsplit("-", guid)
	if kind == "Creature" or kind == "Vehicle" or kind == "Pet" then
		return tonumber(npcID), kind
	end
	return nil, kind
end

local QUALITY_COLORS = _G.ITEM_QUALITY_COLORS

-- "|cffRRGGBB" for an item quality, or nil when the client can't say. Used to read
-- ITEM_QUALITY_COLORS[q].hex bare, which would have raised at render time on a
-- client that dropped the table; an uncoloured row is the harmless fallback.
local function QualityHex(q)
	local c = q and QUALITY_COLORS and QUALITY_COLORS[q]
	if not c then return nil end
	if c.hex then return c.hex end
	if c.r and c.g and c.b then
		return string.format("|cff%02x%02x%02x", c.r * 255 + 0.5, c.g * 255 + 0.5, c.b * 255 + 0.5)
	end
end

-- The same colour as r, g, b, or nil when the client can't say.
local function QualityRGB(q)
	local c = q and QUALITY_COLORS and QUALITY_COLORS[q]
	if c and c.r and c.g and c.b then return c.r, c.g, c.b end
end

-- Chat-link insertion and the dressing-room preview are loose globals on Classic;
-- Midnight has been folding that family into namespaces, so look for either home
-- at click time instead of assuming one.
local function InsertChatLink(link)
	local insert = (ChatFrameUtil and ChatFrameUtil.InsertLink) or _G.ChatEdit_InsertLink
	if insert then insert(link) end
end

local function PreviewItem(link)
	local dress = _G.DressUpItemLink or _G.DressUpLink
	if dress then dress(link) end
end
local FALLBACK_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

-- Names/quality are baked (WhatItDropsItems.lua); fall back to GetItemInfo when an
-- item/npc isn't in our tables (e.g. items not present in the CMaNGOS DB).
local Names = ns.Names

-- On a non-English client Names.Item gives the client's own spelling once it knows it
-- (nil on English clients and on Retail, where the table already holds client names).
local function ItemName(id)
	if not id then return nil end
	return Names.Item(id) or (WhatItDropsItemName and WhatItDropsItemName[id]) or GetItemInfo(id) or ("item:" .. id)
end
local function ItemQuality(id)
	if not id then return nil end
	local q = WhatItDropsItemQuality and WhatItDropsItemQuality[id]
	if q ~= nil then return q end
	return select(3, GetItemInfo(id))
end
-- The creature's name in the client's language when it can say (Names.Npc asks for it,
-- a few at a time); otherwise the bundled English name.
local function NpcName(id)
	return Names.Npc(id) or (WhatItDropsNpcName and WhatItDropsNpcName[id]) or (L["NPC %s"]:format(id))
end

-- Quest-class drops: the baked table on Classic; on Retail ask the client for the
-- item's class (12 = quest item).
local function IsQuestItem(id)
	if WhatItDropsQuestItem then return WhatItDropsQuestItem[id] end
	local instant = C_Item and C_Item.GetItemInfoInstant
	return instant and select(6, instant(id)) == 12
end

----------------------------------------------------------------------
-- Window
----------------------------------------------------------------------
local ROW_H, MAX_VIEW = 18, 216
local HEADER_H, FOOTER_H = 40, 100

-- Appearance settings (Settings > WhatItDrops > Appearance). Row height is read on
-- every redraw, so changing it applies live.
local ROW_SIZES = { compact = 16, normal = 18, roomy = 22 }
local ACCENTS = {
	gold   = { 1, 0.82, 0 },        -- the stock GameFontNormal gold
	blue   = { 0.29, 0.64, 1 },
	green  = { 0.37, 0.83, 0.37 },
	red    = { 0.91, 0.42, 0.42 },
	violet = { 0.75, 0.48, 1 },
}
WhatItDrops_Accents = ACCENTS
local function AccentRGB()
	local a = ACCENTS[WhatItDropsDB and WhatItDropsDB.accent or "gold"] or ACCENTS.gold
	return a[1], a[2], a[3]
end
local function ApplyRowHeight()
	ROW_H = ROW_SIZES[WhatItDropsDB and WhatItDropsDB.rowSize or "normal"] or 18
end
local function Opt(key)                -- an effect toggle; nil (not seeded yet) counts as on
	local v = WhatItDropsDB and WhatItDropsDB[key]
	return v ~= false
end
local fadeKey                          -- which list the rows last faded in for
-- Hard ceiling on rendered rows. The browser already caps its lists at 300; the
-- loot view had no cap, so a single malformed loot table (e.g. a corrupted
-- reference dump with thousands of 100% entries) could spawn thousands of frames
-- in one frame and freeze/crash the client. No real mob loot table is this long.
local MAX_ROWS = 300
local win, rows
-- Hide in combat. A fight closes the open windows (noted here, to bring them back when it ends);
-- one the player opens during the fight is theirs and is left alone, so it drops out of the note.
local fighting = false
local combatHidden                     -- { [frame] = true } for the windows the fight closed
local function CombatHides()
	return WhatItDropsDB and WhatItDropsDB.hideInCombat == true
		and (fighting or (InCombatLockdown and InCombatLockdown()) or false) or false
end
local function NoteShown(f) if combatHidden then combatHidden[f] = nil end end
local current = { id = nil, name = nil, items = nil }

-- Persist/restore window positions (absolute, UIParent-relative — survives drags
-- against any anchor and across sessions via SavedVariables).
local function SavePos(frame, key)
	local left, bottom = frame:GetLeft(), frame:GetBottom()
	if not left then return end
	WhatItDropsDB = WhatItDropsDB or {}
	WhatItDropsDB.pos = WhatItDropsDB.pos or {}
	WhatItDropsDB.pos[key] = { left, bottom }
end
local function RestorePos(frame, key)
	local s = WhatItDropsDB and WhatItDropsDB.pos and WhatItDropsDB.pos[key]
	if not s then return false end
	frame:ClearAllPoints()
	frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", s[1], s[2])
	return true
end

-- A small 16px icon button anchored to a frame's top-right (left of the close X).
local function HeaderIcon(parent, texture, tip, onClick, x)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(16, 16)
	b:SetPoint("TOPRIGHT", parent, "TOPRIGHT", x, -9)
	b:SetNormalTexture(texture)
	b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	b:SetScript("OnClick", onClick)
	b:SetScript("OnEnter", function(self) GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:SetText(tip); GameTooltip:Show() end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return b
end

local function GetWindow()
	if win then return win end

	local f = CreateFrame("Frame", "WhatItDropsFrame", UIParent, "BackdropTemplate")
	f:SetSize(340, 200)
	f:SetScale((WhatItDropsDB and WhatItDropsDB.uiScale) or 1)   -- before RestorePos: positions are in scaled units
	if not RestorePos(f, "loot") then f:SetPoint("CENTER") end
	-- One strata above the browser (DIALOG) so the item/loot window always sits on
	-- top of it -- clicking an NPC in the browser pops its loot table in front,
	-- never hidden behind the browser they launched it from.
	f:SetFrameStrata("FULLSCREEN_DIALOG")
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); SavePos(self, "loot") end)
	f:SetScript("OnHide", function(self) SavePos(self, "loot"); fadeKey = nil end)
	f:SetClampedToScreen(true)
	tinsert(UISpecialFrames, "WhatItDropsFrame") -- closes on Escape
	WhatItDrops_Skin.Frame(f)

	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 14, -12)
	title:SetPoint("TOPRIGHT", -76, -12)
	title:SetJustifyH("LEFT")
	title:SetTextColor(AccentRGB())
	f.title = title

	local source = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	source:SetPoint("TOPLEFT", 14, -26)
	source:SetPoint("TOPRIGHT", -14, -26)      -- long translations clip instead of running off the window
	source:SetJustifyH("LEFT")
	source:SetWordWrap(false)
	source:SetText("")
	f.source = source

	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2)
	WhatItDrops_Skin.Close(close)

	-- Header icon buttons (Settings, Item browser), to the left of the close X.
	HeaderIcon(f, "Interface\\Buttons\\UI-OptionsButton", _G.SETTINGS or "Settings",
		function() if WhatItDrops_OpenSettings then WhatItDrops_OpenSettings() end end, -34)
	HeaderIcon(f, "Interface\\Common\\UI-Searchbox-Icon", L["Item browser"],
		function() if WhatItDrops_OpenBrowser then WhatItDrops_OpenBrowser() end end, -56)

	-- Scrollable item list
	local scroll = CreateFrame("ScrollFrame", "WhatItDropsScroll", f, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 12, -HEADER_H)
	scroll:SetPoint("TOPRIGHT", -30, -HEADER_H)
	scroll:SetHeight(MAX_VIEW)
	local content = CreateFrame("Frame", nil, scroll)
	content:SetSize(296, 1)
	scroll:SetScrollChild(content)
	f.scroll, f.content = scroll, content
	WhatItDrops_Skin.Scroll(scroll)

	-- "No data" message (shown when the NPC isn't in our DB)
	local empty = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	empty:SetPoint("TOPLEFT", 16, -HEADER_H - 6)
	empty:SetPoint("TOPRIGHT", -16, -HEADER_H - 6)
	empty:SetJustifyH("LEFT")
	empty:SetText(L["No bundled loot for this NPC. Use the Wowhead link below."])
	empty:Hide()
	f.empty = empty

	-- Footer: two toggles (hide-junk, world-drops) + copyable Wowhead URL
	local check = CreateFrame("CheckButton", "WhatItDropsHideJunk", f, "UICheckButtonTemplate")
	check:SetSize(22, 22)
	check:SetPoint("BOTTOMLEFT", 10, 8)
	local checkLabel = check:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	checkLabel:SetPoint("LEFT", check, "RIGHT", 2, 0)
	checkLabel:SetText(L["Hide common loot"])
	check:SetScript("OnClick", function(self)
		WhatItDropsDB.hideJunk = self:GetChecked() and true or false
		WhatItDrops_Refresh()
	end)
	f.check = check
	WhatItDrops_Skin.CheckBox(check)

	local worldCheck = CreateFrame("CheckButton", "WhatItDropsWorldDrops", f, "UICheckButtonTemplate")
	worldCheck:SetSize(22, 22)
	worldCheck:SetPoint("BOTTOMLEFT", 10, 30)
	local worldLabel = worldCheck:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	worldLabel:SetPoint("LEFT", worldCheck, "RIGHT", 2, 0)
	worldLabel:SetText(L["Show world drops"])
	worldCheck:SetScript("OnClick", function(self)
		WhatItDropsDB.showWorldDrops = self:GetChecked() and true or false
		WhatItDrops_Refresh()
	end)
	f.worldCheck = worldCheck
	WhatItDrops_Skin.CheckBox(worldCheck)

	-- Right-hand column: what gathering the corpse gives, and hiding the quest items of quests already done.
	local function FooterCheck(name, key, label, tip, y)
		local c = CreateFrame("CheckButton", name, f, "UICheckButtonTemplate")
		c:SetSize(22, 22)
		c:SetPoint("BOTTOMLEFT", 176, y)
		local lbl = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		lbl:SetPoint("LEFT", c, "RIGHT", 2, 0)
		lbl:SetWidth(132)
		lbl:SetJustifyH("LEFT")
		lbl:SetWordWrap(false)
		lbl:SetText(label)
		c:SetScript("OnClick", function(self)
			WhatItDropsDB[key] = self:GetChecked() and true or false
			WhatItDrops_Refresh()
		end)
		c:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(tip, nil, nil, nil, nil, true)
			GameTooltip:Show()
		end)
		c:SetScript("OnLeave", function() GameTooltip:Hide() end)
		c.key = key
		WhatItDrops_Skin.CheckBox(c)
		return c
	end
	f.gatherCheck = FooterCheck("WhatItDropsShowGather", "showGather", L["Show skinning"],
		L["List what skinning (or herbalism or mining) the corpse gives, above its loot."], 30)
	f.questCheck = FooterCheck("WhatItDropsHideDoneQuests", "hideDoneQuests", L["Hide done quests"],
		L["Leave out quest items once every quest that needs them is done."], 52)

	-- Drop-chance filter: "Chance [min] - [max] %", the same limits as Settings > General > Loot lookup.
	-- Enter (or leaving the box) applies it; text that is not a number puts the saved value back.
	local filter = CreateFrame("Frame", nil, f)
	filter:SetSize(316, 22)
	filter:SetPoint("BOTTOMLEFT", 10, 52)
	local filterLabel = filter:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	filterLabel:SetPoint("LEFT", 4, 0)
	filterLabel:SetText(L["Chance"])
	local function ChanceBox(key, default, tip)
		local e = CreateFrame("EditBox", nil, filter, "InputBoxTemplate")
		e:SetSize(42, 18)
		e:SetAutoFocus(false)
		e:SetMaxLetters(6)
		e:SetFontObject(ChatFontNormal)
		e:SetJustifyH("CENTER")
		e.key, e.default = key, default
		local function commit(self)
			local text = (self:GetText() or ""):gsub(",", ".")     -- a decimal comma is fine too
			local v = tonumber(text)
			if v then WhatItDrops_SetChanceLimit(key, math.max(0, math.min(100, math.floor(v * 100 + 0.5) / 100))) end
			WhatItDrops_Refresh()                                 -- also rewrites both boxes from the saved values
		end
		e:SetScript("OnEnterPressed", function(self) commit(self); self:ClearFocus() end)
		e:SetScript("OnEditFocusLost", commit)
		e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
		e:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(tip, nil, nil, nil, nil, true)
			GameTooltip:Show()
		end)
		e:SetScript("OnLeave", function() GameTooltip:Hide() end)
		WhatItDrops_Skin.EditBox(e)
		return e
	end
	local minBox = ChanceBox("minPct", 0, L["Leave out drops whose chance is below this. 0 shows everything."])
	minBox:SetPoint("LEFT", filterLabel, "RIGHT", 10, 0)
	local dash = filter:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	dash:SetPoint("LEFT", minBox, "RIGHT", 4, 0)
	dash:SetText("-")
	local maxBox = ChanceBox("maxPct", 100, L["Leave out drops whose chance is above this. 100 shows everything."])
	maxBox:SetPoint("LEFT", dash, "RIGHT", 6, 0)
	local pctSign = filter:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	pctSign:SetPoint("LEFT", maxBox, "RIGHT", 4, 0)
	pctSign:SetText("%")
	f.filter, f.filterLabel, f.chanceMin, f.chanceMax = filter, filterLabel, minBox, maxBox

	local urlBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	urlBtn:SetSize(80, 20)
	urlBtn:SetPoint("BOTTOMRIGHT", -10, 8)
	urlBtn:SetText("Wowhead")
	urlBtn:SetScript("OnClick", function()
		if f.url:IsShown() then
			f.url:Hide()
		else
			f.url:Show(); f.url:SetFocus(); f.url:HighlightText()
		end
	end)
	WhatItDrops_Skin.Button(urlBtn)
	f.urlBtn = urlBtn

	local url = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
	url:SetPoint("BOTTOMLEFT", 12, 78)
	url:SetPoint("BOTTOMRIGHT", -12, 78)
	url:SetHeight(20)
	url:SetAutoFocus(false)
	url:SetFontObject(ChatFontNormal)
	url:SetScript("OnEscapePressed", function(self) self:Hide() end)
	url:SetScript("OnTextChanged", function(self)
		if current.id and self:GetText() ~= BuildURL(current.id) then
			self:SetText(BuildURL(current.id)); self:HighlightText()
		end
	end)
	url:Hide()
	f.url = url
	WhatItDrops_Skin.EditBox(url)

	-- Ctrl+C shortcut, while the mouse is over the window:
	--   1st press -> reveal & select the Wowhead URL (same as the button).
	--   2nd press -> the focused box copies it natively, then we close.
	-- The window takes keyboard input ONLY out of combat and while the pointer is over it, and
	-- lets every key through except that one Ctrl+C. A player caught this window holding the
	-- keyboard with keys not passing through in the middle of a fight (every key dead until the
	-- fight ended); neither the pass-through nor, it seems, the keyboard itself can be changed
	-- once the combat lockdown is on. So the keyboard is dropped as combat begins
	-- (PLAYER_REGEN_DISABLED, before the lockdown; DialogueUI does the same), and nothing about it
	-- is touched again until the fight is over. The Ctrl+C shortcut waits until then.
	f:EnableKeyboard(false)
	f.keyboardOn = false
	local function SetKeyboard(self, on)
		-- compare with the frame itself, not only our note of it, so a mismatch heals itself
		local enabled = self.IsKeyboardEnabled and self:IsKeyboardEnabled()
		if on == self.keyboardOn and (enabled == nil or enabled == on) then return end
		self.keyboardOn = on
		if on and not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end
		self:EnableKeyboard(on)
	end
	local kbWait = 0
	f:SetScript("OnUpdate", function(self, elapsed)
		kbWait = kbWait + (elapsed or 0)
		if kbWait < 0.1 then return end
		kbWait = 0
		if InCombatLockdown() then
			-- never on in a fight; and if anything switched it on behind our back, off it goes
			if self:IsKeyboardEnabled() then self.keyboardOn = false; self:EnableKeyboard(false) end
			return
		end
		SetKeyboard(self, self:IsMouseOver())
	end)
	f:HookScript("OnHide", function(self)
		SetKeyboard(self, false)
		if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end
	end)
	-- Combat about to start (this fires before the lockdown): let go of the keyboard and make
	-- sure keys pass. When it ends, pass-through is put right again in case anything was missed.
	f:RegisterEvent("PLAYER_REGEN_DISABLED")
	f:RegisterEvent("PLAYER_REGEN_ENABLED")
	f:HookScript("OnEvent", function(self, e)
		if e == "PLAYER_REGEN_DISABLED" then
			SetKeyboard(self, false)
			if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end
		elseif e == "PLAYER_REGEN_ENABLED" then
			self:SetPropagateKeyboardInput(true)
		end
	end)
	f:SetScript("OnKeyDown", function(self, key)
		-- in combat propagation is left as it is (it cannot be changed); the OnUpdate above
		-- switches the keyboard off if that ever means keys would be swallowed
		if InCombatLockdown() then return end
		if key == "C" and IsControlKeyDown() and (not url:IsShown() or not url:HasFocus()) then
			self:SetPropagateKeyboardInput(false) -- consume just this Ctrl+C
			url:Show(); url:SetFocus(); url:HighlightText()
			-- restore pass-through on the very next frame, so the "consume" state is sub-frame
			C_Timer.After(0, function()
				if not InCombatLockdown() then f:SetPropagateKeyboardInput(true) end
			end)
		else
			self:SetPropagateKeyboardInput(true)  -- let every other key through
		end
	end)
	-- Giving a frame an OnKeyDown script switches its keyboard ON by itself, with keys NOT passing
	-- through. That was the "every key dead in combat" bug: the window made (or first shown) during
	-- a fight sat there swallowing every key until the fight ended. Switch it straight back off;
	-- the OnUpdate above turns it on only when wanted, and never in combat.
	f:EnableKeyboard(false)
	f.keyboardOn = false
	f:HookScript("OnShow", function(self)
		if not self.keyboardOn and self:IsKeyboardEnabled() then self:EnableKeyboard(false) end
	end)
	-- Whenever the URL box closes (Escape or after a copy), restore pass-through as well.
	url:HookScript("OnHide", function()
		if not InCombatLockdown() then f:SetPropagateKeyboardInput(true) end
	end)
	url:SetScript("OnKeyDown", function(_, key)
		if key == "C" and IsControlKeyDown() then
			-- WoW performs the clipboard copy as part of this keypress; defer the
			-- close by one frame so the copy completes before the box disappears.
			C_Timer.After(0, function() f:Hide() end)
		end
	end)

	f:HookScript("OnShow", function(self) NoteShown(self); WhatItDrops_UpdateListeners() end)
	f:HookScript("OnHide", function() WhatItDrops_UpdateListeners() end)
	win, rows = f, {}
	return f
end

local function GetRow(i)
	if rows[i] then return rows[i] end
	local r = CreateFrame("Button", nil, win.content)
	r:SetSize(296, ROW_H)

	-- Drop-rate bar: sits behind everything else in the row, width = the drop chance.
	r.bar = r:CreateTexture(nil, "BACKGROUND")
	r.bar:SetPoint("TOPLEFT")
	r.bar:SetPoint("BOTTOMLEFT")
	r.bar:SetWidth(1)
	r.bar:Hide()

	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(16, 16)
	r.icon:SetPoint("LEFT", 1, 0)
	r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

	-- One-pixel quality-coloured frame around the icon.
	r.border = CreateFrame("Frame", nil, r, "BackdropTemplate")
	r.border:SetPoint("TOPLEFT", r.icon, "TOPLEFT", -1, 1)
	r.border:SetPoint("BOTTOMRIGHT", r.icon, "BOTTOMRIGHT", 1, -1)
	r.border:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
	r.border:Hide()

	r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
	r.name:SetJustifyH("LEFT")

	r.rate = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	r.rate:SetPoint("RIGHT", -2, 0)
	r.rate:SetJustifyH("RIGHT")

	-- Sparkle beside the rate for rare-or-better drops that are, well, rare.
	r.spark = r:CreateTexture(nil, "OVERLAY")
	r.spark:SetTexture("Interface\\Cooldown\\star4")
	r.spark:SetBlendMode("ADD")
	r.spark:SetSize(14, 14)
	r.spark:SetPoint("RIGHT", r.rate, "LEFT", -3, 0)
	r.spark:Hide()

	r.name:SetPoint("RIGHT", r.rate, "LEFT", -20, 0)   -- leave room for the sparkle

	local hl = r:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	hl:SetColorTexture(1, 1, 1, 0.12)

	r:SetScript("OnEnter", function(self)
		if not self.itemID then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetItemByID(self.itemID)
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r:SetScript("OnClick", function(self)
		if not self.itemID then return end
		local link = self.link or select(2, GetItemInfo(self.itemID))
		if IsModifiedClick("DRESSUP") then
			if link then PreviewItem(link) end          -- Ctrl-click: dressing-room preview
		elseif IsModifiedClick("CHATLINK") then
			if link then InsertChatLink(link) end      -- Shift-click: link in chat
		elseif WhatItDrops_ShowItemSources then
			WhatItDrops_ShowItemSources(self.itemID)        -- plain click: who drops this?
		end
	end)

	rows[i] = r
	return r
end

-- Portrait card beside the loot window: a 3D model of whatever the list is for.
-- Off by default; creatures load by NPC id, players by unit. Journal bosses have no
-- NPC id, so they get no card.
local function UpdateModelCard()
	local f = win
	if not f then return end
	local card = f.modelCard
	local want = WhatItDropsDB and WhatItDropsDB.fxModel and f:IsShown()
		and (current.id or (current.player and current.unit))
	if not want then
		if card then card:Hide(); card.key = nil end
		return
	end
	if not card then
		card = CreateFrame("Frame", nil, f, "BackdropTemplate")
		card:SetSize(110, 132)
		card:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
		card:SetBackdropColor(0.05, 0.05, 0.07, 0.9)
		card.model = CreateFrame("PlayerModel", nil, card)
		card.model:SetPoint("TOPLEFT", 2, -2)
		card.model:SetPoint("BOTTOMRIGHT", -2, 2)
		f.modelCard = card
	end
	card:SetBackdropBorderColor(AccentRGB())
	-- Beside the window, on whichever side has room.
	card:ClearAllPoints()
	local right = f:GetRight()
	if right and (right + 114) * f:GetEffectiveScale() > UIParent:GetRight() * UIParent:GetEffectiveScale() then
		card:SetPoint("TOPRIGHT", f, "TOPLEFT", -4, 0)
	else
		card:SetPoint("TOPLEFT", f, "TOPRIGHT", 4, 0)
	end
	local key
	if current.id then
		key = "n" .. current.id
	else
		key = IsSecret(current.inspectGUID) and ("p" .. GetTime()) or ("p" .. tostring(current.inspectGUID))
	end
	if card.key ~= key then
		card.key = key
		pcall(function()
			card.model:ClearModel()
			if current.id then card.model:SetCreature(current.id) else card.model:SetUnit(current.unit) end
		end)
	end
	card:Show()
end

-- Set one end of the drop-chance filter ("minPct" or "maxPct", percent) and keep the other end in
-- order, so the window can never be left empty by an impossible range.
function WhatItDrops_SetChanceLimit(which, v)
	if not WhatItDropsDB then return end
	if which == "minPct" then
		WhatItDropsDB.minPct = v
		if (WhatItDropsDB.maxPct or 100) < v then WhatItDropsDB.maxPct = v end
	else
		WhatItDropsDB.maxPct = v
		if (WhatItDropsDB.minPct or 0) > v then WhatItDropsDB.minPct = v end
	end
end

-- Re-render the current NPC's list (called on open, on toggle, and when
-- async item info arrives via GET_ITEM_INFO_RECEIVED).
function WhatItDrops_Render()
	if not win or not win:IsShown() then return end
	local items = current.items
	local hideJunk = WhatItDropsDB and WhatItDropsDB.hideJunk
	-- Drops outside [lo, hi] percent are left out of a creature's list (lists without chances, such
	-- as a player's gear, a quest's items or an Encounter Journal boss, are not touched).
	local lo = (WhatItDropsDB and WhatItDropsDB.minPct) or 0
	local hi = (WhatItDropsDB and WhatItDropsDB.maxPct) or 100

	-- Rows fade in once per list, not on every redraw (item data arriving, toggles).
	local nm = current.name
	if IsSecret(nm) then nm = nil end
	local key = tostring(current.id or nm or "?") .. (current.player and "p" or "n")
	local fadeNow = Opt("fxFade") and key ~= fadeKey
	fadeKey = key

	-- The junk/world-drop toggles and the Wowhead link only make sense for an NPC
	-- loot table; hide them for player-gear and quest-item views.
	local isNpc = current.id ~= nil
	local isLoot = isNpc or current.object ~= nil      -- a creature's or a chest's list: chances to filter
	if not items then
		for _, r in ipairs(rows) do r:Hide() end
		if win.filterNote then win.filterNote:Hide() end
		win.scroll:Hide(); win.check:Hide(); win.worldCheck:Hide(); win.urlBtn:Hide(); win.filter:Hide(); win.empty:Show()
		win.gatherCheck:Hide(); win.questCheck:Hide()
		win.content:SetHeight(1)
		win:SetHeight(HEADER_H + 44 + FOOTER_H)        -- room for a message that wraps to three lines
		UpdateModelCard()
		return
	end
	win.empty:Hide(); win.scroll:Show()
	win.check:SetShown(isLoot)
	win.worldCheck:SetShown(isNpc)
	win.urlBtn:SetShown(isNpc)
	win.filter:SetShown(isLoot)
	win.gatherCheck:SetShown(isNpc)
	win.questCheck:SetShown(isLoot)
	win.gatherCheck:SetChecked(Opt("showGather"))
	win.questCheck:SetChecked(WhatItDropsDB and WhatItDropsDB.hideDoneQuests or false)
	for _, box in ipairs({ win.chanceMin, win.chanceMax }) do
		if not box:HasFocus() then box:SetText(("%g"):format((WhatItDropsDB and WhatItDropsDB[box.key]) or box.default)) end
	end
	if lo > 0 or hi < 100 then win.filterLabel:SetTextColor(AccentRGB()) else win.filterLabel:SetTextColor(1, 1, 1) end

	local shown, waiting, filteredOut = 0, false, 0
	local pendingHeader            -- a section title waits until a row of its section is shown
	for _, entry in ipairs(items) do
		if shown >= MAX_ROWS then break end
		if entry.header then
			pendingHeader = entry.header
		else
		local itemID = entry.id
		-- Names/quality from baked tables, or from the entry itself (player gear).
		local quality = entry.quality or ItemQuality(itemID)
		local giName, giLink, icon
		if itemID then giName, giLink, _, _, _, _, _, _, _, icon = GetItemInfo(itemID) end
		-- The client's own name first, so item names follow the player's language; the baked
		-- name (English) is only the fallback while the client hasn't loaded the item yet.
		local name = entry.name or giName or ItemName(itemID)
		local link = entry.link or giLink
		-- Only wait on the async item cache for rows that actually have an ID to
		-- look up (quest items unresolved to an ID never resolve — don't churn).
		if itemID and not link then waiting = true end
		-- gathering lists are mostly white leathers: the common-loot filter leaves them alone
		local hidden = isLoot and hideJunk and quality and quality < 2 and not entry.gather
		-- (an unknown chance, 0, is never outside the range)
		if not hidden and isLoot and entry.pct and entry.pct > 0 and (entry.pct < lo or entry.pct > hi) then hidden = true end
		if hidden then filteredOut = filteredOut + 1 end
		if not hidden and pendingHeader then
			shown = shown + 1
			local h = GetRow(shown)
			h:SetHeight(ROW_H)
			h:SetPoint("TOPLEFT", 0, -(shown - 1) * ROW_H)
			h.itemID, h.link = nil, nil
			h.icon:Hide(); h.border:Hide(); h.bar:Hide(); h.spark:Hide()
			local ar, ag, ab = AccentRGB()
			h.name:SetText(("|cff%02x%02x%02x%s|r"):format(ar * 255, ag * 255, ab * 255, pendingHeader))
			h.rate:SetText("")
			if h.fadeAG then h.fadeAG:Stop() end
			h:SetAlpha(1)
			h:Show()
			pendingHeader = nil
		end
		if not hidden then
			shown = shown + 1
			local r = GetRow(shown)
			r:SetHeight(ROW_H)
			r:SetPoint("TOPLEFT", 0, -(shown - 1) * ROW_H)
			r.itemID, r.link = itemID, link
			r.icon:Show()
			r.icon:SetTexture(icon or ItemIcon(itemID) or FALLBACK_ICON)
			r.icon:SetSize(ROW_H - 2, ROW_H - 2)

			local qr, qg, qb = QualityRGB(quality)
			if Opt("fxBorders") and qr then
				r.border:SetBackdropBorderColor(qr, qg, qb, 1); r.border:Show()
			else
				r.border:Hide()
			end
			if Opt("fxBars") and entry.pct and entry.pct > 0 then
				r.bar:SetColorTexture(qr or 1, qg or 1, qb or 1, qr and 0.28 or 0.14)
				r.bar:SetWidth(math.max(2, 296 * math.min(entry.pct, 100) / 100))
				r.bar:Show()
			else
				r.bar:Hide()
			end
			if Opt("fxSparkle") and entry.pct and entry.pct > 0 and entry.pct < 2 and quality and quality >= 3 then
				r.spark:SetVertexColor(AccentRGB()); r.spark:Show()
			else
				r.spark:Hide()
			end
			local hex = QualityHex(quality)
			local lbl = name or ("item:" .. tostring(itemID))
			local text = (hex or "|cffffffff") .. lbl .. "|r"
			-- Quest-class drops get a yellow "!" marker so they stand out in the list.
			if itemID and IsQuestItem(itemID) then
				text = "|TInterface\\GossipFrame\\AvailableQuestIcon:14:14:0:0|t " .. text
			end
			r.name:SetText(text)
			r.rate:SetText(entry.rightText or (entry.pct and WhatItDrops_ChanceText(entry.pct, entry.early)) or "")
			r:Show()
			if fadeNow then
				if not r.fadeAG then
					local ag = r:CreateAnimationGroup()
					local a = ag:CreateAnimation("Alpha")
					a:SetFromAlpha(0); a:SetToAlpha(1); a:SetDuration(0.18)
					ag:SetScript("OnFinished", function() r:SetAlpha(1) end)
					r.fadeAG, r.fadeAnim = ag, a
				end
				r.fadeAG:Stop()
				r:SetAlpha(0)
				r.fadeAnim:SetStartDelay(math.min(shown, 14) * 0.025)
				r.fadeAG:Play()
			else
				if r.fadeAG then r.fadeAG:Stop() end
				r:SetAlpha(1)
			end
		end
		end
	end
	for i = shown + 1, #rows do rows[i]:Hide() end

	-- Nothing left to show only because of the filters: say so, rather than an unexplained blank list.
	local allHidden = shown == 0 and filteredOut > 0
	if allHidden then
		if not win.filterNote then
			win.filterNote = win:CreateFontString(nil, "OVERLAY", "GameFontDisable")
			win.filterNote:SetPoint("TOPLEFT", win.scroll, "TOPLEFT", 8, -8)
			win.filterNote:SetPoint("TOPRIGHT", win.scroll, "TOPRIGHT", -8, -8)
			win.filterNote:SetJustifyH("LEFT")
		end
		win.filterNote:SetText(L["Everything here is hidden by your filters."])
		win.filterNote:Show()
	elseif win.filterNote then
		win.filterNote:Hide()
	end

	win.content:SetHeight(math.max(shown * ROW_H, 1))
	local floorH = allHidden and ROW_H * 3 or ROW_H
	local viewH = math.min(shown * ROW_H, MAX_VIEW)
	win.scroll:SetHeight(math.max(viewH, floorH))
	win:SetHeight(HEADER_H + math.max(viewH, floorH) + FOOTER_H)

	-- If any item wasn't cached yet, the GET_ITEM_INFO_RECEIVED handler will
	-- re-render as the data streams in.
	current.waiting = waiting
	UpdateModelCard()
end

-- Continent / instance data is split into per-region LoadOnDemand addons that
-- all populate the global WhatItDropsFull. We load only the region you're in, the
-- first time you /fullloot there — so memory tracks where you actually play.
local PARTITIONS = IS_RETAIL and { "Retail" } or { "EasternKingdoms", "Kalimdor", "Outland", "Instances", "Misc" }
local CONTINENT  = { [0] = "EasternKingdoms", [1] = "Kalimdor", [530] = "Outland" }
local loadedPart = {}

local function LoadPartition(name)
	if loadedPart[name] then return end
	loadedPart[name] = true
	local load = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
	if load then load("WhatItDrops_" .. name) end
end

local function CurrentPartition()
	if IS_RETAIL then return "Retail" end
	local mapID = select(8, GetInstanceInfo())
	return CONTINENT[mapID] or "Instances"
end

-- Ensure the target's data is loaded: try the current region (+ Misc) first,
-- and only fall back to loading every partition if the NPC isn't found there.
local function EnsureFull(npcID)
	LoadPartition(CurrentPartition())
	if not IS_RETAIL then LoadPartition("Misc") end
	if WhatItDropsFull and WhatItDropsFull[npcID] then return true end
	for _, p in ipairs(PARTITIONS) do LoadPartition(p) end
	return WhatItDropsFull and WhatItDropsFull[npcID] ~= nil
end

-- Retail ships no item-name table, so the browser's search index is filled from the
-- client: every item in the Retail pack is asked for once, in small batches, and the
-- names land in WhatItDropsItemName as the client answers (GET_ITEM_INFO_RECEIVED).
local retailNamesStarted = false
local function RecordItemName(id)
	local name = id and GetItemInfo(id)
	if name then
		WhatItDropsItemName = WhatItDropsItemName or {}
		WhatItDropsItemName[id] = name
	end
end

local function StartRetailItemNames()
	if retailNamesStarted or not WhatItDropsFull then return end
	retailNamesStarted = true
	WhatItDrops_UpdateListeners()            -- the names arrive as item-data events
	local ids, seen = {}, {}
	for _, arr in pairs(WhatItDropsFull) do
		for k = 2, #arr, 2 do
			local id = arr[k]
			if not seen[id] then seen[id] = true; ids[#ids + 1] = id end
		end
	end
	local request = C_Item and C_Item.RequestLoadItemDataByID
	local nextIndex = 1
	local function pump()
		local last = math.min(nextIndex + 199, #ids)
		for j = nextIndex, last do
			RecordItemName(ids[j])
			if request and not (WhatItDropsItemName and WhatItDropsItemName[ids[j]]) then request(ids[j]) end
		end
		nextIndex = last + 1
		if nextIndex <= #ids then C_Timer.After(0.1, pump) end
	end
	pump()
end

-- Everything the retail browser and quest matcher need: the pack, then item names.
local function EnsureRetailData()
	if not IS_RETAIL then return end
	LoadPartition("Retail")
	StartRetailItemNames()
end

----------------------------------------------------------------------
-- Encounter Journal (Retail): current dungeon / raid boss loot
----------------------------------------------------------------------
-- The TDB has no loot for current instanced bosses; the game's own Encounter
-- Journal does -- but with no drop rates and no NPC ids. So an encounter is matched
-- to the targeted unit by name, preferring the instance you are standing in.
local ejNames, ejByMap, ejAll        -- lower(name) -> {rec}, mapID -> {rec} (journal order), {rec}
local ejSaved, ejRestoreToken        -- the Journal's own filter/difficulty while we borrow them
local ejQueued = false

local ejError                         -- why the index build failed, if it did

local EJ_REQUIRED = { "EJ_GetNumTiers", "EJ_SelectTier", "EJ_GetInstanceByIndex", "EJ_SelectInstance",
	"EJ_GetEncounterInfoByIndex", "EJ_SelectEncounter", "EJ_GetNumLoot" }

-- Which Journal calls this client doesn't have (empty = usable).
local function EJMissing()
	local missing = {}
	for _, name in ipairs(EJ_REQUIRED) do
		if not _G[name] then missing[#missing + 1] = name end
	end
	if not (C_EncounterJournal and C_EncounterJournal.GetLootInfoByIndex) then
		missing[#missing + 1] = "C_EncounterJournal.GetLootInfoByIndex"
	end
	return missing
end

local function EJAvailable()
	return IS_RETAIL and #EJMissing() == 0
end

local function BuildJournalIndex()
	if ejNames then return end
	ejNames, ejByMap, ejAll = {}, {}, {}
	if not EJAvailable() then return end
	local function add(key, rec)
		if type(key) ~= "string" or key == "" then return end
		key = key:lower()
		local l = ejNames[key]
		if not l then l = {}; ejNames[key] = l end
		for _, r in ipairs(l) do if r == rec then return end end
		l[#l + 1] = rec
	end
	local tier0 = EJ_GetCurrentTier and EJ_GetCurrentTier()
	for tier = 1, EJ_GetNumTiers() do
		EJ_SelectTier(tier)
		for _, isRaid in ipairs({ false, true }) do
			for i = 1, 300 do
				local instID, instName, _, _, _, _, _, _, _, _, mapID = EJ_GetInstanceByIndex(i, isRaid)
				if not instID then break end
				EJ_SelectInstance(instID)
				for e = 1, 40 do
					local name, _, encID = EJ_GetEncounterInfoByIndex(e)
					if not name or not encID then break end
					local rec = { name = name, enc = encID, inst = instID, instName = instName, map = mapID }
					ejAll[#ejAll + 1] = rec
					add(name, rec)
					if mapID then
						local m = ejByMap[mapID]
						if not m then m = {}; ejByMap[mapID] = m end
						m[#m + 1] = rec
					end
					if EJ_GetCreatureInfo then          -- multi-creature encounters
						for c = 1, 12 do
							local _, cname = EJ_GetCreatureInfo(c, encID)
							if not cname then break end
							add(cname, rec)
						end
					end
				end
			end
		end
	end
	if tier0 then EJ_SelectTier(tier0) end
end

local function EnsureJournalIndex()
	if ejNames then return end
	local ok, err = pcall(BuildJournalIndex)
	if not ok then
		ejNames, ejByMap, ejAll = ejNames or {}, ejByMap or {}, ejAll or {}
		ejError = tostring(err)
		DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffWhatItDrops|r: " .. L["Encounter Journal lookup failed: %s"]:format(ejError)
			.. "  " .. L["%s shows details."]:format("|cffffd100/loot journal|r"))
	end
end

-- /loot journal: say what the Journal source is doing, for when a boss goes missing.
function WhatItDrops_JournalStatus(query)
	local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffWhatItDrops|r " .. L["journal"] .. ": " .. msg) end
	if not IS_RETAIL then say(L["Retail only (this client uses the baked Classic data)."]) return end
	local missing = EJMissing()
	if #missing > 0 then say(L["unavailable -- this client lacks: %s"]:format(table.concat(missing, ", "))) return end
	EnsureJournalIndex()
	local maps = 0
	for _ in pairs(ejByMap or {}) do maps = maps + 1 end
	say(L["indexed %d encounters across %d instance maps; tiers reported: %s"]:format(
		#(ejAll or {}), maps, tostring(EJ_GetNumTiers())))
	if ejError then say(L["index build error: %s"]:format(ejError)) end
	local q = (query or ""):lower()
	if q ~= "" then
		local n = 0
		for _, rec in ipairs(ejAll or {}) do
			if rec.name:lower():find(q, 1, true) then
				n = n + 1
				if n <= 8 then say("  " .. L["match: %s (%s, instance %s, map %s)"]:format(rec.name, tostring(rec.instName), tostring(rec.inst), tostring(rec.map))) end
			end
		end
		say(L["%d encounter(s) match: %s"]:format(n, q))
	end
end

local function FindJournalEncounter(name)
	if not EJAvailable() or IsSecret(name) or type(name) ~= "string" then return nil end
	EnsureJournalIndex()
	local list = ejNames[name:lower()]
	if not list then return nil end
	local mapID = select(8, GetInstanceInfo())
	for _, rec in ipairs(list) do
		if rec.map == mapID then return rec end
	end
	return list[#list]                   -- newest tier last
end

-- Point the Journal at an encounter, borrowing its loot filter and difficulty.
-- They are put back a few seconds later so the real Journal UI is left as found.
local function JournalSelect(rec)
	if not ejSaved then
		ejSaved = {
			filter = { EJ_GetLootFilter and EJ_GetLootFilter() },
			difficulty = EJ_GetDifficulty and EJ_GetDifficulty(),
		}
	end
	if EJ_SetLootFilter then pcall(EJ_SetLootFilter, 0, 0) end        -- all classes/specs
	EJ_SelectInstance(rec.inst)
	local diff = select(3, GetInstanceInfo())
	if diff and diff > 0 and EJ_IsValidInstanceDifficulty and EJ_SetDifficulty
		and EJ_IsValidInstanceDifficulty(diff) then
		EJ_SetDifficulty(diff)
	end
	EJ_SelectEncounter(rec.enc)
	local token = {}
	ejRestoreToken = token
	C_Timer.After(3, function()
		if ejRestoreToken ~= token or not ejSaved then return end
		local s = ejSaved
		ejSaved = nil
		if s.filter[1] and EJ_SetLootFilter then pcall(EJ_SetLootFilter, s.filter[1], s.filter[2]) end
		if s.difficulty and EJ_SetDifficulty then pcall(EJ_SetDifficulty, s.difficulty) end
	end)
end

-- The selected encounter's loot as window entries (no rates, so a slot tag instead).
local function ReadJournalLoot()
	local items, seen = {}, {}
	for i = 1, (EJ_GetNumLoot() or 0) do
		local info = C_EncounterJournal.GetLootInfoByIndex(i)
		if info and info.itemID and not seen[info.itemID] then
			seen[info.itemID] = true
			local tag = info.displayAsExtremelyRare and L["extremely rare"]
				or info.displayAsVeryRare and L["very rare"] or info.slot
			items[#items + 1] = { id = info.itemID, rightText = (tag and tag ~= "") and ("|cff888888" .. tag .. "|r") or nil }
		end
	end
	return items
end

local ShowJournal                      -- defined with the window code below

-- WoW: Forever's newest bosses have few kills behind them. WhatItDropsEarly[npc] = { kills, item, ... }
-- names the items whose chance rests on only that many; a chance of 0 means the item drops but
-- nobody knows how often yet.
local function IsEarly(npcID, itemID)
	local e = WhatItDropsEarly and WhatItDropsEarly[npcID]
	if not e then return nil end
	for k = 2, #e do if e[k] == itemID then return true end end
	return nil
end
local function ChanceText(pct, early)
	if pct <= 0 then return "?" end
	if early then return (pct >= 1 and "~%.0f%%" or "~%.1f%%"):format(pct) end
	return (pct >= 1 and "%.1f%%" or "%.2f%%"):format(pct)
end
WhatItDrops_ChanceText = ChanceText                -- for the offline tests

-- Build the item list from the flat data: { {id=, pct=}, ... }, rate-sorted.
-- Flat layout: arr = { specificCount, id,pct, id,pct, ... } with mob-specific
-- drops first and the generic world-drop pool after; world drops are included
-- only when the toggle is on.
-- Has the player done every quest that needs this quest item? (Then the drop can be left out.)
-- Quests that can be repeated never count as done, so their items always stay.
local function QuestItemDone(id)
	local qs = WhatItDropsQuestFor and WhatItDropsQuestFor[id]
	local questDoneAPI = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or _G.IsQuestFlaggedCompleted
	if not qs or not questDoneAPI then return false end
	for _, q in ipairs(qs) do
		if not questDoneAPI(q) then return false end
	end
	return true
end
WhatItDrops_QuestItemDone = QuestItemDone          -- for the offline tests

-- What gathering the corpse gives, under a title saying which profession.
local GATHER_TITLE = { h = L["Herbalism"], m = L["Mining"], e = L["Engineering"] }
local function GatherRows(npcID, list)
	local t = WhatItDropsSkinOf and WhatItDropsSkinOf[npcID]
	local arr = t and WhatItDropsSkinTable and WhatItDropsSkinTable[t]
	if not arr then return end
	local kind = WhatItDropsSkinKind and WhatItDropsSkinKind[npcID]
	list[#list + 1] = { header = GATHER_TITLE[kind] or L["Skinning"] }
	local g = {}
	for k = 1, #arr - 1, 2 do g[#g + 1] = { id = arr[k], pct = arr[k + 1], gather = true } end
	table.sort(g, function(a, b) return a.pct > b.pct end)
	for _, e in ipairs(g) do list[#list + 1] = e end
end

-- Items only the other faction can use (its races only, or every quest that needs the item is the
-- other faction's): left out of loot lists while the option is on. The faction is asked once known.
local mySide
local function OtherFactionItem(id)
	if not Opt("hideOtherFaction") then return false end
	local side = WhatItDropsItemSide and WhatItDropsItemSide[id]
	if not side then return false end
	if not mySide then
		local f = UnitFactionGroup and UnitFactionGroup("player")
		mySide = (f == "Alliance" and "A") or (f == "Horde" and "H") or nil
		if not mySide then return false end
	end
	return side ~= mySide
end
WhatItDrops_OtherFactionItem = OtherFactionItem      -- for the offline tests

-- Drops a list leaves out whatever the creature or chest: done quests' items, the other faction's.
local function Skip(id, hideDone)
	return (hideDone and IsQuestItem(id) and QuestItemDone(id)) or OtherFactionItem(id)
end

local function BuildList(npcID)
	local arr = WhatItDropsFull and WhatItDropsFull[npcID]
	local list = {}
	-- Gathering goes first, under its own title; the loot then gets a title of its own so the two
	-- sections stay apart (a title is only drawn when a row of its section is shown).
	if Opt("showGather") then GatherRows(npcID, list) end
	local loot = {}
	if arr then
		local total = (#arr - 1) / 2
		local maxPairs = (WhatItDropsDB and WhatItDropsDB.showWorldDrops) and total or arr[1]
		local hideDone = WhatItDropsDB and WhatItDropsDB.hideDoneQuests
		for k = 0, maxPairs - 1 do
			local id = arr[2 + 2 * k]
			if not Skip(id, hideDone) then
				loot[#loot + 1] = { id = id, pct = arr[3 + 2 * k], early = IsEarly(npcID, id) }
			end
		end
		table.sort(loot, function(a, b) return a.pct > b.pct end)
	end
	if #list > 0 and #loot > 0 then list[#list + 1] = { header = L["Loot"] } end
	for _, e in ipairs(loot) do list[#list + 1] = e end
	return (#list > 0) and list or nil
end

-- Rebuild the current NPC's list (needed when a toggle changes *which* items are
-- included, e.g. world drops) and redraw. Global so the toggles/Settings can call it.
----------------------------------------------------------------------
-- Chests, herbs and ore veins
----------------------------------------------------------------------
-- The client says only which name the hovered object has, so containers are found by name
-- (WhatItDropsObjects.lua). The client's own spelling is looked up through WhatItDropsObjAlias.
-- A name whose objects give different loot in different places lists where each one spawns,
-- and the one nearest the player wins.
local function ObjectKey(name)
	if IsSecret(name) or type(name) ~= "string" or not WhatItDropsObject then return nil end
	if WhatItDropsObject[name] then return name end
	local en = WhatItDropsObjAlias and WhatItDropsObjAlias[name]
	if en and WhatItDropsObject[en] then return en end
end

-- Where the player stands, in the database's world coordinates, and on which map. UnitPosition
-- first; the map position turned into world coordinates when the client keeps that to itself.
local function Readable(...)
	for i = 1, select("#", ...) do
		local v = select(i, ...)
		if v == nil or IsSecret(v) then return false end
	end
	return true
end
local function PlayerWorldPos()
	if UnitPosition then
		local x, y, _, map = UnitPosition("player")
		if Readable(x, y) then return x, y, Readable(map) and map or nil end
	end
	local cmap = C_Map
	if cmap and cmap.GetBestMapForUnit and cmap.GetPlayerMapPosition and cmap.GetWorldPosFromMapPos then
		local ok, x, y, map = pcall(function()
			local ui = cmap.GetBestMapForUnit("player")
			local pos = ui and cmap.GetPlayerMapPosition(ui, "player")
			if not pos then return end
			local cont, world = cmap.GetWorldPosFromMapPos(ui, pos)
			if not world then return end
			local wx, wy = world:GetXY()
			return wx, wy, cont
		end)
		if ok and Readable(x, y) then return x, y, Readable(map) and map or nil end
	end
end

local function ObjectTable(key)
	local v = WhatItDropsObject[key]
	if type(v) ~= "table" then return v end
	local px, py, pmap = PlayerWorldPos()
	local map = pmap or select(8, GetInstanceInfo())
	local best, bestD, onMap
	for _, g in ipairs(v) do
		if g[2] == map then
			onMap = onMap or g[1]
			if px then
				for k = 3, #g - 1, 2 do
					local dx, dy = g[k] - px, g[k + 1] - py
					local d = dx * dx + dy * dy
					if not bestD or d < bestD then best, bestD = g[1], d end
				end
			end
		end
	end
	return best or onMap or v[1][1]            -- the places come most-spawned first
end

local function ObjectList(t)
	local arr = t and WhatItDropsObjLoot and WhatItDropsObjLoot[t]
	if not arr then return nil end
	local hideDone = WhatItDropsDB and WhatItDropsDB.hideDoneQuests
	local list = {}
	for k = 1, #arr - 1, 2 do                    -- already sorted by chance
		if not Skip(arr[k], hideDone) then list[#list + 1] = { id = arr[k], pct = arr[k + 1] } end
	end
	return list
end
WhatItDrops_ObjectList = function(name)          -- for the offline tests
	local key = ObjectKey(name)
	return key and ObjectList(ObjectTable(key))
end

local function ShowObject(key, shownName)
	local f = GetWindow()
	current.id, current.name, current.questKey = nil, shownName or key, nil
	current.player, current.unit, current.inspectGUID, current.journal = false, nil, nil, nil
	current.object, current.objectTable = key, ObjectTable(key)
	current.items = ObjectList(current.objectTable)
	f.source:SetText(L["Loot: drop chances (CMaNGOS database)"])
	f.check:SetChecked(WhatItDropsDB and WhatItDropsDB.hideJunk or false)
	f.title:SetText(shownName or key)
	f.empty:SetText(L["Nothing is listed for this object."])
	f.url:SetText("")
	f.url:Hide()
	f:Show()
	WhatItDrops_Render()
end

function WhatItDrops_Refresh()
	if current.id then
		current.items = BuildList(current.id)
	elseif current.object then
		current.items = ObjectList(current.objectTable)
	end
	WhatItDrops_Render()
end

-- What the hovered object gives, at the foot of its tooltip: the likeliest few, then how many more.
local TIP_ROWS = 8
local hovered                          -- { key =, name = } of the object whose tooltip was last filled
local function AddObjectLines(tooltip, name)
	if not Opt("objectTooltip") then return false end
	local key = ObjectKey(name)
	if not key then return false end
	hovered = { key = key, name = name }
	if CombatHides() then return false end     -- no lines in a fight; the keybind still opens it
	local list = ObjectList(ObjectTable(key))
	if not list or #list == 0 then return false end
	local ar, ag, ab = AccentRGB()
	tooltip:AddLine("WhatItDrops", ar, ag, ab)
	local shown = 0
	for _, e in ipairs(list) do
		if shown >= TIP_ROWS then break end
		shown = shown + 1
		local r, g, b = QualityRGB(ItemQuality(e.id))
		local icon = ItemIcon(e.id) or FALLBACK_ICON
		tooltip:AddDoubleLine(("|T%s:14:14|t %s"):format(icon, ItemName(e.id)),
			ChanceText(e.pct), r or 1, g or 1, b or 1, 1, 1, 1)
	end
	if #list > shown then
		local bind = GetBindingKey and GetBindingKey("WHATITDROPS_FULLLOOKUP")
		local more = bind and L["+%d more: %s lists them all"]:format(#list - shown, (GetBindingText and GetBindingText(bind)) or bind)
			or L["+%d more"]:format(#list - shown)
		tooltip:AddLine(more, 0.6, 0.6, 0.6)
	end
	return true
end
WhatItDrops_AddObjectLines = AddObjectLines      -- for the offline tests

-- Is the tooltip still showing the object we filled it for? (Then the loot key opens its list.)
local function HoveredObject()
	if not hovered or not GameTooltip:IsShown() then return nil end
	local text = GameTooltipTextLeft1 and GameTooltipTextLeft1:GetText()
	if IsSecret(text) or text ~= hovered.name then return nil end
	return hovered
end

local function PublicTable(v)
	return type(v) == "table" and not IsSecret(v) and not (_G.issecrettable and _G.issecrettable(v))
end

-- Clients that build tooltips from data (Forever, Retail) say when an object's tooltip is built;
-- the older Classic ones only draw it, so there the tooltip is watched while it is up (one string
-- compare a frame; the work runs only when a new name shows).
local function HookObjectTooltips()
	if not GameTooltip then return end
	GameTooltip:HookScript("OnHide", function() hovered = nil end)
	local T = _G.TooltipDataProcessor
	if type(GameTooltip.GetPrimaryTooltipData) == "function" and T and T.AddTooltipPostCall
		and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Object then
		local filled = false
		GameTooltip:HookScript("OnTooltipCleared", function() filled = false end)
		T.AddTooltipPostCall(Enum.TooltipDataType.Object, function(tooltip, data)
			if tooltip ~= GameTooltip or filled or not WhatItDropsObject then return end
			if tooltip.IsForbidden and tooltip:IsForbidden() then return end
			if not PublicTable(data) or not PublicTable(data.lines) or not PublicTable(data.lines[1]) then return end
			local primary = tooltip:GetPrimaryTooltipData()
			if not PublicTable(primary) or primary ~= data then return end    -- an appended block, not the object
			if AddObjectLines(tooltip, data.lines[1].leftText) then filled = true end
			-- Blizzard shows the tooltip again after the post-calls, which sizes it to the new lines.
		end)
		return
	end
	local lastName, lastCount
	GameTooltip:HookScript("OnHide", function() lastName = nil end)
	GameTooltip:HookScript("OnUpdate", function(self)
		if not WhatItDropsObject then return end
		local text = GameTooltipTextLeft1 and GameTooltipTextLeft1:GetText()
		if text == nil or IsSecret(text) then return end
		local n = self:NumLines()
		if text == lastName and n >= lastCount then return end      -- nothing new (or our lines are still there)
		lastName, lastCount = text, n
		if self:GetUnit() or self:GetItem() or self:GetSpell() then return end   -- a creature's, an item's, a spell's
		if AddObjectLines(self, text) then
			self:Show()                                  -- resize to the new lines
			lastCount = self:NumLines()
		end
	end)
end

local function ShowNPC(npcID, npcName)
	-- Current instanced bosses live in the Encounter Journal. Inside the matching
	-- instance the Journal wins; elsewhere the TDB does, unless it has nothing.
	if IS_RETAIL then
		local rec = FindJournalEncounter(npcName)
		if rec and (rec.map == select(8, GetInstanceInfo()) or not (WhatItDropsFull and WhatItDropsFull[npcID])) then
			return ShowJournal(rec)
		end
	end
	local f = GetWindow()
	current.id, current.name, current.questKey = npcID, npcName, nil
	current.player, current.unit, current.inspectGUID = false, nil, nil
	current.object = nil
	current.items = BuildList(npcID)
	local measured = WhatItDropsMeasured and WhatItDropsMeasured[npcID]
	local early = WhatItDropsEarly and WhatItDropsEarly[npcID]
	if measured then
		f.source:SetText(L["Loot: measured on WoW: Forever over %d kills (Drop Tables)"]:format(measured))
	elseif early and early[1] > 0 then
		f.source:SetText(L["Loot: ~ marks early WoW: Forever numbers (%d kills)"]:format(early[1]))
	elseif early then
		f.source:SetText(L["Loot: chances not known yet"])
	else
		f.source:SetText(L["Loot: drop chances (CMaNGOS database)"])
	end
	f.title:SetText((npcName or L["NPC"]) .. "  |cff888888(" .. npcID .. ")|r")
	f.empty:SetText(L["No bundled loot for this NPC. Use the Wowhead link below."])
	f.check:SetChecked(WhatItDropsDB and WhatItDropsDB.hideJunk or false)
	f.worldCheck:SetChecked(WhatItDropsDB and WhatItDropsDB.showWorldDrops or false)
	f.url:SetText(BuildURL(npcID))
	f.url:Hide()
	f:Show()
	WhatItDrops_Render()
end

ShowJournal = function(rec)
	local f = GetWindow()
	current.id, current.name, current.questKey = nil, rec.name, nil
	current.player, current.unit, current.inspectGUID = false, nil, nil
	current.object = nil
	current.journal = rec
	JournalSelect(rec)
	local items = ReadJournalLoot()
	current.items, current.journalItems = items, items
	f.source:SetText(L["Loot: Encounter Journal (no drop rates)"])
	f.title:SetText(rec.name .. "  |cff888888(" .. (rec.instName or "") .. ")|r")
	f.empty:SetText(L["The Encounter Journal lists no loot for this boss."])
	f.url:SetText("")
	f.url:Hide()
	f:Show()
	WhatItDrops_Render()
end

-- Equipped-gear slots (id, label), in a sensible visual order.
-- Slot names are the client's own words (HEADSLOT and friends), so they match the game's
-- character sheet in every language; the English text is only a fallback.
local GEAR_SLOTS = {
	{ 1, _G.HEADSLOT or "Head" }, { 2, _G.NECKSLOT or "Neck" }, { 3, _G.SHOULDERSLOT or "Shoulder" },
	{ 15, _G.BACKSLOT or "Back" }, { 5, _G.CHESTSLOT or "Chest" },
	{ 9, _G.WRISTSLOT or "Wrist" }, { 10, _G.HANDSSLOT or "Hands" }, { 6, _G.WAISTSLOT or "Waist" },
	{ 7, _G.LEGSSLOT or "Legs" }, { 8, _G.FEETSLOT or "Feet" },
	{ 11, _G.FINGER0SLOT or "Finger" }, { 12, _G.FINGER1SLOT or "Finger" },
	{ 13, _G.TRINKET0SLOT or "Trinket" }, { 14, _G.TRINKET1SLOT or "Trinket" },
	{ 16, _G.MAINHANDSLOT or "Main Hand" }, { 17, _G.SECONDARYHANDSLOT or "Off Hand" },
	{ 18, _G.RANGEDSLOT or "Ranged" },
}

local function CollectGear(unit)
	local list = {}
	for _, slot in ipairs(GEAR_SLOTS) do
		-- Right after an inspect the client knows *which* item is worn before it has
		-- the item's data, so the link can still be nil while the id is already known.
		-- Fall back to the id (and ask for the data) rather than dropping the slot.
		local link = GetInventoryItemLink(unit, slot[1])
		local itemID = link and tonumber(link:match("item:(%d+)"))
			or (GetInventoryItemID and GetInventoryItemID(unit, slot[1]))
		if itemID then
			if not link and C_Item and C_Item.RequestLoadItemDataByID then
				C_Item.RequestLoadItemDataByID(itemID)
			end
			local name, _, quality = GetItemInfo(link or itemID)
			list[#list + 1] = {
				id = itemID, link = link, rightText = slot[2],
				name = name or (link and link:match("%[(.-)%]")), quality = quality,
			}
		end
	end
	return (#list > 0) and list or nil
end

-- Re-read the gear of the player currently shown. Inspect data and the data of each
-- worn item arrive at different moments, so this runs on INSPECT_READY, on item info
-- arriving, and on a short timer after the request -- whichever lands the last piece.
local function RefreshGear()
	if not (current.player and current.unit and win and win:IsShown()) then return end
	if not UnitExists(current.unit) then return end
	local guid = UnitGUID(current.unit)
	if not IsSecret(guid) and not IsSecret(current.inspectGUID) and guid ~= current.inspectGUID then
		return                                  -- target changed since; not this player any more
	end
	current.items = CollectGear(current.unit)
	WhatItDrops_Render()
end

-- Open the window populated with a player's equipped gear. For other players we
-- request an inspect and refresh when the data arrives (INSPECT_READY).
local function ShowPlayer(unit)
	local f = GetWindow()
	current.id, current.name, current.questKey = nil, UnitName(unit), nil
	current.player, current.unit, current.inspectGUID = true, unit, UnitGUID(unit)
	current.object = nil
	current.items = CollectGear(unit)
	f.source:SetText(L["Equipped gear"] .. "  |cff888888(" .. L["click = source, Ctrl-click = preview"] .. ")|r")
	f.title:SetText((current.name or L["Player"]) .. "  |cff888888(" .. L["gear"] .. ")|r")
	f.empty:SetText(L["No visible gear yet — get within inspect range, then reopen."])
	f.url:Hide()
	f:Show()
	WhatItDrops_Render()
	if not UnitIsUnit(unit, "player") and CanInspect and CanInspect(unit) and NotifyInspect then
		NotifyInspect(unit)
		for _, delay in ipairs({ 0.5, 1.5, 3 }) do C_Timer.After(delay, RefreshGear) end
	end
end

----------------------------------------------------------------------
-- Quest required items
----------------------------------------------------------------------
-- The quest-log API only exposes objective *names* ("Wolf Pelt: 3/8"), not item
-- IDs, so we resolve names back to IDs through the baked item table. That lets a
-- quest item show its icon/quality and, on click, jump to "who drops this".
-- (First match wins; quest objective names are essentially always unique.)
local itemNameIndex
local function ItemIDByName(name)
	if not name or name == "" then return nil end
	-- A non-English client writes the objective in its own language, which the English
	-- table below can't match: look it up among the client's names first. Falls through
	-- to the English table (a quest log in English, or names not learned yet).
	local found = Names.QuestItemByName(name)
	if found then return found end
	EnsureRetailData()
	-- Retail names stream in from the client, so an index built once would stay
	-- permanently incomplete; rebuild it each time there.
	if not itemNameIndex or IS_RETAIL then
		itemNameIndex = {}
		if WhatItDropsItemName then
			for id, nm in pairs(WhatItDropsItemName) do
				local key = nm:lower()
				if not itemNameIndex[key] then itemNameIndex[key] = id end
			end
		end
	end
	return itemNameIndex[name:lower()]
end

-- Strip the progress counter off an objective line, leaving just the item name.
-- The classic quest log writes "Wolf Pelt: 3/8"; the modern one writes "3/8 Wolf
-- Pelt". Anything that matches neither is kept whole and looked up as-is.
local function ObjectiveName(text)
	if not text or text == "" then return text end
	return text:match("^(.-):%s*%d+%s*/%s*%d+%s*$")
		or text:match("^%s*%d+%s*/%s*%d+%s+(.+)$")
		or text
end

-- Which quest log we're reading. The classic clients select by log index and read
-- objectives off the leader board; Midnight / WoW Forever select by questID and
-- read them from C_QuestLog + GetQuestObjectiveInfo. Prefer the legacy API when
-- it's there: on a client that has both, GetQuestLogSelection is what actually
-- tracks the classic QuestLogFrame's highlighted row.
local LEGACY_QUESTLOG = (GetQuestLogSelection and GetNumQuestLeaderBoards
	and GetQuestLogLeaderBoard) and true or false
local MODERN_QUESTLOG = (not LEGACY_QUESTLOG) and C_QuestLog and C_QuestLog.GetSelectedQuest
	and C_QuestLog.GetNumQuestObjectives and GetQuestObjectiveInfo and true or false

-- The currently selected quest. Returns an opaque handle for CollectQuestItems
-- (a questID on modern clients, a log index on the legacy ones), plus the title
-- and whether the selection is a zone header rather than a quest.
local function SelectedQuestInfo()
	if MODERN_QUESTLOG then
		local questID = C_QuestLog.GetSelectedQuest()
		if not questID or questID == 0 then return nil, nil, nil end
		local title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questID)
		if not title and C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetInfo then
			local idx = C_QuestLog.GetLogIndexForQuestID(questID)
			local info = idx and C_QuestLog.GetInfo(idx)
			title = info and info.title
		end
		return questID, title, false -- a header can never be the selected questID
	end

	local idx = (GetQuestLogSelection and GetQuestLogSelection()) or 0
	if not idx or idx <= 0 then return nil, nil, nil end
	if C_QuestLog and C_QuestLog.GetInfo then
		local info = C_QuestLog.GetInfo(idx)
		if info then return idx, info.title, info.isHeader end
	end
	local title, _, _, isHeader = GetQuestLogTitle(idx)
	return idx, title, isHeader
end

-- Read the "collect N of item X" objectives off the selected quest.
local function CollectQuestItems(questKey)
	local list = {}

	if MODERN_QUESTLOG then
		local n = C_QuestLog.GetNumQuestObjectives(questKey) or 0
		for i = 1, n do
			local text, objType, _, fulfilled, required = GetQuestObjectiveInfo(questKey, i, false)
			if objType == "item" and text then
				local name = ObjectiveName(text)
				-- fulfilled/required are authoritative here, so build the counter from
				-- them instead of re-parsing whatever the localised text looks like.
				local progress
				if required and required > 0 then progress = (fulfilled or 0) .. "/" .. required end
				list[#list + 1] = { id = ItemIDByName(name), name = name, rightText = progress }
			end
		end
		return (#list > 0) and list or nil
	end

	if SelectQuestLogEntry then SelectQuestLogEntry(questKey) end
	local n = (GetNumQuestLeaderBoards and GetNumQuestLeaderBoards()) or 0
	for i = 1, n do
		local text, objType = GetQuestLogLeaderBoard(i)
		if objType == "item" and text then
			local name = ObjectiveName(text)
			local progress = text:match("(%d+%s*/%s*%d+)")
			progress = progress and progress:gsub("%s+", "")
			list[#list + 1] = { id = ItemIDByName(name), name = name, rightText = progress }
		end
	end
	return (#list > 0) and list or nil
end

-- Open the loot window populated with the selected quest's required items.
function WhatItDrops_ShowQuest()
	local f = GetWindow()
	local idx, title, isHeader = SelectedQuestInfo()
	current.id, current.name = nil, title
	current.player, current.unit, current.inspectGUID = false, nil, nil
	current.object = nil
	current.items = (idx and not isHeader) and CollectQuestItems(idx) or nil
	current.questKey = (idx and not isHeader) and idx or nil     -- lets the view fill in as item names arrive
	f.source:SetText(L["Items this quest needs"] .. "  |cff888888(" .. L["click = who drops it"] .. ")|r")
	f.title:SetText((title or L["Quest"]) .. "  |cff888888(" .. L["quest"] .. ")|r")
	if not idx or isHeader then
		f.empty:SetText(L["Select a quest in the log, then click again."])
	else
		f.empty:SetText(L["This quest needs no gathered items."])
	end
	f.url:Hide()
	f:Show()
	WhatItDrops_Render()
end

-- The Loot Needed button comes in two styles, a text button and a round one (a gold ring, a dark
-- disc and a little chest, like a minimap button); one of them is shown, the settings choose.
local questButtons = {}     -- style -> frame

local function QuestStyle()
	return (WhatItDropsDB and WhatItDropsDB.questButtonStyle == "round") and "round" or "text"
end

-- Where a button sits: the spot the player dragged it to (relative to its host's top-left corner),
-- otherwise beside the host's own buttons.
local function PlaceQuestButton(b)
	local host = b:GetParent()
	b:ClearAllPoints()
	local pos = WhatItDropsDB and WhatItDropsDB.questButtonPos
	if pos and pos[1] and pos[2] then
		b:SetPoint("TOPLEFT", host, "TOPLEFT", pos[1], pos[2])
	else
		b:SetPoint(b.anchorPoint, b.anchor, b.relPoint, b.ox, b.oy)
	end
end

-- Above whatever else the host holds. A button made after the host's own can still end up under
-- them (and unclickable) when those carry a higher frame level, so go well past it.
local function RaiseQuestButton(b)
	local host = b:GetParent()
	b:SetFrameStrata(host:GetFrameStrata())
	b:SetFrameLevel(host:GetFrameLevel() + 50)
end

-- Show, hide or move the button from the settings (and after a profile import).
function WhatItDrops_UpdateQuestButton()
	local on = not WhatItDropsDB or WhatItDropsDB.questButton ~= false
	local style = QuestStyle()
	for key, b in pairs(questButtons) do
		b:SetShown(on and key == style)
		RaiseQuestButton(b)
		PlaceQuestButton(b)
	end
end

-- A round button that looks like a stock WoW minimap button: Blizzard's gold ring and dark disc,
-- our chest in the middle, a round glow on hover. Sizes follow the standard 31-pixel button.
local function MakeRoundQuestButton(host, size)
	local s = size / 31
	local b = CreateFrame("Button", "WhatItDropsQuestLogRoundButton", host)
	b:SetSize(size, size)
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	b.bg:SetSize(20 * s, 20 * s)
	b.bg:SetPoint("TOPLEFT", 7 * s, -5 * s)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetTexture("Interface\\AddOns\\WhatItDrops\\Chest.tga")
	b.icon:SetSize(17 * s, 17 * s)
	local x, y = 7 * s + 1.5 * s, -5 * s - 1.5 * s
	b.icon:SetPoint("TOPLEFT", x, y)
	b.border = b:CreateTexture(nil, "OVERLAY")
	b.border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	b.border:SetSize(53 * s, 53 * s)
	b.border:SetPoint("TOPLEFT")
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	b:SetScript("OnMouseDown", function(self) self.icon:SetPoint("TOPLEFT", x + s, y - s) end)
	b:SetScript("OnMouseUp", function(self) self.icon:SetPoint("TOPLEFT", x, y) end)
	return b
end

-- The behaviour both styles share: open the quest view, say what it does, and move with Shift-drag
-- (a plain click must stay a click); where it lands is remembered.
local function WireQuestButton(b)
	b:SetScript("OnClick", WhatItDrops_ShowQuest)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(L["WhatItDrops: show the items this quest needs and where they drop."], nil, nil, nil, nil, true)
		GameTooltip:AddLine(L["Shift-drag the button to move it."], 0.6, 0.6, 0.6, true)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetMovable(true)
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnDragStart", function(self)
		if IsShiftKeyDown() then self.dragging = true; self:StartMoving() end
	end)
	b:SetScript("OnDragStop", function(self)
		if not self.dragging then return end
		self.dragging = false
		self:StopMovingOrSizing()
		local h = self:GetParent()
		local left, top, hleft, htop = self:GetLeft(), self:GetTop(), h:GetLeft(), h:GetTop()
		if left and top and hleft and htop then
			WhatItDropsDB.questButtonPos = { left - hleft, top - htop }
		end
		WhatItDrops_UpdateQuestButton()       -- both styles follow the new spot
	end)
end

-- Add a button to Blizzard's quest log that opens the required-items view for the
-- selected quest. Created once, after login, and only if the quest log exists.
--
-- The classic clients have a standalone QuestLogFrame; Midnight / WoW Forever put
-- the log in the world map as QuestMapFrame, where the details pane is what has
-- room for an extra button. If neither is recognised we skip the button entirely --
-- /loot quest still reaches the same view. It can be switched off in the settings,
-- made round, and Shift-dragged elsewhere when it lands in the way of the log or another addon.
local function CreateQuestLogButton()
	local host, anchor, anchorPoint, relPoint, ox, oy

	if QuestLogFrame then
		host = QuestLogFrame
		anchor = _G.QuestLogFrameAbandonButton or _G.QuestFrameAbandonButton
		anchorPoint, relPoint, ox, oy = "LEFT", "RIGHT", 4, 0
		if not anchor then
			anchor, anchorPoint, relPoint, ox, oy = QuestLogFrame, "BOTTOMLEFT", "BOTTOMLEFT", 90, 86
		end
	elseif QuestMapFrame and QuestMapFrame.DetailsFrame then
		host = QuestMapFrame.DetailsFrame
		anchor = host.AbandonButton or host.BackButton or host
		if anchor == host then
			anchorPoint, relPoint, ox, oy = "BOTTOMLEFT", "BOTTOMLEFT", 6, 6
		else
			anchorPoint, relPoint, ox, oy = "LEFT", "RIGHT", 4, 0
		end
	end

	if not host or host.WhatItDropsButton then return end

	local text = CreateFrame("Button", "WhatItDropsQuestLogButton", host, "UIPanelButtonTemplate")
	text:SetSize(110, 22)
	text:SetScript("OnShow", function(self)      -- a longer translation widens the button instead of clipping
		local fs = self:GetFontString()
		if fs then self:SetWidth(math.max(110, fs:GetStringWidth() + 24)) end
		RaiseQuestButton(self)
	end)
	text:SetText(L["Loot Needed"])
	if WhatItDrops_Skin and WhatItDrops_Skin.Button then WhatItDrops_Skin.Button(text) end

	local round = MakeRoundQuestButton(host, 28)
	round:SetScript("OnShow", RaiseQuestButton)

	for key, b in pairs({ text = text, round = round }) do
		b.anchor, b.anchorPoint, b.relPoint, b.ox, b.oy = anchor, anchorPoint, relPoint, ox, oy
		WireQuestButton(b)
		questButtons[key] = b
	end
	host.WhatItDropsButton = text
	WhatItDrops_UpdateQuestButton()
end

----------------------------------------------------------------------
-- Minimap button via LibDBIcon-1.0 (so minimap-button collectors manage it).
-- Left-click reloads the UI; right-click does a loot lookup. LibDBIcon stores
-- its position/hidden state in WhatItDropsDB.minimap.
----------------------------------------------------------------------
local LDBIcon
function WhatItDrops_UpdateMinimapButton()   -- show/hide from settings
	if not LDBIcon or not LDBIcon:IsRegistered("WhatItDrops") then return end
	if WhatItDropsDB.minimap and WhatItDropsDB.minimap.hide then
		LDBIcon:Hide("WhatItDrops")
	else
		LDBIcon:Show("WhatItDrops")
	end
	-- Also put it back at its saved angle (a profile import can change it).
	if LDBIcon.Refresh then pcall(LDBIcon.Refresh, LDBIcon, "WhatItDrops", WhatItDropsDB.minimap) end
end

local function CreateMinimapButton()
	local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
	LDBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
	if not LDB or not LDBIcon then return end          -- libs missing: skip silently
	WhatItDropsDB.minimap = WhatItDropsDB.minimap or {}

	if not LDBIcon:IsRegistered("WhatItDrops") then
		local obj = LDB:GetDataObjectByName("WhatItDrops") or LDB:NewDataObject("WhatItDrops", {
			type = "launcher",
			icon = "Interface\\Icons\\INV_Misc_Bag_10",
			label = "WhatItDrops",
			OnClick = function(_, button)
				if button == "RightButton" then
					if WhatItDrops_DoBinding then WhatItDrops_DoBinding() end  -- loot lookup
				else
					ReloadUI()                                           -- reload UI
				end
			end,
			OnTooltipShow = function(tt)
				tt:AddLine("WhatItDrops")
				tt:AddLine(L["Left-click: reload UI"], 1, 1, 1)
				tt:AddLine(L["Right-click: loot lookup"], 1, 1, 1)
			end,
		})
		LDBIcon:Register("WhatItDrops", obj, WhatItDropsDB.minimap)
	end
	WhatItDrops_UpdateMinimapButton()
end

----------------------------------------------------------------------
-- Item browser: search items by name, see which NPCs drop them
----------------------------------------------------------------------
local bWin, bRows = nil, {}
local bState, bSelItem, bResults = "items", nil, nil
local bContext                      -- when set, a custom title for the items list (e.g. "Bosses — …")
local bNote                         -- and, when set, what the status line says instead of the count
local bQuery                        -- the text last searched, so the list can be redone as names arrive
local reverseIndex                  -- itemID -> { {npc=, pct=}, ... }, built lazily
local RenderBrowser, DoBrowserSearch

-- Reverse index needs every region's data, so building it loads all partitions.
-- Only triggered when you click an item in the browser, then cached.
local function BuildReverse()
	if reverseIndex then return end
	for _, p in ipairs(PARTITIONS) do LoadPartition(p) end
	EnsureRetailData()
	reverseIndex = {}
	for npc, arr in pairs(WhatItDropsFull or {}) do
		local total = (#arr - 1) / 2
		for k = 0, total - 1 do
			local id = arr[2 + 2 * k]
			local t = reverseIndex[id]; if not t then t = {}; reverseIndex[id] = t end
			t[#t + 1] = { npc = npc, pct = arr[3 + 2 * k], early = IsEarly(npc, id) }
		end
	end
end

local function GetBRow(i)
	if bRows[i] then return bRows[i] end
	local r = CreateFrame("Button", nil, bWin.content)
	r:SetSize(318, ROW_H)
	r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(16, 16); r.icon:SetPoint("LEFT", 0, 0); r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); r.name:SetPoint("LEFT", r.icon, "RIGHT", 5, 0); r.name:SetJustifyH("LEFT")
	r.right = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); r.right:SetPoint("RIGHT", 0, 0)
	r.name:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
	local hl = r:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.12)
	r:SetScript("OnClick", function(self)
		if self.itemID and (IsModifiedClick("DRESSUP") or IsModifiedClick("CHATLINK")) then
			local link = select(2, GetItemInfo(self.itemID))
			if link and IsModifiedClick("DRESSUP") then PreviewItem(link)
			elseif link then InsertChatLink(link) end
		elseif self.onClick then
			self.onClick()
		end
	end)
	r:SetScript("OnEnter", function(self) if self.itemID then GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetItemByID(self.itemID); GameTooltip:Show() end end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	bRows[i] = r
	return r
end

RenderBrowser = function()
	local f = bWin
	if not f or not f:IsShown() then return end
	f.back:SetShown(bState == "npcs")
	f.hint:Hide(); f.url:Hide()
	local list = {}
	if bState == "items" then
		local res = bResults or {}
		f.title:SetText(bContext or L["WhatItDrops — Browser"])
		if bContext then
			f.status:SetText(bNote or L["Bosses: %d"]:format(#res))
		else
			local text = L["Results: %d"]:format(#res)
			-- While the client's item names are still being collected, say how far along that is.
			local have, total, done = Names.Progress()
			if not Names.english and not done and total > 0 then
				text = text .. "  |cff888888" .. L["Item names: %d of %d"]:format(have, total) .. "|r"
			end
			f.status:SetText(text)
		end
		for i = 1, math.min(#res, 300) do list[i] = res[i] end
	else
		f.title:SetText(L["Dropped by: %s"]:format(ItemName(bSelItem)))
		local src = (reverseIndex and reverseIndex[bSelItem]) or {}
		for i = 1, #src do list[i] = src[i] end
		table.sort(list, function(a, b) return a.pct > b.pct end)
		f.status:SetText(L["Creatures: %d"]:format(#list))
		while #list > 300 do list[#list] = nil end
		-- No mob drops it in our data — point to Wowhead instead.
		if #list == 0 then
			for _, r in ipairs(bRows) do r:Hide() end
			f.hint:SetText(L["Not a mob drop in our data (crafted, quest, vendor, or event). Open on Wowhead — click the link, then Ctrl+C to copy:"])
			f.hint:Show()
			local u = BuildItemURL(bSelItem)
			-- Not focused: a focused box takes every key (movement, action bars) until Escape,
			-- which reads as "all input stopped". Clicking it focuses and selects it.
			f.url.expected = u; f.url:SetText(u); f.url:Show()
			f.content:SetHeight(1)
			return
		end
	end
	local shown = 0
	for i, e in ipairs(list) do
		shown = i
		local r = GetBRow(i)
		r:SetHeight(ROW_H)
		r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
		if bState == "items" and e.kind == "npc" then
			r.itemID = nil
			r.icon:SetTexture(FALLBACK_ICON)
			r.name:SetText("|cffffd100" .. e.name .. "|r  |cff888888(" .. e.id .. ")|r")
			r.right:SetText("|cff888888" .. L["target"] .. "|r")
			r.onClick = function() EnsureFull(e.id); ShowNPC(e.id, e.name) end
		elseif bState == "items" and e.kind == "boss" then
			r.itemID = nil
			r.icon:SetTexture(FALLBACK_ICON)
			r.name:SetText("|cffffd100" .. e.name .. "|r")
			r.right:SetText("|cff888888" .. L["journal"] .. "|r")
			r.onClick = function() ShowJournal(e.rec) end
		elseif bState == "items" then
			r.itemID = e.id
			local hex = QualityHex(ItemQuality(e.id))
			r.icon:SetTexture(ItemIcon(e.id) or FALLBACK_ICON)
			r.name:SetText((hex or "|cffffffff") .. e.name .. "|r")
			r.right:SetText("")
			r.onClick = function() bSelItem = e.id; bState = "npcs"; BuildReverse(); RenderBrowser() end
		else
			r.itemID = nil
			r.icon:SetTexture(FALLBACK_ICON)
			r.name:SetText(NpcName(e.npc) .. "  |cff888888(" .. e.npc .. ")|r")
			r.right:SetText(ChanceText(e.pct, e.early))
			r.onClick = function() ShowNPC(e.npc, NpcName(e.npc)) end
		end
		r:Show()
	end
	for i = shown + 1, #bRows do bRows[i]:Hide() end
	f.content:SetHeight(math.max(shown * ROW_H, 1))
end

DoBrowserSearch = function(query)
	bState, bSelItem, bContext, bNote = "items", nil, nil, nil
	bQuery = query
	-- Names.Fold lowers non-ASCII letters too (string.lower leaves "Ä" and "Д" alone).
	local fold = Names.english and string.lower or Names.Fold      -- English clients keep the plain lower()
	local q = fold((((query or ""):gsub("^%s+", "")):gsub("%s+$", "")))
	local res = {}
	EnsureRetailData()
	if #q >= 2 then
		-- Non-English client: start collecting the client's item names (once, a few per
		-- tick). What has arrived so far is searched now; the list refreshes as more comes in.
		if not Names.english then Names.StartItemIndex() end
		-- Targets (NPCs) first, then item drops; each sorted by name.
		local npcs, items = {}, {}
		local seenNpc, seenItem = {}, {}
		if not Names.english then
			for _, m in ipairs(Names.MatchNpcs(q)) do
				seenNpc[m.id] = true
				npcs[#npcs + 1] = { kind = "npc", id = m.id, name = m.name }
			end
		end
		if WhatItDropsNpcName then
			for id, nm in pairs(WhatItDropsNpcName) do
				if not seenNpc[id] and fold(nm):find(q, 1, true) then
					npcs[#npcs + 1] = { kind = "npc", id = id, name = Names.NpcCached(id) or nm }
				end
			end
		end
		-- Retail: current dungeon/raid bosses from the Encounter Journal.
		if EJAvailable() then
			EnsureJournalIndex()
			for _, rec in ipairs(ejAll or {}) do
				if fold(rec.name):find(q, 1, true) then
					npcs[#npcs + 1] = { kind = "boss", name = rec.name .. "  (" .. (rec.instName or "?") .. ")", rec = rec }
				end
			end
		end
		table.sort(npcs, function(a, b) return a.name < b.name end)
		if not Names.english then
			for _, m in ipairs(Names.MatchItems(q)) do
				seenItem[m.id] = true
				items[#items + 1] = { kind = "item", id = m.id, name = m.name }
			end
		end
		if WhatItDropsItemName then
			for id, nm in pairs(WhatItDropsItemName) do
				if not seenItem[id] and fold(nm):find(q, 1, true) then
					-- an English match still shows the client's spelling once it is known
					items[#items + 1] = { kind = "item", id = id, name = Names.ItemCached(id) or nm }
				end
			end
		end
		table.sort(items, function(a, b) return a.name < b.name end)
		for i = 1, math.min(#npcs, 150) do res[#res + 1] = npcs[i] end
		for i = 1, math.min(#items, 150) do res[#res + 1] = items[i] end
	end
	bResults = res
	RenderBrowser()
end

local function GetBrowser()
	if bWin then return bWin end
	local f = CreateFrame("Frame", "WhatItDropsBrowserFrame", UIParent, "BackdropTemplate")
	f:SetSize(360, 440); f:SetFrameStrata("DIALOG")
	f:SetScale((WhatItDropsDB and WhatItDropsDB.uiScale) or 1)   -- before any position is applied
	f:SetPoint("CENTER", 90, 0)
	f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); SavePos(self, "browser") end)
	f:SetScript("OnHide", function(self) SavePos(self, "browser") end)
	f:SetClampedToScreen(true)
	tinsert(UISpecialFrames, "WhatItDropsBrowserFrame") -- closes on Escape
	WhatItDrops_Skin.Frame(f)
	-- kept clear of the settings and close buttons (right) and centred, on one line: a long title is cut short
	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	title:SetPoint("TOPLEFT", 60, -12); title:SetPoint("TOPRIGHT", -60, -12)
	title:SetJustifyH("CENTER"); title:SetWordWrap(false)
	f.title = title
	title:SetTextColor(AccentRGB())
	local close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 2, 2)
	WhatItDrops_Skin.Close(close)
	HeaderIcon(f, "Interface\\Buttons\\UI-OptionsButton", _G.SETTINGS or "Settings",
		function() if WhatItDrops_OpenSettings then WhatItDrops_OpenSettings() end end, -34)

	local sb = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
	sb:SetSize(228, 22); sb:SetPoint("TOPLEFT", 16, -34); sb:SetAutoFocus(false); sb:SetFontObject(ChatFontNormal)
	sb:SetScript("OnEnterPressed", function(self) DoBrowserSearch(self:GetText()); self:ClearFocus() end)
	sb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	f.search = sb
	WhatItDrops_Skin.EditBox(sb)
	local go = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	go:SetSize(62, 22); go:SetPoint("LEFT", sb, "RIGHT", 6, 0); go:SetText(_G.SEARCH or "Search")
	go:SetScript("OnClick", function() DoBrowserSearch(sb:GetText()) end)
	WhatItDrops_Skin.Button(go)

	local back = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	back:SetSize(54, 20); back:SetPoint("TOPLEFT", 14, -60); back:SetText(L["< Back"])
	do local fs = back:GetFontString(); if fs then back:SetWidth(math.max(54, fs:GetStringWidth() + 20)) end end
	back:SetScript("OnClick", function() bState = "items"; RenderBrowser() end); back:Hide(); f.back = back
	WhatItDrops_Skin.Button(back)
	local status = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"); status:SetPoint("TOPRIGHT", -16, -64); f.status = status
	status:SetWidth(328); status:SetJustifyH("RIGHT"); status:SetWordWrap(false)

	local scroll = CreateFrame("ScrollFrame", "WhatItDropsBrowserScroll", f, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 12, -84); scroll:SetPoint("BOTTOMRIGHT", -30, 14)
	local content = CreateFrame("Frame", nil, scroll); content:SetSize(318, 1); scroll:SetScrollChild(content)
	f.scroll, f.content = scroll, content
	WhatItDrops_Skin.Scroll(scroll)

	-- Hint + copyable Wowhead link, shown when an item has no mob source in our data.
	local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	hint:SetPoint("TOPLEFT", 16, -90); hint:SetPoint("TOPRIGHT", -16, -90)
	hint:SetJustifyH("LEFT"); hint:Hide(); f.hint = hint
	local url = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
	url:SetPoint("TOPLEFT", 18, -140); url:SetPoint("TOPRIGHT", -18, -140); url:SetHeight(20)
	url:SetAutoFocus(false); url:SetFontObject(ChatFontNormal)
	url:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	url:SetScript("OnTextChanged", function(self)
		if self.expected and self:GetText() ~= self.expected then self:SetText(self.expected); self:HighlightText() end
	end)
	url:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
	url:Hide(); WhatItDrops_Skin.EditBox(url); f.url = url

	f:HookScript("OnShow", function(self) NoteShown(self); WhatItDrops_UpdateListeners() end)
	f:HookScript("OnHide", function() WhatItDrops_UpdateListeners() end)
	bWin = f
	return f
end

function WhatItDrops_OpenBrowser(text)
	local f = GetBrowser()
	bState, bSelItem, bContext, bNote = "items", nil, nil, nil
	-- Use the remembered position if the user has placed it before; otherwise
	-- dock next to the loot window (flipping left near the screen edge), or centre.
	if not RestorePos(f, "browser") then
		f:ClearAllPoints()
		if win and win:IsShown() then
			local side = (win:GetRight() or 0) + f:GetWidth() + 8 > UIParent:GetWidth() and "left" or "right"
			if side == "left" then
				f:SetPoint("TOPRIGHT", win, "TOPLEFT", -8, 0)
			else
				f:SetPoint("TOPLEFT", win, "TOPRIGHT", 8, 0)
			end
		else
			f:SetPoint("CENTER", 90, 0)
		end
	end
	f:Show()
	f.openedByKey = nil          -- the key handlers set it again when they were the opener
	if text and text ~= "" then
		f.search:SetText(text); DoBrowserSearch(text)
	elseif WhatItDropsDB and WhatItDropsDB.clearSearchOnOpen then
		f.search:SetText(""); bResults = nil; RenderBrowser()   -- start fresh each open
	else
		RenderBrowser()
	end
	-- Deliberately do NOT auto-focus the search box: a focused EditBox swallows all
	-- keypresses, so it would block action-bar keybinds (you couldn't cast) until you
	-- clicked away or pressed Escape. The user clicks the box when they want to type.
end

-- Open the browser straight to "who drops this item" (used by clicking a row).
function WhatItDrops_ShowItemSources(itemID)
	if not itemID then return end
	WhatItDrops_OpenBrowser()       -- position + show the browser
	bSelItem, bState = itemID, "npcs"
	BuildReverse()
	RenderBrowser()
	if bWin then bWin.search:ClearFocus() end
end

-- If the player is inside a 5-man or raid we have boss data for, open the browser
-- listing that instance's bosses (each click -> that boss's loot). Returns true if
-- it showed something, so callers can fall back to a normal browser open otherwise.
-- With `all`, every creature of the instance follows the bosses: WoW: Forever hides
-- which creature is targeted inside instances, so the player picks it from the list.
function WhatItDrops_ShowInstanceBosses(all)
	if not IsInInstance or not GetInstanceInfo then return false end
	local inside = IsInInstance()
	if not inside then return false end
	local instName, instType, _, _, _, _, _, mapID = GetInstanceInfo()
	-- Only dungeons/raids have a boss roster; skip battlegrounds/arenas.
	if instType ~= "party" and instType ~= "raid" then return false end
	local ids = mapID and WhatItDropsInstanceBoss and WhatItDropsInstanceBoss[mapID]
	local journal
	if IS_RETAIL and mapID and EJAvailable() then
		EnsureJournalIndex()
		journal = ejByMap[mapID]
	end
	local others = all and mapID and WhatItDropsInstanceNpc and WhatItDropsInstanceNpc[mapID]
	if (not ids or #ids == 0) and (not journal or #journal == 0) and (not others or #others == 0) then return false end

	WhatItDrops_OpenBrowser()       -- position + show the browser (clears bContext)
	local res = {}
	if journal and #journal > 0 then
		-- Retail: the Journal's own roster, in encounter order.
		for _, rec in ipairs(journal) do
			res[#res + 1] = { kind = "boss", name = rec.name, rec = rec }
		end
	else
		local isBoss = {}
		for _, id in ipairs(ids or {}) do
			isBoss[id] = true
			res[#res + 1] = { kind = "npc", id = id, name = NpcName(id) }
		end
		table.sort(res, function(a, b) return a.name < b.name end)
		local rest = {}
		for _, id in ipairs(others or {}) do
			if not isBoss[id] then rest[#rest + 1] = { kind = "npc", id = id, name = NpcName(id) } end
		end
		table.sort(rest, function(a, b) return a.name < b.name end)
		for _, r in ipairs(rest) do res[#res + 1] = r end
	end
	bState, bSelItem, bResults = "items", nil, res
	bContext = (all and L["Creatures — %s"] or L["Bosses — %s"]):format(instName or L["Instance"])
	bNote = all and L["The game hides your target here: pick it from the list."] or nil
	RenderBrowser()
	if bWin then bWin.search:ClearFocus() end
	return true
end

----------------------------------------------------------------------
-- Core action
----------------------------------------------------------------------
-- The unit to look up: when the option is on, a valid mouseover creature wins
-- over the current target; otherwise just the target.
local function ResolveUnit()
	if WhatItDropsDB and WhatItDropsDB.useMouseover and UnitExists("mouseover")
		and (UnitIsPlayer("mouseover") or GetNpcID("mouseover")) then
		return "mouseover"
	end
	return "target"
end

local function LinkUnit(unit)
	unit = unit or ResolveUnit()
	if not UnitExists(unit) then return end
	if UnitIsPlayer(unit) then ShowPlayer(unit); return end  -- show their gear
	local npcID, why = GetNpcID(unit)
	if not npcID then
		-- inside an instance on WoW: Forever: the creature cannot be told, so offer the instance's list
		if why == "secret" then WhatItDrops_ShowInstanceBosses(true) end
		return
	end
	EnsureFull(npcID)
	local name = UnitName(unit)
	Names.RememberNpc(npcID, name)            -- the client just told us this creature's name in its language
	ShowNPC(npcID, name)
end

----------------------------------------------------------------------
-- Default keybind
----------------------------------------------------------------------
-- SaveBindings takes 1 (account) or 2 (character) and raises on anything else.
-- At PLAYER_LOGIN the binding set isn't resolved yet on every client -- Forever
-- answers nil there -- so this reports whether the save actually happened.
function WhatItDrops_SaveBindings()
	local set = GetCurrentBindingSet and GetCurrentBindingSet()
	if type(set) ~= "number" or set < 1 or set > 2 then return false end
	return (pcall(SaveBindings, set))
end

-- Returns true once the matter is settled, either way; false means "ask me again
-- when the bindings have loaded". The saved flag is only set on a real save: a
-- binding we applied but couldn't persist would be gone after the next logout,
-- with the flag stopping us from ever re-applying it.
local function ApplyDefaultBind()
	if WhatItDropsDB.defaultBindApplied then return true end
	if GetBindingKey("WHATITDROPS_FULLLOOKUP") then
		WhatItDropsDB.defaultBindApplied = true  -- already bound; nothing to do
		return true
	end
	local taken = GetBindingAction("CTRL-L")
	if taken and taken ~= "" then
		WhatItDropsDB.defaultBindApplied = true  -- CTRL-L is the user's; never clobber
		return true
	end
	if not SetBinding("CTRL-L", "WHATITDROPS_FULLLOOKUP") then return true end
	if not WhatItDrops_SaveBindings() then return false end
	WhatItDropsDB.defaultBindApplied = true
	return true
end

----------------------------------------------------------------------
-- Saved variables
----------------------------------------------------------------------
-- Fills in whatever the global lacks, in place, and has to be safe to run more
-- than once. On WoW Forever the saved values are not reliably there at
-- ADDON_LOADED -- measured in the sibling Unbuffed addon, where the table is
-- empty at that point and the real one replaces the global shortly after -- so
-- defaults seeded at ADDON_LOADED can be discarded moments later. Every read in
-- this addon goes through the global rather than a captured reference, so a late
-- replacement is picked up for free; seeding a second time at login is all it
-- takes to be sure the table that survives to logout has every key.
local function SeedDB()
	WhatItDropsDB = WhatItDropsDB or {}
	if WhatItDropsDB.auto == nil then WhatItDropsDB.auto = false end
	if WhatItDropsDB.hideJunk == nil then WhatItDropsDB.hideJunk = false end
	if WhatItDropsDB.questButton == nil then WhatItDropsDB.questButton = true end
	if WhatItDropsDB.keyToggles == nil then WhatItDropsDB.keyToggles = true end
	if WhatItDropsDB.minPct == nil then WhatItDropsDB.minPct = 0 end
	if WhatItDropsDB.maxPct == nil then WhatItDropsDB.maxPct = 100 end
	if WhatItDropsDB.questButtonStyle == nil then WhatItDropsDB.questButtonStyle = "text" end
	if WhatItDropsDB.showWorldDrops == nil then WhatItDropsDB.showWorldDrops = true end
	if WhatItDropsDB.showGather == nil then WhatItDropsDB.showGather = true end
	if WhatItDropsDB.hideDoneQuests == nil then WhatItDropsDB.hideDoneQuests = false end
	if WhatItDropsDB.hideOtherFaction == nil then WhatItDropsDB.hideOtherFaction = true end
	if WhatItDropsDB.objectTooltip == nil then WhatItDropsDB.objectTooltip = true end
	if WhatItDropsDB.theme == nil then WhatItDropsDB.theme = "flare" end
	-- The default look changed from Blizzard's dialog to FlareUI's. "blizzard" was seeded for
	-- everyone, so it cannot be told from a choice: move it over once, then leave the choice alone.
	if not WhatItDropsDB.flareDefault then
		WhatItDropsDB.flareDefault = true
		if WhatItDropsDB.theme == "blizzard" then WhatItDropsDB.theme = "flare" end
	end
	if WhatItDropsDB.clearSearchOnOpen == nil then WhatItDropsDB.clearSearchOnOpen = true end
	if WhatItDropsDB.useMouseover == nil then WhatItDropsDB.useMouseover = false end
	if WhatItDropsDB.hideInCombat == nil then WhatItDropsDB.hideInCombat = false end
	WhatItDropsDB.minimap = WhatItDropsDB.minimap or { hide = false }
	-- Appearance: the effects start on (that is the point of them), the model starts off.
	for _, k in ipairs({ "fxBars", "fxBorders", "fxSparkle", "fxFade" }) do
		if WhatItDropsDB[k] == nil then WhatItDropsDB[k] = true end
	end
	if WhatItDropsDB.fxModel == nil then WhatItDropsDB.fxModel = false end
	if WhatItDropsDB.rowSize == nil then WhatItDropsDB.rowSize = "normal" end
	if WhatItDropsDB.opacity == nil then WhatItDropsDB.opacity = 1 end
	if WhatItDropsDB.uiScale == nil then WhatItDropsDB.uiScale = 1 end
	if WhatItDropsDB.accent == nil then WhatItDropsDB.accent = "gold" end
	ApplyRowHeight()
end
WhatItDrops_SeedDB = SeedDB        -- the profile importer refills defaults through this

-- Put the loot window and the browser back at their saved positions (after a profile import).
function WhatItDrops_RestorePositions()
	if win then RestorePos(win, "loot") end
	if bWin then RestorePos(bWin, "browser") end
end

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------
local renderQueued = false
local driver = CreateFrame("Frame")
driver:RegisterEvent("ADDON_LOADED")
WhatItDrops_EventFrame = driver          -- for the offline tests

-- The busy events (item data arrives in storms when bags open or the auction house scans, and the
-- target changes all the time) are only listened to while something needs them: a window that is
-- open, item names still being collected, or auto-show being on. Otherwise WhatItDrops does no work
-- at all while you play.
local function Listen(event, on)
	if on then pcall(driver.RegisterEvent, driver, event) else pcall(driver.UnregisterEvent, driver, event) end
end
function WhatItDrops_UpdateListeners()
	local lootOpen = win and win:IsShown() or false
	local open = lootOpen or (bWin and bWin:IsShown()) or false
	local collecting = retailNamesStarted or (Names.Collecting and Names.Collecting()) or false
	Listen("GET_ITEM_INFO_RECEIVED", open or collecting)
	Listen("ITEM_DATA_LOAD_RESULT", open or collecting)   -- what RequestLoadItemDataByID answers with (older clients lack it)
	Listen("INSPECT_READY", lootOpen)
	Listen("PLAYER_TARGET_CHANGED", WhatItDropsDB and WhatItDropsDB.auto or false)
end
Names.onStart = WhatItDrops_UpdateListeners    -- collecting names in the client's language needs the item events
driver:SetScript("OnEvent", function(self, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON then
		SeedDB()
		self:UnregisterEvent("ADDON_LOADED")
		self:RegisterEvent("PLAYER_LOGIN")
		self:RegisterEvent("PLAYER_REGEN_DISABLED")      -- a fight starts or ends: rare, so always listened to
		self:RegisterEvent("PLAYER_REGEN_ENABLED")
		WhatItDrops_UpdateListeners()
		-- Journal loot streams in after EJ_SelectEncounter (the client's own spelling
		-- of the event); only Retail has it, so don't let an unknown name raise.
		if IS_RETAIL then pcall(self.RegisterEvent, self, "EJ_LOOT_DATA_RECIEVED") end
	elseif event == "EJ_LOOT_DATA_RECIEVED" then
		-- Re-read while the Journal is still pointed at our encounter (before the
		-- borrowed filter is put back), once per burst.
		if current.journal and ejSaved and current.items == current.journalItems and not ejQueued then
			ejQueued = true
			C_Timer.After(0.3, function()
				ejQueued = false
				if current.journal and ejSaved and current.items == current.journalItems then
					local items = ReadJournalLoot()
					if #items > 0 then
						current.items, current.journalItems = items, items
						WhatItDrops_Render()
					end
				end
			end)
		end
	elseif event == "PLAYER_LOGIN" then
		self:UnregisterEvent("PLAYER_LOGIN")
		-- Again, because the saved values may only have landed after ADDON_LOADED.
		-- Must come before anything below reads or writes a setting.
		SeedDB()
		WhatItDrops_UpdateListeners()             -- the auto-show setting may only be known now
		CreateQuestLogButton()
		CreateMinimapButton()
		HookObjectTooltips()
		WhatItDrops_UpdateKeyWatch()
		-- Apply the default keybind (CTRL-L) once, and only if the action is
		-- unbound and CTRL-L isn't already taken — never clobber the user.
		if not ApplyDefaultBind() then self:RegisterEvent("UPDATE_BINDINGS") end
	elseif event == "UPDATE_BINDINGS" then
		-- The binding set wasn't resolved at login; it is now.
		if ApplyDefaultBind() then self:UnregisterEvent("UPDATE_BINDINGS") end
	elseif event == "PLAYER_REGEN_DISABLED" then
		fighting = true
		if CombatHides() then
			combatHidden = combatHidden or {}
			for _, f in ipairs({ win or false, bWin or false }) do
				if f and f:IsShown() then combatHidden[f] = true; f:Hide() end
			end
		end
	elseif event == "PLAYER_REGEN_ENABLED" then
		fighting = false
		local back = combatHidden
		combatHidden = nil
		for f in pairs(back or {}) do if not f:IsShown() then f:Show() end end
	elseif event == "PLAYER_TARGET_CHANGED" then
		if WhatItDropsDB.auto and not CombatHides() and UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsPlayer("target") then
			local npcID = GetNpcID("target")
			if npcID then
				local name = UnitName("target")
				EnsureFull(npcID)
				Names.RememberNpc(npcID, name)
				ShowNPC(npcID, name)
			end
		end
	elseif event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then
		-- Retail streams thousands of these while the browser index fills; redraw
		-- once per burst instead of once per item.
		if IS_RETAIL and retailNamesStarted then RecordItemName(arg1) end
		local learned = Names.OnItemInfo(arg1)      -- a client-language name somebody on screen was waiting for
		if win and win:IsShown() and (current.waiting or current.player or (learned and current.items)) and not renderQueued then
			renderQueued = true
			C_Timer.After(0.2, function()
				renderQueued = false
				-- A player's gear list is a snapshot, so it must be re-read, not just redrawn.
				if current.player then RefreshGear() else WhatItDrops_Render() end
			end)
		end
	elseif event == "INSPECT_READY" then
		-- Inspect data arrived: refill the gear list if it's the unit we're showing.
		RefreshGear()
	end
end)

----------------------------------------------------------------------
-- Appearance: apply the Settings > Appearance choices to what is already on screen
----------------------------------------------------------------------
function WhatItDrops_ApplyAppearance()
	ApplyRowHeight()
	local scale = (WhatItDropsDB and WhatItDropsDB.uiScale) or 1
	local r, g, b = AccentRGB()
	for _, f in ipairs({ win or false, bWin or false }) do
		if f then
			WhatItDrops_Skin.Frame(f)                       -- theme + opacity
			if f.title then f.title:SetTextColor(r, g, b) end
			local old = f:GetScale()
			if math.abs(old - scale) > 0.001 then
				-- Keep the window where it is on screen while its scale changes.
				local left, bottom = f:GetLeft(), f:GetBottom()
				f:SetScale(scale)
				if left and bottom then
					f:ClearAllPoints()
					f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * old / scale, bottom * old / scale)
				end
			end
		end
	end
	if win and win:IsShown() then WhatItDrops_Render() end
	if bWin and bWin:IsShown() then RenderBrowser() end
end

----------------------------------------------------------------------
-- Names in the client's language arriving: redraw what is showing them
----------------------------------------------------------------------
Names.onProgress = function()
	-- the browser's search results, redone with the names that have arrived since
	if bWin and bWin:IsShown() and bState == "items" and not bContext and bQuery and bQuery ~= "" then
		DoBrowserSearch(bQuery)
	end
	-- the quest view: objectives that could not be matched to an item yet
	if win and win:IsShown() and current.questKey and current.items then
		local unresolved = false
		for _, it in ipairs(current.items) do
			if not it.id then unresolved = true; break end
		end
		-- only while that quest is still the selected one (reading it re-selects it on the older clients)
		if unresolved and (SelectedQuestInfo()) == current.questKey then
			current.items = CollectQuestItems(current.questKey) or current.items
			WhatItDrops_Render()
		end
	end
end

Names.onNpcName = function()
	if bWin and bWin:IsShown() and bState == "npcs" then RenderBrowser() end
	if win and win:IsShown() and current.id and not current.player then
		local known = Names.NpcCached(current.id)
		if known and known ~= current.name then
			current.name = known
			local idTag = "  |cff888888(" .. current.id .. ")|r"
			win.title:SetText(known .. idTag)
		end
	end
end

----------------------------------------------------------------------
-- Finding what holds the keyboard
----------------------------------------------------------------------
-- A frame that listens to the keyboard swallows every key while it is shown, unless it passes
-- them on (SetPropagateKeyboardInput); in combat that setting is frozen, so a frame caught with it
-- off blocks all keys until the fight is over. Which addon owns such a frame is not visible in
-- game, so these list them: /loot keycheck once, /loot keywatch in every fight (a scan at the
-- start of combat and every ten seconds during it, each culprit reported once per fight).
local function FrameLabel(f)
	local ok, name = pcall(function() return (f.GetDebugName and f:GetDebugName()) or f:GetName() end)
	if ok and type(name) == "string" and name ~= "" and not IsSecret(name) then return name end
	return tostring(f)
end

-- Not culprits: the game world itself (Blizzard keeps WorldFrame listening, that is how keys reach
-- the game), and a chat box you are typing in (it is where /loot keycheck itself was typed).
local function Expected(f)
	if f == _G.WorldFrame then return true end
	local ok, name = pcall(f.GetName, f)
	return ok and type(name) == "string" and not IsSecret(name) and name:find("^ChatFrame%d+EditBox$") ~= nil
end

-- One frame. The scan walks every frame in the UI (tens of thousands with a big addon set), so
-- this is a plain function called through pcall (no new closure per frame, which made a scan cost
-- megabytes of garbage) and the cheapest test comes first: almost no frame listens to the keyboard.
local function HoldsKeyboard(f)
	if not f:IsKeyboardEnabled() then return false end
	if f:IsForbidden() or not f:IsVisible() or f:GetPropagateKeyboardInput() then return false end
	if f:GetObjectType() == "EditBox" then return false end    -- only a focused one takes keys (listed apart)
	return not Expected(f)
end

local function KeyboardHolders()
	local out = {}
	local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
	if focus and not Expected(focus) then out[#out + 1] = FrameLabel(focus) end
	local f = EnumerateFrames and EnumerateFrames()
	while f do
		local ok, holds = pcall(HoldsKeyboard, f)
		if ok and holds and f ~= focus then out[#out + 1] = FrameLabel(f) end
		f = EnumerateFrames(f)
	end
	return out
end
WhatItDrops_KeyboardHolders = KeyboardHolders

local function say(s) print("|cff66ccffWhatItDrops|r: " .. s) end

local function KeyCheck()
	local holders = KeyboardHolders()
	if #holders == 0 then say(L["Nothing is holding the keyboard right now."]) return end
	for _, name in ipairs(holders) do say(L["%s is holding the keyboard: keys reach it instead of the game."]:format(name)) end
end

local keyWatch = CreateFrame("Frame")
local watchTicker, reported
local function WatchScan()
	if not InCombatLockdown() then return end
	for _, name in ipairs(KeyboardHolders()) do
		if not reported[name] then
			reported[name] = true
			say(L["In combat, %s is holding the keyboard: keys reach it instead of the game."]:format(name))
		end
	end
end
keyWatch:SetScript("OnEvent", function(_, event)
	if event == "PLAYER_REGEN_DISABLED" then
		reported = {}
		C_Timer.After(0.5, WatchScan)
		-- every ten seconds after that: a scan is a few milliseconds, too much to repeat often
		if not watchTicker and C_Timer.NewTicker then watchTicker = C_Timer.NewTicker(10, WatchScan) end
	elseif watchTicker then
		watchTicker:Cancel(); watchTicker = nil
	end
end)
function WhatItDrops_UpdateKeyWatch()
	if WhatItDropsDB and WhatItDropsDB.keyWatch then
		keyWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
		keyWatch:RegisterEvent("PLAYER_REGEN_ENABLED")
	else
		keyWatch:UnregisterAllEvents()
		if watchTicker then watchTicker:Cancel(); watchTicker = nil end
	end
end

-- /loot names: say what the client has given us, and whether it will name a creature.
local function ReportNames()
	local function say(s) print("|cff66ccffWhatItDrops|r: " .. s) end
	if Names.english then
		say(L["Your client is English: the bundled names are used as they are."])
		return
	end
	Names.StartItemIndex()
	local items, total, npcs = Names.Stats()
	say(L["Item names: %d of %d"]:format(items, total))
	say(L["Creature names learned: %d"]:format(npcs))
	if not Names.HasTooltipAPI() then
		say(L["Creature lookup is not available on this client."])
		return
	end
	local npcID = UnitExists("target") and not UnitIsPlayer("target") and GetNpcID("target")
	if npcID then
		local asked = Names.AskClientForNpc(npcID)
		local own = UnitName("target")
		if IsSecret(own) then own = nil end
		say(L["Creature lookup for your target: %s"]:format((asked or L["no answer"]) .. " | " .. (own or "?")))
	end
end

----------------------------------------------------------------------
-- Slash command
----------------------------------------------------------------------
SLASH_WHATITDROPS1 = "/loot"
SLASH_WHATITDROPS2 = "/whatitdrops"
SlashCmdList.WHATITDROPS = function(msg)
	msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	if msg == "auto" then
		WhatItDropsDB.auto = not WhatItDropsDB.auto
		WhatItDrops_UpdateListeners()
	elseif msg == "config" or msg == "options" then
		if WhatItDrops_OpenSettings then WhatItDrops_OpenSettings() end
	elseif msg:match("^browse") then
		WhatItDrops_OpenBrowser(msg:match("^browse%s+(.+)$") or "")
	elseif msg == "quest" then
		WhatItDrops_ShowQuest()
	elseif msg == "names" then
		ReportNames()
	elseif msg == "keycheck" then
		KeyCheck()
	elseif msg == "keywatch" then
		WhatItDropsDB.keyWatch = not WhatItDropsDB.keyWatch
		WhatItDrops_UpdateKeyWatch()
		say(WhatItDropsDB.keyWatch and L["Watching for frames that hold the keyboard in combat: on. Turn it off with /loot keywatch."]
			or L["Watching for frames that hold the keyboard in combat: off."])
	elseif msg == "data" then
		-- which loot database this client loaded (the Forever client loads the vanilla one)
		print("|cff66ccffWhatItDrops|r: " .. L["Loot data: %s"]:format(WhatItDropsDataSource or "TrinityCore TDB"))
	elseif msg == "bosses" then
		if not WhatItDrops_ShowInstanceBosses() then
			print("|cff66ccffWhatItDrops|r: " .. L["no boss list — you're not in a dungeon/raid we have data for."])
		end
	elseif msg:match("^journal") then
		WhatItDrops_JournalStatus(msg:match("^journal%s+(.+)$"))
	elseif msg == "help" then
		print("|cff66ccffWhatItDrops|r " .. L["commands:"])
		print("  " .. L["%s — loot table for your current target (drop chances from the CMaNGOS database)"]:format("|cffffd100/loot|r"))
		print("  " .. L["%s — search items or creatures by name"]:format("|cffffd100/loot browse [text]|r"))
		print("  " .. L["%s — list the bosses of the instance you're in"]:format("|cffffd100/loot bosses|r"))
		print("  " .. L["%s — items the selected quest needs, and where they drop"]:format("|cffffd100/loot quest|r"))
		print("  " .. L["%s — check the item and creature names in your language"]:format("|cffffd100/loot names|r"))
		print("  " .. L["%s — show which loot database this client loaded"]:format("|cffffd100/loot data|r"))
		print("  " .. L["%s — watch for addons that block the keyboard in combat (or check now)"]:format("|cffffd100/loot keywatch|r, |cffffd100/loot keycheck|r"))
		print("  " .. L["%s — toggle auto-showing on target"]:format("|cffffd100/loot auto|r"))
		print("  " .. L["%s (or %s) — open the settings window"]:format("|cffffd100/loot config|r", "|cffffd100/wid|r"))
		print("  " .. L["%s, %s — copy your whole setup as text, or paste one back"]:format("|cffffd100/wid export|r", "|cffffd100/wid import|r"))
		print("  " .. L["With the mouse over the loot window, Ctrl+C shows the Wowhead link; press again to copy and close."])
		print("  " .. L["Click an item to see what drops it; Ctrl-click previews; Shift-click links it."])
	else
		LinkUnit()
	end
end

-- /wid: straight to the settings panel.
SLASH_WHATITDROPSWID1 = "/wid"
SlashCmdList.WHATITDROPSWID = function(msg)
	local mode = (msg or ""):lower():match("^%s*(export)") or (msg or ""):lower():match("^%s*(import)")
		or (msg or ""):lower():match("^%s*(profile)")
	if mode then
		if WhatItDrops_OpenProfile then WhatItDrops_OpenProfile(mode) end
		return
	end
	if WhatItDrops_OpenSettings then
		WhatItDrops_OpenSettings((msg or ""):lower():match("^%s*appearance") and "appearance" or nil)
	end
end

-- /fullloot kept as an alias for muscle memory (single mode now).
SLASH_WHATITDROPSFULL1 = "/fullloot"
SlashCmdList.WHATITDROPSFULL = function() LinkUnit() end

-- Binding entry points (invoked from Bindings.xml) + Key Bindings UI labels.
BINDING_HEADER_WHATITDROPS = "WhatItDrops"
BINDING_NAME_WHATITDROPS_FULLLOOKUP = L["Show loot for target"]
BINDING_NAME_WHATITDROPS_LOOKUP = L["Open item browser"]
-- Is the loot window already showing what this unit would show? (Then the key closes it.)
local function ShowingUnit(unit)
	if current.player then
		local guid = UnitIsPlayer(unit) and UnitGUID(unit)
		return guid ~= nil and not IsSecret(guid) and not IsSecret(current.inspectGUID) and guid == current.inspectGUID
	end
	local npc = not UnitIsPlayer(unit) and GetNpcID(unit)
	return npc and current.id == npc or false
end

local function KeyToggles()
	return not WhatItDropsDB or WhatItDropsDB.keyToggles ~= false
end

function WhatItDrops_DoBinding()
	-- A chest (herb, vein) under the mouse shows what it gives. Otherwise mouseover (if enabled)
	-- or target: a player shows gear, a creature shows loot; anything else opens the browser.
	local obj = HoveredObject()
	if obj then
		if KeyToggles() and win and win:IsShown() and current.object == obj.key then win:Hide(); return end
		ShowObject(obj.key, obj.name)
		return
	end
	local unit = ResolveUnit()
	local npc, why
	if UnitExists(unit) and not UnitIsPlayer(unit) then npc, why = GetNpcID(unit) end
	local valid = UnitExists(unit) and (UnitIsPlayer(unit) or npc)
	if KeyToggles() then
		-- the same key closes the window again, unless there is something new to show
		if win and win:IsShown() and (not valid or ShowingUnit(unit)) then win:Hide(); return end
		if not valid and bWin and bWin:IsShown() and bWin.openedByKey then bWin:Hide(); return end
	end
	if valid then
		LinkUnit(unit)
	elseif not WhatItDrops_ShowInstanceBosses(why == "secret") then
		-- No target and not in a known instance: fall back to the plain browser.
		WhatItDrops_OpenBrowser()
	end
	if not valid and bWin and bWin:IsShown() then bWin.openedByKey = true end
end

-- The item-browser key: opens the browser, and (with the option on) closes it again.
function WhatItDrops_DoBrowserBinding()
	if KeyToggles() and bWin and bWin:IsShown() then bWin:Hide(); return end
	WhatItDrops_OpenBrowser()
	if bWin then bWin.openedByKey = true end
end
