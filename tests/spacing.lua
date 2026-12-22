-- Render the same saved format that a joining player receives.
local machine,camera,dump,check=...
local function row(path,stroke,alpha,tilt)
    return table.concat({32,0,700,1,tilt or 0,0,alpha or 450,0,0,32,10,stroke or 200,path}," ")
end

local function scene()
    local m=machine(false,{})
    local sys,show=camera(m,0)
    m.env.CollisionFlag={}
    return m,sys,show
end

local function strip(path,count,label)
    local m,s,show=scene()
    local data=row(path)
    assert(m.t:readWear(0,0,data,2))
    check(show(0)==count and s.cuts==1 and m.t:packWear(0,0)==data,label)
end
strip("0 0 200 0 400 0 600 0",2,"skip two points on a straight section without editing the save")
strip("0 0 250 1 500 0",2,"allow millimetre rounding on a straight path")
strip("0 0 250 3 500 0",3,"keep a bend between two endpoints")
strip("0 0 350 0 700 0",3,"keep the middle point when the span exceeds 66 cm")
strip("0 0 240 0 480 0 220 0",4,"retain a wheel reversal")
strip("0 0 220 0 0 0",3,"retain a return to the starting point")
strip("0 0 200 0 280 0",3,"keep a short stopping step")

-- Two joined sections share one point. The heights buffer is reused.
local function pair(second)
    local m,s,show=scene()
    assert(m.t:readWear(0,0,row("0 0 250 0 500 0"),2))
    assert(m.t:readWear(1,0,second,2))
    return m,s,show
end
do
    local m,s,show=pair(row("0 0 250 0 500 0"))
    local raised=false
    m.env.getTerrainHeightAtWorldPos=function(_,x)
        return x*.2+(raised and x==.75 and .04 or 0)
    end
    local before=dump(m.t)
    m.t:replayWear(3000)
    check(#s.points==3 and s.points[2].x==.5 and s.points[3].y==.2 and s.cuts==1,
        "constant grade preserves the shared cell endpoint")
    raised=true
    show(0)
    check(#s.clears==1 and #s.points==7 and s.points[6].x==.75 and math.abs(s.points[6].y-.19)<1e-8
        and dump(m.t)==before,"height recheck restores a previously skipped point on a new crest")
end
do
    local m,s,show=pair(row("0 0 250 0 500 0"))
    m.env.getTerrainHeightAtWorldPos=function(_,x) return x==.75 and -.01 or 0 end
    check(show(0)==4 and s.points[3].y==-.01,"an intermediate depression survives a join")
end
for _,case in ipairs({
    {row("0 0 250 0 500 0",200,700),"opacity change"},
    {row("0 0 250 0 500 0",200,450,100),"wheel tilt change"},
    {row("0 0 250 0 500 0"):gsub("32 10 ","32 15 "),"depth change"}
}) do
    local _,s,show=pair(case[1])
    check(show(0)==4 and s.points[3].x==.75 and s.cuts==1,"preserve the first point after each "..case[2])
end
do
    local m,s,show=pair(row("0 0 250 0 500 0"))
    m.t.remoteColors[0]=128
    m.t.remoteColors[m.t.id(1,0)]=512
    check(show(0)==4 and s.points[3].x==.75 and s.cuts==1,"keep the point at a soil color change")
end
do
    local _,s,show=pair(row("1 0 250 0 500 0"))
    check(show(0)==4 and s.cuts==2,"leave a one millimetre gap between strips")
    local _,other,play=pair(row("0 0 250 0 500 0",201))
    check(play(0)==4 and other.cuts==2,"matching endpoints do not join separate passes")
end

-- 12 m, two tires, 11 overlapping passes and 25 cm spacing. Count edges
-- between cuts, not all submitted points. Every original height is checked.
local function road(m,kind,i0,j0)
    for side=1,2 do
        for j=0,23 do
            local rows={}
            for pass=1,11 do
                local x=210+pass
                local mid=kind=="curve" and x+12 or x
                rows[pass]=row(table.concat({x,0,mid,250,x,500}," "),side*200+pass)
            end
            assert(m.t:readWear(i0+side*4,j0+j,table.concat(rows,"|"),2))
        end
    end
end
for _,kind in ipairs({"straight","curve","uneven"}) do
    local m,s,show=scene()
    road(m,kind,0,0)
    local samples,logs=0,{}
    m.env.print=function(line) logs[#logs+1]=line end
    m.env.getTerrainHeightAtWorldPos=function(_,x,_,z)
        s.queries=s.queries+1
        samples=samples+1
        return kind=="uneven" and z%.5==.25 and .02 or 0
    end
    local before=dump(m.t)
    show(0)
    show(0)
    local segments=#s.points-s.cuts
    check(segments==(kind=="straight" and 528 or 1056) and s.peak<=16 and samples==2156
        and dump(m.t)==before and m.t.traces.submitted==#s.points
        and table.concat(logs):find(segments.." segments for 1056 recorded steps",1,true),
        kind.." road uses "..segments.." segments for 1056 recorded steps")
end

-- Fill the visible area with more original steps than the private limit.
if arg and arg[1]=="--sweep" then
    local m,s,show=scene()
    for i=-2,2 do
        for j=-2,1 do road(m,"straight",i*32,j*32) end
    end
    for _=1,30 do
        show(0)
        if m.t.traces.reported then break end
    end
    check(m.t.traces.reported and m.t.traces.original==21120 and #s.points-s.cuts==10560
        and #s.points<16384,"20 nearby roads use 10560 segments for 21120 recorded steps")
end
