-- The host keeps short, joined sections of real wheel paths. A strip belongs
-- to the direct half-metre cell under that wheel. Road fill never records one.
local T=DTD
local function isLevel(n) return n==T.light or n==T.medium or n==T.heavy end
local function mm(x) return math.floor(x*1000+.5) end

function T:resetWearTracks()
    self.traces={cells={},buckets={},links={},samples={},crossings={},pending={},handles={},visible={},serial=T.heavy}
end

-- A wheel that runs first can have a qualifying mate later in the same
-- update. Wet traffic can add at most two effective passes.
-- Reading the existing cells here avoids additional terrain or pose queries.
function T:mateMayAdvance(pair,other,dx,dz,x,z)
    if not pair then return false end
    if self.traces.crossings[pair.wheel] then return true end
    local bands=math.max(1,math.ceil(math.min(pair.width,4)/.5))
    for b=1,bands do
        local offset=pair.width*((b-.5)/bands-.5)
        local i,j=other.i,other.j
        if bands>1 then
            i,j=math.floor((x+pair.x+offset*dx)*2),math.floor((z+pair.z+offset*dz)*2)
        end
        local c=self.cells[T.id(i,j)]
        if c and c.kind=="wild" and c.softness~=T.plantsOnly and c.paint<T.heavy
            and (c.paint>0 or T.stage(T.wear(c)+(self.wearBonus>0 and 2 or 1),c.softness)>0) then return true end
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

local function queue(self,e,line)
    e.packed=nil
    -- A slow wheel can extend a line already displayed. Redraw the
    -- square once after the last change to the endpoint.
    if line and line.shown then e.redraw=true end
    if not self.traces.pending[e] then e.revision=(e.revision or 0)+1 end
    self.traces.pending[e]=self.tick+200
end

-- Defer the match until both wheels have run. Either wheel can reach a
-- threshold first. Require the same axle, update and direct ground contact.
function T:wearStep(route,old,c,keep,other,wheel,mate,a,steps)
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
        if not line.removed then queue(self,before.entry,line) end
    end
    local dx,dz=(p.x-before.x)/steps,(p.z-before.z)/steps
    local x,z=before.x+a*dx,before.z+a*dz
    local sample={cell=c,level=c.paint,keep=keep,pass=self.marks[T.id(c.i,c.j)],other=other,wheel=wheel,mate=mate,pose=p,time=self.tick,
        x0=mm(x-dx),z0=mm(z-dz),x=mm(x),z=mm(z)}
    w.samples[#w.samples+1]=sample
    if keep then
        local list=w.crossings[wheel] or {}
        w.crossings[wheel]=list
        list[#list+1]=sample
    end
end

local function opposite(w,s)
    if s.level~=0 or not s.other or not w.crossings[s.mate] then return end
    local closest,best=nil,5
    for _,v in ipairs(w.crossings[s.mate]) do
        if v.time==s.time and v.mate==s.wheel then
            local dist=(v.cell.i-s.other.i)^2+(v.cell.j-s.other.j)^2
            if dist<best then best,closest=dist,v end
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
    w.cells[e.key],w.pending[e]=nil,nil
    local bucket=w.buckets[e.bucket]
    bucket[e.key]=nil
    if not next(bucket) then w.buckets[e.bucket]=nil end
end

local function link(w,e,line)
    if not line.anchor then return end
    local links=w.links[line.anchor] or {}
    links[e]=(links[e] or 0)+1
    w.links[line.anchor]=links
end

local function unlink(w,e,line)
    if not line.anchor then return end
    local links=w.links[line.anchor]
    if links[e]==1 then links[e]=nil else links[e]=links[e]-1 end
    if not next(links) then w.links[line.anchor]=nil end
end

-- Retain the actual stopping position even if the wheel stops just short
-- of the next 18 cm wear sample. A short move must never count as a pass.
function T:wearTail(route,wheel,node,index,width,x,z)
    local p=route.pose
    local e,l=p.entry,p.line
    if self.traces.cells[e.key]~=e or l.removed then return end
    local temp={}
    self:trackPose(temp,route,wheel,node,index,width,x,z)
    local q=temp.pose
    if not q or q.run~=p.run or (q.x-p.x)^2+(q.z-p.z)^2>.25 then return end
    local n=p.tail and #l-2 or #l
    if n>=32 then return end
    l[n+1],l[n+2]=mm(q.x),mm(q.z)
    p.tail=true
    queue(self,e,l)
end

-- A single chronological list for each ground square. Only the pass counter
-- can start a line. Other samples of the same wheel extend its actual path.
local function add(self,s,anchor)
    local w,c,p=self.traces,s.cell,s.pose
    local k=T.id(c.i,c.j)
    if self.cells[k]~=c or c.edited then return end
    local e=w.cells[k]
    local source=s.keep and s or anchor
    local line
    if source then
        if source.cell.edited or source.cell.paint<source.level then return end
        local phys=s.wheel.physics
        local alpha=math.max(phys.trackAlpha or 0,phys.dirtAmount or 0)
        if alpha<=0 then alpha=.35 end
        if not p.run.id then
            w.serial=w.serial+1
            p.run.id=w.serial
        end
        line={level=source.level,keep=source.keep,pass=s.pass or 0,stroke=p.run.id,
              atlas=p.atlas,width=p.width,sign=p.sign,ux=p.ux,uz=p.uz,
              alpha=mm(math.min(1,alpha)),run=p.run,s.x0,s.z0}
        if anchor then line.anchor=T.id(anchor.cell.i,anchor.cell.j) end
        e=e or indexEntry(w,c.i,c.j)
        -- When the second tire reaches light, its earlier paired lines
        -- belong to the local path. Retain just one light slot. Otherwise
        -- both wheels could independently remove the same history.
        if not anchor and line.keep==T.light and #e.lines>0 then
            for i,prior in ipairs(e.lines) do
                unlink(w,e,prior)
                prior.anchor=nil
                prior.keep=i==1 and T.light or T.medium
            end
            line.keep=T.medium
        end
        e.lines[#e.lines+1]=line
        link(w,e,line)
        queue(self,e)
    elseif e then
        -- Other vehicles can be on this square during the same update.
        for i=#e.lines,1,-1 do
            if e.lines[i].run==p.run then line=e.lines[i];break end
        end
    end
    if not line then return end
    local n=#line
    if n<32 and line[n-1]==s.x0 and line[n]==s.z0 and (s.x~=s.x0 or s.z~=s.z0) then
        line[n+1],line[n+2]=s.x,s.z
        queue(self,e,line)
    end
    if line[#line-1]==mm(p.x) and line[#line]==mm(p.z) then
        p.entry,p.line=e,line
    end
end

local function publish(self,e)
    local c=self.cells[e.key]
    if c then
        self:emit({kind=1,i=e.i,j=e.j,value=self.marks[e.key] or 0,softness=c.softness,
                   tracks=true})
    end
end

function T:finishWear()
    local w=self.traces
    if #w.samples>0 then
        for _,s in ipairs(w.samples) do
            local anchor=not s.keep and opposite(w,s)
            if s.keep or anchor or w.cells[T.id(s.cell.i,s.cell.j)] then add(self,s,anchor) end
        end
        w.samples,w.crossings={},{}
    end
    for e,due in pairs(w.pending) do
        if self.tick>=due then
            w.pending[e]=nil
            if w.cells[e.key]==e then
                -- A contact without movement has no printable segment.
                for i=#e.lines,1,-1 do
                    local line=e.lines[i]
                    if #line<4 then
                        if self.tick-due<300 then
                            w.pending[e]=due
                        else
                            line.removed=true
                            unlink(w,e,line)
                            table.remove(e.lines,i)
                        end
                    end
                end
                if not w.pending[e] then
                    if e.redraw then
                        self:eraseWearArea(e.i*.5,e.j*.5,.5)
                        for _,line in ipairs(e.lines) do line.shown=nil end
                    end
                    self:wearChanged(e,e.redraw)
                    if #e.lines>0 or e.redraw then publish(self,e) end
                    e.redraw=nil
                    unindex(w,e)
                end
            end
        end
    end
end

-- Count the newest direct crossings that will remain after the neighbor
-- recovers. A section kept just for continuity cannot protect another one.
local function survivingSection(self,e,line)
    local c=self.cells[e.key]
    if not c or c.edited or c.paint==0 then return end
    local stage=self:dueStage(c)
    if not stage or stage.paint==0 then return end
    local count,slots,match,position=0,0
    for i=#e.lines,1,-1 do
        local l=e.lines[i]
        if not l.anchor and #l>=4 then
            count=count+1
            if l.keep<=stage.paint then slots=slots+1 end
            if l.stroke==line.stroke and l.sign==line.sign and l.atlas==line.atlas and l.width==line.width then
                match,position=l,count
            end
        end
    end
    if match and position<=slots then return match end
end

-- Only the next row due to expire can stay. Both ends must already
-- meet sections of the same real pass at exact millimetre coordinates.
local function connectsSurvivors(self,e,line)
    if line.anchor or line.stroke<=T.heavy then return false end -- legacy IDs describe levels
    local before,after=false,false
    for i=e.i-1,e.i+1 do
        for j=e.j-1,e.j+1 do
            local neighbor=self.traces.cells[T.id(i,j)]
            if neighbor and neighbor~=e then
                local l=survivingSection(self,neighbor,line)
                if l then
                    if l[#l-1]==line[1] and l[#l]==line[2] then before=true end
                    if l[1]==line[#line-1] and l[2]==line[#line] then after=true end
                    if before and after then return true end
                end
            end
        end
    end
    return false
end

-- Each slot remembers the stage required to retain it. Recovery preserves
-- the oldest slots but puts the newest real impressions in them. This also
-- works after a time skip, a change in wetness, or a second period of wear.
local function trim(self,e,level,anchor)
    local w=self.traces
    local slots,remove,incomplete={},0,0
    for _,l in ipairs(e.lines) do
        if not anchor or l.anchor==anchor then
            if #l<4 then
                incomplete=incomplete+1
            elseif level>0 and l.keep<=level then
                slots[#slots+1]=l.keep
            else
                remove=remove+1
            end
        end
    end
    if remove+incomplete==0 then return end
    if not anchor and level>0 and remove>0 and incomplete==0 and connectsSurvivors(self,e,e.lines[remove]) then
        -- Keep the original row ahead of the normal newest rows. It uses
        -- no light or medium slot and is reconsidered at the next stage.
        remove=remove-1
        table.insert(slots,1,T.heavy)
    end
    local survivors,slot,erase={},0,false
    for _,l in ipairs(e.lines) do
        if anchor and l.anchor~=anchor then
            survivors[#survivors+1]=l
        elseif remove>0 or #l<4 then
            if #l>=4 then remove=remove-1 end
            erase=erase or l.shown~=nil
            l.removed=true
            unlink(w,e,l)
        else
            slot=slot+1
            l.keep=slots[slot]
            survivors[#survivors+1]=l
        end
    end
    e.packed=nil
    e.lines=survivors
    if erase then
        self:eraseWearArea(e.i*.5,e.j*.5,.5)
        for _,l in ipairs(survivors) do l.shown=nil end
    end
    self:wearChanged(e,true)
    unindex(w,e)
    if level>0 or anchor then publish(self,e) end
end

function T:trimWear(c,level)
    local w,k=self.traces,T.id(c.i,c.j)
    if w.cells[k] then trim(self,w.cells[k],level) end
    if w.links[k] then
        for e in pairs(w.links[k]) do trim(self,e,level,k) end
    end
end

-- Format 2 stores chronological rows, including the recovery slot, original
-- depth index and path ID. The two coordinates use local millimetres.
function T:packWear(i,j)
    local e=self.traces.cells[T.id(i,j)]
    if not e then return "" end
    -- A save and a guest snapshot can share the same immutable text.
    -- Moving wheel tails, changed anchors and recovery invalidate it.
    if e.packed then return e.packed end
    local data={}
    for _,l in ipairs(e.lines) do
        if #l>=4 then
            local a,b=i,j
            if l.anchor then a,b=T.indices(l.anchor) end
            local row={l.level,l.atlas,l.width,l.sign,l.ux,l.uz,l.alpha,math.floor(a-i),math.floor(b-j),
                       l.keep,l.pass,l.stroke}
            for n=1,#l,2 do
                row[#row+1]=math.floor(l[n]-500*i)
                row[#row+1]=math.floor(l[n+1]-500*j)
            end
            data[#data+1]=table.concat(row," ")
        end
    end
    local text=table.concat(data,"|")
    if self.host then e.packed=text end
    return text
end

local function decode(data,i,j,format)
    local lines={}
    if #data>16384 or data:find("[^%d |%-]") then return end
    local first=format==1 and 10 or 13
    for row in data:gmatch("[^|]+") do
        local v={}
        for token in row:gmatch("%S+") do
            local n=tonumber(token)
            if not n or math.abs(n)>2147483647 then return end
            v[#v+1]=n
        end
        local n=v[1]
        if #v<first+3 or #v>first+31 or (#v-first)%2~=1 or not isLevel(n)
            or #lines>=T.maxPasses or v[2]<0 or v[2]>=60000 or v[3]<10 or v[3]>10000
            or math.abs(v[4])~=1 or v[5]^2+v[6]^2>1002000 or v[7]<0 or v[7]>1000
            or math.abs(v[8])>12 or math.abs(v[9])>12 then return end
        local l={level=n,atlas=v[2],width=v[3],sign=v[4],ux=v[5],uz=v[6],alpha=v[7]}
        if format==1 then
            if #lines>0 and lines[#lines].level>=n then return end
            l.keep,l.pass,l.stroke=n,0,n
        else
            l.keep,l.pass,l.stroke=v[10],v[11],v[12]
            if not isLevel(l.keep) or l.pass<0 or l.pass>T.maxPasses or l.stroke<1 then return end
        end
        if v[8]~=0 or v[9]~=0 then l.anchor=T.id(i+v[8],j+v[9]) end
        for p=first,#v,2 do
            if math.abs(v[p])>6500 or math.abs(v[p+1])>6500
                or (p>first and (v[p]-v[p-2])^2+(v[p+1]-v[p-1])^2>1000000) then return end
            l[#l+1]=500*i+v[p]
            l[#l+1]=500*j+v[p+1]
        end
        lines[#lines+1]=l
    end
    return lines
end

-- The guest already has a verified prefix. Decode only the new rows.
function T:appendWear(e,data)
    if self.host then return false end
    local lines=decode(data,e.i,e.j,2)
    if not lines or #lines==0 or #e.lines+#lines>T.maxPasses then return false end
    for _,line in ipairs(lines) do e.lines[#e.lines+1]=line end
    self:wearChanged(e,false)
    return true
end

local function sameLine(a,b)
    if not b or #a~=#b or a.stroke~=b.stroke or a.level~=b.level or a.keep~=b.keep
        or a.pass~=b.pass or a.anchor~=b.anchor or a.atlas~=b.atlas or a.sign~=b.sign
        or a.width~=b.width or a.alpha~=b.alpha or a.ux~=b.ux or a.uz~=b.uz then return false end
    for i=1,#a do if a[i]~=b[i] then return false end end
    return true
end

function T:readWear(i,j,data,format)
    local redraw=false
    local lines=decode(data,i,j,format)
    if not lines then return false end
    local w,k=self.traces,T.id(i,j)
    local c=self.cells[k]
    if self.host then
        if not c or c.kind~="wild" or not c.original or c.n==0 or c.softness==T.plantsOnly then return false end
        for _,l in ipairs(lines) do
            local source=self.cells[l.anchor or k]
            if not source or source.paint==0 or source.kind~="wild"
                or (format==1 and source.paint<l.level) then return false end
        end
    end
    local e=indexEntry(w,i,j)
    -- A join snapshot can follow a live append. Keep an unchanged prefix
    -- without drawing it twice. A removal replaces the affected square once.
    for n,prior in ipairs(e.lines) do
        if sameLine(prior,lines[n]) then
            lines[n]=prior
        else
            if prior.shown then redraw=true end
            prior.removed=true
        end
        if self.host then unlink(w,e,prior) end
    end
    if redraw then self:eraseWearArea(i*.5,j*.5,.5) end
    for _,l in ipairs(lines) do
        if redraw then l.shown=nil end
        if self.host then
            w.serial=math.max(w.serial,l.stroke)
            link(w,e,l)
        end
    end
    e.packed=nil
    e.lines=lines
    self:wearChanged(e,redraw)
    unindex(w,e)
    return true
end
