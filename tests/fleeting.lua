local machine,stream,check=...
local path="savegame1/modSettings/DynamicTerrainDegradation.xml"
local prefix="trails.fleeting"
local function fixture(host,storage,limit,scale,headless)
    local sys={next=0,handles={},lines={},points=0}
    function sys:createTrack(width,atlas)
        local id=self.next
        self.next=id+1
        self.handles[id]={width=width,atlas=atlas}
        return id
    end
    function sys:addTrackPoint(id,...)
        local h=assert(self.handles[id])
        local p={...}
        assert(#p==14 and type(p[13])=="boolean")
        if h.tail then
            self.lines[#self.lines+1]={a=h.tail,b=p,width=h.width,atlas=h.atlas}
        end
        h.tail=p
        self.points=self.points+1
    end
    function sys:destroyTrack(id) self.handles[id]=nil end
    function sys:cutTrack(id) self.handles[id].tail=nil end
    sys.original=sys.addTrackPoint
    local sim=machine(host,storage,nil,nil,function(env)
        if not headless then env.g_currentMission.tireTrackSystem=sys end
        env.TireTrackSystem={maxNumSegments=limit or 128}
        env.getTyreTracksSegmentsCoeff=function() return scale or 1 end
        env.TireTracks={MAX_CREATION_DISTANCE=80,getAllowTireTracks=function(v)
            return v.currentUpdateDistance<80 and v.spec_tireTracks.segmentsCoeff>0
        end}
        env.g_currentMission.isRunning=true
        stream(env)
    end)
    return sim,sys
end

local function add(sys,id,x,z,d,terrain)
    sys:addTrackPoint(id,x,10.125,z,0,.8,.6,.263,.352,.122,.45,.26,d or 1,terrain~=false,.8)
end
local function recent(sim) return sim.t.fleeting end
local function saved(sim,storage,n)
    assert(sim.t:save())
    local xml=storage[path]
    assert(xml[prefix.."#format"]==1 and xml[prefix.."#count"]==n)
    return xml
end
local function compare(a,b)
    if not a or not b or math.abs(a.width-b.width)>.00001 or a.atlas~=b.atlas then return false end
    for _,name in ipairs({"a","b"}) do
        for i,x in ipairs(a[name]) do
            local y=b[name][i]
            if i==13 then
                if x~=y then return false end
            elseif math.abs(x-y)>.00001 then return false end
        end
    end
    return true
end

do
    local storage={}
    local h,src=fixture(true,storage)
    local l,r=src:createTrack(.62,9),src:createTrack(.33,0)
    assert(l==0)
    for i=0,5 do
        add(src,l,-2+i*.1,.05*i*i)
        add(src,r,2+i*.1,.05*i*i,-1,false)
    end
    src:cutTrack(l)
    add(src,l,4,0)
    add(src,l,4.3,.1)
    src:destroyTrack(l)
    local xml=saved(h,storage,11)
    check(xml["trails#size"]==0 and not next(h.t.traces.cells),"ordinary marks persist before any terrain wear")
    local m,sys=fixture(true,storage)
    m.env.g_currentMission.isRunning=false
    m.t:update(8000)
    m.env.g_currentMission.isRunning=true
    m.t:update(4900)
    check(sys.points==0,"wait for actual play before replay")
    m.t:update(100)
    check(#sys.lines==11 and sys.points==14 and not next(sys.handles),"replay independent wheel strips once with cuts and release handles")
    for i,line in ipairs(src.lines) do assert(compare(line,sys.lines[i]),"mismatch "..i) end
    check(true,"round-trip curved paths, terrain flags, tread, width, reverse, color, alpha, depth and blend")
    m.t:update(20000)
    saved(m,storage,11)
    check(#sys.lines==11 and recent(m).last==11,"replay and idle updates never recapture or add marks")
    m.t:deleteMap()
    check(sys.addTrackPoint==sys.original and m.t.fleeting==nil,"map exit releases mission hooks")
    xml=storage[path]
    xml[prefix..".segment(0)#data"]="bogus"
    xml[prefix..".segment(1)#data"]=xml[prefix..".segment(1)#data"]:gsub("^%d+ %d+","1 999999")
    local safe,screen=fixture(true,storage)
    safe.t:update(5000)
    check(safe.t.active and #screen.lines==9,"invalid optional rows do not disable wear or join unrelated endpoints")
    xml[prefix.."#count"]=99999999
    check(recent(fixture(true,storage)).last==0,"reject implausible section count without scanning it")
end

do
    local storage={}
    local h,sys=fixture(true,storage,6,.5)
    local id=sys:createTrack(.33,3)
    for i=0,7 do add(sys,id,i,0) end
    add(sys,id,7,0)
    add(sys,id,707,0)
    local f=recent(h)
    check(f.first==5 and f.last==7 and not f.segments[4],"FIFO uses native budget estimate, ignores parked points and breaks teleport lines")
    saved(h,storage,3)
    local m,s=fixture(true,storage,2)
    m.t:update(5000)
    check(#s.lines==2 and s.lines[1].a[1]==5 and s.lines[2].b[1]==7,"lower graphics setting restores the newest complete segments")
    local off,disabled=fixture(true,storage,2,0)
    off.t:update(5000)
    check(disabled.points==0 and disabled.addTrackPoint==disabled.original,"zero tire setting never creates tracks")
    local m2,s2=fixture(true,storage,3)
    local new=s2:createTrack(.4,2)
    add(s2,new,50,0); add(s2,new,51,0)
    m2.t:update(5000)
    check(#s2.lines==3 and s2.lines[2].a[1]==5 and s2.lines[3].b[1]==7,"live traffic evicts pending old marks and stays outside replay")
    saved(m2,storage,3)
    local failing,bad=fixture(true,storage)
    bad.createTrack=function() error("no free handles") end
    failing.t:update(5000)
    check(recent(failing).failed and failing.t.active and failing.t:save(),"replay failure leaves simulation and saving active")
end

do
    local storage={}
    local h,sys=fixture(true,storage)
    local id=sys:createTrack(.44,6)
    add(sys,id,-1,.25)
    add(sys,id,1,.25)
    add(sys,id,2,.25)
    add(sys,id,3,.25)
    add(sys,id,4,.25)
    h.t:clearImpressions(0,0)
    h.t:forgetEdit({i=4,j=0})
    saved(h,storage,1)
    local r,s=fixture(true,storage)
    r.t:update(5000)
    check(#s.lines==1 and s.lines[1].a[1]==3,"recovery and brush edits remove intersecting segments before save")
    r.t:eraseFleeting(3,0,4,1,2,1)
    saved(r,storage,0)
    check(not next(recent(r).bins),"rotated erase releases empty spatial buckets")
end

-- A vehicle already present when the native hooks start. No create call
-- goes through the recorder. Bind its metadata from the actual track node.
local function rig(m,sys,ai,attached)
    local root={isClient=true,lastSpeedReal=.01,getIsAIActive=function() return ai end,
        getIsEntered=function() return not ai end,getIsControlled=function() return not ai end}
    local vehicle=attached and {isClient=true,getRootVehicle=function() return root end} or root
    vehicle.spec_tireTracks={segmentsCoeff=1,tireTrackSystem=sys}
    vehicle.currentUpdateDistance=2
    local id=sys.next
    sys.next=id+1
    sys.handles[id]={width=.42,atlas=4}
    local node={wheel={physics={contact=0}},width=.42,tireTrackIndex=id,tireTrackAtlasIndex=4}
    function vehicle:updateTireTrackNode(n,allowed)
        if allowed and n.contact then add(sys,n.tireTrackIndex,n.x,.15) else sys:cutTrack(n.tireTrackIndex) end
        return allowed
    end
    m.env.WheelDestruction.finalize({vehicle=vehicle})
    return function(x,allow,air)
        node.x,node.contact=x,not air
        return vehicle:updateTireTrackNode(node,allow)
    end,vehicle
end

for _,attached in ipairs({false,true}) do
    local h,s=fixture(true,{})
    local drive,v=rig(h,s,true,attached)
    assert(drive(0,false) and drive(.2,false))
    drive(.4,false,true)
    drive(.6,false)
    v.currentUpdateDistance=500
    assert(not drive(.8,false))
    v.currentUpdateDistance=1
    v.spec_tireTracks.segmentsCoeff=0
    assert(not drive(1,false))
    check(recent(h).last==1 and recent(h).segments[1].atlas==4 and #s.lines==1,
        (attached and "AI implement" or "AI tractor").." respects distance, disabled marks, contact cuts and existing handle metadata")
    local manual=rig(h,s,false,attached)
    check(not manual(0,false),"ordinary non-AI veto still applies")
end

local function join(h,g)
    local client={getIsServer=function() return false end,getIsConnected=function() return true end,packets=0}
    local server={getIsServer=function() return true end,packets=0}
    function client:sendEvent(event)
        local wire={}
        event:writeStream(wire,self)
        local class=g.env.DTDFrameEvent
        if event.rows then
            class=g.env.DTDFleetingEvent
            self.packets=self.packets+1
            assert(#event.rows<=32)
        end
        class.emptyNew():readStream(wire,server)
        assert(#wire==0)
    end
    function server:sendEvent(event)
        self.packets=self.packets+1
        local wire={}
        event:writeStream(wire,self)
        local class=event.rows and h.env.DTDFleetingEvent or h.env.DTDJoinEvent
        class.emptyNew():readStream(wire,client)
        assert(#wire==0)
    end
    g.env.g_client={getServerConnection=function() return server end}
    g.t:update(1)
    return client,server
end

do
    local h,s=fixture(true,{})
    local id=s:createTrack(.54,2)
    for i=0,80 do add(s,id,i*.25,.25) end
    local g,shown=fixture(false,{},48)
    local client,server=join(h,g)
    local other,screen=fixture(false,{})
    local second=join(h,other)
    add(s,id,21,.25)
    h.t:update(16)
    check(client.packets+second.packets==1,"one Fleeting Track packet per host update across joining guests")
    for i=1,6 do h.t:update(16) end
    g.t:update(5100)
    other.t:update(5100)
    check(client.packets==3 and second.packets==3 and #shown.lines==32 and #screen.lines==32,"batch joining and replay work across different settings")
    for i=1,6 do other.t:update(16); g.t:update(16); h.t:update(16) end
    check(#shown.lines==48 and compare(shown.lines[1],s.lines[33]) and compare(shown.lines[48],s.lines[80])
        and #screen.lines==80 and compare(screen.lines[80],s.lines[80]),"join replays only pre-join marks, newest first retained on smaller client")
    check(server.packets==1 and client.packets==3,"no continuous rebroadcast of native live tire marks")
    local event=h.env.DTDFleetingEvent.emptyNew()
    event.kind,event.rows,event.more=0,{h.t.packFleeting(recent(h).segments[1])},false
    event:run(client)
    check(recent(h).last==81,"host rejects a guest snapshot")
    local before=recent(g).last
    local forged=g.env.DTDFleetingEvent.emptyNew()
    forged.kind,forged.rows,forged.more=0,event.rows,false
    forged:run(client)
    check(recent(g).last==before,"guests accept snapshots only from server")
    client.getIsConnected=function() return false end
    h.t:update(16)
    check(h.t.net.peers[client]==nil,"disconnect releases peer state")
end

for _,headless in ipairs({false,true}) do
    local storage={}
    local h=fixture(true,storage,128,1,headless)
    local guest,sys=fixture(false,{})
    local c,server=join(h,guest)
    local m=h.env.g_currentMission
    local owner=c
    local tractor={rootNode={x=0,z=0},currentUpdateDistance=120,getIsControlled=function() return true end,
        getOwnerConnection=function() return owner end}
    m.userManager={getUserIdByConnection=function() return 1 end}
    m.playerSystem={getPlayerByUserId=function() return {getCurrentVehicle=function() return tractor end} end}
    h.t:update(201)
    assert(recent(guest).requested)
    local drive=rig(guest,sys,false,true)
    local ai=rig(guest,sys,true,false)
    drive(0,true); drive(.4,true); drive(.8,true)
    ai(.1,false); ai(.6,false)
    guest.t:update(100)
    check(recent(h).last==2 and next(h.t.cells)==nil and server.packets==2,
        (headless and "headless server" or "distant host").." receives the driver's implement, excludes unrelated AI and cannot gain wear from an upload")
    drive(80,true); drive(81,true)
    guest.t:update(100)
    check(recent(h).last==2,"reject segments too far from the driver's tractor")
    owner=nil
    drive(1,true); drive(2,true); guest.t:update(100)
    check(recent(h).last==2,"reject driver data after loss of vehicle ownership")
    owner=c
    tractor.currentUpdateDistance=2
    if headless then tractor.getIsControlled=function() return false end end
    h.t:update(201)
    check(not recent(guest).requested,"end uploads on return to native range or driver exit")
    saved(h,storage,2)
    local reload,display=fixture(true,storage)
    reload.t:update(5000)
    check(#display.lines==2 and compare(display.lines[1],sys.lines[1]),"remote marks survive the host save and reload")
end

do
    local storage={}
    local h,s=fixture(true,storage,65536)
    local id=s:createTrack(.66,4)
    for i=0,17000 do add(s,id,i*.01,0) end
    local f=recent(h)
    check(f.limit==16384 and f.first==617 and f.last==17000,"hard ceiling survives a full queue turnover")
    saved(h,storage,16384)
    local m,r=fixture(true,storage,65536)
    m.t:update(5000)
    for i=1,511 do m.t:update(16) end
    check(#r.lines==16384 and compare(r.lines[1],s.lines[617]) and compare(r.lines[16384],s.lines[17000])
        and not next(r.handles) and recent(m).last==16384,"full queue restores its original tail in bounded frames without duplicates")
end

do
    local h,s=fixture(true,{})
    local id=s:createTrack(.45,4)
    for i=0,40 do add(s,id,i+.1,.1) end
    local guest,r=fixture(false,{})
    join(h,guest)
    h.t:update(16)
    h.t:clearImpressions(70,0)
    guest.t:clearImpressions(2,0)
    h.t:update(16)
    guest.t:update(5000)
    guest.t:update(16)
    check(#r.lines==36 and not next(recent(guest).segments),"edits during both halves of join survive replay and the guest releases the snapshot")
    h.env.FSDensityMapUtil.eraseTireTrack=nil
    h.t:clearImpressions(2,0)
    check(not recent(h).segments[1] and not recent(h).segments[2],"recovery still invalidates pending segments if the engine erase is unavailable")
end
