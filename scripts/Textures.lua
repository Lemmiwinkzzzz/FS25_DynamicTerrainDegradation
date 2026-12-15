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
    if not w.dirt then return end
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
    for id in pairs(w.soils) do
        local color=self.palette[w.layerNames[id+1]:lower()]
        if color then
            w.colors[id]=color
            count=count+1
        end
    end
    if w.colors[w.dirt] then
        print(string.format("[DTD] Tread colors loaded for %d soil layers. Base %s.",count,w.layerNames[w.dirt+1]))
    else
        print("[DTD] No map dirt RGB. FS25 wheel color supplies the 20% tint.")
    end
end

function T:mapTextures(w)
    w.layers,w.layerNames,w.paintable={},{},{}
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
    loadColors(self,w)
    if w.dirt then
        print(string.format("[DTD] Map dirt %s (layer %d), %d readable layer candidates",w.layerNames[w.dirt+1],w.dirt,#w.layers))
    else
        print("[DTD] No suitable map dirt layer. Vegetation wear remains active.")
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

local function sum(row)
    local total=0
    for j=2,#row,2 do total=total+row[j] end
    return total
end

-- Allocate 75% of added wear to eligible soil under the tire and 25% to
-- map dirt. Use the original sample and ignore layers below five percent.
local function wearWeights(w,row,total,amount)
    local soil=0
    for j=1,#row,2 do
        if w.soils[row[j]] and row[j+1]*20>=total then soil=soil+row[j+1] end
    end
    if soil==0 then return {[w.dirt]=amount} end
    local share=math.floor(amount*3/4+.5)
    local weights={[w.dirt]=amount-share}
    local accumulated,allocated=0,0
    for j=1,#row,2 do
        local id,value=row[j],row[j+1]
        if w.soils[id] and value*20>=total then
            accumulated=accumulated+value
            local nextWeight=math.floor(accumulated*share/soil+.5)
            weights[id]=(weights[id] or 0)+nextWeight-allocated
            allocated=nextWeight
        end
    end
    return weights
end

-- A uniform cell needs one packed Int32. A missing map color uses the
-- native wheel RGB (-1). A field without a soil selection keeps blend zero.
local SOIL_BLEND=.20
T.nativeTint=-1
local function channel(value)
    return math.min(1023,math.floor(value*1023+.5))
end

local function packColor(r,g,b)
    return channel(r)*1048576+channel(g)*1024+channel(b)
end

local function dirtColor(w)
    local rgb=w.colors and w.colors[w.dirt]
    if not rgb then return T.nativeTint end
    return packColor(rgb[1],rgb[2],rgb[3])
end

local function sampleColor(w,row,paint)
    if not row then return dirtColor(w) end
    local total=sum(row)
    local amount=math.min(total,paint)
    local r,g,b=0,0,0
    -- Use the same layer allocation and rounding as the actual paint stroke.
    for id,weight in pairs(wearWeights(w,row,total,amount)) do
        if weight>0 then
            local rgb=w.colors[id]
            if not rgb then return dirtColor(w) end
            r,g,b=r+rgb[1]*weight,g+rgb[2]*weight,b+rgb[3]*weight
        end
    end
    return packColor(r/amount,g/amount,b/amount)
end

function T:treadColors(k)
    if not self.host then return self.remoteColors[k] end
    local w,c=self.world,self.cells[k]
    if not c or c.kind~="wild" then return end
    if not w.colors or not w.colors[w.dirt] or not c.original then return dirtColor(w) end
    local paint=c.paint>0 and c.paint or self.firstPaint
    if c.tintPaint~=paint or c.tintPalette~=w.colors then
        local original=unpackSamples(w,c.original)
        if not original then return dirtColor(w) end
        local colors={}
        for i,row in ipairs(original) do colors[i]=sampleColor(w,row,paint) end
        if colors[1]==colors[2] and colors[1]==colors[3] and colors[1]==colors[4] then
            colors=colors[1]
        end
        c.tintColors,c.tintPaint,c.tintPalette=colors,paint,w.colors
    end
    return c.tintColors
end

function T:treadColor(k,x,z,preview)
    -- Same x-major order as offsets, including negative world coordinates.
    local index=1+2*(math.floor(x*4)%2)+math.floor(z*4)%2
    local color
    if preview then
        local w=self.world
        if preview.index~=index then
            -- Read only the sample under the tire before host confirmation.
            local rows=w.colors and w.colors[w.dirt] and read(self,preview,index)
            preview.color=sampleColor(w,rows and rows[index],self.firstPaint)
            preview.index=index
        end
        color=preview.color
    else
        local colors=self:treadColors(k)
        color=type(colors)=="table" and colors[index] or colors
    end
    if color==nil then return nil,nil,nil,0 end
    if color==T.nativeTint then return nil,nil,nil,SOIL_BLEND end
    return math.floor(color/1048576)/1023,math.floor(color/1024)%1024/1023,color%1024/1023,SOIL_BLEND
end

-- Derive every stage from the untouched surface, including natural dirt.
-- Rounding cumulative weights keeps the total constant.
local function blend(w,original,strength)
    if strength==0 then return original end
    local samples={}
    for i,row in ipairs(original) do
        local total=sum(row)
        local amount=math.min(total,strength)
        local weights=wearWeights(w,row,total,amount)
        local start,prev=0,0
        for j=1,#row,2 do
            start=start+row[j+1]
            local nextWeight=math.floor(start*(total-amount)/total+.5)
            weights[row[j]]=(weights[row[j]] or 0)+nextWeight-prev
            prev=nextWeight
        end
        local target={}
        for _,id in ipairs(w.layers) do
            local value=weights[id]
            if value and value>0 then target[#target+1],target[#target+2]=id,value end
        end
        samples[i]=target
    end
    return samples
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

-- Rebuild from a full base coat. Later coats use the fraction of the
-- accumulated blend, so reducing dirt never depends on a zero-strength brush.
local function write(self,c,target,current,direct,brushLimit,reverse)
    local root=self.world.root
    for i,row in ipairs(target) do
        local x,y,z=position(self,c,i)
        local full=math.min(brushLimit or 255,sum(row))
        if direct then
            -- Also support independent layer weights. Clear only extras.
            local wanted={}
            for j=1,#row,2 do wanted[row[j]]=true end
            for j=1,#current[i],2 do
                local id=current[i][j]
                if not wanted[id] then setTerrainLayerAtWorldPos(root,id,x,y,z,0) end
            end
        end
        -- A later grass coat can cover the dirt if the engine clamps the
        -- paint strength. Finish with the actual dirt layer, regardless of ID.
        local accumulated,dirt=0,self.world.dirt
        local dirtValue
        for index=1,#row,2 do
            local j=reverse and #row-index or index
            local value=row[j+1]
            if row[j]==dirt then
                dirtValue=value
            else
                accumulated=accumulated+value
                if not direct then value=math.floor(full*value/accumulated+.5) end
                setTerrainLayerAtWorldPos(root,row[j],x,y,z,value)
            end
        end
        if dirtValue then
            local value=direct and dirtValue or math.floor(full*dirtValue/(accumulated+dirtValue)+.5)
            setTerrainLayerAtWorldPos(root,dirt,x,y,z,value)
        end
    end
end

local function apply(self,c,target,current)
    if same(target,current) then return current end
    local w=self.world
    write(self,c,target,current,false,w.brushLimit)
    local result=read(self,c)
    -- Normalized readers can hide a brush with a different maximum.
    -- Only remember a scale when the complete blend can be read back.
    if result and not same(target,result) and not w.brushLimit and sum(target[1])>=254 then
        write(self,c,target,result,false,128)
        result=read(self,c)
        if same(target,result,2) then w.brushLimit=128 end
    end
    if result and sum(target[1])>=254 and not same(target,result,w.brushLimit and 2) then
        -- An alternate order can retain a small component lost to rounding.
        write(self,c,target,result,false,w.brushLimit or 128,true)
        result=read(self,c)
        if same(target,result,2) then w.brushLimit=128 end
    end
    if result and not same(target,result,w.brushLimit and 2) then
        write(self,c,target,result,true)
        result=read(self,c)
    end
    return result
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
    local current=read(self,c)
    if not current then return nil end
    local encoded=pack(current)
    return not c.lastPaint or matchesHistory(self.world,c,current,encoded),encoded
end

-- A plant-only square may cross a paved edge. Check all brush samples
-- before any texture write on either PC.
local function paintable(self,c)
    local g,softness=self:ground(c.i,c.j,true)
    return g==-1 and softness~=T.plantsOnly
end

-- true = verified, false = external edit, nil = retry without losing history.
function T:paintCell(c,strength)
    if not self.host then return false end
    if c.softness==T.plantsOnly then
        if strength>0 then return false end
        return self:inspectTexture(c)
    end
    if not paintable(self,c) then return false end
    -- Earlier builds did not capture the ground. Never infer original grass.
    if c.legacyPaint then return strength<=c.paint end
    if c.retryPaint and self.tick<c.retryPaint then return nil end
    local w=self.world
    if strength>0 and not w.dirt and c.paint==0 then return nil end
    if strength>0 and not w.dirt then return pending(self,c) end
    local current,reason=read(self,c)
    if not current then return pending(self,c,reason) end
    local before=pack(current)
    if not c.original then
        c.original,c.lastPaint=before,before
    elseif not matchesHistory(w,c,current,before) then
        return false
    end
    -- A first-pass snapshot protects vegetation even without a paint writer.
    if strength==0 and c.original==c.lastPaint and not c.unconfirmed then return true end
    if not setTerrainLayerAtWorldPos then return pending(self,c) end
    local original=unpackSamples(w,c.original)
    if not original then return pending(self,c,"Invalid saved texture") end
    local target=blend(w,original,strength)
    local result=apply(self,c,target,current)
    if not result then
        c.unconfirmed=pack(target)
        return pending(self,c,"No readback after paint")
    end
    c.lastPaint=pack(result)
    local changed=before~=c.lastPaint or c.unconfirmed
    c.unconfirmed=nil
    if changed then
        self:emit({kind=3,i=c.i,j=c.j,texture=c.lastPaint})
    end
    if not same(result,target,w.brushLimit and 2) then
        return pending(self,c,"Requested "..pack(target)..", read "..c.lastPaint)
    end
    if strength>0 and changed and not w.paintConfirmed then
        print(string.format("[DTD] Verified dirt stage %d. Before %s, after %s",strength,before,c.lastPaint))
        w.paintConfirmed=true
    end
    c.retryPaint=nil
    return true
end

-- Only send a late joiner a blend still present on the host's map.
function T:currentTexture(c)
    if not c.lastPaint or c.lastPaint==c.original or self:ground(c.i,c.j)~=-1 then return end
    if same(read(self,c),unpackSamples(self.world,c.lastPaint)) then return c.lastPaint end
end

function T:receiveTexture(c)
    if self.host or not setTerrainLayerAtWorldPos or not paintable(self,c) then return end
    local target=unpackSamples(self.world,c.texture)
    local current=target and read(self,c)
    if current then apply(self,c,target,current) end
end
