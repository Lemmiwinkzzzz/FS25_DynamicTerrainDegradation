-- Dynamic Terrain Degradation. Grid coordinates are signed half-metres in world space.
DTD = {version = "0.2.0.1"}
local T = DTD
-- Pass counts and paint strengths for half-metre cells.
local WEAR_PASSES, LIGHT, MODERATE, ESTABLISHED = 4, 10, 15, 20
local LIGHT_PAINT, MODERATE_PAINT, FULL_PAINT = 32, 72, 112

function T.id(i,j)
    return i * 262144 + j
end

function T.indices(id)
    local j = (id + 131072) % 262144 - 131072
    return (id-j)/262144, j
end

function T.finite(n)
    return type(n) == "number" and math.abs(n) < 60000
end

function T:reset()
    self.cells,self.order,self.marks = {},{},{}
    self.routes=setmetatable({},{__mode="k"})
    self.cool=setmetatable({},{__mode="k"})
    self.expire={}
    self.tick,self.sweep,self.days,self.months = 0,1,0,0
    self.lastDay,self.lastSlice,self.readOnly = nil,0,false
    self.waited=0
    self.net = {out={},head=1,peers=setmetatable({},{__mode="k"}),elapsed=0}
    self.world = nil
end

function T:advance(dt, day, length)
    self.tick = self.tick + dt
    if day then
        local delta = math.max(0,day-(self.lastDay or day))
        self.days,self.months = self.days+delta,self.months+delta/math.max(1,length)
        self.lastDay = day
    end
    -- Expiry buckets avoid scanning every wheel's complete travel history.
    local slice = math.floor(self.tick/1000)
    if slice > self.lastSlice then
        for stamp,items in pairs(self.expire) do
            if stamp <= slice then
                for _,v in ipairs(items) do
                    if v[1][v[2]] == v[3] then v[1][v[2]]=nil end
                end
                self.expire[stamp]=nil
            end
        end
        self.lastSlice=slice
    end
end

function T:insert(c)
    local k = T.id(c.i,c.j)
    c.slot = #self.order+1
    self.order[c.slot],self.cells[k]=c,c
end

function T:mark(c,strength)
    local k = T.id(c.i,c.j)
    if (self.marks[k] or 0) == strength then return end
    self.marks[k] = strength>0 and strength or nil
    self:emit({kind=1,i=c.i,j=c.j,value=strength})
end

function T:retire(c)
    self:mark(c,0)
    local tail = self.order[#self.order]
    self.order[c.slot],tail.slot = tail,c.slot
    self.order[#self.order] = nil
    self.cells[T.id(c.i,c.j)] = nil
end

function T:clockStamp(c)
    c.days,c.months = self.days,self.months
end

local function paintStrength(passes)
    if passes>=ESTABLISHED then return FULL_PAINT end
    if passes>=MODERATE then return MODERATE_PAINT end
    if passes>=LIGHT then return LIGHT_PAINT end
    return 0
end

function T:pass(i,j,vehicle,allowCrop)
    if self.readOnly then return end
    local k = T.id(i,j)
    local hits = self.cool[vehicle]
    if not hits then hits={}; self.cool[vehicle]=hits end
    if (hits[k] or 0)>self.tick then return end
    local c = self.cells[k]
    local ground,kind,fruit,damaged = self:classify(i,j,c,allowCrop)
    if not kind then return end
    if c and (c.ground~=ground or c.kind~=kind or c.fruit~=fruit) then
        self:retire(c)
        c=nil
    end
    if not c then
        c={i=i,j=j,ground=ground,kind=kind,fruit=fruit,n=0,paint=0,patches={}}
        self:insert(c)
    end
    local stop = self.tick+6000
    local stamp = math.ceil(stop/1000)
    self.expire[stamp] = self.expire[stamp] or {}
    table.insert(self.expire[stamp],{hits,k,stop})
    hits[k] = stop
    if kind=="crop" and #c.patches>0 then
        if damaged then self:clockStamp(c); return end
        c.patches,c.n={},0
    end
    self:clockStamp(c)
    c.n = math.min(25,c.n+1)
    if c.n < WEAR_PASSES then return end
    self:damage(c)
    if kind=="crop" then return end
    local progress=(c.n-WEAR_PASSES)/(ESTABLISHED-WEAR_PASSES)
    local strength=math.min(15,1+math.floor(14*progress))
    if strength>(self.marks[k] or 0) then self:mark(c,strength) end
    if kind=="wild" then
        local level = paintStrength(c.n)
        if level>c.paint and self:paintCell(c,level) then c.paint=level end
    end
end

-- Use the actual dirt stage, including paint saved under older pass settings.
local function recoveryMonths(c)
    if c.kind=="crop" and #c.patches>0 then return 3 end
    if c.paint>=FULL_PAINT then return 4 end
    if c.paint>=MODERATE_PAINT then return 3 end
    if c.paint>=LIGHT_PAINT then return 2 end
    return 1
end

function T:recover(c)
    if self.months-c.months+1e-6 < recoveryMonths(c) then return end
    self:restore(c)
    self:retire(c)
end

function T:maintenance()
    local n = #self.order
    local quota = math.min(n,512,math.max(8,math.ceil(n/100)))
    for _=1,quota do
        if self.sweep>#self.order then self.sweep=1 end
        local c=self.order[self.sweep]
        if not c then break end
        self:recover(c)
        if self.order[self.sweep]==c then self.sweep=self.sweep+1 end
    end
end
