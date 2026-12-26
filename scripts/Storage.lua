-- One save slot, one file. No client reads or writes local trail history.
local T=DTD
function T:historyPath()
    local info=g_currentMission.missionInfo
    if not info then return end
    local base=info.savegameDirectory or info.savegameDirectoryPath or g_currentMission.savegameDirectory
    local slot=tonumber(info.savegameIndex or info.savegameId)
    if (not base or base=="") and slot and slot>=1 and slot%1==0 and getUserProfileAppPath then
        base=getUserProfileAppPath().."savegame"..tostring(slot)
    end
    if not base or base=="" then return end
    local dir=base.."/modSettings"
    createFolder(dir)
    return dir.."/DynamicTerrainDegradation.xml",dir.."/DynamicFarmTrails.xml"
end

local function validInt(v,min,max)
    return v and v%1==0 and v>=min and v<=max
end

-- Pack numeric attributes into small, explicitly versioned tuples.
local function tuple(xml,key,n)
    local s=getXMLString(xml,key)
    if not s then return end
    local t={}
    for word in s:gmatch("%S+") do
        local v=tonumber(word)
        if not v or math.abs(v)>=1e12 or v~=v then return end
        t[#t+1]=v
    end
    if #t==n then return t end
end

-- Read the old preferences only to validate files from earlier versions.
-- Formats 4 and 5 share the same calendar and wear records.
local legacyLimits={
    [1]={5,2,5,5,2},
    [2]={5,5,5,2},
    [3]={5,5}
}
function T:readData(xml)
    local format=getXMLInt(xml,"trails#format")
    if validInt(format,6,9) then
        -- A numeric layer ID is only safe with the original map layout.
        local names=self.world.layerNames
        if getXMLInt(xml,"trails#layers")~=#names then return false end
        for index,name in ipairs(names) do
            if getXMLString(xml,"trails.layer("..(index-1)..")#name")~=name then return false end
        end
    elseif format~=4 and format~=5 then
        local limits=legacyLimits[format]
        if not limits then return false end
        local values=tuple(xml,"trails#options",#limits)
        if not values then return false end
        for i,v in ipairs(values) do if not validInt(v,1,limits[i]) then return false end end
    end
    local clock=tuple(xml,"trails#age",2)
    if not clock then return false end
    self.days,self.months=clock[1],clock[2]
    local size=getXMLInt(xml,"trails#size")
    if not validInt(size,0,10000000) then return false end
    -- A layer number is meaningful only for this map. Keep the cache local
    -- to this import. Never reuse a result when checking a live brush edit.
    local validated={}
    local function validTexture(text)
        if validated[text] then return true end
        if not self:validTexture(text) then return false end
        validated[text]=true
        return true
    end
    for idx=0,size-1 do
        local key="trails.cell("..idx..")"
        local v=tuple(xml,key.."#data",9)
        local kind=getXMLString(xml,key.."#kind")
        if not v or not validInt(v[1],-119999,119999) or not validInt(v[2],-119999,119999)
            or not validInt(v[3],-1,65535) or not validInt(v[4],(format>=7 and kind=="wild") and 0 or 1,25) or not validInt(v[5],0,112)
            or not validInt(v[8],0,15) or not validInt(v[9],0,1024)
            or (kind~="crop" and kind~="wild" and kind~="grass")
            or (kind=="wild")~=(v[3]==-1) or self.cells[T.id(v[1],v[2])] then return false end
        local c={i=v[1],j=v[2],ground=v[3],n=v[4],paint=v[5],days=v[6],months=v[7],
            kind=kind,fruit=getXMLString(xml,key.."#plant") or "",patches={}}
        if validInt(format,6,9) then
            if kind=="wild" then
                -- Older paths retain their original schedule until recovery.
                c.softness=getXMLInt(xml,key.."#softness") or T.neutral
                local extra=getXMLInt(xml,key.."#extraPasses") or 0
                if not validInt(c.softness,T.plantsOnly,1000) or not validInt(extra,0,format>=8 and T.maxPasses-25 or 15)
                    or (extra>0 and c.n~=25) or (c.softness==T.plantsOnly and c.paint>0) then return false end
                c.n=c.n+extra
            end
            c.original=getXMLString(xml,key.."#original")
            c.lastPaint=getXMLString(xml,key.."#lastPaint")
            c.unconfirmed=getXMLString(xml,key.."#unconfirmed")
            c.legacyPaint=getXMLInt(xml,key.."#legacyPaint")==1
            if c.unconfirmed and not validTexture(c.unconfirmed) then return false end
            if c.original or c.lastPaint or c.unconfirmed then
                if kind~="wild" or c.legacyPaint or not validTexture(c.original)
                    or not validTexture(c.lastPaint) then return false end
            elseif c.paint>0 and not c.legacyPaint then return false end
            if kind=="wild" and format>=7 then
                if format>=8 then
                    local due=getXMLString(xml,key.."#plantsUntil")
                    c.feather=tonumber(due)
                    if due and (not c.feather or not (math.abs(c.feather)<1e12) or v[9]==0
                        or not c.original or c.softness==T.plantsOnly) then return false end
                end
                local cover=getXMLString(xml,key.."#coverUntil")
                c.cover=tonumber(cover)
                if cover and not c.cover then return false end
                c.soil=getXMLInt(xml,key.."#soil")
                if c.soil and not self.world.soils[c.soil] then return false end
                if format==9 then
                    c.bonus=getXMLInt(xml,key.."#wearBonus")
                    if c.bonus and (not validInt(c.bonus,1,c.n*300) or c.softness==T.plantsOnly) then return false end
                    c.mud=getXMLInt(xml,key.."#mud")
                    if c.mud and (not self.world.muds[c.mud] or not c.original or not c.soil
                        or c.softness==T.plantsOnly) then return false end
                end
                if c.cover and (not c.original or not (math.abs(c.cover)<1e12) or not c.soil
                    or c.softness==T.plantsOnly) then return false end
                if c.n==0 and (c.paint~=0 or v[8]>0) then return false end
                c.checkedNeighbors=getXMLInt(xml,key.."#checkedNeighbors")==1
            elseif kind=="wild" and c.original and c.softness~=T.plantsOnly then
                -- Earlier builds could paint a full layer but leave the
                -- stage at zero while waiting for a fractional readback.
                local applied=self:soilIn(c.lastPaint)
                if applied and c.original~=c.lastPaint and c.paint==0 then
                    c.paint=T.stage(c.n,c.softness)
                end
                c.soil=applied or self:soilIn(c.original) or self.world.dirt
            end
        elseif c.paint>0 then
            c.legacyPaint=true
        end
        for j=0,v[9]-1 do
            local base=key..".change("..j..")"
            local name=getXMLString(xml,base.."#layer")
            local q=tuple(xml,base.."#data",6)
            if not name or not q or not validInt(q[1],0,31) or not validInt(q[2],1,16)
                or not validInt(q[3],0,4) or not validInt(q[4],1,65536)
                or not validInt(q[5],1,2^q[2]-1) or not validInt(q[6],0,2^q[2]-1) then return false end
            c.patches[j+1]={name=name,first=q[1],bits=q[2],part=q[3],count=q[4],before=q[5],after=q[6]}
        end
        self:insert(c)
        -- Early marks use the original count. At four passes a zero strength
        -- can also mean recovery has already cleared the visible tracks.
        if c.n>0 and c.softness~=T.plantsOnly and (v[8]>0 or (kind=="wild" and c.n<4)) then
            self.marks[T.id(c.i,c.j)]=T.treadPasses(T.wear(c),c.softness)
        end
    end
    -- Resolve cross-wheel anchors only after all terrain cells exist.
    local tracks=getXMLInt(xml,"trails#trackFormat")
    if tracks==1 or tracks==2 then
        local accepted,rejected=0,0
        for i,c in ipairs(self.order) do
            local data=getXMLString(xml,"trails.cell("..(i-1)..")#wearTracks")
            if data then
                if self:readWear(c.i,c.j,data,tracks) then accepted=accepted+1 else rejected=rejected+1 end
            end
        end
        print(string.format("[DTD] Wear Tracks loaded in %d cells. Skipped %d invalid records.",accepted,rejected))
    end
    if format==6 and self.world.span==2 then
        -- A neighboring wheel may have sampled dirt after the first wheel
        -- painted the same terrain vertex. Prefer the pre-paint snapshot.
        for _,c in ipairs(self.order) do
            if c.original and c.lastPaint~=c.original and c.paint>0 then
                local i,j=self:tile(c.i,c.j)
                for x=i,i+1 do
                    for z=j,j+1 do
                        local o=self.cells[T.id(x,z)]
                        if o and o.original==c.lastPaint and o.lastPaint==o.original then
                            o.original,o.soil=c.original,c.soil
                        end
                    end
                end
            end
        end
    end
    self:loadFleeting(xml)
    return true
end

function T:loadHistory()
    if not self.host then return true end
    local file,previous=self:historyPath()
    if not file then return false end
    -- Only read the former file when the new file is absent. Save to the new path.
    if not fileExists(file) then
        if not fileExists(previous) then return true end
        file=previous
    end
    local xml=loadXMLFile("DTDRead",file)
    local ok=false
    if xml and xml~=0 then ok=self:readData(xml); delete(xml) end
    if not ok then
        self.readOnly=true
        print("[DTD] Invalid trail history. Terrain edits and saves disabled for this session.")
    end
    return ok
end

-- Retain the format 6 tuple layout. Format 7 also permits zero direct passes.
-- Format 8 adds plant recovery dates and permits up to 50 passes.
-- Format 9 keeps wet wear and temporary mud separate from the dry layer.
local function savedStrength(passes)
    if not passes or passes<4 then return 0 end
    return math.min(15,1+math.floor(14*(passes-4)/16))
end

function T:save()
    if not self.active or not self.host or self.readOnly then return false end
    local file=self:historyPath()
    if not file then return false end
    local xml=createXMLFile("DTDWrite",file,"trails")
    if not xml or xml==0 then return false end
    self:finishWear()
    setXMLInt(xml,"trails#format",9)
    setXMLInt(xml,"trails#trackFormat",2)
    setXMLInt(xml,"trails#layers",#self.world.layerNames)
    for index,name in ipairs(self.world.layerNames) do
        setXMLString(xml,"trails.layer("..(index-1)..")#name",name)
    end
    setXMLString(xml,"trails#age",table.concat({self.days,self.months}," "))
    -- A save may immediately follow a brush stroke, before the next sweep.
    for i=#self.order,1,-1 do self:checkEdit(self.order[i]) end
    local recorded=0
    setXMLInt(xml,"trails#size",#self.order)
    for i,c in ipairs(self.order) do
        local key="trails.cell("..(i-1)..")"
        setXMLString(xml,key.."#kind",c.kind)
        local id=T.id(c.i,c.j)
        local lines=self.traces.cells[id] and self:packWear(c.i,c.j)
        if lines and lines~="" then
            setXMLString(xml,key.."#wearTracks",lines)
            recorded=recorded+1
        end
        if c.original then
            setXMLString(xml,key.."#original",c.original)
            setXMLString(xml,key.."#lastPaint",c.lastPaint)
            if c.unconfirmed then setXMLString(xml,key.."#unconfirmed",c.unconfirmed) end
        elseif c.legacyPaint then
            setXMLInt(xml,key.."#legacyPaint",1)
        end
        if c.fruit~="" then setXMLString(xml,key.."#plant",c.fruit) end
        if c.softness and c.softness~=T.neutral then setXMLInt(xml,key.."#softness",c.softness) end
        if c.bonus then setXMLInt(xml,key.."#wearBonus",c.bonus) end
        if c.mud then setXMLInt(xml,key.."#mud",c.mud) end
        if c.soil then setXMLInt(xml,key.."#soil",c.soil) end
        if c.feather then setXMLString(xml,key.."#plantsUntil",tostring(c.feather)) end
        if c.cover then setXMLString(xml,key.."#coverUntil",tostring(c.cover)) end
        if c.checkedNeighbors then setXMLInt(xml,key.."#checkedNeighbors",1) end
        if c.n>25 then setXMLInt(xml,key.."#extraPasses",c.n-25) end
        setXMLString(xml,key.."#data",table.concat({c.i,c.j,c.ground,math.min(25,c.n),c.paint,c.days,c.months,
            savedStrength(self.marks[id]),#c.patches}," "))
        for j,p in ipairs(c.patches) do
            local base=key..".change("..(j-1)..")"
            setXMLString(xml,base.."#layer",p.name)
            setXMLString(xml,base.."#data",table.concat({p.first,p.bits,p.part,p.count,p.before,p.after}," "))
        end
    end
    local recent=self:saveFleeting(xml)
    local result=saveXMLFile(xml)
    delete(xml)
    if result==false then
        print("[DTD] Failed to save trail history")
    else
        print(string.format("[DTD] Wear Tracks saved in %d cells.",recorded))
        print(string.format("[DTD] Fleeting Tracks saved. %d segments.",recent))
    end
    return result~=false
end
