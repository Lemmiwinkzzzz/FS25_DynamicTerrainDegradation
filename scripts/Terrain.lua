-- The host decides what to change. A client only applies checked state transitions.
local T = DTD
local function reader(root, f, name, plane, deco)
    local first,bits = f.startStateChannel,f.numStateChannels
    if not plane or plane<=0 or not first or not bits or first<0 or bits<1
            or bits>16 or first+bits>32 or #name>128 then return end
    local m=DensityMapModifier.new(plane,first,bits,root)
    local filter=DensityMapFilter.new(plane,first,bits,root)
    if not m or not filter then return end
    if deco and m.setNewTypeIndexMode then m:setNewTypeIndexMode(1) end
    return {map=m,filter=filter,key=name,first=first,bits=bits,fruit=f,deco=deco}
end

function T:mapLayers()
    local mission=g_currentMission
    local root=mission.terrainRootNode
    local w={root=root,byName={},byIndex={},grass={},crops={},deco={}}
    local used={}
    local manager=g_fruitTypeManager
    local function bind(f)
        if type(f)~="table" or not f.name or not f.index or w.byIndex[f.index] then return end
        local name=string.upper(f.name)
        local r=reader(root,f,name,f.terrainDataPlaneId,false)
        if not r then return end
        w.byName[name],w.byIndex[f.index],used[f.terrainDataPlaneId]=r,r,true
        r.grass=name=="GRASS" or name=="MEADOW"
        local list=r.grass and w.grass or w.crops
        list[#list+1]=r
    end
    for _,key in ipairs({"fruitTypes","indexToFruitType","nameToFruitType","nameToFruitTypeDesc"}) do
        for _,f in pairs(manager[key] or {}) do bind(f) end
    end
    if type(manager.getFruitTypes)=="function" then
        for _,f in pairs(manager:getFruitTypes() or {}) do bind(f) end
    end
    for _,name in ipairs({"MEADOW","GRASS"}) do
        if manager.getFruitTypeByName then bind(manager:getFruitTypeByName(name)) end
    end
    local system=mission.foliageSystem or {}
    w.system=mission.foliageSystem
    w.decorCount=#(system.decoFoliages or {})
    w.paintCount=#(system.paintableFoliages or {})
    for _,list in ipairs({system.decoFoliages or {},system.paintableFoliages or {}}) do
        for _,entry in pairs(list) do
            local name=type(entry)=="table" and entry.layerName
            if type(name)=="string" and not w.byName[name:upper()] then
                local id=entry.terrainDataPlaneId
                if (not id or id==0) and getTerrainDataPlaneByName then id=getTerrainDataPlaneByName(root,name) end
                if id and not used[id] then
                    local r=reader(root,entry,"@"..name,id,true)
                    if r then
                        w.deco[#w.deco+1],w.byName[r.key],used[id]=r,r,true
                    end
                end
            end
        end
    end
    if getTerrainNumOfLayers and getTerrainLayerName then
        local best=0
        for id=0,getTerrainNumOfLayers(root)-1 do
            local name=(getTerrainLayerName(root,id) or ""):lower()
            local score=name=="dirt" and 4 or name:match("^dirt") and 3 or name:find("dirt") and 2
                or (name:find("earth") or name:find("mud")) and 1 or 0
            for _,reject in ipairs({"road","asphalt","gravel","stone","concrete","pave","rock","cobble","brick"}) do
                if name:find(reject) then score=0 end
            end
            if score>best then best,w.dirt=score,id end
        end
    end
    self.world=w
    print(string.format("[DTD] %d grass, %d crop and %d decorative layers. Dirt index %s",
        #w.grass,#w.crops,#w.deco,tostring(w.dirt)))
    return #w.grass+#w.crops>0
end

function T:height(x,z)
    return getTerrainHeightAtWorldPos(self.world.root,x,0,z)
end

function T:surface(x,z)
    local y=self:height(x,z)
    local on,_,ground=FSDensityMapUtil.getFieldDataAtWorldPosition(x,y,z)
    if on==true or (type(on)=="number" and on>0) then return tonumber(ground) end
    if on==nil or not getTerrainAttributesAtWorldPos then return nil end
    local _,_,_,depth=getTerrainAttributesAtWorldPos(self.world.root,x,y,z,true,true,true,true,false)
    if depth and depth>.01 then return -1,ground end
end

local corners={{.03,.03},{.47,.03},{.03,.47},{.47,.47}}
function T:ground(i,j)
    local x,z=i*.5,j*.5
    local g,terrain=self:surface(x+.25,z+.25)
    if not g then return end
    if FSDensityMapUtil.getFieldDensity then
        local _,area,total=FSDensityMapUtil.getFieldDensity(x,z,x+.5,z,x,z+.5)
        if not total or total<=0 or area~=(g==-1 and 0 or total) then return end
    end
    for _,p in ipairs(corners) do
        if self:surface(x+p[1],z+p[2])~=g then return end
    end
    return g,terrain
end

-- Part 0 denotes a whole cell. Parts 1..4 allow mixed density at grass edges.
local function selectPart(r,c,part)
    local x,z,size=c.i*.5,c.j*.5,.5
    if part>0 then
        size=.25
        x,z=x+(part-1)%2*size,z+math.floor((part-1)/2)*size
    end
    r.map:setParallelogramWorldCoords(x,z,x+size,z,x,z+size,DensityCoordType.POINT_POINT_POINT)
end

local function sample(r,c,part,state)
    selectPart(r,c,part)
    r.filter:setValueCompareParams(state==nil and DensityValueCompareType.GREATER or DensityValueCompareType.EQUAL,state or 0)
    return r.map:executeGet(r.filter)
end

local function occupied(r,c)
    local sum=sample(r,c,0)
    return sum and sum>0
end

local function growing(r,state)
    local f=r.fruit
    return state and state>0 and state~=f.cutState and state~=f.wheelDestructionState
        and f.wheelDestructionState and f.wheelDestructionState>=0
        and f.wheelDestructionState<2^r.bits and f.minWheelDestructionState and f.maxWheelDestructionState
        and state>=f.minWheelDestructionState and state<=f.maxWheelDestructionState
end

function T:plant(i,j)
    local idx,stage=FSDensityMapUtil.getFruitTypeIndexAtWorldPos(i*.5+.25,j*.5+.25)
    local r=self.world.byIndex[idx]
    if r then return r,stage end
    if idx and idx>0 then return nil,nil,true end
end

local function present(list,c)
    for _,r in ipairs(list) do
        if occupied(r,c) then return r end
    end
end

function T:classify(i,j,old,allowCrop)
    local g,terrain=self:ground(i,j)
    -- Native tire tracks still render on fields. Reject protected traffic
    -- before any planted grass or crop counters, timers or patches change.
    if not g or (g~=-1 and not allowCrop) then return end
    local w=self.world
    local c=old or {i=i,j=j}
    local r,state,unknown=self:plant(i,j)
    if unknown then return end
    if g==-1 then
        if r and not r.grass then return end
        if not r and not (old and old.kind=="wild") and present(w.crops,c) then return end
        -- Some maps tag soft ground as grass even where no plant pixels remain.
        local grassGround=FieldGroundType and FieldGroundType.GRASS~=nil and terrain==FieldGroundType.GRASS
        if (old and old.kind=="wild") or r or grassGround or present(w.grass,c) or present(w.deco,c) then
            return g,"wild",""
        end
        return
    end
    if not r then
        r=present(w.grass,c)
        if not r then r=present(w.crops,c) end
    end
    if old and old.kind=="crop" and old.ground==g and #old.patches>0
            and (not r or r.key==old.fruit) and self:stillDamaged(old) then
        return g,"crop",old.fruit,true
    end
    if r and r.grass then return g,"grass",r.key end
    if not r and old and old.kind=="grass" and old.ground==g then return g,"grass",old.fruit end
    if not r then return end
    if state==nil then
        local sum,count=sample(r,c,0)
        if count and count>0 then state=math.floor(sum/count+.5) end
    end
    if growing(r,state) then return g,"crop",r.key end
end

-- An operation names a layer, channel layout, exact source state and pixel
-- count. Never restore bare gaps, a new planting or an unknown map layout.
local function matches(r,c,p,expected)
    if not r or r.bits~=p.bits or r.first~=p.first then return false end
    local _,area,total=sample(r,c,p.part,expected)
    return total==p.count and area==total and total>0
end

function T:transition(c,p,reverse)
    local r=self.world.byName[p.name]
    local from,to=p.before,p.after
    if reverse then from,to=to,from end
    if not matches(r,c,p,from) then return false end
    r.map:executeSet(to,r.filter)
    if not matches(r,c,p,to) then return false end
    if self.host then
        self:emit({kind=2,i=c.i,j=c.j,ground=c.ground,patch=p,reverse=reverse})
    end
    return true
end

local function damagePart(self,r,c,part)
    local sum,area,total=sample(r,c,part)
    if not total or total<=0 or not sum or sum<=0 then return end
    local state=math.floor(sum/total+.5)
    local p={name=r.key,first=r.first,bits=r.bits,part=part,count=total,before=state,after=0}
    if area~=total or not matches(r,c,p,state) then
        if part==0 then
            for k=1,4 do damagePart(self,r,c,k) end
        end
        return
    end
    if c.kind=="crop" then
        if not growing(r,state) then return end
        p.after=r.fruit.wheelDestructionState
    end
    if self:transition(c,p,false) then c.patches[#c.patches+1]=p end
end

function T:currentPatch(c,p)
    if self:ground(c.i,c.j)~=c.ground then return false end
    local r,_,unknown=self:plant(c.i,c.j)
    if unknown or (r and r.key~=c.fruit and not (c.kind=="wild" and r.grass)) then return false end
    return matches(self.world.byName[p.name],c,p,p.after)
end

function T:stillDamaged(c)
    for _,p in ipairs(c.patches) do
        if matches(self.world.byName[p.name],c,p,p.after) then return true end
    end
    return false
end

function T:damage(c)
    local w=self.world
    if c.kind=="wild" then
        if present(w.crops,c) then return end
        for _,r in ipairs(w.grass) do damagePart(self,r,c,0) end
        for _,r in ipairs(w.deco) do damagePart(self,r,c,0) end
    else
        local r=w.byName[c.fruit]
        if r then damagePart(self,r,c,0) end
    end
end

function T:paintCell(c,strength)
    local w=self.world
    if not w.dirt or not setTerrainLayerAtWorldPos or self:ground(c.i,c.j)~=-1 then return false end
    for a=0,1 do
        for b=0,1 do
            local x,z=c.i*.5+.125+a*.25,c.j*.5+.125+b*.25
            if self:surface(x,z)==-1 then
                setTerrainLayerAtWorldPos(w.root,w.dirt,x,self:height(x,z),z,strength)
            end
        end
    end
    if self.host then self:emit({kind=3,i=c.i,j=c.j,value=strength}) end
    return true
end

-- A paint value (including zero) leaves the vegetation worn for another month.
function T:restore(c,paint)
    if c.paint==0 and #c.patches==0 then return end
    if self:ground(c.i,c.j)~=c.ground then return end
    local r,_,unknown=self:plant(c.i,c.j)
    if unknown or (r and r.key~=c.fruit and not (c.kind=="wild" and r.grass)) then return end
    for _,layer in ipairs(self.world.crops) do
        if layer.key~=c.fruit and occupied(layer,c) then return end
    end
    if c.kind=="crop" and present(self.world.grass,c) then return end
    if paint~=nil then return self:paintCell(c,paint) end
    for _,p in ipairs(c.patches) do self:transition(c,p,true) end
    if c.paint>0 then self:paintCell(c,0) end
end
