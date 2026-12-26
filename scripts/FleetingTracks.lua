-- Mirror ordinary FS25 wheel submissions. Wear Tracks use a different
-- renderer and never pass through the mission's tire track methods.
local T=DTD
local MAX=16384
local KEY="trails.fleeting"
local function capacity()
    -- FS25 exposes the graphics coefficient, but no list of surviving
    -- decals. Estimate the budget only. Never change the engine setting.
    local base=tonumber(TireTrackSystem and TireTrackSystem.maxNumSegments) or 4096
    local scale=getTyreTracksSegmentsCoeff and getTyreTracksSegmentsCoeff() or 1
    if g_server and not g_client and not (g_currentMission and g_currentMission.tireTrackSystem) then scale=1 end
    return math.max(0,math.min(MAX,math.floor(base*scale+.5)))
end

function T:startFleeting()
    self.fleeting={limit=capacity(),first=1,last=0,serial=0,segments={},bins={},
        wheels={},nodes=setmetatable({},{__mode="v"}),handles={},elapsed=0,out={}}
end

local function integer(v,low,high)
    return type(v)=="number" and v>=low and v<=high and v%1==0
end

-- World position and width in mm. The remaining values use four decimal
-- places, except for the terrain flag. Preserve the actual signed motion.
local function point(prev,x,y,z,ux,uy,uz,r,g,b,alpha,depth,direction,terrain,blend)
    if not (T.finite(x) and T.finite(y) and T.finite(z)) then return end
    local round=math.floor
    x,y,z=round(x*1000+.5),round(y*1000+.5),round(z*1000+.5)
    if prev and prev[1]==x and prev[2]==y and prev[3]==z then return prev end
    if not (T.finite(ux) and T.finite(uy)
        and T.finite(uz) and T.finite(r) and T.finite(g) and T.finite(b) and T.finite(alpha)
        and T.finite(depth) and T.finite(direction) and T.finite(blend) and type(terrain)=="boolean") then return end
    return {x,y,z,
        round(ux*10000+.5),round(uy*10000+.5),round(uz*10000+.5),
        round(r*10000+.5),round(g*10000+.5),round(b*10000+.5),
        round(alpha*10000+.5),round(depth*10000+.5),round(direction*10000+.5),
        terrain and 1 or 0,round(blend*10000+.5)}
end

local function valid(p)
    if not p then return false end
    for i=1,3 do
        if not integer(p[i],-60000000,60000000) or not integer(p[i+3],-10001,10001)
            or not integer(p[i+6],0,10000) then return false end
    end
    local d=p[4]^2+p[5]^2+p[6]^2
    return d>=90000000 and d<=110000000 and integer(p[10],0,10000)
        and integer(p[11],0,10000) and integer(p[12],-10000,10000)
        and integer(p[13],0,1) and integer(p[14],0,10000)
end

local function continuous(a,b)
    local d=(a[1]-b[1])^2+(a[2]-b[2])^2+(a[3]-b[3])^2
    return d>0 and d<=8000^2 and a[13]==b[13] and a[12]*b[12]>=0
end

function T.packFleeting(s)
    return table.concat({s.track,s.width,s.atlas,table.concat(s.a," "),table.concat(s.b," ")}," ")
end

function T.unpackFleeting(data)
    if type(data)~="string" or #data>320 then return end
    local v={}
    for word in data:gmatch("%S+") do
        local n=tonumber(word)
        if not n or #v>=31 then return end
        v[#v+1]=n
    end
    if #v~=31 or not integer(v[1],1,2147483647) or not integer(v[2],10,10000)
        or not integer(v[3],0,1023) then return end
    local a,b={},{}
    for i=1,14 do a[i],b[i]=v[i+3],v[i+17] end
    if valid(a) and valid(b) and continuous(a,b) then
        return {track=v[1],width=v[2],atlas=v[3],a=a,b=b}
    end
end

local function remove(f,k)
    local s=f.segments[k]
    if not s then return end
    local bin=f.bins[s.bin]
    bin[k]=nil
    if not next(bin) then f.bins[s.bin]=nil end
    f.segments[k]=nil
end

function T:appendFleeting(s)
    local f=self.fleeting
    if f.limit==0 then return end
    f.last=f.last+1
    if f.last-f.first>=f.limit then
        remove(f,f.first)
        f.first=f.first+1
    end
    -- Index each segment once, by its midpoint in a four-metre square.
    local id=math.floor((s.a[1]+s.b[1])/8000)*65536+math.floor((s.a[3]+s.b[3])/8000)
    f.bins[id]=f.bins[id] or {}
    f.bins[id][f.last]=true
    s.bin=id
    f.segments[f.last]=s
end

-- Convert world coordinates to the two axes of the erased parallelogram.
-- Test the whole segment so a fast crossing cannot bridge a brush stroke.
local function clip(start,delta,lo,hi)
    if delta==0 then
        if start<0 or start>1 then return 1,0 end
        return lo,hi
    end
    local a,b=-start/delta,(1-start)/delta
    return math.max(lo,math.min(a,b)),math.min(hi,math.max(a,b))
end

function T:eraseFleeting(x,z,xw,zw,xh,zh)
    local f=self.fleeting
    if not f or not next(f.bins) then return end
    if not (T.finite(x) and T.finite(z) and T.finite(xw) and T.finite(zw) and T.finite(xh) and T.finite(zh)) then return end
    local u,v,w,h=xw-x,zw-z,xh-x,zh-z
    local det=u*h-v*w
    if math.abs(det)<1e-8 then return end
    local function test(k)
        local s=f.segments[k]
        local ax,az=s.a[1]*.001-x,s.a[3]*.001-z
        local dx,dz=(s.b[1]-s.a[1])*.001,(s.b[3]-s.a[3])*.001
        local lo,hi=clip((ax*h-az*w)/det,(dx*h-dz*w)/det,0,1)
        if lo<=hi then
            lo,hi=clip((az*u-ax*v)/det,(dz*u-dx*v)/det,lo,hi)
            if lo<=hi then remove(f,k) end
        end
    end
    -- Half the longest accepted segment is four metres.
    local i0,i1=math.floor(math.min(x,xw,xh,xw+w)/4)-1,math.floor(math.max(x,xw,xh,xw+w)/4)+1
    local j0,j1=math.floor(math.min(z,zw,zh,zw+h)/4)-1,math.floor(math.max(z,zw,zh,zw+h)/4)+1
    if (i1-i0+1)*(j1-j0+1)>256 then
        for k in pairs(f.segments) do test(k) end
    else
        for i=i0,i1 do
            for j=j0,j1 do
                local bin=f.bins[i*65536+j]
                if bin then for k in pairs(bin) do test(k) end end
            end
        end
    end
end

local function wheel(width,atlas)
    if T.finite(width) and width>=.01 and width<=10 and integer(atlas,0,1023) then
        return {width=math.floor(width*1000+.5),atlas=atlas}
    end
end

-- Already loaded tires can predate the mission hooks. Their node contains
-- the same width and atlas used by TireTracks:addTireTrackNode.
function T:bindFleetingNode(node,localDriver)
    local f=self.fleeting
    local id=node.tireTrackIndex
    if not f or not id or not f.system then return end
    local w=f.wheels[id]
    if f.nodes[id]~=node then
        w=wheel(node.width,node.tireTrackAtlasIndex)
        f.wheels[id],f.nodes[id]=w,node
    end
    if w then w.localDriver=localDriver end
end

local function capture(f,id,...)
    local w=f.wheels[id]
    if not w then return end
    if not T.host and not (w.localDriver and f.requested) then w.prev=nil; return end
    local a=w.prev
    local b=point(a,...)
    if b and a==b then return end
    if not valid(b) then w.prev=nil; return end
    w.prev=b
    if not a or not continuous(a,b) then
        f.serial=f.serial+1
        w.track=f.serial
        return
    end
    local s={track=w.track,width=w.width,atlas=w.atlas,a=a,b=b}
    if T.host then T:appendFleeting(s)
    elseif #f.out<64 then f.out[#f.out+1]=s end
end

-- Hook only this mission instance. The private Wear Track system uses
-- engine functions directly. Replaying a saved point must never record it.
function T:hookFleeting()
    local f=self.fleeting
    local sys=g_currentMission and g_currentMission.tireTrackSystem
    if f.system or f.limit==0 or type(sys)~="table" or not (sys.createTrack and sys.addTrackPoint
        and sys.cutTrack and sys.destroyTrack) then return end
    f.system=sys
    f.original,f.wrapper={},{}
    local function hook(name,observe)
        local original=sys[name]
        local function wrapped(system,...)
            local result=original(system,...)
            if T.fleeting==f and not f.drawing and system==sys then observe(result,...) end
            return result
        end
        f.original[name],f.wrapper[name]=original,wrapped
        sys[name]=wrapped
    end
    hook("createTrack",function(id,width,atlas)
        if id then f.wheels[id],f.nodes[id]=wheel(width,atlas),nil end
    end)
    hook("addTrackPoint",function(_,id,...) if T.active then capture(f,id,...) end end)
    hook("cutTrack",function(_,id)
        if f.wheels[id] then f.wheels[id].prev=nil end
    end)
    hook("destroyTrack",function(_,id) f.wheels[id],f.nodes[id]=nil,nil end)
    print(string.format("[DTD] Fleeting Tracks. Connected to FS25. Recording limit %d segments.",f.limit))
end

local function release(f)
    f.drawing=true
    for _,h in ipairs(f.handles) do
        pcall(f.system.cutTrack,f.system,h.id)
        pcall(f.system.destroyTrack,f.system,h.id)
    end
    f.handles={}
    f.drawing=false
end

function T:releaseFleeting()
    local f=self.fleeting
    if not f then return end
    release(f)
    for name,fn in pairs(f.wrapper or {}) do
        if f.system[name]==fn then f.system[name]=f.original[name] end
    end
    self.fleeting=nil
end

function T:saveFleeting(xml)
    local f=self.fleeting
    local n=0
    for k=f.first,f.last do
        local s=f.segments[k]
        if s then
            setXMLString(xml,KEY..".segment("..n..")#data",T.packFleeting(s))
            n=n+1
        end
    end
    setXMLInt(xml,KEY.."#format",1)
    setXMLInt(xml,KEY.."#count",n)
    return n
end

function T:loadFleeting(xml)
    local f=self.fleeting
    if not f or getXMLInt(xml,KEY.."#format")~=1 then return end
    local n=getXMLInt(xml,KEY.."#count")
    if not integer(n,0,MAX) then return end
    local skipped=0
    for k=math.max(0,n-f.limit),n-1 do
        local s=T.unpackFleeting(getXMLString(xml,KEY..".segment("..k..")#data"))
        if s then
            self:appendFleeting(s)
            f.serial=math.max(f.serial,s.track)
        else skipped=skipped+1 end
    end
    if f.last>0 then f.cursor,f.stop=f.first,f.last end
    print(string.format("[DTD] Fleeting Tracks loaded. %d segments, %d invalid.",f.last,skipped))
end

local function drawPoint(sys,id,p)
    sys:addTrackPoint(id,p[1]*.001,p[2]*.001,p[3]*.001,p[4]*.0001,p[5]*.0001,p[6]*.0001,
        p[7]*.0001,p[8]*.0001,p[9]*.0001,p[10]*.0001,p[11]*.0001,p[12]*.0001,p[13]==1,p[14]*.0001)
end

local function connected(h,s)
    if h.track~=s.track or h.width~=s.width or h.atlas~=s.atlas then return false end
    for i=1,14 do if h.tail[i]~=s.a[i] then return false end end
    return true
end

-- Wheels submit interleaved points. Keep a few strips open to continue
-- their real curves, with a new start after each cut or missing endpoint.
local function draw(f,s)
    local sys=f.system
    local handles=f.handles
    local h
    for i,item in ipairs(handles) do
        if connected(item,s) then h=table.remove(handles,i); break end
    end
    if not h then
        if #handles>=12 then
            local old=table.remove(handles,1)
            sys:cutTrack(old.id)
            sys:destroyTrack(old.id)
        end
        local id=sys:createTrack(s.width*.001,s.atlas)
        if type(id)~="number" or id<0 then return false end
        h={id=id,track=s.track,width=s.width,atlas=s.atlas}
        handles[#handles+1]=h
        drawPoint(sys,id,s.a)
    else
        handles[#handles+1]=h
    end
    drawPoint(sys,h.id,s.b)
    h.tail=s.b
    return true
end

function T:replayFleeting(dt)
    local f=self.fleeting
    if not f.system or not self.synced or f.failed then return end
    if f.elapsed<5000 then
        if not g_currentMission.isRunning or (g_gui and g_gui.getIsGuiVisible and g_gui:getIsGuiVisible()) then return end
        f.elapsed=f.elapsed+dt
    end
    if not f.cursor or f.elapsed<5000 then return end
    f.cursor=math.max(f.first,f.cursor)
    local stop=math.min(f.stop,f.cursor+31)
    f.drawing=true
    while f.cursor<=stop do
        local s=f.segments[f.cursor]
        if s then
            local ok,result=pcall(draw,f,s)
            if not ok or not result then
                release(f)
                f.failed=true
                if not self.host then f.segments,f.bins={},{} end
                print("[DTD] Fleeting Track replay stopped. "..tostring(result))
                return
            end
        end
        f.cursor=f.cursor+1
    end
    f.drawing=false
    if f.cursor>f.stop then
        release(f)
        f.cursor=nil
        if not self.host then f.segments,f.bins={},{} end
        print("[DTD] Fleeting Track replay complete.")
    end
end
