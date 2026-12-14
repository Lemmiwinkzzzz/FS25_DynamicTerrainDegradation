local T=DTD
local L=T.label
local function options()
    local choices={
        {"1","2","3","4","5"},
        {L("off"),L("day"),L("month"),L("two"),L("three")}
    }
    local labels={
        {L("passes"),L("passesHelp")},
        {L("recovery"),L("recoveryHelp")}
    }

    return choices,labels
end

function T:refreshMenu()
    local menu=self.menu
    if not menu then return end
    menu.updating=true
    for index,opt in ipairs(menu.options) do
        if opt:getState()~=self.settings[index] then opt:setState(self.settings[index]) end
        opt:setDisabled(not self.host or not self.active)
    end
    menu.updating=false
end

local function focus(element)
    if FocusManager then element.focusId=FocusManager:serveAutoFocusId() end
    for _,child in ipairs(element.elements or {}) do focus(child) end
end

function T:showSettings(page)
    if not self.active or not page.generalSettingsLayout or not page.controlsList then return end
    if page.dtdMenu then self.menu=page.dtdMenu; self:refreshMenu(); return end
    local choices,labels=options()
    local layout=page.generalSettingsLayout
    local template=page.multiVolumeVoiceBox
    local header
    for _,row in ipairs(layout.elements) do
        local opt=row.elements and row.elements[1]
        if row.name=="sectionHeader" then header=row end
        if not template and opt and opt.setTexts and opt.getState then template=row end
    end
    if not template then return end
    local menu={name=page.name,options={},rows={},updating=true}
    self.menu,page.dtdMenu=menu,menu
    local function attach(base,id)
        local row=base:clone(layout)
        row.id="dtdRow"..id
        focus(row)
        table.insert(page.controlsList,row)
        table.insert(menu.rows,row)
        return row
    end
    if header then attach(header,0):setText("Dynamic Terrain Degradation"..(self.host and "" or L("host"))) end
    for i,values in ipairs(choices) do
        local index=i
        local row=attach(template,i)
        local opt=row.elements[1]
        opt.id="dtdOption"..i
        opt.target=menu
        local callback="dtdClick"..i
        menu[callback]=function()
            if menu.updating then return end
            T:configure(index,opt:getState())
            T:refreshMenu()
        end
        opt:setCallback("onClickCallback",callback)
        opt:setTexts(values)
        menu.options[i]=opt
        if row.elements[2] then row.elements[2]:setText(labels[i][1]) end
        if opt.elements and opt.elements[1] then opt.elements[1]:setText(labels[i][2]) end
    end
    self:refreshMenu()
    if FocusManager and FocusManager.currentFocusData then
        for _,row in ipairs(menu.rows) do
            FocusManager:loadElementFromCustomValues(row,nil,nil,false,false)
        end
    end
    layout:invalidateLayout()
end

function T:hookMenu()
    local frame=InGameMenuSettingsFrame
    if not frame or not frame.onFrameOpen then return end
    frame.onFrameOpen=Utils.appendedFunction(frame.onFrameOpen,function(page) T:showSettings(page) end)
    -- Some cloned selectors move without invoking the template callback.
    local function poll(page)
        if not T.active or not T.host or not T.menu or page.dtdMenu~=T.menu or T.menu.updating then return end
        for i,opt in ipairs(T.menu.options) do
            if opt:getState()~=T.settings[i] then T:configure(i,opt:getState()); T:refreshMenu() end
        end
    end
    if frame.update then frame.update=Utils.appendedFunction(frame.update,poll) end
    if frame.onFrameClose then frame.onFrameClose=Utils.appendedFunction(frame.onFrameClose,poll) end
end
