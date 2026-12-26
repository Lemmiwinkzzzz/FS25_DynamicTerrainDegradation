-- Lua 5.3+. Run the actual mod in isolated host and guest environments.
-- Each synthetic 0.5 m cell has four density pixels per layer.
local count=0
local function check(ok,what)
    assert(ok,what)
    count=count+1
    print("PASS",what)
end
local function clone(value)
    if type(value)~="table" then return value end
    local out={}
    for k,v in pairs(value) do out[k]=clone(v) end
    return out
end
local function machine(host,storage,terrain,snowSystem,setup)
    local env=setmetatable({}, {__index=_G})
    local history=storage["savegame1/modSettings/DynamicTerrainDegradation.xml"]
        or storage["savegame1/modSettings/DynamicFarmTrails.xml"]
    local map=clone(history and history.simulatedTerrain or {})
    local function land(i,j)
        local key=i.."/"..j
        if not map[key] then map[key]={ground=-1,depth=.6,paint=0} end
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
        snowSystem=snowSystem,environment={currentDay=1,daysPerPeriod=1,dayTime=0},
        foliageSystem={decoFoliages={{layerName="shrubs",terrainDataPlaneId=5,startStateChannel=0,numStateChannels=4}}}}
    env.getTerrainHeightAtWorldPos=function() return 0 end
    env.getTerrainAttributesAtWorldPos=function(_,x,y,z) local c=at(x,z); return 0,0,0,c.depth,c.material end
    -- Terrain samples store a single material. Several can share a vertex.
    if terrain and terrain.span==2 then env.getTerrainHeightmapUnitSize=function() return 1 end end
    local names=terrain and terrain.names or {"roadDirt","dirt","forestGrass","leafLitter","gravel","grassBrush"}
    env.getTerrainNumOfLayers=function() return #names end
    env.getTerrainLayerName=function(_,id) return names[id+1] end
    env.getTerrainLayerNumOfSubLayers=function(_,id) return id==5 and 2 or 1 end
    if terrain then
        env.g_groundTypeManager={groundTypeMappings=terrain.mappings,getTerrainLayerByType=terrain.lookup}
        env.getTerrainLayerSubLayer=function(_,id,index)
            assert(id==5 and index>=0 and index<2)
            return terrain.children[index+1]
        end
    end
    local function pixel(x,z)
        local c=at(x,z)
        if terrain and terrain.span==2 then
            c=land(2*math.floor(x+.5),2*math.floor(z+.5))
            c.layers=c.layers or {{[2]=255}}
            return c.layers[1],c
        end
        local part=1+2*(math.floor(x*4)%2)+math.floor(z*4)%2
        if env.oneTexel then part=1 end
        c.layers=c.layers or {}
        c.layers[part]=c.layers[part] or {[2]=255}
        return c.layers[part],c
    end
    env.getTerrainLayerAtWorldPos=function(_,id,x,y,z)
        assert(id<5)
        local weight=pixel(x,z)[id] or 0
        if env.sparse and weight==0 then return nil end
        return env.normalized and weight/255 or weight
    end
    env.writes=0
    env.setTerrainLayerAtWorldPos=function(_,id,x,y,z,v)
        env.writes=env.writes+1
        env.lastLayer=id
        if env.blockWrites then return end
        local weights,c=pixel(x,z)
        assert(v==255,"paint must be binary")
        for key in pairs(weights) do weights[key]=nil end
        weights[id]=255
        c.paint=weights[1] or 0
    end
    env.FieldGroundType={GRASS=8}
    env.erased={}
    env.FSDensityMapUtil={
        eraseTireTrack=function(x,z,xw,zw,xh,zh)
            assert(xw==x+.5 and zw==z and xh==x and zh==z+.5)
            local c=at(x,z)
            c.erases=(c.erases or 0)+1
            c.erasedAt=c.paint
            env.erased[#env.erased+1]={x,z}
        end,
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
    env.WheelDestruction={finalize=function() end,update=function() end,destroyFruitArea=function(w) w.native=(w.native or 0)+1 end}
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
    env.saveXMLFile=function(xml)
        -- The game saves terrain separately from the mod XML.
        xml.simulatedTerrain={}
        for k,c in pairs(map) do
            if c.layers then xml.simulatedTerrain[k]={ground=c.ground,depth=c.depth,material=c.material,paint=c.paint,layers=clone(c.layers)} end
        end
        storage[xml.path]=xml
        return true
    end
    env.print=function() end
    if host then env.g_server={broadcastEvent=function() end} end
    if setup then setup(env) end
    if terrain and terrain.scene then
        env.sceneReads=0
        env.BaseMission={loadMap=function(_,name) return name end}
        env.XMLFile={load=function(_,file)
            assert(file=="map.i3d")
            env.sceneReads=env.sceneReads+1
            local root="i3D.Scene.TerrainTransformGroup.Layers"
            local schema=root..".LayerAttributes.LayerAttribute(0)"
            local data={[schema.."#name"]="color",[schema.."#type"]=terrain.sceneType or "float_linearRGB"}
            for i,layer in ipairs(terrain.scene) do
                local key=root..".Layer("..(i-1)..")"
                data[key],data[key.."#name"],data[key.."#attributes"]=true,layer[1],layer[2]
            end
            return {hasProperty=function(_,key) return data[key]~=nil end,
                getString=function(_,key) return data[key] end,
                delete=function() env.sceneClosed=true end}
        end}
    end
    local file=assert(io.open("modDesc.xml"))
    local desc=file:read("*a"); file:close()
    for path in desc:gmatch('<sourceFile filename="([^"]+)"') do assert(loadfile(path,"t",env))() end
    if terrain and terrain.scene then assert(env.BaseMission.loadMap(env.g_currentMission,"map.i3d")=="map.i3d") end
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
check(G.synced and G.settings==nil and T.settings==nil,"empty farm join acknowledged without settings")
check(T.showSettings==nil and T.configure==nil and T.hookMenu==nil,"no settings menu or runtime configuration")
check(not G:save(),"guest cannot save wear")
local forged=host.env.DTDFrameEvent.emptyNew()
forged.items={{kind=1,i=0,j=0,value=15},{kind=0,i=1,j=0}}
forged:run(client)
check(not T.marks[0] and #host.env.erased==0,"reject client-supplied marks and erases")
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
check(a[2][1]==0 and b[2][1]==0 and G.marks[0]==4,"fourth pass mirrored to client")
local view=guest.vehicle(true,.2,.2)
guest.drive(view,16,true)
local _,_,_,depth=view.vehicle:updateTireTrackNode({wheel=view.wheel,linkNode=view.wheel.repr},true)
check(depth>.01 and #G.order==0,"guest gets enhanced treads without local wear simulation")
repeatPass(6)
check(a.paint==255 and b.paint==255,"10 passes light dirt")
repeatPass(5)
check(a.paint==255 and b.paint==255,"15 passes heavier dirt")
repeatPass(5)
check(a.paint==255 and b.paint==255,"20 passes full dirt")
T:advance(7100)
check(next(T.cool[remote.vehicle])==nil,"expired pass history removed")
local late=machine(false,{})
local lateGrass=late.plant(0,0,2,5)
stream(late.env)
local peer={getIsServer=client.getIsServer,sendEvent=function(self,e)
    local s={};e:writeStream(s,self);late.env.DTDFrameEvent.emptyNew():readStream(s,server)
end}
host.env.DTDJoinEvent.emptyNew():run(peer); T:network(100)
check(late.t.synced and late.t.marks[0]==20,"late join receives tread state")
check(lateGrass[2][1]==0,"late join repairs missing grass edit")
check(lateGrass.paint==255,"late join receives the current ground blend")
local f=host.plant(4,0,3,6);f.ground=2
local gf=guest.plant(4,0,3,6);gf.ground=2
local function cropCall(m,wd)
    m.env.WheelDestruction.destroyFruitArea(wd,2,0,2.5,0,2,.5)
end
cropCall(host,remote);cropCall(guest,view)
check(not remote.native and not view.native,"both peers suppress instant damage before the fourth pass")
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
local hard=host.plant(-5,0,2,6); hard.depth,hard.material=0,7
repeatPass(6,-5,0)
check(hard[2][1]==0 and hard.paint==0 and not T.marks[T.id(-5,0)],"foliage wears on hard ground without changing pavement or tracks")
local edge=host.plant(-6,0,2,6); edge.partial=true
repeatPass(6,-6,0)
check(edge[2][1]==6,"mixed field edges skipped")
local deco=host.plant(12,9,5,7)
deco[5][3]=0
repeatPass(4,12,9)
check(deco[5][1]==0 and #T.cells[T.id(12,9)].patches==3,"decorative plants captured without bare gaps")
host.env.FSBaseMission.saveSavegame()
do
    local current="savegame1/modSettings/DynamicTerrainDegradation.xml"
    local previous="savegame1/modSettings/DynamicFarmTrails.xml"
    local legacy={[previous]=clone(storage[current])}
    local upgraded=machine(true,legacy).t
    check(upgraded.active and upgraded.cells[0].paint==112,
        "previous mod file imports wear")
    upgraded.days=9
    check(upgraded:save() and legacy[current] and legacy[previous]["trails#age"]==storage[current]["trails#age"],
        "upgrading preserves the previous file")
    check(machine(true,legacy).t.days==9,"the new save takes precedence")
    legacy[current]["trails#format"]=999
    check(not machine(true,legacy).t.active,"invalid current save cannot silently load stale data")
end
do
    local old=clone(storage)
    old[T:historyPath()]["trails#age"]="1.5 1.5"
    local loaded=machine(true,old)
    check(loaded.land(0,0).paint==255 and loaded.t.cells[0].n==20 and loaded.t.cells[0].months==1,
        "a path already idle for 1.5 months keeps heavy wear on load")
end
local recovered=machine(true,storage)
local R=recovered.t
check(R.active and R.settings==nil and #R.order==#T.order
    and R.cells[0].paint==112 and R.marks[0]==20,"persistence round trip")
local replanted=recovered.plant(4,0,4,4);replanted.ground=2
local altered=recovered.land(-2,-3);altered.ground=9
R.months=5
R:maintenance()
check(recovered.land(0,0)[2][1]==5 and recovered.land(0,0).paint==0,"restore original grass after reload")
check(recovered.land(12,9)[5][1]==7 and recovered.land(12,9)[5][3]==0,"restore decorative coverage precisely")
check(replanted[4][1]==4 and (not replanted[3] or replanted[3][1]==0),"no restoration over a new crop")
check(not altered[1] or altered[1][1]==0,"field work cancels recovery")
for month,stage in ipairs({{112,20,20},{72,15,15},{32,10,10},{0,4,nil}}) do
    T.months=month
    T:maintenance(); T:network(100)
    check(a.paint==(month<4 and 255 or 0) and b.paint==a.paint and T.cells[0].paint==stage[1] and T.cells[0].n==stage[2],
        "host and guest share dirt stage after month "..month)
    check(T.marks[0]==stage[3] and G.marks[0]==stage[3] and a[2][1]==0 and b[2][1]==0,
        "synchronized tread strength during recovery in month "..month)
    if month<4 then
        check(not a.erases and not b.erases,"no early track removal in month "..month)
    else
        check(a.erases==1 and b.erases==1 and a.erasedAt==0 and b.erasedAt==0,
            "host and guest erase tracks once after the original ground returns")
        view.vehicle.lastSpeedReal=0
        local _,_,_,nativeDepth=view.vehicle:updateTireTrackNode({wheel=view.wheel,linkNode=view.wheel.repr},true)
        check(nativeDepth==.01,"native tread depth restored before vegetation")
    end
end
T.months=4.99
T:maintenance(); T:network(100)
check(a.paint==0 and b.paint==0 and a[2][1]==0 and b[2][1]==0,"bare ground lasts through the fifth month")
T.months=5
T:maintenance(); T:network(100)
check(a[2][1]==5 and b[2][1]==5 and b.paint==0 and not G.marks[0],"five-month recovery replicated")
check(a.erases==1 and b.erases==1 and not grass.erases and not f.erases,
    "vegetation return and planted fields do not trigger additional erases")
check(deco.erases==1,"vegetation-only wear clears tracks on final recovery")
for _,old in ipairs({{1,"3 1 2 4 1"},{1,"3 2 2 4 2"},{2,"3 2 4 1"},{3,"1 1"},{3,"5 2"},{4},{5}}) do
    local previous=clone(storage)
    local file="savegame1/modSettings/DynamicTerrainDegradation.xml"
    previous[file]["trails#format"]=old[1]
    previous[file]["trails#options"]=old[2]
    previous[file]["trails#zones"]=1
    previous[file]["trails.zone(0)#name"]="Old boundary"
    previous[file]["trails.zone(0)#size"]=4
    previous[file]["trails.zone(0)#points"]="-1 -1 22 -1 22 22 -1 22"
    local mod=machine(true,previous)
    local t=mod.t
    check(t.active and t.settings==nil and t.cells[0].paint==112 and t.marks[0]==20,
        "format "..old[1].." keeps dirt and tire marks")
    local area=mod.plant(40,40,3,6);area.ground=1
    for i=1,3 do t:pass(40,40,{},true) end
    check(area[3][1]==6 and t.cells[t.id(40,40)].n==3,"four passes required after upgrade")
    local verge=mod.plant(9,2,2,5)
    for i=1,4 do t:pass(9,2,{},false) end
    check(verge[2][1]==0,"old boundaries allow wear from traffic with crop damage disabled")
    check(t:save() and previous[file]["trails#format"]==9 and previous[file]["trails#options"]==nil
        and previous[file]["trails#zones"]==nil and previous[file]["trails.zone(0)#name"]==nil,
        "format 9 omits retired data")
    local again=machine(true,previous)
    local target=again.plant(40,40,3,6);target.ground=1
    again.t:pass(40,40,{},true)
    check(again.t.active and target[3][1]==1 and again.t.cells[again.t.id(40,40)].n==4,
        "saved field count survives upgrade and reaches the fourth pass")
    again.t.months=2
    again.t:maintenance()
    check(again.land(9,2)[2][1]==5,"recovery works within an old boundary after reload")
end
local invalid=clone(storage)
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
notice.items={{kind=1,i=0,j=0,value=1}}
notice:run(server)
check(not race.t.synced,"a tread update cannot replace a proper join")
local multi=machine(true,{})
local v=multi.vehicle(false,0,0)
for i=-20,40 do multi.plant(i,0,1,4) end
multi.t:trace(v,v.vehicle,-2.25,.25,1,0,.5,true)
multi.t:trace(v,v.vehicle,2.25,.25,1,0,.5,true)
check(#multi.t.order==10,"continuous path between high speed samples")
multi.t:trace(v,v.vehicle,12.25,.25,1,0,.5,true)
check(#multi.t.order==11,"no trail across a teleport")
local fixed=multi.plant(10,5,3,5); fixed.ground=1
multi.t:pass(10,5,v.vehicle,false)
check(fixed[3][1]==5,"care wheel does not damage crops")
for i=1,4 do multi.t:pass(10,5,{},true) end
check(fixed[3][1]==1,"normal tire damage")
multi.t.months=2.99; multi.t:maintenance(); multi.t:maintenance()
check(fixed[3][1]==1,"crop does not recover early")
multi.t.months=3; multi.t:maintenance(); multi.t:maintenance()
check(fixed[3][1]==5,"crop recovers after three months")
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
local fresh=host.plant(30,0,3,5);fresh.ground=2
local clientFresh=guest.plant(30,0,3,5);clientFresh.ground=2
local wild=host.plant(31,0,2,5)
local clientWild=guest.plant(31,0,2,5)
repeatPass(3,30,0); repeatPass(3,31,0)
check(fresh[3][1]==5 and clientFresh[3][1]==5 and wild[2][1]==5 and clientWild[2][1]==5,
    "both field crops and wild grass survive below the shared threshold")
repeatPass(1,30,0); repeatPass(1,31,0)
check(fresh[3][1]==1 and clientFresh[3][1]==1 and wild[2][1]==0 and clientWild[2][1]==0,
    "fixed wear threshold affects crops and grass together on both peers")
local soft,bare=host.land(33,0),host.land(34,0)
bare.ground=7
repeatPass(5,33,0)
repeatPass(5,34,0)
check(T.cells[T.id(33,0)].n==5 and not T.cells[T.id(34,0)] and soft.paint==0 and bare.paint==0,
    "bare soft ground counts passes while bare cultivated soil stays untouched")
repeatPass(15,33,0)
check(soft.paint==255 and guest.land(33,0).paint==255,"untagged soft ground without foliage wears on both peers")
local road=host.land(35,0)
road.terrain,road.depth=host.env.FieldGroundType.GRASS,0
repeatPass(5,35,0)
check(not T.cells[T.id(35,0)] and road.paint==0,"hard ground overrides a hidden grass tag")
check(G.marks[T.id(33,0)]==20 and T.settings==nil,"treads are automatic without an extra setting")
-- Use the wheel callbacks so that AI classification and driver changes run
-- through the same entry points as an FS25 vehicle.
local function worker(m,i,j,towed)
    local wd=m.vehicle(false,i*.5+.25,j*.5+.25)
    local root=towed and m.vehicle(false,0,0).vehicle or wd.vehicle
    wd.vehicle.spec_enterable.isControlled=false
    root.spec_enterable.isControlled=false
    root.ai=true
    function root:getIsAIActive() return self.ai end
    function wd.vehicle:getRootVehicle() return root end
    return wd,root
end
local function travel(m,wd,passes,allow)
    for n=1,passes do
        m.t:advance(6100)
        m.drive(wd,16,allow)
        m.t:network(100)
    end
end

do
    local wd,root=worker(host,50,0,false)
    local native=host.plant(50,0,2,5)
    local copy=guest.plant(50,0,2,5)
    local id=T.id(50,0)
    travel(host,wd,3,false)
    check(native[2][1]==5 and T.cells[id].n==3,"unattended AI counts while native crop destruction is blocked")
    travel(host,wd,1,false)
    check(native[2][1]==0 and copy[2][1]==0 and G.marks[id]==4,"AI creates synchronized grass tracks")
    local _,_,_,d=wd.vehicle:updateTireTrackNode({wheel=wd.wheel,linkNode=wd.wheel.repr},true)
    check(d>.01,"AI renders enhanced tire impressions")
    travel(host,wd,6,false)
    check(native.paint==255 and copy.paint==255,"AI paints light dirt on both peers")
    local trailer=worker(host,51,0,true)
    local shrubs=host.plant(51,0,5,4)
    local clientShrubs=guest.plant(51,0,5,4)
    travel(host,trailer,20,false)
    check(shrubs[5][1]==0 and clientShrubs[5][1]==0 and shrubs.paint==255 and clientShrubs.paint==255,
        "AI trailer wheels wear decorative foliage and form established paths")
    root.ai=false
    travel(host,wd,1,true)
    check(T.cells[id].n==10,"parked or unattended equipment cannot make passes after AI stops")
    root.spec_enterable.isControlled=true
    travel(host,wd,1,true)
    check(T.cells[id].n==11,"manual and AI passes share off-field history")
end

for _,fruit in ipairs({1,3}) do
    for _,towed in ipairs({false,true}) do
        local i=60+fruit+(towed and 10 or 0)
        local id=T.id(i,0)
        local wd,root=worker(host,i,0,towed)
        local field=host.plant(i,0,fruit,5);field.ground=2
        local copy=guest.plant(i,0,fruit,5);copy.ground=2
        local desc=(fruit==1 and "planted grass" or "standing crops")..(towed and " under trailer" or " under tractor")
        travel(host,wd,20,false)
        check(not T.cells[id] and field[fruit][1]==5 and copy[fruit][1]==5 and field.paint==0,
            desc.." receive no AI passes")
        root.spec_enterable.isControlled=true
        travel(host,wd,5,true)
        host.env.WheelDestruction.destroyFruitArea(wd,i*.5,0,i*.5+.5,0,i*.5,.5)
        check(not wd.native and not T.cells[id],"AI takes priority over a seated player and allow flag for "..desc)
        root.ai=false
        travel(host,wd,3,true)
        local c=T.cells[id]
        check(c.n==3 and field[fruit][1]==5,"AI stored no damage for a future driver on "..desc)
        root.ai=true
        local stamp=c.months
        T.months=T.months+.1
        travel(host,wd,6,false)
        check(c.n==3 and c.months==stamp and field[fruit][1]==5 and copy[fruit][1]==5,
            "AI cannot complete or extend partial damage on "..desc)
        root.ai=false
        travel(host,wd,1,true)
        check(field[fruit][1]~=5 and copy[fruit][1]==field[fruit][1] and field.ground==2,
            "fourth manual pass still works on "..desc)
    end
end

do
    local sim=machine(true,{})
    local wd,root=worker(sim,0,0,true)
    local crop=sim.plant(2,0,3,5);crop.ground=2
    for pass=1,3 do sim.t:pass(2,0,{},true) end
    root.spec_enterable.isControlled=true
    root.ai=false
    sim.drive(wd,16,true)
    root.ai=true
    wd.wheel.repr.x=1.25
    sim.t:advance(150);sim.drive(wd,16,false)
    root.ai=false
    wd.wheel.repr.x=2.25
    sim.t:advance(150);sim.drive(wd,16,true)
    check(crop[3][1]==5 and sim.t.cells[sim.t.id(2,0)].n==3,
        "rapid handover cannot assign an AI-only segment to the player")
    wd.vehicle.getIsAIActive=function() return true end
    wd.wheel.repr.x=1.25
    travel(sim,wd,1,true)
    check(crop[3][1]==5,"implement AI status also protects the crop")
    wd.vehicle.getIsAIActive=nil
    wd.isCareWheel=true
    travel(sim,wd,1,true)
    wd.isCareWheel=false
    travel(sim,wd,1,false)
    check(crop[3][1]==5 and sim.t.cells[sim.t.id(2,0)].n==3,"care tires and blocked foliage do not advance crop wear")
end

for _,stage in ipairs({{4,0,2},{9,0,2},{10,32,3},{14,32,3},{15,72,4},{19,72,4},{20,112,5},{26,112,5}}) do
    local sim=machine(true,{})
    local field=sim.plant(0,0,2,5)
    local wd=worker(sim,0,0,false)
    travel(sim,wd,stage[1],false)
    sim.t.months=1.99
    sim.t:maintenance()
    check(field[2][1]==0 and sim.t.cells[0].paint==stage[2] and field.paint==(stage[2]>0 and 255 or 0),"retain stage until due at "..stage[1].." passes")
    for month=2,stage[3]-1 do
        sim.t.months=month
        sim.t:maintenance()
        local expected=({0,32,72})[stage[3]-month]
        check(sim.t.cells[0].paint==expected and field.paint==(expected>0 and 255 or 0) and field[2][1]==0,"reverse wear at "..stage[1].." passes, month "..month)
    end
    sim.t.months=stage[3]
    sim.t:maintenance()
    check(field[2][1]==5 and field.paint==0 and not sim.t.marks[0] and not sim.t.cells[0],
        "recover after "..stage[3].." months at "..stage[1].." passes")
end

do
    local sim=machine(true,{})
    local wd=worker(sim,0,0,false)
    local area=sim.plant(0,0,2,5)
    travel(sim,wd,10,false)
    sim.t.months=.75
    travel(sim,wd,1,false)
    sim.t.months=1.5
    sim.t:maintenance()
    check(area.paint==255,"fresh AI traffic postpones off-field recovery")
    sim.t.months=2.75
    sim.t:maintenance()
    check(area.paint==0 and area[2][1]==0,"AI traffic restarts the monthly timer")
    sim.t.months=3.75
    sim.t:maintenance()
    check(area[2][1]==5 and area.paint==0,"off-field recovery uses the last pass")
    local wheat=sim.plant(2,0,3,5);wheat.ground=2
    for i=1,4 do sim.t:pass(2,0,{},true) end
    sim.t.months=5
    sim.t:pass(2,0,{},true)
    sim.t.months=6.5;sim.t:maintenance()
    check(wheat[3][1]==1,"manual traffic can delay crop recovery")
    travel(sim,worker(sim,2,0,true),2,false)
    sim.t.months=8;sim.t:maintenance()
    check(wheat[3][1]==5,"AI traffic cannot delay crop recovery")
end

do
    local sim=machine(true,{})
    local calendar=sim.env.g_currentMission.environment
    calendar.daysPerPeriod=3
    local area=sim.plant(0,0,2,5)
    travel(sim,worker(sim,0,0,false),10,false)
    calendar.currentDay=3
    sim.t:update(16)
    check(area.paint==255,"light dirt remains during the first month")
    calendar.currentDay=4
    sim.t:update(16)
    check(area.paint==255 and not area.erases,"the first three-day month only uses the delay")
    calendar.currentDay=7
    sim.t:update(16)
    check(area.paint==0 and area[2][1]==0 and area.erases==1,"light dirt clears tracks after two three-day months")
    calendar.currentDay=9
    sim.t:update(16)
    check(area.paint==0 and area[2][1]==0,"bare ground remains until the third month ends")
    calendar.currentDay=10
    sim.t:update(16)
    check(area.paint==0 and area[2][1]==5,"light dirt recovers after three full three-day months")
end

do
    local saved={}
    local sim=machine(true,saved)
    local area=sim.plant(0,0,2,5)
    travel(sim,worker(sim,0,0,false),20,false)
    sim.t.months=3.6
    sim.t:maintenance()
    check(area.paint==255 and sim.t.cells[0].n==10 and sim.t:save(),"time skip saves the intermediate stage")
    local reload=machine(true,saved)
    local t=reload.t
    local spot=reload.plant(0,0,2,0)
    spot.paint=area.paint
    check(t.cells[0].n==10 and t.cells[0].paint==32 and t.marks[0]==10,"reload keeps reduced wear and tread strength")
    t.months=3.99; t:maintenance()
    check(spot.paint==255,"no early change after reload")
    t.months=4; t:maintenance()
    check(spot.paint==0 and spot[2][1]==0 and t.cells[0].n==4,"reload preserves fractional months")
    t.months=5; t:maintenance()
    check(spot[2][1]==5 and not t.cells[0] and spot.erases==1,"restore original plant and clear tracks once after intermediate save")
end

do
    local sim=machine(true,{})
    local t=sim.t
    local spot=sim.plant(0,0,2,5)
    local wd=worker(sim,0,0,true)
    travel(sim,wd,25,false)
    t.months=2.5
    travel(sim,wd,1,false)
    check(spot.paint==255 and t.cells[0].n==16,"new traffic uses the reduced stage before the next sweep")
    t.months=4.49; t:maintenance()
    check(spot.paint==255,"resumed traffic resets the monthly timer")
    travel(sim,wd,4,false)
    check(spot.paint==255 and t.cells[0].n==20,"traffic can rebuild established dirt")
    t.months=9.5
    travel(sim,wd,1,false)
    check(spot.paint==0 and spot[2][1]==5 and t.cells[0].n==1,"new pass starts fresh after five idle months")
end

do
    local sim=machine(true,{})
    local spot=sim.plant(0,0,2,5)
    travel(sim,worker(sim,0,0,false),20,false)
    spot.ground,spot.paint=2,0
    sim.plant(0,0,3,6)
    sim.t.months=2; sim.t:maintenance()
    check(spot.paint==0 and spot[3][1]==6 and not spot.erases and not sim.t.cells[0],"intermediate recovery cannot paint a new field")
end

do
    local sim=machine(true,{})
    local spot=sim.plant(0,0,2,5)
    travel(sim,worker(sim,0,0,false),20,false)
    sim.t.world.dirt=nil
    sim.t.months=2; sim.t:maintenance()
    check(sim.t.cells[0] and spot[2][1]==0,"missing paint layer keeps pending recovery")
    sim.t:advance(6000)
    sim.t.months=5; sim.t:maintenance()
    check(spot[2][1]==5 and not sim.t.cells[0],"missing dirt layer does not discard original vegetation")
end

-- Regression: visible dirt after grass returns. Compare the actual weights,
-- including original dirt and distinct materials in a single cell.
local function mixed()
    return {{[2]=255},{[3]=255},{[2]=255},{[1]=255}}
end
local function matchesTexture(spot,expected,tolerance)
    for i,weights in ipairs(expected) do
        for id=0,4 do
            if math.abs((spot.layers[i][id] or 0)-(weights[id] or 0))>(tolerance or 1) then return false end
        end
    end
    return true
end
do
    local source,copy=host.plant(70,0,2,5),guest.plant(70,0,2,5)
    source.layers,copy.layers=mixed(),mixed()
    local key=T.id(70,0)
    repeatPass(9,70,0)
    check(T.cells[key].original==T.cells[key].lastPaint and T.cells[key].original and matchesTexture(source,mixed()),"guard original surface before painting")
    repeatPass(1,70,0)
    local original=T.cells[key].original
    check(original and source.layers[1][1]==255 and source.layers[2][1]==255,
        "first stage paints a single full dirt layer")
    local light=clone(source.layers)
    repeatPass(5,70,0)
    local moderate=clone(source.layers)
    repeatPass(5,70,0)
    check(T.cells[key].original==original and matchesTexture(copy,source.layers),"host snapshot stays fixed across stages")
    check(source.layers[4][1]==255,"existing dirt remains intact")
    local start=T.months
    for month,expected in ipairs({clone(source.layers),moderate,light,mixed(),mixed()}) do
        T.months=start+month
        for tick=1,10 do T:maintenance(); T:network(100) end
        check(matchesTexture(source,expected) and matchesTexture(copy,expected),
            "host and guest restore all four materials at month "..month)
        if month==4 then
            check(source[2][1]==0 and T.cells[key].original==original,"texture restored before vegetation")
        end
    end
    check(source[2][1]==5 and copy[2][1]==5 and not T.cells[key],"complete recovery releases verified snapshot")
end
do
    local saved={}
    local sim=machine(true,saved)
    local spot=sim.plant(-2,-1,2,5)
    spot.layers=mixed()
    travel(sim,worker(sim,-2,-1,false),20,false)
    local id=sim.t.id(-2,-1)
    local original=sim.t.cells[id].original
    sim.t.months=2; sim.t:maintenance()
    check(sim.t:save() and sim.t.cells[id].paint==72,"save a partially recovered blend")
    local reload=machine(true,saved)
    check(reload.t.cells[id].original==original,"reload preserves pre-wear weights at negative coordinates")
    travel(reload,worker(reload,-2,-1,false),5,false)
    check(reload.t.cells[id].paint==112 and reload.t.cells[id].original==original,"fresh traffic cannot replace the original blend")
    reload.t.months=7; reload.t:maintenance()
    check(matchesTexture(reload.land(-2,-1),mixed()) and not reload.t.cells[id],"time skip restores all textures after reload")
    check(#reload.env.erased==1 and reload.env.erased[1][1]==-1 and reload.env.erased[1][2]==-.5,
        "time skip erases only the recovered square at negative coordinates")
    local xml=saved[sim.t:historyPath()]
    xml["trails.layer(2)#name"]="differentMap"
    check(not machine(true,saved).t.active,"reject a changed texture layout")
    xml["trails.layer(2)#name"]="forestGrass"
    xml["trails.cell(0)#original"]="99:255"
    check(not machine(true,saved).t.active,"reject invalid original layer index")
end
for _,month in ipairs({0,4}) do
    local sim=machine(true,{})
    local spot=sim.plant(0,0,2,5)
    travel(sim,worker(sim,0,0,false),20,false)
    sim.t.months=month; sim.t:maintenance()
    spot.layers[1]={[4]=255}
    local cleared=spot.erases
    local prior=sim.env.writes
    sim.t:advance(2000) -- Let the brush check run even during the delay.
    sim.t.months=month+1; sim.t:maintenance()
    check(spot.layers[1][4]==255 and sim.env.writes==prior and spot[2][1]==0
        and cleared==spot.erases and not sim.t.cells[0],"landscaping overrides recovery after month "..month)
end
do
    local saved={}
    local sim=machine(true,saved)
    local spot=sim.plant(0,0,2,5)
    spot.layers=mixed()
    travel(sim,worker(sim,0,0,false),20,false)
    sim.env.blockWrites=true
    sim.t.months=5; sim.t:maintenance()
    check(not spot.erases and sim.t.cells[0].original and spot[2][1]==0 and sim.t:save(),"failed restoration preserves snapshot and vegetation history")
    local writes=sim.env.writes
    sim.t:maintenance()
    check(sim.env.writes==writes,"failed write retry is throttled")
    local resumed=machine(true,saved)
    check(matchesTexture(resumed.land(0,0),mixed()) and not resumed.t.cells[0],"reload retries a failed texture restoration")
end
for _,mode in ipairs({"oneTexel","normalized"}) do
    local sim=machine(true,{})
    local spot=sim.plant(0,0,2,5)
    local wd=worker(sim,0,0,false)
    sim.env[mode]=true
    spot.layers=mixed()
    local before=clone(spot.layers)
    travel(sim,worker(sim,0,0,false),20,false)
    check(sim.t.cells[0].paint==112 and not matchesTexture(spot,before),"dirt on "..mode.." surface")
    sim.t.months=5; sim.t:maintenance()
    check(matchesTexture(spot,before) and not sim.t.cells[0],"full restoration on "..mode.." surface")
end
do
    local sim=machine(true,{})
    local spot=sim.plant(0,0,2,5)
    sim.env.getTerrainLayerAtWorldPos=nil
    travel(sim,worker(sim,0,0,false),10,false)
    check(sim.env.writes==0 and not sim.t.cells[0].original,"no dirt without a readable original")
    sim.t:advance(6000);sim.t.months=2;sim.t:maintenance()
    check(spot[2][1]==5,"vegetation still recovers without texture access")
end
do
    local saved={}
    local sim=machine(true,saved)
    sim.plant(0,0,2,5)
    travel(sim,worker(sim,0,0,false),20,false)
    assert(sim.t:save())
    local xml=saved[sim.t:historyPath()]
    xml["trails#format"]=5
    xml["trails.cell(0)#original"],xml["trails.cell(0)#lastPaint"]=nil,nil
    local old=machine(true,saved)
    old.t.months=2;old.t:maintenance()
    assert(old.t:save())
    local migrated=machine(true,saved)
    migrated.t.months=5;migrated.t:maintenance()
    check(old.env.writes==0 and migrated.env.writes==0 and migrated.land(0,0)[2][1]==5,
        "pre-snapshot saves retain vegetation recovery without guessing the old texture")
end

do
    local saved={}
    local sim=machine(true,saved)
    local spot=sim.plant(0,0,2,5)
    spot.layers=mixed()
    travel(sim,worker(sim,0,0,false),20,false)
    local setter=sim.env.setTerrainLayerAtWorldPos
    sim.env.setTerrainLayerAtWorldPos=function(...)
        setter(...)
        sim.env.getTerrainLayerAtWorldPos=nil
    end
    sim.t.months=4;sim.t:maintenance()
    check(sim.t.cells[0].unconfirmed and sim.t:save(),"interrupted readback preserves both original and requested blend")
    local nextGame=machine(true,saved)
    nextGame.t.months=5; nextGame.t:maintenance()
    check(matchesTexture(nextGame.land(0,0),mixed()) and nextGame.land(0,0)[2][1]==5 and not nextGame.t.cells[0],
        "verify interrupted paint on reload before releasing the record")
end

do
    local terrain={
        names={"grassDirtPatchyDry01","mudLight01","grass","mudTracks01","roadDirt","MUDLIGHT"},
        mappings={dirt={layerName="MUDLIGHT"},animalMud={layerName="mudTracks01"}},
        children={1,1}
    }
    local sim=machine(true,{},terrain)
    check(sim.t.world.dirt==1 and not sim.t.world.soils[0] and not sim.t.world.soils[3]
        and not sim.t.world.soils[4],"mapped dirt takes priority over patchy grass, animal mud and road dirt")
    terrain.mappings.dirt.layerName="missing"
    local noBase=machine(true,{},terrain)
    local spot=noBase.plant(0,0,2,5)
    travel(noBase,worker(noBase,0,0,false),20,false)
    check(noBase.env.writes==0 and spot[2][1]==0 and noBase.t.cells[0].original==noBase.t.cells[0].lastPaint,
        "unresolved map dirt allows vegetation wear without arbitrary paint")
    noBase.t.months=2; noBase.t:maintenance()
    check(spot[2][1]==5,"unsupported paint never blocks vegetation recovery")
    terrain.mappings.dirt.layerName="roadDirt"
    check(not machine(true,{},terrain).t.world.dirt,"reject a hard-surface mapping")
    terrain.mappings={}
    terrain.lookup=function(_,name) assert(name=="dirt"); return 5 end
    check(machine(true,{},terrain).t.world.dirt==1,"resolve a combined layer through the ground type manager")
end

do
    local sim=machine(true,{})
    sim.env.sparse=true
    local spot=sim.plant(0,0,2,5)
    local wd=worker(sim,0,0,false)
    travel(sim,wd,4,false)
    check(spot[2][1]==0 and sim.env.writes==0,"vegetation clears before dirt painting")
    travel(sim,wd,6,false)
    check(spot.paint==255 and sim.env.lastLayer==1,"paint dirt last when inactive layers return nil")
    travel(sim,wd,10,false)
    check(spot.paint==255 and sim.t.cells[0].paint==112,"sparse readings still reach heavy dirt")
    sim.t.months=5;sim.t:maintenance()
    check(spot.paint==0 and spot[2][1]==5 and not sim.t.cells[0],"sparse weights restore cleanly")
    local incomplete=sim.plant(1,0,2,5)
    incomplete.layers={{[2]=80},{[2]=255},{[2]=255},{[2]=255}}
    local writes=sim.env.writes
    travel(sim,worker(sim,1,0,false),10,false)
    check(sim.env.writes==writes and not sim.t.cells[sim.t.id(1,0)].original,"incomplete samples cannot start painting")
end

-- Recovery commands must not erase overlapping traffic in another cell.
do
    local sim=machine(true,{})
    local t=sim.t
    local a,b=sim.plant(0,0,2,5),sim.plant(1,0,2,5)
    local wd=worker(sim,1,0,false)
    travel(sim,worker(sim,0,0,false),20,false)
    travel(sim,wd,20,false)
    t.months=3.5
    travel(sim,wd,1,false)
    t.months=4; t:maintenance()
    check(a.erases==1 and not b.erases and t.marks[t.id(1,0)],"nearby active track stays intact")
    travel(sim,worker(sim,0,0,false),6,false)
    t.months=6; t:maintenance()
    check(a.erases==2 and a.paint==0,"new dirt can recover and erase new tracks")
end

do
    local sim,guest=machine(true,{}),machine(false,{})
    local t=sim.t
    stream(sim.env); stream(guest.env)
    local function send(_,event)
        local data={}
        event:writeStream(data,client)
        guest.env.DTDFrameEvent.emptyNew():readStream(data,server)
        assert(#data==0)
    end
    sim.env.g_server.broadcastEvent=send
    local peer={getIsServer=client.getIsServer,sendEvent=send}
    local wd=worker(sim,0,0,false)
    sim.plant(0,0,2,5)
    local other=guest.plant(0,0,2,5)
    travel(sim,wd,20,false)
    t.months=4; t:maintenance()
    sim.env.DTDJoinEvent.emptyNew():run(peer); t:network(100)
    check(not other.erases and not guest.t.marks[0] and other[2][1]==0,
        "guest joining after texture recovery receives no old erase")
    travel(sim,wd,6,false)
    t.months=6; t:maintenance()
    travel(sim,wd,1,false)
    check(not other.erases and guest.t.marks[0] and guest.t.marks[0]==t.marks[0],
        "renewed traffic cancels a queued erase before broadcast")
    t.months=8; t:maintenance()
    t:network(100)
    check(other.erases==1 and not guest.t.marks[0],"idle track clears on subsequent recovery")
end

for _,missing in ipairs({true,false}) do
    local sim=machine(true,{})
    local spot=sim.plant(0,0,2,5)
    travel(sim,worker(sim,0,0,false),20,false)
    if missing then sim.env.FSDensityMapUtil.eraseTireTrack=nil
    else sim.env.FSDensityMapUtil.eraseTireTrack=function() error("unavailable") end end
    sim.t.months=4; sim.t:maintenance()
    sim.t.months=5; sim.t:maintenance()
    check(sim.t.trackWarning and spot.paint==0 and spot[2][1]==5 and not sim.t.cells[0],
        "terrain recovers if the erase function is "..(missing and "missing" or "unavailable"))
end

-- A texture replacement takes priority at every stage, including before
-- vegetation loss and after the last dirt stage. No plant is generated on
-- cleared land. Only new traffic can modify the replacement surface.
do
    local replacement={{[3]=255},{[2]=255},{[2]=255},{[3]=255}}
    for _,passes in ipairs({1,3,4,9,10,14,15,19,20,25}) do
        local sim=machine(true,{})
        local t=sim.t
        local area=sim.plant(0,0,2,5)
        local wd=worker(sim,0,0,false)
        travel(sim,wd,passes,false)
        area.layers,area.paint=clone(replacement),0
        sim.plant(0,0,2,0)
        local writes=sim.env.writes
        travel(sim,wd,1,false)
        check(t.cells[0].n==1 and t.cells[0].paint==0 and t.marks[0]==1 and #t.cells[0].patches==0
            and sim.env.writes==writes,"first crossing after repaint resets "..passes.." old passes")
        travel(sim,wd,8,false)
        check(matchesTexture(area,replacement) and sim.env.writes==writes,"no old paint before ten new passes after "..passes)
        travel(sim,wd,1,false)
        check(area.paint==255 and t.cells[0].n==10,"new dirt on cleared player paint after "..passes)
        t.months=3; t:maintenance()
        check(matchesTexture(area,replacement) and area[2][1]==0 and not t.cells[0],
            "recover to player paint without old vegetation after "..passes)
    end
    local saved={}
    local sim=machine(true,saved)
    local t=sim.t
    local edited=sim.plant(-1,0,2,5)
    local kept=sim.plant(0,0,2,5)
    travel(sim,worker(sim,-1,0,false),4,false)
    travel(sim,worker(sim,0,0,false),10,false)
    edited.layers[4]={[3]=255}
    check(t:save() and #t.order==1 and t.cells[0].n==10,"immediate save discards only the partly repainted cell")
    local reload=machine(true,saved)
    reload.t.months=3; reload.t:maintenance()
    local after=reload.land(-1,0)
    check(after.layers[4][3]==255 and not after[2] and not after.erases and reload.land(0,0)[2][1]==5,
        "reloading preserves a brush edge and restores the neighboring path")

    local idle=machine(true,{})
    local spot=idle.plant(0,0,2,5)
    travel(idle,worker(idle,0,0,false),9,false)
    spot.layers=clone(replacement)
    idle.t:maintenance()
    check(not idle.t.cells[0] and not idle.t.marks[0] and spot[2][1]==0 and idle.env.writes==0,
        "idle edit cancels vegetation recovery without a new pass")
    idle.t.months=5; idle.t:maintenance()
    check(spot[2][1]==0 and matchesTexture(spot,replacement),"old vegetation never returns over paint")

    local early=machine(true,{})
    local area=early.land(0,0)
    local wd=worker(early,0,0,false)
    travel(early,wd,9,false)
    local reader=early.env.getTerrainLayerAtWorldPos
    early.env.getTerrainLayerAtWorldPos=nil
    travel(early,wd,1,false)
    early.t:maintenance()
    check(early.t.cells[0].n==9 and early.env.writes==0,"a failed read does not discard or advance a known baseline")
    early.env.getTerrainLayerAtWorldPos=reader
    travel(early,wd,1,false)
    check(area.paint==255,"wear resumes after texture reads recover")
end

do
    local sim,visitor=machine(true,{}),machine(false,{})
    stream(sim.env); stream(visitor.env)
    local function send(_,event)
        local data={}
        event:writeStream(data,client)
        visitor.env.DTDFrameEvent.emptyNew():readStream(data,server)
        assert(#data==0)
    end
    local t=sim.t
    sim.env.g_server.broadcastEvent=send
    local spot,copy=sim.plant(0,0,2,5),visitor.plant(0,0,2,5)
    local wd=worker(sim,0,0,false)
    t.net.peers[client]={}
    travel(sim,wd,9,false)
    assert(visitor.t.marks[0])
    t:advance(6100); sim.drive(wd,16,false)
    assert(spot.paint==255 and copy.paint==0)
    local new={{[3]=255},{[3]=255},{[3]=255},{[3]=255}}
    spot.layers,copy.layers=clone(new),clone(new)
    spot.paint=0
    t:network(100)
    check(not visitor.t.marks[0] and matchesTexture(copy,new) and not t.cells[0],
        "a queued paint update cannot overwrite newer landscaping")
    travel(sim,wd,10,false)
    check(copy.paint==255 and spot.paint==255,"players can wear the replacement surface again")
    spot.layers,copy.layers=mixed(),mixed()
    t:maintenance(); t:network(100)
    check(not visitor.t.marks[0] and matchesTexture(copy,mixed()),"guest drops old tread state after idle repaint")
    travel(sim,wd,20,false)
    t.months=5; t:maintenance()
    spot.layers,copy.layers=clone(new),clone(new)
    spot.paint,copy.paint=0,0
    t:network(100)
    check(matchesTexture(copy,new) and not t.cells[0] and not visitor.t.marks[0],"delayed final recovery cannot repaint a retired location")
    travel(sim,wd,4,false)
    spot.layers=mixed()
    local newcomer=machine(false,{})
    local original=newcomer.plant(0,0,2,5)
    stream(newcomer.env)
    local peer={getIsServer=client.getIsServer,sendEvent=function(self,event)
        local data={};event:writeStream(data,self)
        newcomer.env.DTDFrameEvent.emptyNew():readStream(data,server)
    end}
    sim.env.DTDJoinEvent.emptyNew():run(peer)
    t:network(100)
    check(not newcomer.t.marks[0] and original[2][1]==5 and newcomer.env.writes==0,
        "late join cannot replay retired marks or plants over landscaping")
end

-- Exercise the vehicle renderer on both sides of the real event stream.
-- Use a warm wheel color to catch unwanted tint or RGB changes.
do
    local saved={}
    local sim,visitor=machine(true,saved),machine(false,{})
    local t=sim.t
    stream(sim.env); stream(visitor.env)
    t.net.peers[client]={}
    sim.env.g_server.broadcastEvent=function(_,event)
        local data={}
        event:writeStream(data,client)
        visitor.env.DTDFrameEvent.emptyNew():readStream(data,server)
        assert(#data==0)
    end
    local function near(x,y) return math.abs(x-y)<1e-8 end
    local function sample(wd,allowed)
        return wd.vehicle:updateTireTrackNode({wheel=wd.wheel,linkNode=wd.wheel.repr},allowed)
    end
    local function native() return .8,.5,.2,.01,7,.25,.65 end
    local function matches(wd,opacity,expectedBlend,depth)
        local r,g,b,d,m,a,blend=sample(wd,true)
        return r==.8 and g==.5 and b==.2
            and near(d,depth) and near(a,opacity) and m==7 and blend==expectedBlend
    end
    local function prepare(m)
        local wd=m.vehicle(true,.25,.25)
        wd.wheel.physics.getGroundAttributes=native
        m.env.WheelDestruction.finalize(wd)
        return wd
    end
    sim.plant(0,0,2,5); visitor.plant(0,0,2,5)
    local tractor,viewer=prepare(sim),prepare(visitor)
    -- Render before the first wheel callback and before the first server packet.
    check(matches(tractor,.25,.2,.045) and matches(viewer,.25,.2,.045)
        and not t.cells[0] and not visitor.t.marks[0] and #visitor.t.order==0,
        "first render on both peers uses terrain without simulating traffic")
    local targets={.045,.043,.040,.037,[7]=.0345,[10]=.032,[13]=.0284,[15]=.026,[18]=.0224,[20]=.020}
    local lastDepth=1
    for n=1,25 do
        travel(sim,tractor,1,true)
        local opacity,blend,depth=.25,.2,t.profile(t.neutral).depth[math.min(20,n)]
        assert(n>20 or depth<lastDepth)
        lastDepth=depth
        if targets[n] then assert(near(depth,targets[n])) end
        if n>20 then assert(near(depth,.020)) end
        assert(t.marks[0]==math.min(20,n) and visitor.t.marks[0]==t.marks[0])
        assert(sim.land(0,0)[2][1]==(n<4 and 5 or 0))
        assert(sim.land(0,0).paint==(n<10 and 0 or 255))
        check(matches(tractor,opacity,blend,depth) and matches(viewer,opacity,blend,depth),
            "host and guest use the correct color blend, opacity and depth on pass "..n)
        if n<=3 or n==5 or n==13 or n==20 then
            assert(t:save())
            local data=saved[t:historyPath()]["trails.cell(0)#data"]
            local fields={}
            for v in data:gmatch("%S+") do fields[#fields+1]=tonumber(v) end
            local oldStrength=({[5]=1,[13]=8,[20]=15})[n] or 0
            local reloaded=machine(true,saved)
            check(fields[4]==n and fields[8]==oldStrength and reloaded.t.marks[0]==n
                and matches(prepare(reloaded),opacity,blend,depth),
                "legacy strength and exact reload at pass "..n)
        end
    end
    local physics=tractor.wheel.physics
    check(physics.getGroundAttributes==native and matches(tractor,.25,.2,.020),
        "rendering leaves the wheel unchanged and never compounds tint")
    local red,_,_,d,_,a,blend=sample(tractor,false)
    check(red==.8 and d==.01 and a==.25 and blend==.65,"disabled tracks use original inputs")
    physics.contact=0
    check(matches(tractor,.25,.65,.01),"airborne wheel has no enhanced tread")
    physics.contact=1
    physics.getGroundAttributes=function() return .8,.5,.2,.09,7,.95,.65 end
    check(matches(tractor,.95,.2,.020),"depth follows compaction even when native depth is high")
    for _,alpha in ipairs({0,.01,.5,.99,1}) do
        physics.getGroundAttributes=function() return .8,.5,.2,.1,7,alpha,1 end
        check(matches(tractor,alpha,.2,.020),"native opacity passes through unchanged at "..alpha)
    end
    for _,colorBlend in ipairs({0,.1,.4,.75,1}) do
        physics.getGroundAttributes=function() return .8,.5,.2,.01,7,.25,colorBlend end
        check(matches(tractor,.25,.2,.020),"80% terrain color with native blend "..colorBlend)
    end
    physics.getGroundAttributes=native
    tractor.wheel.repr.x=.75
    sim.land(1,0).depth=0
    check(matches(tractor,.25,.65,.01),"leaving a worn path for a road restores native inputs")
    tractor.wheel.repr.x=1.25
    sim.plant(2,0,3,4).ground=2
    check(matches(tractor,.25,.65,.01),"untracked crops retain native inputs")
    tractor.wheel.repr.x=1.75
    sim.land(3,0).partial=true
    check(matches(tractor,.25,.65,.01),"mixed field boundaries retain native inputs")
    tractor.wheel.repr.x=2.25
    tractor.vehicle.spec_enterable.isControlled=false
    check(matches(tractor,.25,.65,.01),"uncontrolled vehicles do not preview wear")
    tractor.vehicle.spec_enterable.isControlled=true
    check(matches(tractor,.25,.2,.045) and not t.cells[t.id(4,0)],"preview on bare ground is read only")
    sim.land(4,0).depth=0
    t:advance(300)
    check(matches(tractor,.25,.65,.01),"preview expires after a surface change in the same cell")
    tractor.vehicle.lastSpeedReal,viewer.vehicle.lastSpeedReal=0,0
    tractor.wheel.repr.x=.25
    for month,expected in ipairs({{.25,.2,.020},{.25,.2,.026},{.25,.2,.032},{.25,.65,.01},{.25,.65,.01}}) do
        t.months=month; t:maintenance(); t:network(100)
        check(matches(tractor,table.unpack(expected)) and matches(viewer,table.unpack(expected)),
            "rendering follows recovery on both peers in month "..month)
        if month==4 then
            assert(t:save())
            local reloaded=machine(true,saved)
            local parked=prepare(reloaded)
            parked.vehicle.lastSpeedReal=0
            check(not reloaded.t.marks[0] and matches(parked,.25,.65,.01),"no tread effect on reload after track removal")
        end
    end
end

-- A first impression must also sync on late join and clear on its own.
for passes=1,3 do
    local sim,visitor=machine(true,{}),machine(false,{})
    local t=sim.t
    local original,copy=sim.plant(0,0,2,5),visitor.plant(0,0,2,5)
    stream(sim.env); stream(visitor.env)
    local function send(_,event)
        local data={}
        event:writeStream(data,client)
        visitor.env.DTDFrameEvent.emptyNew():readStream(data,server)
        assert(#data==0)
    end
    local peer={getIsServer=client.getIsServer,sendEvent=send}
    sim.env.g_server.broadcastEvent=send
    travel(sim,worker(sim,0,0,false),passes,false)
    sim.env.DTDJoinEvent.emptyNew():run(peer)
    t:network(100)
    check(visitor.t.synced and visitor.t.marks[0]==passes and #visitor.t.order==0,
        "late join receives the early pass count "..passes)
    t.months=2
    t:maintenance()
    t:network(100)
    check(not t.cells[0] and not visitor.t.marks[0] and original.erases==1 and copy.erases==1
        and original[2][1]==5 and copy[2][1]==5 and sim.env.writes==0 and visitor.env.writes==0,
        "two idle months clear early marks without changing ground or plants after pass "..passes)
end

-- Simulate an I3D scene with different XML and runtime layer order.
do
    local terrain={
        names={"darkClay01","terreRouge","prairie","terreBrune","gravel","SOL"},
        mappings={dirt={layerName="SOL"},dirt2={layerName="terreBrune"}},children={1,0},
        scene={{"prairie","0 1 0 1 2 8"},{"terreBrune","0.2 0.1 0.05 1 1 6"},
            {"darkClay01","0.4 0.3 0.2 1 1 6"},{"terreRouge","0.6 0.2 0.1 1 1 6"}}
    }
    local saved={}
    local sim,visitor=machine(true,saved,terrain),machine(false,{},terrain)
    local t=sim.t
    local function connect(m)
        stream(m.env)
        return function(_,e)
            local s={}
            e:writeStream(s,client)
            m.env.DTDFrameEvent.emptyNew():readStream(s,server)
            assert(#s==0)
        end
    end
    stream(sim.env)
    t.net.peers[client]={}
    sim.env.g_server.broadcastEvent=connect(visitor)
    local key=t.id(-1,-1)
    local original={{[3]=255},{[3]=255},{[3]=255},{[3]=255}}
    sim.land(-1,-1).layers=clone(original)
    visitor.land(-1,-1).layers=clone(original)
    local wd=worker(sim,-1,-1,false)
    local function view(m)
        local w=m.vehicle(true,-.375,-.375)
        w.vehicle.lastSpeedReal=0
        m.drive(w,16,true)
        return w
    end
    local a,b=view(sim),view(visitor)
    local function sample(w,x,z,r,g,b,blend)
        local node=w.wheel.repr
        node.x,node.z=x,z
        local cr,cg,cb,_,_,alpha,mix=w.vehicle:updateTireTrackNode({wheel=w.wheel,linkNode=node},true)
        return math.abs(cr-r)<.0005 and math.abs(cg-g)<.0005 and math.abs(cb-b)<.0005 and mix==blend and alpha==.1
    end
    local function correct(w)
        return sample(w,-.375,-.375,.15,.075,.0375,.2) and sample(w,-.125,-.125,.15,.075,.0375,.2)
    end
    a.vehicle.lastSpeedReal,b.vehicle.lastSpeedReal=.01,.01
    check(correct(a) and correct(b) and not t.cells[key] and not visitor.t.marks[key],
        "first render on painted dirt uses 75% of the selected RGB before recording wear")
    a.vehicle.lastSpeedReal,b.vehicle.lastSpeedReal=0,0
    local last=0
    for _,n in ipairs({1,2,3,4,9,10,15,20}) do
        travel(sim,wd,n-last,false)
        last=n
        check(correct(a) and correct(b),"host and guest use local wear colors on both tire samples on pass "..n)
        if n==9 then check(sim.env.writes==0,"early tire colors require no dirt stroke") end
    end
    check(t.world.colors[3][1]==.2 and t.world.colors[3][2]==.1 and t.world.colors[3][3]==.05
        and sim.land(-1,-1).layers[1][3]==255 and sim.env.writes==0,
        "tread darkening leaves the original soil palette and painted dirt intact")
    check(sim.env.sceneReads==1 and sim.env.sceneClosed and visitor.env.sceneReads==1 and visitor.env.sceneClosed,
        "host and guest each read the preview palette once")
    local late=machine(false,{})
    local peer={getIsServer=client.getIsServer,sendEvent=connect(late)}
    sim.env.DTDJoinEvent.emptyNew():run(peer); t:network(100)
    check(correct(view(late)),"late join receives the selected local tread color")
    assert(t:save())
    local loaded=machine(true,saved,terrain)
    check(correct(view(loaded)),"load derives color from the saved soil without storing extra color data")
    for month=1,4 do
        t.months=month; t:maintenance(); t:network(100)
        if month<4 then check(correct(a) and correct(b),"recovery retains soil colors at month "..month) end
    end
    check(not visitor.t.remoteColors[key] and sample(a,-.375,-.375,1,1,1,.1) and sample(b,-.375,-.375,1,1,1,.1),
        "restoration clears the tread color on both peers")
    local ground=sim.land(0,0)
    travel(sim,worker(sim,0,0,false),4,false)
    check(type(visitor.t.remoteColors[0])=="number" and sample(b,.125,.125,.45,.15,.075,.2),
        "uniform cell sends a single map dirt color")
    ground.layers[1]={[3]=255}
    t:advance(2500); t:maintenance();t:network(100)
    check(not visitor.t.remoteColors[0] and sample(b,.125,.125,1,1,1,.1),"repainting discards the cached tread color")
    local broken=clone(terrain)
    broken.scene[2][2]="invalid"
    local partial=machine(true,{},broken)
    partial.land(-1,-1).layers=clone(original)
    travel(partial,worker(partial,-1,-1,false),10,false)
    local v=view(partial)
    check(sample(v,-.375,-.375,.45,.15,.075,.2) and sample(v,-.125,-.375,.45,.15,.075,.2),
        "missing local RGB uses the same 75% multiplier on map dirt")
    local blind=machine(false,{})
    local blindPeer={getIsServer=client.getIsServer,sendEvent=connect(blind)}
    stream(partial.env)
    partial.env.DTDJoinEvent.emptyNew():run(blindPeer); partial.t:network(100)
    check(sample(view(blind),-.375,-.375,.45,.15,.075,.2),
        "host sends map fallback even when a guest cannot read the palette")
    local black=clone(terrain)
    black.scene[4][2]="0 0 0 1 1 6"
    local dark=machine(true,{},black)
    travel(dark,worker(dark,0,0,false),1,false)
    check(sample(view(dark),.125,.125,0,0,0,.2),"valid black map RGB does not trigger a fallback")
    local field=machine(true,{},terrain)
    field.plant(0,0,1,5).ground=2
    travel(field,field.vehicle(true,.125,.125),4,true)
    check(field.t.marks[0]==4 and sample(view(field),.125,.125,1,1,1,0),
        "field grass without dirt painting retains the previous terrain blend")
    broken.sceneType="float"
    local unknown=machine(true,{},broken)
    travel(unknown,worker(unknown,0,0,false),10,false)
    check(unknown.env.sceneClosed and unknown.land(0,0).paint==255 and sample(view(unknown),.125,.125,1,1,1,.2),
        "missing map RGB keeps 20% wheel tint and normal wear")
end

-- The original softness controls the entire path, including guest rendering.
do
    local function connect(sim,other)
        stream(sim.env)
        stream(other.env)
        local function send(_,event)
            local s={}
            event:writeStream(s,client)
            other.env.DTDFrameEvent.emptyNew():readStream(s,server)
            assert(#s==0)
            frames=frames+1
        end
        local peer={getIsServer=client.getIsServer,sendEvent=send}
        sim.peer=peer
        sim.env.g_server.broadcastEvent=send
        sim.env.DTDJoinEvent.emptyNew():run(peer)
        sim.t:network(100)
    end
    local function view(m)
        local w=m.vehicle(true,.25,.25)
        m.env.WheelDestruction.finalize(w)
        return function(depth,opacity,blend,base)
            w.wheel.physics.getGroundAttributes=function() return .8,.5,.2,.07,7,base or .5,.65 end
            local _,_,_,d,mat,a,b=w.vehicle:updateTireTrackNode({wheel=w.wheel,linkNode=w.wheel.repr},true)
            return math.abs(depth-d)<1e-8 and math.abs(opacity-a)<1e-8 and mat==7 and b==blend
        end
    end
    for _,row in ipairs({{0,.5,20,30,40},{200,2/3,15,23,30},{400,5/6,12,18,24},
            {591,.9925,11,16,21},{600,1,10,15,20},{800,1.25,8,12,16},{1000,1.5,7,10,14}}) do
        local s,rate,light,medium,maximum=table.unpack(row)
        local msg=" at softness "..s/1000
        local saved={}
        local sim,visitor=machine(true,saved),machine(false,{})
        local c,v=sim.plant(0,0,5,13),visitor.plant(0,0,5,13)
        c.depth,v.depth,c.material,v.material=s/1000,s/1000,1,1
        connect(sim,visitor)
        local a,b=view(sim),view(visitor)
        local alpha=.5*(1+(rate-1)*.1)
        check(a(.045*rate,alpha,.2) and b(.045*rate,alpha,.2) and not sim.t.cells[0],"first preview"..msg)
        check(a(.045*rate,0,.2,0) and b(.045*rate,math.min(1,alpha*2),.2,1),"opacity limits"..msg)
        local depths={[1]=.045,[2]=.043,[3]=.040,[4]=.037,[light]=.032,[medium]=.026,[maximum]=.020}
        for n=1,maximum+1 do
            sim.t:pass(0,0,{},false)
            sim.t:network(100)
            local stage=n>=maximum and 112 or n>=medium and 72 or n>=light and 32 or 0
            assert(c.paint==(stage>0 and 255 or 0) and v.paint==c.paint and sim.t.cells[0].paint==stage,msg.." pass "..n)
            assert(c[5][1]==(n<4 and 13 or 0) and c[5][1]==v[5][1])
            assert(visitor.t.remoteSoftness[0]==s and visitor.t.marks[0]==math.min(n,maximum))
            if depths[n] then
                check(a(depths[n]*rate,alpha,.2) and b(depths[n]*rate,alpha,.2),"host and guest pass "..n..msg)
            end
            if n==light then c.depth,v.depth=.73,.9 end
            if n==26 then
                assert(sim.t:save())
                local reload=machine(true,clone(saved))
                check(reload.t.cells[0].n==26 and reload.t.cells[0].softness==s and reload.t.marks[0]==26,
                    "save above legacy counter limit"..msg)
                for _=27,maximum do reload.t:pass(0,0,{},false) end
                check(reload.land(0,0).paint==255,"resume firm soil wear"..msg)
            end
        end
        check(sim.t:save() and sim.t.cells[0].softness==s,"preserve first surface"..msg)
        local reload,late=machine(true,saved),machine(false,{})
        late.plant(0,0,5,13)
        connect(reload,late)
        local t=reload.t
        check(t.cells[0].n==maximum+1 and late.t.remoteSoftness[0]==s
            and late.land(0,0)[5][1]==0 and view(late)(.020*rate,alpha,.2),"late join after load"..msg)
        for month,n in ipairs({medium,light,4,0}) do
            t.months=month+1
            t:maintenance()
            t:network(100)
            assert((t.cells[0] and t.cells[0].n or 0)==n)
            assert((late.t.marks[0] or 0)==(month<3 and n or 0))
            assert(late.t.remoteSoftness[0]==(month<3 and s or nil))
            assert(reload.land(0,0).paint==({255,255,0,0})[month])
            assert(late.land(0,0)[5][1]==(month==4 and 13 or 0))
        end
        check(reload.land(0,0)[5][1]==13 and late.land(0,0).erases==1,"reverse recovery"..msg)
    end
    local saved={}
    local sim=machine(true,saved)
    local c=sim.plant(0,0,5,7)
    c.depth,c.material=0,1
    for _=1,32 do sim.t:pass(0,0,{},false) end
    assert(sim.t:save())
    for key,value in pairs({softness=1001,extraPasses=26}) do
        local bad=clone(saved)
        bad["savegame1/modSettings/DynamicTerrainDegradation.xml"]["trails.cell(0)#"..key]=value
        check(machine(true,bad).t.readOnly,"reject invalid saved "..key)
    end
    c.depth,c.layers=1,nil
    sim.t:pass(0,0,{},false)
    check(sim.t.cells[0].n==1 and sim.t.cells[0].softness==1000,"repaint starts new softness history")

    local solid,remote=machine(true,{}),machine(false,{})
    local function register(m)
        local fs=m.env.g_currentMission.foliageSystem
        fs.decoFoliages={customFerns={terrainDataPlaneId=5,startChannel=0,numChannels=4}}
        m.t:update(1001)
        assert(m.t.world.byName["@customFerns"] and not m.t.world.byName["@shrubs"])
        m.env.getTerrainDataPlaneByName=function(_,name) if name=="customPetals" then return 6 end end
        fs.paintableFoliages={{layerName="customPetals",startChannel=0,numStateChannels=4},
            {layerName="alias",terrainDataPlaneId=5,startChannel=0,numChannels=4},
            {layerName="cropAlias",terrainDataPlaneId=3,startChannel=0,numChannels=4},
            {layerName="invalid",terrainDataPlaneId=9,startChannel=31,numChannels=4}}
        m.t:update(1001)
        assert(#m.t.world.deco==2 and m.t.world.byName["@customPetals"])
        fs.decoFoliages.anotherLayer={terrainDataPlaneId=7,startChannel=0,numChannels=4}
        m.t:update(1001)
        assert(#m.t.world.deco==3)
        m.plant(0,0,5,12)
        m.plant(0,0,6,7)
        m.plant(0,0,7,2)
        local original=m.env.getTerrainAttributesAtWorldPos
        m.env.getTerrainAttributesAtWorldPos=function(root,x,y,z,...)
            if x==.125 and z==.375 then return 0,0,0,0,7 end
            return original(root,x,y,z,...)
        end
    end
    register(solid)
    register(remote)
    connect(solid,remote)
    for n=1,41 do
        solid.t:pass(0,0,{},false)
        solid.t:network(100)
        for _,m in ipairs({solid,remote}) do
            local spot=m.land(0,0)
            assert(spot[5][1]==(n<4 and 12 or 0) and spot[6][1]==(n<4 and 7 or 0) and spot[7][1]==(n<4 and 2 or 0))
            assert(m.env.writes==0 and not m.t.marks[0])
        end
    end
    check(view(solid)(.07,.5,.65) and view(remote)(.07,.5,.65),"custom layers wear at a paved edge with native tracks")
    solid.t.months=2
    solid.t:maintenance()
    solid.t:network(100)
    for _,m in ipairs({solid,remote}) do
        local spot=m.land(0,0)
        check(spot[5][1]==12 and spot[6][1]==7 and spot[7][1]==2 and not spot.erases and m.env.writes==0,
            "custom layers recover without pavement changes")
    end
    solid.plant(1,0,5,8).partial=true
    solid.plant(2,0,5,8).ground=1
    solid.plant(3,0,5,8)
    solid.plant(3,0,3,6)
    for i=1,3 do
        for _=1,10 do solid.t:pass(i,0,{},false) end
        check(solid.land(i,0)[5][1]==8 and not solid.t.cells[solid.t.id(i,0)],"exclude field boundary, field or crop "..i)
    end
end

-- A pair of synthetic contact nodes exercises the actual runtime callback.
do
    local function axle(sim,left,right,j)
        local a=sim.vehicle(true,left*.5+.25,j*.5+.25)
        local b=sim.vehicle(true,right*.5+.25,j*.5+.25)
        b.vehicle=a.vehicle
        a.wheel.isLeft,b.wheel.isLeft=true,false
        a.wheel.physics.width,b.wheel.physics.width=.4,.4
        a.vehicle.spec_wheels={wheels={a.wheel,b.wheel}}
        return function(count,reverse)
            for n=1,count do
                sim.t:advance(6100)
                sim.drive(reverse and b or a,16,true)
                sim.drive(reverse and a or b,16,true)
                sim.t:network(100)
            end
        end,a,b
    end
    local function mirror(sim,m)
        stream(m.env)
        stream(sim.env)
        local function send(_,event)
            local s={}
            event:writeStream(s,client)
            m.env.DTDFrameEvent.emptyNew():readStream(s,server)
            assert(#s==0)
            frames=frames+1
        end
        local peer={getIsServer=client.getIsServer,sendEvent=send}
        sim.peer=peer
        sim.env.g_server.broadcastEvent=send
        sim.env.DTDJoinEvent.emptyNew():run(peer)
        for n=1,20 do
            sim.t:network(100)
            if not sim.t.net.peers[peer].keys then return end
        end
        error("small road snapshot did not finish")
    end
    local function pattern(sim,j,first,last,step)
        local result=""
        for i=first,last,step or 1 do
            result=result..(sim.land(i,j).paint==255 and "#" or ".")
        end
        return result
    end
    local function advanceMonths(sim,value)
        sim.t.months=value
        for i=1,math.max(5,math.ceil(#sim.t.order/8)+2) do sim.t:maintenance(); sim.t:network(100) end
    end

    -- Exercise the actual callbacks and stream for the dry, damp and wet
    -- anchors. Layer zero is a real paint layer, not a sentinel.
    do
        local terrain={names={"mud01","dirt","grass01","mud02","gravel","MUD"},
            mappings={dirt={layerName="dirt"},mud={layerName="MUD"}},children={0,3},
            scene={{"dirt","0.4 0.2 0.1"},{"mud01","0.20 0.12 0.08"},{"mud02","0.30 0.18 0.12"}}}
        local function moisture(s,value)
            s.env.g_currentMission.environment.weather={getGroundWetness=function() return value end}
            s.t:update(500)
        end
        local function layer(s,i,j,id)
            local c=s.land(i,j or 0)
            if id then c.layers={{[id]=255},{[id]=255},{[id]=255},{[id]=255}} end
            return c.layers and next(c.layers[1]) or 2
        end
        local function imprint(s,i,r,depth,blend,alpha)
            local w=s.vehicle(true,i*.5+.25,.25)
            s.env.WheelDestruction.finalize(w)
            local a,_,_,d,_,opacity,f=w.vehicle:updateTireTrackNode({wheel=w.wheel,linkNode=w.wheel.repr},true)
            return math.abs(a-r)<.0005 and math.abs(d-depth)<1e-8 and math.abs(f-blend)<1e-8
                and math.abs(opacity-(alpha or .1))<1e-8
        end
        local saved={}
        local s=machine(true,saved,terrain)
        local t=s.t
        local blind=clone(terrain)
        blind.scene=nil
        local g=machine(false,{},blind)
        mirror(s,g)
        check(t.world.mud==0 and t.world.muds[3] and not t.world.muds[4] and not t.world.soils[0],
            "combined MUD uses its first paintable member without changing the dry palette")
        moisture(s,0)
        check(imprint(s,0,.3,.045,.20),"dry first pass uses the previous tint, opacity and depth")
        moisture(s,.5)
        check(imprint(s,0,.22,.045*1.15,.30) and g.t.moisture==500,"damp preview and host wetness broadcast")
        moisture(s,.75)
        check(imprint(s,0,.3*.475,.045*1.25,.35),"smooth interpolation of depth, palette and tint")
        moisture(s,1)
        check(imprint(s,0,.08,.045*1.35,.40) and #t.order==0,"wet preview darkens without writing wear")
        local a=s.plant(-2,0,2,6)
        local run=axle(s,-2,2,0)
        run(3)
        check(a[2][1]==6 and layer(s,-2)==2,"no early wet vegetation removal")
        run(1)
        check(a[2][1]==0 and t.cells[t.id(-2,0)].n==4,"wet vegetation still needs four visits")
        run(3)
        check(layer(s,-2)==2,"seven wet passes leave the original grass material")
        run(1)
        local c=t.cells[t.id(-2,0)]
        check(c.n==8 and c.bonus==2400 and c.paint==t.light and c.mud==0 and c.soil==1
            and layer(s,-2)==0 and layer(g,-2)==0 and layer(g,0)==2,"wet light lines and host-selected mud")
        check(imprint(s,-2,.08,.032*1.35,.4) and imprint(g,-2,.08,.032*1.35,.4),
            "guest without local RGB receives wet tread color, depth and opacity")
        run(4)
        check(layer(s,0)==0 and layer(g,0)==0 and layer(s,3)==2 and c.paint==t.medium,"wet medium fills the center")
        run(4)
        check(layer(s,3)==0 and layer(g,3)==0 and c.paint==t.heavy and #t.muddy==7,"wet heavy adds both shoulders")
        local late=machine(false,{},blind)
        mirror(s,late)
        check(late.t.synced and late.t.moisture==1000 and layer(late,-3)==0
            and imprint(late,-2,.08,.020*1.35,.4),"late guest receives wet terrain and raw colors")
        local file="savegame1/modSettings/DynamicTerrainDegradation.xml"
        check(t:save() and saved[file]["trails#format"]==9,"write weather-aware history")
        local re=machine(true,saved,terrain)
        local rec=re.t.cells[t.id(-2,0)]
        check(re.t.active and #re.t.muddy==7 and rec.bonus==4800 and rec.mud==0 and rec.soil==1
            and re.t.marks[t.id(-2,0)]==20 and rec.original=="2:255","reload preserves wet wear, mud and dry target")
        moisture(re,0/0)
        check(#re.t.muddy==7 and re.t.moisture==0,"invalid weather cannot dry saved mud")
        moisture(re,.36)
        check(#re.t.muddy==7,"damp ground retains mud after loading")
        moisture(re,.35)
        check(#re.t.muddy==5,"drying starts at the low threshold with two cells per update")
        for _=1,4 do re.t:update(16) end
        check(#re.t.muddy==0 and layer(re,0)==1 and layer(re,3)==1 and rec.n==16
            and rec.paint==t.heavy and rec.bonus==4800 and rec.months==1,"drying keeps wear, age, width and progress")
        advanceMonths(re,2)
        check(rec.paint==t.medium and not rec.bonus and layer(re,3)==2,"month two removes the dry shoulders and resets extra progress")
        advanceMonths(re,4)
        check(layer(re,-2)==2 and layer(re,0)==2 and not re.t.marks[t.id(-2,0)],"original grass and tread removal at month four")
        advanceMonths(re,5)
        check(#re.t.order==0,"wet wear history retires at month five")

        layer(s,0,0,4)
        layer(late,0,0,4)
        moisture(s,0)
        for _=1,8 do t:update(100) end
        check(#t.muddy==0 and layer(s,0)==4 and not t.cells[0] and layer(late,0)==4,
            "drying cannot paint over player landscaping")
        check(layer(late,2)==1 and imprint(late,-2,.3,.02,.2) and late.t.moisture==0,
            "live drying restores host dirt and the guest dry tint without a new pass")
        moisture(s,.65)
        check(layer(s,-2)==1 and #t.muddy==0,"weather alone cannot paint a road")
        run(1)
        check(layer(s,-2)==0 and layer(s,3)==0 and c.paint==t.heavy,"wet traffic converts an established road at the same stage")
        advanceMonths(s,2)
        check(c.mud==0 and layer(s,-2)==0 and layer(s,3)==2,"wet recovery keeps active mud and restores the shoulders")
        advanceMonths(s,5)
        check(#t.muddy==0 and #t.order==0 and not next(late.t.remoteMud),"recovery retires all wet cells and guest mud colors")

        local mixed=machine(true,{},terrain)
        moisture(mixed,.5)
        local tractor=worker(mixed,0,0,false)
        travel(mixed,tractor,9,false)
        check(layer(mixed,0)==1 and mixed.t.cells[0].bonus==1350,"damp traffic can reach dirt earlier without painting mud")
        moisture(mixed,.649)
        travel(mixed,tractor,1,false)
        check(layer(mixed,0)==1,"no mud below the wet threshold")
        moisture(mixed,.65)
        travel(mixed,tractor,1,false)
        check(layer(mixed,0)==0,"existing light dirt converts at the wet threshold")
        local archive={}
        local prior=machine(true,archive,terrain)
        travel(prior,worker(prior,0,0,false),10,false)
        prior.t:save()
        archive[file]["trails#format"]=8
        local upgrade=machine(true,archive,terrain)
        check(upgrade.t.active and upgrade.t.cells[0].paint==t.light and #upgrade.t.muddy==0
            and upgrade.env.writes==0,"format 8 dry paths load without repainting")
        local invalid=clone(saved)
        invalid[file]["trails.cell(0)#mud"]=4
        check(not machine(true,invalid,terrain).t.active,"reject a saved mud ID that points to gravel")

        local plain=machine(true,{})
        moisture(plain,1)
        travel(plain,worker(plain,0,0,false),8,false)
        check(not plain.t.world.mud and layer(plain,0)==1 and #plain.t.muddy==0,"no map mud falls back to the selected dirt")
        check(imprint(plain,0,.40/.75,.032*1.35,.4),"missing RGB uses wet scaling on the original wheel color")
        local onlyMud=clone(terrain)
        onlyMud.scene={{"mud01","0.20 0.12 0.08"}}
        local native=machine(true,{},onlyMud)
        moisture(native,.75)
        check(imprint(native,0,.475*(.5/.75+.1),.045*1.25,.35),
            "a map with mud RGB alone interpolates the wheel tint")
        local noMud=clone(terrain)
        noMud.names={"mudTracks01","dirt","grass01","asphalt","gravel","MUD"}
        check(not machine(true,{},noMud).t.world.mud,"ignore track and hard surface members of MUD")
        local custom=clone(terrain)
        custom.names={"valley01","dirt","grass01","valley02","gravel","VALLEY"}
        custom.mappings={animalMud={layerName="VALLEY"}}
        check(machine(true,{},custom).t.world.mud==0,"honor an explicit animal mud mapping with custom names")

        local many=machine(true,{},terrain)
        moisture(many,1)
        for i=1,100 do
            for n=1,8 do many.t:pass(i,0,{},false) end
        end
        check(#many.t.muddy==100,"drying index contains only muddy positions")
        local reads=0
        local get=many.env.getTerrainLayerAtWorldPos
        many.env.getTerrainLayerAtWorldPos=function(...)
            reads=reads+1
            return get(...)
        end
        many.env.blockWrites=true
        moisture(many,0)
        check(#many.t.muddy==100 and many.t.muddy[1].retryPaint,"failed dry brush retains the mud and schedules a retry")
        many.env.blockWrites=false
        local peak=0
        for _=1,49 do
            reads=0
            many.t:update(16)
            peak=math.max(peak,reads)
        end
        check(#many.t.muddy==2 and peak<=24,"work stays bounded while unrelated wet positions dry")
        many.t:update(5000)
        check(#many.t.muddy==0 and #many.t.order==100,"retry finishes drying without losing wear")
        local race=machine(false,{},terrain)
        stream(race.env)
        local data={}
        local notice=s.env.DTDFrameEvent.emptyNew()
        notice.weatherOnly=true
        notice:writeStream(data,client)
        race.env.DTDFrameEvent.emptyNew():readStream(data,server)
        check(not race.t.synced and race.t.moisture==s.t.moisture,"a weather broadcast cannot acknowledge a pending join")
        local forged=s.env.DTDFrameEvent.emptyNew()
        forged.moisture=0
        forged:run(client)
        check(s.t.moisture==650,"a guest cannot change host weather")
        local mixedSave={}
        local over=machine(true,mixedSave,terrain)
        moisture(over,1)
        travel(over,worker(over,0,0,false),3,false)
        over.t:save()
        local again=machine(true,mixedSave,terrain)
        moisture(again,.5)
        travel(again,worker(again,0,0,false),5,false)
        check(again.t.cells[0].bonus==1650 and layer(again,0)==2,"fractional wet progress survives a save and a change of weather")
        moisture(again,0)
        travel(again,worker(again,0,0,false),1,false)
        check(layer(again,0)==1 and again.t.cells[0].n==9,"dry traffic keeps accrued wear without creating fresh mud")
        local localMud=machine(true,{},terrain)
        layer(localMud,0,0,3)
        moisture(localMud,1)
        travel(localMud,worker(localMud,0,0,false),8,false)
        check(layer(localMud,0)==3 and localMud.t.cells[0].mud==3 and imprint(localMud,0,.12,.032*1.35,.4),
            "original local mud takes priority for both material and tint")
        moisture(localMud,0)
        advanceMonths(localMud,5)
        check(layer(localMud,0)==3 and #localMud.t.muddy==0,"natural mud returns after full recovery")
        local shared=clone(terrain)
        shared.span=2
        local pair=machine(true,{},shared)
        moisture(pair,1)
        travel(pair,worker(pair,0,0,false),8,false)
        travel(pair,worker(pair,-1,0,false),1,false)
        local adjacent=pair.t.cells[t.id(-1,0)]
        check(adjacent.mud==0 and adjacent.original=="2:255" and #pair.t.muddy==2,"shared wet vertex preserves original soil")
        moisture(pair,0)
        check(not adjacent.mud and #pair.t.muddy==0 and layer(pair,0)==1 and adjacent.lastPaint=="1:255",
            "dry one shared vertex once and update all claimants")
        advanceMonths(pair,5)
        check(layer(pair,0)==2 and #pair.t.order==0,"restore shared vertex after drying")
        local neighbor=machine(true,{},shared)
        moisture(neighbor,0)
        travel(neighbor,worker(neighbor,0,0,false),10,false)
        moisture(neighbor,1)
        travel(neighbor,worker(neighbor,-1,0,false),1,false)
        check(layer(neighbor,0)==0 and #neighbor.t.muddy==2,"a different wheel band can wet a shared dirt position")
        local field=machine(true,{},terrain)
        field.plant(0,0,3,5).ground=2
        moisture(field,1)
        travel(field,worker(field,0,0,false),20,true)
        check(field.land(0,0)[3][1]==5 and #field.t.order==0,"wet weather preserves AI crop protection")
        field.plant(2,0,1,5).ground=8
        travel(field,field.vehicle(true,1.25,.25),4,true)
        check(not field.t.cells[t.id(2,0)].bonus and imprint(field,2,1,.037,0)
            and field.env.writes==0,"planted grass retains dry field rules in wet weather")
    end

    -- Road plants have a stable rank on the foliage grid. The paint grid
    -- can be coarser. Check every pass, in both callback orders, across zero.
    do
        local function row(s,j)
            for i=-5,5 do s.plant(i,j,1,5) end
        end
        local function verify(s,j,span,n,first,heavy)
            local center=n>=first and .5+.5*(n-first)/(heavy-first) or 0
            local shoulder=n>=heavy and center-.5 or 0
            for i=-5,5 do
                local d=math.abs(i)
                local removed=d==2 and n>=4 or d<2 and T.plantRank(i,j)<center
                    or d>2 and d<=2+span and T.plantRank(i,j)<shoulder
                assert(s.land(i,j)[1][1]==(removed and 0 or 5),
                    "pass "..n.." span "..span.." at "..i..","..j)
            end
        end
        for _,r in ipairs({{0,30,40,50},{200,23,30,37},{400,18,24,30},{600,15,20,25},
                {800,12,16,20},{1000,10,14,18}}) do
            local softness,medium,heavy,full=table.unpack(r)
            for span=1,2 do
                local data={}
                local map={span=span}
                local s,g=machine(true,data,map),machine(false,{},map)
                local j=-2
                row(s,j); row(g,j)
                for _,i in ipairs({-2,2}) do
                    local c=s.land(i,j)
                    c.material,c.depth=1,softness/1000
                end
                mirror(s,g)
                local pass=axle(s,-2,2,j)
                for n=1,full do
                    pass(1,n%2==0)
                    verify(s,j,span,n,medium,heavy)
                    verify(g,j,span,n,medium,heavy)
                end
                check(true,"progressive center and shoulder changes on both peers, span "..span.." softness "..softness)
                local writes=s.env.writes
                local sent=frames
                pass(3)
                check(s.env.writes==writes and sent==frames,"full wear adds no paint or network changes")
                assert(s.t:save())
                local re,guest=machine(true,data,map),machine(false,{},map)
                -- FS25 saves vegetation separately. Copy the live layer.
                row(guest,j)
                for i=-5,5 do re.plant(i,j,1,s.land(i,j)[1][1]) end
                mirror(re,guest)
                local key=re.t.id(-2,j)
                check(re.t.cells[key].n==math.min(50,full+3) and guest.t.marks[key]==heavy,
                    "extra wear survives reload with capped treads")
                for month,n in ipairs({full,medium,4,4,0}) do
                    advanceMonths(re,month)
                    for _,peer in ipairs({re,guest}) do verify(peer,j,span,n,medium,heavy) end
                end
                check(#re.t.order==0 and #guest.env.erased==2,"plant and paint deadlines recover after reload and join")
            end
        end
        -- Check distribution independently of any specific cell or pass.
        for percent=50,90,10 do
            local cleared=0
            for i=-50,49 do
                for j=-50,49 do
                    local rank=T.plantRank(i,j)
                    assert(rank>=0 and rank<1)
                    if rank<percent/100 then cleared=cleared+1 end
                end
            end
            check(math.abs(cleared-100*percent)<200,"target "..percent.."% across 10,000 cells")
        end
        local deco=machine(true,{})
        deco.plant(0,0,5,13); deco.plant(0,1,5,13)
        axle(deco,-2,2,0)(25)
        check(deco.land(0,0)[5][1]==0 and deco.land(0,1)[5][1]==13,"indirect bush damage stops at the selected cell")
        advanceMonths(deco,5)
        check(deco.land(0,0)[5][1]==13 and #deco.t.order==0,"time skip restores an indirect bush")
        local mixed=machine(true,{})
        row(mixed,-2)
        mixed.land(-2,-2).depth=.4
        local go=axle(mixed,-2,2,-2)
        for n=1,30 do
            go(1)
            verify(mixed,-2,1,n,18,24)
        end
        check(true,"slower tire controls both vegetation thresholds")
        local edited=machine(true,{})
        row(edited,0)
        axle(edited,-2,2,0)(25)
        local c=edited.land(0,0)
        c.layers={{[3]=255},{[3]=255},{[3]=255},{[3]=255}}
        advanceMonths(edited,5)
        check(c[1][1]==0 and c.layers[1][3]==255,"landscaping cancels indirect plant recovery")
        local partial={}
        local route=machine(true,partial)
        row(route,-2)
        axle(route,-2,2,-2)(22)
        verify(route,-2,1,22,15,20)
        assert(route.t:save())
        local nextTrip=machine(true,partial)
        for i=-5,5 do nextTrip.plant(i,-2,1,route.land(i,-2)[1][1]) end
        local finish=axle(nextTrip,-2,2,-2)
        for n=23,25 do
            finish(1,true)
            verify(nextTrip,-2,1,n,15,20)
        end
        check(true,"partially cleared shoulders continue in the same order after reload")
        local prior={}
        local old=machine(true,prior)
        axle(old,-2,2,0)(19)
        assert(old.t:save())
        local xml=prior[old.t:historyPath()]
        xml["trails#format"]=7
        local upgraded=machine(true,prior)
        upgraded.plant(0,0,2,6)
        assert(upgraded.t.active and upgraded.t.cells[0].cover==2 and upgraded.env.writes==0)
        axle(upgraded,-2,2,0)(1)
        check(upgraded.land(0,0)[2][1]==0,"format 7 road begins clearing after a qualifying crossing")
        assert(upgraded.t:save())
        prior[old.t:historyPath()]["trails.cell("..(upgraded.t.cells[0].slot-1)..")#plantsUntil"]="bad"
        check(machine(true,prior).t.readOnly,"reject invalid plant deadline")
    end

    local saved={}
    local sim,m=machine(true,saved),machine(false,{})
    for i=-4,4 do sim.plant(i,0,2,6); m.plant(i,0,2,6) end
    mirror(sim,m)
    local drive= axle(sim,-2,2,0)
    local function roadIs(test,expected)
        local actual=pattern(test,0,-4,4)
        assert(actual==expected,actual.." expected "..expected)
        return true
    end
    for _,row in ipairs({{9,"........."},{1,"..#...#.."},{5,"..#####.."},{5,".#######."}}) do
        drive(row[1],row[2]=="..#####..")
        check(roadIs(sim,row[2]) and roadIs(m,row[2]),"binary paired tire pattern "..row[2])
    end
    for i=-3,3 do
        local direct=math.abs(i)==2
        local k=sim.t.id(i,0)
        local removed=math.abs(i)<3 or sim.t.plantRank(i,0)<.5
        check(sim.land(i,0)[2][1]==(removed and 0 or 6) and m.land(i,0)[2][1]==sim.land(i,0)[2][1]
            and sim.t.cells[k].n==(direct and 20 or 0) and m.t.marks[k]==(direct and 20 or nil),
            "progressive vegetation clearing adds no tire marks or passes at "..i)
    end
    assert(sim.t:save())
    local reload,late=machine(true,saved),machine(false,{})
    late.plant(-2,0,2,6);late.plant(2,0,2,6)
    mirror(reload,late)
    check(roadIs(late,".#######.") and not late.t.marks[0] and not reload.t.marks[0],"join snapshot includes texture-only cells")
    for month,expected in ipairs({".#######.","..#####..","..#...#..",".........","........."}) do
        advanceMonths(reload,month)
        check(roadIs(reload,expected) and roadIs(late,expected),"reverse road width after reload, month "..month)
    end
    check(#reload.t.order==0 and #late.env.erased==2 and late.land(-2,0)[2][1]==6,"complete recovery retires width records")
    do
        local store={}
        local farm=machine(true,store)
        local drive=axle(farm,-2,2,0)
        drive(20)
        local rut=farm.t.cells[farm.t.id(-2,0)]
        for month=1,12 do
            advanceMonths(farm,month)
            assert(rut.n==19+month and rut.paint==T.heavy and roadIs(farm,".#######."))
            drive(1)
            assert(farm.t:dueStage(rut).paint==T.heavy)
        end
        check(rut.n==32 and #farm.env.erased==0,"monthly traffic keeps heavy wear and the entire road width for a year")
        advanceMonths(farm,12.75)
        assert(farm.t:save())
        local resumed=machine(true,store)
        advanceMonths(resumed,13.99)
        check(roadIs(resumed,".#######."),"a save in the delay preserves the remaining time")
        advanceMonths(resumed,14)
        check(roadIs(resumed,"..#####.."),"the first stage changes exactly two months after the last pass")
        advanceMonths(resumed,15)
        check(roadIs(resumed,"..#...#.."),"the delay applies only once per period without traffic")
    end
    local wide=machine(true,{})
    axle(wide,-5,5,0)(20)
    check(pattern(wide,0,-6,6)==".#.........#.","wide implements do not paint a corridor")
    local blocked=machine(true,{})
    blocked.plant(0,0,3,7).ground=2
    blocked.plant(-1,0,1,6)
    axle(blocked,-2,2,0)(25)
    check(blocked.land(-1,0)[1][1]==6,"blocked center leaves eligible plants intact")
    check(roadIs(blocked,"..#...#..") and blocked.land(0,0)[3][1]==7,"do not bridge a field")
    local pavement=machine(true,{})
    pavement.plant(3,0,1,5).material=7
    axle(pavement,-2,2,0)(25)
    check(pavement.land(3,0)[1][1]==5,"indirect damage stops at pavement")
    check(roadIs(pavement,".######.."),"protect pavement on one shoulder")
    local airborne=machine(true,{})
    local move,_,lifted=axle(airborne,-2,2,0)
    lifted.wheel.physics.contact=0
    move(20)
    check(roadIs(airborne,"..#......"),"one raised wheel cannot form a road")
    do
        local farm=machine(true,{})
        local drive=axle(farm,-2,2,0)
        drive(20)
        local before=farm.env.writes
        local c=farm.t.cells[0]
        farm.t.months=.25
        drive(1)
        check(c.cover==3.25 and farm.env.writes==before,"renew unchanged road without an extra paint write")
        local due=c.cover
        local old=farm.env.FSDensityMapUtil.getFieldDataAtWorldPosition
        farm.env.FSDensityMapUtil.getFieldDataAtWorldPosition=function(x,y,z)
            if x==.125 and z==.125 then return true,0,2 end
            return old(x,y,z)
        end
        farm.t.months=.5
        drive(1)
        check(c.cover==due,"renewal still checks the brush against a changed field edge")
        farm.env.FSDensityMapUtil.getFieldDataAtWorldPosition=old
        farm.plant(0,0,3,7).ground=2
        drive(1)
        check(c.cover==due and farm.land(0,0)[3][1]==7,"new crop blocks the next road renewal")
    end
    local renew=machine(true,{})
    renew.plant(0,0,1,6)
    local roll=axle(renew,-2,2,0)
    roll(15)
    advanceMonths(renew,.75)
    roll(1)
    advanceMonths(renew,1)
    check(renew.land(0,0)[1][1]==0,"traffic renews selected vegetation without a new stage")
    advanceMonths(renew,2.75)
    check(renew.land(0,0)[1][1]==6,"renewed medium center recovers after two idle months")
    local crossing=machine(true,{})
    crossing.plant(0,0,1,6)
    axle(crossing,-2,2,0)(20)
    local trace=worker(crossing,0,0,false)
    crossing.t.months=.5
    travel(crossing,trace,20,false)
    advanceMonths(crossing,3)
    check(crossing.land(0,0)[1][1]==0,"direct wear preserves the original center vegetation record")
    check(roadIs(crossing,"..#.#.#.."),"direct wear survives recovery of an older center")
    advanceMonths(crossing,5.5)
    check(roadIs(crossing,".........") and #crossing.t.order==0 and crossing.land(0,0)[1][1]==6,"overlap returns to the original surface")
    local edited=machine(true,{})
    axle(edited,-2,2,0)(20)
    local pos=edited.land(0,0)
    pos.layers,pos.paint={{[3]=255},{[3]=255},{[3]=255},{[3]=255}},0
    advanceMonths(edited,5)
    check(pos.layers[1][3]==255 and not edited.t.cells[0],"landscaping survives center recovery")
    local shared=machine(true,{},{span=2})
    local trip=axle(shared,-2,2,0)
    trip(20)
    check(pattern(shared,0,-4,4,2)=="#####","one metre texture grid covers the center and both shoulders")
    advanceMonths(shared,2)
    check(pattern(shared,0,-4,4,2)==".###.","shared shoulder vertices recover first")
    advanceMonths(shared,3)
    check(pattern(shared,0,-4,4,2)==".#.#.","shared center recovers second")
    advanceMonths(shared,5)
    check(pattern(shared,0,-4,4,2)=="....." and #shared.t.order==0,"one metre grid fully restores")
    local twin=machine(true,{},{span=2})
    travel(twin,worker(twin,0,0,false),20,false)
    twin.t.months=.5
    travel(twin,worker(twin,-1,0,false),20,false)
    advanceMonths(twin,4)
    check(twin.land(0,0).paint==255 and twin.t.cells[twin.t.id(-1,0)].original=="2:255","shared vertex preserves original across neighboring tires")
    advanceMonths(twin,5.5)
    check(twin.land(0,0).paint==0 and #twin.t.order==0,"last occupant releases shared paint")

    -- Move both contacts between frames. Exercise interpolation in both
    -- directions and shared paint vertices at negative coordinates.
    for _,span in ipairs({1,2}) do
        local road=machine(true,{},{span=span})
        local _,l,r=axle(road,-2,2,-8)
        for j=-8,8 do
            for i=-5,5 do road.plant(i,j,2,6) end
        end
        for n=1,25 do
            road.t:advance(6200)
            for j=-8,8,2 do
                local z=(n%2==0 and -j or j)*.5+.25
                l.wheel.repr.z,r.wheel.repr.z=z,z
                road.t:advance(120)
                road.drive(l,16,true)
                road.drive(r,16,true)
            end
        end
        for j=-8,8,span do
            local p=pattern(road,j,-4,4,span)
            assert(p==(span==1 and ".#######." or "#####"),j.." "..p)
        end
        check(true,"moving axle produces a continuous road at grid span "..span)
        for j=-8,8 do
            for i=-5,5 do
                assert(road.land(i,j)[2][1]==(math.abs(i)<=2+span and 0 or 6),i.." "..j)
            end
        end
        check(true,"continuous vegetation loss stays inside road at grid span "..span)
        advanceMonths(road,5)
        for j=-8,8 do
            for i=-5,5 do assert(road.land(i,j)[2][1]==6) end
        end
        for j=-8,8,span do assert(not pattern(road,j,-4,4,span):find("#")) end
        check(#road.t.order==0,"moving axle fully recovers at grid span "..span)
    end
    local curved=machine(true,{})
    local diagonal,dl,dr=axle(curved,-1,1,0)
    dl.wheel.repr.z,dr.wheel.repr.z=-.25,.75
    curved.env.localDirectionToWorld=function() return .70710678,0,.70710678 end
    diagonal(20,true)
    check(curved.land(0,0).paint==255 and curved.land(2,2).paint==255
        and curved.land(-2,-2).paint==255 and curved.land(3,3).paint==0,"diagonal axle follows vehicle orientation")
    local unequal=machine(true,{})
    unequal.land(-2,0).depth=.4
    local moveMixed=axle(unequal,-2,2,0)
    moveMixed(15)
    check(roadIs(unequal,"..#...#.."),"both tires must reach medium on different materials")
    moveMixed(5)
    check(roadIs(unequal,"..#####.."),"slower wheel controls expansion at mixed softness")
    moveMixed(4)
    check(roadIs(unequal,".#######."),"both tires reach heavy on different materials")
    local timed=machine(true,{})
    local runs=axle(timed,-2,2,0)
    runs(20)
    advanceMonths(timed,2.25)
    runs(1,true)
    advanceMonths(timed,4.1)
    check(roadIs(timed,"..#####.."),"fresh medium traffic renews the center")
    advanceMonths(timed,4.25)
    check(roadIs(timed,"..#...#.."),"renewed center expires on its own date")
    local old={}
    local legacy=machine(true,old)
    legacy.plant(0,0,2,5)
    travel(legacy,worker(legacy,0,0,false),20,false)
    assert(legacy.t:save())
    local xml=old[legacy.t:historyPath()]
    xml["trails#format"]=6
    xml["trails.cell(0)#soil"]=nil
    xml["trails.cell(0)#data"]="0 0 -1 20 0 0 0 15 1"
    local converted=machine(true,old)
    check(converted.t.cells[0].paint==112 and converted.t.cells[0].soil==1 and converted.env.writes==0,
        "migrate old full paint with a zero stage without painting on load")
    advanceMonths(converted,3)
    check(converted.land(0,0).paint==0 and (not converted.land(0,0)[2] or converted.land(0,0)[2][1]==0),"migrated dirt returns to original before grass")
    advanceMonths(converted,4)
    check(converted.land(0,0)[2][1]==5 and not converted.t.cells[0],"migrated grass recovers last")
    local terrain={names={"darkClay01","terreRouge","prairie","terreBrune","gravel","SOL"},
        mappings={dirt={layerName="SOL"},dirt2={layerName="terreBrune"}},children={1,0},
        scene={{"terreBrune","0.2 0.1 0.05 1 1 6"},{"darkClay01","0.4 0.3 0.2 1 1 6"},{"terreRouge","0.6 0.2 0.1 1 1 6"}}}
    local function layer(sim,i,id)
        local c=sim.land(i,0)
        c.layers={{[id]=255},{[id]=255},{[id]=255},{[id]=255}}
    end
    local backup={}
    local soil,guest=machine(true,backup,terrain),machine(false,{},terrain)
    mirror(soil,guest)
    local t=soil.t
    local function selected(i) return t.cells[t.id(i,0)].soil end
    layer(soil,2,3)
    local go,left,right=axle(soil,-2,2,0)
    go(20)
    check(selected(-2)==3 and selected(2)==3 and selected(0)==3,"opposite tire beats default and supplies center")
    check(soil.land(-3,0).layers[1][3]==255 and guest.land(0,0).layers[1][3]==255,"same soil on road edge and guest")
    local root=left.vehicle
    local trailer=soil.vehicle(true,51.25,.25)
    function trailer.vehicle:getRootVehicle() return root end
    travel(soil,trailer,1,false)
    check(selected(102)==3 and t.soilMemory[root].i==2,"attachment shares memory at exactly 50 metres")
    local _,_,_,depth,_,_,blend=trailer.vehicle:updateTireTrackNode({wheel=trailer.wheel,linkNode=trailer.wheel.repr},true)
    check(depth==.045 and blend==.2 and t:treadColors(t.id(102,0))==guest.t.remoteColors[t.id(102,0)],"remembered soil colors first pass on both peers")
    t:pass(103,0,root,false)
    check(selected(103)==1 and not t.soilMemory[root],"memory expires beyond 50 metres without chaining")
    t:pass(90,0,root,false)
    check(selected(90)==1,"returning to the radius does not revive an expired sample")
    layer(soil,85,0)
    t:pass(85,0,root,false)
    t:pass(83,0,root,false)
    check(selected(85)==0 and selected(83)==0,"zero is a valid remembered soil layer")
    t:pass(82,0,{},false)
    check(selected(82)==1,"second vehicle has independent memory")
    t:advance(6100)
    t:pass(-2,0,root,false)
    check(selected(-2)==3 and t.soilMemory[root].i==85,"existing road wins without adopting mod paint")
    layer(soil,80,4)
    t:pass(80,0,root,false)
    check(selected(80)==0 and t.soilMemory[root].i==85,"gravel does not refresh memory")
    assert(t:save())
    local back=machine(true,backup,terrain)
    check(back.t.cells[back.t.id(-2,0)].soil==3 and not next(back.t.soilMemory),"save soil selection but discard vehicle memory")
    local noDefault=clone(terrain)
    noDefault.mappings.dirt={layerName="missing"}
    local natural=machine(true,{},noDefault)
    layer(natural,2,3)
    axle(natural,-2,2,0)(15)
    check(not natural.t.world.dirt and natural.land(0,0).layers[1][3]==255,"natural soil works without default dirt")
end

-- Regression from the four-cell aspen. A partial hit can finish one
-- matching neighbor. Each extra removal records its own reversible patch.
do
    local saved={}
    local sim,copy=machine(true,saved),machine(false,{})
    local t=sim.t
    stream(sim.env);stream(copy.env)
    t.net.peers[client]={}
    sim.env.g_server.broadcastEvent=function(_,event)
        local s={}
        event:writeStream(s,client)
        copy.env.DTDFrameEvent.emptyNew():readStream(s,server)
        assert(#s==0)
        frames=frames+1
    end
    for _,m in ipairs({sim,copy}) do
        for _,p in ipairs({{0,0},{1,0},{2,0},{1,1},{-1,0},{0,-1}}) do m.plant(p[1],p[2],5,13) end
        m.plant(0,1,5,12)
        m.plant(-1,0,1,6)
        m.land(0,-1).ground=3
    end
    travel(sim,worker(sim,0,0,false),3,false)
    check(sim.land(1,0)[5][1]==13,"no early adjacent removal")
    travel(sim,worker(sim,0,0,false),1,false)
    for _,m in ipairs({sim,copy}) do
        check(m.land(0,0)[5][1]==0 and m.land(1,0)[5][1]==0 and m.land(-1,0)[5][1]==0,"matching cardinal neighbor removed")
        check(m.land(2,0)[5][1]==13 and m.land(1,1)[5][1]==13,"no cascade or diagonal removal")
        check(m.land(0,1)[5][1]==12 and m.land(0,-1)[5][1]==13 and m.land(-1,0)[1][1]==6,"different state, field and adjacent grass intact")
    end
    check(t.cells[t.id(1,0)].n==0 and not t.marks[t.id(1,0)] and t:save(),"adjacent damage never counts as a pass")
    local back=machine(true,saved)
    back.t.months=2
    back.t:maintenance()
    check(back.land(1,0)[5][1]==13 and not back.t.cells[t.id(1,0)],"adjacent restoration survives reload")
    t.months=2
    t:maintenance()
    t:network(100)
    check(copy.land(1,0)[5][1]==13 and not copy.t.marks[t.id(1,0)],"guest receives adjacent recovery")
    local worn=machine(true,{})
    worn.plant(0,0,5,13)
    worn.plant(1,0,5,13)
    travel(worn,worker(worn,0,0,false),20,false)
    for month=1,5 do
        worn.t.months=month
        worn.t:maintenance()
        check(worn.land(1,0)[5][1]==(month<5 and 0 or 13) and not worn.t.marks[t.id(1,0)],
            "adjacent plant follows the worn tire line through month "..month)
    end
end

-- Join work is bounded independently of map history and guest count.
do
    local function observer(s)
        local peer={getIsServer=client.getIsServer,seen={},calls=0,items=0,ack=0}
        function peer:sendEvent(event)
            if #event.items==0 then self.ack=self.ack+1; return end
            self.calls=self.calls+1
            self.items=self.items+#event.items
            assert(#event.items<=24)
            for _,v in ipairs(event.items) do
                if v.kind==1 then
                    self.first=self.first or v.i
                    assert(not self.seen[v.i],"duplicate saved tread")
                    self.seen[v.i]=v.value
                end
            end
        end
        s.env.DTDJoinEvent.emptyNew():run(peer)
        return peer
    end
    local function countReads(s)
        local read=s.env.getTerrainLayerAtWorldPos
        local n=0
        s.env.getTerrainLayerAtWorldPos=function(...)
            n=n+1
            return read(...)
        end
        return function() return n end
    end
    local function make(n)
        local s=machine(true,{})
        for i=1,n do s.t:pass(i,0,{},false) end
        return s
    end

    local s=make(1200)
    local t=s.t
    local logs={}
    s.env.print=function(line) logs[#logs+1]=line end
    local mission=s.env.g_currentMission
    mission.userManager={getUserIdByConnection=function(_,p) return p.id end}
    mission.playerSystem={getPlayerByUserId=function(_,id)
        if id then return {getPosition=function()return id*.5,0,0 end} end
    end}
    local reads=countReads(s)
    local a,b=observer(s),observer(s)
    a.id,b.id=1200,1
    s.env.DTDJoinEvent.emptyNew():run(a)
    check(reads()==0 and a.ack==1 and b.ack==1 and #t.net.peers[a].keys==0,
        "join acknowledgment does not visit stored positions or restart a duplicate request")
    t:network(16)
    t:network(16)
    check(t.net.peers[a].scan==513 and t.net.peers[b].scan==513 and not a.first and b.first==1,
        "incremental scan delays distant data while looking for nearby positions")

    -- A recovered slot is replaced by the last unscanned cell.
    t:retire(t.cells[t.id(400,0)])
    local replica=s.land(800,0)
    replica.layers[4]={[3]=255}
    local maxReads=0
    for n=1,300 do
        local old=reads()
        local sent=a.calls+b.calls
        t:network(1000/60)
        maxReads=math.max(maxReads,reads()-old)
        assert(a.calls+b.calls-sent<=1,"guests share a single snapshot budget")
        if not t.net.peers[a].keys and not t.net.peers[b].keys then break end
    end
    for _,p in ipairs({a,b}) do
        assert(p.items==1198 and not p.seen[400] and not p.seen[800])
        for i=1,1200 do if i~=400 and i~=800 then assert(p.seen[i]==1) end end
    end
    check(a.first>=944 and b.first==1 and maxReads<=100,"each guest receives nearby wear first, with bounded texture work")
    check(not t.cells[t.id(800,0)] and a.seen[1200] and b.seen[1200],
        "removal during scanning keeps the swapped position and skips subsequent landscaping")
    check(#logs==4 and logs[3]:find("Guest sync complete") and logs[4]:find("Guest sync complete"),
        "synchronization logs one start and one finish per guest")
    local old=reads()
    for _=1,400 do t:network(16) end
    check(reads()==old and #logs==4,"completed joins produce no further snapshot work")

    local fallback=make(15)
    local m=fallback.env.g_currentMission
    m.userManager,m.playerSystem=mission.userManager,mission.playerSystem
    local f=observer(fallback)
    for n=1,25 do fallback.t:network(100) end
    check(f.items==15 and not fallback.t.net.peers[f].keys,"missing player position cannot block a join")
    local drop=observer(fallback)
    drop.getIsConnected=function()return false end
    fallback.t:network(16)
    check(not fallback.t.net.peers[drop] and drop.calls==0,"disconnect releases an unfinished snapshot")

    local simple=make(64)
    local probes=countReads(simple)
    simple.t:maintenance()
    check(probes()==8,"idle maintenance checks at most two unmodified cells with four samples each")
    local before=probes()
    local p=observer(simple)
    for _=1,5 do simple.t:network(16) end
    check(p.items==64 and probes()-before==64*4,"treads use four expected-layer reads per saved position")
    local normalized=make(3)
    normalized.env.normalized=true
    local np=observer(normalized)
    normalized.t:network(16)
    check(np.items==1 and normalized.t.net.peers[np].full==1,"one full layer search per snapshot step on normalized maps")
    for _=1,4 do normalized.t:network(16) end
    check(np.items==3 and #normalized.t.order==3,"normalized layers retain all valid marks")

    local dense=machine(true,{})
    for i=1,12 do
        dense.plant(i,0,2,5)
        for _=1,10 do dense.t:pass(i,0,{},false) end
    end
    local sample=countReads(dense)
    local batch=observer(dense)
    for _=1,5 do dense.t:network(16) end
    check(batch.items==36 and sample()==48,"treads, vegetation and dirt share a current texture sample")

    local many=machine(true,{})
    many.plant(0,0,1,5)
    for _=1,4 do many.t:pass(0,0,{},false) end
    local patches=many.t.cells[0].patches
    for _=1,17 do patches[#patches+1]=clone(patches[1]) end
    local partial=observer(many)
    many.t:network(16)
    check(partial.items==9 and many.t.net.peers[partial].cell~=nil,"large plant groups split across frames")
    for _=1,3 do many.t:network(16) end
    check(partial.items==19 and partial.calls==3,"split plant groups finish without duplicate marks")
    local interrupted=observer(many)
    many.t:network(16)
    many.land(0,0).layers[1]={[3]=255}
    many.t:network(16)
    check(interrupted.items==9 and not many.t.cells[0],"a repaint cancels the remainder of a split plant group")
end

local traffic=machine(true,{})
local tracker=traffic.t
local lengths={}
traffic.env.g_server.broadcastEvent=function(_,event) table.insert(lengths,#event.items) end
tracker.net.peers[client]={}
local tractor=traffic.vehicle(true,0,0)
for i=1,1000 do
    traffic.plant(i,0,2,4)
    for pass=1,3 do tracker:pass(i,0,{},true) end
    tracker:pass(i,0,tractor.vehicle,true)
end
for _=1,math.ceil(5000/48) do
    local before=#lengths
    tracker:network(50)
    assert(#lengths<=before+1,"more than one live batch per update")
end
local received=0
for _,n in ipairs(lengths) do assert(n<=48); received=received+n end
check(received==5000 and #tracker.net.out==0,"5,000 changes batched with no dropped operations")
tracker:advance(8000)
check(next(tracker.cool[tractor.vehicle])==nil and next(tracker.expire)==nil,"stress cooldown expiry")
tracker.months=5
for _=1,250 do tracker:maintenance() end
check(#tracker.order==0 and next(tracker.cells)==nil,"incremental recovery drains 1,000 cells")
check(#traffic.env.erased==1000,"incremental recovery clears each worn square once")

-- A page can be asleep while an older cell moves into it on swap removal.
do
    local trial=machine(true,{})
    local t=trial.t
    for i=1,300 do t:pass(i,0,{},false) end
    t.months=.75
    for i=1,299 do t:pass(i,0,{},false) end
    local count,original=0,t.recover
    function t:recover(c) count=count+1; return original(self,c) end
    for _=1,40 do t:maintenance() end
    check(count==0,"no recovery calls before the first deadline")
    t.months=2
    for _=1,17 do t:maintenance() end
    t:forgetEdit(t.order[1])
    for _=1,42 do t:maintenance() end
    check(#t.order==298 and count==1 and not t.cells[t.id(300,0)],
        "a transferred deadline wakes an earlier block without extra recoveries")
    t.months=2.75
    for _=1,80 do t:maintenance() end
    check(#t.order==0 and count==299,"a time jump drains all remaining pages")
end

-- Wear Tracks. These nodes model two actual tires, including a lateral tire
-- offset and an inverted right tread. The host requires no graphics system.
do
    local file="savegame1/modSettings/DynamicTerrainDegradation.xml"
    local function rig(m,ai)
        local wheels={m.vehicle(true,-.75,0),m.vehicle(true,1.25,0)}
        local vehicle=wheels[1].vehicle
        vehicle.spec_wheels={wheels={}}
        vehicle.movingDirection=1
        vehicle.isClient=not ai
        vehicle.getIsAIActive=function() return ai end
        m.env.localDirectionToWorld=function(n,x,y,z) return x,y,z end
        for side,wd in ipairs(wheels) do
            wd.vehicle=vehicle
            local wheel=wd.wheel
            wheel.vehicle=vehicle
            vehicle.spec_wheels.wheels[side]=wheel
            wheel.effects={hasTireTracks=true,tireTrackAtlasIndex=0}
            wheel.driveNodeDirectionNode=wheel.repr
            wheel.isLeft=side==1
            wheel.physics.width=.4
            wheel.physics.radius=.6
            wheel.physics.trackAlpha=.45
            wheel.link={}
            wheel.visualWheels={{getTireNode=function() return wheel.link end,
                getIsTireInverted=function() return side==2 end}}
        end
        return function(z,shift)
            for i,w in ipairs(wheels) do
                local node=w.wheel.repr
                node.x,node.z=-.75+(i-1)*2+(shift or 0),z
                w.wheel.link.x,w.wheel.link.z=node.x+.08,z
            end
            for _,w in ipairs(wheels) do m.drive(w,16,true) end
            m.t:finishWear()
            m.t:advance(16)
        end,wheels,vehicle
    end
    local function record(m,ai,limit)
        local move,wheels,v=rig(m,ai)
        for pass=1,limit do
            m.t:advance(6100)
            for _,w in ipairs(wheels) do
                w.wheel.effects.tireTrackAtlasIndex=pass<15 and 0 or pass<20 and 1 or 2
                w.destructionNodes[1].width=pass<15 and .4 or pass<20 and .45 or .5
            end
            v.movingDirection=pass==15 and -1 or 1
            for j=0,23 do move(.1+j*.25,.08*math.sin(j*.3)) end
        end
        m.t:advance(300)
        m.t:finishWear()
    end
    local function dump(t)
        local lines={}
        for _,e in pairs(t.traces.cells) do
            local raw=t:packWear(e.i,e.j)
            if raw~="" then lines[#lines+1]=table.concat({e.i,e.j,raw},"/") end
        end
        table.sort(lines)
        return table.concat(lines,";")
    end
    local function camera(m,x)
        local system={points={},handles={},next=0,cuts=0}
        function system:createTrack(w,atlas)
            self.next=self.next+1
            self.handles[self.next]={w,atlas}
            return self.next
        end
        function system:destroyTrack(h) assert(self.handles[h]); self.handles[h]=nil end
        function system:addTrackPoint(id,x,y,z,ux,uy,uz,r,g,b,a,depth,direction,terrain,blend)
            assert(self.handles[id] and terrain and m.t.finite(y) and uy>0 and a>0 and a<=1 and depth>0)
            if not m.env.CollisionFlag then assert(y==0) end
            assert(blend>=0 and blend<=1 and math.abs(direction)==1)
            self.points[#self.points+1]={x=x,y=y,z=z,id=id,atlas=self.handles[id][2],sign=direction,alpha=a,depth=depth}
        end
        function system:cutTrack(h) assert(self.handles[h]);self.cuts=self.cuts+1 end
        local env=m.env
        local native={tireTrackSystemId=71}
        local function wrong() error("shared track budget used") end
        native.createTrack,native.destroyTrack,native.addTrackPoint,native.cutTrack=wrong,wrong,wrong,wrong
        env.g_currentMission.tireTrackSystem=native
        system.deleted,system.clears={},{}
        env.ClassIds={SHAPE=11}
        env.getRootNode=function() return 1 end
        env.loadI3DFile=function(path,physics,callbacks,verbose)
            assert(path=="data/shared/materialHolders/tireTrackMaterialHolder.i3d" and
                physics==false and callbacks==false and verbose==false)
            return 410
        end
        env.getHasClassId=function(node,id) assert(id==11);return node==411 end
        env.getNumOfChildren=function(n) return n==410 and 1 or 0 end
        env.getChildAt=function(n,i) assert(n==410 and i==0);return 411 end
        env.getNumOfUserAttributes=function(n) return n==411 and 1 or 0 end
        env.getUserAttributeByIndex=function(n,i) assert(n==411 and i==0);return 16,"atlasSize",1 end
        env.createTyreTrackSystem=function(root,shape,tracks,segments,atlas,terrain)
            assert(root==1 and shape==411 and tracks==16 and segments==16384 and atlas==16 and terrain==1)
            return 72
        end
        env.delete=function(n)
            if type(n)=="number" then
                assert((n==410 or n==72) and not system.deleted[n])
                system.deleted[n]=true
            end
        end
        for _,fn in ipairs({"createTrack","destroyTrack","addTrackPoint","cutTrack"}) do
            env[fn]=function(id,...)
                assert(id==72)
                return system[fn](system,...)
            end
        end
        env.eraseParallelogram=function(id,x,z,a,b,c,d)
            assert(id==72 and a==d and b==0 and c==0)
            system.clears[#system.clears+1]=a
        end
        local cam={x=x,z=0}
        m.env.getCamera=function()return cam end
        local function replay(to)
            cam.x=to
            for i=1,150 do
                local old=#system.points
                system.queries=0
                m.t:replayWear(50)
                system.peak=math.max(system.peak or 0,system.queries)
                assert(system.queries<=16)
                assert(not m.t.traces.failed and #system.points-old<=40)
            end
            return #system.points
        end
        return system,replay
    end
    -- Existing short timing tests start one frame before the display delay ends.
    local function warmup(m)
        for n=1,59 do m.t:replayWear(50) end
    end

    do
        local trial=machine(false,{})
        local t=trial.t
        local row="32 0 400 1 0 0 450 0 0 32 10 1 100 100 100 300"
        assert(t:readWear(0,0,row,2))
        t:replayWear(5000) -- no mission tire system yet
        local sys=camera(trial,0)
        t:replayWear(2999)
        check(not t.traces.id and not t.traces.probe and sys.next==0 and t:packWear(0,0)==row,
            "the replay delay starts with the mission tire system and leaves loaded lines intact")
        t:replayWear(1)
        check(#sys.points==2 and sys.cuts==1,"saved lines start at 3000 ms")
        trial.env.getCamera().x=200
        t:replayWear(210)
        trial.env.getCamera().x=0
        t:replayWear(210)
        check(#sys.points==4,"camera return does not repeat the startup delay")
        t:deleteMap()
        t:loadMap()
        t:update(1)
        assert(t:readWear(0,0,row,2))
        t:replayWear(2900)
        check(not t.traces.probe and #sys.points==4,"a second map gets its own replay delay")
    end
    local function wire(src,dest)
        stream(src.env);stream(dest.env)
        local c={getIsServer=client.getIsServer}
        function c:sendEvent(event)
            local s={}
            event:writeStream(s,self)
            dest.env.DTDFrameEvent.emptyNew():readStream(s,server)
            assert(#s==0)
        end
        src.env.g_server.broadcastEvent=function(_,event)c:sendEvent(event)end
        src.env.DTDJoinEvent.emptyNew():run(c)
        return function()
            for _=1,500 do
                src.t:network(60)
                if not src.t.net.peers[c].keys and #src.t.net.out==0 then return end
            end
            error("Wear Track sync did not drain")
        end
    end

    assert(loadfile("tests/winter.lua"))(machine,record,wire,dump,check)
    assert(loadfile("tests/continuity.lua"))(machine,rig,camera,wire,dump,check)

    local function countsMatch(s,expected)
        local left,right={},{}
        for _,p in ipairs(s.points) do
            if p.z==.1 then
                local counts=p.x<0 and left or right
                counts[p.atlas]=(counts[p.atlas] or 0)+1
            end
        end
        for _,counts in ipairs({left,right}) do
            for atlas=0,2 do
                if (counts[atlas] or 0)~=expected[atlas+1] then return false end
            end
        end
        return true
    end
    -- Simulate the game losing the first marks while loading. The camera
    -- stays fixed during the refresh on both a host and a joining guest.
    do
        local saved={}
        local farm=machine(true,saved)
        record(farm,false,15)
        local signature=dump(farm.t)
        assert(farm.t:save())
        local host=machine(true,saved)
        local guest=machine(false,{})
        wire(host,guest)()
        for _,m in ipairs({host,guest}) do
            local t,env=m.t,m.env
            local sys,play=camera(m,0)
            local menu=true
            env.g_gui={getIsGuiVisible=function() return menu end}
            env.g_currentMission.isRunning=false
            local logs={}
            env.print=function(line) logs[#logs+1]=line end
            local first=play(0)
            check(first>0 and #sys.clears==0 and not t.traces.playMs,"initial replay can finish before gameplay")
            local before=sys.points
            sys.points={} -- model missing marks without leaving the area
            env.g_currentMission.isRunning=true
            check(play(0)==0 and #sys.clears==0,"a visible menu cannot consume the startup refresh")
            menu=false
            if not t.host then
                t.synced=false
                check(play(0)==0 and #sys.clears==0,"a joining guest waits for synchronization")
                t.synced=true
            end
            for n=1,99 do t:replayWear(50) end
            check(#sys.clears==0 and #sys.points==0,"no refresh before five seconds of gameplay")
            local clearsAtFirstPoint
            local add=sys.addTrackPoint
            function sys:addTrackPoint(...)
                clearsAtFirstPoint=clearsAtFirstPoint or #self.clears
                return add(self,...)
            end
            check(play(0)==first and #sys.clears==2 and clearsAtFirstPoint==2 and #env.erased==0
                and countsMatch(sys,{5,1,0}),"clear only the two private tiles before stationary replay")
            local function points(list)
                local out={}
                for _,p in ipairs(list) do
                    out[#out+1]=table.concat({p.x,p.y,p.z,p.sign,p.atlas,p.alpha,p.depth},"/")
                end
                table.sort(out)
                return table.concat(out,";")
            end
            check(points(before)==points(sys.points) and dump(t)==signature,
                "a stationary refresh preserves all tread parameters and saved geometry")
            check(play(0)==first and #sys.clears==2 and table.concat(logs):find("Refresh finished",1,true),
                "one refresh per map with a completion log")
            play(200)
            check(play(0)==2*first and play(0)==2*first and #sys.clears==4,
                "later visits replay once without a second startup refresh")
        end
        check(host.t:save() and dump(machine(true,saved).t)==signature,"saving after refresh keeps original wear data")
    end
    do
        local row="32 0 400 1 0 0 500 0 0 32 10 1 100 100 100 300"
        local function setup(x)
            local m=machine(false,{})
            m.t.synced=true
            m.env.g_currentMission.isRunning=true
            assert(m.t:readWear(0,0,row,2))
            local sys,play=camera(m,x)
            warmup(m)
            return m.t,sys,play,m.env
        end
        local t,s,play,env=setup(0)
        t:replayWear(50)
        check(#s.points==2 and math.abs(s.points[1].alpha-.65)<1e-8 and math.abs(s.points[1].depth-.032)<1e-8
            and t:packWear(0,0)==row,"saved 0.50 opacity draws at 0.65 without changing depth or stored alpha")
        env.getCamera().x=200
        t:replayWear(250)
        check(play(0)==4 and #s.clears==1,"an early exit and return cancels the old visit's refresh")
        t:deleteMap()
        t:loadMap()
        t:update(1)
        t.synced=true
        assert(t:readWear(0,0,row,2))
        check(play(0)==6 and play(0)==8 and #s.clears==2,"the next map load gets its own startup refresh")
        local distant,far,move=setup(200)
        check(move(200)==0 and move(0)==2 and move(0)==2 and #far.clears==0,
            "a distant road seen later needs no startup redraw")
        local edited,old,view=setup(0)
        edited:replayWear(50)
        assert(edited:readWear(0,0,"",2))
        check(view(0)==2 and not next(edited.traces.cells),"landscaping during startup cannot restore deleted lines")
        local capped,bright,display=setup(0)
        assert(capped:readWear(0,0,row:gsub(" 500 "," 950 "),2))
        capped.remoteSoftness[0]=1000
        check(display(0)==4 and bright.points[1].alpha==1 and bright.points[4].alpha==1,
            "opacity stays at or below one on soft soil before and after refresh")
        local firm,marks,draw=setup(0)
        firm.remoteSoftness[0]=0
        firm:setWetness(1000)
        check(draw(0)==4 and math.abs(marks.points[1].alpha-.65*.95)<1e-8,
            "wet ground retains the firm-soil opacity adjustment")
        local broken,blocked,_,context=setup(0)
        context.eraseParallelogram=function() error("test erase failure") end
        for i=1,150 do broken:replayWear(50) end
        check(#blocked.points==2 and broken.traces.failed and broken.active and broken:packWear(0,0)==row,
            "a failed private clear stops replay without duplicate lines or lost data")
    end
    -- A slow PC can still be drawing a dense tile when the refresh starts.
    do
        local trial=machine(false,{})
        local t=trial.t
        trial.env.g_currentMission.isRunning=true
        t.synced=true
        local sys,show=camera(trial,0)
        for i=0,15 do
            for j=0,23 do
                local row="32 0 400 1 0 0 500 0 0 32 10 "..(i*32+j+1).." 100 100 100 300"
                assert(t:readWear(i,j,row,2))
            end
        end
        warmup(trial)
        t:replayWear(50)
        for _=1,33 do t:replayWear(150) end
        local partial=#sys.points
        t:replayWear(150)
        check(partial>0 and partial<768 and #sys.points==partial and #sys.clears==1
            and not next(t.traces.visible),"a startup clear discards partial jobs before the next update")
        check(show(0)==partial+768 and show(0)==partial+768 and #sys.clears==1,
            "bounded replay draws all 384 lines once after a mid-tile refresh")
    end
    -- Give every crossing a unique width. Recovery must keep the newest
    -- geometry even when all wheels use the same tread pattern.
    local function crossing(m,move,pair,n,wet)
        m.t:advance(6100)
        m.t:setWetness(wet and 1000 or 0)
        for _,wheel in ipairs(pair) do wheel.destructionNodes[1].width=.30+n*.001 end
        move(.05);move(.24);move(.43);move(.48)
        m.t:advance(600)
        m.t:finishWear()
    end
    local function idle(m,months)
        m.t.months=m.t.months+months
        for _=1,50 do m.t:maintenance() end
    end
    local function sequence(t,first,last)
        for _,i in ipairs({-2,2}) do
            local e=t.traces.cells[t.id(i,0)]
            if first>last then
                if e then return false end
            else
                if not e or #e.lines~=last-first+1 then return false end
                for pos,l in ipairs(e.lines) do
                    if l.width~=300+first+pos-1 or l[#l]~=480 then return false end
                end
            end
        end
        return true
    end
    for _,case in ipairs({
        {label="wet",soft=.6,wetAfter=0,light=8,medium=12,heavy=16},
        {label="dry then wet",soft=.6,wetAfter=10,light=10,medium=14,heavy=18},
        {label="firm",soft=.2,wetAfter=100,light=15,medium=23,heavy=30},
        {label="soft",soft=1,wetAfter=100,light=7,medium=10,heavy=14}
    }) do
        local store={}
        local m=machine(true,store)
        for _,i in ipairs({-2,2}) do m.land(i,0).depth=case.soft end
        local advance,pair=rig(m,true)
        for n=1,case.heavy+3 do
            crossing(m,advance,pair,n,n>case.wetAfter)
            assert(sequence(m.t,case.light,math.min(n,case.heavy)),case.label.." crossing "..n)
        end
        check(m.t.cells[m.t.id(-2,0)].paint==m.t.heavy,case.label.." saves only actual crossings through heavy")
        if case.soft==.2 then
            local guest=machine(false,{})
            local sync=wire(m,guest)
            local write,segments=m.env.streamWriteString,0
            m.env.streamWriteString=function(s,value)
                assert(#value<=768)
                if #value==768 then segments=segments+1 end
                return write(s,value)
            end
            sync()
            check(#m.t:packWear(-2,0)>1024 and segments>=2 and dump(guest.t)==dump(m.t),
                "long track histories are split and reassembled without loss")
        end
        m.t:setWetness(0)
        idle(m,2)
        local first=case.heavy-(case.medium-case.light)
        check(sequence(m.t,first,case.heavy),case.label.." keeps the newest medium count after drying")
        assert(m.t:save())
        local re=machine(true,store)
        assert(dump(re.t)==dump(m.t))
        idle(re,1)
        check(sequence(re.t,case.heavy,case.heavy),case.label.." keeps the last real crossing after reload")
        idle(re,1)
        check(sequence(re.t,1,0),case.label.." removes the last pair at soil restoration")
    end
    do
        local m=machine(true,{})
        local move,pair=rig(m,false)
        for n=1,20 do crossing(m,move,pair,n,false) end
        idle(m,2)
        for n=21,26 do crossing(m,move,pair,n,true) end
        check(sequence(m.t,15,24),"new traffic after recovery appends four wet crossings to six dry ones")
        idle(m,2)
        check(sequence(m.t,19,24),"second recovery removes the four oldest real crossings")
        idle(m,2)
        check(sequence(m.t,1,0),"a time skip through soil restoration clears all remaining pairs")
    end
    -- A saved, still-wet farm. Tire centers cross identical points nine
    -- times. The client renderer must query each coordinate only once
    -- per tile pass, regardless of overlap.
    do
        local terrain={names={"mud01","dirt","grass01","mud02","gravel","MUD"},
            mappings={dirt={layerName="dirt"},mud={layerName="MUD"}},children={0,3}}
        local store={}
        local farm=machine(true,store,terrain)
        local advance,pair=rig(farm,false)
        for n=1,16 do crossing(farm,advance,pair,n,true) end
        assert(farm.t:save() and sequence(farm.t,8,16))
        local signature=dump(farm.t)
        local function wet()
            local m=machine(true,store,terrain)
            m.env.g_currentMission.environment.weather={getGroundWetness=function() return 1 end}
            m.t:update(500)
            assert(m.t.cells[m.t.id(-2,0)].mud==0 and dump(m.t)==signature)
            return m
        end
        local function probe(m,offset)
            local sys,show=camera(m,200)
            local p={sys=sys,show=show,calls=0,logs={},offset=offset}
            local env=m.env
            env.print=function(msg) p.logs[#p.logs+1]=msg end
            env.CollisionFlag={TERRAIN_DISPLACEMENT=4096}
            env.raycastClosest=function(x,y,z,dx,dy,dz,length,callback,obj,mask)
                p.calls=p.calls+1
                sys.queries=(sys.queries or 0)+1
                if dx~=0 or dy~=-1 or dz~=0 or y~=.5 or length~=1 or mask~=4096 then
                    p.unsafe=true
                end
                if p.mode=="error" then error("test query failure") end
                if p.mode=="miss" then return 0 end
                local hit=type(p.offset)=="function" and p.offset(x,z) or p.offset
                local node=p.mode=="empty" and 0 or 123
                local ny=p.mode=="backface" and -1 or 1
                obj[callback](obj,node,x,hit,z,y-hit,0,ny,0,0,123,true)
                return 1
            end
            return p
        end
        local function matches(sys,expected,first)
            if #sys.points<(first or 1) then return false end
            for i=first or 1,#sys.points do
                local pt=sys.points[i]
                local target=type(expected)=="function" and expected(pt.x,pt.z) or expected
                if math.abs(pt.y-target)>1e-7 then return false end
            end
            return true
        end
        local host=wet()
        local function slope(x,z) return x<0 and -.1-z*.1 or .08+z*.02 end
        local p=probe(host,slope)
        check(p.show(200)==0 and p.calls==0,"no probes for distant tire lines")
        check(p.show(0)==72 and p.calls==16 and matches(p.sys,slope) and not p.unsafe,
            "nine wet passes share eight height samples and one recheck on raised and depressed terrain")
        check(#p.sys.clears==0 and p.show(0)==72 and p.calls==16,
            "stable terrain stops sampling and adds no duplicate impressions")
        check(table.concat(p.logs,"\n"):find("offset %-0%.148 to %+0%.090 m")~=nil,
            "height diagnostics report the signed difference from the ordinary terrain")
        local guest=machine(false,{},terrain)
        local sync=wire(host,guest)
        sync()
        local remote=probe(guest,.13)
        check(remote.show(0)==72 and remote.calls==16 and matches(remote.sys,.13)
            and dump(guest.t)==signature and dump(host.t)==signature,"guest measures local height on identical host paths")
        p.show(200)
        p.offset=.02
        check(p.show(0)==144 and p.calls==32 and matches(p.sys,.02,73),
            "return to a road reads new heights without using a stale cache")
        local late=wet()
        local pending=probe(late,-.12)
        pending.mode="miss"
        late.env.getCamera=function() return {x=0,z=0} end
        warmup(late)
        for n=1,20 do late.t:replayWear(50) end
        check(#pending.sys.points==72 and pending.calls==8 and matches(pending.sys,0),
            "first replay uses normal height while the displaced surface is loading")
        pending.mode=nil
        check(pending.show(0)==144 and matches(pending.sys,-.12,73) and #pending.sys.clears==2
            and #late.env.erased==0 and pending.calls==16,"delayed collision height clears and redraws each changed private tile once")
        check(pending.show(0)==144 and pending.calls==16 and dump(late.t)==signature
            and late.t:save() and dump(wet().t)==signature,"redraw leaves the saved wet paths unchanged")
        local slight=wet()
        local tiny=probe(slight,0)
        slight.env.getCamera=function() return {x=0,z=0} end
        warmup(slight)
        for n=1,20 do slight.t:replayWear(50) end
        tiny.offset=.005
        check(tiny.show(0)==72 and #tiny.sys.clears==0 and tiny.calls==16,
            "five millimetres of collision noise causes no redraw")
        for _,mode in ipairs({"miss","empty","backface","invalid","outside","error","missingFlag","missingAPI"}) do
            local attempt=wet()
            local test=probe(attempt,mode=="invalid" and 0/0 or mode=="outside" and .8 or .05)
            test.mode=mode
            if mode=="missingFlag" then attempt.env.CollisionFlag={} end
            if mode=="missingAPI" then attempt.env.raycastClosest=nil end
            local expected=(mode=="missingFlag" or mode=="missingAPI") and 0 or mode=="error" and 1 or 16
            check(test.show(0)==72 and matches(test.sys,0) and test.calls==expected and not test.unsafe
                and not attempt.t.traces.failed and dump(attempt.t)==signature,
                "safe terrain fallback for displacement query "..mode)
        end

        local edited=wet()
        local removed=probe(edited,.05)
        edited.env.getCamera=function() return {x=0,z=0} end
        warmup(edited)
        for n=1,20 do edited.t:replayWear(50) end
        edited.t:forgetEdit(edited.t.cells[edited.t.id(2,0)])
        removed.offset=-.04
        check(removed.show(0)==108 and not edited.t.traces.cells[edited.t.id(2,0)]
            and removed.calls==12 and matches(removed.sys,-.04,73),
            "an edit before the height recheck cannot restore deleted treads")
        local empty=wet()
        local away=probe(empty,-.05)
        local cam=empty.env.getCamera()
        cam.x=0
        warmup(empty)
        for n=1,20 do empty.t:replayWear(50) end
        check(away.show(200)==72 and away.calls==8 and not next(empty.t.traces.visible),
            "leaving during the delay cancels the pending height check")
        local busy=machine(true,{})
        record(busy,false,20)
        local wide=probe(busy,slope)
        local function inRange(x,z)
            local y=slope(x,z)
            return math.abs(y)<=.5 and y or 0
        end
        check(wide.show(0)>0 and wide.sys.peak==16 and matches(wide.sys,inRange)
            and countsMatch(wide.sys,{5,5,1}) and not wide.unsafe and #wide.sys.clears==0,
            "a busy road limits raycasts and preserves every tire line across updates")
    end
    do
        local trial=machine(false,{})
        local t=trial.t
        local sys,show=camera(trial,0)
        local function path(id)
            return "32 0 400 1 0 0 450 0 0 32 10 "..id.." 100 100 100 300"
        end
        for i=0,15 do
            for j=0,23 do assert(t:readWear(i,j,path(i*32+j+1),2)) end
        end
        warmup(trial)
        t:replayWear(50)
        local v=t.traces.visible[0]
        check(v and v.build and #v.jobs<=256 and #sys.points==0,"large tile yields during preparation")
        assert(t:readWear(0,0,"",2))
        assert(t:readWear(1,1,path(34).."|"..path(600),2))
        check(show(0)==768 and sys.cuts==384,"edit and append during preparation preserve every surviving line once")
        assert(t:readWear(1,1,path(34).."|"..path(600).."|"..path(601),2))
        check(show(0)==770 and show(0)==770,"new line on a settled tile draws once")
        show(200)
        sys.points={}
        check(show(0)==770,"camera return draws the updated tile")
    end
    do
        local trial=machine(false,{})
        local t=trial.t
        local sys,show=camera(trial,0)
        local a="32 0 400 1 0 0 450 0 0 32 10 1 "
        assert(t:readWear(0,0,a.."100 100 600 100",2))
        assert(t:readWear(1,0,a.."100 100 -400 100",2))
        check(show(0)==3 and sys.cuts==1,"closed loop without a start draws exactly once")
    end
    do
        local data={}
        local trial=machine(true,data)
        for i=1,20 do trial.t:pass(i,0,{},false) end
        assert(trial.t:save())
        local t=machine(true,{}).t
        local valid,calls=t.validTexture,0
        function t:validTexture(text)
            calls=calls+1
            return valid(self,text)
        end
        local xml=data[file]
        check(t:readData(xml) and #t.order==20 and calls==1,"validate repeated texture text once per import")
        xml["trails.cell(19)#lastPaint"]="99999:255"
        local fresh=machine(true,{}).t
        check(not fresh:readData(xml),"reject an invalid texture after repeated valid ones")
    end
    do
        local host,guest=machine(true,{}),machine(false,{})
        local move,pair=rig(host,false)
        local h,g=host.t,guest.t
        stream(host.env);stream(guest.env)
        local peer={getIsServer=client.getIsServer}
        local srv={getIsServer=server.getIsServer}
        local requests,full,appends=0,0,0
        local drop,duplicate=false,false
        local function deliver(event)
            local s={}
            event:writeStream(s,peer)
            guest.env.DTDFrameEvent.emptyNew():readStream(s,srv)
            assert(#s==0)
        end
        function peer:sendEvent(event) deliver(event) end
        function srv:sendEvent(event)
            local s={}
            event:writeStream(s,srv)
            host.env.DTDWearRequestEvent.emptyNew():readStream(s,peer)
            requests=requests+1
            assert(#s==0)
        end
        guest.env.g_client={getServerConnection=function()return srv end}
        host.env.g_server.broadcastEvent=function(_,event)
            local delta=false
            for _,v in ipairs(event.items)do
                if v.base then
                    delta=true
                    appends=appends+1
                    assert(not v.tracks:find("|",1,true))
                elseif v.tracks then full=full+1 end
            end
            if delta and drop then return end
            deliver(event)
            if duplicate and delta then deliver(event) end
        end
        host.env.DTDJoinEvent.emptyNew():run(peer)
        local function drain()
            repeat h:network(60) until #h.net.out==0 and not h.net.peers[peer].keys
        end
        drain()
        for n=1,10 do crossing(host,move,pair,n,false);drain() end
        check(full==2 and appends==0 and dump(h)==dump(g),"first live crossing uses a complete record")
        duplicate=true
        crossing(host,move,pair,11,false);drain()
        check(appends==2 and dump(h)==dump(g) and not g.net.repairs,"duplicate append is idempotent")
        duplicate,drop=false,true
        crossing(host,move,pair,12,false);drain()
        drop=false
        crossing(host,move,pair,13,false);drain()
        check(dump(h)~=dump(g) and g.net.repairs and next(g.net.repairs),"missing revision queues a correction")
        for i=1,3 do g:network(60);g:network(60);h:network(60) end
        check(requests==2 and dump(h)==dump(g),"request only the two missing cells with one request outstanding")
        local late=machine(false,{})
        local join=wire(host,late)
        local broadcast=host.env.g_server.broadcastEvent
        host.env.g_server.broadcastEvent=function(s,event) deliver(event);broadcast(s,event) end
        crossing(host,move,pair,14,false);join()
        check(dump(h)==dump(g) and dump(h)==dump(late.t),"snapshot during live traffic matches both guests")
        for n=15,20 do crossing(host,move,pair,n,false);join() end
        idle(host,2);join()
        check(dump(h)==dump(g) and dump(h)==dump(late.t) and sequence(g,15,20),
            "full recovery correction preserves the newest rows on both guests")
        local o=host.land(-2,0)
        o.layers={{[3]=255},{[3]=255},{[3]=255},{[3]=255}}
        h:checkEdit(h.cells[h.id(-2,0)]);join()
        check(not g.traces.cells[g.id(-2,0)] and dump(h)==dump(g) and dump(h)==dump(late.t),
            "landscaping clears the same saved tire lines on both guests")
    end
    local recorded={{1,0,0},{5,1,0},{5,5,1}}
    local recovered={{0,5,1},{0,0,1},{0,0,0}}
    for level,threshold in ipairs({10,15,20}) do
        local trial=machine(true,{})
        record(trial,false,threshold)
        local private,show=camera(trial,0)
        local marks=show(0)
        check(marks>0 and countsMatch(private,recorded[level]) and show(0)==marks,
            "independent replay of "..(threshold-9).." original tire pairs without repeated darkening")
        if level==3 then
            for month=1,3 do
                private.points={}
                trial.t.months=month+1
                for _=1,50 do trial.t:maintenance() end
                show(0)
                check(countsMatch(private,recovered[month]) and #private.clears>0 and
                    (month==3 or #trial.env.erased==0),"private recovery to "..(({6,1,0})[month]).." newest pairs")
            end
        end
        trial.t:deleteMap()
        check(private.deleted[72] and private.deleted[410] and not private.deleted[71],
            "only private tracks and private material released")
    end
    do
        local trial=machine(true,{})
        record(trial,true,20)
        local private,show=camera(trial,0)
        warmup(trial)
        for n=1,8 do trial.t:replayWear(50) end
        local partial=#private.points
        show(200)
        private.points={}
        show(0)
        check(partial>0 and partial<#private.points and countsMatch(private,recorded[3]),
            "camera exit during replay clears the partial stack before returning")
        local start=#private.points
        local t=trial.t
        for _,entry in pairs(t.traces.cells) do
            local raw=t:packWear(entry.i,entry.j)
            assert(t:readWear(entry.i,entry.j,raw))
        end
        check(show(0)==start,"repeat snapshot adds no extra copies")
    end
    for _,failure in ipairs({"missing","shared","holder","disabled"}) do
        local trial=machine(true,{})
        record(trial,false,10)
        local private=camera(trial,0)
        if failure=="missing" then trial.env.createTyreTrackSystem=nil
        elseif failure=="shared" then trial.env.createTyreTrackSystem=function() return 71 end
        elseif failure=="holder" then trial.env.loadI3DFile=function() return 0 end
        else trial.env.getTyreTracksSegmentsCoeff=function() return 0 end end
        warmup(trial)
        trial.t:replayWear(50)
        check((failure=="disabled" or trial.t.traces.failed) and #private.points==0 and
            not private.deleted[71] and trial.t:save(),"no shared fallback when renderer is "..failure)
    end
    local saved={}
    local m=machine(true,saved)
    local watcher=machine(false,{})
    local drain=wire(m,watcher)
    local system,replay=camera(m,0)
    replay(0)
    record(m,false,21)
    local t=m.t
    local e=t.traces.cells[t.id(-2,1)]
    local left,right=e.lines,t.traces.cells[t.id(2,1)].lines
    check(#left==11 and #right==11 and left[1].atlas==0 and left[6].atlas==1 and left[11].atlas==2
        and left[1].width==400 and left[6].width==450 and left[11].width==500,
        "all eleven passes retain their own pattern and width after heavy wear")
    check(left[1].sign==1 and right[1].sign==-1 and left[6].sign==-1 and right[6].sign==1,
        "inversion and reverse travel preserved")
    check(left[1][1]==math.floor((-.75+.08+.08*math.sin(.3))*1000+.5)
        and left[1][1]~=left[1][3],"curve uses the offset tire link")
    check(not t.traces.cells[t.id(0,1)],"road fill creates no Wear Tracks")
    check(replay(0)>0,"private renderer includes settled live records")
    drain()
    check(dump(watcher.t)==dump(t),"guest receives complete live Wear Tracks")
    local off=machine(true,{})
    record(off,true,21)
    check(dump(off.t)==dump(t),"AI without a renderer records the same real paths")
    local sight=machine(false,{})
    local sync=wire(m,sight)
    sync()
    check(dump(sight.t)==dump(t),"late join receives every qualifying crossing")
    local gs,guestReplay=camera(sight,200)
    check(guestReplay(200)==0 and guestReplay(0)>0,"late guest draws saved paths only nearby")
    local total=replay(200)
    check(total>0 and #system.clears>0 and replay(0)==total*2,"exiting clears private tiles and returning restores them once")
    total=#system.points
    check(replay(0)==total and system.next==3 and system.cuts>=6,
        "native handles reused and stationary camera adds no duplicate layers")
    local sig=dump(t)
    check(t:save() and saved[file]["trails#trackFormat"]==2,"store optional Wear Tracks with the farm")
    local re=machine(true,saved)
    check(re.t.active and dump(re.t)==sig,"all track coordinates survive reload")
    local sim,render=camera(re,0)
    check(render(0)>0,"reloaded farm restores treads at the camera")
    local legacy=clone(saved)
    legacy[file]["trails#trackFormat"]=1
    for key,data in pairs(legacy[file]) do
        if key:find("#wearTracks",1,true) then
            local rows,seen={},{}
            for row in data:gmatch("[^|]+") do
                local parts={}
                for v in row:gmatch("%S+") do parts[#parts+1]=v end
                if not seen[parts[1]] then
                    seen[parts[1]]=true
                    for _=1,3 do table.remove(parts,10) end
                    rows[#rows+1]=table.concat(parts," ")
                end
            end
            legacy[file][key]=table.concat(rows,"|")
        end
    end
    local imported=machine(true,legacy)
    local prior=imported.t.traces.cells[t.id(-2,1)]
    check(#prior.lines==3 and prior.lines[1].atlas==0,"format 1 imports only the three existing lines")
    idle(imported,2)
    check(#prior.lines==2 and prior.lines[1].atlas==1 and prior.lines[2].atlas==2,
        "oldest line retires first on imported farms")
    check(imported.t:save() and legacy[file]["trails#trackFormat"]==2 and
        dump(machine(true,legacy).t)==dump(imported.t),"format 1 records upgrade on save and retain their order")
    local older=clone(saved)
    older[file]["trails#trackFormat"]=nil
    local old=machine(true,older)
    check(old.t.active and #old.t.order==#t.order and dump(old.t)=="","old wear records create no invented treads")
    local broken=clone(saved)
    for k in pairs(broken[file]) do
        if k:find("#wearTracks",1,true) then broken[file][k]="32 7 -50";break end
    end
    local safe=machine(true,broken)
    check(safe.t.active and dump(safe.t)~=sig and #safe.t.order==#t.order,
        "malformed track skipped without losing terrain")
    for month=1,4 do
        t.months=month
        for _=1,50 do t:maintenance() end
        sync()
        local entry=t.traces.cells[t.id(-2,1)]
        local num=0
        if entry then for _ in pairs(entry.lines) do num=num+1 end end
        check(num==({11,6,1,0})[month] and dump(t)==dump(sight.t),"guest and host reverse Wear Tracks at month "..month)
    end
    check(not next(t.traces.cells) and not next(t.traces.buckets),"empty track index after recovery")
    re.t:deleteMap()
    check(not next(sim.handles),"release only owned track handles on map close")

    local mixed={}
    local part=machine(true,mixed)
    local move,wheels=rig(part,true)
    for n=1,9 do part.t:pass(-2,0,{},false) end
    move(.1);move(.35)
    local other=part.t.traces.cells[part.t.id(2,0)]
    check(other and other.lines[1].anchor==part.t.id(-2,0) and part.t.cells[part.t.id(2,0)].n==1,
        "one wheel reaches light wear and preserves both real lines without adding wear")
    assert(part.t:save())
    local restore=machine(true,mixed)
    check(dump(restore.t)==dump(part.t),"cross-wheel links reload")
    restore.t:forgetEdit(restore.t.cells[part.t.id(-2,0)])
    check(not next(restore.t.traces.cells) and not next(restore.t.traces.links),
        "forget both linked records when the source is repainted")
    do
        local trial=machine(true,{})
        local nextStep,both=rig(trial,true)
        for n=1,9 do trial.t:pass(-2,0,{},false) end
        for n=1,8 do trial.t:pass(2,0,{},false) end
        for n=10,21 do crossing(trial,nextStep,both,n,false) end
        idle(trial,3)
        local traces=trial.t.traces
        local a,b=traces.cells[trial.t.id(-2,0)],traces.cells[trial.t.id(2,0)]
        check(not next(traces.links) and #a.lines==1 and #b.lines==1
            and a.lines[1].width==320 and b.lines[1].width==321,
            "staggered wheels keep the newest real line on each side at light")
    end
    do
        local trial=machine(true,{})
        local step=rig(trial,true)
        for n=1,9 do trial.t:pass(-2,0,{},false) end
        step(.05);step(.26)
        local private,show=camera(trial,0)
        trial.t:advance(250)
        trial.t:finishWear()
        show(0)
        private.points={}
        step(.33)
        trial.t:advance(250)
        trial.t:finishWear()
        show(0)
        check(#private.clears==2 and #private.points==6 and private.points[3].z==.33,
            "a slow wheel extends a settled line and replaces its displayed endpoint once")
    end
    do
        local store={}
        local trial=machine(true,store)
        local move,pair=rig(trial,true)
        for n=1,20 do crossing(trial,move,pair,n,false) end
        local t=trial.t
        assert(t:save())
        local before=dump(t)
        local e=t.traces.cells[t.id(-2,0)]
        check(e.packed and t:save() and dump(machine(true,store).t)==before,
            "repeated save reuses the same complete serialized lines")
        idle(trial,2)
        check(not e.packed and t:save() and sequence(machine(true,store).t,15,20),
            "recovery invalidates the cache and saves only surviving lines")
        local cell=trial.land(-2,0)
        cell.layers={{[3]=255},{[3]=255},{[3]=255},{[3]=255}}
        assert(t:save())
        check(not machine(true,store).t.traces.cells[t.id(-2,0)],
            "a brush edit immediately before a cached save wins")
    end
    local tiny=machine(true,{})
    local step,pair=rig(tiny,true)
    for i=1,9 do tiny.t:pass(2,0,{},false) end
    step(.09);step(.13);step(.21)
    local last=tiny.t.traces.cells[tiny.t.id(-2,0)].lines[1]
    check(#last==4 and last[4]==210 and tiny.t.cells[tiny.t.id(2,0)].n==10,
        "second wheel can trigger the pair and a short stop preserves the final point")
    local oldText=tiny.t:packWear(-2,0)
    step(.36)
    check(tiny.t:packWear(-2,0)~=oldText,"a moving tire invalidates a saved provisional endpoint")
    check(#last==4 and last[4]==360,"full motion replaces the provisional endpoint")
    pair[1].wheel.physics.contact=0
    step(.40)
    pair[1].wheel.physics.contact=1
    step(.44)
    check(#last==4 and last[4]==360,"a lifted tire breaks the captured line")
    local offscreen=machine(true,{})
    record(offscreen,true,10)
    local unavailable,tryDraw=camera(offscreen,0)
    unavailable.createTrack=function() return nil end
    check(tryDraw(0)==0 and next(offscreen.t.traces.cells),"unavailable track slot keeps the saved paths")
    unavailable.createTrack=function() error("renderer offline") end
    for i=1,30 do offscreen.t:replayWear(50) end
    check(offscreen.t.traces.failed and offscreen.t.active and offscreen.t:save(),
        "local renderer failure keeps the wear simulation and saving active")
    local fresh=machine(true,{})
    local shift=rig(fresh,true)
    fresh.t:setWetness(1000)
    for i=1,6 do fresh.t:pass(-2,0,{},false);fresh.t:pass(2,0,{},false) end
    shift(.1);shift(.35)
    check(not next(fresh.t.traces.cells),"rain alone cannot add a stage")
    fresh.t:advance(6100)
    shift(.1);shift(.35)
    check(next(fresh.t.traces.cells) and fresh.t.cells[fresh.t.id(-2,0)].n==8 and fresh.t.cells[fresh.t.id(-2,0)].paint==32,
        "the actual wet paint transition also records the tread")
    local skip=machine(true,{})
    local advance,both=rig(skip,true)
    both[1].wheel.effects.hasTireTracks=false
    both[2].wheel.effects.tireTrackAtlasIndex=nil
    for n=1,10 do skip.t:advance(6100);advance(.1);advance(.35) end
    check(skip.t.cells[skip.t.id(-2,0)].paint==32 and not next(skip.t.traces.cells),
        "missing or disabled tread never creates a generic substitute")
end
assert(loadfile("tests/fleeting.lua"))(machine,stream,check)
print(count.." checks passed, "..frames.." serialized event frames")
