-- SPDX-License-Identifier: MIT
local _,ns=...
ns.optionViews={}
local enums={runeFirst={"demon","dark"},spec={"auto","bm","mm","sv"},mode={"balanced","conserve","burst"},
    targets={0,1,3,6},visibility={"always","target","combat"},weave={"normal","aggressive"},markReminder={"off","priority","all"},trackingSide={"right","left"},burstDirection={"right","left"}}
local labels={demon="恶魔符文",dark="黑暗符文",right="向右展开",left="向左展开",auto="自动识别",bm="兽王",mm="射击",sv="生存",balanced="均衡",conserve="省蓝",burst="全力",
    always="始终显示",target="有敌对目标时",combat="仅战斗中",normal="常规穿插",aggressive="积极穿插",off="关闭",priority="精英 / 首领（推荐）",all="所有敌对目标",[0]="自动估算",[1]="强制单体",[3]="强制 3+ 目标",[6]="强制 6+ 目标"}
local layoutFields={manaSize=true,manaGap=true,trackingSide=true,trackingSize=true,x=true,y=true,mainSize=true,burstSize=true,burstSpacing=true,rowGap=true,locked=true,stingSize=true,stingX=true,stingY=true,burstDirection=true,previewFontSize=true}
for key in pairs(ns.positionKeys) do layoutFields[key]=true end
local function ValidNumber(v) return type(v)=="number" and v==v and math.abs(v)<1e10 end
local function Refresh()
    if ns.ApplyUI then ns.ApplyUI() end
    ns.RefreshOptions()
end
function ns.SetPosition(x,y)
    if ns.LayoutLockedByCombat() or not ValidNumber(x) or not ValidNumber(y) or math.abs(x)>4000 or math.abs(y)>4000 then return false end
    ns.SavePosition(x,y);ns.resetArmed=false;Refresh();return true
end
function ns.SetOption(key,value)
    if ns.defaults[key]==nil or key=="layoutVersion" or key=="displayVersion" or key=="iconLayoutVersion" or key=="auxiliaryLayoutVersion" or key=="groupLayoutVersion" then return false end
    if layoutFields[key] and ns.LayoutLockedByCombat() then return false end
    if type(value)~=type(ns.defaults[key]) then return false end
    if ns.optionBounds[key] then local b=ns.optionBounds[key];if not ValidNumber(value) or value<b[1] or value>b[2] then return false end end
    if enums[key] then local found=false;for _,v in ipairs(enums[key]) do if v==value then found=true end end;if not found then return false end end
    if ns.optionBounds[key] and not ns.positionKeys[key] then value=math.floor(value+0.5) end
    if (key=="burstX" or key=="burstY") and ns.db.groupLayoutVersion~=1 then
        ns.db.burstX,ns.db.burstY=ns.GroupOrigin(ns.db,ns.known);ns.db.groupLayoutVersion=1
    end
    ns.db[key]=value;ns.resetArmed=false
    if key=="studyLogging" then ns.SyncStudy() end
    if key=="targets" then ns.ResetTargets() end
    if key=="spec" or key=="weave" then ns.ResetTracking() end
    Refresh();return true
end
function ns.ResetLayout()
    if ns.LayoutLockedByCombat() then return false end
    for _,k in ipairs(ns.layoutKeys) do ns.db[k]=ns.defaults[k] end
    ns.db.auxiliaryLayoutVersion=0;ns.db.groupLayoutVersion=0
    ns.resetArmed=false;Refresh();return true
end
function ns.ArrangeSmallIcons()
    if ns.LayoutLockedByCombat() then return false end
    local slots=ns.ReminderSlots(ns.db,ns.known)
    local l=ns.GroupLayout(ns.db,#slots,slots[#slots]=="mark")
    ns.db.burstX=ns.db.x+l.firstOffset
    ns.db.burstY=ns.db.y-ns.db.mainSize/2-ns.db.rowGap-ns.db.burstSize/2
    ns.db.groupLayoutVersion=1;Refresh();return true
end
function ns.ResetAll()
    if not ns.resetArmed or ns.LayoutLockedByCombat() then return false end
    ns.db=ns.Settings({});HunterCueForeverDB=ns.db;ns.SyncStudy();ns.resetArmed=false;ns.EndPreview();ns.ResetTracking();ns.ResetTargets();Refresh();return true
end
local function Text(parent,text,x,y,width,size,height)
    local f=parent:CreateFontString(nil,"OVERLAY","GameFontNormal")
    f:SetPoint("TOPLEFT",x,-y);f:SetWidth(width);f:SetHeight(height or 24);f:SetJustifyH("LEFT")
    local font,_,flags=f:GetFont();f:SetFont(font,size or 12,flags);f:SetText(text);return f
end
local function Button(parent,text,x,y,width,fn)
    local b=CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
    b:SetPoint("TOPLEFT",x,-y);b:SetSize(width,26);b:SetText(text);b:SetScript("OnClick",fn);return b
end
local editBar
function ns.RefreshEditControls()
    if not editBar and ns.preview then
        editBar=CreateFrame("Frame","HunterCueForeverEditControls",UIParent)
        editBar:Hide();editBar:SetSize(400,28);editBar:SetPoint("TOP",UIParent,"TOP",0,-28)
        editBar:SetFrameStrata("FULLSCREEN_DIALOG");editBar:SetClampedToScreen(true)
        editBar.lock=Button(editBar,"",0,0,160,function()
            ns.SetOption("locked",not ns.db.locked)
        end)
        editBar.done=Button(editBar,"完成定位",170,0,110,ns.FinishPreview)
        Button(editBar,"设置",290,0,100,function() ns.OpenOptions() end)
        ns.editControls=editBar
    end
    if editBar then
        editBar:SetShown(ns.preview==true and not ns.LayoutLockedByCombat())
        editBar.lock:SetText(ns.db.locked and "解锁位置" or "锁定位置")
    end
end
function ns.StartPositioning()
    if ns.LayoutLockedByCombat() then return false end
    ns.db.locked=false;ns.preview=true
    ns.ApplyUI();ns.RefreshOptions()
    if SettingsPanel and type(SettingsPanel.Close)=="function" and SettingsPanel:IsShown() then
        pcall(SettingsPanel.Close,SettingsPanel,true)
    end
    if ns.fallbackOptions then ns.fallbackOptions:Hide() end
    return true
end
local function BuildCanvas(parent)
    local panel=CreateFrame("Frame",nil,parent);panel:Hide()
    local scroll=CreateFrame("ScrollFrame",nil,panel,"UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT",0,-86);scroll:SetPoint("BOTTOMRIGHT",-28,42)
    local canvas=CreateFrame("Frame",nil,scroll);canvas:SetSize(550,430);scroll:SetScrollChild(canvas)
    local v={panel=panel,controls={},layoutControls={},numericControls={},refreshing=false,pages={},tabs={}}
    ns.optionViews[#ns.optionViews+1]=v
    local c=v.controls
    local content
    local function SelectPage(index)
        ns.resetArmed=false
        for i,page in ipairs(v.pages) do
            page:SetShown(i==index)
            v.tabs[i]:SetEnabled(i~=index)
        end
        canvas:SetHeight(v.pages[index]:GetHeight())
        scroll:SetVerticalScroll(0)
        v.selected=index
        if v.Refresh then v.Refresh() end
    end
    local function Page(title,height)
        local i=#v.pages+1
        content=CreateFrame("Frame",nil,canvas)
        content:SetSize(550,height);content:SetPoint("TOPLEFT");content:Hide()
        v.pages[i]=content
        v.tabs[i]=Button(panel,title,12+(i-1)*76,48,74,function() SelectPage(i) end)
    end
    Text(panel,"HunterCue Forever",16,6,202,17,30)
    c.preview=Button(panel,"",218,8,178,function() ns.TogglePreview();ns.RefreshOptions() end)
    c.position=Button(panel,"解锁并定位",402,8,140,ns.StartPositioning)
    c.layoutReset=Button(panel,"重置布局",292,0,106,ns.ResetLayout)
    c.reset=Button(panel,"",402,0,140,function()
        if ns.LayoutLockedByCombat() then return end
        if ns.resetArmed then ns.ResetAll() else ns.resetArmed=true;ns.RefreshOptions() end
    end)
    for _,b in ipairs({c.preview,c.position,c.layoutReset,c.reset}) do table.insert(v.layoutControls,b) end
    c.layoutReset:ClearAllPoints();c.layoutReset:SetPoint("BOTTOMLEFT",panel,"BOTTOMLEFT",292,6)
    c.reset:ClearAllPoints();c.reset:SetPoint("BOTTOMLEFT",panel,"BOTTOMLEFT",402,6)
    v.status=Text(panel,"",16,0,270,11,38)
    v.status:ClearAllPoints();v.status:SetPoint("BOTTOMLEFT",panel,"BOTTOMLEFT",16,0)
    local function Check(key,label,y,layout)
        local b=CreateFrame("CheckButton",nil,content,"UICheckButtonTemplate")
        b:SetPoint("TOPLEFT",16,-y);b:SetSize(26,26);Text(content,label,48,y+2,490,12,24)
        b:SetScript("OnClick",function(self) if not v.refreshing then ns.SetOption(key,self:GetChecked()==true) end end)
        c[key]=b;if layout then v.layoutControls[#v.layoutControls+1]=b end
    end
    local function Choice(key,label,y)
        Text(content,label,16,y+3,190,12)
        c[key]=Button(content,"",210,y,326,function()
            local values=enums[key];local idx=1
            for i,value in ipairs(values) do if ns.db[key]==value then idx=i%#values+1;break end end
            ns.SetOption(key,values[idx])
        end)
    end
    local function NumberField(key,label,y)
        Text(content,label,16,y+3,340,12)
        local b=CreateFrame("EditBox",nil,content,"InputBoxTemplate")
        b:SetPoint("TOPLEFT",370,-y);b:SetSize(160,26);b:SetAutoFocus(false);b:SetMaxLetters(12)
        b:SetScript("OnTextChanged",function(self,userInput) if userInput then self.inputDirty=true end end)
        local function Save(self)
            if v.refreshing or not self.inputDirty then return end
            self.inputDirty=false
            ns.SetOption(key,tonumber(self:GetText()));ns.RefreshOptions()
        end
        b:SetScript("OnEnterPressed",function(self) Save(self);self:ClearFocus() end)
        b:SetScript("OnEditFocusLost",Save)
        b:SetScript("OnEscapePressed",function(self) self.inputDirty=false;self:SetText(tostring(ns.db[key]));self:ClearFocus() end)
        c[key]=b;v.numericControls[#v.numericControls+1]=b
    end
    local function Slider(key,label,y,low,high,step)
        Text(content,label,16,y,350,12)
        local number=Text(content,"",435,y,100,12)
        local b=CreateFrame("Slider",nil,content)
        b:SetPoint("TOPLEFT",20,-(y+27));b:SetSize(510,18);b:SetOrientation("HORIZONTAL")
        b:EnableMouse(true)
        b:SetMinMaxValues(low,high);b:SetValueStep(step)
        if b.SetObeyStepOnDrag then b:SetObeyStepOnDrag(true) end
        b:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
        local track=b:CreateTexture(nil,"BACKGROUND");track:SetPoint("LEFT",0,0);track:SetPoint("RIGHT",0,0);track:SetHeight(5);track:SetColorTexture(.18,.34,.42,1)
        b:SetScript("OnValueChanged",function(_,value)
            if not v.refreshing then ns.SetOption(key,math.floor(value/step+0.5)*step) end
        end)
        c[key]=b;c[key.."Label"]=number;v.layoutControls[#v.layoutControls+1]=b
    end
    Page("常用",402)
    Check("enabled","显示技能提示",6)
    Choice("visibility","显示条件",44)
    Choice("spec","猎人专精",82)
    Choice("mode","法力策略",120)
    Choice("targets","目标数量",158)
    Text(content,"点击选项切换。敌人分散或需要控场时，可选强制单体。",16,190,520,12)
    Check("cueLabels","显示技能名和印记状态",226)
    Check("previewNumbers","显示等待秒数",260)
    Slider("mainSize","主图标大小",302,24,160,1)
    Text(content,"彩色表示当前推荐，灰色表示等待。读条或引导结束后再施放。",16,362,520,12)

    Page("印记",344)
    Text(content,"猎人印记",16,6,520,16)
    Choice("markReminder","提醒范围",46)
    Check("markInCombat","战斗中提醒",86)
    Check("markGlow","缺失且可施放时发光，临近到期时预警",124)
    Slider("markLead","提前提醒秒数（0 关闭到期预警）",170,0,15,1)
    Text(content,"印记位于爆发栏末端，关闭爆发提醒后仍可显示。\n缺印记  当前目标没有印记。灰色表示暂时无法确认可施放。\n将到期  本人或队友的印记即将结束。\n未确认  无法读取目标减益，请核对目标。",16,236,520,12,92)

    Page("循环",416)
    Text(content,"射击",16,6,520,16)
    Check("mmSniper","允许推荐狙击，移动时优先可用的瞬发射击",42)
    Check("shotPlanning","比较单体后续伤害，必要时等待下一招",78)
    Text(content,"灰色停步提示可找空档站定施放。关闭比较后按就绪顺序推荐。",16,111,520,12)
    Text(content,"兽王与生存",16,146,520,16)
    Check("stableRecommendations","公共冷却期间保留仍可用的推荐",184)
    Choice("weave","生存穿插方式",222)
    Check("traps","生存专精提示伤害陷阱",260)
    Text(content,"自动估算依赖可见的敌方姓名板，无法判断敌人是否聚集。\n战斗中可用 /hcf targets next 切换目标数量。",16,310,520,12,56)

    Page("团本补蓝",430)
    Check("manaPotion","特效法力药水（大蓝）",4)
    Check("manaRune","恶魔符文或黑暗符文",40)
    Choice("runeFirst","两种符文都有时优先",82)
    Slider("runeHealth","符文最低生命值比例",124,70,100,1)
    Slider("manaSize","补蓝图标大小",188,24,72,1)
    Slider("manaGap","与主图标间距",252,0,80,1)
    Text(content,"仅在团本首领战中提醒。缺蓝满 2250 优先大蓝，满 1500 可提示符文。\n符文消耗生命，当前生命值还须达到 2000 点。请避开高伤害时段。\n图标随主图标移动。预览显示示例，实际使用请按自己的快捷键。",16,314,520,12,100)

    Page("爆发追踪",410)
    Check("cooldowns","显示爆发提醒",6)
    Check("burstRacial","狂暴",42)
    Check("burstRapid","急速射击",78)
    Check("burstWrath","狂野怒火",114)
    Check("burstGlow","爆发技能就绪时发光",150)
    Text(content,"强化追踪",16,206,520,16)
    Check("trackingReminder","提示当前目标所需的猎人追踪",246)
    Choice("trackingSide","追踪图标位置",284)
    table.insert(v.layoutControls,c.trackingSide)
    Slider("trackingSize","追踪图标大小",330,16,64,1)

    Page("毒蛇钉刺",458)
    Check("stingEnabled","显示毒蛇钉刺",6)
    Check("stingIdle","无需补钉刺时保留灰色图标",40)
    Check("stingGlow","需要补钉刺时发光",74)
    Slider("stingSize","钉刺图标大小",114,16,128,1)
    NumberField("stingRefreshTime","预计存活时间下限（1 至 60 秒）",182)
    Check("stingOpening","无法估算存活时间时参考开怪血量",220)
    NumberField("stingOpeningHealth","开怪血量下限",258)
    Check("stingSkipElementals","跳过元素生物",298)
    c.stingStatus=Text(content,"",16,342,520,12,58)

    Page("布局",632)
    Check("locked","锁定位置",6,true)
    Slider("previewFontSize","等待数字字号",46,10,48,1)
    Text(content,"主图标坐标",16,117,280,15)
    c.arrange=Button(content,"爆发栏移至主图标下方",310,117,222,ns.ArrangeSmallIcons)
    table.insert(v.layoutControls,c.arrange)
    local function Edit(key,x)
        Text(content,key:upper(),x,176,20,12)
        local b=CreateFrame("EditBox",nil,content,"InputBoxTemplate")
        b:SetPoint("TOPLEFT",x+26,-169);b:SetSize(160,26);b:SetAutoFocus(false);b:SetMaxLetters(12)
        b:SetScript("OnEscapePressed",function(self) self:ClearFocus();ns.RefreshOptions() end)
        c[key]=b
    end
    Edit("x",20);Edit("y",286)
    local function ApplyPosition()
        local ok=ns.SetPosition(tonumber(c.x:GetText()),tonumber(c.y:GetText()))
        c.x:ClearFocus();c.y:ClearFocus()
        if not ok then v.status:SetText("请输入 -4000 至 4000 的有效坐标，并在脱战时调整。") end
    end
    c.x:SetScript("OnEnterPressed",ApplyPosition);c.y:SetScript("OnEnterPressed",ApplyPosition)
    c.apply=Button(content,"应用坐标",16,206,110,ApplyPosition);v.layoutControls[#v.layoutControls+1]=c.apply
    c.center=Button(content,"居中",132,206,80,function() ns.SetPosition(0,0) end);v.layoutControls[#v.layoutControls+1]=c.center
    for i,entry in ipairs({{"左",-10,0},{"右",10,0},{"上",0,10},{"下",0,-10}}) do
        local label,dx,dy=entry[1],entry[2],entry[3]
        local b=Button(content,label,222+(i-1)*79,206,72,function() ns.SetPosition((ns.appliedX or ns.db.x)+dx,(ns.appliedY or ns.db.y)+dy) end)
        v.layoutControls[#v.layoutControls+1]=b;c["nudge"..i]=b
    end
    Slider("burstSize","爆发图标大小（印记同步放大）",250,12,96,1)
    Slider("burstSpacing","爆发栏间距",310,0,40,1)
    Choice("burstDirection","爆发栏展开方向",376)
    table.insert(v.layoutControls,c.burstDirection)
    NumberField("burstX","爆发栏起点 X",418)
    NumberField("burstY","爆发栏起点 Y",456)
    NumberField("stingX","毒蛇钉刺 X",494)
    NumberField("stingY","毒蛇钉刺 Y",532)
    Text(content,"坐标范围为 -4000 至 4000。脱战后可用「解锁并定位」拖动。",16,580,520,12)
    SelectPage(1)
    function v.Refresh()
        v.refreshing=true
        c.runeHealth:SetValue(ns.db.runeHealth);c.runeHealthLabel:SetText(ns.db.runeHealth.."%")
        c.markLead:SetValue(ns.db.markLead);c.markLeadLabel:SetText(ns.db.markLead.." 秒")
        for _,k in ipairs({"shotPlanning","manaPotion","manaRune","cueLabels","markGlow","enabled","locked","cooldowns","traps","markInCombat","stableRecommendations","burstRacial","burstRapid","burstWrath","stingEnabled","stingIdle","stingOpening","stingSkipElementals","burstGlow","stingGlow","mmSniper","previewNumbers","trackingReminder"}) do c[k]:SetChecked(ns.db[k]) end
        for k in pairs(enums) do c[k]:SetText(labels[ns.db[k]]) end
        for _,k in ipairs({"manaSize","manaGap","mainSize","burstSize","burstSpacing","stingSize","previewFontSize","trackingSize"}) do c[k]:SetValue(ns.db[k]);c[k.."Label"]:SetText(ns.db[k].." px") end
        c.x:SetText(string.format("%.1f",ns.db.x));c.y:SetText(string.format("%.1f",ns.db.y))
        for _,k in ipairs({"burstX","burstY","stingX","stingY","stingRefreshTime","stingOpeningHealth"}) do
            c[k].inputDirty=false
            c[k]:SetText(ns.positionKeys[k] and string.format("%.1f",ns.db[k]) or tostring(ns.db[k]))
        end
        c.stingStatus:SetText(ns.stingConflict and "旧 Serpent Sting Hint 正在运行：内置监控已暂停，请停用旧插件并 /reload。"
            or ns.stingUnsupported and "当前客户端原生减益接口不可用，毒蛇监控已停用；常规循环不受影响。"
            or ns.stingInitialized and not ns.stingEstimatorReady and "可显示已有钉刺，但健康曲线接口不可用，无法估算补钉刺提醒。"
            or ns.glowUnavailable and "原生发光模板不可用：普通图标照常提醒，条件不变。"
            or "灰色转圈表示已有您的钉刺。是否提醒补放取决于存活时间或开怪血量。")
        local combat=ns.LayoutLockedByCombat()
        for _,b in ipairs(v.layoutControls) do b:SetEnabled(not combat) end
        for _,b in ipairs(v.numericControls) do
            b:EnableMouse(not combat);b:EnableKeyboard(not combat)
            if combat then b:ClearFocus() end
        end
        c.x:EnableMouse(not combat);c.y:EnableMouse(not combat)
        if combat then c.x:ClearFocus();c.y:ClearFocus() end
        c.stingOpeningHealth:EnableMouse(not combat and ns.db.stingOpening)
        c.stingOpeningHealth:EnableKeyboard(not combat and ns.db.stingOpening)
        c.runeFirst:SetEnabled(ns.db.manaRune);c.runeHealth:SetEnabled(ns.db.manaRune and not combat)
        c.markGlow:SetEnabled(ns.db.markReminder~="off")
        c.markLead:SetEnabled(not combat and ns.db.markReminder~="off")
        c.weave:SetEnabled(ns.Profile()=="sv")
        c.markInCombat:SetEnabled(ns.db.markReminder~="off")
        for _,key in ipairs(ns.burstOrder) do c[ns.burstOption[key]]:SetEnabled(ns.known[key]~=nil and ns.db.cooldowns) end
        c.preview:SetText(ns.preview and "结束布局预览" or "预览提示")
        c.reset:SetText(ns.resetArmed and "确认重置全部设置" or "重置全部设置…")
        local fit=ns.appliedScale and ns.appliedScale<0.999
        local positioned=ns.appliedX and (math.abs(ns.appliedX-ns.db.x)>0.1 or math.abs(ns.appliedY-ns.db.y)>0.1)
        v.status:SetText(combat and "战斗中：布局编辑与预览已暂停。" or ns.resetArmed and "再次点击将恢复全部默认，包括循环偏好。关闭页面取消。"
            or fit and ("屏幕空间限制：实际大小 "..math.floor(ns.appliedScale*100+0.5).."%；原始位置已保留")
            or positioned and "位置暂时限制在当前屏幕内；原始坐标已保留。" or (ns.db.visibility=="combat" and ns.db.markReminder~="off" and not ns.db.markInCombat) and "仅战斗显示会隐藏开怪前印记；可改显隐或允许战斗中提醒。"
            or "已保存 · 立即生效 · /hcf 可随时找回设置入口")
        v.refreshing=false
    end
    panel:SetScript("OnShow",function() ns.resetArmed=false;v.Refresh() end)
    panel:SetScript("OnHide",function() ns.resetArmed=false end)
    v.Refresh();return v
end
function ns.RefreshOptions() for _,v in ipairs(ns.optionViews) do v.Refresh() end end
local fallback
local function OpenFallback()
    if not fallback then
        fallback=CreateFrame("Frame","HunterCueForeverOptionsWindow",UIParent,"BackdropTemplate")
        fallback:Hide()
        fallback:SetSize(620,620);fallback:SetPoint("CENTER");fallback:SetFrameStrata("DIALOG");fallback:SetClampedToScreen(true)
        fallback:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Buttons\\WHITE8X8",edgeSize=1})
        fallback:SetBackdropColor(.035,.045,.065,1);fallback:SetMovable(true);fallback:EnableMouse(true);fallback:RegisterForDrag("LeftButton")
        fallback:SetScript("OnDragStart",function(self) if not ns.LayoutLockedByCombat() then self:StartMoving() end end)
        fallback:SetScript("OnDragStop",function(self) self:StopMovingOrSizing() end)
        Text(fallback,"HunterCue Forever",16,10,430,16)
        Button(fallback,"关闭",510,8,90,function() fallback:Hide() end)
        local v=BuildCanvas(fallback);v.panel:SetPoint("TOPLEFT",8,-40);v.panel:SetPoint("BOTTOMRIGHT",-8,8);v.panel:Show()
        fallback:SetScript("OnHide",function() ns.resetArmed=false end)
        if UISpecialFrames then UISpecialFrames[#UISpecialFrames+1]="HunterCueForeverOptionsWindow" end
        ns.fallbackOptions=fallback
    end
    fallback:SetScale(math.min(1,(UIParent:GetWidth()-24)/620,(UIParent:GetHeight()-24)/620))
    fallback:Show();fallback:Raise();ns.RefreshOptions()
end
function ns.InitOptions()
    local v=BuildCanvas(UIParent)
    local ok=pcall(function()
        local category=Settings.RegisterCanvasLayoutCategory(v.panel,"HunterCue Forever")
        Settings.RegisterAddOnCategory(category);ns.optionsCategory=category:GetID()
    end)
    if not ok then ns.optionsCategory=nil end
    v.panel:Hide() -- registration is not a request to open configuration at login
end
function ns.OpenOptions()
    if ns.LayoutLockedByCombat() then return false end
    if ns.optionsCategory and Settings and type(Settings.OpenToCategory)=="function" then
        local ok=pcall(Settings.OpenToCategory,ns.optionsCategory)
        if ok then ns.RefreshOptions();return true end
    end
    OpenFallback();return true
end
