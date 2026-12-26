-- FS25 sends the terrain to new connections. Send current tread visibility
-- plus guarded, still-current density changes. Never replay old paint strokes.
local T=DTD
local LIMIT=48
-- Stop a batch after the current cell reaches this budget. A cell is
-- atomic, but its history can span multiple short stream strings.
local TRACK_BYTES,CHUNK=8192,768
DTDJoinEvent={}
local requestMT=Class(DTDJoinEvent,Event)
InitEventClass(DTDJoinEvent,"DTDJoinEvent")

function DTDJoinEvent.emptyNew() return Event.new(requestMT) end
function DTDJoinEvent:writeStream(stream,connection) end
function DTDJoinEvent:readStream(stream,connection) self:run(connection) end

-- These limits apply to all joining guests together, per host update.
local SCAN=512
local NEAR=128*2 -- half-metre cells
local JOIN_LIMIT=24
local DENSITY_LIMIT=8
local CELLS_PER_SECOND=1200

-- Use the server's player object. A joining player may not have spawned.
local function playerPosition(connection)
    local m=g_currentMission
    local id=m.userManager:getUserIdByConnection(connection)
    local player=id and m.playerSystem:getPlayerByUserId(id)
    if player then
        local x,_,z=player:getPosition()
        if T.finite(x) and T.finite(z) then return x*2,z*2 end
    end
end

function DTDJoinEvent:run(connection)
    if not T.active or not T.host or connection:getIsServer() or T.net.peers[connection] then return end
    local peer={index=1,keys={},near={},nearIndex=1,scan=1,last=#T.order,
        started=T.net.clock or 0,turn=0,sent=0,batches=0,full=0,checked=0}
    T.net.peers[connection]=peer
    T:joinFleeting(peer)
    T.net.scanning=true
    connection:sendEvent(DTDFrameEvent.emptyNew())
    print(string.format("[DTD] Guest sync started. %d positions to check.",peer.last))
end

local function enqueue(self,peer,c)
    local k=T.id(c.i,c.j)
    if self.marks[k] or #c.patches>0 or c.lastPaint~=c.original then
        local list=peer.keys
        if peer.x and (c.i-peer.x)^2+(c.j-peer.z)^2<=NEAR^2 then list=peer.near end
        list[#list+1]=c
    end
end

-- retire() uses swap removal. Capture a tail that would cross the scan cursor.
function T:joinMoved(slot,tail)
    for _,peer in pairs(self.net.peers) do
        if peer.scan and slot<peer.scan and tail.slot>=peer.scan and tail.slot<=peer.last then
            enqueue(self,peer,tail)
        end
    end
end

local function scan(self,peer,connection)
    if not peer.scan then return end
    if peer.scan==1 and peer.last>0 and g_currentMission and g_currentMission.playerSystem
            and g_currentMission.userManager then
        local age=self.net.clock-peer.started
        if age<(peer.retry or 0) then return end
        local ok,x,z=pcall(playerPosition,connection)
        if ok and x then
            peer.x,peer.z=x,z
        elseif ok and age<1500 then
            peer.retry=age+200
            return
        end
    end
    peer.retry=nil
    local last=math.min(#self.order,peer.last)
    local stop=math.min(last,peer.scan+SCAN-1)
    for i=peer.scan,stop do enqueue(self,peer,self.order[i]) end
    peer.scan=stop<last and stop+1 or nil
end

DTDFrameEvent={}
local frameMT=Class(DTDFrameEvent,Event)
InitEventClass(DTDFrameEvent,"DTDFrameEvent")

-- Empty frames carry either a join acknowledgement or a weather update.
function DTDFrameEvent.emptyNew()
    local event=Event.new(frameMT)
    event.items={}
    return event
end
local function frame(items)
    local event=DTDFrameEvent.emptyNew()
    event.items=items
    return event
end

-- Revisions are local to a host session. A full payload replaces any old
-- history. Only a strict extension of the last complete rows can be appended.
local function payload(self,k,snapshot)
    local e=self.traces.cells[k]
    if not e then return "",0 end
    local data=self:packWear(e.i,e.j)
    local previous,base=e.sentData,e.sentVersion
    if data~=previous then
        self.net.serial=(self.net.serial or 0)%2147483647+1
        e.sentVersion,e.sentData=self.net.serial,data
        -- A snapshot may include an update still in the broadcast queue.
        -- The other guests must also receive a complete copy in that case.
        if snapshot then e.fullNext=true end
    end
    if not snapshot then
        local full=e.fullNext or self.net.joining
        e.fullNext=nil
        if not full and previous and #previous>0 and #data>#previous
            and data:sub(1,#previous+1)==previous.."|" then
            return data:sub(#previous+2),e.sentVersion,base
        end
    end
    return data,e.sentVersion
end

-- Guests can request a fresh copy of one position. The request contains
-- only coordinates. The host always looks up its own state.
DTDWearRequestEvent={}
local repairMT=Class(DTDWearRequestEvent,Event)
InitEventClass(DTDWearRequestEvent,"DTDWearRequestEvent")
function DTDWearRequestEvent.emptyNew() return Event.new(repairMT) end
function DTDWearRequestEvent:writeStream(s,connection)
    streamWriteInt32(s,self.i)
    streamWriteInt32(s,self.j)
end
function DTDWearRequestEvent:readStream(s,connection)
    self.i,self.j=streamReadInt32(s),streamReadInt32(s)
    self:run(connection)
end
function DTDWearRequestEvent:run(connection)
    if not T.active or not T.host or connection:getIsServer() then return end
    local peer=T.net.peers[connection]
    if not peer or peer.repair or math.abs(self.i)>=120000 or math.abs(self.j)>=120000 then return end
    peer.repair={i=self.i,j=self.j}
end

local function sendRepair(self,peer,connection)
    local v=peer.repair
    peer.repair=nil
    local k=T.id(v.i,v.j)
    local c=self.cells[k]
    if c and self:checkEdit(c) then c=nil end
    v.kind,v.value,v.softness=1,self.marks[k] or 0,c and c.softness
    v.tracks,v.version=payload(self,k,true)
    connection:sendEvent(frame({v}))
end

local function requestRepair(net)
    if not net.repairs or not g_client then return end
    if net.waiting and net.elapsed<net.retryAt then return end
    local k=next(net.repairs)
    if not k then net.repairs=nil; return end
    local connection=g_client:getServerConnection()
    if not connection then return end
    local event=DTDWearRequestEvent.emptyNew()
    event.i,event.j=T.indices(k)
    net.waiting,net.retryAt=k,net.elapsed+2000
    connection:sendEvent(event)
end

local function repaired(net,k)
    if net.repairs then net.repairs[k]=nil end
    if net.waiting==k then net.waiting=nil end
end

local function receiveTracks(v,k)
    local e=T.traces.cells[k]
    if v.base then
        if e and e.remoteVersion==v.version then return end
        if not e or e.remoteVersion~=v.base or not T:appendWear(e,v.tracks) then
            T.net.repairs=T.net.repairs or {}
            T.net.repairs[k]=true
            return
        end
    else
        if not T:readWear(v.i,v.j,v.tracks,2) then return end
        e=T.traces.cells[k]
    end
    if e then e.remoteVersion=v.version end
    repaired(T.net,k)
end

function T:sendWeather()
    local event=DTDFrameEvent.emptyNew()
    event.weatherOnly=true
    g_server:broadcastEvent(event,false)
end

-- Only send a second raw RGB value when mud has a different tint.
local FIELD,NATIVE,UNIFORM=0,1,2
function DTDFrameEvent:writeStream(s,connection)
    streamWriteUIntN(s,#self.items,6)
    if #self.items==0 then
        streamWriteBool(s,self.weatherOnly==true)
        streamWriteUIntN(s,T.moisture,10)
    end
    for _,v in ipairs(self.items) do
        streamWriteUIntN(s,v.kind,2)
        streamWriteInt32(s,v.i)
        streamWriteInt32(s,v.j)
        if v.kind==2 then
            local p=v.patch
            streamWriteInt32(s,v.ground)
            streamWriteBool(s,v.reverse)
            streamWriteString(s,p.name)
            streamWriteUIntN(s,p.first,5)
            streamWriteUIntN(s,p.bits,5)
            streamWriteUIntN(s,p.part,3)
            streamWriteInt32(s,p.count)
            streamWriteUIntN(s,p.before,16)
            streamWriteUIntN(s,p.after,16)
        elseif v.kind==3 then
            streamWriteString(s,v.texture)
        elseif v.kind==1 then
            streamWriteUIntN(s,v.value,8)
            streamWriteBool(s,v.tracks~=nil)
            if v.tracks then
                streamWriteInt32(s,v.version or 0)
                streamWriteBool(s,v.base~=nil)
                if v.base then streamWriteInt32(s,v.base) end
                streamWriteUIntN(s,math.ceil(#v.tracks/CHUNK),5)
                for first=1,#v.tracks,CHUNK do
                    streamWriteString(s,v.tracks:sub(first,first+CHUNK-1))
                end
            end
            if v.value>0 then
                streamWriteUIntN(s,v.softness or T.neutral,10)
                local colors,mud=T:treadColors(T.id(v.i,v.j))
                local mode=colors==nil and FIELD or colors==T.nativeTint and NATIVE
                    or UNIFORM
                streamWriteUIntN(s,mode,2)
                if mode==UNIFORM then
                    streamWriteInt32(s,colors)
                end
                if mode~=FIELD then
                    streamWriteBool(s,mud~=nil)
                    if mud then streamWriteInt32(s,mud) end
                end
            end
        end
    end
end

function DTDFrameEvent:readStream(s,connection)
    self.items={}
    local count=streamReadUIntN(s,6)
    if count==0 then
        self.weatherOnly=streamReadBool(s)
        self.moisture=streamReadUIntN(s,10)
    end
    for n=1,count do
        local v={kind=streamReadUIntN(s,2)}
        v.i=streamReadInt32(s)
        v.j=streamReadInt32(s)
        if v.kind==2 then
            v.ground=streamReadInt32(s)
            v.reverse=streamReadBool(s)
            local p={}
            p.name=streamReadString(s)
            p.first=streamReadUIntN(s,5)
            p.bits=streamReadUIntN(s,5)
            p.part=streamReadUIntN(s,3)
            p.count=streamReadInt32(s)
            p.before=streamReadUIntN(s,16)
            p.after=streamReadUIntN(s,16)
            v.patch=p
        elseif v.kind==3 then
            v.texture=streamReadString(s)
        elseif v.kind==1 then
            v.value=streamReadUIntN(s,8)
            if streamReadBool(s) then
                v.version=streamReadInt32(s)
                if streamReadBool(s) then v.base=streamReadInt32(s) end
                local parts={}
                for part=1,streamReadUIntN(s,5) do parts[part]=streamReadString(s) end
                v.tracks=table.concat(parts)
            end
            if v.value>0 then
                v.softness=streamReadUIntN(s,10)
                local mode=streamReadUIntN(s,2)
                if mode==NATIVE then
                    v.colors=T.nativeTint
                elseif mode==UNIFORM then
                    v.colors=streamReadInt32(s)
                end
                if mode~=FIELD and streamReadBool(s) then v.mud=streamReadInt32(s) end
            end
        end
        self.items[n]=v
    end
    self:run(connection)
end

function DTDFrameEvent:run(connection)
    if not connection:getIsServer() or g_server~=nil or not T.active or not T.world then return end
    if #self.items==0 then
        if self.moisture and self.moisture<=1000 then T:setWetness(self.moisture) end
        if not self.weatherOnly then T.synced=true end
        return
    end
    for _,v in ipairs(self.items) do
        if v.kind==0 then
            -- Live recovery only. Never replay an erase in a join snapshot.
            if T.traces.cells[T.id(v.i,v.j)] then T:readWear(v.i,v.j,"") end
            repaired(T.net,T.id(v.i,v.j))
            T:eraseTracks(v.i,v.j)
        elseif v.kind==1 then
            local k=T.id(v.i,v.j)
            T.marks[k]=v.value>0 and v.value or nil
            T.remoteColors[k],T.remoteMud[k]=v.colors,v.mud
            T.remoteSoftness[k]=v.softness
            if v.value==0 then
                if T.traces.cells[k] then T:readWear(v.i,v.j,"") end
                repaired(T.net,k)
            elseif type(v.tracks)=="string" then
                receiveTracks(v,k)
            end
        elseif v.kind==2 then
            if T:ground(v.i,v.j)==v.ground then T:transition(v,v.patch,v.reverse) end
        elseif v.kind==3 then
            T:receiveTexture(v)
        end
    end
end

function T:emit(change)
    if self.host and next(self.net.peers) then
        if change.kind==2 or change.kind==3 or (change.kind==1 and change.value>0) then
            change.source=self.cells[T.id(change.i,change.j)]
        end
        local q=self.net.out
        q[#q+1]=change
    end
end

local function take(peer)
    local c=peer.near[peer.nearIndex]
    if c then
        peer.near[peer.nearIndex]=false
        peer.nearIndex=peer.nearIndex+1
    elseif not peer.scan or (not peer.x and not peer.retry) then
        c=peer.keys[peer.index]
        if c then
            peer.keys[peer.index]=false
            peer.index=peer.index+1
        end
    end
    return c
end

-- Check a cell once per batch. A tread alone needs no foliage or paint work.
-- A large group of patches can continue on the next update after revalidation.
local function snapshot(self,connection,peer,budget)
    scan(self,peer,connection)
    local batch={}
    local dense,bytes=0,0
    for _=1,budget do
        if #batch>=JOIN_LIMIT-1 or dense>=DENSITY_LIMIT or bytes>=TRACK_BYTES then break end
        local c=peer.cell or take(peer)
        if not c then break end
        local k=T.id(c.i,c.j)
        local resume=peer.cell~=nil
        peer.cell=nil
        if self.cells[k]==c and (not resume or peer.patches==c.patches) then
            local edited,observed,full=self:checkEdit(c)
            peer.checked=peer.checked+1
            if not edited then
                if not resume then
                    local count=self.marks[k]
                    if count then
                        local item={kind=1,i=c.i,j=c.j,value=count,softness=c.softness}
                        if self.traces.cells[k] then
                            item.tracks,item.version=payload(self,k,true)
                            bytes=bytes+#item.tracks
                        end
                        batch[#batch+1]=item
                    end
                    if c.lastPaint~=c.original then
                        local texture=self:currentTexture(c,observed)
                        dense=dense+1
                        if texture then batch[#batch+1]={kind=3,i=c.i,j=c.j,texture=texture} end
                    end
                    peer.part=1
                end
                while c.patches[peer.part] do
                    if dense>=DENSITY_LIMIT or #batch>=JOIN_LIMIT then
                        peer.cell,peer.patches=c,c.patches
                        break
                    end
                    local p=c.patches[peer.part]
                    if self:currentPatch(c,p) then
                        batch[#batch+1]={kind=2,i=c.i,j=c.j,ground=c.ground,patch=p,reverse=false}
                    end
                    dense=dense+1
                    peer.part=peer.part+1
                end
            end
            -- Mixed or changed ground can require a full layer search.
            if full then peer.full=peer.full+1; break end
        end
    end
    if #batch>0 then
        connection:sendEvent(frame(batch))
        peer.sent,peer.batches=peer.sent+#batch,peer.batches+1
    end
    if not peer.scan and not peer.cell and not peer.near[peer.nearIndex] and not peer.keys[peer.index] then
        print(string.format("[DTD] Guest sync complete. %d checks, %d full searches, %d updates in %d batches, %.2f s. Priority radius %d m.",
            peer.checked,peer.full,peer.sent,peer.batches,(self.net.clock-peer.started)/1000,peer.x and NEAR/2 or 0))
        peer.keys,peer.near,peer.patches=nil,nil,nil
    end
end

local function syncGuests(self,dt)
    local net=self.net
    net.clock=(net.clock or 0)+dt
    net.scanning=false
    local selected,target,repair,recipient
    for connection,peer in pairs(net.peers) do
        if connection.getIsConnected and not connection:getIsConnected() then
            net.peers[connection]=nil
        else
            if peer.repair and not repair then repair,recipient=peer,connection end
            if peer.keys then
                if peer.scan then net.scanning=true end
                if not selected or peer.turn<selected.turn then selected,target=peer,connection end
            end
        end
    end
    net.joining=selected~=nil
    if repair then sendRepair(self,repair,recipient) end
    if selected then
        net.turn=(net.turn or 0)+1
        selected.turn=net.turn
        -- One guest at a time, with a hard ceiling even after a long frame.
        snapshot(self,target,selected,math.min(JOIN_LIMIT,math.max(1,math.floor(dt*CELLS_PER_SECOND/1000+.5))))
    end
end

function T:network(dt)
    local net=self.net
    net.elapsed=net.elapsed+dt
    if not self.host then
        if self.synced then requestRepair(net) end
        if not self.synced and (not net.asked or net.elapsed-net.asked>5000) and g_client then
            local connection=g_client:getServerConnection()
            if connection then
                net.asked=net.elapsed
                connection:sendEvent(DTDJoinEvent.emptyNew())
            end
        end
        return
    end
    if next(net.peers) then syncGuests(self,dt) end
    if net.head>#net.out or (net.elapsed<50 and #net.out-net.head+1<LIMIT) then return end
    net.elapsed=0
    local checked={}
    -- Drain large live bursts across updates instead of validating eight
    -- packets on the same frame. Preserve the order of changes and erases.
    local items={}
    local stop,bytes=net.head+LIMIT,0
    while net.head<stop and net.head<=#net.out and bytes<TRACK_BYTES do
        local change=net.out[net.head]
        if change.kind==0 then
            -- Do not erase new traffic while draining an older recovery batch.
            local k=T.id(change.i,change.j)
            local c=self.cells[k]
            if self.marks[k] or (c and c~=change.recovered) then
                change={kind=1,i=change.i,j=change.j,value=0}
            end
        end
        -- Discard queued changes from a path superseded by landscaping.
        local source=change.source or change.recovered
        if source and source.lastPaint and not checked[source] then
            checked[source]=true
            self:checkEdit(source)
        end
        if not source or not source.edited then
            if change.tracks then
                change.tracks,change.version,change.base=payload(self,T.id(change.i,change.j),false)
                bytes=bytes+#change.tracks
            end
            items[#items+1]=change
        elseif change.kind==0 then
            -- Drop the old enhancement without erasing new physical tracks.
            items[#items+1]={kind=1,i=change.i,j=change.j,value=0}
        end
        net.out[net.head]=false
        net.head=net.head+1
    end
    if #items>0 then g_server:broadcastEvent(frame(items),false) end
    if net.head>#net.out then net.out,net.head={},1 end
end
