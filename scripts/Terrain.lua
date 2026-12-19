-- The host decides what to change. A client only applies checked state transitions.
local T = DTD
local function reader(root, f, name, plane, deco)
    local first,bits = f.startStateChannel,f.numStateChannels
    -- Decorative and paintable registrations may use the map channel names.
    if deco then first,bits=first or f.startChannel,bits or f.numChannels end
    if type(plane)~="number" or plane<=0 or plane%1~=0 or type(first)~="number" or type(bits)~="number"
            or first%1~=0 or bits%1~=0 or first<0 or bits<1
            or bits>16 or first+bits>32 or #name>128 then return end
    local m=DensityMapModifier.new(plane,first,bits,root)
    local filter=DensityMapFilter.new(plane,first,bits,root)
    if not m or not filter then return end
    if deco and m.setNewTypeIndexMode then m:setNewTypeIndexMode(1) end
    return {map=m,filter=filter,key=name,first=first,bits=bits,fruit=f,deco=deco}
end

-- Some maps register layers by name rather than as an array.
local function entries(list)
    local count=0
    for _ in pairs(list or {}) do count=count+1 end
    return count
end

function T:foliageChanged(system)
    local w=self.world
    return w.system~=system or w.decorList~=system.decoFoliages or w.paintList~=system.paintableFoliages
        or w.decorCount~=entries(system.decoFoliages)
        or w.paintCount~=entries(system.paintableFoliages)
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
    w.decorList,w.paintList=system.decoFoliages,system.paintableFoliages
    w.decorCount=entries(system.decoFoliages)
    w.paintCount=entries(system.paintableFoliages)
    for _,list in ipairs({system.decoFoliages or {},system.paintableFoliages or {}}) do
        for key,entry in pairs(list) do
            local name=type(entry)=="table" and (entry.layerName or (type(key)=="string" and key))
            if type(name)=="string" and name~="" and not w.byName[name:upper()] and not w.byName["@"..name] then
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
    self:mapTextures(w)
    self.world=w
    print(string.format("[DTD] %d grass, %d crop and %d decorative layers. Dirt index %s",
        #w.grass,#w.crops,#w.deco,tostring(w.dirt)))
    local names={}
    for _,layer in ipairs(w.deco) do names[#names+1]=layer.key:sub(2) end
    table.sort(names)
    if #names>0 then print("[DTD] Registered ground cover: "..table.concat(names,", ")) end
    return #w.grass+#w.crops+#w.deco>0
end

function T:height(x,z)
    return getTerrainHeightAtWorldPos(self.world.root,x,0,z)
end

function T:surface(x,z)
    local y=self:height(x,z)
    local on,_,ground=FSDensityMapUtil.getFieldDataAtWorldPosition(x,y,z)
    if on==true or (type(on)=="number" and on>0) then return tonumber(ground) end
    if on==nil then return end
    if not getTerrainAttributesAtWorldPos then return -1,T.plantsOnly end
    local _,_,_,softness,material=getTerrainAttributesAtWorldPos(self.world.root,x,y,z,true,true,true,true,false)
    -- Standard FS25 materials: dirt, grass, sand and leaves can be firm.
    -- Paving or unclassified hard ground can still carry editable vegetation.
    local natural=material==1 or material==2 or material==3 or material==5
    if not T.finite(softness) or softness<0 or softness>1 or material==7
            or (softness<=.01 and not natural) then return -1,T.plantsOnly end
    return -1,math.floor(softness*1000+.5)
end

local corners={{.03,.03},{.47,.03},{.03,.47},{.47,.47}}
-- A road renewal can reuse the center, corners and field density just
-- checked for the same cell. Always check all four paint positions.
function T:brushSurface(i,j,softness)
    for _,p in ipairs(T.brushOffsets) do
        local neighbor,value=self:surface(i*.5+p[1],j*.5+p[2])
        if neighbor~=-1 then return end
        if value==T.plantsOnly then softness=T.plantsOnly end
    end
    return -1,softness
end

function T:ground(i,j,checkBrush)
    local x,z=i*.5,j*.5
    local g,softness=self:surface(x+.25,z+.25)
    if not g then return end
    if FSDensityMapUtil.getFieldDensity then
        local _,area,total=FSDensityMapUtil.getFieldDensity(x,z,x+.5,z,x,z+.5)
        if not total or total<=0 or area~=(g==-1 and 0 or total) then return end
    end
    for _,p in ipairs(corners) do
        local neighbor,value=self:surface(x+p[1],z+p[2])
        if neighbor~=g then return end
        if value==T.plantsOnly then softness=T.plantsOnly end
    end
    -- Include the brush footprint when starting a path and before writes.
    if checkBrush and g==-1 then
        return self:brushSurface(i,j,softness)
    end
    return g,softness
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
    local g,softness=self:ground(i,j,not old or old.kind~="wild")
    -- Native tire tracks still render on fields. Reject protected traffic
    -- before any planted grass or crop counters, timers or patches change.
    if not g or (g~=-1 and not allowCrop) then return end
    local w=self.world
    local c=old or {i=i,j=j}
    local r,state,unknown=self:plant(i,j)
    if unknown then return end
    if g==-1 then
        if r and not r.grass then return end
        if not r and not (old and old.kind=="wild") then
            -- Bare pavement needs no counters or soil history. Actual plants
            -- remain eligible even when the surrounding terrain cannot wear.
            if softness==T.plantsOnly and not present(w.grass,c) and not present(w.deco,c) then return end
            if present(w.crops,c) then return end
            return g,"wild","",false,softness,true
        end
        return g,"wild","",false,softness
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

local function damagePart(self,r,c,part,only)
    local sum,area,total=sample(r,c,part)
    if not total or total<=0 or not sum or sum<=0 then return end
    local state=math.floor(sum/total+.5)
    local p={name=r.key,first=r.first,bits=r.bits,part=part,count=total,before=state,after=0}
    if area~=total or not matches(r,c,p,state) then
        if part==0 then
            for k=1,4 do damagePart(self,r,c,k,only) end
        end
        return
    end
    if only and state~=only then return end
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

-- Only a wheel crossing can initiate adjacent damage. A matching plant
-- across a shared edge may belong to the same bush. Never flood-fill.
T.neighbors={{1,0},{-1,0},{0,1},{0,-1}}
local function adjacent(self,c,r,state)
    for _,d in ipairs(T.neighbors) do
        local i,j=c.i+d[1],c.j+d[2]
        local _,area=sample(r,{i=i,j=j},0,state)
        if area and area>0 then
            local o=self:indirect(i,j)
            if o and not present(self.world.crops,o) then
                local fresh=not o.slot
                if fresh then self:insert(o) end
                local before=#o.patches
                damagePart(self,r,o,0,state)
                if #o.patches>before then
                    self:clockStamp(o)
                elseif fresh then
                    self:retire(o)
                end
            end
        end
    end
end

function T:damage(c,indirect,cropsChecked)
    local w=self.world
    if c.kind=="wild" then
        if not cropsChecked and present(w.crops,c) then return end
        for _,r in ipairs(w.grass) do damagePart(self,r,c,0) end
        local start=c.checkedNeighbors and #c.patches+1 or 1
        for _,r in ipairs(w.deco) do damagePart(self,r,c,0) end
        if indirect then return end
        -- Include saved direct patches on the first new pass after upgrade.
        c.checkedNeighbors=true
        local seen={}
        for index=start,#c.patches do
            local p=c.patches[index]
            local r=w.byName[p.name]
            if r and r.deco and seen[r]~=p.before and matches(r,c,p,p.after) then
                seen[r]=p.before
                adjacent(self,c,r,p.before)
            end
        end
    else
        local r=w.byName[c.fruit]
        if r then damagePart(self,r,c,0) end
    end
end

-- A paint value (including zero) leaves the vegetation worn for another month.
function T:restore(c,paint)
    if not c.original and c.paint==0 and #c.patches==0 then return true end
    if self:ground(c.i,c.j)~=c.ground then return false end
    local r,_,unknown=self:plant(c.i,c.j)
    if unknown or (r and r.key~=c.fruit and not (c.kind=="wild" and r.grass)) then return false end
    for _,layer in ipairs(self.world.crops) do
        if layer.key~=c.fruit and occupied(layer,c) then return false end
    end
    if c.kind=="crop" and present(self.world.grass,c) then return false end
    if paint~=nil then return self:paintCell(c,paint) end
    -- Recheck the ground even after the bare stage, and on a direct time skip.
    if c.original then
        local verified=self:paintCell(c,0)
        if not verified then return verified end
    end
    for _,p in ipairs(c.patches) do self:transition(c,p,true) end
    return true
end
