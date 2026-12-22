-- Run inside simulation.lua using the normal host, wheel, guest and display fixtures.
local machine,rig,camera,wire,dump,check=...
local function recover(m,months)
    m.t.months=m.t.months+months
    for _=1,120 do m.t:maintenance() end
end

-- Expand each straight chord along the known 25 cm test path. Require
-- original ends, direction and coverage, including every overlapping pass.
local function replay(m,x,steps)
    local sys,show=camera(m,x)
    local cut=sys.cutTrack
    local breaks={}
    function sys:cutTrack(id)
        breaks[#self.points]=true
        cut(self,id)
    end
    return function(stationary)
        if not stationary then show(200) end
        sys.points,breaks={},{}
        show(x)
        local segments,n={},0
        for i,p in ipairs(sys.points) do
            if i>1 and not breaks[i-1] then
                local q=sys.points[i-1]
                assert(p.sign==q.sign and p.id==q.id)
                local a=math.floor(q.x*1000+.5).."/"..math.floor(q.z*1000+.5)
                local b=math.floor(p.x*1000+.5).."/"..math.floor(p.z*1000+.5)
                if steps then
                    local nextPoint=assert(steps[p.sign.."/"..a])
                    if b~=nextPoint then
                        -- At this spacing a 66 cm chord can span only two steps.
                        assert(steps[p.sign.."/"..nextPoint]==b)
                        segments[#segments+1]=p.sign.."/"..a.."/"..nextPoint
                        a=nextPoint
                    end
                end
                segments[#segments+1]=p.sign.."/"..a.."/"..b
                n=n+1
            end
        end
        table.sort(segments)
        return table.concat(segments,";"),n
    end
end

local function diagonal(angle,width,ai,stride)
    local file={}
    local m=machine(true,file)
    local _,pair=rig(m,ai)
    local dx,dz=math.sin(math.rad(angle)),math.cos(math.rad(angle))
    m.env.localDirectionToWorld=function(_,x,y,z) return dz*x+dx*z,y,-dx*x+dz*z end
    local expected,steps={},{}
    for pass=1,20 do
        m.t:advance(6100)
        local previous={}
        for j=0,40 do
            for side,w in ipairs(pair) do
                local sign=side==1 and 1 or -1
                local x,z=3.137+dx*j*.25-sign*dz,3.213+dz*j*.25+sign*dx
                local wheel=w.wheel
                wheel.repr.x,wheel.repr.z=x,z
                wheel.link.x,wheel.link.z=x,z
                wheel.physics.width,w.destructionNodes[1].width=width,width
                if pass==20 then
                    local pt=math.floor(x*1000+.5).."/"..math.floor(z*1000+.5)
                    if j>0 then
                        local key=sign.."/"..previous[side]
                        steps[key]=pt
                        expected[#expected+1]=key.."/"..pt
                    end
                    previous[side]=pt
                end
            end
            if j%(stride or 1)==0 then
                for _,w in ipairs(pair) do m.drive(w,16,true) end
                m.t:finishWear()
                m.t:advance(16)
            end
        end
    end
    m.t:advance(600)
    m.t:finishWear()
    local guest=machine(false,{})
    local sync=wire(m,guest)
    local draw=replay(m,0,steps)
    for month,copies in ipairs({11,6,1,0}) do
        if month>1 then recover(m,1) end
        sync()
        local wanted={}
        for _=1,copies do for _,s in ipairs(expected) do wanted[#wanted+1]=s end end
        table.sort(wanted)
        local stationary=draw(true)
        local actual,n=draw()
        check(actual==table.concat(wanted,";") and (copies==0 or n<#wanted),string.format(
            "%d degrees, %d mm, month %d: %d segments cover %d original steps after camera return",
            angle,math.floor(width*1000+.5),month-1,n,#wanted))
        assert(actual==stationary,"stationary recovery differs from a fresh replay")
        assert(dump(m.t)==dump(guest.t))
        if copies==1 then
            assert(m.t:save())
            local restored=machine(true,file)
            check(replay(restored,0,steps)()==actual and replay(guest,0,steps)()==actual,
                "last diagonal pair survives save, reload and guest synchronization")
        end
    end
end

diagonal(32,.70,false)
diagonal(32,.70,false,4) -- four interpolated steps in one wheel update
diagonal(32,.40,false)
diagonal(45,.70,true)
if arg and arg[1]=="--sweep" then
    for _,width in ipairs({.4,.7,1.1}) do
        for angle=0,175,5 do diagonal(angle,width,false) end
    end
end

-- Three adjacent worn cells. The same pass is the newest on both
-- sides, but a later wheel crossed the middle cell only.
local function middle(mode,reverse)
    local store={}
    local m=machine(true,store)
    local t=m.t
    local function row(id,keep,start,side)
        return table.concat({72,0,700,side or 1,0,0,450,0,0,keep,15,id,start or 0,0,250,250,500,500}," ")
    end
    for j=0,2 do
        local i=reverse and 2-j or j
        local n=mode=="restored" and i==2 and 10 or 15
        for _=1,n do t:pass(i,i,{},false) end
        local path=row(201,32)
        if i==1 then
            path=row(199,32).."|"..row(201,72).."|"..row(202,72)
        elseif i==2 then
            path=row(mode=="different" and 203 or 201,32,mode=="gap" and 1 or 0,mode=="reverse" and -1 or 1)
            if mode=="retired" then path=path.."|"..row(203,72) end
        end
        assert(t:readWear(i,i,path,2))
    end
    if mode=="edit" then t:forgetEdit(t.cells[t.id(2,2)]) end
    local guest=machine(false,{})
    local sync=wire(m,guest)
    sync()
    recover(m,1)
    sync()
    local e=t.traces.cells[t.id(1,1)]
    local expected=mode=="continuous" and 2 or 1
    check(#e.lines==expected and e.lines[expected].stroke==202 and
        (expected==1 or e.lines[1].stroke==201),"middle of an original pass during recovery, "..mode)
    assert(dump(guest.t)==dump(t))
    assert(t:save())
    local restored=machine(true,store)
    assert(dump(restored.t)==dump(t))
    if mode=="continuous" then
        local _,n=replay(restored,0)()
        assert(n==8)
    end
    recover(restored,1)
    assert(not next(restored.t.traces.cells))
end

for _,mode in ipairs({"continuous","different","gap","reverse","edit","restored","retired"}) do
    middle(mode,false)
    middle(mode,true)
end
