-- The host samples actual wheels. Only two grounded wheels on the same
-- vehicle can define a road. Do not connect a tractor to a trailer.
local T=DTD
function T:oppositeSoil(root,opposite)
    if opposite.checked then return opposite.soil end
    opposite.checked=true
    local i,j=opposite.i,opposite.j
    local cell=self.cells[T.id(i,j)]
    local _,kind,_,_,softness=self:classify(i,j,cell,false)
    if kind~="wild" or softness==T.plantsOnly then return end
    local valid,baseline=self:inspectTexture(cell or {i=i,j=j})
    if not valid then return end
    if not cell or not cell.original then
        cell={i=i,j=j}
        self:capture(cell,baseline)
    end
    if root then
        opposite.soil=self:observe(root,cell,baseline)
    elseif not cell.legacyPaint and cell.original==baseline then
        opposite.soil=self:soilIn(baseline)
    end
    return opposite.soil
end

-- An indirect change can share a record with real wheel passes. Never
-- increment that counter or give an untouched position an enhanced tread.
function T:indirect(i,j,verified)
    local c=self.cells[T.id(i,j)]
    if c and c.kind~="wild" then return end
    local observed
    if c then
        local edited
        edited,observed=self:checkEdit(c)
        if edited then return end
    end
    local _,kind,_,_,softness,cropsChecked=self:classify(i,j,c,false)
    if kind~="wild" then return end
    if c then
        if verified and observed and observed==c.lastPaint and softness~=T.plantsOnly then
            verified[c]=self.paintRevision or 0
        end
        return c
    end
    c={i=i,j=j,ground=-1,kind="wild",fruit="",n=0,paint=0,softness=softness,patches={}}
    local valid,original=self:inspectTexture(c)
    if valid then self:capture(c,original) end
    self:clockStamp(c)
    return c,cropsChecked
end

local function extend(self,c,soil,duration,verified)
    local deadline=self.months+T.recoveryDelay+duration
    if c.cover and c.cover>=deadline and not self:needsMud(c) then return true end
    if not c.slot then self:insert(c) end
    c.soil=c.soil or soil
    local ok=self:paintCell(c,T.light,true,false,verified[c]==(self.paintRevision or 0))
    if ok then
        c.cover=math.max(c.cover or 0,deadline)
        self:schedule(c)
        return true
    elseif ok==false then
        self:forgetEdit(c)
    elseif not c.unconfirmed and c.n==0 and not c.cover and #c.patches==0 then
        self:retire(c)
    end
end

-- The center starts at 0.5. At 1 the shoulders start at 0.5 as well.
-- Use each wheel's original softness, including the interval after heavy.
local function progress(c)
    local passes=T.profile(c.softness).passes
    return .5+.5*(T.wear(c)-passes[3])/(passes[4]-passes[3])
end

-- Stable across direction, reloads and Lua number types. Keep products
-- below 2^53. Each half-metre square keeps the same place in the sequence.
function T.plantRank(i,j)
    local prime=16777213
    local h=(i*7385609+j*1934963+8349271)%prime
    h=(h*h+317*h+17)%prime
    return (h*h%prime)/prime
end

local function clearPlants(self,c,duration,cropsChecked)
    local due=self.months+T.recoveryDelay+duration
    if c.feather and c.feather>self.months+1e-6 then
        c.feather=math.max(c.feather,due)
        return
    end
    local fresh=not c.slot
    if fresh then self:insert(c) end
    self:damage(c,true,cropsChecked)
    if #c.patches>0 then
        c.feather=due
        self:schedule(c)
    elseif fresh then
        self:retire(c)
    end
end

-- Require both tire lines to reach the stage. The center lasts one more
-- month than the shoulders on a heavy road. Intersections keep the latest
-- expiry, with direct wheel wear tracked independently.
function T:road(root,a,b,ax,az,bx,bz,widthA,widthB)
    if not a or not b or a==b or a.kind~="wild" or b.kind~="wild" then return end
    local stage=math.min(a.paint,b.paint)
    if stage<T.medium or not a.soil or not b.soil then return end
    local dx,dz=bx-ax,bz-az
    local length=math.sqrt(dx*dx+dz*dz)
    if length<.5 or length>4 then return end
    dx,dz=dx/length,dz/length
    -- Keep the direction stable if callbacks swap order.
    local soil=T.id(a.i,a.j)<T.id(b.i,b.j) and a.soil or b.soil
    local amount=math.min(progress(a),progress(b))
    local seen,center,plants,verified={},{},{},{}
    local function tileKey(i,j) return T.id(self:tile(i,j)) end
    seen[tileKey(a.i,a.j)],seen[tileKey(b.i,b.j)]=true,true
    local function position(distance)
        return math.floor((ax+dx*distance)*2),math.floor((az+dz*distance)*2)
    end
    local function at(distance)
        local i,j=position(distance)
        local k=tileKey(i,j)
        if seen[k] then return true end
        seen[k]=true
        if (self.cool[root][T.id(i,j)] or 0)>self.tick then return true end
        local c=self:indirect(i,j,verified)
        if not c or not c.original or c.legacyPaint or c.softness==T.plantsOnly then return false end
        seen[k]=c
        return c
    end
    -- A paint vertex may cover multiple plant cells. Only clear plants on
    -- a confirmed road, and never count a direct contact a second time.
    local function vegetation(distance,side)
        local i,j=position(distance)
        local k=T.id(i,j)
        if plants[k] or (self.cool[root][k] or 0)>self.tick then return end
        plants[k]=true
        local rank=T.plantRank(i,j)
        if rank>=amount-(side and .5 or 0) then return end
        local cropsChecked
        local c=seen[tileKey(i,j)]
        if not c or c==true or c.i~=i or c.j~=j then
            if self.world.span==1 then return end
            -- Only this immediate, read-only path can reuse the crop scan.
            c,cropsChecked=self:indirect(i,j)
            if not c or not c.original or c.legacyPaint or c.softness==T.plantsOnly
                or not self:sharedPaint(c,true) then return end
        elseif c.edited or not c.cover or c.cover<=self.months then
            return
        end
        -- On recovery, heavy becomes medium, leaving the first half clear.
        clearPlants(self,c,not side and stage==T.heavy and rank<.5 and 2 or 1,cropsChecked)
    end
    local steps=math.ceil(length/.25)
    for step=1,steps-1 do
        local c=at(length*step/steps)
        if not c then return end
        if c~=true then center[#center+1]=c end
    end
    for _,c in ipairs(center) do extend(self,c,soil,stage==T.heavy and 2 or 1,verified) end
    for step=1,steps-1 do vegetation(length*step/steps,false) end
    if stage==T.heavy then
        local function shoulder(x,z,dir,width)
            local edge=math.max(0,width*.5-.25)
            local i,j=self:tile(math.floor((x+dir*dx*edge)*2),math.floor((z+dir*dz*edge)*2))
            -- Step one native paint position outwards from the outer band.
            local stride=self.world.span*.5
            local step=stride/math.max(math.abs(dx),math.abs(dz))
            local d=edge+step
            local u,v=self:tile(math.floor((x+dir*dx*d)*2),math.floor((z+dir*dz*d)*2))
            if u==i and v==j then return end
            local distance=dir<0 and -d or length+d
            local c=at(distance)
            if not c or (c~=true and not extend(self,c,soil,1,verified)) then return end
            vegetation(distance,true)
            if self.world.span==2 then vegetation(distance-dir*step*.5,true) end
        end
        shoulder(ax,az,-1,widthA)
        shoulder(bx,bz,1,widthB)
    end
end
