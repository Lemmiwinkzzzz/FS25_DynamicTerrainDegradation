-- Ground paint is separate from the foliage density map. Snapshot all four
-- positions before writing any of them. Several positions can share a texel.
local T=DTD
local offsets={{.125,.125},{.125,.375},{.375,.125},{.375,.375}}

function T:mapTextures(w)
    w.layers,w.layerNames,w.paintable={},{},{}
    if not getTerrainNumOfLayers or not getTerrainLayerName then return end
    local best=0
    for id=0,getTerrainNumOfLayers(w.root)-1 do
        local name=getTerrainLayerName(w.root,id) or ""
        w.layerNames[id+1]=name
        -- Composite brush groups refer to the individual layers below.
        local count=getTerrainLayerNumOfSubLayers and getTerrainLayerNumOfSubLayers(w.root,id) or 0
        if count<=1 then
            w.layers[#w.layers+1]=id
            w.paintable[id]=true
            name=name:lower()
            local score=name=="dirt" and 4 or name:match("^dirt") and 3 or name:find("dirt") and 2
                or (name:find("earth") or name:find("mud")) and 1 or 0
            for _,reject in ipairs({"road","asphalt","gravel","stone","concrete","pave","rock","cobble","brick"}) do
                if name:find(reject) then score=0 end
            end
            if score>best then best,w.dirt=score,id end
        end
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

local function read(self,c)
    local w=self.world
    if not getTerrainLayerAtWorldPos then return end
    local samples={}
    for i=1,4 do
        local x,y,z=position(self,c,i)
        local row,total={},0
        for _,id in ipairs(w.layers) do
            local value=getTerrainLayerAtWorldPos(w.root,id,x,y,z)
            if type(value)~="number" or value~=value or value<0 or value>255 then return end
            if value>0 then
                row[#row+1],row[#row+2]=id,value
                total=total+value
            end
        end
        if total==0 then return end
        -- Some readers return normalized weights. Store byte units.
        local scale=total<=1.01 and 255 or 1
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

-- Derive every stage from the untouched surface, including natural dirt.
-- Rounding cumulative weights keeps the total constant.
local function blend(w,original,strength)
    if strength==0 then return original end
    local samples={}
    for i,row in ipairs(original) do
        local total=sum(row)
        local amount=math.min(total,strength)
        local weights={[w.dirt]=amount}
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
        local accumulated=0
        for index=1,#row,2 do
            local j=reverse and #row-index or index
            local value=row[j+1]
            accumulated=accumulated+value
            if not direct then value=math.floor(full*value/accumulated+.5) end
            setTerrainLayerAtWorldPos(root,row[j],x,y,z,value)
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

local function pending(self,c)
    c.retryPaint=self.tick+5000
    if not self.paintWarning then
        print("[DTD] Cannot verify terrain texture. Retaining recovery data and retrying.")
        self.paintWarning=true
    end
    return nil
end

-- true = verified, false = external edit, nil = retry without losing history.
function T:paintCell(c,strength)
    if not self.host or self:ground(c.i,c.j)~=-1 then return false end
    -- Earlier builds did not capture the ground. Never infer original grass.
    if c.legacyPaint then return strength<=c.paint end
    if c.retryPaint and self.tick<c.retryPaint then return nil end
    local w=self.world
    if not setTerrainLayerAtWorldPos or (strength>0 and not w.dirt) then return pending(self,c) end
    for i=1,4 do
        local x,_,z=position(self,c,i)
        if self:surface(x,z)~=-1 then return false end
    end
    local current=read(self,c)
    if not current then return pending(self,c) end
    local before=pack(current)
    local original=current
    if not c.original then
        c.original,c.lastPaint=before,before
    else
        original=unpackSamples(w,c.original)
    end
    if not original then return pending(self,c) end
    local target=blend(w,original,strength)
    if before~=c.lastPaint and not same(current,unpackSamples(w,c.lastPaint))
        and not same(current,unpackSamples(w,c.unconfirmed),2) then
        -- The player or another mod changed this surface after our last write.
        return false
    end
    local result=apply(self,c,target,current)
    if not result then
        c.unconfirmed=pack(target)
        return pending(self,c)
    end
    c.lastPaint=pack(result)
    local changed=before~=c.lastPaint or c.unconfirmed
    c.unconfirmed=nil
    if changed then
        self:emit({kind=3,i=c.i,j=c.j,texture=c.lastPaint})
    end
    if not same(result,target,w.brushLimit and 2) then return pending(self,c) end
    c.retryPaint=nil
    return true
end

-- Only send a late joiner a blend still present on the host's map.
function T:currentTexture(c)
    if not c.lastPaint or self:ground(c.i,c.j)~=-1 then return end
    if same(read(self,c),unpackSamples(self.world,c.lastPaint)) then return c.lastPaint end
end

function T:receiveTexture(c)
    if self.host or not setTerrainLayerAtWorldPos or self:ground(c.i,c.j)~=-1 then return end
    for i=1,4 do
        local x,_,z=position(self,c,i)
        if self:surface(x,z)~=-1 then return end
    end
    local target=unpackSamples(self.world,c.texture)
    local current=target and read(self,c)
    if current then apply(self,c,target,current) end
end
