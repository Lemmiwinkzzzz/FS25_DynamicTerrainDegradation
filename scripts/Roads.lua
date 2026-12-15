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
function T:indirect(i,j)
    local c=self.cells[T.id(i,j)]
    if c and c.kind~="wild" then return end
    if c and self:checkEdit(c) then return end
    local _,kind,_,_,softness=self:classify(i,j,c,false)
    if kind~="wild" then return end
    if c then return c end
    c={i=i,j=j,ground=-1,kind="wild",fruit="",n=0,paint=0,softness=softness,patches={}}
    local valid,original=self:inspectTexture(c)
    if valid then self:capture(c,original) end
    self:clockStamp(c)
    return c
end

local function extend(self,c,soil,duration)
    local deadline=self.months+duration
    if c.cover and c.cover>=deadline then return end
    if not c.slot then self:insert(c) end
    c.soil=c.soil or soil
    local ok=self:paintCell(c,T.light)
    if ok then
        c.cover=deadline
    elseif ok==false then
        self:forgetEdit(c)
    elseif not c.unconfirmed and c.n==0 and not c.cover and #c.patches==0 then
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
    local seen,center={},{}
    local function tileKey(i,j) return T.id(self:tile(i,j)) end
    seen[tileKey(a.i,a.j)],seen[tileKey(b.i,b.j)]=true,true
    local function at(distance)
        local i,j=math.floor((ax+dx*distance)*2),math.floor((az+dz*distance)*2)
        local k=tileKey(i,j)
        if seen[k] then return true end
        seen[k]=true
        if (self.cool[root][T.id(i,j)] or 0)>self.tick then return true end
        local c=self:indirect(i,j)
        if not c or not c.original or c.legacyPaint or c.softness==T.plantsOnly then return false end
        return c
    end
    local steps=math.ceil(length/.25)
    for step=1,steps-1 do
        local c=at(length*step/steps)
        if not c then return end
        if c~=true then center[#center+1]=c end
    end
    for _,c in ipairs(center) do extend(self,c,soil,stage==T.heavy and 2 or 1) end
    if stage==T.heavy then
        local function shoulder(x,z,dir,width)
            local edge=math.max(0,width*.5-.25)
            local i,j=self:tile(math.floor((x+dir*dx*edge)*2),math.floor((z+dir*dz*edge)*2))
            -- Step one native paint position outwards from the outer band.
            local stride=self.world.span*.5
            local d=edge+stride/math.max(math.abs(dx),math.abs(dz))
            local u,v=self:tile(math.floor((x+dir*dx*d)*2),math.floor((z+dir*dz*d)*2))
            if u==i and v==j then return end
            local c=at(dir<0 and -d or length+d)
            if c and c~=true then extend(self,c,soil,1) end
        end
        shoulder(ax,az,-1,widthA)
        shoulder(bx,bz,1,widthB)
    end
end
