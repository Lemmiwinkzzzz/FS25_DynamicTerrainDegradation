-- FS25 sends the terrain to new connections. Send current tread visibility
-- plus guarded, still-current density changes. Never replay old paint strokes.
local T=DTD
local LIMIT=48
DTDJoinEvent={}
local requestMT=Class(DTDJoinEvent,Event)
InitEventClass(DTDJoinEvent,"DTDJoinEvent")

function DTDJoinEvent.emptyNew() return Event.new(requestMT) end
function DTDJoinEvent:writeStream(stream,connection) end
function DTDJoinEvent:readStream(stream,connection) self:run(connection) end
function DTDJoinEvent:run(connection)
    if not T.active or not T.host or connection:getIsServer() or T.net.peers[connection] then return end
    -- A client can request its own snapshot once, never submit a terrain edit.
    local peer={index=1,keys={},part=0}
    T.net.peers[connection]=peer
    for k,c in pairs(T.cells) do
        if T.marks[k] or #c.patches>0 then peer.keys[#peer.keys+1]=k end
    end
    T:syncConfig(connection)
end

DTDFrameEvent={}
local frameMT=Class(DTDFrameEvent,Event)
InitEventClass(DTDFrameEvent,"DTDFrameEvent")

function DTDFrameEvent.emptyNew() return Event.new(frameMT) end
local function frame(items)
    local event=DTDFrameEvent.emptyNew()
    event.items=items
    return event
end

function DTDFrameEvent:writeStream(s,connection)
    streamWriteUIntN(s,#self.items,6)
    for _,v in ipairs(self.items) do
        streamWriteUIntN(s,v.kind,2)
        if v.kind==0 then
            streamWriteBool(s,v.join)
            for i=1,#T.limits do streamWriteUIntN(s,v.settings[i],3) end
        else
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
            else
                streamWriteUIntN(s,v.value,8)
            end
        end
    end
end

function DTDFrameEvent:readStream(s,connection)
    self.items={}
    for n=1,streamReadUIntN(s,6) do
        local v={kind=streamReadUIntN(s,2)}
        if v.kind==0 then
            v.join=streamReadBool(s)
            v.settings={}
            for i=1,#T.limits do v.settings[i]=streamReadUIntN(s,3) end
        else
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
            else
                v.value=streamReadUIntN(s,8)
            end
        end
        self.items[n]=v
    end
    self:run(connection)
end

function DTDFrameEvent:run(connection)
    if not connection:getIsServer() or g_server~=nil or not T.active or not T.world then return end
    for _,v in ipairs(self.items) do
        if v.kind==0 then
            for i,limit in ipairs(T.limits) do
                if v.settings[i]<1 or v.settings[i]>limit then return end
            end
            T.settings=v.settings
            if v.join then T.synced=true end
            T:refreshMenu()
        elseif v.kind==1 then
            T.marks[T.id(v.i,v.j)]=v.value>0 and v.value or nil
        elseif v.kind==2 then
            if T:ground(v.i,v.j)==v.ground then T:transition(v,v.patch,v.reverse) end
        elseif v.kind==3 then
            T:paintCell(v,v.value)
        end
    end
end

function T:syncConfig(connection)
    if not self.host or not g_server then return end
    local event=frame({{kind=0,settings=T.copy(self.settings),join=connection~=nil}})
    if connection then connection:sendEvent(event) else g_server:broadcastEvent(event,false) end
end

function T:emit(change)
    if self.host and next(self.net.peers) then
        local q=self.net.out
        q[#q+1]=change
    end
end

function T:network(dt)
    local net=self.net
    net.elapsed=net.elapsed+dt
    if not self.host then
        if not self.synced and (not net.asked or net.elapsed-net.asked>5000) and g_client then
            local connection=g_client:getServerConnection()
            if connection then
                net.asked=net.elapsed
                connection:sendEvent(DTDJoinEvent.emptyNew())
            end
        end
        return
    end
    if net.elapsed<50 and #net.out-net.head+1<LIMIT then return end
    net.elapsed=0
    for connection,peer in pairs(net.peers) do
        if connection.getIsConnected and not connection:getIsConnected() then
            net.peers[connection]=nil
        elseif peer.keys then
            local batch={}
            for _=1,LIMIT do
                local k=peer.keys[peer.index]
                if not k then peer.keys=nil; break end
                local c=self.cells[k]
                -- Resolve the key immediately before sending. Recovery may
                -- have removed the cell while this snapshot was in flight.
                if not c or self:protected(c.i*.5+.25,c.j*.5+.25) then
                    peer.part,peer.index=0,peer.index+1
                elseif peer.part==0 then
                    if self.marks[k] then
                        batch[#batch+1]={kind=1,i=c.i,j=c.j,value=self.marks[k]}
                    end
                    peer.part=1
                elseif c.patches[peer.part] then
                    local p=c.patches[peer.part]
                    if self:currentPatch(c,p) then
                        batch[#batch+1]={kind=2,i=c.i,j=c.j,ground=c.ground,patch=p,reverse=false}
                    end
                    peer.part=peer.part+1
                else
                    peer.part,peer.index=0,peer.index+1
                end
            end
            if #batch>0 then connection:sendEvent(frame(batch)) end
        end
    end
    for _=1,8 do
        if net.head>#net.out then break end
        local items={}
        for i=net.head,math.min(net.head+LIMIT-1,#net.out) do
            items[#items+1]=net.out[i]
            net.out[i]=false
        end
        net.head=net.head+#items
        g_server:broadcastEvent(frame(items),false)
    end
    if net.head>#net.out then net.out,net.head={},1 end
end
