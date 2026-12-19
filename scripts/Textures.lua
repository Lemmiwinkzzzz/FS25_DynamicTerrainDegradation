-- Ground paint is separate from the foliage density map. Snapshot all four
-- positions before writing any of them. Several positions can share a texel.
local T=DTD
local offsets={{.125,.125},{.125,.375},{.375,.125},{.375,.375}}
T.brushOffsets=offsets

-- Resolve the map's ground type once. Combined brushes name a group,
-- while the surface weights refer to its individual paintable members.
local function key(name)
    return (name:lower():gsub("[ _%-]",""):gsub("%d+$",""))
end

local excluded={"road","asphalt","gravel","stone","concrete","pave","rock","cobble",
    "brick","pebble","track","animal","tile","grass","moss","leaf","leaves","snow","water"}
local function unsuitable(name)
    for _,word in ipairs(excluded) do
        if name:find(word,1,true) then return true end
    end
    return false
end

local soilTypes={dirt=true,soil=true,earth=true,loam=true,clay=true,sand=true}
local function soilName(name)
    -- Restrict the name fallback to specific soil names. A substring match
    -- alone would turn grassDirtPatchyDry into a source of soil.
    if soilTypes[name] or name=="mudlight" or name=="muddark" then return true end
    for _,prefix in ipairs({"forest","red","brown","dark","light","dry","sandy","black"}) do
        if name:sub(1,#prefix)==prefix and soilTypes[name:sub(#prefix+1)] then return true end
    end
    return false
end

local function members(w,id)
    if w.paintable[id] then return {id} end
    local list={}
    if w.groups[id] and getTerrainLayerSubLayer then
        for index=0,w.groups[id]-1 do
            local sub=getTerrainLayerSubLayer(w.root,id,index)
            if w.paintable[sub] then list[#list+1]=sub end
        end
    end
    return list
end

local function mapSoils(w)
    local manager=g_groundTypeManager
    local mappings=manager and manager.groundTypeMappings or {}
    local blocked={}
    local dirt,declared
    for typeName,entry in pairs(mappings) do
        if type(typeName)=="string" and type(entry)=="table" and type(entry.layerName)=="string" then
            local id=w.byLayerName[entry.layerName:lower()]
            local kind=key(typeName)
            if typeName:lower()=="dirt" then dirt,declared=id,true end
            for _,sub in ipairs(members(w,id)) do
                if unsuitable(kind) or unsuitable(key(entry.layerName)) then
                    blocked[sub]=true
                elseif soilTypes[kind] then
                    w.soils[sub]=true
                end
            end
        end
    end
    -- Never substitute an unrelated layer for a broken explicit mapping.
    if not declared and manager and manager.getTerrainLayerByType then
        local ok,id=pcall(manager.getTerrainLayerByType,manager,"dirt")
        if ok and type(id)=="number" and w.layerNames[id+1] then dirt=id end
    end
    if not declared and not dirt then dirt=w.byLayerName.dirt end
    for _,id in ipairs(w.layers) do
        local name=key(w.layerNames[id+1])
        if blocked[id] or unsuitable(name) then
            blocked[id],w.soils[id]=true,nil
        elseif soilName(name) then
            w.soils[id]=true
        end
    end
    -- Keep one stable base across the whole map, in the map author's order.
    if dirt and not unsuitable(key(w.layerNames[dirt+1])) then
        for _,id in ipairs(members(w,dirt)) do
            if not blocked[id] then
                w.dirt=w.dirt or id
                w.soils[id]=true
            end
        end
    end
end

-- Use only paintable map layers. Prefer an explicit mud mapping and
-- preserve the map author's member order for a combined brush.
local mudNames={mud=1,animalmud=2,muddark=3,mudlight=4}
local function mapMud(w)
    local mappings=g_groundTypeManager and g_groundTypeManager.groundTypeMappings or {}
    local blocked={}
    local mapped={}
    for name,entry in pairs(mappings) do
        if type(name)=="string" and type(entry)=="table" and type(entry.layerName)=="string" then
            local kind=key(name)
            local id=w.byLayerName[entry.layerName:lower()]
            if mudNames[kind] then
                if id then mapped[id]=math.min(mapped[id] or 5,mudNames[kind]) end
            elseif unsuitable(kind) then
                for _,sub in ipairs(members(w,id)) do blocked[sub]=true end
            end
        end
    end
    local best
    for i,name in ipairs(w.layerNames) do
        local id=i-1
        local kind=key(name)
        local rank=mapped[id] or (mudNames[kind] and 4+mudNames[kind])
        if rank and (kind=="animalmud" or not unsuitable(kind)) then
            if not w.groups[id] then rank=rank+.5 end
            for _,sub in ipairs(members(w,id)) do
                local child=key(w.layerNames[sub+1])
                if not blocked[sub] and (child=="animalmud" or not unsuitable(child)) then
                    w.muds[sub]=true
                    if not best or rank<best then best,w.mud=rank,sub end
                end
            end
        end
    end
    if w.mud then
        print(string.format("[DTD] Map mud %s (layer %d).",w.layerNames[w.mud+1],w.mud))
    else
        print("[DTD] No suitable map mud. Wet paths use the selected soil.")
    end
end

-- Each peer reads the map palette once for the first impression. The host
-- supplies the colors for counted passes, including the late join snapshot.
-- Keep the path on the mission. The map listener can run after loadMap.
if BaseMission and BaseMission.loadMap then
    BaseMission.loadMap=Utils.overwrittenFunction(BaseMission.loadMap,function(mission,original,filename,...)
        mission.dtdSceneFilename=filename
        return original(mission,filename,...)
    end)
end

local function layerPalette(xml)
    local root="i3D.Scene.TerrainTransformGroup.Layers"
    local schema=root..".LayerAttributes.LayerAttribute(0)"
    -- Only interpret the first three attributes if their layout is explicit.
    if xml:getString(schema.."#name")~="color" or xml:getString(schema.."#type")~="float_linearRGB" then
        return nil
    end
    local palette={}
    local index=0
    while true do
        local path=root..".Layer("..index..")"
        if not xml:hasProperty(path) then break end
        local name=xml:getString(path.."#name")
        local data=xml:getString(path.."#attributes")
        if name and data then
            local r,g,b=data:match("^%s*(%S+)%s+(%S+)%s+(%S+)")
            r,g,b=tonumber(r),tonumber(g),tonumber(b)
            if r and g and b and r>=0 and r<=1 and g>=0 and g<=1 and b>=0 and b<=1 then
                palette[name:lower()]={r,g,b}
            end
        end
        index=index+1
    end
    return palette
end

local function loadColors(self,w)
    if not self.palette then
        local file=g_currentMission.dtdSceneFilename
        local colors
        if type(file)=="string" and file~="" and XMLFile and XMLFile.load then
            local opened,xml=pcall(XMLFile.load,"DTDMapColors",file)
            if opened and xml then
                local ok,result=pcall(layerPalette,xml)
                xml:delete()
                if ok then colors=result end
            end
        end
        self.palette=colors or {}
    end
    local count=0
    w.colors={}
    for _,id in ipairs(w.layers) do
        local color=(w.soils[id] or w.muds[id]) and self.palette[w.layerNames[id+1]:lower()]
        if color then
            w.colors[id]=color
            count=count+1
        end
    end
    if w.colors[w.dirt] then
        print(string.format("[DTD] Tread colors loaded for %d soil layers. Base %s.",count,w.layerNames[w.dirt+1]))
    else
        print("[DTD] No map dirt RGB. FS25 wheel color supplies the soil tint.")
    end
end

function T:mapTextures(w)
    -- Standard 1 m maps share one vertex across four half-metre cells.
    -- Use independent cells when the grid is smaller or unknown.
    w.span=getTerrainHeightmapUnitSize and getTerrainHeightmapUnitSize(w.root)==1 and 2 or 1
    w.layers,w.layerNames,w.paintable={},{},{}
    w.muds,w.mud={},nil
    w.groups,w.byLayerName,w.soils,w.dirt={},{},{},nil
    if not getTerrainNumOfLayers or not getTerrainLayerName then return end
    for id=0,getTerrainNumOfLayers(w.root)-1 do
        local name=getTerrainLayerName(w.root,id) or ""
        w.layerNames[id+1]=name
        if name~="" then w.byLayerName[name:lower()]=id end
        local count=getTerrainLayerNumOfSubLayers and getTerrainLayerNumOfSubLayers(w.root,id) or 0
        if count<=1 then
            w.layers[#w.layers+1]=id
            w.paintable[id]=true
        else
            w.groups[id]=count
        end
    end
    mapSoils(w)
    mapMud(w)
    loadColors(self,w)
    if w.dirt then
        print(string.format("[DTD] Map dirt %s (layer %d), %d readable layer candidates",w.layerNames[w.dirt+1],w.dirt,#w.layers))
    else
        print("[DTD] No map dirt fallback. Only observed soils can paint.")
    end
end

-- Sparse, sorted layer IDs. Repeated samples share one encoding on disk
-- and on the wire. No floating point coordinates are needed.
local function pack(samples)
    local parts={}
    for i,row in ipairs(samples) do
        local words={}
        for j=1,#row,2 do words[#words+1]=row[j]..":"..row[j+1] end
        parts[i]=table.concat(words,",")
    end
    if parts[1]==parts[2] and parts[1]==parts[3] and parts[1]==parts[4] then return parts[1] end
    return table.concat(parts,"/")
end

local function unpackSamples(w,s)
    if type(s)~="string" or #s>4096 then return end
    local samples={}
    for part in s:gmatch("[^/]+") do
        local row={}
        local last=-1
        for key,weight in part:gmatch("(%d+):(%d+)") do
            local id,value=tonumber(key),tonumber(weight)
            if id<=last or not w.paintable[id] or value<1 or value>255 then return end
            row[#row+1],row[#row+2]=id,value
            last=id
        end
        if #row==0 then return end
        samples[#samples+1]=row
    end
    if #samples==1 then
        for i=2,4 do samples[i]=samples[1] end
    end
    if #samples==4 and pack(samples)==s then return samples end
end

function T:validTexture(s)
    return unpackSamples(self.world,s)~=nil
end

local function position(self,c,i)
    local x,z=c.i*.5+offsets[i][1],c.j*.5+offsets[i][2]
    return x,self:height(x,z),z
end

local function read(self,c,only)
    local w=self.world
    if not getTerrainLayerAtWorldPos then return nil,"missing layer reader" end
    local samples={}
    for i=only or 1,only or 4 do
        local x,y,z=position(self,c,i)
        local row,total,maxWeight,missing={},0,0,nil
        for _,id in ipairs(w.layers) do
            local value=getTerrainLayerAtWorldPos(w.root,id,x,y,z)
            if value==nil then
                missing=id
            elseif type(value)~="number" or value~=value or value<0 or value>255 then
                return nil,"invalid weight on layer "..id
            elseif value>0 then
                maxWeight=math.max(maxWeight,value)
                row[#row+1],row[#row+2]=id,value
                total=total+value
                if value==255 then break end
            end
        end
        if total==0 then return nil,"no nonzero layer weights" end
        -- Missing inactive layers are safe only when the known weights
        -- already account for a complete surface.
        if missing and math.abs(total-1)>.0001 and total~=128 and total~=255 then
            return nil,"incomplete weights at layer "..missing
        end
        local scale=maxWeight<=1 and 255/total or 1
        for j=2,#row,2 do row[j]=math.max(1,math.floor(row[j]*scale+.5)) end
        samples[i]=row
    end
    return samples
end

-- Each raw palette color needs one packed Int32. A missing map color uses the
-- native wheel RGB (-1). A field without a soil selection keeps blend zero.
T.nativeTint=-1
local function channel(value)
    return math.min(1023,math.floor(value*1023+.5))
end

local function packColor(r,g,b)
    return channel(r)*1048576+channel(g)*1024+channel(b)
end

-- A selection is a map layer ID. Zero is a valid ID.
function T:soilIn(snapshot)
    if snapshot then
        local id=tonumber(snapshot:match("^(%d+):255$"))
        if id then return self.world.soils[id] and id or nil end
    end
    local rows=snapshot and unpackSamples(self.world,snapshot)
    if not rows then return end
    for _,row in ipairs(rows) do
        if #row==2 and self.world.soils[row[1]] then return row[1] end
    end
end

local memoryRadius=50/.5 -- half-metre cells
function T:remembered(root,i,j)
    local m=self.soilMemory[root]
    if m and (i-m.i)^2+(j-m.j)^2<=memoryRadius^2 then return m.id end
end

function T:observe(root,c,snapshot)
    -- Never extend the range by picking up our own applied dirt.
    if not root or c.softness==T.plantsOnly or c.legacyPaint or c.unconfirmed
        or (c.original and c.original~=snapshot) then return end
    local id=self:soilIn(snapshot)
    if id then self.soilMemory[root]={i=c.i,j=c.j,id=id} end
    return id
end

-- Keep the original dirt choice separate from temporary mud. A wheel
-- on natural mud can keep its local variant instead of the map default.
function T:mudFor(c)
    local w=self.world
    if not w.mud then return end
    local localId=c.original and tonumber(c.original:match("^(%d+):255$"))
    return w.muds[localId] and localId or w.mud
end

function T:needsMud(c)
    return self.wet and not c.mud and self.world.mud~=nil
end

-- Send unscaled colors once. A weather change then needs no cell updates.
local function tints(w,id,mud)
    local colors=w.colors or {}
    local rgb=colors[id] or colors[w.dirt]
    local wet=colors[mud]
    local dry=rgb and packColor(rgb[1],rgb[2],rgb[3]) or T.nativeTint
    local dark=wet and packColor(wet[1],wet[2],wet[3])
    if dark==dry then dark=nil end
    return dry,dark
end

function T:treadColors(k)
    if not self.host then return self.remoteColors[k],self.remoteMud[k] end
    local c=self.cells[k]
    if c and c.kind=="wild" then return tints(self.world,c.soil,self:mudFor(c)) end
end

local function unpackColor(color)
    return math.floor(color/1048576)/1023,math.floor(color/1024)%1024/1023,color%1024/1023
end

function T:treadColor(k,x,z,preview)
    local color,mudColor
    if preview then
        if not preview.color then
            local c=self.cells[k]
            local id=c and c.soil
            local mud=c and self:mudFor(c) or self.world.mud
            if not id then
                local rows=read(self,preview,1)
                local row=rows and rows[1]
                local layer=row and #row==2 and row[1]
                if self.world.muds[layer] then mud=layer end
                id=self.world.soils[layer] and layer
                    or (preview.opposite and self:oppositeSoil(nil,preview.opposite))
                    or self:remembered(preview.root,preview.i,preview.j)
            end
            preview.color,preview.mudColor=tints(self.world,id,mud)
        end
        color,mudColor=preview.color,preview.mudColor
    else
        color,mudColor=self:treadColors(k)
    end
    if color==nil then return nil,nil,nil,0 end
    -- If both soil RGB sources are missing, use the native wheel color
    -- at its original dry brightness. Scale it with moisture thereafter.
    local r,g,b,native=0,0,0,nil
    local factor=self.rgbFactor
    if color==T.nativeTint then
        native=factor/.75
    else
        r,g,b=unpackColor(color)
    end
    if mudColor and self.mudBlend>0 then
        local mr,mg,mb=unpackColor(mudColor)
        local f=self.mudBlend
        r,g,b=r+(mr-r)*f,g+(mg-g)*f,b+(mb-b)*f
        if native then native=native*(1-f) end
    end
    return r*factor,g*factor,b*factor,self.soilBlend,native
end

local function same(a,b,tolerance)
    if not a or not b then return false end
    for i,row in ipairs(a) do
        local other=b[i]
        if #row~=#other then return false end
        for j=1,#row,2 do
            if row[j]~=other[j] or math.abs(row[j+1]-other[j+1])>(tolerance or 1) then return false end
        end
    end
    return true
end

-- Every paint operation selects exactly one material per sample. Never
-- approximate a saved multi-layer surface with a partial brush stroke.
local function binary(rows)
    for _,row in ipairs(rows) do
        if #row~=2 or row[2]~=255 then return false end
    end
    return true
end

-- A full byte weight already accounts for the entire sample. Verify all
-- four corners. Normalized weights, mixed surfaces and edits use read().
local function unchanged(self,c,texture)
    if not texture or not getTerrainLayerAtWorldPos then return false end
    local id=tonumber(texture:match("^(%d+):255$"))
    if not id or not self.world.paintable[id] then return false end
    for index=1,4 do
        local x,y,z=position(self,c,index)
        if getTerrainLayerAtWorldPos(self.world.root,id,x,y,z)~=255 then return false end
    end
    return true
end

local function apply(self,c,target,current)
    if same(target,current) then return current end
    if not binary(target) then return end
    self.paintRevision=(self.paintRevision or 0)+1
    for i,row in ipairs(target) do
        if current[i][1]~=row[1] or #current[i]~=2 then
            local x,y,z=position(self,c,i)
            setTerrainLayerAtWorldPos(self.world.root,row[1],x,y,z,255)
        end
    end
    -- For a uniform brush, four full weights verify the entire write.
    if unchanged(self,c,pack(target)) then return target end
    return read(self,c)
end

local function pending(self,c,reason)
    c.retryPaint=self.tick+5000
    if not self.paintWarning then
        print(string.format("[DTD] Cannot verify terrain texture at (%d,%d). %s. Retaining history for retry.",c.i,c.j,reason or "Missing paint layer or writer"))
        self.paintWarning=true
    end
    return nil
end

-- Test the same four positions before counting a pass, changing plants or
-- restoring paint. A failed read is not evidence of a landscaping edit.
local function matchesHistory(w,c,current,encoded)
    return encoded==c.lastPaint or same(current,unpackSamples(w,c.lastPaint))
        or (c.unconfirmed~=nil and same(current,unpackSamples(w,c.unconfirmed),2))
end

function T:inspectTexture(c)
    if unchanged(self,c,c.lastPaint) then return true,c.lastPaint,false end
    local current=read(self,c)
    if not current then return nil,nil,true end
    local encoded=pack(current)
    return not c.lastPaint or matchesHistory(self.world,c,current,encoded),encoded,true
end

function T:tile(i,j)
    if self.world.span==2 then return i-(i+1)%2,j-(j+1)%2 end
    return i,j
end

-- All claimants release a shared paint position before its original returns.
function T:sharedPaint(c,active)
    if self.world.span==1 then return end
    local i,j=self:tile(c.i,c.j)
    for x=i,i+1 do
        for z=j,j+1 do
            local other=self.cells[T.id(x,z)]
            if other and other~=c and other.kind=="wild" and other.original and not other.edited
                and (not active or other.paint>0 or (other.cover or 0)>self.months+1e-6) then
                if other.lastPaint==c.lastPaint then return other end
            end
        end
    end
end

function T:capture(c,baseline)
    c.original,c.lastPaint=baseline,baseline
    local shared=self:sharedPaint(c,true)
    if shared and c.softness~=T.plantsOnly then
        c.original,c.soil,c.softness=shared.original,shared.soil,shared.softness
        self:setMud(c,shared.mud)
    end
end

local function paintable(self,c,roadChecked)
    local i,j=self:tile(c.i,c.j)
    for x=i,i+self.world.span-1 do
        for z=j,j+self.world.span-1 do
            if roadChecked and x==c.i and z==c.j then
                local g,softness=self:brushSurface(x,z,c.softness)
                if g~=-1 or softness==T.plantsOnly then return false end
            else
                local g,softness=self:ground(x,z,true)
                if g~=-1 or softness==T.plantsOnly then return false end
                local plant,_,unknown=self:plant(x,z)
                if unknown or (plant and not plant.grass) then return false end
            end
        end
    end
    return true
end

local function syncTile(self,c,before)
    if self.world.span==1 then return end
    local i,j=self:tile(c.i,c.j)
    for x=i,i+1 do
        for z=j,j+1 do
            local o=self.cells[T.id(x,z)]
            if o and o~=c and o.kind=="wild" and o.lastPaint==before then
                o.lastPaint,o.original,o.soil=c.lastPaint,c.original,c.soil
                self:setMud(o,c.mud)
            end
        end
    end
end

-- Stage IDs are retained for save compatibility. They never set brush strength.
function T:paintCell(c,stage,traffic,drying,roadChecked)
    if not self.host then return false end
    if c.legacyPaint then return stage<=c.paint end
    if c.retryPaint and self.tick<c.retryPaint then return nil end
    local w=self.world
    if stage>0 and (not c.soil or not c.original) then return nil end
    local held=(c.cover or 0)>self.months+1e-6
    local shared=self:sharedPaint(c,true)
    if stage==0 and (held or shared or (c.lastPaint==c.original and not c.unconfirmed and not c.mud)) then
        return self:inspectTexture(c)
    end
    if c.softness==T.plantsOnly or not paintable(self,c,roadChecked) then
        if stage>0 and c.paint==0 and not drying then return nil end
        return false
    end
    if not setTerrainLayerAtWorldPos then return pending(self,c) end
    -- A verified, unchanged road only needs a new expiry. Require the same
    -- soil, mud and shared paint state. Keep all retry and edit checks.
    local before=c.lastPaint
    if roadChecked and held and not c.retryPaint and not c.unconfirmed
        and not self:needsMud(c) and (not shared or (shared.soil==c.soil and shared.mud==c.mud))
        and before==(c.mud or c.soil)..":255" and c.original:match("^%d+:255$") then
        return true
    end
    local current,reason
    if unchanged(self,c,before) then
        current=unpackSamples(w,before)
    else
        current,reason=read(self,c)
        if not current then return pending(self,c,reason) end
        before=pack(current)
        if not matchesHistory(w,c,current,before) then return false end
    end
    local original=unpackSamples(w,c.original)
    if not original or not binary(original) then return pending(self,c,"Unsupported saved surface") end
    if shared and shared.soil then c.soil=shared.soil end
    local mud
    if stage>0 and not drying then
        mud=c.mud or (shared and shared.mud)
        if traffic and self.wet then mud=mud or self:mudFor(c) end
    end
    local layer=mud or c.soil
    local target=stage>0 and unpackSamples(w,layer..":255") or original
    if not target then return pending(self,c,"Invalid soil layer") end
    local result=apply(self,c,target,current)
    if not result then
        c.unconfirmed=pack(target)
        if mud then self:setMud(c,mud) end
        return pending(self,c,"No readback after paint")
    end
    c.lastPaint=pack(result)
    local changed=before~=c.lastPaint or c.unconfirmed
    c.unconfirmed=nil
    local verified=same(result,target)
    local previous=c.mud
    if verified then self:setMud(c,mud) end
    if changed or previous~=c.mud then syncTile(self,c,before) end
    if changed then
        self:emit({kind=3,i=c.i,j=c.j,texture=c.lastPaint})
    end
    if not verified then
        return pending(self,c,"Requested "..pack(target)..", read "..c.lastPaint)
    end
    local material=mud and "mud" or "dirt"
    if stage>0 and changed and not w[material.."Confirmed"] then
        print(string.format("[DTD] Verified %s layer %d. Before %s, after %s",material,layer,before,c.lastPaint))
        w[material.."Confirmed"]=true
    end
    c.retryPaint=nil
    return true
end

-- Send a late joiner only the material still present on the host's map.
function T:currentTexture(c,observed)
    if not c.lastPaint or c.lastPaint==c.original or self:ground(c.i,c.j)~=-1 then return end
    -- Reuse only a sample from the same operation. Never send unconfirmed dirt.
    if observed==c.lastPaint or (observed and same(unpackSamples(self.world,observed),
            unpackSamples(self.world,c.lastPaint))) then return c.lastPaint end
end

function T:receiveTexture(c)
    if self.host or not setTerrainLayerAtWorldPos then return end
    -- FS25 may have already sent the same material with the map.
    if unchanged(self,c,c.texture) or not paintable(self,c) then return end
    local target=unpackSamples(self.world,c.texture)
    local current=target and read(self,c)
    if current then apply(self,c,target,current) end
end
