-- SPDX-License-Identifier: MIT
local _, ns = ...
ns.version = "2.5.0"
-- Rank order is explicit. Spell IDs are facts checked against WoWSims Forever
-- 00fecd9c spell_data_auto_gen.go; never sort by ID or localized rank text.
ns.spells = {
    auto = {75}, mark = {1130,14323,14324,14325},
    sting = {1978,13549,13550,13551,13552,13553,13554,13555,25295},
    arcane = {3044,14281,14282,14283,14284,14285,14286,14287},
    aimed = {19434,20900,20901,20902,20903,20904},
    sniper = {1310687,1310785,1310786}, multi = {2643}, volley = {1510,14294,14295},
    hawk = {1293241,1293525,1293526,1293527}, wrath = {19574}, rapid = {3045},
    -- Learned-only compatibility alias; prefer Forever's canonical 20554.
    berserking = {26297,20554},
    raptor = {2973,14260,14261,14262,14263,14264,14265,14266},
    mongoose = {1495,14269,14270,14271}, strider = {1317257},
    immolation = {13795,14302,14303,14304,14305}, explosive = {13813,14316,14317},
}
ns.byID = {}
for key, ranks in pairs(ns.spells) do for _, id in ipairs(ranks) do ns.byID[id] = key end end
ns.castTime = {aimed=true, sniper=true, multi=true, volley=true}
ns.selfSpell = {berserking=true,rapid=true, wrath=true, immolation=true, explosive=true}
ns.burstOrder={"berserking","rapid","wrath"}
ns.reminderOrder={"berserking","rapid","wrath","mark"}
ns.burstOption={berserking="burstRacial",rapid="burstRapid",wrath="burstWrath"}
ns.futureKeys={"hawk","arcane","aimed","sniper","multi","volley"}
ns.family = {hawk={"hawk","arcane"}, arcane={"hawk","arcane"},
    aimed={"aimed","multi"}, multi={"aimed","multi"},
    immolation={"immolation","explosive"}, explosive={"immolation","explosive"}}
ns.defaults = {rangeAlert=true,rangeStyle="arrows",rangeSound=false,swingSound=false,prepCheck=true,
    prepPanel=true,airCombat=true,airGlow=true,prepX=-245,prepY=-70,airSize=40,prepSize=34,
    checkCarrot=true,checkEmpty=true,checkOil=true,checkFlask=true,checkScorp=false,
    checkKings=true,checkWild=true,checkPack=true,foodKind="either",checkMongoose=true,checkFood=true,checkMight=true,checkAir=true,
    aoeVolley=false,probe=true,manaPotion=true,manaRune=true,runeFirst="demon",runeHealth=80,manaSize=36,manaGap=10,spec="auto", targets=0, cooldowns=true,
    trackingReminder=true,trackingSize=28,trackingSide="right",previewNumbers=true,previewFontSize=22,
    mmSniper=true, enabled=true, locked=false, x=36, y=-80,
    mainSize=56,burstSize=32,burstSpacing=8,rowGap=12,iconLayoutVersion=1,
    burstX=-24,burstY=-136,burstDirection="right",groupLayoutVersion=0,burstGlow=true,stingGlow=true,
    visibility="target",layoutVersion=2,displayVersion=2,
    burstRacial=true,burstRapid=true,burstWrath=true,
    markReminder="priority",markInCombat=true,markOnce=true,markLead=5,markGlow=true,cueLabels=true,
    stingEnabled=true,stingIdle=false,stingX=140,stingY=-100,stingSize=44,
    trueshotReminder=true,trueshotX=210,trueshotY=-100,trueshotSize=44,
    hawkBars=true,hawkX=36,hawkY=-190,hawkWidth=160,hawkHeight=18,hawkFont=12,
    swingBar=true,swingText=true,swingStill=true,swingX=36,swingY=-235,swingWidth=200,swingHeight=7,swingFont=12,
    stingRefreshTime=10,stingOpening=true,stingOpeningHealth=5000,stingSkipElementals=false,auxiliaryLayoutVersion=0}
ns.optionBounds={mainSize={24,160},burstSize={12,96},burstSpacing={0,40},rowGap={0,80},x={-4000,4000},y={-4000,4000}}
ns.optionBounds.stingX={-4000,4000};ns.optionBounds.stingY={-4000,4000};ns.optionBounds.stingSize={16,128}
ns.optionBounds.prepX={-4000,4000};ns.optionBounds.prepY={-4000,4000}
ns.optionBounds.airSize={20,80};ns.optionBounds.prepSize={20,52}
ns.optionBounds.trueshotX={-4000,4000};ns.optionBounds.trueshotY={-4000,4000};ns.optionBounds.trueshotSize={16,128}
ns.optionBounds.hawkX={-4000,4000};ns.optionBounds.hawkY={-4000,4000};ns.optionBounds.hawkWidth={80,400};ns.optionBounds.hawkHeight={3,40};ns.optionBounds.hawkFont={8,24}
ns.optionBounds.swingX={-4000,4000};ns.optionBounds.swingY={-4000,4000};ns.optionBounds.swingWidth={80,400};ns.optionBounds.swingHeight={3,40};ns.optionBounds.swingFont={8,24}
ns.optionBounds.stingRefreshTime={1,60};ns.optionBounds.stingOpeningHealth={1,10000000}
ns.optionBounds.burstX={-4000,4000};ns.optionBounds.burstY={-4000,4000}
ns.optionBounds.manaSize={24,72};ns.optionBounds.manaGap={0,80};ns.optionBounds.runeHealth={70,100}
ns.optionBounds.markLead={0,15}
ns.optionBounds.trackingSize={16,64}
ns.optionBounds.previewFontSize={10,48}
ns.layoutKeys={"prepX","prepY","prepSize","airSize","manaSize","manaGap","x","y","mainSize","burstSize","burstSpacing","rowGap","stingX","stingY","stingSize","burstX","burstY","burstDirection","previewFontSize","trackingSize","trackingSide","trueshotX","trueshotY","trueshotSize","hawkX","hawkY","hawkWidth","hawkHeight","hawkFont","swingX","swingY","swingWidth","swingHeight","swingFont"}
ns.positionKeys={prepX=true,prepY=true,x=true,y=true,stingX=true,stingY=true,trueshotX=true,trueshotY=true,hawkX=true,hawkY=true,swingX=true,swingY=true,burstX=true,burstY=true}
for i,key in ipairs(ns.reminderOrder) do
    for _,axis in ipairs({"X","Y"}) do
        local field=key..axis
        ns.defaults[field]=axis=="X" and ns.defaults.x+(i-2.5)*(ns.defaults.burstSize+ns.defaults.burstSpacing)
            or ns.defaults.y-ns.defaults.mainSize/2-ns.defaults.rowGap-ns.defaults.burstSize/2
        ns.optionBounds[field]={-4000,4000};ns.positionKeys[field]=true
        ns.layoutKeys[#ns.layoutKeys+1]=field
    end
end
ns.specNames = {auto="自动", bm="兽王", mm="射击", sv="生存"}
function ns.Settings(raw)
    local out = {}
    if type(raw) ~= "table" then raw = {} end
    for k,v in pairs(ns.defaults) do
        if type(raw[k])==type(v) then out[k]=raw[k] else out[k]=v end
    end
    if out.foodKind~="agi" and out.foodKind~="crit" then out.foodKind="either" end
    if raw.airCombat==nil and raw.checkAir==false then out.airCombat=false end
    if raw.prepPanel==nil and raw.prepCheck==false then out.prepPanel=false end
    if out.rangeStyle~="frame" and out.rangeStyle~="words" then out.rangeStyle="arrows" end
    if out.runeFirst~="dark" then out.runeFirst="demon" end
    if not ns.specNames[out.spec] then out.spec="auto" end
    if (raw.targets~=nil and type(raw.targets)~="number")
        or (out.targets~=0 and out.targets~=1 and out.targets~=3 and out.targets~=6) then out.targets=1 end
    if out.markReminder~="off" and out.markReminder~="priority" and out.markReminder~="all" then out.markReminder="priority" end
    -- Old priority profiles saved false even when the option had never been touched.
    if raw.markCombatDefaultApplied~=true then
        out.markInCombat=out.markReminder=="priority" or raw.markInCombat==true
    end
    out.markCombatDefaultApplied=true
    if out.trackingSide~="left" then out.trackingSide="right" end
    if out.burstDirection~="left" and out.burstDirection~="right" then out.burstDirection="right" end
    out.groupLayoutVersion=raw.groupLayoutVersion==1 and 1 or 0
    local function Number(v,fallback)
        if type(v)~="number" or v~=v or math.abs(v)==math.huge then return fallback end
        return v
    end
    local legacy=raw.iconLayoutVersion~=1 and (raw.scale~=nil or raw.x~=nil or raw.y~=nil or raw.layoutVersion~=nil or raw.displayVersion~=nil)
    if legacy then
        local scale=math.max(.6,math.min(2,Number(raw.scale,1)))
        local x=math.max(-4000,math.min(4000,Number(raw.x,180)))
        local y=math.max(-4000,math.min(4000,Number(raw.y,-130)))
        local w,h,left,top,m,b,gap=370,222,12,61,52,30,12
        if raw.displayVersion==2 then w,h,left,top,m,b,gap=360,raw.showDetails==true and 276 or 172,8,8,56,32,26
        elseif raw.layoutVersion==2 then w,h,left,top,m,b=400,270,12,66,56,32 end
        if raw.layoutVersion~=2 and raw.displayVersion~=2 then x=x*scale;y=y*scale end
        -- Translate with the old unrounded dimensions before rounding new sizes.
        out.x=x+(left+m/2-w/2)*scale;out.y=y+(h/2-top-m/2)*scale
        out.mainSize=m*scale;out.burstSize=b*scale;out.burstSpacing=8*scale;out.rowGap=gap*scale
    end
    out.iconLayoutVersion=1
    for k,bounds in pairs(ns.optionBounds) do
        out[k]=Number(out[k],ns.defaults[k])
        out[k]=math.max(bounds[1],math.min(bounds[2],out[k]))
        if not ns.positionKeys[k] then out[k]=math.floor(out[k]+0.5) end
    end
    -- Before 2.1.0 the text size of the Hawk bars followed their height.
    if type(raw.hawkFont)~="number" and type(raw.hawkHeight)=="number" then
        out.hawkFont=math.max(8,math.min(20,math.floor(out.hawkHeight*0.65+0.5)))
    end
    out.layoutVersion=2
    if raw.displayVersion~=2 and out.visibility=="always" then out.visibility="target" end
    out.displayVersion=2
    if out.visibility~="always" and out.visibility~="target" and out.visibility~="combat" then out.visibility="target" end
    return out
end
-- Timer bars: the text goes inside a bar that is tall enough for it, else below.
function ns.BarTextInside(height,font) return height>=font+2 end
-- x/y locate the main icon centre, not the bounding box centre.
function ns.IconLayout(db,count)
    count=count or 0
    local rowWidth=count>0 and count*db.burstSize+(count-1)*db.burstSpacing or 0
    local w=math.max(db.mainSize,rowWidth)
    local h=db.mainSize+(count>0 and db.rowGap+db.burstSize or 0)
    return {width=w,height=h,mainX=(w-db.mainSize)/2,burstX=(w-rowWidth)/2,
        burstY=-(db.mainSize+db.rowGap),mainOffset=(h-db.mainSize)/2,count=count}
end
function ns.ReminderSlots(db,known)
    local slots={}
    for _,key in ipairs(ns.reminderOrder) do
        local enabled
        if key=="mark" then enabled=db.markReminder~="off"
        else enabled=db.cooldowns and db[ns.burstOption[key]] end
        if enabled and known[key] then slots[#slots+1]=key end
    end
    return slots
end
-- One-time migration and explicit user-requested arrangement share the old row geometry.
function ns.ArrangeAuxiliary(db,known,includeMissing)
    local active=ns.ReminderSlots(db,known);local order={};local included={}
    for _,key in ipairs(active) do order[#order+1]=key;included[key]=true end
    if includeMissing then
        for _,key in ipairs(ns.reminderOrder) do if not included[key] then order[#order+1]=key end end
    end
    local count=#active>0 and #active or #order
    local pitch=db.burstSize+db.burstSpacing
    for i,key in ipairs(order) do
        db[key.."X"]=math.max(-4000,math.min(4000,db.x+(i-(count+1)/2)*pitch))
        db[key.."Y"]=math.max(-4000,math.min(4000,db.y-db.mainSize/2-db.rowGap-db.burstSize/2))
    end
end
function ns.MigrateAuxiliary()
    if ns.db.auxiliaryLayoutVersion==1 then return end
    if not ns.scanComplete or ns.scanPending or ns.LayoutLockedByCombat() then return end
    ns.ArrangeAuxiliary(ns.db,ns.known,true);ns.db.auxiliaryLayoutVersion=1
end
function ns.GroupLayout(db,count,hasMark)
    local size=db.burstSize;local pitch=size+db.burstSpacing
    local span=count>0 and count*size+(count-1)*db.burstSpacing or size
    local dir=db.burstDirection=="left" and -1 or 1
    local extra=hasMark and math.max(0,math.min(16,math.max(40-size,math.floor(size*.25)))) or 0
    local shift=count>1 and extra/2 or 0
    return {width=span+extra+(size+extra)*.4,height=(size+extra)*1.4,firstOffset=-dir*((span-size)/2+shift),
        markShift=shift,markSize=size+extra,
        dir=dir,pitch=pitch,size=size,count=count}
end
function ns.GroupOrigin(db,known)
    if db.groupLayoutVersion==1 then return db.burstX,db.burstY end
    local slots=ns.ReminderSlots(db,known)
    if db.auxiliaryLayoutVersion==1 and slots[1] then return db[slots[1].."X"],db[slots[1].."Y"] end
    local offset=math.max(0,#slots-1)*(db.burstSize+db.burstSpacing)/2
    return db.x-offset,db.y-db.mainSize/2-db.rowGap-db.burstSize/2
end
function ns.MigrateGroup()
    if ns.db.groupLayoutVersion==1 then return end
    if not ns.scanComplete or ns.scanPending or ns.LayoutLockedByCombat() then return end
    ns.MigrateAuxiliary()
    ns.db.burstX,ns.db.burstY=ns.GroupOrigin(ns.db,ns.known)
    ns.db.groupLayoutVersion=1
end
function ns.GroupGeometry(x,y,width,height,l)
    local fit=math.max(.001,math.min(1,(width-24)/l.width,(height-24)/l.height))
    local lo=-width/2+12+(l.width/2+l.firstOffset)*fit
    local hi=width/2-12-(l.width/2-l.firstOffset)*fit
    x=lo<=hi and math.max(lo,math.min(hi,x)) or l.firstOffset*fit
    local my=math.max(0,(height-l.height*fit)/2-12)
    y=math.max(-my,math.min(my,y))
    return x,y,fit,x/fit-l.firstOffset,y/fit
end
function ns.LayoutGeometry(db,width,height,layout)
    layout=layout or ns.IconLayout(db,0)
    local w,h=layout.width,layout.height
    local scale=math.max(.001,math.min(1,(width-24)/w,(height-24)/h))
    local mx=(width-w*scale)/2-12
    local lo=-height/2+(h-db.mainSize/2)*scale+12
    local hi=height/2-db.mainSize*scale/2-12
    local x=mx>=0 and math.max(-mx,math.min(mx,db.x)) or 0
    local y=lo<=hi and math.max(lo,math.min(hi,db.y)) or layout.mainOffset*scale
    return x,y,scale,x/scale,y/scale-layout.mainOffset
end
function ns.CenterToParent(x,y,effectiveScale,parentScale,px,py)
    return x*effectiveScale/parentScale-px,y*effectiveScale/parentScale-py
end
function ns.ShouldShow(db,state,preview)
    if preview then return true end
    if not db.enabled then return false end
    return db.visibility=="always" or (db.visibility=="target" and state and state.target==true)
        or (db.visibility=="combat" and state and state.inCombat==true) or false
end
function ns.SelectRank(ranks, learned)
    for i=#ranks,1,-1 do if learned[ranks[i]] then return ranks[i] end end
end
