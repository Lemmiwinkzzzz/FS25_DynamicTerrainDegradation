-- Protected areas belong to the host. Draft geometry stays separate from
-- live simulation data until Save. The game owns the camera and text input.
local T=DTD
local L=T.label
local function register(input)
    if not T.active or not T.host or not T.editor or not input or input.dtdKey
        or not input.player or not input.player.isOwner then return end
    g_inputBinding:beginActionEventsModification(PlayerInputComponent.INPUT_CONTEXT_NAME)
    local ok,id=g_inputBinding:registerActionEvent(InputAction.DFT_AREAS,input,function()
        if T.active and T.host and not g_gui:getIsGuiVisible() then g_gui:showGui("DTDAreas") end
    end,false,true,false,true)
    if ok and id then
        input.dtdKey=id
        g_inputBinding:setActionEventTextVisibility(id,false)
    end
    g_inputBinding:endActionEventsModification()
end

function T:hookEditor()
    if not PlayerInputComponent or not PlayerInputComponent.registerActionEvents then return end
    PlayerInputComponent.registerActionEvents=Utils.appendedFunction(PlayerInputComponent.registerActionEvents,register)
    if PlayerInputComponent.unregisterActionEvents then
        PlayerInputComponent.unregisterActionEvents=Utils.appendedFunction(PlayerInputComponent.unregisterActionEvents,
            function(input) input.dtdKey=nil end)
    end
end

function T:prepareEditor()
    if self.editor or not g_localPlayer or not g_gui or not GuiTopDownCamera
            or not GuiTopDownCursor or not DTDAreas or not g_localPlayer.inputComponent then return end
    g_gui.presets.dtdPixel=self.directory.."gui/pixel.dds"
    self.editor=DTDAreas.new()
    g_gui:loadGui(self.directory.."gui/Areas.xml","DTDAreas",self.editor)
    register(g_localPlayer.inputComponent)
end

function T:closeEditor()
    local e=self.editor
    if not e then return end
    if e.open then g_gui:showGui("") end
    if g_gui and g_gui.screenControllers and g_gui.screenControllers[e:class()]==e then
        g_gui.screenControllers[e:class()]=nil
        if g_gui.screens then g_gui.screens[e:class()]=nil end
        if g_gui.guis then g_gui.guis.DTDAreas=nil end
        if g_gui.nameScreenTypes then g_gui.nameScreenTypes.DTDAreas=nil end
    end
    e:delete()
    self.editor=nil
end

if not ScreenElement then return end
DTDAreas={}
local E=DTDAreas
local meta=Class(E,ScreenElement)
function E.new() return ScreenElement.new(nil,meta) end

function E:onGuiSetupFinished()
    E:superClass().onGuiSetupFinished(self)
    self.input=self:getDescendantById("areaName")
end

function E:onOpen()
    E:superClass().onOpen(self)
    self.open=true
    self.list,self.undoList,self.actions,self.buttons=T.copy(T.zones),{},{},{}
    self.index,self.draft,self.notice=1,nil,L("intro")
    self.dirty,self.confirm,self.spin,self.drag=false,nil,nil,nil
    self.mx,self.my,self.edge=.5,.5,.25
    self.brush=self.brush or Overlay.new(T.directory.."gui/pixel.dds",0,0,1,1)
    self.cam=self.cam or GuiTopDownCamera.new()
    self.pick=self.pick or GuiTopDownCursor.new()
    g_inputBinding:setContext("DTD_AREA_EDIT")
    self.cam:setTerrainRootNode(g_currentMission.terrainRootNode)
    self.cam.onRotate=function() end
    self.cam.onTilt=function() end
    self.pick:setTerrainOnly(true)
    self.cam:activate()
    self.pick:activate()
    self.cam:resetInputState()
    self.cam.zoomFactor,self.cam.targetZoomFactor=.05,.05
    self.cam.mouseDisabled,self.pick.mouseDisabled=false,false
    local x,_,z=g_localPlayer:getPosition()
    self.cam:setCameraPosition(x,z)
    for _,name in ipairs({"DFT_POINT","DFT_UNDO","DFT_TURN","DFT_DONE","MENU_BACK"}) do
        local key=InputAction[name]
        local hold=name=="DFT_POINT" or name=="DFT_TURN"
        local _,id=g_inputBinding:registerActionEvent(key,self,self.enqueue,hold,true,false,true)
        if id then g_inputBinding:setActionEventTextVisibility(id,false) end
    end
end

function E:onClose()
    self.open=false
    self:cancelName()
    self.cam:resetInputState()
    self.cam:deactivate()
    self.pick:deactivate()
    g_inputBinding:removeActionEventsByTarget(self)
    g_inputBinding:revertContext()
    E:superClass().onClose(self)
end

function E:delete()
    if self.open then self:onClose() end
    if self.cam then self.cam:delete(); self.pick:delete(); self.brush:delete() end
    E:superClass().delete(self)
end

function E:snapshot()
    local h=self.undoList
    if #h>=32 then table.remove(h,1) end
    -- Committed polygons are replaced wholesale. Only the open draft mutates.
    local list={}
    for i,v in ipairs(self.list) do list[i]=v end
    h[#h+1]={list=list,index=self.index,draft=T.copy(self.draft),dirty=self.dirty}
    self.dirty=true
    self.confirm=nil
end

function E:rename()
    local z=self.list[self.index]
    if not self.input or not z then return end
    self.typing=true
    self.cam:resetInputState()
    self.input:setVisible(true)
    self.input:setDisabled(false)
    self.input:setText(z.name)
    FocusManager:setFocus(self.input)
    self.input:setForcePressed(true)
end

function E:confirmName()
    if not self.typing then return end
    local text=self.input:getText():gsub("%c"," "):match("^%s*(.-)%s*$")
    if text~="" then
        self:snapshot()
        self.list[self.index]={name=text,points=self.list[self.index].points}
    end
    self:cancelName()
end

function E:cancelName()
    self.typing=false
    if self.input then self.input:setForcePressed(false); self.input:setVisible(false) end
end

function E:onClickBack()
    if self.typing then self:cancelName()
    elseif self.draft then self.draft=nil; self.drag=nil; self.notice=L("cancelled")
    elseif self.dirty and self.confirm~="exit" then self.confirm="exit"; self.notice=L("discard")
    else g_gui:showGui("") end
    return true
end

function E:command(id)
    local z=self.list[self.index]
    if id=="back" then return self:onClickBack() end
    if id~="delete" then self.confirm=nil end
    if id=="undo" then
        local step=table.remove(self.undoList)
        if step then
            self.list,self.index,self.draft,self.dirty=step.list,step.index,step.draft,step.dirty
            self.drag=nil
            self.notice=L("undone")
        end
    elseif self.draft then
        if id=="done" then
            local d=self.draft
            if not T.validPolygon(d.points) then
                self.notice=L("invalid")
                return
            end
            self:snapshot()
            self.index=d.index
            self.list[d.index]={name=d.name,points=d.points}
            self.draft=nil
            self.notice=L("ready")
            if d.new then self:rename() end
        elseif id=="remove" and self.draft.point then
            self:snapshot()
            table.remove(self.draft.points,self.draft.point)
            self.draft.point=nil
        end
    elseif id=="new" then
        if #self.list>=64 then self.notice=L("limit"); return end
        self.draft={name=L("default")..(#self.list+1),points={},index=#self.list+1,new=true}
        self.notice=L("click")
    elseif id=="edit" and z then
        self.draft={name=z.name,points=T.copy(z.points),index=self.index}
        self.notice=L("drag")
    elseif id=="name" then self:rename()
    elseif id=="delete" and z then
        if self.confirm~="delete" then self.confirm="delete"; self.notice=L("confirm"); return end
        self:snapshot()
        table.remove(self.list,self.index)
        self.index=math.max(1,math.min(#self.list,self.index))
        self.notice=L("removed")
    elseif (id=="next" or id=="prev") and z then
        self.index=(self.index-1+(id=="next" and 1 or -1))%#self.list+1
    elseif id=="locate" and z then
        self.cam:setCameraPosition(z.points[1].x,z.points[1].z)
    elseif id=="home" then
        local x,_,p=g_localPlayer:getPosition()
        self.cam:setCameraPosition(x,p)
    elseif id=="save" or id=="close" then
        T:setZones(T.copy(self.list))
        for _,c in ipairs(T.order) do
            if T:protected(c.i*.5+.25,c.j*.5+.25) then T:mark(c,0) end
        end
        self.undoList,self.dirty={},false
        self.notice=L("saved")
        if id=="close" then g_gui:showGui("") end
    end
end

function E:enqueue(action,value)
    if self.open and not self.typing then table.insert(self.actions,{action,value}) end
end

function E:mouseEvent(x,y,down,up,button,used)
    self.mx,self.my=x,y
    if self.typing then
        if not used then self.input:mouseEvent(x,y,down,up,button,false) end
        return true
    end
    if self.spin then
        self.cam.targetRotation=(self.cam.targetRotation or self.cam.cameraRotY or 0)+(self.spin-x)*6
        self.spin=x
    elseif x>self.edge then
        self.cam:mouseEvent(x,y,down,up,button)
        self.pick:mouseEvent(x,y,down,up,button)
    end
    return E:superClass().mouseEvent(self,x,y,down,up,button,used)
end

function E:keyEvent(code,sym,mod,down,used)
    if self.typing then
        if not used then self.input:keyEvent(code,sym,mod,down,false) end
        return true
    end
    return E:superClass().keyEvent(self,code,sym,mod,down,used)
end

function E:click()
    for _,b in ipairs(self.buttons) do
        if self.mx>=b.x and self.mx<=b.x+b.w and self.my>=b.y and self.my<=b.y+b.h then
            self:command(b.id)
            return
        end
    end
    local d=self.draft
    if not d or not self.hit then return end
    for i,p in ipairs(d.points) do
        local x,y,depth=project(p.x,T:height(p.x,p.z)+.35,p.z)
        if depth>0 and depth<1 and ((x-self.mx)*g_screenWidth)^2+((y-self.my)*g_screenHeight)^2<225 then
            self:snapshot()
            self.drag,d.point=i,i
            return
        end
    end
    if #d.points>=128 then self.notice=L("max"); return end
    self:snapshot()
    d.points[#d.points+1]=self.hit
    d.point=#d.points
end

function E:update(dt)
    E:superClass().update(self,dt)
    if not self.open then return end
    if self.typing then
        if not self.input.forcePressed then self.input:setForcePressed(true) end
        self.cam:resetInputState()
        self.actions={}
        return
    end
    local enabled=self.mx>self.edge and not self.spin
    self.cam.mouseDisabled,self.pick.mouseDisabled=not enabled,not enabled
    self.cam:setMouseEdgeScrollingActive(enabled and not self.drag)
    self.cam:setEdgeScrollingOffset(self.edge,0,1,1)
    self.cam.cursorLocked=self.spin~=nil or self.pick.isCatchingCursor==true
    self.cam:update(dt)
    self.hit=nil
    if enabled then
        self.pick:setCameraRay(self.cam:getPickRay())
        self.pick:update(dt)
        local x,z=self.pick.currentHitX,self.pick.currentHitZ
        local bound=(self.cam.terrainSize or 4096)/2
        if T.finite(x) and T.finite(z) and math.abs(x)<bound and math.abs(z)<bound then self.hit={x=x,z=z} end
    end
    if self.drag and self.draft and self.hit then self.draft.points[self.drag]=self.hit end
    for _,event in ipairs(self.actions) do
        if not self.open or self.typing then break end
        local key,pressed=event[1],event[2]~=0
        if key==InputAction.DFT_POINT then
            if pressed then self:click() else self.drag=nil end
        elseif key==InputAction.DFT_TURN then self.spin=pressed and self.mx or nil
        elseif key==InputAction.DFT_UNDO then self:command("undo")
        elseif key==InputAction.DFT_DONE then self:command("done")
        elseif key==InputAction.MENU_BACK then self:onClickBack() end
    end
    self.actions={}
end

local ink={.02,.056,.052,.97}
local normal={.062,.14,.136,1}
local accent={.48,.82,.22,1}
local white={.96,.99,.95,1}
local muted={.59,.73,.7,1}
local gold={1,.68,.18,1}
local function rect(self,x,y,w,h,c)
    self.brush:setColor(c[1],c[2],c[3],c[4])
    self.brush:setPosition(x,y)
    self.brush:setDimension(w,h)
    self.brush:render()
end

local function outline(self,points,color,edit)
    local a=points[#points]
    for i,b in ipairs(points) do
        if #points>1 then
            local count=math.min(40,math.max(1,math.ceil(math.sqrt((b.x-a.x)^2+(b.z-a.z)^2)/4)))
            local x,z=a.x,a.z
            local y=T:height(x,z)+.35
            for step=1,count do
                local u,v=a.x+(b.x-a.x)*step/count,a.z+(b.z-a.z)*step/count
                local h=T:height(u,v)+.35
                drawDebugLine(x,y,z,color[1],color[2],color[3],u,h,v,color[1],color[2],color[3],false)
                x,y,z=u,h,v
            end
        end
        if edit then
            local x,y,d=project(b.x,T:height(b.x,b.z)+.35,b.z)
            if d>0 and d<1 then
                rect(self,x-6/g_screenWidth,y-6/g_screenHeight,12/g_screenWidth,12/g_screenHeight,
                    self.draft.point==i and accent or white)
            end
        end
        a=b
    end
end

function E:draw()
    if not self.open then return end
    local d=self.draft
    for i,z in ipairs(self.list) do
        if not d or d.index~=i then outline(self,z.points,i==self.index and accent or muted,false) end
    end
    if d then outline(self,d.points,gold,true) end
    local h=math.min(.0012,1/780,g_screenWidth/g_screenHeight/1210)
    local w=h*g_screenHeight/g_screenWidth
    local left,top=.018,.94
    self.edge=left+360*w
    rect(self,left,top-706*h,360*w,706*h,ink)
    rect(self,left,top-4*h,360*w,4*h,accent)
    self.buttons={}
    setTextAlignment(RenderText.ALIGN_LEFT)
    local function label(x,y,str,size,color,bold,max)
        size=size*h
        if getTextWidth then size=size*math.min(1,(max or 316)*w/math.max(.001,getTextWidth(size,str))) end
        setTextColor(color[1],color[2],color[3],1)
        setTextBold(bold==true)
        renderText(left+x*w,top-y*h,size,str)
    end
    local function button(id,title,row,col,primary)
        local width=col and 153 or 316
        local x=col==2 and 185 or 22
        local pos=195+row*53
        local b={id=id,x=left+x*w,y=top-pos*h,w=width*w,h=43*h}
        self.buttons[#self.buttons+1]=b
        local over=self.mx>=b.x and self.mx<=b.x+b.w and self.my>=b.y and self.my<=b.y+b.h
        rect(self,b.x,b.y,b.w,b.h,over and white or primary and accent or normal)
        label(x+13,pos-14,title,17,(over or primary) and ink or white,true,width-26)
    end
    label(22,37,"DYNAMIC TERRAIN DEGRADATION",14,accent,true)
    label(22,78,L("areas"),31,white,true)
    local z=self.list[self.index]
    local title=d and (L("drawing")..#d.points..L("points")) or z and
        (self.index..L("of")..#self.list.."    "..z.name) or L("empty")
    label(22,125,title,19,gold,true)
    if d then
        button("done",L("finish"),0,nil,true)
        button("remove",L("remove"),1)
        button("undo",L("undo"),2,1)
        button("back",L("draft"),2,2)
        label(22,372,L("add"),17,white)
        label(22,403,L("move"),17,white)
        label(22,434,L("hint"),17,white)
    else
        button("new",L("new"),0,nil,true)
        if z then
            button("prev",L("prev"),1,1)
            button("next",L("next"),1,2)
            button("edit",L("edit"),2,1)
            button("locate",L("locate"),2,2)
            button("name",L("rename"),3,1)
            button("delete",L("delete"),3,2)
        end
        button("undo",L("undo"),4,1)
        button("home",L("home"),4,2)
        button("save",L("save"),7,1)
        button("back",L("cancel"),7,2)
        button("close",L("close"),8,nil,true)
    end
    label(22,453,L("pan"),16,muted)
    label(22,488,self.notice,17,gold)
    label(22,668,self.dirty and L("pending") or L("controls"),15,muted)
    if self.typing then
        rect(self,.24,.40,.52,.2,ink)
        setTextColor(1,1,1,1)
        renderText(.29,.552,.021,L("name"))
        renderText(.29,.431,.016,L("enter"))
    end
    setTextColor(1,1,1,1)
    setTextBold(false)
    E:superClass().draw(self)
end
