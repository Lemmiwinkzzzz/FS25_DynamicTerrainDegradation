-- Each stored tire line gets ten complete draws on the private system.
-- Cut between layers. Repeating individual points would create zero-length segments.
local T=DTD
local RANGE,EXIT=64,88
local MAX_POINTS,MAX_HANDLES=40,16
local LAYERS=10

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

local function draw(self,w,id,job,skip)
    local e,l=job.entry,job.line
    local r,g,b,blend,native=self:treadColor(e.key)
    -- There is no live wheel to supply the fallback RGB during replay.
    if not r or native then r,g,b,blend=0,0,0,0 end
    local c=self.cells[e.key]
    local profile=T.profile(c and c.softness or self.remoteSoftness[e.key])
    local index=l.level==T.light and 2 or l.level==T.medium and 3 or 4
    local depth=profile.depth[profile.passes[index]]*self.depthFactor
    local alpha=math.min(1,l.alpha*.001*profile.alpha)
    local ux,uz=l.ux*.001,l.uz*.001
    local uy=math.sqrt(math.max(0,1-ux*ux-uz*uz))
    for n=skip and 3 or 1,#l,2 do
        local x,z=l[n]*.001,l[n+1]*.001
        local y=job[n]
        if not y then
            y=getTerrainHeightAtWorldPos(self.world.root,x,0,z)
            job[n]=y
        end
        addTrackPoint(w.id,id,x,y,z,ux,uy,uz,r,g,b,alpha,depth,l.sign,true,blend)
    end
end

local function endpoint(l,i)
    return table.concat({l.level,l.atlas,l.width,l.sign,l[i],l[i+1]},"/")
end

-- Match exact millimetre endpoints only. Never draw a straight connector
-- over a missing square, across an edit, or between different treads.
local function prepare(w,v)
    local bucket=w.buckets[v.key]
    local jobs,starts,ends={},{},{}
    for _,e in pairs(bucket) do
        for _,l in pairs(e.lines) do
            if #l>=4 and l.shown~=v.id and not w.pending[e] then
                local a,b=endpoint(l,1),endpoint(l,#l-1)
                local j={entry=e,line=l,first=a,last=b}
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
    v.jobs,v.starts,v.index,v.dirty,v.layer=order,starts,1,false,1
end

local function current(w,v,j)
    if not j or j.line.shown==v.id then return false end
    if j.line.visit==v.id and j.line.copies>=v.layer then return false end
    local e=j.entry
    return w.cells[e.key]==e and e.lines[j.line.level]==j.line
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
                    print("[DTD] Wear Tracks 10x. Waiting for a private track slot.")
                    w.noSlot=true
                end
                w.wait=1000
                return
            end
            w.noSlot=nil
            local skip=false
            while current(w,v,j) and #j.line/2<=budget do
                draw(self,w,id,j,skip)
                local used=#j.line/2-(skip and 1 or 0)
                budget=budget-used
                w.submitted=(w.submitted or 0)+used
                j.line.visit,j.line.copies=v.id,v.layer
                if v.layer==LAYERS then j.line.shown=v.id end
                j,skip=v.starts[j.last],true
            end
            cutTrack(w.id,id)
            if current(w,v,j) then
                v.resume=j
            end
        end
    end
    if not v.resume and not v.jobs[v.index] then
        if v.layer==LAYERS or #v.jobs==0 then
            v.jobs,v.starts=nil,nil
        else
            v.index,v.layer=1,v.layer+1
        end
    end
end

local function update(self,w,dt)
    if not getCamera or not getTerrainHeightAtWorldPos then return end
    if not next(w.buckets) and not next(w.visible) then return end
    if not self:openWearRenderer() then return end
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
    local selected,nearest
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
                    -- Give each visible road its first layer before deeper passes.
                    local priority=(v.layer or 1)*RANGE^2+d
                    if (v.jobs or v.dirty) and (not nearest or priority<nearest) then
                        nearest,selected=priority,v
                    end
                end
            end
        end
    end
    if selected then
        replay(self,w,selected)
    else
        if w.submitted and not w.reported and not next(w.pending) then
            print(string.format("[DTD] Wear Tracks 10x. First nearby replay finished. %d points submitted.",w.submitted))
            w.reported=true
        end
        w.wait=200
    end
end

-- Only finished sections are eligible. A fresh vehicle mark belongs to
-- FS25 and does not count toward the ten persistent layers.
function T:wearChanged(e,restart)
    local v=self.traces.visible[e.bucket]
    if v then
        if restart then v.jobs,v.starts,v.resume=nil,nil,nil end
        v.dirty=true
        if not v.jobs then v.layer=1 end
    end
end

function T:replayWear(dt)
    local w=self.traces
    if w.failed or not g_currentMission.tireTrackSystem then return end
    local ok,err=pcall(update,self,w,dt)
    if not ok then self:wearFailure(err) end
end
