-- SPDX-License-Identifier: MIT
local _,ns=...
BINDING_HEADER_HCFASSIST="HunterCue Forever"
BINDING_NAME_HCFTOGGLESINGLE="切换临时单体锁定"
function HunterCueForever_ToggleSingle()
    if not ns.db then return end
    ns.singleLock=not ns.singleLock
    ns.ResetTargets(true)
    ns.ClearRotation()
    ns.refreshShot=true
    print("|cff75c9ffHunterCue|r "..(ns.singleLock and "已锁定单体" or "已恢复原目标模式"))
end

-- This signal is independent of the next action, even during a cast or GCD.
function ns.DistanceHint(s)
    if not s.target or not s.playerAlive or s.scanBlocked then return end
    local spells=s.spells or {}
    local arc,auto=spells.arcane,spells.auto
    -- A single explicit failure still merits an alert if the other
    -- probe is unavailable. Never derive a direction from conflicting reads.
    if s.ranged~=false then
        if s.ranged~=nil or not ((arc and arc.range==false) or (auto and auto.range==false)) then return end
        if (arc and arc.range==true) or (auto and auto.range==true) then return "调距离" end
    end
    local mark=spells.mark
    local far=s.longShot==true or (mark and mark.range==false and mark.wideProbe)
    if s.melee==true then return far and "调距离" or "后退" end
    if s.longShot==true or (far and s.melee==false) then return "靠近" end
    return "调距离"
end

local since,generation,lastBad,pulseAt,sounded,combatSince
function ns.DistanceWarning(s,visible)
    local now=s.now
    if not visible or not ns.db.rangeAlert or not now or not s.target or not s.playerAlive
        or s.scanBlocked or generation~=s.generation or (lastBad and now<lastBad) then
        since,lastBad,pulseAt,sounded,combatSince=nil,nil,nil,nil,nil
        generation=s.generation
    end
    if not visible or not ns.db.rangeAlert or not now then return end
    local hint=ns.DistanceHint(s)
    if not hint then since=nil;combatSince=nil;return end
    if not since and lastBad and now-lastBad>.4 then pulseAt=nil;sounded=nil end
    lastBad=now
    since=since or now
    if not s.inCombat then sounded=nil end
    if s.inCombat and ns.db.rangeSound then combatSince=combatSince or now else combatSince=nil end
    if now-since<.15 then return end
    pulseAt=pulseAt or now
    if combatSince and not sounded and now-combatSince>=1 then
        sounded=true
        pcall(PlaySound,8959,"SFX")
    end
    local age=now-pulseAt
    return hint,age<.16 or (age>=.32 and age<.48)
end

-- Raid preparation is local chat only. Never infer absence from an incomplete scan.
local function read(fn,...)
    if type(fn)~="function" then return nil end
    local ok,a,b,c=pcall(fn,...)
    if ok then return ns.Clean(a),ns.Clean(b),(ns.Clean(c)) end
end
local function buffs()
    if C_Secrets and C_Secrets.ShouldAurasBeSecret and read(C_Secrets.ShouldAurasBeSecret)~=false then return end
    local found={}
    for j=1,80 do
        local ok,a=pcall(C_UnitAuras.GetAuraDataByIndex,"player",j,"HELPFUL")
        if not ok or (issecretvalue and issecretvalue(a)) then return end
        if a==nil then return found end
        local id=ns.Clean(a.spellId)
        if type(id)~="number" then return end
        found[id]=true
    end
end
local function shaman()
    local me=read(UnitInRaid,"player")
    if type(me)~="number" then return end
    local _,_,party=read(GetRaidRosterInfo,me)
    if type(party)~="number" then return end
    for j=1,40 do
        local _,_,group=read(GetRaidRosterInfo,j)
        if group==party then
            local unit="raid"..j
            local _,class=read(UnitClass,unit)
            if class=="SHAMAN" and read(UnitIsConnected,unit)==true and read(UnitIsDeadOrGhost,unit)==false then
                return read(UnitGUID,unit)
            end
        end
    end
end
local seen
local function check(manual)
    if not ns.db or ns.LayoutLockedByCombat() or read(UnitIsDeadOrGhost,"player")~=false then return end
    local inside,kind=read(IsInInstance)
    if not inside or kind~="raid" or read(IsInRaid)~=true then
        if manual then print("HunterCue 仅在团队副本内检查增益") end
        return
    end
    local ok,a=pcall(buffs)
    if not ok or not a then
        if manual then print("HunterCue 增益信息不可读") end
        return
    end
    local missing={}
    local function need(id,name)
        if not a[id] then missing[#missing+1]=name end
    end
    if ns.db.checkMongoose then need(17538,"猫鼬") end
    if ns.db.checkFood then need(1248420,"食物") end
    if ns.db.checkMight then need(16329,"魂能之击") end
    if ns.db.checkAir then
        local guid=shaman()
        if not guid or guid~=seen then seen=nil end
        if a[8836] or a[10626] or a[25360] then seen=guid
        elseif seen then missing[#missing+1]="风之优雅覆盖" end
    end
    if #missing>0 then print("|cff75c9ffHunterCue|r 请检查："..table.concat(missing,"、"))
    elseif manual then print("HunterCue 当前检查项无提醒") end
end
function ns.CheckPrep(manual)
    if not pcall(check,manual) and manual then print("HunterCue 增益检查不可用") end
end
local f=CreateFrame("Frame");ns.prepEvents=f
for _,event in ipairs({"READY_CHECK","PLAYER_ENTERING_WORLD","GROUP_ROSTER_UPDATE","UNIT_AURA"}) do
    if event=="UNIT_AURA" then pcall(f.RegisterUnitEvent,f,event,"player")
    else pcall(f.RegisterEvent,f,event) end
end
f:SetScript("OnEvent",function(_,event)
    if event=="PLAYER_ENTERING_WORLD" then seen=nil end
    if event=="GROUP_ROSTER_UPDATE" and seen then
        local ok,guid=pcall(shaman)
        if not ok or guid~=seen then seen=nil end
    end
    if not ns.db or not ns.db.enabled then return end
    if event=="READY_CHECK" and ns.db.prepCheck then ns.CheckPrep(false) end
    if event=="UNIT_AURA" and ns.db.checkAir and not seen and not ns.LayoutLockedByCombat() then
        pcall(function()
            local _,kind=read(IsInInstance)
            if kind~="raid" then return end
            local a=buffs()
            if a and (a[8836] or a[10626] or a[25360]) then seen=shaman() end
        end)
    end
end)
