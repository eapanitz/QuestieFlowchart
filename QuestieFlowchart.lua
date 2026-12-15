local ADDON_NAME = ...

local ALLIANCE_RACES = 77
local HORDE_RACES = 178

local db
local mainFrame, continentDropdown, zoneDropdown, hideCompletedCheck, factionCheck
local flowchartCanvas, flowchartTab
local flowchartActive = false
local suppressJourneyHook = false
local initializedZone = false
local chainListContent, graphContent, graphScroll, graphHScroll, emptyText
local chainButtons = {}
local nodeFrames = {}
local lineTextures = {}
local journeyHooked = false
local zoneMaps
local currentContinentID
local currentZoneID
local currentChains = {}
local selectedChainIdx = 1

local STATUS_COLORS = {
	completed = { r = 0.20, g = 0.80, b = 0.40, bg = { 0.08, 0.18, 0.11, 0.92 }, label = "|cff33cc66Completed|r" },
	active    = { r = 1.00, g = 0.82, b = 0.00, bg = { 0.22, 0.18, 0.06, 0.92 }, label = "|cffffd100In Quest Log|r" },
	available = { r = 0.30, g = 0.65, b = 1.00, bg = { 0.08, 0.14, 0.24, 0.92 }, label = "|cff4da6ffAvailable|r" },
	locked    = { r = 0.42, g = 0.42, b = 0.45, bg = { 0.11, 0.11, 0.13, 0.88 }, label = "|cff888888Locked|r" },
}

local function InitDB()
	QuestieFlowchartDB = QuestieFlowchartDB or {}
	db = QuestieFlowchartDB
	if db.filterFaction == nil then
		db.filterFaction = true
	end
	if db.hideCompleted == nil then
		db.hideCompleted = false
	end
	if type(db.panesSizes) ~= "table" then
		db.panesSizes = {}
	end
	if db.panesSizes.listShare == nil then
		db.panesSizes.listShare = 0.30
	end
end

local function PlayerFactionCode()
	local f = UnitFactionGroup and UnitFactionGroup("player")
	if f == "Alliance" then
		return "A"
	elseif f == "Horde" then
		return "H"
	end
	return nil
end

local function IsRaceUsable(requiredRaces)
	if not (db and db.filterFaction) then
		return true
	end
	if not requiredRaces or requiredRaces == 0 then
		return true
	end
	local code = PlayerFactionCode()
	if code == "A" then
		return bit.band(requiredRaces, ALLIANCE_RACES) ~= 0
	elseif code == "H" then
		return bit.band(requiredRaces, HORDE_RACES) ~= 0
	end
	return true
end

local function IsQuestCompleted(qid)
	if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
		return C_QuestLog.IsQuestFlaggedCompleted(qid) and true or false
	end
	return false
end

local function IsQuestActive(qid)
	if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
		local idx = C_QuestLog.GetLogIndexForQuestID(qid)
		return idx ~= nil and idx > 0
	end
	return false
end

local function EvalTableLiteral(src)
	if type(src) == "table" then
		return src
	end
	if type(src) ~= "string" then
		return nil
	end
	local fn = loadstring(src)
	if not fn then
		return nil
	end
	setfenv(fn, {})
	local ok, val = pcall(fn)
	return ok and type(val) == "table" and val or nil
end

local function EnsureZoneMaps()
	if zoneMaps then
		return zoneMaps
	end
	local lib = _G.LibQuestieDB
	local zoneDB = lib and lib.Support and lib.Support.Get and lib.Support.Get("ZoneDB")
	local priv = zoneDB and zoneDB.private
	if not priv then
		return nil
	end
	local area = EvalTableLiteral(priv.areaIdToUiMapId)
	if not area then
		return nil
	end
	zoneMaps = {
		area = area,
		areaOverride = EvalTableLiteral(priv.areaIdToUiMapIdOverride) or {},
		parent = EvalTableLiteral(priv.subZoneToParentZone) or {},
		parentOverride = EvalTableLiteral(priv.subZoneToParentZoneOverride) or {},
		uiToArea = EvalTableLiteral(priv.uiMapIdToAreaId) or {},
		uiToAreaOverride = EvalTableLiteral(priv.uiMapIdToAreaIdOverride) or {},
	}
	return zoneMaps
end

local function AreaToMapID(areaID)
	local zm = EnsureZoneMaps()
	if not (zm and areaID) then
		return nil
	end
	local mapID = zm.areaOverride[areaID] or zm.area[areaID]
	if not mapID then
		local p = zm.parentOverride[areaID] or zm.parent[areaID]
		if p then
			mapID = zm.areaOverride[p] or zm.area[p]
		end
	end
	return (type(mapID) == "number" and mapID > 0) and mapID or nil
end

local function PickNpcSpawn(npcID)
	local lib = _G.LibQuestieDB
	if not (npcID and lib and lib.Npc and lib.Npc.GetAll) then
		return nil
	end
	local ok, npc = pcall(lib.Npc.GetAll, npcID, { "name", "zoneID", "spawns" })
	if not ok or type(npc) ~= "table" or not npc[1] then
		return nil
	end
	local name, homeZone, spawns = npc[1], npc[2], npc[3]
	local zoneName = (homeZone and C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(homeZone)) or nil
	if type(spawns) == "table" then
		local areaID = (homeZone and type(spawns[homeZone]) == "table") and homeZone or nil
		if not areaID then
			for cand in pairs(spawns) do
				if type(cand) == "number" and type(spawns[cand]) == "table" and (not areaID or cand < areaID) then
					areaID = cand
				end
			end
		end
		if areaID and type(spawns[areaID]) == "table" then
			for _, xy in ipairs(spawns[areaID]) do
				local x, y = tonumber(xy[1]), tonumber(xy[2])
				if x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
					local mapID = AreaToMapID(areaID)
					if mapID then
						return {
							name = name,
							zone = (C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(areaID)) or zoneName or "Map",
							mapID = mapID,
							x = x,
							y = y,
						}
					end
				end
			end
		end
	end
	return { name = name, zone = zoneName }
end

local function PickObjectSpawn(objID)
	local lib = _G.LibQuestieDB
	if not (objID and lib and lib.Object and lib.Object.GetAll) then
		return nil
	end
	local ok, obj = pcall(lib.Object.GetAll, objID, { "name", "zoneID", "spawns" })
	if not ok or type(obj) ~= "table" or not obj[1] then
		return nil
	end
	local name, homeZone, spawns = obj[1], obj[2], obj[3]
	local zoneName = (homeZone and C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(homeZone)) or nil
	if type(spawns) == "table" then
		local areaID = (homeZone and type(spawns[homeZone]) == "table") and homeZone or nil
		if not areaID then
			for cand in pairs(spawns) do
				if type(cand) == "number" and type(spawns[cand]) == "table" and (not areaID or cand < areaID) then
					areaID = cand
				end
			end
		end
		if areaID and type(spawns[areaID]) == "table" then
			for _, xy in ipairs(spawns[areaID]) do
				local x, y = tonumber(xy[1]), tonumber(xy[2])
				if x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
					local mapID = AreaToMapID(areaID)
					if mapID then
						return {
							kind = "Object",
							name = name,
							zone = (C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(areaID)) or zoneName or "Map",
							mapID = mapID,
							x = x,
							y = y,
						}
					end
				end
			end
		end
	end
	return { kind = "Object", name = name, zone = zoneName }
end

local function GetItemStarterName(itemID)
	local lib = _G.LibQuestieDB
	if itemID and lib and lib.Item and lib.Item.GetAll then
		local ok, item = pcall(lib.Item.GetAll, itemID, { "name" })
		if ok and type(item) == "table" and item[1] then
			return item[1]
		end
	end
	if itemID and C_Item and C_Item.GetItemNameByID then
		return C_Item.GetItemNameByID(itemID)
	end
	return nil
end

local function ResolveQuestStarter(q)
	if q.npcId then
		local loc = PickNpcSpawn(q.npcId)
		if loc then
			loc.kind = "Quest Giver"
			return loc
		end
	end
	if q.objId then
		local loc = PickObjectSpawn(q.objId)
		if loc then
			return loc
		end
	end
	if q.itemId then
		local lib = _G.LibQuestieDB
		local itemName = GetItemStarterName(q.itemId)
		if lib and lib.Item and lib.Item.GetAll then
			local ok, item = pcall(lib.Item.GetAll, q.itemId, { "name", "objectDrops", "npcDrops" })
			if ok and type(item) == "table" then
				itemName = item[1] or itemName
				local objDrops = type(item[2]) == "table" and item[2] or nil
				if objDrops then
					for _, oid in ipairs(objDrops) do
						local loc = PickObjectSpawn(oid)
						if loc and loc.mapID then
							loc.kind = "Item (Object)"
							loc.name = (itemName and (itemName .. " — " .. loc.name)) or loc.name
							return loc
						end
					end
				end
				local npcDrops = type(item[3]) == "table" and item[3] or nil
				if npcDrops then
					for _, nid in ipairs(npcDrops) do
						local loc = PickNpcSpawn(nid)
						if loc and loc.mapID then
							loc.kind = "Item (Drop)"
							loc.name = (itemName and (itemName .. " — " .. loc.name)) or loc.name
							return loc
						end
					end
				end
			end
		end
		if itemName then
			return { kind = "Item Drop", name = itemName }
		end
	end
	return nil
end

local function SetWaypoint(loc)
	if not (loc and loc.mapID and loc.x and loc.y) then
		return
	end
	if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
		C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(loc.mapID, loc.x / 100, loc.y / 100))
		if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
			C_SuperTrack.SetSuperTrackedUserWaypoint(true)
		end
		print(("|cffffd100Quest Flowchart:|r Waypoint set: |cffffffff%s|r (%s — %.1f, %.1f)"):format(
			loc.name or "Quest Giver",
			loc.zone or "Map",
			loc.x,
			loc.y
		))
	end
end

local function GetJourneyModule()
	if _G.QuestieLoader then
		local ok, qj = pcall(_G.QuestieLoader.ImportModule, _G.QuestieLoader, "QuestieJourney")
		if ok and qj and qj.continents and qj.zones then
			return qj
		end
	end
	return nil
end

local function CollectContinents()
	local qj = GetJourneyModule()
	local list = {}
	if qj then
		for cid, cname in pairs(qj.continents) do
			local ztbl = qj.zones[cid]
			if type(ztbl) == "table" and next(ztbl) then
				list[#list + 1] = { id = cid, name = cname }
			end
		end
		table.sort(list, function(a, b)
			if a.id ~= b.id then
				return a.id < b.id
			end
			return a.name < b.name
		end)
	end
	return list
end

local function CollectZonesForContinent(continentID)
	local qj = GetJourneyModule()
	local list = {}
	if qj and continentID and type(qj.zones[continentID]) == "table" then
		for zid, zname in pairs(qj.zones[continentID]) do
			list[#list + 1] = { id = zid, name = zname }
		end
		table.sort(list, function(a, b)
			return a.name < b.name
		end)
		return list
	end

	-- Fallback if QuestieJourney isn't initialized yet.
	local lib = _G.LibQuestieDB
	if not (lib and lib.Quest and lib.Quest.GetAllIds and lib.Quest.GetAll) then
		return list
	end
	local seen = {}
	for _, qid in ipairs(lib.Quest.GetAllIds()) do
		local ok, q = pcall(lib.Quest.GetAll, qid, { "zoneOrSort", "requiredRaces" })
		if ok and type(q) == "table" and q[1] and q[1] > 0 and IsRaceUsable(q[2]) then
			local zid = q[1]
			if not seen[zid] then
				seen[zid] = true
				local name = C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(zid)
				if name and name ~= "" then
					list[#list + 1] = { id = zid, name = name }
				end
			end
		end
	end
	table.sort(list, function(a, b)
		return a.name < b.name
	end)
	return list
end

local function GetQuestStatus(q, byId)
	if IsQuestCompleted(q.id) then
		return "completed"
	end
	if IsQuestActive(q.id) then
		return "active"
	end
	local pLevel = UnitLevel("player") or 1
	if q.reqLevel > 0 and pLevel < q.reqLevel then
		return "locked"
	end
	for _, pid in ipairs(q.preSingle) do
		if not IsQuestCompleted(pid) then
			return "locked"
		end
	end
	for _, pid in ipairs(q.preGroup) do
		if not IsQuestCompleted(pid) then
			return "locked"
		end
	end
	return "available"
end

local function BuildZoneChains(zoneID)
	local lib = _G.LibQuestieDB
	if not (lib and lib.Quest and lib.Quest.GetAll and zoneID) then
		return {}
	end

	local qj = GetJourneyModule()
	local questIds
	if qj and qj.zoneMap and type(qj.zoneMap[zoneID]) == "table" then
		questIds = {}
		for qid in pairs(qj.zoneMap[zoneID]) do
			questIds[#questIds + 1] = qid
		end
	elseif lib.Quest.GetAllIds then
		questIds = lib.Quest.GetAllIds()
	else
		return {}
	end

	local byId = {}
	local order = {}
	for _, qid in ipairs(questIds) do
		local ok, q = pcall(lib.Quest.GetAll, qid, {
			"name",
			"questLevel",
			"requiredLevel",
			"requiredRaces",
			"startedBy",
			"preQuestSingle",
			"preQuestGroup",
			"nextQuestInChain",
			"zoneOrSort",
		})
		if ok and type(q) == "table" and (qj and qj.zoneMap or q[9] == zoneID) and q[1] and q[1] ~= "" and IsRaceUsable(q[4]) then
			local preSingle = type(q[6]) == "table" and q[6] or {}
			local preGroup = type(q[7]) == "table" and q[7] or {}
			local npcId = (q[5] and type(q[5][1]) == "table" and q[5][1][1]) or nil
			local objId = (q[5] and type(q[5][2]) == "table" and q[5][2][1]) or nil
			local itemId = (q[5] and type(q[5][3]) == "table" and q[5][3][1]) or nil
			local entry = {
				id = qid,
				name = q[1],
				level = q[2] or 0,
				reqLevel = q[3] or 0,
				npcId = npcId,
				objId = objId,
				itemId = itemId,
				preSingle = preSingle,
				preGroup = preGroup,
				nextInChain = q[8] and q[7],
				parents = {},
				children = {},
			}
			entry.nextId = type(q[8]) == "number" and q[8] or nil
			byId[qid] = entry
			order[#order + 1] = entry
		end
	end

	-- Link edges within the zone.
	for _, q in ipairs(order) do
		for _, pid in ipairs(q.preSingle) do
			if byId[pid] then
				q.parents[#q.parents + 1] = pid
				table.insert(byId[pid].children, q.id)
			end
		end
		for _, pid in ipairs(q.preGroup) do
			if byId[pid] then
				q.parents[#q.parents + 1] = pid
				table.insert(byId[pid].children, q.id)
			end
		end
	end

	-- Group connected components into chains vs standalone quests.
	local visited = {}
	local chains = {}
	local standalone = {}

	table.sort(order, function(a, b)
		if a.reqLevel ~= b.reqLevel then
			return a.reqLevel < b.reqLevel
		end
		return a.id < b.id
	end)

	for _, q in ipairs(order) do
		if not visited[q.id] then
			local comp = {}
			local queue = { q.id }
			visited[q.id] = true
			while #queue > 0 do
				local cur = table.remove(queue, 1)
				local node = byId[cur]
				comp[#comp + 1] = node
				for _, pid in ipairs(node.parents) do
					if not visited[pid] and byId[pid] then
						visited[pid] = true
						queue[#queue + 1] = pid
					end
				end
				for _, cid in ipairs(node.children) do
					if not visited[cid] and byId[cid] then
						visited[cid] = true
						queue[#queue + 1] = cid
					end
				end
			end

			if #comp > 1 then
				table.sort(comp, function(a, b)
					if #a.parents ~= #b.parents then
						return #a.parents < #b.parents
					end
					if a.reqLevel ~= b.reqLevel then
						return a.reqLevel < b.reqLevel
					end
					return a.id < b.id
				end)
				local title = comp[1].name
				chains[#chains + 1] = {
					title = title,
					nodes = comp,
					byId = byId,
					isStandalone = false,
				}
			else
				standalone[#standalone + 1] = comp[1]
			end
		end
	end

	if #standalone > 0 then
		chains[#chains + 1] = {
			title = "Standalone Quests",
			nodes = standalone,
			byId = byId,
			isStandalone = true,
		}
	end

	return chains
end

local function DrawLineSegment(parent, x1, y1, x2, y2, r, g, b, a)
	local tex = table.remove(lineTextures)
	if not tex then
		tex = parent:CreateTexture(nil, "BORDER")
	else
		tex:SetParent(parent)
	end
	tex:SetColorTexture(r, g, b, a or 0.75)
	tex:ClearAllPoints()
	local thickness = 2
	if math.abs(x1 - x2) < 0.5 then
		local top = math.max(y1, y2)
		local bot = math.min(y1, y2)
		tex:SetPoint("TOP", parent, "TOPLEFT", x1, -math.abs(top))
		tex:SetSize(thickness, math.max(1, math.abs(bot - top) + thickness))
	else
		local left = math.min(x1, x2)
		local right = math.max(x1, x2)
		tex:SetPoint("LEFT", parent, "TOPLEFT", left, y1)
		tex:SetSize(math.max(1, right - left + thickness), thickness)
	end
	tex:Show()
	return tex
end

local activeLines = {}
local activeNodes = {}

local function ClearGraph()
	for _, tex in ipairs(activeLines) do
		tex:Hide()
		lineTextures[#lineTextures + 1] = tex
	end
	wipe(activeLines)
	for _, nf in ipairs(activeNodes) do
		nf:Hide()
		nodeFrames[#nodeFrames + 1] = nf
	end
	wipe(activeNodes)
end

local function AcquireNodeFrame(parent)
	local f = table.remove(nodeFrames)
	if f then
		f:SetParent(parent)
		return f
	end
	f = CreateFrame("Button", nil, parent, "BackdropTemplate")
	f:SetSize(166, 44)
	f:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true,
		tileSize = 16,
		edgeSize = 10,
		insets = { left = 2, right = 2, top = 2, bottom = 2 },
	})

	f.Title = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	f.Title:SetPoint("TOPLEFT", 6, -5)
	f.Title:SetPoint("TOPRIGHT", -6, -5)
	f.Title:SetJustifyH("LEFT")
	f.Title:SetWordWrap(true)
	f.Title:SetMaxLines(2)

	f.Sub = f:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	f.Sub:SetPoint("BOTTOMLEFT", 6, 4)
	f.Sub:SetJustifyH("LEFT")

	f.Badge = f:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	f.Badge:SetPoint("BOTTOMRIGHT", -6, 4)
	f.Badge:SetJustifyH("RIGHT")

	return f
end

local function RenderChain(chain)
	ClearGraph()
	if not chain or #chain.nodes == 0 then
		emptyText:Show()
		return
	end
	emptyText:Hide()

	local CARD_W, CARD_H = 166, 44
	local GAP_X, GAP_Y = 24, 34
	local PAD_X, PAD_Y = 20, 20

	local pos = {}
	local maxX, maxY = 0, 0

	if chain.isStandalone then
		local cols = 3
		for i, q in ipairs(chain.nodes) do
			local c = (i - 1) % cols
			local r = math.floor((i - 1) / cols)
			local px = PAD_X + c * (CARD_W + GAP_X)
			local py = PAD_Y + r * (CARD_H + 14)
			pos[q.id] = { x = px, y = py, q = q }
			maxX = math.max(maxX, px + CARD_W)
			maxY = math.max(maxY, py + CARD_H)
		end
	else
		-- Layered DAG layout: compute depth per node.
		local depth = {}
		local inChain = {}
		for _, q in ipairs(chain.nodes) do
			inChain[q.id] = q
			depth[q.id] = 0
		end
		for _ = 1, #chain.nodes do
			local changed = false
			for _, q in ipairs(chain.nodes) do
				for _, pid in ipairs(q.parents) do
					if inChain[pid] and depth[q.id] <= depth[pid] then
						depth[q.id] = depth[pid] + 1
						changed = true
					end
				end
			end
			if not changed then
				break
			end
		end

		local layers = {}
		local maxDepth = 0
		for _, q in ipairs(chain.nodes) do
			local d = depth[q.id]
			maxDepth = math.max(maxDepth, d)
			layers[d] = layers[d] or {}
			table.insert(layers[d], q)
		end

		local maxCols = 1
		for d = 0, maxDepth do
			local layer = layers[d] or {}
			table.sort(layer, function(a, b)
				local pa = a.parents[1] and pos[a.parents[1]] and pos[a.parents[1]].col or 0
				local pb = b.parents[1] and pos[b.parents[1]] and pos[b.parents[1]].col or 0
				if pa ~= pb then
					return pa < pb
				end
				return a.id < b.id
			end)
			maxCols = math.max(maxCols, #layer)
			for idx, q in ipairs(layer) do
				pos[q.id] = { row = d, col = idx - 1, q = q }
			end
		end

		local totalW = maxCols * CARD_W + (maxCols - 1) * GAP_X
		for d = 0, maxDepth do
			local layer = layers[d] or {}
			local layerW = #layer * CARD_W + math.max(0, #layer - 1) * GAP_X
			local startX = PAD_X + math.max(0, (totalW - layerW) / 2)
			for idx, q in ipairs(layer) do
				local px = startX + (idx - 1) * (CARD_W + GAP_X)
				local py = PAD_Y + d * (CARD_H + GAP_Y)
				pos[q.id].x = px
				pos[q.id].y = py
				maxX = math.max(maxX, px + CARD_W)
				maxY = math.max(maxY, py + CARD_H)
			end
		end

		-- Draw orthogonal connector lines.
		for _, q in ipairs(chain.nodes) do
			local p = pos[q.id]
			for _, cid in ipairs(q.children) do
				local cp = pos[cid]
				if cp then
					local x1 = p.x + CARD_W / 2
					local y1 = -(p.y + CARD_H)
					local x2 = cp.x + CARD_W / 2
					local y2 = -cp.y
					local midY = (y1 + y2) / 2
					activeLines[#activeLines + 1] = DrawLineSegment(graphContent, x1, y1, x1, midY, 0.65, 0.55, 0.25, 0.85)
					if math.abs(x1 - x2) >= 1 then
						activeLines[#activeLines + 1] = DrawLineSegment(graphContent, x1, midY, x2, midY, 0.65, 0.55, 0.25, 0.85)
					end
					activeLines[#activeLines + 1] = DrawLineSegment(graphContent, x2, midY, x2, y2, 0.65, 0.55, 0.25, 0.85)
				end
			end
		end
	end

	-- Draw quest cards.
	for _, q in ipairs(chain.nodes) do
		local p = pos[q.id]
		local status = GetQuestStatus(q, chain.byId)
		local style = STATUS_COLORS[status]
		local nf = AcquireNodeFrame(graphContent)
		nf:ClearAllPoints()
		nf:SetPoint("TOPLEFT", graphContent, "TOPLEFT", p.x, -p.y)
		nf:SetBackdropColor(unpack(style.bg))
		nf:SetBackdropBorderColor(style.r, style.g, style.b, 1)

		nf.Title:SetText(q.name)
		local pLevel = UnitLevel("player") or 1
		local subText = ""
		if q.level > 0 then
			subText = "|cffaaaaaaLv " .. q.level .. "|r"
		end
		if q.reqLevel > 0 and q.reqLevel ~= q.level then
			local reqColor = (pLevel < q.reqLevel) and "|cffff6666" or "|cff88aa88"
			subText = (subText ~= "" and (subText .. " ") or "") .. reqColor .. "(Req " .. q.reqLevel .. ")|r"
		elseif q.level == 0 and q.reqLevel > 0 then
			local reqColor = (pLevel < q.reqLevel) and "|cffff6666" or "|cffaaaaaa"
			subText = reqColor .. "Req " .. q.reqLevel .. "|r"
		end
		nf.Sub:SetText(subText)
		if status == "completed" then
			nf.Badge:SetText("|cff33cc66Done|r")
		elseif status == "active" then
			nf.Badge:SetText("|cffffd100Active|r")
		elseif status == "available" then
			nf.Badge:SetText("|cff4da6ffOpen|r")
		else
			nf.Badge:SetText("|cff888888Locked|r")
		end

		nf:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(q.name, 1, 0.82, 0)
			GameTooltip:AddDoubleLine("Status:", style.label, 0.8, 0.8, 0.8, 1, 1, 1)
			if q.level > 0 then
				GameTooltip:AddDoubleLine("Quest Level:", tostring(q.level), 0.8, 0.8, 0.8, 1, 1, 1)
			end
			if q.reqLevel > 0 then
				GameTooltip:AddDoubleLine("Min Level:", tostring(q.reqLevel), 0.8, 0.8, 0.8, 1, 1, 1)
			end
			if #q.parents > 0 then
				local pNames = {}
				for _, pid in ipairs(q.parents) do
					local pq = chain.byId[pid]
					if pq then
						pNames[#pNames + 1] = pq.name
					end
				end
				if #pNames > 0 then
					GameTooltip:AddLine("Requires: " .. table.concat(pNames, ", "), 0.75, 0.75, 0.75, true)
				end
			end
			local loc = ResolveQuestStarter(q)
			if loc then
				GameTooltip:AddLine(" ")
				local val = loc.name .. (loc.zone and (" (" .. loc.zone .. ")") or "")
				GameTooltip:AddDoubleLine((loc.kind or "Starter") .. ":", val, 0.8, 0.8, 0.8, 1, 1, 1)
				if loc.mapID then
					GameTooltip:AddLine("Click to set map waypoint", 0.4, 0.85, 1)
				end
			end
			GameTooltip:Show()
		end)
		nf:SetScript("OnLeave", GameTooltip_Hide)
		nf:SetScript("OnClick", function()
			local loc = ResolveQuestStarter(q)
			if loc and loc.mapID then
				SetWaypoint(loc)
			end
		end)
		nf:Show()
		activeNodes[#activeNodes + 1] = nf
	end

	graphContent:SetSize(math.max(540, maxX + PAD_X), math.max(420, maxY + PAD_Y))
	if graphScroll then
		graphScroll:SetHorizontalScroll(0)
		graphScroll:SetVerticalScroll(0)
		if graphScroll.UpdateScrollChildRect then
			graphScroll:UpdateScrollChildRect()
		end
	end
	if graphHScroll and graphScroll then
		local maxH = math.max(0, (graphContent:GetWidth() or 0) - (graphScroll:GetWidth() or 0))
		graphHScroll:SetMinMaxValues(0, maxH)
		graphHScroll:SetValue(0)
		graphHScroll:SetShown(maxH > 1)
	end
end

local searchQuery = ""

local function ChainMatchesSearch(ch, query)
	if not query or query == "" then
		return true
	end
	if ch.title and ch.title:lower():find(query, 1, true) then
		return true
	end
	for _, q in ipairs(ch.nodes) do
		if q.name and q.name:lower():find(query, 1, true) then
			return true
		end
	end
	return false
end

local function RefreshChainList()
	local visibleChains = {}
	for _, ch in ipairs(currentChains) do
		local done, active, open, locked = 0, 0, 0, 0
		for _, q in ipairs(ch.nodes) do
			local st = GetQuestStatus(q, ch.byId)
			if st == "completed" then
				done = done + 1
			elseif st == "active" then
				active = active + 1
			elseif st == "available" then
				open = open + 1
			else
				locked = locked + 1
			end
		end
		ch.doneCount = done
		ch.activeCount = active
		ch.openCount = open
		ch.lockedCount = locked
		if not (db.hideCompleted and done == #ch.nodes) and ChainMatchesSearch(ch, searchQuery) then
			visibleChains[#visibleChains + 1] = ch
		end
	end

	if selectedChainIdx > #visibleChains then
		selectedChainIdx = 1
	end

	for i, ch in ipairs(visibleChains) do
		local btn = chainButtons[i]
		if not btn then
			btn = CreateFrame("Button", nil, chainListContent)
			btn:SetHeight(22)
			btn:SetPoint("TOPLEFT", 2, -(i - 1) * 23)
			btn:SetPoint("RIGHT", -2, 0)
			local hl = btn:CreateTexture(nil, "HIGHLIGHT")
			hl:SetAllPoints()
			if hl.SetAtlas then
				hl:SetAtlas("Options_List_Hover")
			else
				hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
			end
			hl:SetBlendMode("ADD")
			btn.Bg = btn:CreateTexture(nil, "BACKGROUND")
			btn.Bg:SetAllPoints()
			if btn.Bg.SetAtlas then
				btn.Bg:SetAtlas("Options_List_Active")
			else
				btn.Bg:SetColorTexture(0.28, 0.22, 0.08, 0.7)
			end
			btn.Text = btn:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
			btn.Text:SetPoint("LEFT", 6, 0)
			btn.Text:SetPoint("RIGHT", -48, 0)
			btn.Text:SetJustifyH("LEFT")
			btn.Text:SetWordWrap(false)
			btn.Count = btn:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
			btn.Count:SetPoint("RIGHT", -6, 0)
			chainButtons[i] = btn
		end
		btn.Bg:SetShown(i == selectedChainIdx)

		local prefix, titleColor, countColor
		if ch.doneCount == #ch.nodes then
			prefix = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t "
			titleColor = "|cff66cc88"
			countColor = "|cff33cc66"
		elseif ch.openCount > 0 then
			prefix = "|cff4da6ff!|r "
			titleColor = "|cffffffff"
			countColor = "|cff4da6ff"
		elseif ch.activeCount > 0 then
			prefix = "|cffffd100?|r "
			titleColor = "|cffffe580"
			countColor = "|cffffd100"
		else
			prefix = "|cff666666-|r "
			titleColor = "|cff888888"
			countColor = "|cff777777"
		end

		btn.Text:SetText(prefix .. titleColor .. ch.title .. "|r")
		btn.Count:SetText(("%s%d/%d|r"):format(countColor, ch.doneCount, #ch.nodes))
		btn:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(ch.title, 1, 0.82, 0)
			GameTooltip:AddDoubleLine("Completed:", tostring(ch.doneCount), 0.8, 0.8, 0.8, 0.2, 0.8, 0.4)
			if ch.openCount > 0 then
				GameTooltip:AddDoubleLine("Open (Available):", tostring(ch.openCount), 0.8, 0.8, 0.8, 0.3, 0.65, 1)
			end
			if ch.activeCount > 0 then
				GameTooltip:AddDoubleLine("In Quest Log:", tostring(ch.activeCount), 0.8, 0.8, 0.8, 1, 0.82, 0)
			end
			if ch.lockedCount > 0 then
				GameTooltip:AddDoubleLine("Locked (Prereq/Lv):", tostring(ch.lockedCount), 0.8, 0.8, 0.8, 0.55, 0.55, 0.55)
			end
			GameTooltip:Show()
		end)
		btn:SetScript("OnLeave", GameTooltip_Hide)
		btn:SetScript("OnClick", function()
			selectedChainIdx = i
			RefreshChainList()
			RenderChain(visibleChains[i])
		end)
		btn:Show()
	end
	for i = #visibleChains + 1, #chainButtons do
		chainButtons[i]:Hide()
	end
	chainListContent:SetHeight(math.max(1, #visibleChains * 23))
	RenderChain(visibleChains[selectedChainIdx])
end

local function SelectZone(zoneID, zoneName)
	currentZoneID = zoneID
	selectedChainIdx = 1
	if zoneDropdown and UIDropDownMenu_SetText then
		UIDropDownMenu_SetText(zoneDropdown, zoneName or "Select Zone")
	end
	currentChains = BuildZoneChains(zoneID)
	RefreshChainList()
end

local function PopulateZoneDropdown(continentID, preferredZoneID)
	local zones = CollectZonesForContinent(continentID)
	UIDropDownMenu_Initialize(zoneDropdown, function(_, level)
		for _, z in ipairs(zones) do
			local info = UIDropDownMenu_CreateInfo()
			info.text = z.name
			info.checked = (z.id == currentZoneID)
			info.func = function()
				SelectZone(z.id, z.name)
			end
			UIDropDownMenu_AddButton(info, level)
		end
	end)
	if #zones > 0 then
		local chosen = zones[1]
		if preferredZoneID then
			for _, z in ipairs(zones) do
				if z.id == preferredZoneID then
					chosen = z
					break
				end
			end
		end
		SelectZone(chosen.id, chosen.name)
	else
		currentZoneID = nil
		currentChains = {}
		if zoneDropdown and UIDropDownMenu_SetText then
			UIDropDownMenu_SetText(zoneDropdown, "No Zones")
		end
		RefreshChainList()
	end
end

local function SelectContinent(continentID, continentName, preferredZoneID)
	currentContinentID = continentID
	if continentDropdown and UIDropDownMenu_SetText then
		UIDropDownMenu_SetText(continentDropdown, continentName or "Category")
	end
	PopulateZoneDropdown(continentID, preferredZoneID)
end

local function DetectPlayerContinentAndZone()
	local qj = GetJourneyModule()
	if not qj then
		return nil, nil
	end

	-- 1. Try exact areaID from player's current uiMapID.
	if C_Map and C_Map.GetBestMapForUnit then
		local mapID = C_Map.GetBestMapForUnit("player")
		if mapID then
			local zm = EnsureZoneMaps()
			local areaID = zm and (zm.uiToAreaOverride[mapID] or zm.uiToArea[mapID])
			if areaID then
				for cid, ztbl in pairs(qj.zones) do
					if type(ztbl) == "table" and ztbl[areaID] then
						return cid, areaID
					end
				end
			end
			local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
			if info and info.name and info.name ~= "" then
				local target = info.name:lower()
				for cid, ztbl in pairs(qj.zones) do
					if type(ztbl) == "table" then
						for zid, zname in pairs(ztbl) do
							if zname:lower() == target then
								return cid, zid
							end
						end
					end
				end
			end
		end
	end

	-- 2. Fallback to GetRealZoneText() / GetZoneText() (case-insensitive).
	local curName = (GetRealZoneText and GetRealZoneText()) or (GetZoneText and GetZoneText()) or ""
	if curName ~= "" then
		local target = curName:lower()
		for cid, ztbl in pairs(qj.zones) do
			if type(ztbl) == "table" then
				for zid, zname in pairs(ztbl) do
					if zname:lower() == target then
						return cid, zid
					end
				end
			end
		end
	end

	return nil, nil
end

local function ImportQuestieModule(name)
	if not (_G.QuestieLoader and _G.QuestieLoader.ImportModule) then
		return nil
	end
	local ok, mod = pcall(_G.QuestieLoader.ImportModule, _G.QuestieLoader, name)
	return ok and mod or nil
end

local function UpdateGraphHScroll()
	if graphHScroll and graphScroll and graphContent then
		local maxH = math.max(0, (graphContent:GetWidth() or 0) - (graphScroll:GetWidth() or 0))
		graphHScroll:SetMinMaxValues(0, maxH)
		if graphHScroll:GetValue() > maxH then
			graphHScroll:SetValue(maxH)
		end
		graphHScroll:SetShown(maxH > 1)
	end
end

local function BuildFlowchartControls(canvas, headerHeight)
	local qow = ImportQuestieModule("QuestieOptionsWindow")
	local qou = ImportQuestieModule("QuestieOptionsUtils")
	local jp = ImportQuestieModule("JourneyPanes")

	local title = canvas:CreateFontString(nil, "OVERLAY", _G.Game13Font and "Game13Font" or "GameFontNormalLarge")
	local leftInset = (qow and qow.HEADER_INSET) or 52
	title:SetPoint("LEFT", canvas, "TOPLEFT", leftInset, -headerHeight / 2 - 3)
	title:SetTextColor(0.9, 0.9, 0.9, 1.0)
	title:SetText("Quest Flowchart")

	local headerLine = canvas:CreateTexture(nil, "BORDER")
	headerLine:SetPoint("TOPLEFT", canvas, "TOPLEFT", 0, -headerHeight + 2)
	headerLine:SetPoint("BOTTOMRIGHT", canvas, "TOPRIGHT", 0, -headerHeight + 0.5)
	if headerLine.SetAtlas then
		headerLine:SetAtlas("Options_HorizontalDivider", true)
	else
		headerLine:SetColorTexture(0.45, 0.36, 0.2, 0.6)
	end
	if qou and qou.DisableSnapping then
		qou.DisableSnapping(headerLine)
	end

	factionCheck = CreateFrame("CheckButton", nil, canvas, "UICheckButtonTemplate")
	factionCheck:SetSize(22, 22)
	factionCheck:SetChecked(db.filterFaction == true)
	factionCheck.Text = factionCheck:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	factionCheck.Text:SetPoint("LEFT", factionCheck, "RIGHT", 2, 0)
	factionCheck.Text:SetText("My Faction")
	factionCheck:SetPoint("RIGHT", canvas, "TOPRIGHT", -78, -headerHeight / 2 - 2)
	factionCheck:SetScript("OnClick", function(self)
		db.filterFaction = self:GetChecked() and true or false
		if currentZoneID then
			currentChains = BuildZoneChains(currentZoneID)
			RefreshChainList()
		end
	end)

	hideCompletedCheck = CreateFrame("CheckButton", nil, canvas, "UICheckButtonTemplate")
	hideCompletedCheck:SetSize(22, 22)
	hideCompletedCheck:SetChecked(db.hideCompleted == true)
	hideCompletedCheck.Text = hideCompletedCheck:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	hideCompletedCheck.Text:SetPoint("LEFT", hideCompletedCheck, "RIGHT", 2, 0)
	hideCompletedCheck.Text:SetText("Hide Done")
	hideCompletedCheck:SetPoint("RIGHT", factionCheck, "LEFT", -70, 0)
	hideCompletedCheck:SetScript("OnClick", function(self)
		db.hideCompleted = self:GetChecked() and true or false
		RefreshChainList()
	end)

	zoneDropdown = CreateFrame("Frame", "QuestieFlowchartZoneDropDown", canvas, "UIDropDownMenuTemplate")
	zoneDropdown:SetPoint("RIGHT", hideCompletedCheck, "LEFT", 12, -2)
	UIDropDownMenu_SetWidth(zoneDropdown, 155)

	continentDropdown = CreateFrame("Frame", "QuestieFlowchartContinentDropDown", canvas, "UIDropDownMenuTemplate")
	continentDropdown:SetPoint("RIGHT", zoneDropdown, "LEFT", 18, 0)
	UIDropDownMenu_SetWidth(continentDropdown, 130)

	local body = CreateFrame("Frame", nil, canvas)
	body:SetPoint("TOPLEFT", canvas, "TOPLEFT", 0, -headerHeight)
	body:SetPoint("BOTTOMRIGHT", canvas, "BOTTOMRIGHT", 0, 0)

	local leftBox, rightBox
	if jp and jp.Create then
		local panes = jp.Create(body, "Quest Chains", 4, db.panesSizes)
		leftBox = panes.list
		rightBox = panes.details
	else
		leftBox = CreateFrame("Frame", nil, body, "BackdropTemplate")
		leftBox:SetPoint("TOPLEFT", 6, -18)
		leftBox:SetPoint("BOTTOMLEFT", 6, 12)
		leftBox:SetWidth(260)
		leftBox:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		leftBox:SetBackdropColor(0.06, 0.06, 0.08, 0.85)

		rightBox = CreateFrame("Frame", nil, body, "BackdropTemplate")
		rightBox:SetPoint("TOPLEFT", leftBox, "TOPRIGHT", 6, 0)
		rightBox:SetPoint("BOTTOMRIGHT", -6, 12)
		rightBox:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		rightBox:SetBackdropColor(0.05, 0.05, 0.07, 0.9)
	end

	local searchBox = CreateFrame("EditBox", "QuestieFlowchartSearchBox", leftBox, "SearchBoxTemplate")
	searchBox:SetHeight(20)
	searchBox:SetPoint("TOPLEFT", leftBox, "TOPLEFT", 10, -8)
	searchBox:SetPoint("TOPRIGHT", leftBox, "TOPRIGHT", -10, -8)
	searchBox:SetScript("OnTextChanged", function(self)
		SearchBoxTemplate_OnTextChanged(self)
		searchQuery = (self:GetText() or ""):lower():match("^%s*(.-)%s*$")
		selectedChainIdx = 1
		RefreshChainList()
	end)

	local leftScroll = CreateFrame("ScrollFrame", nil, leftBox, "ScrollFrameTemplate")
	leftScroll:SetPoint("TOPLEFT", leftBox, "TOPLEFT", 6, -34)
	leftScroll:SetPoint("BOTTOMRIGHT", leftBox, "BOTTOMRIGHT", -24, 6)
	chainListContent = CreateFrame("Frame", nil, leftScroll)
	chainListContent:SetSize(196, 1)
	leftScroll:SetScrollChild(chainListContent)
	leftScroll:HookScript("OnSizeChanged", function(self)
		chainListContent:SetWidth(math.max(100, (self:GetWidth() or 200) - 4))
	end)

	graphScroll = CreateFrame("ScrollFrame", nil, rightBox, "ScrollFrameTemplate")
	graphScroll:SetPoint("TOPLEFT", rightBox, "TOPLEFT", 6, -6)
	graphScroll:SetPoint("BOTTOMRIGHT", rightBox, "BOTTOMRIGHT", -24, 22)
	graphContent = CreateFrame("Frame", nil, graphScroll)
	graphContent:SetSize(540, 460)
	graphScroll:SetScrollChild(graphContent)

	graphHScroll = CreateFrame("Slider", nil, rightBox, "UISliderTemplate")
	graphHScroll:SetOrientation("HORIZONTAL")
	graphHScroll:SetHeight(14)
	graphHScroll:SetPoint("BOTTOMLEFT", rightBox, "BOTTOMLEFT", 8, 5)
	graphHScroll:SetPoint("BOTTOMRIGHT", rightBox, "BOTTOMRIGHT", -26, 5)
	graphHScroll:SetMinMaxValues(0, 0)
	graphHScroll:SetValue(0)
	graphHScroll:SetScript("OnValueChanged", function(_, value)
		graphScroll:SetHorizontalScroll(value)
	end)
	graphHScroll:Hide()

	graphScroll:HookScript("OnMouseWheel", function(_, delta)
		if IsShiftKeyDown() and graphHScroll:IsShown() then
			local _, maxH = graphHScroll:GetMinMaxValues()
			local nextVal = math.max(0, math.min(maxH, graphHScroll:GetValue() - delta * 45))
			graphHScroll:SetValue(nextVal)
		end
	end)
	graphScroll:HookScript("OnSizeChanged", UpdateGraphHScroll)

	emptyText = rightBox:CreateFontString(nil, "ARTWORK", "GameFontDisable")
	emptyText:SetPoint("CENTER")
	emptyText:SetText("No quests to display for this filter.")
	emptyText:Hide()
end

local function EnsureFlowchartCanvas(jf)
	if flowchartCanvas then
		return flowchartCanvas
	end
	local container = jf and jf.canvasContainer
	if not container then
		return nil
	end
	local canvas = CreateFrame("Frame", "QuestieFlowchartCanvas", container)
	canvas:SetAllPoints(container)
	BuildFlowchartControls(canvas, 44)
	canvas:Hide()
	flowchartCanvas = canvas
	mainFrame = canvas
	return canvas
end

local function PopulateFlowchartData()
	local continents = CollectContinents()
	UIDropDownMenu_Initialize(continentDropdown, function(_, level)
		for _, c in ipairs(continents) do
			local info = UIDropDownMenu_CreateInfo()
			info.text = c.name
			info.checked = (c.id == currentContinentID)
			info.func = function()
				SelectContinent(c.id, c.name)
			end
			UIDropDownMenu_AddButton(info, level)
		end
	end)

	if not initializedZone then
		initializedZone = true
		local detCid, detZid = DetectPlayerContinentAndZone()
		if detCid and detZid then
			local qj = GetJourneyModule()
			local cName = qj and qj.continents and qj.continents[detCid] or "Category"
			SelectContinent(detCid, cName, detZid)
		elseif #continents > 0 then
			SelectContinent(continents[1].id, continents[1].name)
		else
			PopulateZoneDropdown(nil)
		end
	elseif currentContinentID and currentZoneID then
		currentChains = BuildZoneChains(currentZoneID)
		RefreshChainList()
	else
		PopulateZoneDropdown(nil)
	end
end

local function HideFlowchartTab()
	flowchartActive = false
	local qow = ImportQuestieModule("QuestieOptionsWindow")
	if flowchartTab and qow and qow.SetSideTabSelected then
		qow.SetSideTabSelected(flowchartTab, false)
	end
	if flowchartCanvas then
		flowchartCanvas:Hide()
	end
end

local function ShowFlowchartTab()
	local jf = _G.QuestieJourneyFrame
	if not (jf and jf.canvasContainer) then
		return
	end
	local canvas = EnsureFlowchartCanvas(jf)
	if not canvas then
		return
	end
	local qow = ImportQuestieModule("QuestieOptionsWindow")
	flowchartActive = true

	if qow and qow.SetSideTabSelected then
		if _G.QuestieJourneyFrame_Tab_quests then
			qow.SetSideTabSelected(_G.QuestieJourneyFrame_Tab_quests, false)
		end
		if _G.QuestieJourneyFrame_Tab_history then
			qow.SetSideTabSelected(_G.QuestieJourneyFrame_Tab_history, false)
		end
		if flowchartTab then
			qow.SetSideTabSelected(flowchartTab, true)
		end
	end

	for _, child in ipairs({ jf.canvasContainer:GetChildren() }) do
		if child ~= canvas then
			child:Hide()
		end
	end
	for _, region in ipairs({ jf.canvasContainer:GetRegions() }) do
		if region and region.GetObjectType and region:GetObjectType() == "FontString" then
			region:Hide()
		end
	end

	canvas:Show()
	PopulateFlowchartData()
	C_Timer.After(0, UpdateGraphHScroll)
end

local function HookQuestieJourney()
	if journeyHooked then
		return
	end
	local jf = _G.QuestieJourneyFrame
	local historyTab = _G.QuestieJourneyFrame_Tab_history
	local questsTab = _G.QuestieJourneyFrame_Tab_quests
	local qow = ImportQuestieModule("QuestieOptionsWindow")
	local jw = ImportQuestieModule("JourneyWindow")
	if not (jf and historyTab and qow and qow.CreateSideTab and jw) then
		return
	end
	journeyHooked = true

	flowchartTab = qow.CreateSideTab(jf, "flowchart", {
		title = "Quest Flowchart",
		titleIsTranslated = true,
		icon = "Interface\\AddOns\\QuestieFlowchart\\icon.png",
		iconCrop = 0.08,
	}, historyTab, function()
		if not flowchartActive then
			ShowFlowchartTab()
		end
	end)

	local function HookBuiltInTab(tabFrame, tabKey)
		if tabFrame and tabFrame.button then
			tabFrame.button:HookScript("OnClick", function()
				if flowchartActive then
					HideFlowchartTab()
					suppressJourneyHook = true
					jw.Show(tabKey)
					suppressJourneyHook = false
				end
			end)
		end
	end
	HookBuiltInTab(questsTab, "quests")
	HookBuiltInTab(historyTab, "history")

	local function OnJourneySwitch()
		if not suppressJourneyHook and flowchartActive then
			HideFlowchartTab()
		end
	end
	if jw.Show then
		hooksecurefunc(jw, "Show", OnJourneySwitch)
	end
	if jw.ShowQuests then
		hooksecurefunc(jw, "ShowQuests", OnJourneySwitch)
	end
	if jw.OpenLink then
		hooksecurefunc(jw, "OpenLink", OnJourneySwitch)
	end
end

function QuestieFlowchart_Toggle()
	local jw = ImportQuestieModule("JourneyWindow")
	local qj = GetJourneyModule()
	if not (jw and qj) then
		return
	end
	if jw.IsShown and jw.IsShown() and flowchartActive then
		jw.Hide()
		return
	end
	if not (jw.IsShown and jw.IsShown()) then
		suppressJourneyHook = true
		if qj.OpenTab then
			qj.OpenTab()
		else
			jw.Show()
		end
		suppressJourneyHook = false
	end
	HookQuestieJourney()
	ShowFlowchartTab()
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
		InitDB()
	elseif event == "PLAYER_ENTERING_WORLD" then
		C_Timer.After(1, function()
			local jw = ImportQuestieModule("JourneyWindow")
			if jw and jw.Show then
				hooksecurefunc(jw, "Show", function()
					C_Timer.After(0, HookQuestieJourney)
				end)
			end
			HookQuestieJourney()
		end)
	end
end)

SLASH_QUESTIEFLOWCHART1 = "/qflow"
SLASH_QUESTIEFLOWCHART2 = "/questieflowchart"
SlashCmdList.QUESTIEFLOWCHART = function()
	QuestieFlowchart_Toggle()
end
