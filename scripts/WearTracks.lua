-- The host keeps short, joined sections of real wheel paths. A strip belongs
-- to the direct half-metre cell under that wheel. Road fill never records one.
local T=DTD
local levels={T.light,T.medium,T.heavy}
local function mm(x) return math.floor(x*1000+.5) end

function T:resetWearTracks()
    self.traces={cells={},buckets={},links={},samples={},raised={},pending={},handles={},visible={}}
end

-- A wheel that runs first must be available if its mate raises the stage
-- later in this update. Wet traffic can add at most two effective passes.
-- Reading the existing cells here avoids additional terrain or pose queries.
function T:mateMayAdvance(pair,other,dx,dz,x,z)
    if not pair then return false end
    if self.traces.raised[pair.wheel] then return true end
    local bands=math.max(1,math.ceil(math.min(pair.width,4)/.5))
    for b=1,bands do
        local offset=pair.width*((b-.5)/bands-.5)
        local i,j=other.i,other.j
        if bands>1 then
            i,j=math.floor((x+pair.x+offset*dx)*2),math.floor((z+pair.z+offset*dz)*2)
        end
        local c=self.cells[T.id(i,j)]
        if c and c.kind=="wild" and c.softness~=T.plantsOnly and c.paint<T.heavy
            and T.stage(T.wear(c)+(self.wearBonus>0 and 2 or 1),c.softness)>c.paint then return true end
    end
    return false
end

-- Read the tire pattern even when no local graphical track was created.
-- Use the same tire link and vertical radius correction as TireTracks.
function T:trackPose(route,old,wheel,node,index,width,x,z)
    local fx=wheel.effects
    local atlas=fx and fx.tireTrackAtlasIndex
    if not fx or not fx.hasTireTracks or not T.finite(atlas) or atlas<0 or atlas%1~=0
        or not T.finite(width) or width<.01 or width>10 then return end
    local visual=wheel.visualWheels and wheel.visualWheels[index]
    local parent=wheel.driveNodeDirectionNode
    local radius=node.radius or wheel.physics.radius
    if not parent or not T.finite(radius) or radius<=0 then return end
    local link=visual and visual.getTireNode and visual:getTireNode()
    if link and link~=node.node then
        local tx,_,tz=getWorldTranslation(link)
        x,z=tx,tz
    end
    local ux,uy,uz=localDirectionToWorld(parent,0,1,0)
    x,z=x-radius*ux,z-radius*uz
    if not T.finite(x) or not T.finite(z) then return end
    local sign=(wheel.vehicle and wheel.vehicle.movingDirection or 1)<0 and -1 or 1
    if visual and visual.getIsTireInverted and visual:getIsTireInverted() then sign=-sign end
    local prev=old and old.pose
    local w=mm(width)
    local run=prev and prev.sign==sign and prev.atlas==atlas and prev.width==w and prev.run or {}
    route.pose={x=x,z=z,ux=mm(ux),uz=mm(uz),width=w,atlas=math.floor(atlas),sign=sign,run=run}
end

-- Defer the match until both wheels have run. Either wheel can reach a
-- threshold first. Require the same axle, update and direct ground contact.
function T:wearStep(route,old,c,stage,other,wheel,mate,a,steps)
    local w=self.traces
    local p=route.pose
    local before=old and old.pose
    if not before or before.run~=p.run then
        before=p
    elseif before.tail then
        -- Replace the provisional endpoint with this full accepted step.
        local line=before.line
        line[#line-1],line[#line]=nil,nil
        before.tail=nil
    end
    local dx,dz=(p.x-before.x)/steps,(p.z-before.z)/steps
    local x,z=before.x+a*dx,before.z+a*dz
    local sample={cell=c,level=stage,other=other,wheel=wheel,mate=mate,pose=p,time=self.tick,
        x0=mm(x-dx),z0=mm(z-dz),x=mm(x),z=mm(z)}
    w.samples[#w.samples+1]=sample
    if stage then
        local list=w.raised[wheel] or {}
        w.raised[wheel]=list
        list[#list+1]=sample
    end
end

local function opposite(w,s)
    if not s.other or not w.raised[s.mate] then return end
    local closest,best=nil,5
    for _,v in ipairs(w.raised[s.mate]) do
        if v.time==s.time and v.mate==s.wheel then
            local dist=(v.cell.i-s.other.i)^2+(v.cell.j-s.other.j)^2
            if dist<best then best,closest=dist,v.cell end
        end
    end
    return closest
end

-- A spatial index lets the renderer visit only nearby buckets.
local function bucketKey(i,j) return T.id(math.floor(i/32),math.floor(j/32)) end

local function indexEntry(w,i,j)
    local k=T.id(i,j)
    local e=w.cells[k]
    if not e then
        local b=bucketKey(i,j)
        local bucket=w.buckets[b] or {}
        w.buckets[b]=bucket
        e={i=i,j=j,key=k,lines={},bucket=b}
        bucket[k],w.cells[k]=e,e
    end
    return e
end

local function unindex(w,e)
    if next(e.lines) then return end
    w.cells[e.key]=nil
    local bucket=w.buckets[e.bucket]
    bucket[e.key]=nil
    if not next(bucket) then w.buckets[e.bucket]=nil end
end

local function link(w,e,line)
    if not line.anchor then return end
    local links=w.links[line.anchor] or {}
    links[line]=e
    w.links[line.anchor]=links
end

local function queue(self,e)
    -- Coalesce the changes while a wheel is still inside one cell.
    self.traces.pending[e]=self.tick+200
end

-- Retain the actual stopping position even if the wheel stops just short
-- of the next 18 cm wear sample. A short move must never count as a pass.
function T:wearTail(route,wheel,node,index,width,x,z)
    local p=route.pose
    local e,l=p.entry,p.line
    if self.traces.cells[e.key]~=e or e.lines[l.level]~=l then return end
    local temp={}
    self:trackPose(temp,route,wheel,node,index,width,x,z)
    local q=temp.pose
    if not q or q.run~=p.run or (q.x-p.x)^2+(q.z-p.z)^2>.25 then return end
    local n=p.tail and #l-2 or #l
    if n>=32 then return end
    l[n+1],l[n+2]=mm(q.x),mm(q.z)
    p.tail=true
    queue(self,e)
end

local function add(self,s,anchor)
    local w,c,p=self.traces,s.cell,s.pose
    local k=T.id(c.i,c.j)
    if self.cells[k]~=c or c.edited then return end
    local e=w.cells[k]
    local level=s.level
    if not level and anchor then level=anchor.paint end
    if level and level>0 and (not e or not e.lines[level]) then
        local phys=s.wheel.physics
        local alpha=math.max(phys.trackAlpha or 0,phys.dirtAmount or 0)
        -- A distant vehicle can have no current graphical alpha.
        if alpha<=0 then alpha=.35 end
        local line={level=level,atlas=p.atlas,width=p.width,sign=p.sign,ux=p.ux,uz=p.uz,
            alpha=mm(math.min(1,alpha)),run=p.run,s.x0,s.z0}
        if anchor and c.paint<level then line.anchor=T.id(anchor.i,anchor.j) end
        e=e or indexEntry(w,c.i,c.j)
        e.lines[level]=line
        link(w,e,line)
        queue(self,e)
    end
    if not e then return end
    for _,line in pairs(e.lines) do
        local n=#line
        if line.run==p.run and n<32 and line[n-1]==s.x0 and line[n]==s.z0
            and (s.x~=s.x0 or s.z~=s.z0) then
            line[n+1],line[n+2]=s.x,s.z
            queue(self,e)
        end
        if line.run==p.run and line[#line-1]==mm(p.x) and line[#line]==mm(p.z) then
            p.entry,p.line=e,line
        end
    end
end

function T:finishWear()
    local w=self.traces
    if #w.samples>0 then
        for _,s in ipairs(w.samples) do
            local anchor=not s.level and opposite(w,s)
            if s.level or anchor or w.cells[T.id(s.cell.i,s.cell.j)] then
                add(self,s,anchor)
            end
        end
        w.samples,w.raised={},{}
    end
    for e,due in pairs(w.pending) do
        if self.tick>=due then
            w.pending[e]=nil
            local c=self.cells[e.key]
            if c and w.cells[e.key]==e then
                self:wearChanged(e)
                self:emit({kind=1,i=e.i,j=e.j,value=self.marks[e.key] or 0,softness=c.softness,tracks=true})
            end
        end
    end
end

local function drop(self,e,line,erase)
    local w=self.traces
    e.lines[line.level]=nil
    if line.anchor then
        local links=w.links[line.anchor]
        links[line]=nil
        if not next(links) then w.links[line.anchor]=nil end
    end
    if line.visit then
        self:eraseWearArea(e.i*.5,e.j*.5,.5)
        for _,v in pairs(e.lines) do v.shown,v.visit,v.copies=nil,nil,nil end
        self:wearChanged(e,true)
    end
    unindex(w,e)
    local c=self.cells[e.key]
    if c then
        self:emit({kind=1,i=e.i,j=e.j,value=self.marks[e.key] or 0,softness=c.softness,tracks=true,redraw=erase})
    end
end

-- Remove both sides of a saved pair if its supporting stage recovers.
-- When the final stage clears, Model handles the usual area erase.
function T:trimWear(c,level)
    local w,k=self.traces,T.id(c.i,c.j)
    local e=w.cells[k]
    if e then
        for n,line in pairs(e.lines) do
            if n>level then drop(self,e,line,level>0) end
        end
    end
    if w.links[k] then
        for line,other in pairs(w.links[k]) do
            if line.level>level then drop(self,other,line,not c.edited) end
        end
    end
end

-- One bounded, numeric string per cell on disk and on the wire. X and Z
-- are millimetres from the cell origin. No engine handles survive a reload.
function T:packWear(i,j)
    local e=self.traces.cells[T.id(i,j)]
    if not e then return "" end
    local data={}
    for _,level in ipairs(levels) do
        local l=e.lines[level]
        if l and #l>=4 then
            local a,b=i,j
            if l.anchor then a,b=T.indices(l.anchor) end
            local row={level,l.atlas,l.width,l.sign,l.ux,l.uz,l.alpha,math.floor(a-i),math.floor(b-j)}
            for n=1,#l,2 do
                row[#row+1]=math.floor(l[n]-500*i)
                row[#row+1]=math.floor(l[n+1]-500*j)
            end
            data[#data+1]=table.concat(row," ")
        end
    end
    return table.concat(data,"|")
end

local function decode(data,i,j)
    local lines={}
    if #data>1024 or data:find("[^%d |%-]") then return end
    for row in data:gmatch("[^|]+") do
        local v={}
        for token in row:gmatch("%S+") do
            local n=tonumber(token)
            if not T.finite(n) then return end
            v[#v+1]=n
        end
        local n=v[1]
        if #v<13 or #v>41 or #v%2~=1 or lines[n] or (n~=T.light and n~=T.medium and n~=T.heavy)
            or v[2]<0 or v[3]<10 or v[3]>10000 or math.abs(v[4])~=1
            or v[5]^2+v[6]^2>1002000 or v[7]<0 or v[7]>1000
            or math.abs(v[8])>12 or math.abs(v[9])>12 then return end
        local l={level=n,atlas=v[2],width=v[3],sign=v[4],ux=v[5],uz=v[6],alpha=v[7]}
        if v[8]~=0 or v[9]~=0 then l.anchor=T.id(i+v[8],j+v[9]) end
        for p=10,#v,2 do
            if math.abs(v[p])>6500 or math.abs(v[p+1])>6500
                or (p>10 and (v[p]-v[p-2])^2+(v[p+1]-v[p-1])^2>1000000) then return end
            l[#l+1]=500*i+v[p]
            l[#l+1]=500*j+v[p+1]
        end
        lines[n]=l
    end
    return lines
end

function T:readWear(i,j,data,live,redraw)
    local lines=decode(data,i,j)
    if not lines then return false end
    local w,k=self.traces,T.id(i,j)
    local c=self.cells[k]
    if self.host then
        if not c or c.kind~="wild" or not c.original or c.n==0 or c.softness==T.plantsOnly then return false end
        for level,l in pairs(lines) do
            local source=self.cells[l.anchor or k]
            if not source or source.paint<level or source.kind~="wild" then return false end
        end
    end
    local e=indexEntry(w,i,j)
    -- A live change can overtake a join snapshot. Keep identical sections
    -- in place, including their position in a partially completed replay.
    for n,prior in pairs(e.lines) do
        local l=lines[n]
        local same=l and #l==#prior and l.atlas==prior.atlas and l.sign==prior.sign
            and l.width==prior.width and l.alpha==prior.alpha and l.ux==prior.ux and l.uz==prior.uz
        if same then
            for a=1,#l do if prior[a]~=l[a] then same=false; break end end
        end
        if same then lines[n]=prior elseif prior.visit then redraw=true end
    end
    if redraw then
        self:eraseWearArea(i*.5,j*.5,.5)
        for _,l in pairs(lines) do l.shown,l.visit,l.copies=nil,nil,nil end
    end
    if self.host then
        for _,l in pairs(lines) do link(w,e,l) end
    end
    e.lines=lines
    self:wearChanged(e,redraw)
    unindex(w,e)
    return true
end
