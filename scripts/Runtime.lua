local T=DTD

local function driver(vehicle)
    if not vehicle then return end
    local v=vehicle.getRootVehicle and vehicle:getRootVehicle() or vehicle
    -- An unattended worker may have no player control flag. Check the tractor
    -- and implement before considering any seated or remote driver.
    if (v.getIsAIActive and v:getIsAIActive())
        or (vehicle~=v and vehicle.getIsAIActive and vehicle:getIsAIActive()) then
        return v,true
    end
    -- isEntered is local to one PC. isControlled also represents guests.
    if (v.getIsControlled and v:getIsControlled()) or (v.spec_enterable and v.spec_enterable.isControlled)
        or (v.getIsEntered and v:getIsEntered()) or v==g_currentMission.controlledVehicle then return v,false end
end

local function groundContact(physics)
    if not physics then return false end
    local c=physics.contact
    if WheelContactType and c~=nil then
        return c==WheelContactType.GROUND or c==WheelContactType.GROUND_HEIGHT
    end
    return physics.hasGroundContact==true
end

-- Pair by lateral position on the same axle. A wheel on a different
-- implement or an axle wider than four metres cannot bridge an open gap.
local function axle(vehicle,wheel,x,z,dx,dz)
    local spec=vehicle.spec_wheels
    if not spec or wheel.isLeft==nil then return end
    local best,bestOffset
    for _,other in ipairs(spec.wheels or {}) do
        if other.repr and other.isLeft~=nil and other.isLeft~=wheel.isLeft and groundContact(other.physics) then
            local ox,_,oz=getWorldTranslation(other.repr)
            local u,v=ox-x,oz-z
            local fore=math.abs(u*dz-v*dx)
            local across=math.abs(u*dx+v*dz)
            if fore<=.65 and across>=.5 and u*u+v*v<=16 and (not bestOffset or fore<bestOffset) then
                best,bestOffset={x=u,z=v,width=other.physics.width or .5,wheel=other},fore
            end
        end
    end
    return best
end

-- The renderer can run before wheel sampling or before a guest receives
-- the host count. Preview only the first impression. Never add local wear.
local function preview(vehicle,wheel,i,j,k)
    local root=driver(vehicle)
    if not root or math.abs(root.lastSpeedReal or vehicle.lastSpeedReal or 0)<=.0002 then return end
    local entry=T.previews[wheel]
    if not entry then
        entry={}
        T.previews[wheel]=entry
    end
    -- Cache per wheel between frames. Expire even in the same cell in case
    -- landscaping or field work changed the surface while the wheel stopped.
    local now=T.host and T.tick or T.net.elapsed
    if entry.key~=k or entry.root~=root or now>=entry.expires then
        local _,kind,_,_,softness=T:classify(i,j,nil,false)
        entry.key,entry.expires=k,now+250
        entry.i,entry.j,entry.root,entry.color,entry.mudColor=i,j,root,nil,nil
        entry.profile=kind=="wild" and softness~=T.plantsOnly and T.profile(softness) or nil
        entry.opposite=nil
        if entry.profile and wheel.repr and vehicle.spec_wheels then
            local x,_,z=getWorldTranslation(wheel.repr)
            local dx,_,dz=localDirectionToWorld(wheel.repr,1,0,0)
            local pair=axle(vehicle,wheel,x,z,dx,dz)
            if pair then
                entry.opposite={i=math.floor((x+pair.x)*2),j=math.floor((z+pair.z)*2)}
            end
        end
    end
    return entry.profile,entry
end

local function render(vehicle,original,node,allowed,...)
    local wheel=node and node.wheel
    if T.active and node and node.tireTrackIndex then
        local root,ai
        if not allowed or (not T.host and T.fleeting.requested) then root,ai=driver(vehicle) end
        -- AIImplement and AIJobVehicle can veto a track. Recheck the base
        -- distance and graphics rules, then let FS25 handle contact and cuts.
        if not allowed and ai and TireTracks and TireTracks.getAllowTireTracks
            and vehicle.spec_tireTracks and vehicle.currentUpdateDistance then
            allowed=TireTracks.getAllowTireTracks(vehicle)
        end
        local localDriver=root and not ai and (root==g_currentMission.controlledVehicle
            or (root.getIsEntered and root:getIsEntered()))
        T:bindFleetingNode(node,localDriver)
    end
    if allowed and T.active and node.linkNode and wheel
        and groundContact(wheel.physics) and wheel.physics.getGroundAttributes then
        local x,_,z=getWorldTranslation(node.linkNode)
        local i,j=math.floor(x*2),math.floor(z*2)
        local k=T.id(i,j)
        local count,profile,entry=T.marks[k]
        if count then
            local cell=T.cells[k]
            profile=T.profile(cell and cell.softness or T.remoteSoftness[k])
        else
            profile,entry=preview(vehicle,wheel,i,j,k)
        end
        if profile then
            local depth=profile.depth[count or 1]
            local r,g,b,blend,native=T:treadColor(k,x,z,entry)
            if blend>0 then depth=depth*T.depthFactor end
            local physics=wheel.physics
            local sample=setmetatable({}, {__index=physics})
            function sample:getGroundAttributes()
                local red,green,blue,_,material,alpha=physics:getGroundAttributes()
                -- Keep native zero and the neutral grass response intact.
                local opacity=math.min(1,(alpha or 0)*profile.alpha)
                if native then
                    return r+red*native,g+green*native,b+blue*native,depth,material,opacity,blend
                end
                return r or red,g or green,b or blue,depth,material,opacity,blend
            end
            local view=setmetatable({physics=sample},{__index=wheel})
            node=setmetatable({wheel=view},{__index=node,__newindex=node})
        end
    end
    return original(vehicle,node,allowed,...)
end

local function track(vehicle)
    if vehicle and vehicle.isClient and vehicle.updateTireTrackNode and not vehicle.dtdRenderer then
        vehicle.dtdRenderer=Utils.overwrittenFunction(vehicle.updateTireTrackNode,render)
        vehicle.updateTireTrackNode=vehicle.dtdRenderer
    end
end

local function axleCell(self,root,x,z,dx,dz,width)
    local bands=math.max(1,math.ceil(math.min(width,4)/.5))
    local hits=self.cool[root]
    if not hits then return end
    local best
    for b=1,bands do
        local d=width*((b-.5)/bands-.5)
        local key=T.id(math.floor((x+dx*d)*2),math.floor((z+dz*d)*2))
        local c=self.cells[key]
        if c and (hits[key] or 0)>=self.tick+5500 and (not best or c.paint>best.paint) then best=c end
    end
    return best
end

-- A wide tire can touch the center and the shoulder at the same time.
-- Keep its actual points with the more worn contact, which recovers later.
local function preferContact(cell,rank,offset,target,best,nearest)
    if rank>0 and best>0 then
        if cell.paint~=target.paint then return cell.paint>target.paint end
        if cell.n~=target.n then return cell.n>target.n end
    end
    if rank~=best then return rank>best end
    return offset<nearest
end

-- Rasterize the path of each actual tire, including dual and trailer wheels.
-- Break the segment after teleporting, lifting a wheel or changing drivers.
function T:trace(node,root,x,z,dx,dz,width,allow,ai,pair,wheel,index,vehicle)
    if not T.finite(x) or not T.finite(z) then return end
    local old=self.routes[node]
    local distance=old and math.sqrt((x-old.x)^2+(z-old.z)^2) or 0
    -- Never apply a new driver's crop permissions to the preceding segment.
    local join=old and old.root==root and old.ai==ai and old.allow==allow
        and self.tick-old.time<500 and distance<6
    if join and distance<.18 then
        if old.pose and old.pose.line and distance>.001 then
            self:wearTail(old,wheel,node,index,width,x,z)
        end
        return
    end
    self.routes[node]={x=x,z=z,time=self.tick,root=root,allow=allow,ai=ai}
    local route=self.routes[node]
    if vehicle then pair=axle(vehicle,wheel,x,z,dx,dz) end
    local canTrack=wheel and wheel.effects and wheel.effects.hasTireTracks
    local steps=join and math.max(1,math.ceil(distance/.33)) or 1
    local bands=math.max(1,math.ceil(math.min(width,4)/.5))
    local prior=join and old.pose and old.pose.entry
    local previous=prior and not old.pose.line.removed and self.cells[prior.key]
    local deferred=join and old.deferred
    if canTrack and deferred then
        -- Do not transfer a pending crossing to a different tread or
        -- direction. The pose is reused below for all of this update's steps.
        self:trackPose(route,old,wheel,node,index,width,x,z)
        if not route.pose or route.pose.run~=old.pose.run then
            previous,deferred=nil,nil
        end
    end
    for a=1,steps do
        local px=x+(join and (old.x-x)*(1-a/steps) or 0)
        local pz=z+(join and (old.z-z)*(1-a/steps) or 0)
        local other=pair and {i=math.floor((px+pair.x)*2),j=math.floor((pz+pair.z)*2)}
        local changed=false
        local target,keep,best,entered,nearest,spare
        for b=1,bands do
            local offset=width*((b-.5)/bands-.5)
            local i,j=math.floor((px+dx*offset)*2),math.floor((pz+dz*offset)*2)
            local c,slot,accepted=self:pass(i,j,root,allow,other)
            if canTrack then
                -- A wide tire makes one line even when several bands advance.
                local cell=c or self.cells[T.id(i,j)]
                if cell and cell.kind=="wild" and cell.original and cell.n>0 and cell.softness~=T.plantsOnly then
                    -- For equal wear prefer a new crossing, then the active
                    -- strip. Keep a second qualifying band only while its
                    -- original square remains under this same tire.
                    local held=deferred and cell.paint>0 and deferred[cell]
                    local rank=slot and 3 or cell==previous and 2 or held and 1 or 0
                    local distanceToCenter=math.abs(offset)
                    if not target or preferContact(cell,rank,distanceToCenter,target,best,nearest) then
                        if keep and target~=cell then
                            spare=spare or {}
                            spare[target]=keep
                        end
                        target,keep,best,nearest,entered=cell,slot or held,rank,distanceToCenter,accepted
                    elseif (slot or held) and cell~=target then
                        spare=spare or {}
                        spare[cell]=slot or held
                    end
                end
            end
            if c and c.paint>=T.medium then changed=true end
        end
        if spare then spare[target]=nil end
        deferred=spare
        if target and (keep or route.pose or (join and old.pose and old.pose.line)
                or (entered and target.paint==0 and self:mateMayAdvance(pair,other,dx,dz,px,pz))) then
            if not route.pose then self:trackPose(route,join and old,wheel,node,index,width,x,z) end
            if route.pose then
                local mate=pair and pair.wheel
                self:wearStep(route,old,target,keep,entered and other or nil,wheel,mate,a,steps)
                previous=best>0 and target or nil
            end
        else
            previous=nil
        end
        if changed and pair then
            local qx,qz=px+pair.x,pz+pair.z
            local left=axleCell(self,root,px,pz,dx,dz,width)
            local right=axleCell(self,root,qx,qz,dx,dz,pair.width)
            self:road(root,left,right,px,pz,qx,qz,width,pair.width)
        end
    end
    if route.pose then route.deferred=deferred end
end

function T:wheel(wd,allow)
    if not self.active then return end
    track(wd.vehicle)
    if not self.host then return end
    local wheel=wd.wheel
    local v=wd.vehicle
    local root,ai=driver(v)
    if not root or not wheel or not wheel.repr or not groundContact(wheel.physics) then
        for _,n in ipairs(wd.destructionNodes or {}) do self.routes[n]=nil end
        return
    end
    if math.abs(root.lastSpeedReal or v.lastSpeedReal or 0)<=.0002 then
        -- The driver can change while the vehicle is stopped.
        for _,n in ipairs(wd.destructionNodes or {}) do
            local route=self.routes[n]
            if route and (route.ai~=ai or route.root~=root) then self.routes[n]=nil end
        end
        return
    end
    local allowCrop=not ai and allow==true and not wd.isCareWheel
    local dx,_,dz=localDirectionToWorld(wheel.repr,1,0,0)
    local d=math.sqrt(dx*dx+dz*dz)
    if d<.01 then return end
    for index,n in ipairs(wd.destructionNodes or {}) do
        if n.node then
            local x,_,z=getWorldTranslation(n.node)
            self:trace(n,root,x,z,dx/d,dz/d,n.width or wheel.physics.width or .5,allowCrop,ai,nil,wheel,index,v)
        end
    end
end

local function nativeCrop(wd,original,x0,z0,x1,z1,x2,z2,...)
    -- FS25 also runs wheel destruction near remote vehicles on clients.
    if not T.active then return original(wd,x0,z0,x1,z1,x2,z2,...) end
    local root,ai=driver(wd.vehicle)
    if ai then return end
    if root then
        local x,z=(x1+x2)*.5,(z1+z2)*.5
        local i,j=math.floor(x*2),math.floor(z*2)
        local _,kind=T:classify(i,j,nil,true)
        if kind=="grass" or kind=="crop" then return end
    end
    return original(wd,x0,z0,x1,z1,x2,z2,...)
end

function T:loadMap()
    self:reset()
    self.layerTime,self.retryAt,self.foliageCheck=0,nil,0
    self.host=g_server~=nil
    self.active,self.synced,self.starting=false,false,false
    if g_modIsLoaded and g_modIsLoaded.FS25_DynamicFarmTrails then
        print("[DTD] Disabled. Deselect the previous version before using Dynamic Terrain Degradation.")
        return
    end
    if not WheelDestruction or not WheelDestruction.update or not WheelDestruction.destroyFruitArea
        or not FSDensityMapUtil or not FSDensityMapUtil.getFieldDataAtWorldPosition
        or not FSDensityMapUtil.getFruitTypeIndexAtWorldPos or not DensityMapModifier or not DensityMapFilter then
        print("[DTD] Disabled. Required FS25 wheel or terrain API unavailable.")
        return
    end
    self.starting=true
    self:startFleeting()
    self:hookFleeting()
    if not self.hooked then
        self.hooked=true
        -- Install before the first render where possible. The update hook
        -- also covers vehicles that already exist when the mod starts.
        if WheelDestruction.finalize then
            WheelDestruction.finalize=Utils.appendedFunction(WheelDestruction.finalize,function(wd)
                track(wd.vehicle)
            end)
        end
        WheelDestruction.update=Utils.appendedFunction(WheelDestruction.update,function(wd,dt,allow)
            T:wheel(wd,allow)
        end)
        WheelDestruction.destroyFruitArea=Utils.overwrittenFunction(WheelDestruction.destroyFruitArea,nativeCrop)
        if FSDensityMapUtil.eraseTireTrack then
            FSDensityMapUtil.eraseTireTrack=Utils.appendedFunction(FSDensityMapUtil.eraseTireTrack,
                function(x,z,xw,zw,xh,zh)
                    if T.active then T:eraseFleeting(x,z,xw,zw,xh,zh) end
                end)
        end
        FSBaseMission.saveSavegame=Utils.appendedFunction(FSBaseMission.saveSavegame,function() T:save() end)
    end
end

local function calendar(e)
    if not e then return nil,1 end
    local length=e.daysPerPeriod or e.daysPerMonth or 1
    local day=e.currentMonotonicDay or e.currentDay
    if not day and e.currentDayInPeriod then
        day=(((e.currentYear or 1)-1)*12+(e.currentPeriod or 1)-1)*length+e.currentDayInPeriod
    end
    return day and day+(e.dayTime or 0)/86400000,length
end

function T:update(dt)
    if self.starting and g_currentMission and g_currentMission.terrainRootNode
        and g_fruitTypeManager and g_currentMission.missionInfo then
        if self.host and not self:historyPath() then
            if self.waited<5000 and self.waited+dt>=5000 then
                print("[DTD] Waiting for a valid savegame slot. Terrain edits paused.")
            end
            self.waited=self.waited+dt
            return
        end
        self.layerTime=(self.layerTime or 0)+dt
        if self.retryAt and self.layerTime<self.retryAt then return end
        self.starting=false
        if not self:mapLayers() then
            -- Some maps register foliage after the first mission update.
            self.retryAt=self.layerTime+500
            if self.layerTime<10000 then self.starting=true; return end
            print("[DTD] No supported foliage found. Terrain edits disabled.")
            return
        end
        if not self:loadHistory() then
            print("[DTD] Initialization stopped. Check terrain layers and save path.")
            return
        end
        self.active=true
        self.synced=self.host
        local vehicles=g_currentMission.vehicleSystem
        for _,vehicle in pairs(vehicles and vehicles.vehicles or g_currentMission.vehicles or {}) do
            if vehicle.spec_tireTracks then track(vehicle) end
        end
        print("[DTD] Dynamic Terrain Degradation "..self.version.." ready ("..(self.host and "host" or "client")..")")
    end
    if not self.active then return end
    self:hookFleeting()
    local flora=g_currentMission.foliageSystem
    self.foliageCheck=self.foliageCheck+dt
    if flora and (self.world.system~=flora or self.foliageCheck>=1000) then
        self.foliageCheck=0
        if self:foliageChanged(flora) then self:mapLayers() end
    end
    if self.host then
        self:finishWear()
        self:updateWeather(dt)
        self:advance(dt,calendar(g_currentMission.environment))
        self:maintenance()
        self:dryMud()
    end
    self:network(dt)
    self:syncFleeting(dt)
    self:replayFleeting(dt)
    self:replayWear(dt)
end

function T:deleteMap()
    self:releaseFleeting()
    self:releaseWear()
    self.active,self.starting=false,false
    self:reset()
end

addModEventListener(T)
