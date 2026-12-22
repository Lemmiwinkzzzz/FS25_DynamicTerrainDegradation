-- Draw each retained real crossing once per visit, on the private renderer.
local T=DTD
local RANGE,EXIT=64,88
local MAX_POINTS,MAX_HANDLES=40,16
local MAX_VISITS=256
local STARTUP_DELAY_MS=3000
local REFRESH_AFTER_MS=5000
local WEAR_OPACITY=1.30
-- Positions and widths are in millimetres. Surface heights are in metres.
local MAX_SPAN=660
local MAX_DRIFT=1.5
local MAX_HEIGHT_ERROR=.003
local MAX_EDGE_SHIFT=3
local STOP_STEP=180 -- Match the wheel sampling distance in Runtime.lua.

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

-- Simplify one saved section at a time. Keeping both endpoints lets a
-- brush edit or recovery remove the section independently of its neighbors.
local function straight(l,h)
    local n=#l-1
    local dx,dz=l[n]-l[1],l[n+1]-l[2]
    local length2=dx*dx+dz*dz
    if length2==0 or length2>MAX_SPAN*MAX_SPAN then return false end
    -- Preserve short stopping steps, including provisional wheel tails.
    local tx,tz=l[n]-l[n-2],l[n+1]-l[n-1]
    if tx*tx+tz*tz<STOP_STEP*STOP_STEP then return false end
    local dy=h[n]-h[1]
    local prior=0
    for i=3,n-2,2 do
        local x,z=l[i]-l[1],l[i+1]-l[2]
        local along=x*dx+z*dz
        local cross=x*dz-z*dx
        if along<=prior or along>=length2 or cross*cross>MAX_DRIFT*MAX_DRIFT*length2
            or math.abs(h[i]-h[1]-dy*along/length2)>MAX_HEIGHT_ERROR then return false end
        prior=along
    end
    return true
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
    local alpha=math.min(1,l.alpha*.001*profile.alpha*WEAR_OPACITY)
    local ux,uz=l.ux*.001,l.uz*.001
    local uy=math.sqrt(math.max(0,1-ux*ux-uz*uz))
    -- The first point of a joined section was already submitted. Keep
    -- the first new sample if the surface appearance or tire tilt changed.
    local tip=w.tip
    if skip and #l>4 then heights[1]=tip.y end
    local simplify=#l>4 and straight(l,heights)
    if simplify and skip then
        simplify=tip.r==r and tip.g==g and tip.b==b and tip.blend==blend
            and tip.alpha==alpha and tip.depth==depth
        if simplify and (ux~=tip.ux or uz~=tip.uz) then
            -- Limit the change in tilt at half the tire width.
            local dx,dy,dz=ux-tip.ux,uy-tip.uy,uz-tip.uz
            local tilt=dx*dx+dy*dy+dz*dz
            simplify=tilt*l.width*l.width<=4*MAX_EDGE_SHIFT*MAX_EDGE_SHIFT
        end
    end
    if job.follow and #job.follow.line>4 then
        tip=tip or {}
        w.tip=tip
        tip.y,tip.ux,tip.uy,tip.uz=heights[#l-1],ux,uy,uz
        tip.r,tip.g,tip.b,tip.blend,tip.alpha,tip.depth=r,g,b,blend,alpha,depth
    end
    local stride=simplify and #l-2 or 2
    for n=skip and 1+stride or 1,#l,stride do
        local x,z=l[n]*.001,l[n+1]*.001
        local y=heights[n]
        addTrackPoint(w.id,id,x,y,z,ux,uy,uz,r,g,b,alpha,depth,l.sign,true,blend)
    end
    return simplify and 1 or #l/2-1
end

local function endpoint(l,i)
    return string.format("%d/%d/%d/%d/%d/%d",l.stroke,l.atlas,l.width,l.sign,l[i],l[i+1])
end

-- Snapshot references only (at most 32 x 32 cells). A join, a brush edit
-- or a moving tire can change the live bucket between updates.
local function begin(w,v)
    local entries={}
    for _,e in pairs(v.dirty and w.buckets[v.key] or v.changes) do
        entries[#entries+1]=e
    end
    v.dirty,v.changes=false,nil
    v.build={entries=entries,cell=1,slot=1,starts={},ends={}}
    v.jobs,v.index,v.cycles={},1,false
end

-- Link exact millimetre endpoints as they arrive. Drop both search tables
-- before drawing. A separate list of sorted jobs is unnecessary.
local function prepare(w,v)
    local b=v.build
    for _=1,MAX_VISITS do
        local e=b.entries[b.cell]
        if not e then
            v.build=nil
            return true
        end
        local l=e.lines[b.slot]
        if not l or w.pending[e] or w.cells[e.key]~=e then
            b.cell,b.slot=b.cell+1,1
        else
            if #l>=4 and l.shown~=v.id then
                local first,last=endpoint(l,1),endpoint(l,#l-1)
                local prev=b.ends[first]
                local job={entry=e,line=l,slot=b.slot,revision=e.revision,follow=b.starts[last]}
                if prev then prev.follow,job.connected=job,true end
                if job.follow then job.follow.connected=true end
                v.jobs[#v.jobs+1]=job
                b.starts[first],b.ends[last]=job,job
            end
            b.slot=b.slot+1
        end
    end
end

local function current(w,v,j)
    if not j or j.line.shown==v.id then return false end
    local e=j.entry
    return w.cells[e.key]==e and e.lines[j.slot]==j.line and e.revision==j.revision and not w.pending[e]
end

local function replay(self,w,v)
    if not v.jobs then begin(w,v) end
    if v.build and not prepare(w,v) then return end
    local budget,visits=MAX_POINTS,MAX_VISITS
    while budget>=16 and visits>0 do
        visits=visits-1
        local j=v.resume
        v.resume=nil
        if not j then
            j=v.jobs[v.index]
            if not j then
                -- A closed loop can have no start. Check any remaining jobs.
                if v.cycles then
                    v.jobs=nil
                    self:finishWearHeights(w,v)
                    return
                end
                v.index,v.cycles=1,true
            else
                v.index=v.index+1
                if not v.cycles and j.connected then j=nil end
            end
        end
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
            local before,segments=budget,0
            while current(w,v,j) and #j.line/2<=budget do
                local heights=self:wearHeights(w,v,j.line,skip)
                if not heights then break end
                segments=segments+draw(self,w,id,j,skip,heights)
                -- Charge the original samples to bound work even on straight roads.
                budget=budget-(#j.line/2-(skip and 1 or 0))
                v.drawn=true
                j.line.shown=v.id
                j,skip=j.follow,true
            end
            if skip then
                cutTrack(w.id,id)
                -- One additional starting point per uninterrupted strip.
                w.submitted=(w.submitted or 0)+segments+1
                w.segments=(w.segments or 0)+segments
                w.original=(w.original or 0)+before-budget-1
            end
            if current(w,v,j) then
                v.resume=j
                break
            end
        end
    end
end

local function report(w,label)
    print(string.format("[DTD] Wear Tracks. %s. %d points submitted. %d segments for %d recorded steps.",
        label,w.submitted-(w.refreshBase or 0),w.segments-(w.refreshSegments or 0),
        w.original-(w.refreshOriginal or 0)))
    w.refreshBase,w.refreshSegments,w.refreshOriginal=nil,nil,nil
    w.reported=true
end

local function update(self,w,dt)
    if not getCamera or not getTerrainHeightAtWorldPos then return end
    if not next(w.buckets) and not next(w.visible) then
        if self.synced then w.refreshed=true end -- No saved lines to restore.
        return
    end
    if not self:openWearRenderer() then return end
    self:beginWearHeights(w,dt)
    -- The initial replay may run behind the loading screen. Count play time
    -- only after the local game is running and the guest has its snapshot.
    local playing=not w.refreshed and self.synced and g_currentMission.isRunning
        and not (g_gui and g_gui.getIsGuiVisible and g_gui:getIsGuiVisible())
    if playing and w.playMs then w.playMs=w.playMs+dt end
    w.wait=(w.wait or 0)-dt
    if w.wait>0 then return end
    local camera=getCamera()
    if not camera or camera==0 then return end
    local x,_,z=getWorldTranslation(camera)
    if not T.finite(x) or not T.finite(z) then return end
    -- A successful submission cannot tell us whether FS25 kept the marks.
    -- Expire only visits that were near this camera at game start. A player
    -- who left and returned already has a fresh visit. Drop old jobs and
    -- height samples together, before the normal bounded replay below.
    local arm=playing and not w.playMs
    local refresh=playing and w.playMs and w.playMs>=REFRESH_AFTER_MS
    local cleared=0
    for b,v in pairs(w.visible) do
        local d=(x-v.x)^2+(z-v.z)^2
        local outside=not w.buckets[b] or d>EXIT^2
        if outside or (refresh and v.onLoad and v.drawn and d<=RANGE^2) then
            self:eraseWearArea(v.x-8,v.z-8,16)
            if w.failed then return end
            w.visible[b]=nil
            if not outside then cleared=cleared+1 end
        end
    end
    if refresh then
        w.refreshed=true
        print(string.format("[DTD] Wear Tracks. Automatic refresh after %d ms of gameplay. Cleared %d startup tiles.",
            REFRESH_AFTER_MS,cleared))
        if cleared>0 then
            w.refreshBase,w.refreshSegments,w.refreshOriginal=w.submitted,w.segments,w.original
            return -- Start the new visit on the next update, after the clear.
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
                    if arm then v.onLoad=true end
                    if v.jobs or v.dirty or v.changes then
                        if not nearest or d<nearest then nearest,selected=d,v end
                    elseif v.checkAt and w.probe.clock>=v.checkAt and (not closest or d<closest) then
                        closest,review=d,v
                    end
                end
            end
        end
    end
    if arm then
        w.playMs=0
        if not next(w.visible) then w.refreshed=true end
    end
    -- Recheck another settled tile with the remaining samples. This
    -- shares the update limit even while a guest receives more roads.
    if selected then replay(self,w,selected) end
    if review and w.probe.remaining>0 then
        self:recheckWearHeights(w,review)
    elseif not selected then
        if w.refreshBase and not next(w.pending) then
            report(w,"Refresh finished")
        elseif w.submitted and not w.reported and not next(w.pending) then
            report(w,"First nearby replay finished")
        end
        w.wait=200
    end
end

-- Wait for the wheel to leave the cell before presenting its final path.
function T:wearChanged(e,restart)
    local v=self.traces.visible[e.bucket]
    if v and not v.dirty then
        -- Invalidate obsolete links without restarting the other cells.
        if restart then e.revision=(e.revision or 0)+1 end
        v.changes=v.changes or {}
        v.changes[e.key]=e
    end
end

function T:replayWear(dt)
    local w=self.traces
    if w.failed or not g_currentMission.tireTrackSystem then return end
    -- Delay only display. Loading, vehicle sampling and guest sync keep running.
    -- The timer belongs to this map and is independent of camera visits.
    if (w.startupMs or 0)<STARTUP_DELAY_MS then
        w.startupMs=(w.startupMs or 0)+dt
        if w.startupMs<STARTUP_DELAY_MS then return end
        print("[DTD] Wear Tracks. Replay delay complete ("..STARTUP_DELAY_MS.." ms).")
    end
    local ok,err=pcall(update,self,w,dt)
    if not ok then self:wearFailure(err) end
end
