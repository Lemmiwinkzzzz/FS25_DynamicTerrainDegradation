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

-- Validate the complete original tuple before folding the two pass counts
-- into one. The old off-field count becomes the common wear threshold.
local layouts={
    [1]={5,2,5,5,2}, -- passes, mode, field passes, recovery, treads
    [2]={5,5,5,2},   -- passes, field passes, recovery, treads
    [3]=T.limits
}
function T:readData(xml)
    local format=getXMLInt(xml,"trails#format")
    local limits=layouts[format]
    if not limits then return false end
    local settings=tuple(xml,"trails#options",#limits)
    local clock=tuple(xml,"trails#age",2)
    if not clock or not settings then return false end
    for i,v in ipairs(settings) do if not validInt(v,1,limits[i]) then return false end end
    if format<3 then settings={settings[1],settings[#settings-1]} end
    local zones={}
    local nz=getXMLInt(xml,"trails#zones")
    if not validInt(nz,0,64) then return false end
    for i=1,nz do
        local key="trails.zone("..(i-1)..")"
        local zone={name=getXMLString(xml,key.."#name"),points={}}
        local n=getXMLInt(xml,key.."#size")
        if not zone.name or not validInt(n,3,128) then return false end
        local coords=tuple(xml,key.."#points",2*n)
        if not coords then return false end
        for a=1,2*n,2 do zone.points[#zone.points+1]={x=coords[a],z=coords[a+1]} end
        if not T.validPolygon(zone.points) then return false end
        zones[i]=zone
    end
    self:setZones(zones)
    self.settings=settings
    self.days,self.months=clock[1],clock[2]
    local size=getXMLInt(xml,"trails#size")
    if not validInt(size,0,10000000) then return false end
    for idx=0,size-1 do
        local key="trails.cell("..idx..")"
        local v=tuple(xml,key.."#data",9)
        local kind=getXMLString(xml,key.."#kind")
        if not v or not validInt(v[1],-119999,119999) or not validInt(v[2],-119999,119999)
            or not validInt(v[3],-1,65535) or not validInt(v[4],1,25) or not validInt(v[5],0,112)
            or not validInt(v[8],0,15) or not validInt(v[9],0,1024)
            or (kind~="crop" and kind~="wild" and kind~="grass")
            or (kind=="wild")~=(v[3]==-1) or self.cells[T.id(v[1],v[2])] then return false end
        local c={i=v[1],j=v[2],ground=v[3],n=v[4],paint=v[5],days=v[6],months=v[7],
            kind=kind,fruit=getXMLString(xml,key.."#plant") or "",patches={}}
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
        if v[8]>0 then self.marks[T.id(c.i,c.j)]=v[8] end
    end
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

function T:save()
    if not self.active or not self.host or self.readOnly then return false end
    local file=self:historyPath()
    if not file then return false end
    local xml=createXMLFile("DTDWrite",file,"trails")
    if not xml or xml==0 then return false end
    setXMLInt(xml,"trails#format",3)
    setXMLString(xml,"trails#options",table.concat(self.settings," "))
    setXMLString(xml,"trails#age",table.concat({self.days,self.months}," "))
    setXMLInt(xml,"trails#zones",#self.zones)
    for i,z in ipairs(self.zones) do
        local key="trails.zone("..(i-1)..")"
        local v={}
        for _,p in ipairs(z.points) do v[#v+1]=p.x; v[#v+1]=p.z end
        setXMLString(xml,key.."#name",z.name)
        setXMLInt(xml,key.."#size",#z.points)
        setXMLString(xml,key.."#points",table.concat(v," "))
    end
    setXMLInt(xml,"trails#size",#self.order)
    for i,c in ipairs(self.order) do
        local key="trails.cell("..(i-1)..")"
        setXMLString(xml,key.."#kind",c.kind)
        if c.fruit~="" then setXMLString(xml,key.."#plant",c.fruit) end
        setXMLString(xml,key.."#data",table.concat({c.i,c.j,c.ground,c.n,c.paint,c.days,c.months,
            self.marks[T.id(c.i,c.j)] or 0,#c.patches}," "))
        for j,p in ipairs(c.patches) do
            local base=key..".change("..(j-1)..")"
            setXMLString(xml,base.."#layer",p.name)
            setXMLString(xml,base.."#data",table.concat({p.first,p.bits,p.part,p.count,p.before,p.after}," "))
        end
    end
    local result=saveXMLFile(xml)
    delete(xml)
    if result==false then print("[DTD] Failed to save trail history") end
    return result~=false
end
