-- Diagnostic C only. Compare the mission renderer with the separate
-- renderer using the same saved lines and the same startup delay.
local T=DTD
T.testNativeReplay=true
local HOLDER="data/shared/materialHolders/tireTrackMaterialHolder.i3d"
local SEGMENTS=16384 -- FS25 reports 16384 as the maximum for a tire track system.
local TRACKS=16
local DEFAULT_ATLAS=32 -- Trial value only if neither the game nor holder exposes a size.

local function validSize(n)
    return type(n)=="number" and n>0 and n<=1024 and n%1==0
end

local function metadata(obj)
    if type(obj)~="table" then return end
    for key,value in pairs(obj) do
        if validSize(value) and type(key)=="string" and key:lower():gsub("_","")=="atlassize" then
            return value
        end
    end
end

-- Inspect only the private copy of the base game holder.
local function inspect(node,found,depth)
    if depth>8 then return end
    if getNumOfUserAttributes and getUserAttributeByIndex then
        for i=0,getNumOfUserAttributes(node)-1 do
            local value,key=getUserAttributeByIndex(node,i)
            if type(key)=="string" and key:lower()=="atlassize" and validSize(tonumber(value)) then
                found.size=tonumber(value)
            end
        end
    end
    if getHasClassId(node,ClassIds.SHAPE) then
        found[#found+1]=node
    end
    for i=0,getNumOfChildren(node)-1 do inspect(getChildAt(node,i),found,depth+1) end
end

local function remove(id)
    if id and id~=0 and (not entityExists or entityExists(id)) then delete(id) end
end

function T:releaseWear()
    local w=self.traces
    if not w then return end
    if w.native and g_currentMission and g_currentMission.tireTrackSystem==w.native then
        for _,h in ipairs(w.handles) do pcall(w.native.destroyTrack,w.native,h.id) end
    end
    w.native=nil
    if w.id then
        for _,h in ipairs(w.handles) do pcall(destroyTrack,w.id,h.id) end
        pcall(remove,w.id)
    end
    pcall(remove,w.holder)
    w.handles,w.id,w.holder={},nil,nil
end

function T:wearFailure(reason)
    local w=self.traces
    if w.failed then return end
    w.failed=true
    print("[DTD] Wear Track display paused. "..tostring(reason))
    self:releaseWear()
end

function T:openWearRenderer()
    local w=self.traces
    local native=g_currentMission.tireTrackSystem
    if not native or w.failed then return false end
    if w.native then
        if w.native~=native then return self:wearFailure("Mission tire track system changed.") end
        return true
    end
    if w.id then return true end
    if getTyreTracksSegmentsCoeff and getTyreTracksSegmentsCoeff()<=0 then return false end
    if T.testNativeReplay then
        for _,name in ipairs({"createTrack","addTrackPoint","cutTrack","destroyTrack"}) do
            if type(native[name])~="function" then
                return self:wearFailure("Mission tire track system missing "..name)
            end
        end
        w.native=native
        print("[DTD] Wear Tracks. Native replay test. Shares capacity with Fleeting Tracks.")
        return true
    end
    if not (createTyreTrackSystem and createTrack and addTrackPoint and cutTrack and destroyTrack
        and eraseParallelogram and loadI3DFile and getRootNode and ClassIds and ClassIds.SHAPE
        and getHasClassId and getNumOfChildren and getChildAt and delete) then
        return self:wearFailure("Track or material functions unavailable.")
    end
    -- Physics and onCreate callbacks must both stay off. The holder's
    -- callback normally installs the game's own system on the mission.
    local root=loadI3DFile(HOLDER,false,false,false)
    if type(root)~="number" or root<=0 then return self:wearFailure("Tire material unavailable.") end
    w.holder=root
    local found={}
    inspect(root,found,0)
    if #found~=1 then return self:wearFailure("Tire material shape count "..#found) end
    local size=found.size or metadata(native) or metadata(TireTrackSystem)
    local nativeId=native.tireTrackSystemId or native.systemId
    local id=createTyreTrackSystem(getRootNode(),found[1],TRACKS,SEGMENTS,size or DEFAULT_ATLAS,self.world.root)
    if type(id)~="number" or id<=0 or id==nativeId then
        return self:wearFailure("A separate tire track system was not available.")
    end
    w.id=id
    print(string.format("[DTD] Wear Tracks. Private ID %s, game ID %s, segments %d, atlas %d (%s).",
        tostring(id),tostring(nativeId or "unknown"),SEGMENTS,size or DEFAULT_ATLAS,
        size and "detected" or "assumed"))
    return true
end

-- Native replay owns a small set of tracks per visible tile. A cell
-- change releases those tracks and schedules the surviving lines again.
-- Never apply a replay area erase to the mission tire track system.
function T:eraseWearArea(x,z,side)
    local w=self.traces
    if w.native then
        if not g_currentMission or w.native~=g_currentMission.tireTrackSystem then
            return self:wearFailure("Mission tire track system changed.")
        end
        local key=T.id(math.floor(x/16),math.floor(z/16))
        local v=w.visible[key]
        if not v then return end
        for i=#w.handles,1,-1 do
            if w.handles[i].tile==key then
                local handle=table.remove(w.handles,i)
                local ok,err=pcall(w.native.destroyTrack,w.native,handle.id)
                if not ok then return self:wearFailure(err) end
            end
        end
        v.id,v.dirty,v.jobs,v.build,v.resume,v.changes={},true,nil,nil,nil,nil
    elseif w.id then
        local ok,err=pcall(eraseParallelogram,w.id,x,z,side,0,0,side)
        if not ok then self:wearFailure(err) end
    end
end
