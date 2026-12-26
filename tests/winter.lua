-- Use the host update, calendar and save path. Local snow can differ from
-- the global reading after plowing or when a snow pile survives the thaw.
local machine,record,wire,dump,check=...
local function moveDay(m,day,dt)
    m.env.g_currentMission.environment.currentDay=day
    m.t:update(dt or 16)
end

do
    local height,reads=0,0
    local snow=setmetatable({}, {__index=function(_,key)
        assert(key=="height","only the global reading is needed")
        reads=reads+1
        return height
    end})
    local m=machine(true,{},nil,snow)
    local guest=machine(false,{},nil,snow)
    local messages={}
    m.env.print=function(s) messages[#messages+1]=s end
    reads=0
    for _,value in ipairs({.1,.2,.05,0,0}) do
        height=value
        m.t:update(16)
        guest.t:update(16)
    end
    check(reads==5 and #messages==2 and messages[1]:find("Recovery paused",1,true)
        and messages[2]:find("Recovery resumed",1,true),
        "one global read per host update, no guest reads and one log entry per transition")
end

do
    local snow={height=0,getSnowHeightAtArea=function() return 0 end}
    local store={}
    local m=machine(true,store,nil,snow)
    m.env.g_currentMission.environment.daysPerPeriod=2
    m.plant(-2,1,2,5)
    m.plant(0,1,2,5)
    record(m,false,20)
    local t=m.t
    local k=t.id(-2,1)
    local before=dump(t)
    assert(#t.traces.cells[k].lines==11 and m.land(0,1)[2][1]==0)
    moveDay(m,2)
    assert(t.months==.5)
    snow.height=.0001
    moveDay(m,8)
    check(t.months==.5 and t.days==1 and dump(t)==before and m.land(0,1).paint==255
        and m.land(0,1)[2][1]==0 and m.land(3,1).paint==255,
        "even a small global snow height protects both ruts, center and shoulders on a plowed road")
    assert(t:save())
    -- FS25 supplies the loaded foliage separately from the mod's XML.
    local reload=machine(true,store,nil,snow)
    local r=reload.t
    reload.env.g_currentMission.environment.daysPerPeriod=2
    reload.plant(-2,1,2,0)
    reload.plant(0,1,2,0)
    moveDay(reload,18)
    check(r.months==.5 and dump(r)==before and r.cells[k].paint==r.heavy,
        "winter reload preserves the half month and every recorded line")
    local guest=machine(false,{},nil,{height=0})
    guest.plant(-2,1,2,5)
    local sync=wire(reload,guest)
    sync()
    moveDay(guest,60)
    check(guest.t.synced and dump(guest.t)==before and guest.land(-2,1)[2][1]==0
        and guest.land(3,1).paint==255,"a joining guest with clear ground follows the snowy host")
    snow.height=0
    snow.getSnowHeightAtArea=function() return 1 end
    moveDay(reload,24)
    check(r.months==.5 and dump(r)==before,"a sleep ending at thaw cannot charge the snow interval")
    local function after(day)
        moveDay(reload,day)
        for _=1,24 do r:maintenance() end
        sync()
        assert(dump(guest.t)==dump(r))
    end
    after(25)
    check(r.months==1 and r.cells[k].paint==r.heavy and dump(r)==before
        and reload.land(3,1).paint==255 and guest.land(3,1).paint==255,
        "the remaining half of the delay finishes after thaw without narrowing the road")
    after(27)
    check(r.months==2 and r.cells[k].paint==r.medium and #r.traces.cells[k].lines==6
        and reload.land(3,1).paint==0 and guest.land(3,1).paint==0,
        "month two removes the oldest five crossings despite a local snow pile")
    after(31)
    check(r.months==4 and not r.traces.cells[k] and reload.land(-2,1).paint==0
        and guest.land(-2,1).paint==0 and reload.land(-2,1)[2][1]==0,
        "host and guest remove Wear Tracks at four snow-free months")
    after(33)
    check(reload.land(-2,1)[2][1]==5 and guest.land(-2,1)[2][1]==5 and #r.order==0,
        "host and guest restore plants at five snow-free months")
end

-- Use real wetness updates while recovery is paused. Keep the timer for
-- repeated wheels independent of the recovery timer.
do
    local snow={height=.2}
    local m=machine(true,{}, {names={"mud01","dirt","grass01","mud02","gravel"}},snow)
    local wetness=1
    m.env.g_currentMission.environment.weather={getGroundWetness=function() return wetness end}
    local t=m.t
    moveDay(m,4,500)
    local tractor={}
    local spot=m.plant(0,0,2,5)
    for i=1,8 do
        t:pass(0,0,tractor,true)
        t:pass(0,0,tractor,true)
        moveDay(m,4,6100)
    end
    local c=t.cells[0]
    check(t.months==0 and c.n==8 and c.bonus==2400 and c.paint==t.light and c.mud==0
        and spot[2][1]==0 and spot.layers[1][0]==255,
        "wet winter traffic retains the wheel cooldown, plant damage and mud threshold")
    wetness=0
    moveDay(m,12,500)
    check(t.months==0 and not c.mud and spot.paint==255 and c.paint==t.light and c.bonus==2400,
        "mud can dry to dirt without advancing recovery")
    record(m,true,10)
    local saved=dump(t)
    moveDay(m,18)
    check(saved~="" and dump(t)==saved and t.months==0,"AI can create Wear Tracks during the pause")
    for i=1,4 do spot.layers[i]={[4]=255} end
    for _=1,100 do t:update(50) end
    check(not t.cells[0] and spot.layers[1][4]==255,"winter landscaping still cancels the old wear")
    snow.height=0
    moveDay(m,18)
    moveDay(m,19)
    for _=1,32 do t:maintenance() end
    check(spot.layers[1][4]==255 and dump(t)==saved,"winter traffic keeps its full delay after thaw")
    moveDay(m,20)
    for _=1,32 do t:maintenance() end
    check(dump(t)=="","winter traffic loses light Wear Tracks after the second clear month")
end

-- A deadline can pass before its block is scanned. Check all three
-- paths that could otherwise restore the surface after the snow arrives.
do
    local snow={height=0}
    local m=machine(true,{}, {names={"mud01","dirt","grass01","mud02","gravel"}},snow)
    local wetness=1
    m.env.g_currentMission.environment.weather={getGroundWetness=function() return wetness end}
    local t=m.t
    t:update(500)
    record(m,false,16)
    local tire=t.cells[t.id(-2,1)]
    local edge=m.land(3,1)
    assert(tire.paint==t.heavy and edge.layers[1][0]==255)
    t:advance(16,3,1)
    snow.height=.1
    wetness=0
    moveDay(m,3,500)
    for _=1,64 do t:update(16) end
    check(tire.paint==t.heavy and edge.paint==255 and #t.muddy==0,
        "pending recovery cannot clear a drying shoulder under snow")
    t:pass(-2,1,{},true)
    check(tire.n==17 and tire.paint==t.heavy and tire.months==3,
        "new traffic cannot trigger overdue recovery on a snowy road")
    snow.height=0
    moveDay(m,3)
    for _=1,32 do t:maintenance() end
    check(edge.paint==0 and tire.paint==t.heavy,
        "after thaw only the shoulder is due at the new crossing")
end

do
    local snow={height=0}
    local m=machine(true,{},nil,snow)
    local env=m.env.g_currentMission.environment
    local grass=m.plant(1,0,1,5)
    local crop=m.plant(2,0,3,5)
    grass.ground,crop.ground=8,1
    for i=1,4 do
        m.t:pass(1,0,{},true)
        m.t:pass(2,0,{},true)
    end
    env.dayTime=21600000
    m.t:update(16)
    snow.height=.05
    moveDay(m,12)
    check(m.t.months==.25 and grass[1][1]==0 and crop[3][1]==1,
        "snow pauses DTD field restoration and retains fractional days")
    snow.height=0
    moveDay(m,12)
    env.dayTime=0
    moveDay(m,13)
    check(grass[1][1]==5 and crop[3][1]==1,"planted grass resumes its own recovery schedule")
    moveDay(m,15)
    check(crop[3][1]==5,"the crop timer counts only months without snow")
end

do
    local m=machine(true,{})
    local mission=m.env.g_currentMission
    moveDay(m,2)
    check(m.t.months==1,"a map with no snow system uses normal recovery")
    mission.snowSystem={height=.1}
    moveDay(m,3)
    for _,invalid in ipairs({0/0,-1,math.huge,"0"}) do
        mission.snowSystem.height=invalid
        moveDay(m,mission.environment.currentDay+1)
    end
    mission.snowSystem=nil
    moveDay(m,9)
    check(m.t.months==1,"missing and invalid readings cannot indicate a false thaw")
    mission.snowSystem={height=0}
    moveDay(m,9)
    moveDay(m,10)
    mission.snowSystem.height=.1
    moveDay(m,10)
    mission.snowSystem.height=0
    moveDay(m,13)
    moveDay(m,14)
    check(m.t.months==3,"two snow periods exclude only the paused time")
    mission.snowSystem.height=.1
    moveDay(m,14)
    m.t:deleteMap()
    mission.snowSystem=nil
    m.t:loadMap()
    moveDay(m,1)
    moveDay(m,2)
    check(m.t.months==1,"a new map does not inherit the previous farm's pause")
end
