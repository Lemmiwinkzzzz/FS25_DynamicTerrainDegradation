-- Dynamic Terrain Degradation. Grid coordinates are signed half-metres in world space.
DTD = {version = "0.4.0.1"}
local T = DTD
-- Recovery follows the paint stages. Passes one to three affect treads only.
local stages = {
    {passes=4,  paint=0,   depth=.037},
    {passes=10, paint=32,  depth=.032},
    {passes=15, paint=72,  depth=.026},
    {passes=20, paint=112, depth=.020}
}
T.light,T.medium,T.heavy=stages[2].paint,stages[3].paint,stages[4].paint
local WEAR_PASSES=stages[1].passes
-- Softness in thousandths keeps thresholds identical on host, guest and disk.
-- A negative value permits vegetation changes only. Fields use neutral treads.
T.maxPasses=50 -- Firm ground reaches heavy at 40 and clears both shoulders at 50.
T.neutral=600
T.recoveryDelay=1 -- Snow-free months after traffic on non-field ground.
T.plantsOnly=-1
local profiles={}
function T.profile(softness)
    local s=softness or T.neutral
    if profiles[s] then return profiles[s] end
    local rate=s<=600 and (.5+s/1200) or (1+(s-600)/800)
    local p={alpha=1+(rate-1)*.1,depth={.045*rate,.043*rate,.040*rate},passes={WEAR_PASSES}}
    -- Anchor tread depth to each actual paint threshold, even on firm soil.
    for index=2,#stages do
        local a,b=stages[index-1],stages[index]
        local first=p.passes[index-1]
        local last=math.ceil(b.passes/rate-1e-7)
        p.passes[index]=last
        for n=first,last do
            local t=(n-first)/(last-first)
            p.depth[n]=(a.depth+(b.depth-a.depth)*t)*rate
        end
    end
    p.limit=p.passes[#stages]
    profiles[s]=p
    return p
end

function T.treadPasses(n,softness)
    if softness==T.plantsOnly then return 0 end
    return math.min(n,T.profile(softness).limit)
end

function T.id(i,j)
    return i * 262144 + j
end

function T.indices(id)
    local j = (id + 131072) % 262144 - 131072
    return (id-j)/262144, j
end

function T.finite(n)
    return type(n) == "number" and math.abs(n) < 60000
end

function T:reset()
    self:resetWearTracks()
    self.cells,self.order,self.marks = {},{},{}
    self.palette,self.remoteColors,self.remoteSoftness=nil,{},{}
    self.remoteMud,self.muddy,self.dryCursor={},{},1
    self.weatherWait,self.weatherState=nil,nil
    self.snowPaused=false
    self:setWetness(0)
    self.soilMemory=setmetatable({},{__mode="k"})
    self.previews=setmetatable({},{__mode="k"})
    self.routes=setmetatable({},{__mode="k"})
    self.cool=setmetatable({},{__mode="k"})
    self.expire={}
    self.tick,self.sweep,self.days,self.months = 0,1,0,0
    self.deadlines,self.scanningBlock={},nil
    self.lastDay,self.lastSlice,self.readOnly = nil,0,false
    self.waited,self.editCursor=0,1
    self.net = {out={},head=1,peers=setmetatable({},{__mode="k"}),elapsed=0}
    self.world,self.paintWarning,self.trackWarning = nil,nil,nil
end

function T:advance(dt, day, length)
    self.tick = self.tick + dt
    if self.snowPaused then
        -- The first clear update sets a fresh calendar reference. A sleep
        -- that ends at thaw must not add the intervening days to recovery.
        self.lastDay=nil
    elseif day then
        local delta = math.max(0,day-(self.lastDay or day))
        self.days,self.months = self.days+delta,self.months+delta/math.max(1,length)
        self.lastDay = day
    end
    -- Expiry buckets avoid scanning every wheel's complete travel history.
    local slice = math.floor(self.tick/1000)
    if slice > self.lastSlice then
        for stamp,items in pairs(self.expire) do
            if stamp <= slice then
                for _,v in ipairs(items) do
                    if v[1][v[2]] == v[3] then v[1][v[2]]=nil end
                end
                self.expire[stamp]=nil
            end
        end
        self.lastSlice=slice
    end
end

-- Each block stores a conservative earliest recovery month. An earlier
-- deadline can only prompt an extra check. Rebuild the minimum during
-- the normal bounded sweep, without allocating a timer for every cell.
local BLOCK=128
function T:schedule(c)
    if not c.slot then return end
    local block=math.floor((c.slot-1)/BLOCK)
    local due=math.min((c.months or self.months)+1,c.cover or math.huge,c.feather or math.huge)
    if due<(self.deadlines[block] or math.huge) then self.deadlines[block]=due end
end

function T:insert(c)
    local k = T.id(c.i,c.j)
    c.slot = #self.order+1
    self.order[c.slot],self.cells[k]=c,c
    self:schedule(c)
    if c.mud then self:setMud(c,c.mud) end
end

function T:mark(c,passes)
    local count=T.treadPasses(passes,c.softness)
    local k = T.id(c.i,c.j)
    if (self.marks[k] or 0) == count then return end
    self.marks[k] = count>0 and count or nil
    self:emit({kind=1,i=c.i,j=c.j,value=count,softness=c.softness})
end

function T:retire(c)
    self:trimWear(c,0)
    self:mark(c,0)
    if c.mud then self:setMud(c,nil) end
    local tail = self.order[#self.order]
    -- Moving an unscanned tail into a scanned slot must not hide it from a guest.
    if tail~=c and self.net.scanning then self:joinMoved(c.slot,tail) end
    self.order[c.slot],tail.slot = tail,c.slot
    self.order[#self.order] = nil
    if tail~=c then self:schedule(tail) end
    self.cells[T.id(c.i,c.j)] = nil
end

-- Never restore vegetation, paint or tire marks over an external edit.
function T:forgetEdit(c)
    c.edited=true
    local x,z=c.i*.5,c.j*.5
    self:eraseFleeting(x,z,x+.5,z,x,z+.5)
    -- A recovery message can still be queued after its cell was retired.
    if self.cells[T.id(c.i,c.j)]==c then self:retire(c) end
end

function T:checkEdit(c)
    if not c.lastPaint or c.edited then return false end
    local valid,observed,full=self:inspectTexture(c)
    if valid==false then self:forgetEdit(c) end
    return valid==false,observed,full
end

function T:clockStamp(c)
    -- Store the start of recovery in the existing save field. Only traffic
    -- adds the delay. Subsequent stages advance from that date each month.
    c.days,c.months = self.days,self.months+(c.kind=="wild" and T.recoveryDelay or 0)
    self:schedule(c)
end

function T.stage(passes,softness)
    local thresholds=T.profile(softness).passes
    for i=#stages,2,-1 do
        if passes>=thresholds[i] then return stages[i].paint end
    end
    return 0
end

function T:pass(i,j,vehicle,allowCrop,opposite)
    if self.readOnly then return end
    local k = T.id(i,j)
    local hits = self.cool[vehicle]
    if not hits then hits={}; self.cool[vehicle]=hits end
    local c = self.cells[k]
    local last=self.soilMemory[vehicle]
    if last and not self:remembered(vehicle,i,j) then self.soilMemory[vehicle]=nil end
    if c and (hits[k] or 0)>self.tick then return end
    -- A tire can reach this spot before the next maintenance sweep.
    if c and c.kind=="wild" and (self.months-c.months+1e-6>=1 or (c.cover and c.cover<=self.months+1e-6)) then
        self:recover(c)
        c=self.cells[k]
    end
    local ground,kind,fruit,damaged,softness = self:classify(i,j,c,allowCrop)
    if not kind then return end
    if c and (c.ground~=ground or c.kind~=kind or c.fruit~=fruit) then
        self:forgetEdit(c)
        c=nil
    end
    local baseline
    if kind=="wild" and not (c and c.legacyPaint) then
        local valid
        valid,baseline=self:inspectTexture(c or {i=i,j=j})
        if valid==false then
            -- The current crossing is pass one on the newly painted surface.
            self:forgetEdit(c)
            c=nil
            ground,kind,fruit,damaged,softness=self:classify(i,j,nil,allowCrop)
            if not kind then return end
        elseif valid==nil and c and c.original then
            return
        end
    end
    if not c then
        c={i=i,j=j,ground=ground,kind=kind,fruit=fruit,softness=softness,n=0,paint=0,patches={}}
        self:insert(c)
    end
    if baseline and not c.original then self:capture(c,baseline) end
    if kind=="wild" and c.softness~=T.plantsOnly then
        local localSoil=self:observe(vehicle,c,baseline)
        if not c.soil then
            c.soil=localSoil or (opposite and self:oppositeSoil(vehicle,opposite))
                or self:remembered(vehicle,i,j) or self.world.dirt
        end
    end
    local stop = self.tick+6000
    local stamp = math.ceil(stop/1000)
    self.expire[stamp] = self.expire[stamp] or {}
    table.insert(self.expire[stamp],{hits,k,stop})
    hits[k] = stop
    if kind=="crop" and #c.patches>0 then
        if damaged then self:clockStamp(c); return end
        c.patches,c.n={},0
    end
    self:clockStamp(c)
    if kind=="wild" and c.softness~=T.plantsOnly and c.n<T.maxPasses and self.wearBonus>0 then
        c.bonus=(c.bonus or 0)+self.wearBonus
    end
    c.n = math.min(kind=="wild" and T.maxPasses or 25,c.n+1)
    -- Vegetation and field rules use actual visits. Only soil wear and
    -- the depth of new impressions use extra progress from wet traffic.
    if c.n>=WEAR_PASSES then self:damage(c) end
    if kind~="wild" then
        if kind=="grass" and c.n>=WEAR_PASSES then self:mark(c,c.n) end
        return
    end
    if c.softness==T.plantsOnly then return end
    local wear=T.wear(c)
    self:mark(c,wear)
    local level=math.max(c.paint,T.stage(wear,c.softness))
    local covered=(c.cover or 0)>self.months+1e-6
    local previous=c.paint
    local wetRoad=self:needsMud(c) and (level>0 or covered or self:sharedPaint(c,true))
    if not c.legacyPaint and (level>c.paint or wetRoad) then
        local applied=self:paintCell(c,math.max(level,T.light),true)
        if applied then
            c.paint=level
        elseif applied==false then self:forgetEdit(c); return end
    end
    -- One accepted crossing can add at most one trace, even if wet wear
    -- advanced by two. Record only after a confirmed paint transition.
    -- The slot survives down to the first stage reached by this crossing
    -- or the next stage if the vehicle is between two thresholds.
    local keep
    if not c.legacyPaint and c.paint==level and c.paint>=T.light and previous<T.heavy then
        keep=previous==0 and c.paint or previous==T.light and T.medium or T.heavy
    end
    return c.n>=WEAR_PASSES and c or nil,keep,true
end

-- Older saves can have a different pass count for the same paint strength.
local function dirtStage(paint)
    for i=#stages,2,-1 do
        if paint>=stages[i].paint then return i end
    end
    return 1
end

-- The recovery sweep can reach adjacent cells on different frames.
-- Use the stage due at the same time on both sides of a tire segment.
function T:dueStage(c,elapsed)
    -- A neighbor still in its delay must keep its current stage.
    local index=dirtStage(c.paint)-math.max(0,elapsed or math.floor(self.months-c.months+1e-6))
    return stages[index],index
end

-- Directly worn plants can keep their matching immediate neighbors
-- clear until the last recovery stage. An indirect change never propagates.
function T:plantDeadline(c)
    if c.n>=WEAR_PASSES or #c.patches==0 then return end
    local latest
    for _,offset in ipairs(self.neighbors) do
        local source=self.cells[T.id(c.i+offset[1],c.j+offset[2])]
        if source and source.kind=="wild" and source.n>=WEAR_PASSES then
            local due=source.months+dirtStage(source.paint)
            if due>self.months+1e-6 and (not latest or due>latest) then
                for _,p in ipairs(c.patches) do
                    for _,q in ipairs(source.patches) do
                        if p.name:sub(1,1)=="@" and q.name==p.name and q.before==p.before and self:currentPatch(source,q) then
                            latest=due
                        end
                    end
                end
            end
        end
    end
    return latest
end

-- Erase only the recovered half-metre square. A zero strength by itself
-- stops enhancing new marks but cannot remove a segment already drawn.
function T:eraseTracks(i,j)
    local k=T.id(i,j)
    self.marks[k],self.remoteColors[k],self.remoteSoftness[k],self.remoteMud[k]=nil,nil,nil,nil
    self:clearImpressions(i,j)
end

function T:clearImpressions(i,j)
    if self:ground(i,j)~=-1 then return end
    local x,z=i*.5,j*.5
    local erase=FSDensityMapUtil.eraseTireTrack
    if erase and pcall(erase,x,z,x+.5,z,x,z+.5) then return end
    self:eraseFleeting(x,z,x+.5,z,x,z+.5)
    if not self.trackWarning then
        self.trackWarning=true
        print("[DTD] Tire track removal unavailable. Terrain recovery continues.")
    end
end

local function clearRecoveredTracks(self,c)
    if c.kind~="wild" or not self.marks[T.id(c.i,c.j)] then return end
    self:trimWear(c,0)
    self:eraseTracks(c.i,c.j)
    self:emit({kind=0,i=c.i,j=c.j,recovered=c})
end

function T:recover(c)
    -- A returning wheel can reach a pending recovery before the next sweep.
    if self.snowPaused or (c.retryPaint and self.tick<c.retryPaint) then return end
    local elapsed=math.floor(self.months-c.months+1e-6)
    -- A half-metre plant cell can recover before its shared paint position.
    if c.feather and c.feather<=self.months+1e-6 then c.feather=nil end
    if c.cover and c.cover<=self.months+1e-6 then
        if c.paint==0 then
            local ok=self:paintCell(c,0)
            if ok==nil then return end
            if not ok then self:forgetEdit(c); return end
        end
        c.cover=nil
        if c.n==0 and #c.patches==0 then self:retire(c); return end
    end
    if elapsed<1 or (c.cover and c.n==0 and #c.patches==0) then return end
    if c.kind=="crop" and #c.patches>0 and elapsed<3 then return end
    if c.kind=="wild" and c.paint>0 then
        -- Apply only the final visible stage after a time skip. Preserve
        -- fractional months and the original patches until vegetation returns.
        local target,index=self:dueStage(c,elapsed)
        if target then
            local applied=self:restore(c,target.paint)
            if applied==nil then return end
            if not applied then
                self:forgetEdit(c)
                return
            end
            c.paint,c.n,c.bonus=target.paint,T.profile(c.softness).passes[index],nil
            self:trimWear(c,target.paint)
            c.months=c.months+elapsed
            if target.paint==0 then
                clearRecoveredTracks(self,c)
            else
                self:mark(c,c.n)
            end
            return
        end
    end
    -- A time skip can cross the bare stage. Also handle vegetation-only wear.
    local deadline=c.kind=="wild" and self:plantDeadline(c)
    if c.feather then deadline=math.max(c.feather,deadline or 0) end
    if deadline then
        if c.paint>0 then
            local applied=self:restore(c,0)
            if applied==nil then return end
            if not applied then self:forgetEdit(c); return end
            c.paint=0
        end
        clearRecoveredTracks(self,c)
        c.n,c.months,c.bonus=0,deadline-1,nil
        return
    end
    local applied=self:restore(c)
    if applied then
        clearRecoveredTracks(self,c)
        if c.cover then
            c.n,c.paint,c.patches,c.bonus=0,0,{},nil
            self:clockStamp(c)
        else
            self:retire(c)
        end
    elseif applied==false then
        self:forgetEdit(c)
    end
end

function T:maintenance()
    -- Also notice edits when no vehicle returns. Bound the extra texture
    -- reads independently of the monthly recovery budget.
    for _=1,math.min(2,#self.order) do
        if self.editCursor>#self.order then self.editCursor=1 end
        local c=self.order[self.editCursor]
        if not c then break end
        local full
        if c.lastPaint and self.tick>=(c.nextCheck or 0) then
            c.nextCheck=self.tick+2000
            full=select(3,self:checkEdit(c))
        end
        if self.order[self.editCursor]==c then self.editCursor=self.editCursor+1 end
        if full then break end
    end
    if self.snowPaused then return end
    local n = #self.order
    local quota = math.min(n,128,math.max(8,math.ceil(n/100)))
    local now=self.months+1e-6
    while quota>0 and #self.order>0 do
        if self.sweep>#self.order then self.sweep,self.scanningBlock=1,nil end
        local block=math.floor((self.sweep-1)/BLOCK)
        local last=math.min((block+1)*BLOCK,#self.order)
        if self.scanningBlock~=block and (self.deadlines[block] or 0)>now then
            -- Advance by the same number of slots as the normal sweep.
            local skip=math.min(quota,last-self.sweep+1)
            self.sweep,quota=self.sweep+skip,quota-skip
        else
            if self.scanningBlock~=block then
                self.scanningBlock=block
                -- If a deadline fell mid-block, include the skipped prefix
                -- in the next sweep before allowing this block to sleep.
                self.deadlines[block]=(self.sweep-1)%BLOCK==0 and math.huge or 0
            end
            local c=self.order[self.sweep]
            if (c.months+1<=now or (c.cover and c.cover<=now) or (c.feather and c.feather<=now))
                and (not c.retryPaint or self.tick>=c.retryPaint) then
                self:recover(c)
            end
            if self.order[self.sweep]==c then
                self:schedule(c)
                self.sweep=self.sweep+1
            end
            quota=quota-1
        end
    end
end
