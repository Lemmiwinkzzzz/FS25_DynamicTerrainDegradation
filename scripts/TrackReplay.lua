-- Draw each retained real crossing once per visit, on the private renderer.
local T=DTD
local RANGE,EXIT=64,88
local MAX_POINTS,MAX_HANDLES=40,16

-- Keep a small pool of disconnected strips. Never borrow a vehicle's ID.
local function acquire(w,l)
    for _,h in ipairs(w.handles) do
        if h.width==l.width and h.atlas==l.atlas then return h.id end
    end
    if #w.handles>=MAX_HANDLES then
        destroyTrack(w.id,table.remove(w.handles,1).id)
    end
    local id=createTrack(w.id,l.width*.001,l.atlas)
    if type(id)=="number" and id>=0 then
        w.handles[#w.handles+1]={width=l.width,atlas=l.atlas,id=id}
        return id
    end
end

local function draw(self,w,id,job,skip,heights)
    local e,l=job.entry,job.line
    local r,g,b,blend,native=self:treadColor(e.key)
    -- There is no live wheel to supply the fallback RGB during replay.
    if not r or native then r,g,b,blend=0,0,0,0 end
    local c=self.cells[e.key]
    local profile=T.profile(c and c.softness or self.remoteSoftness[e.key])
    local index=l.level==T.light and 2 or l.level==T.medium and 3 or 4
    local depth=(profile.depth[l.pass] or profile.depth[profile.passes[index]])*self.depthFactor
    local alpha=math.min(1,l.alpha*.001*profile.alpha)
    local ux,uz=l.ux*.001,l.uz*.001
    local uy=math.sqrt(math.max(0,1-ux*ux-uz*uz))
    for n=skip and 3 or 1,#l,2 do
        local x,z=l[n]*.001,l[n+1]*.001
        local y=heights[n]
        addTrackPoint(w.id,id,x,y,z,ux,uy,uz,r,g,b,alpha,depth,l.sign,true,blend)
    end
end

local function endpoint(l,i)
    return table.concat({l.stroke,l.atlas,l.width,l.sign,l[i],l[i+1]},"/")
end

-- Match exact millimetre endpoints only. Never draw a straight connector
-- over a missing square, across an edit, or between different treads.
local function prepare(w,v)
    local bucket=w.buckets[v.key]
    local jobs,starts,ends={},{},{}
    for _,e in pairs(bucket) do
        for slot,l in ipairs(e.lines) do
            if #l>=4 and l.shown~=v.id and not w.pending[e] then
                local a,b=endpoint(l,1),endpoint(l,#l-1)
                local j={entry=e,line=l,first=a,last=b,slot=slot}
                jobs[#jobs+1],starts[a],ends[b]=j,j,j
            end
        end
    end
    local order={}
    for _,j in ipairs(jobs) do
        if not ends[j.first] then order[#order+1]=j end
    end
    -- Include cycles and isolated pieces. Drawn sections are skipped.
    for _,j in ipairs(jobs) do order[#order+1]=j end
    v.jobs,v.starts,v.index,v.dirty=order,starts,1,false
end

local function current(w,v,j)
    if not j or j.line.shown==v.id then return false end
    local e=j.entry
    return w.cells[e.key]==e and e.lines[j.slot]==j.line
end

local function replay(self,w,v)
    if not v.jobs then prepare(w,v) end
    local budget=MAX_POINTS
    while budget>=16 and (v.resume or v.jobs[v.index]) do
        local j=v.resume or v.jobs[v.index]
        if not v.resume then v.index=v.index+1 end
        v.resume=nil
        if current(w,v,j) then
            local id=acquire(w,j.line)
            if id==nil then
                v.resume=j
                if not w.noSlot then
                    print("[DTD] Wear Tracks. Waiting for a private track slot.")
                    w.noSlot=true
                end
                w.wait=1000
                return
            end
            w.noSlot=nil
            local skip=false
            while current(w,v,j) and #j.line/2<=budget do
                local heights=self:wearHeights(w,v,j.line,skip)
                if not heights then break end
                draw(self,w,id,j,skip,heights)
                local used=#j.line/2-(skip and 1 or 0)
                budget=budget-used
                w.submitted=(w.submitted or 0)+used
                j.line.shown=v.id
                j,skip=v.starts[j.last],true
            end
            if skip then cutTrack(w.id,id) end
            if current(w,v,j) then
                v.resume=j
                break
            end
        end
    end
    if not v.resume and not v.jobs[v.index] then
        v.jobs,v.starts=nil,nil
        self:finishWearHeights(w,v)
    end
end

local function update(self,w,dt)
    if not getCamera or not getTerrainHeightAtWorldPos then return end
    if not next(w.buckets) and not next(w.visible) then return end
    if not self:openWearRenderer() then return end
    self:beginWearHeights(w,dt)
    w.wait=(w.wait or 0)-dt
    if w.wait>0 then return end
    local camera=getCamera()
    if not camera or camera==0 then return end
    local x,_,z=getWorldTranslation(camera)
    if not T.finite(x) or not T.finite(z) then return end
    -- Hysteresis prevents repeated drawing at the boundary.
    for b,v in pairs(w.visible) do
        if not w.buckets[b] or (x-v.x)^2+(z-v.z)^2>EXIT^2 then
            self:eraseWearArea(v.x-8,v.z-8,16)
            if w.failed then return end
            w.visible[b]=nil
        end
    end
    local selected,nearest,review,closest
    for i=math.floor((x-RANGE)/16),math.floor((x+RANGE)/16) do
        for j=math.floor((z-RANGE)/16),math.floor((z+RANGE)/16) do
            local key=T.id(i,j)
            if w.buckets[key] then
                local bx,bz=i*16+8,j*16+8
                local d=(x-bx)^2+(z-bz)^2
                if d<=RANGE^2 then
                    local v=w.visible[key]
                    if not v then
                        v={key=key,id={},x=bx,z=bz,dirty=true}
                        w.visible[key]=v
                    end
                    if v.jobs or v.dirty then
                        if not nearest or d<nearest then nearest,selected=d,v end
                    elseif v.checkAt and w.probe.clock>=v.checkAt and (not closest or d<closest) then
                        closest,review=d,v
                    end
                end
            end
        end
    end
    -- Recheck another settled tile with the remaining samples. This
    -- shares the update limit even while a guest receives more roads.
    if selected then replay(self,w,selected) end
    if review and w.probe.remaining>0 then
        self:recheckWearHeights(w,review)
    elseif not selected then
        if w.submitted and not w.reported and not next(w.pending) then
            print(string.format("[DTD] Wear Tracks. First nearby replay finished. %d points submitted.",w.submitted))
            w.reported=true
        end
        w.wait=200
    end
end

-- Wait for the wheel to leave the cell before presenting its final path.
function T:wearChanged(e,restart)
    local v=self.traces.visible[e.bucket]
    if v then
        if restart then v.jobs,v.starts,v.resume=nil,nil,nil end
        v.dirty=true
    end
end

function T:replayWear(dt)
    local w=self.traces
    if w.failed or not g_currentMission.tireTrackSystem then return end
    local ok,err=pcall(update,self,w,dt)
    if not ok then self:wearFailure(err) end
end
