-- Lua 5.3+. Run the actual mod in isolated host and guest environments.
-- Each synthetic 0.5 m cell has four density pixels per layer.
local count=0
local function check(ok,what)
    assert(ok,what)
    count=count+1
    print("PASS",what)
end
local function machine(host,storage)
    local env=setmetatable({g_currentModDirectory="./"}, {__index=_G})
    local map={}
    local function land(i,j)
        local key=i.."/"..j
        if not map[key] then map[key]={ground=-1,depth=.2,paint=0} end
        return map[key]
    end
    local function plant(i,j,id,state)
        local c=land(i,j)
        c[id]={state,state,state,state}
        return c
    end
    local function at(x,z) return land(math.floor(x*2),math.floor(z*2)) end
    local function fruit(name,id)
        return {name=name,index=id,terrainDataPlaneId=id,startStateChannel=0,numStateChannels=4,
            wheelDestructionState=1,cutState=2,minWheelDestructionState=3,maxWheelDestructionState=8}
    end
    local fruits={fruit("GRASS",1),fruit("MEADOW",2),fruit("WHEAT",3),fruit("OAT",4)}
    env.g_fruitTypeManager={fruitTypes=fruits}
    env.g_currentMission={missionInfo={savegameDirectory="savegame1"},terrainRootNode=1,
        environment={currentDay=1,daysPerPeriod=1,dayTime=0},
        foliageSystem={decoFoliages={{layerName="shrubs",terrainDataPlaneId=5,startStateChannel=0,numStateChannels=4}}}}
    env.getTerrainHeightAtWorldPos=function() return 0 end
    env.getTerrainAttributesAtWorldPos=function(_,x,y,z) return 0,0,0,at(x,z).depth end
    env.getTerrainNumOfLayers=function() return 2 end
    env.getTerrainLayerName=function(_,id) return id==0 and "roadDirt" or "dirt" end
    env.setTerrainLayerAtWorldPos=function(_,id,x,y,z,v) assert(id==1); at(x,z).paint=v end
    env.FieldGroundType={GRASS=8}
    env.FSDensityMapUtil={
        getFieldDataAtWorldPosition=function(x,y,z)
            local c=at(x,z); return c.ground>=0,0,c.terrain or c.ground
        end,
        getFieldDensity=function(x,z) local c=at(x,z); return 0,c.partial and 2 or c.ground>=0 and 4 or 0,4 end,
        getFruitTypeIndexAtWorldPos=function(x,z)
            local c=at(x,z)
            for id=4,1,-1 do
                if c[id] and c[id][1]>0 then return id,c[id][1] end
            end
            return 0,0
        end
    }
    env.DensityValueCompareType={GREATER=1,EQUAL=2}
    env.DensityCoordType={POINT_POINT_POINT=1}
    env.DensityMapFilter={new=function()
        return {setValueCompareParams=function(self,mode,state) self.mode,self.state=mode,state end}
    end}
    env.DensityMapModifier={new=function(id)
        local m={}
        function m:setParallelogramWorldCoords(x,z,u,v)
            local c=at(x,z)
            c[id]=c[id] or {0,0,0,0}
            self.values=c[id]
            self.idx=u-x==.5 and {1,2,3,4} or {1+math.floor(x*4)%2+2*(math.floor(z*4)%2)}
        end
        function m:executeGet(filter,new)
            local sum,n=0,0
            for _,i in ipairs(self.idx) do
                local a=self.values[i]
                if (filter.mode==1 and a>filter.state) or (filter.mode==2 and a==filter.state) then
                    n,sum=n+1,sum+a
                    if new then self.values[i]=new end
                end
            end
            return sum,n,#self.idx
        end
        function m:executeSet(v,f) return self:executeGet(f,v) end
        return m
    end}
    env.Class=function(class,parent)
        function class:superClass() return parent end
        return {__index=class}
    end
    env.Event={new=function(mt) return setmetatable({},mt) end}
    env.InitEventClass=function() end
    env.Utils={
        overwrittenFunction=function(orig,fn) return function(obj,...) return fn(obj,orig,...) end end,
        appendedFunction=function(orig,fn) return function(...) orig(...); fn(...) end end
    }
    env.WheelContactType={GROUND=1,NONE=0}
    env.WheelDestruction={update=function() end,destroyFruitArea=function(w) w.native=(w.native or 0)+1 end}
    env.FSBaseMission={saveSavegame=function() end}
    env.getWorldTranslation=function(n) return n.x,0,n.z end
    env.localDirectionToWorld=function() return 1,0,0 end
    env.addModEventListener=function(obj) env.listener=obj end
    env.createFolder=function() end
    env.fileExists=function(p) return storage[p]~=nil end
    env.loadXMLFile=function(_,p) return storage[p] end
    env.createXMLFile=function(_,p) return {path=p} end
    env.setXMLString=function(xml,k,v) xml[k]=v end
    env.setXMLInt=env.setXMLString
    env.getXMLString=function(xml,k) return xml[k] end
    env.getXMLInt=env.getXMLString
    env.delete=function() end
    env.saveXMLFile=function(xml) storage[xml.path]=xml; return true end
    env.ScreenElement={new=function(_,mt) return setmetatable({},mt) end}
    env.print=function() end
    if host then env.g_server={broadcastEvent=function() end} end
    local file=assert(io.open("modDesc.xml"))
    local desc=file:read("*a"); file:close()
    for path in desc:gmatch('<sourceFile filename="([^"]+)"') do assert(loadfile(path,"t",env))() end
    local T=env.listener
    T:loadMap()
    T:update(1)
    local function vehicle(localDriver,x,z)
        local v={isClient=true,lastSpeedReal=.01,spec_enterable={isControlled=true,isEntered=localDriver}}
        function v:getIsControlled() return self.spec_enterable.isControlled end
        function v:updateTireTrackNode(n) return n.wheel.physics:getGroundAttributes() end
        local node={x=x,z=z}
        local physics={contact=1,getGroundAttributes=function() return 1,1,1,.01,1,.1,.1 end}
        local w={vehicle=v,wheel={repr=node,physics=physics},destructionNodes={{node=node,width=.4}}}
        return w
    end
    return {env=env,t=T,plant=plant,land=land,vehicle=vehicle,drive=env.WheelDestruction.update}
end

local storage={}
local host,guest=machine(true,storage),machine(false,{})
local T,G=host.t,guest.t
local function stream(env)
    for _,kind in ipairs({"UIntN","Int32","String","Bool"}) do
        env["streamWrite"..kind]=function(s,value,n)
            if n then assert(value>=0 and value<2^n and value%1==0) end
            s[#s+1]={kind,value,n}
        end
        env["streamRead"..kind]=function(s,n)
            local field=table.remove(s,1)
            assert(field[1]==kind and field[3]==n)
            return field[2]
        end
    end
end
stream(host.env); stream(guest.env)
local server={getIsServer=function() return true end}
local client={getIsServer=function() return false end}
local frames=0
function client:sendEvent(event)
    local s={}
    event:writeStream(s,self)
    guest.env.DTDFrameEvent.emptyNew():readStream(s,server)
    assert(#s==0)
    frames=frames+1
end
function server:sendEvent(event)
    host.env.DTDJoinEvent.emptyNew():readStream({},client)
end
guest.env.g_client={getServerConnection=function() return server end}
host.env.g_server.broadcastEvent=function(_,e) client:sendEvent(e) end
G:network(100)
check(G.synced and table.concat(G.settings," ")=="4 5","host sends settings on join")
G:configure(1,1)
check(G.settings[1]==4 and not G:save(),"clients cannot change options or save")
local forged=host.env.DTDFrameEvent.emptyNew()
forged.items={{kind=0,settings={1,1}}}
forged:run(client)
check(T.settings[1]==4,"reject client-supplied frame")
local a=host.plant(0,0,2,5)
local b=guest.plant(0,0,2,5)
local remote=host.vehicle(false,.2,.2)
local localDriver=host.vehicle(true,.2,.2)
host.drive(remote,16,true)
check(#T.order==1 and T.order[1].n==1,"remote guest counts while host is on foot")
host.drive(remote,16,true)
T:pass(0,0,remote.vehicle,true)
check(T.order[1].n==1,"one count for repeated wheels")
host.drive(localDriver,16,true)
check(T.order[1].n==2,"second driver counts independently")
local function repeatPass(n,i,j,v)
    for _=1,n do
        T:advance(6100)
        T:pass(i or 0,j or 0,v or remote.vehicle,true)
        T:network(100)
    end
end
repeatPass(1)
check(a[2][1]==5,"no damage before threshold")
repeatPass(1)
check(a[2][1]==0 and b[2][1]==0 and G.marks[0]==1,"fourth pass mirrored to client")
local view=guest.vehicle(true,.2,.2)
guest.drive(view,16,true)
local _,_,_,depth=view.vehicle:updateTireTrackNode({wheel=view.wheel,linkNode=view.wheel.repr},true)
check(depth>.01 and #G.order==0,"guest gets enhanced treads without local wear simulation")
repeatPass(6)
check(a.paint==32 and b.paint==32,"10 passes light dirt")
repeatPass(5)
check(a.paint==72 and b.paint==72,"15 passes heavier dirt")
repeatPass(5)
check(a.paint==112 and b.paint==112,"20 passes full dirt")
T:advance(7100)
check(next(T.cool[remote.vehicle])==nil,"expired pass history removed")
local late=machine(false,{})
local lateGrass=late.plant(0,0,2,5)
stream(late.env)
local peer={getIsServer=client.getIsServer,sendEvent=function(self,e)
    local s={};e:writeStream(s,self);late.env.DTDFrameEvent.emptyNew():readStream(s,server)
end}
host.env.DTDJoinEvent.emptyNew():run(peer); T:network(100)
check(late.t.synced and late.t.marks[0]==15,"late join receives settings and tread state")
check(lateGrass[2][1]==0,"late join repairs missing grass edit")
local f=host.plant(4,0,3,6);f.ground=2
local gf=guest.plant(4,0,3,6);gf.ground=2
local function cropCall(m,wd)
    m.env.WheelDestruction.destroyFruitArea(wd,2,0,2.5,0,2,.5)
end
cropCall(host,remote);cropCall(guest,view)
check(not remote.native and not view.native,"both peers suppress instant damage on default settings")
repeatPass(3,4,0)
check(f[3][1]==6 and gf[3][1]==6,"standing crop survives until the field threshold")
repeatPass(1,4,0)
check(f[3][1]==1 and gf[3][1]==1 and f.ground==2,"gradual crop transition retains ground")
local residual=host.plant(4,0,3,2)
cropCall(host,remote)
check(remote.native==1,"stubble still uses base game")
local grass=host.plant(-2,-3,1,5); grass.ground=4
repeatPass(4,-2,-3)
check(grass[1][1]==0 and grass.paint==0 and grass.ground==4,"planted grass uses field threshold without dirt")
T:configure(1,1)
local hard=host.plant(-5,0,2,6); hard.depth=0
repeatPass(6,-5,0)
check(hard[2][1]==6 and hard.paint==0,"hard surface stays intact")
local edge=host.plant(-6,0,2,6); edge.partial=true
repeatPass(6,-6,0)
check(edge[2][1]==6,"mixed field edges skipped")
local deco=host.plant(12,9,5,7)
deco[5][3]=0
repeatPass(1,12,9)
check(deco[5][1]==0 and #T.cells[T.id(12,9)].patches==3,"decorative plants captured without bare gaps")
local points={{x=4,z=0},{x=6,z=0},{x=6,z=2},{x=4,z=2}}
check(T.validPolygon(points) and not T.validPolygon({points[1],points[3],points[2],points[4]}),"polygon crossing rejected")
local editor=host.env.DTDAreas.new()
editor.list,editor.index,editor.undoList={},1,{}
editor:command("new")
editor.draft.points=points
editor:command("done"); editor:command("save")
local protected=host.plant(9,2,2,4)
repeatPass(5,9,2)
check(protected[2][1]==4 and protected.paint==0 and T:protected(3.98,.5),"protected polygon and boundary margin")
editor:command("delete");editor:command("delete");editor:command("undo")
check(#editor.list==1,"editor delete and undo")
host.env.FSBaseMission.saveSavegame()
do
    local current="savegame1/modSettings/DynamicTerrainDegradation.xml"
    local previous="savegame1/modSettings/DynamicFarmTrails.xml"
    local legacy={[previous]=T.copy(storage[current])}
    local upgraded=machine(true,legacy).t
    check(upgraded.active and upgraded.cells[0].paint==112 and upgraded:protected(4,1)
        and upgraded.settings[1]==1,"previous mod file imports wear, zones and settings")
    upgraded:configure(1,3)
    check(upgraded:save() and legacy[current] and legacy[previous]["trails#options"]==storage[current]["trails#options"],
        "upgrading preserves the previous file")
    check(machine(true,legacy).t.settings[1]==3,"the new save takes precedence")
    legacy[current]["trails#format"]=999
    check(not machine(true,legacy).t.active,"invalid current save cannot silently load stale data")
end
local recovered=machine(true,storage)
local R=recovered.t
check(R.active and R.settings[1]==1 and #R.order==#T.order and R:protected(4,1)
    and R.cells[0].paint==112 and R.marks[0]==15,"persistence round trip")
local replanted=recovered.plant(4,0,4,4);replanted.ground=2
local altered=recovered.land(-2,-3);altered.ground=9
R.months=4
R:maintenance()
check(recovered.land(0,0)[2][1]==5 and recovered.land(0,0).paint==0,"restore original grass after reload")
check(recovered.land(12,9)[5][1]==7 and recovered.land(12,9)[5][3]==0,"restore decorative coverage precisely")
check(replanted[4][1]==4 and (not replanted[3] or replanted[3][1]==0),"no restoration over a new crop")
check(not altered[1] or altered[1][1]==0,"field work cancels recovery")
T:configure(2,1)
T.months=8
T:maintenance()
check(a.paint==112,"off disables trail recovery")
T:configure(2,2)
T.days=1.1
T:maintenance(); T:network(100)
check(a[2][1]==5 and b[2][1]==5 and b.paint==0 and not G.marks[0],"one day recovery replicated")
for _,old in ipairs({{1,"3 1 2 4 1"},{1,"3 2 2 4 2"},{2,"3 2 4 1"}}) do
    local previous=T.copy(storage)
    local file="savegame1/modSettings/DynamicTerrainDegradation.xml"
    previous[file]["trails#format"]=old[1]
    previous[file]["trails#options"]=old[2]
    local mod=machine(true,previous)
    local t=mod.t
    check(t.active and table.concat(t.settings," ")=="3 4" and t:protected(4,1)
        and t.cells[0].paint==112,"format "..old[1].." keeps off-field passes, recovery, zones and history")
    local area=mod.plant(40,40,3,6);area.ground=1
    t:pass(40,40,{},true)
    t:pass(40,40,{},true)
    check(area[3][1]==6 and t.cells[t.id(40,40)].n==2,"old field threshold is no longer used")
    t:pass(40,40,{},true)
    check(area[3][1]==1 and t:save() and previous[file]["trails#format"]==3
        and previous[file]["trails#options"]=="3 4","new saves store just the shared threshold and recovery")
    local again=machine(true,previous)
    check(again.t.active and again.t.cells[again.t.id(40,40)].n==3
        and table.concat(again.t.settings," ")=="3 4","migrated field and settings survive reload")
end
local invalid=T.copy(storage)
for _,xml in pairs(invalid) do xml["trails#format"]=2; xml["trails#options"]="3 6 4 2" end
check(not machine(true,invalid).t.active,"reject invalid values even in retired settings")
for _,xml in pairs(storage) do xml["trails#format"]=999 end
local bad=machine(true,storage)
check(not bad.t.active and not bad.t:save(),"unknown format never overwritten")
local waiting=machine(true,{})
local m=waiting.env.g_currentMission
waiting.t:deleteMap()
m.missionInfo.savegameDirectory=nil
waiting.t:loadMap()
waiting.t:update(5001)
check(not waiting.t.active and waiting.t.starting,"new game waits for a valid directory")
m.missionInfo.savegameIndex=7
waiting.env.getUserProfileAppPath=function() return "profile/" end
waiting.t:update(50)
check(waiting.t.active and waiting.t:historyPath()=="profile/savegame7/modSettings/DynamicTerrainDegradation.xml",
    "delayed save index loads correct slot")
local race=machine(false,{})
local notice=race.env.DTDFrameEvent.emptyNew()
notice.items={{kind=0,join=false,settings={1,2}}}
notice:run(server)
check(not race.t.synced,"settings broadcast cannot replace a proper join")
local multi=machine(true,{})
local v=multi.vehicle(false,0,0)
for i=-20,40 do multi.plant(i,0,1,4) end
multi.t:configure(1,1)
multi.t:trace(v,v.vehicle,-2.25,.25,1,0,.5,true)
multi.t:trace(v,v.vehicle,2.25,.25,1,0,.5,true)
check(#multi.t.order==10,"continuous path between high speed samples")
multi.t:trace(v,v.vehicle,12.25,.25,1,0,.5,true)
check(#multi.t.order==11,"no trail across a teleport")
local fixed=multi.plant(10,5,3,5); fixed.ground=1
multi.t:pass(10,5,v.vehicle,false)
check(fixed[3][1]==5,"care wheel does not damage crops")
multi.t:pass(10,5,v.vehicle,true)
check(fixed[3][1]==1,"normal tire damage")
multi.t:configure(2,1)
multi.t.months=3.1; multi.t:maintenance(); multi.t:maintenance()
check(fixed[3][1]==5,"crop recovers even when grass recovery is off")
local function withOtherMods(mods)
    multi.env.g_modIsLoaded=mods
    multi.t:deleteMap()
    multi.t:loadMap()
    multi.t:update(50)
    return multi.t.active
end
check(not withOtherMods({FS25_DynamicFarmTrails=true}),"previous ZIP cannot run alongside the new version")
check(withOtherMods({FS25_DynamicFarmTrails=false,FS25_DynamicTerrainDegradation=true}),
    "an inactive previous installation does not block the new version")
check(withOtherMods({FS25_DynamicTerrainDegradation=true}),"standalone startup with only this mod enabled")
check(withOtherMods({FS25_ExampleVehicle=true}),"unrelated active mods do not block startup")
local function mockSettings(m)
    local row={}
    function row:clone()
        local option={setTexts=function(o,values) o.values=values end,
            setDisabled=function(o,b) o.disabled=b end,
            setState=function(o,v) o.value=v end,getState=function(o) return o.value end,
            setCallback=function(o,_,name) o.click=name end}
        return {elements={option,{setText=function(o,v) o.label=v end}}}
    end
    local page={name="Test",generalSettingsLayout={elements={},invalidateLayout=function() end},
        multiVolumeVoiceBox=row,controlsList={}}
    m.t:showSettings(page)
    m.t:showSettings(page)
    assert(#page.controlsList==2)
    assert(page.controlsList[1].elements[2].label=="passes" and page.controlsList[2].elements[2].label=="recovery")
    return page.dtdMenu
end
local guestMenu=mockSettings(guest)
local hostMenu=mockSettings(host)
local wear,recovery=hostMenu.options[1],hostMenu.options[2]
check(guestMenu.options[1].disabled and guestMenu.options[2].disabled and not wear.disabled
    and not recovery.disabled,"only the host can edit both options")
check(#hostMenu.options==2 and table.concat(wear.values," ")=="1 2 3 4 5"
    and table.concat(recovery.values," ")=="off day month two three","only wear passes and trail recovery appear")
local function selectValue(opt,value)
    opt:setState(value)
    opt.target[opt.click](opt.target)
end
selectValue(wear,2)
selectValue(recovery,4)
check(table.concat(G.settings," ")=="2 4" and guestMenu.options[1]:getState()==2
    and guestMenu.options[2]:getState()==4,"both host choices reach the guest menu")
local fresh=host.plant(30,0,3,5);fresh.ground=2
local clientFresh=guest.plant(30,0,3,5);clientFresh.ground=2
local wild=host.plant(31,0,2,5)
local clientWild=guest.plant(31,0,2,5)
repeatPass(1,30,0); repeatPass(1,31,0)
check(fresh[3][1]==5 and clientFresh[3][1]==5 and wild[2][1]==5 and clientWild[2][1]==5,
    "both field crops and wild grass survive below the shared threshold")
repeatPass(1,30,0); repeatPass(1,31,0)
check(fresh[3][1]==1 and clientFresh[3][1]==1 and wild[2][1]==0 and clientWild[2][1]==0,
    "one wear setting changes crops and grass together on both peers")
selectValue(wear,1)
local soft,bare=host.land(33,0),host.land(34,0)
bare.ground=7
repeatPass(5,33,0)
repeatPass(5,34,0)
check(not T.cells[T.id(33,0)] and not T.cells[T.id(34,0)] and soft.paint==0 and bare.paint==0,
    "generic empty ground and bare cultivated soil stay untouched")
soft.terrain=host.env.FieldGroundType.GRASS
repeatPass(5,33,0)
check(soft.paint==112 and guest.land(33,0).paint==112,"soft ground tagged as grass can form trails without foliage")
local road=host.land(35,0)
road.terrain,road.depth=soft.terrain,0
repeatPass(5,35,0)
check(not T.cells[T.id(35,0)] and road.paint==0,"hard ground overrides a hidden grass tag")
check(G.marks[T.id(33,0)]==15 and #T.settings==2,"treads are automatic without an extra setting")
local traffic=machine(true,{})
local tracker=traffic.t
tracker:configure(1,1)
local lengths={}
traffic.env.g_server.broadcastEvent=function(_,event) table.insert(lengths,#event.items) end
tracker.net.peers[client]={}
local tractor=traffic.vehicle(true,0,0)
for i=1,1000 do
    traffic.plant(i,0,2,4)
    tracker:pass(i,0,tractor.vehicle,true)
end
for _=1,10 do tracker:network(50) end
local received=0
for _,n in ipairs(lengths) do assert(n<=48); received=received+n end
check(received==2000 and #tracker.net.out==0,"2,000 changes batched with no dropped operations")
tracker:advance(8000)
check(next(tracker.cool[tractor.vehicle])==nil and next(tracker.expire)==nil,"stress cooldown expiry")
tracker.months=4
for _=1,250 do tracker:maintenance() end
check(#tracker.order==0 and next(tracker.cells)==nil,"incremental recovery drains 1,000 cells")
local cycle=machine(true,{})
local s=cycle.t
local field=cycle.plant(0,0,1,5)
s:configure(1,1)
s:pass(0,0,{},true)
s:setZones({{name="Keep",points={{x=-2,z=-2},{x=2,z=-2},{x=2,z=2},{x=-2,z=2}}}})
s.months=4; s:maintenance()
check(field[1][1]==0,"newly protected ground blocks pending recovery")
local z64={}
for i=1,64 do
    local p={}
    for j=1,128 do p[j]={x=i*30+10*math.cos(j*math.pi/64),z=10*math.sin(j*math.pi/64)} end
    assert(s.validPolygon(p))
    z64[i]={name="Zone "..i,points=p}
end
s:setZones(z64)
check(s:protected(1920,0) and not s:protected(1905,0),"64 polygons with 128 vertices each")
print(count.." checks passed, "..frames.." serialized event frames")
