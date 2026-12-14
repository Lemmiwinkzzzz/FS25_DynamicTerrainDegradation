-- Dynamic Terrain Degradation. Grid coordinates are signed half-metres in world space.
DTD = {directory = g_currentModDirectory, version = "0.1.3.1"}
local T = DTD
T.defaults = {4, 5} -- wear passes, trail recovery time
T.limits = {5, 5}

function T.label(key)
    if not g_i18n then return key end
    return g_i18n:getText("dtd_"..key)
end

function T.copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k,v in pairs(value) do out[k] = T.copy(v) end
    return out
end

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

local function side(a,b,p)
    return (b.x-a.x)*(p.z-a.z) - (b.z-a.z)*(p.x-a.x)
end

local function overlap(a,b,c,d)
    return math.min(a,b) <= math.max(c,d) and math.min(c,d) <= math.max(a,b)
end

function T.validPolygon(points)
    local n,area = #points,0
    if n < 3 or n > 128 then return false end
    for _,p in ipairs(points) do
        if not T.finite(p.x) or not T.finite(p.z) then return false end
    end
    for i,a in ipairs(points) do
        local b = points[i%n+1]
        area = area + a.x*b.z - a.z*b.x
        for j=i+1,n do
            local c,d = points[j],points[j%n+1]
            if (a.x-c.x)^2 + (a.z-c.z)^2 < 0.0625 then return false end
            if j ~= i+1 and not (i==1 and j==n)
                    and overlap(a.x,b.x,c.x,d.x) and overlap(a.z,b.z,c.z,d.z)
                    and side(a,b,c)*side(a,b,d) <= 0 and side(c,d,a)*side(c,d,b) <= 0 then
                return false
            end
        end
    end
    return math.abs(area) >= 2
end

function T:setZones(zones)
    self.zones = zones
    for _,zone in ipairs(zones) do
        local x1,z1,x2,z2 = math.huge,math.huge,-math.huge,-math.huge
        for _,p in ipairs(zone.points) do
            x1,z1 = math.min(x1,p.x),math.min(z1,p.z)
            x2,z2 = math.max(x2,p.x),math.max(z2,p.z)
        end
        zone.bounds = {x1-.5,z1-.5,x2+.5,z2+.5}
    end
end

-- Protect edges as well as centres. The margin covers half the cell diagonal.
function T:protected(x,z)
    for _,zone in ipairs(self.zones) do
        local box = zone.bounds
        if x >= box[1] and z >= box[2] and x <= box[3] and z <= box[4] then
            local inside = false
            local a = zone.points[#zone.points]
            for _,b in ipairs(zone.points) do
                local dx,dz = b.x-a.x,b.z-a.z
                local u = math.max(0,math.min(1,((x-a.x)*dx+(z-a.z)*dz)/(dx*dx+dz*dz)))
                if (x-a.x-u*dx)^2 + (z-a.z-u*dz)^2 <= .16 then return true end
                if (a.z>z) ~= (b.z>z) and x < a.x+(z-a.z)*dx/dz then inside = not inside end
                a = b
            end
            if inside then return true end
        end
    end
    return false
end

function T:reset()
    self.settings = T.copy(T.defaults)
    self.cells,self.order,self.marks,self.zones = {},{},{},{}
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

function T.stage(n,passes)
    if n >= passes*5 then return 112 end
    if n >= math.ceil(passes*3.75) then return 72 end
    if n >= math.ceil(passes*2.5) then return 32 end
    return 0
end

function T:pass(i,j,vehicle,allowCrop)
    if self.readOnly then return end
    local k = T.id(i,j)
    local hits = self.cool[vehicle]
    if not hits then hits={}; self.cool[vehicle]=hits end
    if (hits[k] or 0)>self.tick then return end
    local x,z = i*.5+.25,j*.5+.25
    if self:protected(x,z) then return end
    local c = self.cells[k]
    local ground,kind,fruit = self:classify(i,j,c,allowCrop)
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
    local threshold = self.settings[1]
    if kind=="crop" and #c.patches>0 then
        if self:stillDamaged(c) then return end
        c.patches,c.n={},0
    end
    self:clockStamp(c)
    c.n = math.min(25,c.n+1)
    if c.n < threshold then return end
    self:damage(c)
    if kind=="crop" then return end
    self:mark(c,math.min(15,1+math.floor(14*(c.n-threshold)/(threshold*4))))
    if kind=="wild" then
        local level = T.stage(c.n,threshold)
        if level>c.paint and self:paintCell(c,level) then c.paint=level end
    end
end

-- Spread restoration across the original footprint. A crop always has a
-- three-month schedule. One-day recovery waits for a full day of inactivity.
function T:recover(c)
    local crop = c.kind=="crop"
    local choice = self.settings[2]
    if not crop and choice==1 then return end
    local elapsed = self.months-c.months
    local duration = crop and 3 or choice-2
    if not crop and choice==2 then elapsed,duration=self.days-c.days,1 end
    local due = 1 + (c.i*13+c.j*7)%duration
    if elapsed+1e-6 < due then return end
    if not self:protected(c.i*.5+.25,c.j*.5+.25) then
        self:restore(c)
    end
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

function T:configure(index,value)
    if not self.host or self.readOnly or not self.limits[index] or type(value)~="number"
            or value%1~=0 or value<1 or value>self.limits[index] or value==self.settings[index] then return end
    self.settings[index]=value
    self:syncConfig()
end
