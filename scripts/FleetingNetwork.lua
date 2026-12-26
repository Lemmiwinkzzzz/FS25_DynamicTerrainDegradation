-- Each PC draws its own live traffic. Give a joining player one snapshot
-- of the host's recent marks. Never broadcast a second copy of live marks.
local T=DTD
local SNAPSHOT,DRIVER,REQUEST=0,1,2
local BATCH=32

DTDFleetingEvent={}
local mt=Class(DTDFleetingEvent,Event)
InitEventClass(DTDFleetingEvent,"DTDFleetingEvent")
function DTDFleetingEvent.emptyNew() return Event.new(mt) end

local function send(connection,kind,more,rows)
    local e=DTDFleetingEvent.emptyNew()
    e.kind,e.more,e.rows=kind,more,rows or {}
    connection:sendEvent(e)
end

function DTDFleetingEvent:writeStream(stream,connection)
    streamWriteUIntN(stream,self.kind,2)
    streamWriteBool(stream,self.more)
    streamWriteUIntN(stream,#self.rows,6)
    for _,row in ipairs(self.rows) do streamWriteString(stream,row) end
end

function DTDFleetingEvent:readStream(stream,connection)
    self.kind=streamReadUIntN(stream,2)
    self.more=streamReadBool(stream)
    local n=streamReadUIntN(stream,6)
    self.rows={}
    for i=1,n do self.rows[i]=streamReadString(stream) end
    if n<=BATCH then self:run(connection) end
end

-- Ask only the driver whose vehicle is outside the host's native drawing
-- range. A dedicated host may have no graphical track system at all.
local function distantDriver(connection)
    local m=g_currentMission
    if not (m.userManager and m.userManager.getUserIdByConnection and m.playerSystem
        and m.playerSystem.getPlayerByUserId) then return end
    local user=m.userManager:getUserIdByConnection(connection)
    local player=user and m.playerSystem:getPlayerByUserId(user)
    local v=player and player.getCurrentVehicle and player:getCurrentVehicle()
    if not (v and v.rootNode and v.getOwnerConnection and v:getOwnerConnection()==connection
        and v.getIsControlled and v:getIsControlled()) or (v.getIsAIActive and v:getIsAIActive()) then return end
    if not T.fleeting.system or (TireTracks and TireTracks.MAX_CREATION_DISTANCE
        and v.currentUpdateDistance and v.currentUpdateDistance>=TireTracks.MAX_CREATION_DISTANCE) then return v end
end

local function upload(connection,rows)
    local peer=T.net.peers[connection]
    if not peer or not peer.driver or #rows>peer.credit then return end
    peer.credit=peer.credit-#rows
    local v=distantDriver(connection)
    if not v or v~=peer.driver then return end
    local x,y,z=getWorldTranslation(v.rootNode)
    if not (T.finite(x) and T.finite(y) and T.finite(z)) then return end
    local function nearby(p) return (p[1]*.001-x)^2+(p[2]*.001-y)^2+(p[3]*.001-z)^2<=50^2 end
    for _,row in ipairs(rows) do
        local s=T.unpackFleeting(row)
        if s and nearby(s.a) and nearby(s.b) then
            -- Translate driver IDs into host IDs. Bound the translation
            -- table even when a wheel starts a new strip on every frame.
            local map=peer.strips
            if not map[s.track] then
                if peer.count>=128 then map={}; peer.strips,peer.count=map,0 end
                T.fleeting.serial=T.fleeting.serial+1
                map[s.track]=T.fleeting.serial
                peer.count=peer.count+1
            end
            s.track=map[s.track]
            T:appendFleeting(s)
        end
    end
end

function DTDFleetingEvent:run(connection)
    local f=T.fleeting
    if not T.active or not f or f.limit==0 then return end
    if T.host then
        if self.kind==DRIVER and not connection:getIsServer() then upload(connection,self.rows) end
        return
    end
    if not connection:getIsServer() or g_server~=nil then return end
    if self.kind==REQUEST then
        f.requested=self.more
        f.out={}
    elseif self.kind==SNAPSHOT then
        -- Receive the whole tail first. A lower graphics setting can
        -- discard the oldest rows before the first segment is rendered.
        for _,row in ipairs(self.rows) do
            local s=T.unpackFleeting(row)
            if s then T:appendFleeting(s) end
        end
        if not self.more and f.last>=f.first then f.cursor,f.stop=f.first,f.last end
    end
end

function T:joinFleeting(peer)
    local f=self.fleeting
    if next(f.segments) then peer.recent={index=f.first,last=f.last,turn=0} end
end

local function snapshot(f,connection,peer)
    local job=peer.recent
    local rows={}
    job.index=math.max(job.index,f.first)
    local stop=math.min(job.last,job.index+255)
    while job.index<=stop and #rows<BATCH do
        local s=f.segments[job.index]
        if s then rows[#rows+1]=T.packFleeting(s) end
        job.index=job.index+1
    end
    local more=job.index<=job.last
    if #rows>0 or not more then send(connection,SNAPSHOT,more,rows) end
    if not more then peer.recent=nil end
end

function T:syncFleeting(dt)
    local f=self.fleeting
    if f.limit==0 then return end
    if not self.host then
        if not f.requested or not g_client then return end
        f.wait=(f.wait or 0)-dt
        if f.wait>0 or #f.out==0 then return end
        local connection=g_client:getServerConnection()
        if not connection then return end
        local rows,tail={},{}
        for i,s in ipairs(f.out) do
            if i<=BATCH then rows[i]=T.packFleeting(s) else tail[#tail+1]=s end
        end
        f.wait,f.out=60,tail
        send(connection,DRIVER,false,rows)
        return
    end
    local target,selected
    for connection,peer in pairs(self.net.peers) do
        if peer.recent and (not selected or peer.recent.turn<selected.recent.turn) then
            target,selected=connection,peer
        end
        if self.net.clock>=(peer.poll or 0) then
            peer.poll=self.net.clock+200
            local driver=distantDriver(connection)
            if peer.driver~=driver then
                peer.driver,peer.credit,peer.strips,peer.count=driver,64,{},0
                send(connection,REQUEST,driver~=nil)
            end
        end
        if peer.driver then peer.credit=math.min(64,peer.credit+dt*.55) end
    end
    if selected then
        f.turn=(f.turn or 0)+1
        selected.recent.turn=f.turn
        snapshot(f,target,selected)
    end
end
