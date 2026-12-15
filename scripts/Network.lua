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
    connection:sendEvent(DTDFrameEvent.emptyNew())
end

DTDFrameEvent={}
local frameMT=Class(DTDFrameEvent,Event)
InitEventClass(DTDFrameEvent,"DTDFrameEvent")

-- An empty server frame acknowledges the join, even on a new save.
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

-- Only mixed cells need four colors. Native and field marks need no RGB.
local FIELD,NATIVE,UNIFORM,MIXED=0,1,2,3
function DTDFrameEvent:writeStream(s,connection)
    streamWriteUIntN(s,#self.items,6)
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
            if v.value>0 then
                streamWriteUIntN(s,v.softness or T.neutral,10)
                local colors=T:treadColors(T.id(v.i,v.j))
                local mode=colors==nil and FIELD or colors==T.nativeTint and NATIVE
                    or type(colors)=="table" and MIXED or UNIFORM
                streamWriteUIntN(s,mode,2)
                if mode==UNIFORM then
                    streamWriteInt32(s,colors)
                elseif mode==MIXED then
                    for i=1,4 do streamWriteInt32(s,colors[i]) end
                end
            end
        end
    end
end

function DTDFrameEvent:readStream(s,connection)
    self.items={}
    for n=1,streamReadUIntN(s,6) do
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
            if v.value>0 then
                v.softness=streamReadUIntN(s,10)
                local mode=streamReadUIntN(s,2)
                if mode==NATIVE then
                    v.colors=T.nativeTint
                elseif mode==UNIFORM then
                    v.colors=streamReadInt32(s)
                elseif mode==MIXED then
                    v.colors={}
                    for i=1,4 do v.colors[i]=streamReadInt32(s) end
                end
            end
        end
        self.items[n]=v
    end
    self:run(connection)
end

function DTDFrameEvent:run(connection)
    if not connection:getIsServer() or g_server~=nil or not T.active or not T.world then return end
    if #self.items==0 then T.synced=true; return end
    for _,v in ipairs(self.items) do
        if v.kind==0 then
            -- Live recovery only. Never replay an erase in a join snapshot.
            T:eraseTracks(v.i,v.j)
        elseif v.kind==1 then
            local k=T.id(v.i,v.j)
            T.marks[k]=v.value>0 and v.value or nil
            T.remoteColors[k]=v.colors
            T.remoteSoftness[k]=v.softness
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
                if not c or (peer.part==0 and self:checkEdit(c)) then
                    peer.part,peer.index=0,peer.index+1
                elseif peer.part==0 then
                    if self.marks[k] then
                        batch[#batch+1]={kind=1,i=c.i,j=c.j,value=self.marks[k],softness=c.softness}
                    end
                    peer.part=1
                elseif c.patches[peer.part] then
                    local p=c.patches[peer.part]
                    if self:currentPatch(c,p) then
                        batch[#batch+1]={kind=2,i=c.i,j=c.j,ground=c.ground,patch=p,reverse=false}
                    end
                    peer.part=peer.part+1
                else
                    local texture=self:currentTexture(c)
                    if texture then batch[#batch+1]={kind=3,i=c.i,j=c.j,texture=texture} end
                    peer.part,peer.index=0,peer.index+1
                end
            end
            if #batch>0 then connection:sendEvent(frame(batch)) end
        end
    end
    local checked={}
    for _=1,8 do
        if net.head>#net.out then break end
        local items={}
        local last=math.min(net.head+LIMIT-1,#net.out)
        for i=net.head,last do
            local change=net.out[i]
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
                items[#items+1]=change
            elseif change.kind==0 then
                -- Drop the old enhancement without erasing new physical tracks.
                items[#items+1]={kind=1,i=change.i,j=change.j,value=0}
            end
            net.out[i]=false
        end
        net.head=last+1
        if #items>0 then g_server:broadcastEvent(frame(items),false) end
    end
    if net.head>#net.out then net.out,net.head={},1 end
end
