-- Local replay only. A displacement ray is an estimate of the rendered
-- surface. Never query the default collision mask or move the saved path.
local T=DTD
local MAX_SAMPLES=16
local RANGE=.50
local RECHECK_MS=2000
local CHANGE=.01

-- raycastClosest calls the target synchronously, before it returns.
local function onHit(p,node,x,y,z,distance,nx,ny)
    if type(node)=="number" and node>0 and T.finite(x) and T.finite(y) and T.finite(z)
        and T.finite(distance) and distance>=0 and distance<=2*RANGE
        and T.finite(ny) and ny>0 and math.abs(x-p.x)<.01 and math.abs(z-p.z)<.01
        and math.abs(y-p.base)<=RANGE and math.abs(p.base+RANGE-y-distance)<.01 then
        p.hit=y
    end
    return true
end

local function sample(self,p,x,z)
    p.remaining=p.remaining-1
    local base=getTerrainHeightAtWorldPos(self.world.root,x,0,z)
    local flag=CollisionFlag and CollisionFlag.TERRAIN_DISPLACEMENT
    if not p.disabled and raycastClosest and type(flag)=="number" and flag~=0 and flag~=-1 then
        p.x,p.z,p.base,p.hit=x,z,base,nil
        local ok,result=pcall(raycastClosest,x,base+RANGE,z,0,-1,0,2*RANGE,"onHit",p,flag)
        if not ok then
            p.disabled=true
            print("[DTD] Wear height. Ray failed. Using terrain height. "..tostring(result))
        elseif p.hit and result==1 then
            local delta=p.hit-base
            p.hits=p.hits+1
            p.low=math.min(p.low or delta,delta)
            p.high=math.max(p.high or delta,delta)
            return p.hit
        end
    elseif not p.disabled and not p.warned then
        print("[DTD] Wear height. Displacement query unavailable. Using terrain height.")
        p.warned=true
    end
    p.fallback=p.fallback+1
    return base
end

function T:beginWearHeights(w,dt)
    if not w.probe then
        w.probe={onHit=onHit,clock=0,path={},hits=0,fallback=0}
    end
    local p=w.probe
    p.remaining=MAX_SAMPLES
    p.clock=p.clock+dt
end

-- Reuse exact millimetre positions within one visible tile. Tile-relative
-- coordinates fit the same signed key and inverse used by the wear grid.
-- Finish sampling a strip before submitting any of it to the renderer.
function T:wearHeights(w,v,line,skip)
    local p=w.probe
    local h=v.heights
    if not h then
        h={keys={},cursor=1}
        v.heights=h
    end
    for i=skip and 3 or 1,#line,2 do
        local x,z=line[i],line[i+1]
        local key=T.id(x-v.x*1000,z-v.z*1000)
        if h[key]==nil then
            if p.remaining==0 then return end
            h[key]=sample(self,p,x*.001,z*.001)
            h.keys[#h.keys+1]=key
        end
        p.path[i]=h[key]
    end
    return p.path
end

function T:finishWearHeights(w,v)
    if v.checked then
        v.heights=nil
    elseif v.heights and not v.checkAt then
        v.checkAt=w.probe.clock+RECHECK_MS
    end
end

-- Once per visit, check for terrain that finished loading after replay.
-- A fresh visit ID lets the renderer redraw only the current saved lines.
function T:recheckWearHeights(w,v)
    local h,p=v.heights,w.probe
    while h.cursor<=#h.keys do
        if p.remaining==0 then return end
        local key=h.keys[h.cursor]
        local x,z=T.indices(key)
        local y=sample(self,p,(x+v.x*1000)*.001,(z+v.z*1000)*.001)
        h.change=math.max(h.change or 0,math.abs(y-h[key]))
        h[key]=y
        h.cursor=h.cursor+1
    end
    v.checked,v.checkAt=true,nil
    local changed=h.change and h.change>CHANGE
    if changed then
        self:eraseWearArea(v.x-8,v.z-8,16)
        v.id,v.dirty={},true
    else
        v.heights=nil
    end
    -- Bound the diagnostic output, including on a farm with many tiles.
    local displaced=p.hits>0 and (p.low < -CHANGE or p.high > CHANGE)
    if not p.logged or (p.hits>0 and not p.loggedHit) or (changed and not p.loggedChange)
            or (displaced and not p.loggedOffset) then
        local offsets=p.hits>0 and string.format("%+.3f to %+.3f m",p.low,p.high) or "unavailable"
        print(string.format("[DTD] Wear height. Session hits %d, fallback %d, offset %s. Tile %d/%d, recheck change %.3f m, redraw %s.",
            p.hits,p.fallback,offsets,v.x,v.z,h.change or 0,tostring(changed==true)))
        p.logged,p.loggedHit,p.loggedOffset=true,p.hits>0,displaced
        p.loggedChange=p.loggedChange or changed
    end
end
