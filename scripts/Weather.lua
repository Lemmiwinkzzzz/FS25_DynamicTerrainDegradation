-- One host measurement for the whole map. Use thousandths on the wire
-- and in the wear accumulator so a save cannot shift a stage threshold.
local T=DTD
local WET,DRY=650,350
function T:setWetness(value)
    self.moisture=value
    self.wet=value>=WET
    self.dry=value<=DRY
    local w=value/1000
    local upper=math.max(0,w-.5)
    self.wearBonus=math.floor(.30*value+.5)
    self.depthFactor=1+.30*w+.10*upper
    self.soilBlend=.20+.20*w
    self.rgbFactor=.75-.40*w+.10*upper
    self.mudBlend=2*upper
end

function T:updateWeather(dt)
    -- Read the global height before every host calendar step, even during
    -- fast forward. Local plowing and snow piles must not change recovery.
    local snow=g_currentMission.snowSystem
    local height=snow and snow.height
    -- Keep the last valid state if the reading is temporarily unavailable.
    if T.finite(height) and height>=0 and self.snowPaused~=(height>0) then
        self.snowPaused=height>0
        print(self.snowPaused and "[DTD] Snow cover. Recovery paused across the map."
            or "[DTD] Snow cover gone. Recovery resumed across the map.")
    end

    self.weatherWait=(self.weatherWait or 0)-dt
    if self.weatherWait>0 then return end
    self.weatherWait=500
    local env=g_currentMission.environment
    local weather=env and env.weather
    local ok,value
    if weather and weather.getGroundWetness then
        ok,value=pcall(weather.getGroundWetness,weather)
    end
    if not ok or not T.finite(value) or value<0 or value>1 then
        -- Never dry a saved path because of a missing or invalid sample.
        if self.weatherState~="missing" then
            print("[DTD] Ground wetness unavailable. Using dry treads and wear. Mud drying paused.")
            self.weatherState="missing"
        end
        value=0
    else
        value=math.floor(value*1000+.5)
        local state=value>=WET and "wet" or value<=DRY and "dry" or "damp"
        local endpoint=value==0 or value==1000
        if state~=self.weatherState or (endpoint and value~=self.moisture) then
            print(string.format("[DTD] Ground wetness %.3f (%s).",value/1000,state))
            self.weatherState=state
        end
    end
    if value~=self.moisture then
        self:setWetness(value)
        if next(self.net.peers) then self:sendWeather() end
    end
end

function T.wear(c)
    return c.n+math.floor((c.bonus or 0)/1000)
end

-- Index just the muddy cells. Swap removal also handles shared paint
-- positions where one write releases several cells.
function T:setMud(c,id)
    c.mud=id
    if not c.slot then return end
    local list=self.muddy
    if id and not c.mudSlot then
        list[#list+1]=c
        c.mudSlot=#list
    elseif not id and c.mudSlot then
        local tail=list[#list]
        list[c.mudSlot],tail.mudSlot=tail,c.mudSlot
        list[#list],c.mudSlot=nil,nil
    end
end

function T:dryMud()
    if not self.dry or self.weatherState~="dry" then return end
    -- Limit the work even after a weather jump on a large save. A failed
    -- read on one position must not block the rest of the drying queue.
    for _=1,math.min(2,#self.muddy) do
        if self.dryCursor>#self.muddy then self.dryCursor=1 end
        local c=self.muddy[self.dryCursor]
        if not c then break end
        local active=c.paint>0 or (c.cover or 0)>self.months+1e-6 or self:sharedPaint(c,true)
        -- An expired shoulder awaiting its sweep can dry to dirt during
        -- snow cover, but only recovery may restore the original surface.
        local stage=(active or self.snowPaused) and T.light or 0
        local ok=self:paintCell(c,stage,false,true)
        if ok==false then self:forgetEdit(c) end
        if self.muddy[self.dryCursor]==c then self.dryCursor=self.dryCursor+1 end
    end
end
