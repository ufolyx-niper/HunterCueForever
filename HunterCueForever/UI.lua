-- SPDX-License-Identifier: MIT
-- Icon surface with optional native waiting numbers; optional short action and coverage labels.
local _,ns=...
local root,group,mainButton,icon,cd
local buttons,slots={},{}
local layout
local lastState,lastOutput={},{}
local displayedKey,displayedID,wasPreview
local renderFault=false
local trackingIcon
local trackingView,trackingBar,trackingFill
local trackingCells={}
local paintedIcons,trackingWidth
local function PrepareTrackingDisplay()
    trackingView=CreateFrame("Frame",nil,root)
    trackingView:Hide()
    trackingView:EnableMouse(false)
    trackingView:SetClipsChildren(true)
    trackingView:SetAllPoints(trackingIcon)
    trackingBar=CreateFrame("StatusBar",nil,trackingView)
    trackingBar:EnableMouse(false)
    trackingBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    trackingBar:SetReverseFill(true)
    trackingBar:SetMinMaxValues(0,16)
    trackingBar:SetAlpha(0)
    trackingFill=trackingBar:GetStatusBarTexture()
    assert(trackingFill)
    -- Cells belong to the viewport, independent of the invisible bar's alpha.
    for kind=1,7 do
        local cell=trackingView:CreateTexture(nil,"ARTWORK")
        cell:SetTexCoord(.08,.92,.08,.92)
        cell:Hide()
        trackingCells[kind]=cell
    end
end
local function SizeTrackingDisplay(size)
    -- Four units of blank space between adjacent images absorb pixel rounding.
    local pitch=size+4
    trackingBar:SetSize(16*pitch,size)
    trackingBar:SetPoint("TOPRIGHT",trackingView,"TOPRIGHT",4,0)
    for kind,cell in ipairs(trackingCells) do
        cell:SetSize(size,size)
        cell:SetPoint("TOPLEFT",trackingFill,"TOPLEFT",(kind-1)*pitch,0)
    end
    trackingWidth=size
end
local function SetNativeValue(value)
    if trackingWidth~=ns.db.trackingSize then SizeTrackingDisplay(ns.db.trackingSize) end
    trackingBar:SetValue(value)
end
function ns.SetTrackingDisplayValue(value)
    if not trackingFill then return false end
    return pcall(SetNativeValue,value)
end
local function PaintTrackingCells(icons)
    if not trackingFill then return end
    if not icons then trackingView:Hide();return end
    if paintedIcons~=icons then
        for kind,cell in ipairs(trackingCells) do
            local texture=icons[kind]
            if texture then cell:SetTexture(texture) end
            cell:SetShown(texture~=nil)
        end
        paintedIcons=icons
    end
    trackingView:Show()
end
function ns.HideTracking()
    lastState.trackingIcon=nil;lastState.nativeTrackingIcons=nil
    if trackingView then trackingView:Hide() end
    if trackingIcon then trackingIcon:Hide() end
end
local names={arcane="奥射",aimed="瞄准",sniper="狙击",volley="乱射",multi="多重",hawk="雄鹰",
    raptor="猛禽",mongoose="猫鼬",strider="陆行鸟",immolation="献祭",explosive="爆炸"}
local function Label(owner,anchor)
    local label=owner:CreateFontString(nil,"OVERLAY","GameFontNormal")
    local path=label:GetFont()
    if path then label:SetFont(path,13,"OUTLINE") end
    label:SetPoint("BOTTOM",anchor,"BOTTOM",0,1)
    label:Hide()
    return label
end
local function Render()
    if not root then return end
    if ns.RefreshEditControls then ns.RefreshEditControls() end
    if ns.UpdateStingPreview then ns.UpdateStingPreview() end
    local preview=ns.preview==true
    if ns.RefreshMana then ns.RefreshMana() end
    local visible=ns.ShouldShow(ns.db,lastState,preview) and (not renderFault or preview)
    root:SetFrameStrata(preview and "DIALOG" or "MEDIUM")
    root:SetShown(visible)
    group:SetFrameStrata(preview and "DIALOG" or "MEDIUM")
    group:SetShown(visible and #slots>0);group:EnableMouse(preview)
    root:EnableMouse(preview)
    local key=preview and "arcane" or lastOutput.key
    if key=="mark" or key=="sting" or key=="auto" then key=nil end
    mainButton:SetShown(visible and key~=nil);mainButton:EnableMouse(visible and key~=nil and not preview and not lastState.inCombat)
    local wait=not preview and lastOutput.wait==true
    local caption=key and names[key]
    if caption and lastOutput.stop and not preview then caption="停步"..caption
    elseif caption and wait and not lastOutput.waitRemaining then
        local code=lastOutput.waitCode
        local reason=ns.waitText[code] or "核对"
        if code=="gcd" then caption=reason
        elseif code=="own" then caption=caption..reason
        else caption=reason..caption end
    end
    if not key and lastState.target and lastState.playerAlive then
        caption=lastOutput.tooLate and "即将结束" or lastState.casting and "施法中" or lastState.scanBlocked and "确认中"
            or lastState.ranged==false and "调距离" or lastState.moving and "移动中" or "等待"
    end
    local compact=ns.db.mainSize<44 and key and ns.db.previewNumbers and (preview or (not lastOutput.stop and wait and lastOutput.waitRemaining and lastOutput.waitRemaining>0))
    ns.actionLabel:SetShown(visible and ns.db.cueLabels and caption~=nil and not compact)
    if caption then
        if ns.db.mainSize<44 and key and wait and not lastOutput.waitRemaining then
            caption=lastOutput.waitCode=="gcd" and "公冷" or ns.waitText[lastOutput.waitCode] or "核对"
        end
        ns.actionLabel:SetText(caption)
        if wait or not key then ns.actionLabel:SetTextColor(1,.84,.38) else ns.actionLabel:SetTextColor(1,1,1) end
    end
    if key then
        local id=ns.known[key]
        if key~=displayedKey or id~=displayedID or preview~=wasPreview then
            icon:SetTexture(ns.SpellIcon(key));displayedKey=key;displayedID=id
        end
        local seconds=preview and 2 or lastOutput.waitRemaining
        icon:SetDesaturated(wait)
        ns.DrawMainCooldown(cd,key,lastState,lastOutput,preview)
        local showDigits=(preview or lastOutput.wait) and not (not preview and lastOutput.stop and ns.db.cueLabels and ns.db.mainSize<44) and ns.db.previewNumbers and type(seconds)=="number" and seconds>0
        if showDigits then
            ns.waitDigits:SetText((lastOutput.estimated and "~" or "")..(lastOutput.comparison and seconds<1 and string.format("%.1f",math.ceil(seconds*10)/10) or math.ceil(seconds)))
            if ns.waitDigits.hcfSize~=ns.db.previewFontSize then
                local path,_,flags=ns.waitDigits:GetFont()
                if path then ns.waitDigits:SetFont(path,ns.db.previewFontSize,flags);ns.waitDigits.hcfSize=ns.db.previewFontSize end
            end
        end
        ns.waitDigits:SetShown(showDigits==true)
        local font=cd.GetCountdownFontString and cd:GetCountdownFontString()
        if font and font.GetFont and font.SetFont and (font~=cd.hcfFontObject or cd.hcfFontSize~=ns.db.previewFontSize) then
            local path,_,flags=font:GetFont()
            if path and font:SetFont(path,ns.db.previewFontSize,flags)~=false then
                cd.hcfFontObject=font;cd.hcfFontSize=ns.db.previewFontSize
            end
        end
    else ns.waitDigits:Hide();cd:Clear();displayedKey=nil;displayedID=nil end
    PaintTrackingCells(visible and not preview and ns.db.trackingReminder and lastState.nativeTrackingIcons)
    local texture=preview and 132328 or lastState.trackingIcon
    if visible and ns.db.trackingReminder and texture then
        trackingIcon:SetTexture(texture);trackingIcon:Show()
    else trackingIcon:Hide() end
    if preview and not wasPreview then root:Raise() end
    wasPreview=preview
    local ready=ns.BurstReady(lastState);local mark,canMark=ns.MarkCue(lastState)
    if preview then mark="missing";canMark=true end
    ready.mark=mark~=nil and (mark~="unknown" or ns.db.cueLabels)
    local enabled={};for _,k in ipairs(slots) do enabled[k]=true end
    for _,k in ipairs(ns.reminderOrder) do
        local b=buttons[k]
        local shown=visible and enabled[k] and (preview or ready[k]==true) or false
        b:SetFrameStrata(preview and "DIALOG" or "MEDIUM")
        b:SetShown(shown);b:EnableMouse(shown and not preview and not lastState.inCombat)
        if shown then b.icon:SetTexture(ns.SpellIcon(k)) end
        if k=="mark" then
            local soon=mark=="soon"
            b.icon:SetDesaturated(not canMark and not soon)
            ns.markLabel:SetShown(shown and ns.db.cueLabels)
            ns.markLabel:SetText(soon and "|cffffcb47将到期|r" or mark=="unknown" and "|cffcccccc未确认|r"
                or canMark and "|cffff6666缺印记|r" or "|cffffcc99缺印记|r")
            ns.SetGlow(b,shown and ns.db.markGlow and (canMark or soon),b.visualSize or ns.db.burstSize)
        elseif ns.burstOption[k] then ns.SetGlow(b,shown and ns.db.burstGlow,b.visualSize or ns.db.burstSize) end
    end
end
function ns.ApplyUI()
    if not root then return end
    ns.MigrateGroup()
    layout=ns.IconLayout(ns.db,0);ns.hudLayout=layout
    root:SetSize(layout.width,layout.height)
    local x,y,fit,ax,ay=ns.LayoutGeometry(ns.db,UIParent:GetWidth(),UIParent:GetHeight(),layout)
    ns.appliedX=x;ns.appliedY=y;ns.appliedScale=fit
    if not ns.dragging then root:SetScale(fit);root:ClearAllPoints();root:SetPoint("CENTER",UIParent,"CENTER",ax,ay) end
    mainButton:SetSize(ns.db.mainSize,ns.db.mainSize);mainButton:ClearAllPoints()
    mainButton:SetPoint("TOPLEFT",root,"TOPLEFT",layout.mainX,0)
    local side=ns.db.trackingSide
    local reach=(ns.db.mainSize/2+4+ns.db.trackingSize)*fit
    local halfWidth=UIParent:GetWidth()/2
    if side=="right" and x+reach>halfWidth then side="left"
    elseif side=="left" and x-reach < -halfWidth then side="right" end
    trackingIcon:SetSize(ns.db.trackingSize,ns.db.trackingSize);trackingIcon:ClearAllPoints()
    if side=="right" then trackingIcon:SetPoint("LEFT",mainButton,"RIGHT",4,0)
    else trackingIcon:SetPoint("RIGHT",mainButton,"LEFT",-4,0) end
    if not ns.groupDragging then
        slots=ns.ReminderSlots(ns.db,ns.known)
        local gl=ns.GroupLayout(ns.db,#slots,slots[#slots]=="mark");ns.groupLayout=gl
        local gx,gy=ns.GroupOrigin(ns.db,ns.known)
        local x,y,scale,ax,ay=ns.GroupGeometry(gx,gy,UIParent:GetWidth(),UIParent:GetHeight(),gl)
        ns.groupAppliedX=x;ns.groupAppliedY=y;ns.groupAppliedScale=scale
        group:SetSize(gl.width,gl.height);group:SetScale(scale);group:ClearAllPoints()
        group:SetPoint("CENTER",UIParent,"CENTER",ax,ay)
        for i,k in ipairs(slots) do
            local b=buttons[k];b.visualSize=k=="mark" and gl.markSize or gl.size;b:SetSize(b.visualSize,b.visualSize);b:ClearAllPoints()
            b:SetPoint("CENTER",group,"CENTER",gl.firstOffset+gl.dir*((i-1)*gl.pitch+(k=="mark" and gl.markShift or 0)),0)
        end
    end
    if ns.ApplySting then ns.ApplySting() end
    Render()
end
local function AbortDrag()
    if ns.dragging then root:StopMovingOrSizing();root:SetUserPlaced(false);ns.dragging=false;ns.ApplyUI() end
    if ns.groupDragging then group:StopMovingOrSizing();group:SetUserPlaced(false);ns.groupDragging=false;ns.ApplyUI() end
end
function ns.EndPreview()
    ns.preview=false;AbortDrag()
    if ns.StopStingDrag then ns.StopStingDrag(false) end
    Render()
end
function ns.FinishPreview()
    if ns.dragging then root:GetScript("OnDragStop")(root) end
    if ns.groupDragging then group:GetScript("OnDragStop")(group) end
    if ns.StopStingDrag then ns.StopStingDrag(true) end
    ns.EndPreview()
    if ns.RefreshOptions then ns.RefreshOptions() end
end
function ns.TogglePreview()
    if ns.LayoutLockedByCombat() then ns.EndPreview();return false end
    if ns.preview then ns.EndPreview() else ns.preview=true;Render() end;return true
end
local function OpenSettings() ns.Command("config") end
function ns.CreateUI()
    if root then return end
    root=CreateFrame("Frame","HunterCueForeverFrame",UIParent);ns.hud=root;ns.dragHandle=root
    root:SetMovable(true);root:SetUserPlaced(false);root:SetClampedToScreen(true);root:RegisterForDrag("LeftButton")
    root:SetScript("OnDragStart",function()
        if ns.preview and not ns.db.locked and not ns.LayoutLockedByCombat() then ns.dragging=true;root:StartMoving() end
    end)
    root:SetScript("OnDragStop",function()
        if not ns.dragging then return end
        if ns.LayoutLockedByCombat() then AbortDrag();return end
        root:StopMovingOrSizing();root:SetUserPlaced(false);ns.dragging=false
        local x,y=root:GetCenter();local px,py=UIParent:GetCenter()
        if x and y and px and py then
            local dx,dy=ns.CenterToParent(x,y,root:GetEffectiveScale(),UIParent:GetEffectiveScale(),px,py)
            ns.SavePosition(dx,dy+layout.mainOffset*ns.appliedScale)
            ns.ApplyUI();if ns.RefreshOptions then ns.RefreshOptions() end
        end
    end)
    mainButton=CreateFrame("Button",nil,root);ns.mainButton=mainButton
    mainButton:RegisterForClicks("RightButtonUp");mainButton:SetScript("OnClick",OpenSettings)
    trackingIcon=root:CreateTexture(nil,"ARTWORK");ns.trackingIcon=trackingIcon;trackingIcon:Hide()
    local nativeReady=pcall(PrepareTrackingDisplay)
    if not nativeReady then trackingFill=nil end
    ns.trackingViewport=trackingView
    icon=mainButton:CreateTexture(nil,"ARTWORK");mainButton.icon=icon;icon:SetAllPoints(mainButton);icon:SetTexCoord(.08,.92,.08,.92)
    cd=CreateFrame("Cooldown",nil,mainButton,"CooldownFrameTemplate");cd:SetAllPoints(mainButton);ns.mainCooldown=cd
    local overlay=CreateFrame("Frame",nil,mainButton)
    overlay:SetAllPoints(mainButton)
    overlay:SetFrameLevel(cd:GetFrameLevel()+1)
    overlay:EnableMouse(false)
    local captionLayer=CreateFrame("Frame",nil,root)
    captionLayer:SetAllPoints(mainButton);captionLayer:EnableMouse(false)
    captionLayer:SetFrameLevel(overlay:GetFrameLevel()+1)
    ns.actionLabel=Label(captionLayer,mainButton)
    local digits=overlay:CreateFontString(nil,"OVERLAY","GameFontNormalLarge")
    digits:SetPoint("CENTER",mainButton,"CENTER",0,4)
    digits:Hide()
    ns.waitDigits=digits
    cd:SetDrawSwipe(true)
    cd.noCooldownCount=true;cd:SetHideCountdownNumbers(true);cd:SetDrawEdge(false);cd:SetDrawBling(false)
    group=CreateFrame("Frame","HunterCueForeverBurstGroup",UIParent);ns.burstGroup=group
    group:SetMovable(true);group:SetUserPlaced(false);group:SetClampedToScreen(true);group:RegisterForDrag("LeftButton")
    group:SetScript("OnDragStart",function()
        if ns.preview and not ns.db.locked and not ns.LayoutLockedByCombat() then ns.groupDragging=true;group:StartMoving() end
    end)
    group:SetScript("OnDragStop",function()
        if not ns.groupDragging then return end
        if ns.LayoutLockedByCombat() then AbortDrag();return end
        group:StopMovingOrSizing();group:SetUserPlaced(false);ns.groupDragging=false
        local x,y=group:GetCenter();local px,py=UIParent:GetCenter()
        if x and y and px and py then
            x,y=ns.CenterToParent(x,y,group:GetEffectiveScale(),UIParent:GetEffectiveScale(),px,py)
            ns.db.burstX=math.max(-4000,math.min(4000,x+ns.groupLayout.firstOffset*ns.groupAppliedScale))
            ns.db.burstY=math.max(-4000,math.min(4000,y))
            ns.db.groupLayoutVersion=1 -- A deliberate drag overrides any still-pending automatic migration.
        end
        ns.ApplyUI();if ns.RefreshOptions then ns.RefreshOptions() end
    end)
    for _,key in ipairs(ns.reminderOrder) do
        local b=CreateFrame("Button",nil,group);b:RegisterForClicks("RightButtonUp");b:SetScript("OnClick",OpenSettings)
        b.icon=b:CreateTexture(nil,"ARTWORK");b.icon:SetAllPoints(b);b.icon:SetTexCoord(.08,.92,.08,.92)
        ns.CreateGlow(b,ns.db.burstSize)
        if key=="mark" then
            local layer=CreateFrame("Frame",nil,b);layer:SetAllPoints(b);layer:EnableMouse(false)
            layer:SetFrameLevel(b:GetFrameLevel()+3)
            ns.markLabel=Label(layer,b)
        end
        b:Hide();buttons[key]=b
    end
    ns.burstButtons=buttons;ns.ApplyUI()
end
function ns.UpdateUI(s,out)
    lastState=s;lastOutput=out;renderFault=false
    if s.inCombat and ns.preview then ns.EndPreview() end
    Render()
end
function ns.ShowError()
    renderFault=true
    if ns.preview then Render();return end
    lastOutput={}
    if root then
        root:Hide();group:Hide();mainButton:Hide();ns.waitDigits:Hide();cd:Clear()
        for key,b in pairs(buttons) do
            b:Hide();ns.SetGlow(b,false,b.visualSize or ns.db.burstSize)
        end
    end
end
