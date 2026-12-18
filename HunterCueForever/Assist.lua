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

-- Only a known, zero-minimum hostile spell can rule out the ranged dead zone.
function ns.DistanceHint(s)
    if not s.target or not s.playerAlive or s.scanBlocked or s.ranged~=false then return end
    if s.melee==true then return "后退" end
    local mark=s.spells and s.spells.mark
    if mark and mark.range==false and mark.wideProbe and s.melee==false then return "靠近" end
    return "调距离"
end

local since,generation
function ns.DistanceWarning(s,out,visible)
    local hint
    if visible and ns.db.rangeAlert and s.now then
        local key=out.key
        if not key or ((key=="arcane" or key=="aimed" or key=="sniper" or key=="multi")
            and s.spells[key] and s.spells[key].range==false) then
            hint=ns.DistanceHint(s)
        end
    end
    if not hint or generation~=s.generation or (since and s.now<since) then since=nil end
    generation=s.generation
    if not hint then return end
    since=since or s.now
    if s.now-since>=.15 then return hint end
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
