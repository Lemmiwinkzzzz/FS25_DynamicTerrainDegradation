-- Local rendering only. Reuse the mission's native tire material, shader
-- and atlas. The saved paths remain authoritative when FS25 recycles decals.
local T=DTD
local RANGE,EXIT=64,88
local MAX_POINTS,MAX_HANDLES=40,16

function T:releaseWear()
    local w=self.traces
    if w and w.system then
        for _,h in ipairs(w.handles) do pcall(w.system.destroyTrack,w.system,h.id) end
        w.handles,w.system={},nil
    end
end

-- Keep a small pool of disconnected strips. Never borrow a vehicle's ID.
local function acquire(w,l)
    for _,h in ipairs(w.handles) do
        if h.width==l.width and h.atlas==l.atlas then return h.id end
    end
    if #w.handles>=MAX_HANDLES then
        w.system:destroyTrack(table.remove(w.handles,1).id)
    end
    local id=w.system:createTrack(l.width*.001,l.atlas)
    if id~=nil and id~=false then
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
        local y=getTerrainHeightAtWorldPos(self.world.root,x,0,z)
        w.system:addTrackPoint(id,x,y,z,ux,uy,uz,r,g,b,alpha,depth,l.sign,true,blend)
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
            if #l>=4 and l.shown~=v.id then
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
    v.jobs,v.starts,v.index,v.dirty=order,starts,1,false
end

local function current(w,v,j)
    if not j or j.line.shown==v.id then return false end
    local e=j.entry
    return w.cells[e.key]==e and e.lines[j.line.level]==j.line
end

local function replay(self,w,v)
    if not v.jobs then prepare(w,v) end
    local budget=MAX_POINTS
    while budget>=16 and v.jobs[v.index] do
        local j=v.jobs[v.index]
        v.index=v.index+1
        if current(w,v,j) then
            local id=acquire(w,j.line)
            if id==nil then
                v.index=v.index-1
                w.wait=1000
                return
            end
            local skip=false
            while current(w,v,j) and #j.line/2<=budget do
                draw(self,w,id,j,skip)
                budget=budget-#j.line/2
                j.line.shown=v.id
                j,skip=v.starts[j.last],true
            end
            w.system:cutTrack(id)
            if current(w,v,j) then
                v.index=v.index-1
                v.jobs[v.index]=j
            end
        end
    end
    if not v.jobs[v.index] then v.jobs,v.starts=nil,nil end
end

local function update(self,w,dt)
    local system=g_currentMission.tireTrackSystem
    if not system or not getCamera or not getTerrainHeightAtWorldPos then return end
    if not w.system then
        if getTyreTracksSegmentsCoeff and getTyreTracksSegmentsCoeff()<=0 then return end
        if not system.createTrack or not system.addTrackPoint or not system.cutTrack or not system.destroyTrack then return end
        w.system=system
    end
    w.wait=(w.wait or 0)-dt
    if w.wait>0 then return end
    local camera=getCamera()
    if not camera or camera==0 then return end
    local x,_,z=getWorldTranslation(camera)
    if not T.finite(x) or not T.finite(z) then return end
    w.x,w.z=x,z
    -- Hysteresis prevents repeated drawing at the boundary.
    for b,v in pairs(w.visible) do
        if not w.buckets[b] or (x-v.x)^2+(z-v.z)^2>EXIT^2 then w.visible[b]=nil end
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
                    if (v.jobs or v.dirty) and (not nearest or d<nearest) then
                        nearest,selected=d,v
                    end
                end
            end
        end
    end
    if selected then replay(self,w,selected) else w.wait=200 end
end

-- Do not stack a saved copy over the live impression when it is created.
function T:wearChanged(e,line,live)
    local w=self.traces
    local v=w.visible[e.bucket]
    if live and w.x then
        local i,j=T.indices(e.bucket)
        local x,z=i*16+8,j*16+8
        if not v and (x-w.x)^2+(z-w.z)^2<=RANGE^2 then
            v={key=e.bucket,id={},x=x,z=z,dirty=true}
            w.visible[e.bucket]=v
        end
        if v then line.shown=v.id end
    end
    if v and line.shown~=v.id then v.dirty=true end
end

function T:replayWear(dt)
    local w=self.traces
    if w.failed or not g_currentMission.tireTrackSystem then return end
    local ok,err=pcall(update,self,w,dt)
    if not ok then
        w.failed=true
        print("[DTD] Wear Track display paused. Terrain wear continues. "..tostring(err))
        self:releaseWear()
    end
end
