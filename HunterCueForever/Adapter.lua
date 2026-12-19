-- SPDX-License-Identifier: MIT
-- All game-state reads and event payloads terminate in this guarded adapter.
local _, ns = ...
function ns.Clean(v)
    if issecretvalue and issecretvalue(v) then return nil,false end
    return v,true
end
local function Call(fn,...)
    if type(fn)~="function" then return nil,false end
    local ok,v=pcall(fn,...)
    if not ok then return nil,false end
    return ns.Clean(v)
end
local function Pair(fn,...)
    if type(fn)~="function" then return nil,nil,false end
    local ok,a,b=pcall(fn,...)
    if not ok then return nil,nil,false end
    local av,ar=ns.Clean(a);local bv,br=ns.Clean(b)
    return av,bv,ar and br
end
local function ReadField(t,k) return t[k] end
local function Field(t,k)
    local v,readable=ns.Clean(t)
    if not readable or type(v)~="table" then return nil,false end
    return Call(ReadField,v,k)
end
local function Num(v)
    if type(v)=="number" and v==v and math.abs(v)<1e15 then return v end
end
local function Now() return Call(GetTime) or 0 end
local function CastInfo(now)
    if type(UnitCastingInfo)~="function" then return nil,false end
    local ok,name,_,_,started,ends,_,castID,_,spellID=pcall(UnitCastingInfo,"player")
    if not ok then return nil,false end
    local readable;name,readable=ns.Clean(name)
    if not readable then return nil,false end
    started=Num(ns.Clean(started));ends=Num(ns.Clean(ends));spellID=Num(ns.Clean(spellID))
    castID=ns.Clean(castID)
    if type(castID)~="string" and type(castID)~="number" then castID=nil end
    local key=spellID and ns.byID[spellID]
    if type(name)=="string" and started and ends and started<=ends and started/1000<=now
        and ends/1000>now and ends/1000-now<=6 and key and ns.castTime[key] then
        return name,true,key,ends/1000-now,started/1000,castID
    end
    return name,true,nil,nil,nil,nil,key
end
local function SpellAPI(name,...)
    return Call(C_Spell and C_Spell[name],...)
end
ns.known={};ns.cooldownCache={};ns.fences={};ns.pending={};ns.inferred={};ns.attempts={};ns.generation=0
ns.successAt={};ns.markSeen={};ns.sentCasts={}
ns.hawks={};ns.seenSuccess={}
local function TrimRecords(records,now)
    local count,oldest,oldestAt=0,nil,nil
    for k,v in pairs(records) do
        local at=type(v)=="table" and v.at or v
        if now-at>10 then records[k]=nil
        else
            count=count+1
            if not oldestAt or at<oldestAt then oldest=k;oldestAt=at end
        end
    end
    if count>32 and oldest then records[oldest]=nil end
end
function ns.ResetHawks(phase)
    ns.hawkState=ns.HawkTracker and ns.HawkTracker.New(Now(),phase) or nil
    ns.hawks=ns.hawkState and ns.hawkState.records or {}
end
function ns.PruneHawks(now)
    if ns.hawkState then ns.HawkTracker.Tick(ns.hawkState,now);ns.hawks=ns.hawkState.records end
end
function ns.SaveHawks()
    if ns.hawkState then HunterCueHawkState=ns.HawkTracker.Export(ns.hawkState,Now(),Num(Call(GetServerTime))) end
end
function ns.ResetTracking(full)
    ns.ResetStingRetry()
    ns.successAt={}
    if full then ns.markSeen={};ns.markHeld=nil end
    ns.cooldownCache={};ns.fences={};ns.pending={};ns.inferred={};ns.attempts={}
    if full then ns.ResetHawks(0);ns.seenSuccess={} end
    ns.lastAuto=nil;ns.meleeSince=nil;ns.lastError=nil;ns.generation=ns.generation+1
    ns.actionSerial=(ns.actionSerial or 0)+1;ns.lastActionAt=nil;ns.lastActionKey=nil;ns.lastBurstAt=nil
    if ns.ClearRotation then ns.ClearRotation() end
end
local function CommitSpells(known,ids,uncertain,readable)
    local mapChanged=false
    for key,id in pairs(known) do if ns.known[key]~=id then mapChanged=true end end
    for key,id in pairs(ns.known) do if known[key]~=id then mapChanged=true end end
    ns.known=known;ns.ids=ids;ns.unknownSpells=uncertain;ns.scanDegraded=not readable
    if mapChanged or ns.talentSwitchPending then ns.ResetTracking() end
    ns.talentSwitchPending=nil;ns.scanCandidate=nil
    if next(known) and not known.hawk and not uncertain.hawk then ns.ResetHawks(0) end
end
function ns.ResolvePendingScan()
    local c=ns.scanCandidate
    if ns.talentSwitchPending and c and (ns.enteringCombat==true or Call(InCombatLockdown)==true) then
        -- Use the already sanitized positive map; never keep old-talent skills
        -- or blank the entire fight while waiting for a protected rescan.
        CommitSpells(c.known,c.ids,c.uncertain,false);ns.scanPending=true
    end
end
function ns.ScanSpells(switch)
    local now=Now()
    if Call(InCombatLockdown)==true then ns.scanPending=true;return end
    if switch and not ns.talentSwitchPending then ns.talentSwitchPending=true;ns.scanTries=0;if ns.ClearRotation then ns.ClearRotation() end end
    local known,ids,uncertain={},{},{};local readable=true
    for key,ranks in pairs(ns.spells) do
        local learned={}
        for _,id in ipairs(ranks) do
            local yes=Call(IsPlayerSpell,id)
            if type(yes)~="boolean" then yes=Call(C_SpellBook and C_SpellBook.IsSpellKnown,id) end
            if type(yes)~="boolean" then readable=false;uncertain[key]=true end
            if yes==true then learned[id]=true end
        end
        local id=ns.SelectRank(ranks,learned)
        if id then known[key]=id;ids[id]=key end
    end
    if not next(known) then
        -- A transient empty spellbook cannot prove a talent was unlearned.
        readable=false;for key in pairs(ns.spells) do uncertain[key]=true end
    end
    ns.scanCandidate={known=known,ids=ids,uncertain=uncertain}
    local changed=false
    for key,id in pairs(known) do if ns.known[key]~=id then changed=true end end
    for key in pairs(ns.known) do if not known[key] and not uncertain[key] then changed=true end end
    ns.scanTries=(ns.scanTries or 0)+1
    ns.scanPending=not readable;ns.scanComplete=readable and next(known)~=nil
    if not readable and next(ns.known) and (changed or ns.talentSwitchPending) and ns.scanTries<3 then
        ns.talentSwitchPending=true;ns.nextScan=now+.5;return
    end
    if readable or changed or ns.talentSwitchPending or not next(ns.known) or ns.scanTries>=3 then
        CommitSpells(known,ids,uncertain,readable)
    end
    ns.nextScan=not readable and now+(ns.scanTries<3 and .5 or 5) or nil
    if readable then ns.scanTries=0 end
    if ns.ApplyUI then ns.ApplyUI() end
    if ns.RefreshOptions then ns.RefreshOptions() end
end
function ns.Profile()
    if ns.db.spec~="auto" then return ns.db.spec end
    if ns.known.wrath then return "bm" end
    if ns.known.strider then return "sv" end
    if ns.known.sniper then return "mm" end
    local u=ns.unknownSpells or {}
    if u.wrath or u.strider or u.sniper then return "generic" end
    return "bm"
end
-- Totem identities do not enter the cast-success byID map.
local hawkIdentity={[1293248]=true,[1312639]=true}
for _,id in ipairs(ns.spells.hawk) do hawkIdentity[id]=true end
function ns.ReadHawkSlots(changedSlot,force)
    if not ns.hawkState then return end
    local now=Now()
    if not force and ns.nextHawkScan and now<ns.nextHawkScan then ns.PruneHawks(now);return end
    ns.nextHawkScan=now+.25
    local count=Num(Call(GetNumTotemSlots));local complete=true
    if not count or count<1 or count>16 or count%1~=0 then
        count=Num(ns.Clean(MAX_TOTEMS))
        if not count or count<1 or count>16 or count%1~=0 then count=4;complete=false end
    end
    local names,icons={},{}
    for _,id in ipairs(ns.spells.hawk) do
        local name=SpellAPI("GetSpellName",id);local icon=Num(SpellAPI("GetSpellTexture",id))
        if type(name)=="string" then names[name]=true end
        if icon and icon~=134400 then icons[icon]=true end
    end
    names.Hawk=true;names["雄鹰"]=true;names["鹰"]=true
    local rows={}
    for slot=1,count do
        local row={kind="unknown"};rows[slot]=row
        if type(GetTotemInfo)=="function" then
            local ok,have,name,start,duration,icon,rate,id=pcall(GetTotemInfo,slot)
            if ok then
                have=ns.Clean(have);name=ns.Clean(name);start=Num(ns.Clean(start));duration=Num(ns.Clean(duration))
                icon=Num(ns.Clean(icon));local rateOK;rate,rateOK=ns.Clean(rate);id=Num(ns.Clean(id))
                if have==false then row.kind="empty"
                elseif have==true and ((id and hawkIdentity[id]) or (type(name)=="string" and names[name]) or (icon and icons[icon])) then
                    row.kind="hawk"
                    if start and start>=0 and start<=now+1 then row.start=start end
                    if duration and duration>0 and duration<=120 then row.duration=duration end
                    if row.start and row.duration and rateOK and (rate==nil or rate==1) then row.expires=start+duration end
                elseif have==true and id and (ns.byID[id]=="immolation" or ns.byID[id]=="explosive") then row.kind="other"
                elseif have==true then
                    -- Readably occupied. By something that is not a hawk, where its identity is readable too.
                    row.occupied=true;row.foreign=name~=nil or id~=nil or nil
                end
            end
        end
        if row.kind=="unknown" then complete=false end
    end
    local changed=Num(ns.Clean(changedSlot))
    if changedSlot~=nil and ns.db and ns.db.probe and ns.TraceEvent then
        local row=changed and rows[changed]
        pcall(ns.TraceEvent,"totem",(changed or "s").."|"..(not row and "-" or row.kind=="unknown" and (row.foreign and "foreign" or "hidden") or row.kind),now)
    end
    ns.HawkTracker.Observe(ns.hawkState,rows,complete,changed,now)
    ns.hawks=ns.hawkState.records
end
local function Cooldown(id)
    local info,ok=SpellAPI("GetSpellCooldown",id)
    if not ok or type(info)~="table" then return {} end
    local rate,readable=Field(info,"modRate")
    if readable and rate==nil then rate=1 end -- compatibility for APIs without this field
    return {active=Field(info,"isActive"),enabled=Field(info,"isEnabled"),rate=Num(rate),
        start=Num(Field(info,"startTime")),duration=Num(Field(info,"duration"))}
end
local function Remaining(cd,now)
    if cd.enabled~=true then return nil end
    if cd.active==false then return 0 end
    if cd.active==true and cd.start and cd.duration and cd.rate==1 then return math.max(0,cd.start+cd.duration-now) end
end
-- The isOnGCD flag is sampled only from its documented event context.
function ns.CooldownEvent()
    local now=Now()
    for key,id in pairs(ns.known) do
        local info=SpellAPI("GetSpellCooldown",id)
        ns.cooldownCache[key]={id=id,stamp=now,gcd=Field(info,"isOnGCD")}
    end
end
-- Bounded fallback only after an observed player cast. Static cooldowns may
-- differ from talented cooldowns; estimates never establish readiness.
local estimatedEnds={}
local estimatedGCD
local timedShots={arcane=true,aimed=true,multi=true,sniper=true,hawk=true}
local function RecordShotTimer(key,id,now)
    if not timedShots[key] then return end
    local base,gcd=Pair(GetSpellBaseCooldown,id)
    base=Num(base);gcd=Num(gcd)
    if base and base>0 and base<=60000 then
        for _,member in ipairs(ns.family[key] or {key}) do
            estimatedEnds[member]={ends=now+base/1000,id=ns.known[member]}
        end
    end
    if gcd and gcd>0 and gcd<=2000 and not ns.castTime[key] then estimatedGCD=now+gcd/1000 end
end
local function Duration(id,ignoreGCD)
    local object=SpellAPI("GetSpellCooldownDuration",id,ignoreGCD)
    if not object then return nil,nil,nil end
    local zero=Call(function() return object:IsZero() end)
    local remaining=Num(Call(function() return object:GetRemainingDuration() end))
    if remaining and remaining<0 then remaining=nil end
    if type(zero)~="boolean" then zero=nil end
    return object,zero,remaining
end
local function Availability(key,id,gcd,now,sample)
    local usable,oom,ok=Pair(C_Spell and C_Spell.IsSpellUsable,id)
    local cd=sample or Cooldown(id);local remaining=Remaining(cd,now)
    local main=false;for _,k in ipairs(ns.futureKeys) do if k==key then main=true end end
    local object,zero,ownRemaining
    if main then object,zero,ownRemaining=Duration(id,true) end
    local gcdOnly=false
    if gcd.active==true then
        if cd.start and cd.duration and cd.rate and gcd.start and gcd.duration and gcd.rate then
            gcdOnly=cd.start==gcd.start and cd.duration==gcd.duration and cd.rate==gcd.rate
        else
            local cache=ns.cooldownCache[key]
            gcdOnly=cache and cache.id==id and now-cache.stamp<=2 and cache.gcd==true or false
        end
    end
    local combined=cd.active
    if main and gcd.active==nil then
        local _,clear,seconds=Duration(id,false)
        if clear==false or (seconds and seconds>0) then combined=true
        elseif clear==true and combined==nil then combined=false end
    end
    local facts={combinedActive=combined,sampledAt=now,observedCD=cd.active and not gcdOnly and cd.rate==1 and cd.duration or nil,ownDuration=object,syncing=ns.fences[key]~=nil and now<ns.fences[key]}
    if cd.active==false then ns.ClockAgree(key) end
    -- One precedence for every combination: a positive spell-only remainder
    -- means the spell is cooling down, whatever the other reads say.
    if ownRemaining and ownRemaining>0 then
        remaining=ownRemaining;gcdOnly=false;facts.ownClear=false;facts.ownActive=true
    elseif zero==true then remaining=0;gcdOnly=gcd.active==true;facts.ownClear=true;facts.ownActive=false
    elseif zero==false then
        facts.ownClear=false;facts.ownActive=true
        -- The ordinary timer may be reporting only GCD. A native nonzero
        -- own cooldown outranks that classification, including stale flags.
        remaining=ownRemaining or (not gcdOnly and remaining or nil);gcdOnly=false
        -- A running cooldown cannot have zero left: the two clocks disagree.
        if remaining and remaining<=0 then remaining=nil end
    else
        if ownRemaining then remaining=ownRemaining end
        if gcdOnly or combined==false then facts.ownClear=true;facts.ownActive=false
        elseif main and gcd.clock and cd.active~=false then
            -- Nothing about this spell's own cooldown is readable except,
            -- perhaps, an "active" flag that is also true during the global
            -- cooldown. Time it from the player's own casts: a prediction.
            local left,known=ns.ClockLeft(key,now)
            if cd.active==nil or ns.ClockFuzzy(now,key) or (known and left>0) then
                if known then
                    facts.predicted=true
                    if left>0 then facts.ownClear=false;facts.ownActive=true;remaining=left
                    else facts.ownClear=true;facts.ownActive=false;remaining=0 end
                elseif cd.active==true then facts.ownClear=false;facts.ownActive=true end
            elseif ns.ClockContradict(key,now) then
                -- Ready by the clock, cooling down by the game, no global
                -- cooldown known: an untimed spell started one just now.
                facts.predicted=true;facts.ownClear=true;facts.ownActive=false;remaining=0
            else
                -- The flag outlasted a global cooldown: the prediction is disproved.
                facts.ownClear=false;facts.ownActive=true;facts.disproved=true
            end
        elseif cd.active==true then facts.ownClear=false;facts.ownActive=true end
    end
    if main and gcd.clock and not facts.predicted and not facts.syncing then
        -- "Finished" corrects the clock only on direct evidence: the spell's own
        -- flag or its own duration. A classification inferred from other reads does not.
        if facts.ownClear==true then if cd.active==false or zero==true then ns.ClockCorrect(key,now,nil) end
        elseif facts.ownActive and remaining and not facts.estimated then ns.ClockCorrect(key,now,remaining) end
    end
    local estimate=estimatedEnds[key]
    if facts.predicted then estimatedEnds[key]=nil
    elseif (facts.ownClear and not facts.syncing) or (estimate and (estimate.id~=id or estimate.ends<=now)) then
        estimatedEnds[key]=nil
    elseif estimate and facts.ownActive and remaining==nil then
        remaining=estimate.ends-now;facts.estimated=true
    end
    -- Two separate reasons: the read itself failed or the spell is disabled,
    -- and the short fence after a cast. Rotation.lua treats them differently.
    facts.unavailable=not ok or cd.enabled~=true
    facts.blocked=facts.unavailable or facts.syncing
    if not ok then return nil,remaining,oom,usable,nil,facts end
    if usable~=true or oom==true or facts.syncing or cd.enabled==false then return false,remaining,oom,usable,false,facts end
    if cd.enabled~=true then return nil,remaining,oom,usable,nil,facts end
    if facts.ownClear then return true,0,oom,usable,true,facts end
    if cd.active~=true and facts.ownActive~=true then return nil,remaining,oom,usable,nil,facts end
    local gcdRemaining=gcd.remaining or Remaining(gcd,now)
    local future=gcd.active==true and remaining and gcdRemaining and remaining<=gcdRemaining+0.001 and not facts.estimated and not gcd.estimated
    return gcdOnly or future or false,remaining,oom,usable,gcdOnly,facts
end
-- Burst reminders describe OWN cooldown readiness, not the next main action.
-- A readable native ignore-GCD result outranks timing/cache heuristics.
local function BurstAvailability(key,id,gcd,now,usable,oom,cd)
    if ns.fences[key] and now<ns.fences[key] then return false,"施放后同步" end
    if type(usable)~="boolean" or type(oom)~="boolean" then return nil,"可用性或资源未知" end
    if oom then return false,"资源不足" end
    if cd.enabled==false then return false,"技能未启用" end
    if cd.enabled~=true then return nil,"冷却启用状态未知" end
    local duration=SpellAPI("GetSpellCooldownDuration",id,true)
    local clear=duration and Call(function() return duration:IsZero() end)
    local source
    if type(clear)=="boolean" then
        source=clear and "原生：自身冷却就绪" or "原生：自身冷却中"
    elseif cd.active==false then
        clear=true;source="备用：无冷却"
    elseif cd.active==true and gcd.active==true then
        if cd.start and cd.duration and cd.rate and gcd.start and gcd.duration and gcd.rate then
            clear=cd.start==gcd.start and cd.duration==gcd.duration and cd.rate==gcd.rate
            source=clear and "备用：仅公共CD" or "备用：自身冷却中"
        else
            local cache=ns.cooldownCache[key]
            clear=cache and cache.id==id and now-cache.stamp<=2 and cache.gcd==true or false
            source=clear and "备用：公共CD事件" or "自身冷却无法确认"
        end
    else
        clear=false;source="自身冷却未就绪或未知"
    end
    if not clear then return false,source end
    if usable then return true,source end
    if gcd.active==true then return true,source.." / 公共CD保留" end
    return false,"非公共CD期间不可用"
end
local function Cost(id)
    local costs=SpellAPI("GetSpellPowerCost",id)
    if type(costs)~="table" then return nil end
    for i=1,8 do
        local row=Field(costs,i)
        if not row then break end
        if Field(row,"type")==0 then return Num(Field(row,"cost")) end
    end
end
local function Aura(key)
    if Call(C_Secrets and C_Secrets.ShouldAurasBeSecret)==true then return nil end
    local unknown=false
    for i=1,40 do
        local a,ok=Call(C_UnitAuras and C_UnitAuras.GetAuraDataByIndex,"target",i,
            key=="mark" and "HARMFUL" or "HARMFUL|PLAYER")
        if not ok then return nil end
        if a==nil then if unknown then return nil end;return false end
        local id,readable=Field(a,"spellId")
        if not readable then unknown=true
        elseif id and ns.byID[id]==key then
            local expires=Num(Field(a,"expirationTime"))
            return true,expires and expires>0 and math.max(0,expires-Now()) or nil
        end
    end
    return nil -- bounded/partial enumeration cannot prove absence.
end
local RecordMark
local function TargetIdentity()
    local guid=Call(UnitGUID,"target")
    local name,realm=Pair(UnitName,"target")
    if type(guid)~="string" or type(name)~="string" then return nil end
    return {guid=guid,name=name,full=type(realm)=="string" and realm~="" and name.."-"..realm or name}
end
-- Hunter's Mark lasts two minutes. Records are keyed by target GUID and
-- survive target switches. They are written by this player's paired casts,
-- and by a readable debuff whose remaining time is also readable (any
-- hunter's). A Mark seen without a readable end writes nothing.
local MARK_DURATION=120
local MARK_REST=8
function RecordMark(guid,expires,now)
    ns.markSeen[guid]=expires
    local count,oldest,oldestAt=0,nil,nil
    for k,v in pairs(ns.markSeen) do
        if v<=now then ns.markSeen[k]=nil
        else
            count=count+1
            if not oldestAt or v<oldestAt then oldest=k;oldestAt=v end
        end
    end
    if count>32 and oldest then ns.markSeen[oldest]=nil end
end
function ns.TargetChanged()
    if ns.TraceTarget then pcall(ns.TraceTarget,Now()) end
    ns.ResetStingRetry()
    ns.generation=ns.generation+1;ns.inferred={};ns.pending={};ns.attempts={};ns.meleeSince=nil;ns.lastAuto=nil
    if ns.ClearRotation then ns.ClearRotation() end
end
-- Until a provisional press is settled the game may still report the spell and
-- its family as ready: do not offer them meanwhile.
local function FenceProvisional(key)
    local untilTime=ns.ClockProvisional(key) and ns.ClockProvisionalEnd() or nil
    for _,member in ipairs(ns.family[key] or {key}) do ns.cooldownCache[member]=nil;ns.fences[member]=untilTime end
end
function ns.Sent(unit,targetName,guid,id)
    unit=ns.Clean(unit);targetName=ns.Clean(targetName);guid=ns.Clean(guid);id=ns.Clean(id)
    if unit~="player" or type(guid)~="string" or type(id)~="number" then return end
    local key=ns.byID[id]
    if key and key~="auto" and not ns.burstOption[key] then
        local at=Now()
        if ns.ClockSent(key,at,ns.family[key],guid) then
            -- No cast bar will announce this one: the press itself is the action.
            ns.actionSerial=(ns.actionSerial or 0)+1;ns.lastActionAt=at;ns.lastActionKey=key
            FenceProvisional(key)
        end
        -- A request aimed at a differently named unit is not for the current target.
        local current=Call(UnitName,"target")
        local elsewhere=type(targetName)=="string" and type(current)=="string" and targetName~=current
        ns.sentCasts[guid]={key=key,at=at,generation=ns.generation,name=targetName,elsewhere=elsewhere}
        local n=0;for k,v in pairs(ns.sentCasts) do n=n+1;if at-v.at>10 or n>16 then ns.sentCasts[k]=nil end end
        if ns.TraceEvent then pcall(ns.TraceEvent,"sent",key,at) end
    end
    if key~="mark" and key~="sting" then return end
    local target=TargetIdentity()
    if not target or not targetName then return end
    if targetName~=target.name and targetName~=target.full then return end
    local retrySafe=true
    for _,token in ipairs({"mouseover","focus"}) do
        local otherName=Call(UnitName,token);local otherGUID=Call(UnitGUID,token)
        if otherName==target.name and otherGUID and otherGUID~=target.guid then return end
        if key=="sting" and Call(UnitExists,token)~=false and otherGUID~=target.guid
            and (not otherName or otherName==target.name) then retrySafe=false end
    end
    ns.pending[guid]={key=key,retrySafe=retrySafe,target=target.guid,generation=ns.generation,at=Now()}
    local n=0;for k,v in pairs(ns.pending) do
        n=n+1;if Now()-v.at>10 or n>16 then ns.pending[k]=nil end
    end
end
function ns.Succeeded(unit,guid,id)
    unit=ns.Clean(unit);guid=ns.Clean(guid);id=ns.Clean(id)
    if unit~="player" or type(id)~="number" then return end
    local key=ns.byID[id]
    if not key then
        ns.ClockOther(Now())
        if ns.TraceEvent then pcall(ns.TraceEvent,"other",id,Now()) end;return
    end
    local now=Now()
    if key~="auto" and type(guid)=="string" then
        if ns.seenSuccess[guid] and now-ns.seenSuccess[guid]<=10 then return end
        ns.seenSuccess[guid]=now;TrimRecords(ns.seenSuccess,now)
    end
    if (key=="hawk" or key=="arcane") and ns.hawkState and ns.hawkState.lastSuccess
        and now>=ns.hawkState.lastSuccess and now-ns.hawkState.lastSuccess<.15 then return end
    if key~="auto" and ns.TraceCast then pcall(ns.TraceCast,key,now) end
    RecordShotTimer(key,id,now)
    local isBurst=ns.burstOption[key]~=nil
    local provisional=ns.ClockProvisional(key)
    if not isBurst and key~="auto" then ns.ClockCast(key,now,ns.family[key]) end
    for _,k in ipairs(ns.family[key] or {key}) do
        ns.cooldownCache[k]=nil;ns.fences[k]=now+(isBurst and 1 or 0.25)
        if not isBurst and key~="auto" then ns.successAt[k]=now end
    end
    if isBurst then ns.lastBurstAt=now
    elseif key~="auto" then
        -- A provisional press was already counted as the action when it was sent.
        if not provisional then ns.actionSerial=(ns.actionSerial or 0)+1 end
        ns.lastActionAt=now
        ns.lastActionKey=(key~="mark" and key~="sting") and key or nil -- Independent monitors never occupy the spent main icon.
    end
    if key=="hawk" or key=="arcane" then
        if ns.hawkState then ns.HawkTracker.Success(ns.hawkState,key,now);ns.hawks=ns.hawkState.records;ns.SaveHawks() end
    elseif key=="auto" then ns.lastAuto=now end
    if type(guid)~="string" then return end
    if key=="mark" then
        -- Where this player's own Mark went: the target selection it was sent
        -- in, and the target's identity where that is readable.
        local out,sent=ns.sentCasts[guid],ns.pending[guid]
        -- Sent at a differently named unit (focus, mouseover): held, but not by this target.
        local away=out and out.elsewhere
        ns.markHeld={at=now,expires=now+MARK_DURATION,generation=away and -1 or (out and out.generation or ns.generation),
            guid=not away and sent and sent.key=="mark" and sent.target or nil}
    end
    if key=="mark" and type(Call(UnitGUID,"target"))~="string" then
        -- No target identity (instances): remember the Mark for this target
        -- selection only, and only for a cast that was sent during it.
        local out=ns.sentCasts[guid]
        local name=Call(UnitName,"target")
        if out and out.key=="mark" and not out.elsewhere and out.generation==ns.generation and now-out.at<=10
            and not (type(out.name)=="string" and type(name)=="string" and out.name~=name) then
            ns.markSelection={generation=ns.generation,expires=now+MARK_DURATION}
        end
    end
    ns.sentCasts[guid]=nil
    local sent=ns.pending[guid];ns.pending[guid]=nil
    if not sent or sent.key~=key or sent.generation~=ns.generation or now-sent.at>10 then return end
    local target=TargetIdentity()
    if target and target.guid==sent.target then
        if key=="sting" then
            ns.inferred[key]={expires=now+15,target=target.guid,generation=ns.generation}
            if sent.retrySafe and ns.db.stingEnabled and not ns.stingConflict then ns.StingCastObserved(now) end
            return
        end
        local previous=ns.attempts[key]
        ns.attempts[key]={at=now,failures=previous and previous.failures or 0,
            pauseUntil=previous and previous.pauseUntil or 0,checked=false}
        if key=="mark" then RecordMark(target.guid,now+MARK_DURATION,now) end
    end
end
local function AuraState(key,now,observe)
    local active,remaining=Aura(key)
    if key=="sting" and observe then ns.ObserveStingResult(now,active) end
    local attempt=ns.attempts[key]
    if key=="mark" then
        -- A readable debuff list is the truth and also seeds the record used
        -- while it is hidden in combat.
        local guid=Call(UnitGUID,"target")
        if type(guid)~="string" then guid=nil end
        if active==true then
            if guid and remaining then RecordMark(guid,now+remaining,now) end
        elseif active==false then
            if guid then ns.markSeen[guid]=nil end
            -- Readably gone from the target it was cast on: nothing is held any more.
            local held=ns.markHeld
            if held and ((guid and held.guid==guid) or (not held.guid and held.generation==ns.generation)) then ns.markHeld=nil end
        else
            if not guid then
                local record=ns.markSelection
                if record and record.generation==ns.generation and record.expires>now then return true,true,false,record.expires-now end
                return false,true,false
            end
            local expires=ns.markSeen[guid]
            if expires and expires>now then return true,true,false,expires-now end
            ns.markSeen[guid]=nil
            return false,true,false
        end
    end
    if active==true then ns.attempts[key]=nil;return true,false,false,remaining end
    if active==false and attempt then
        if not attempt.checked and now-attempt.at>=2 then
            attempt.checked=true;attempt.failures=math.min(2,attempt.failures+1)
            if attempt.failures>=2 then attempt.pauseUntil=now+20 end
        end
        return false,false,now<attempt.pauseUntil
    end
    if active~=nil then return active,false,false end
    local estimate=ns.inferred[key];local target=TargetIdentity()
    if estimate and target and target.guid==estimate.target and estimate.generation==ns.generation then
        return now<estimate.expires,true
    end
    return nil,false
end
local function ProbeRange(spells,keys)
    local yes,no,unknown,any=false,false,false,false
    for _,key in ipairs(keys) do
        local p=spells[key]
        if p then
            any=true
            if p.range==true then yes=true elseif p.range==false then no=true else unknown=true end
        end
    end
    if yes and not no then return true end
    if any and no and not yes and not unknown then return false end
    return nil -- Conflicting explicit probes and unknown-only evidence are not a distance proof.
end
function ns.ResetTargets(hard)
    ns.targetScan=nil
    if hard~=false then ns.targetEstimate=ns.TargetEstimator and ns.TargetEstimator.New() or nil end
end
-- Native Forever uses GetUnit/unitToken on the base. Some layouts
-- expose a legacy token on the unit frame. Read one token per plate.
local function PlateUnit(plate)
    if type(plate)~="table" or Call(Field(plate,"IsForbidden"),plate)==true then return end
    local function Valid(v)
        if type(v)=="string" and v:match("^nameplate%d+$") then return v end
    end
    local unit=Valid(Call(Field(plate,"GetUnit"),plate)) or Valid(Field(plate,"unitToken"))
        or Valid(Field(plate,"namePlateUnitToken"))
    if unit then return unit end
    for _,key in ipairs({"UnitFrame","unitFrame"}) do
        local child=Field(plate,key)
        if type(child)=="table" and Call(Field(child,"IsForbidden"),child)~=true then
            unit=Valid(Field(child,"namePlateUnitToken")) or Valid(Field(child,"unitToken"))
                or Valid(Field(child,"unit")) or Valid(Field(child,"displayedUnit"))
            if unit then return unit end
        end
    end
end
local function TargetScan(probes,checkIsolation)
    local result={count=0,unknown=0,calls=0,code="plate",reason="未确认当前目标的姓名板"}
    local plates=Call(C_NamePlate and C_NamePlate.GetNamePlates)
    if type(plates)~="table" then result.reason="姓名板列表不可读";return result end
    local size=Num(Call(function() return #plates end))
    if not size or size<0 then result.reason="姓名板列表不可读";return result end
    local units,seen={},{};local anchor
    local targetPlate=Call(C_NamePlate.GetNamePlateForUnit,"target")
    local matchedPlate=false
    result.partial=size>80
    for i=1,math.min(size,80) do
        local plate=Field(plates,i)
        local matches=type(plate)=="table" and rawequal(plate,targetPlate)
        local unit=PlateUnit(plate)
        if not unit then
            result.partial=true;result.unknown=result.unknown+1
            if matches then matchedPlate=true end
        else
            if not seen[unit] then seen[unit]=true;units[#units+1]=unit end
            local same=Call(UnitIsUnit,unit,"target")
            if same==true or (same==nil and matches) then anchor=unit end
        end
    end
    if not anchor and matchedPlate then
        -- Avoid double counting an alias when comparison itself is restricted.
        anchor="target"
        for i=#units,1,-1 do
            if Call(UnitIsUnit,units[i],"target")~=false then table.remove(units,i) end
        end
    end
    if not anchor then
        if result.partial then result.reason="当前目标姓名板未确认，部分单位不可读" end
        return result
    end
    local own={"player"};local team={}
    if Call(UnitExists,"pet")==true then own[#own+1]="pet" end
    local raid=Call(IsInRaid)
    if raid==nil then result.partial=true end
    if raid~=nil then
        local prefix=raid and "raid" or "party"
        for i=1,raid and 40 or 4 do
            local unit=prefix..i;local exists=Call(UnitExists,unit)
            if exists==true then
                team[#team+1]=unit
                if Call(UnitExists,prefix.."pet"..i)==true then team[#team+1]=prefix.."pet"..i end
            elseif exists==nil then result.partial=true end
        end
    end
    local checks={{UnitExists,true},{UnitIsDeadOrGhost,false},{UnitIsPlayer,false},{UnitAffectingCombat,true}}
    local function Eligible(unit)
        for _,probe in ipairs(checks) do
            local value=Call(probe[1],unit)
            if value==nil then return nil end
            if value~=probe[2] then return false end
        end
        local attack=Call(UnitCanAttack,"player",unit)
        if attack==false then return false end
        if attack~=true then return nil end
        local unknown=false
        for _,id in ipairs(probes) do
            local value=SpellAPI("IsSpellInRange",id,unit)
            if value==true then return true end
            if value~=false then unknown=true end
        end
        if unknown then return nil end
        return false
    end
    local function Threat(unit,engagers)
        local unknown=false
        for _,who in ipairs(engagers) do
            if result.calls>=512 then result.partial=true;return nil end
            result.calls=result.calls+1
            local value,readable=Call(UnitThreatSituation,who,unit)
            if readable and type(value)=="number" and value>=0 and value<=3 and value==math.floor(value) then return true end
            if not readable or value~=nil then unknown=true end
        end
        if unknown then return nil end
        return false
    end
    -- A restricted threat result is not positive evidence. Require a
    -- separately readable group victim, and share the threat-call budget.
    local function Victim(unit)
        local victim=unit.."target"
        if result.calls>=512 then result.partial=true;return false end
        result.calls=result.calls+1
        local member=UnitPlayerOrPetInParty
        if raid then member=UnitPlayerOrPetInRaid end
        if Call(member,victim)==true then
            result.victims=(result.victims or 0)+1;return true
        end
        for _,members in ipairs({own,team}) do
            for _,who in ipairs(members) do
                if result.calls>=512 then result.partial=true;return false end
                result.calls=result.calls+1
                if Call(UnitIsUnit,victim,who)==true then
                    result.victims=(result.victims or 0)+1;return true
                end
            end
        end
        return false
    end
    if Eligible(anchor)~=true then result.code="range";result.reason="当前目标范围或交战状态未确认";return result end
    local a=Threat(anchor,own)
    if a~=true then
        local other=Threat(anchor,team)
        a=other==true or ((a==nil or other==nil) and Victim(anchor))
    end
    if a~=true then result.code="threat";result.reason="未确认当前目标与本队交战";return result end
    result.count=1;result.valid=true;result.code="ok";result.reason="已确认交战目标（估算）"
    local pending={}
    -- First cover all player/pet engagements, so foreign raid combat cannot
    -- consume the full budget before our own pack is considered.
    for _,unit in ipairs(units) do
        if unit~=anchor then
            local eligible=Eligible(unit)
            if eligible==true then
                local ownThreat=Threat(unit,own)
                if ownThreat==true then result.count=result.count+1
                else pending[#pending+1]={unit=unit,unknown=ownThreat==nil} end
            elseif eligible==nil then result.unknown=result.unknown+1 end
            if result.count>=6 then return result end
        end
    end
    for i,p in ipairs(pending) do
        local threat=Threat(p.unit,team)
        if threat==true or ((threat==nil or p.unknown) and Victim(p.unit)) then result.count=result.count+1
        elseif threat==nil or p.unknown then result.unknown=result.unknown+1 end
        if result.count>=6 then return result end
        if result.calls>=512 then
            result.partial=true;result.unknown=result.unknown+#pending-i;break
        end
    end
    if checkIsolation and result.count==1 and not result.partial and result.unknown==0
        and Call((C_CVar and C_CVar.GetCVarBool) or GetCVarBool,"nameplateShowEnemies")==true then
        result.isolated=true
        for _,unit in ipairs(units) do
            if unit~=anchor and Call(UnitIsDeadOrGhost,unit)~=true and Call(UnitCanAttack,"player",unit)~=false then
                result.isolated=false;break
            end
        end
    end
    return result
end
function ns.EffectiveTargets(s)
    local mode=ns.singleLock and 1 or ns.db.targets
    if mode~=0 then
        ns.targetStatus={count=mode,effective=mode,code="manual",reason="手动"};return mode
    end
    local T=ns.TargetEstimator
    if not T then ns.targetStatus={count=0,effective=1,reason="请完全退出并重启游戏，加载自动目标模块"};return 1 end
    ns.targetEstimate=ns.targetEstimate or T.New()
    if not s.inCombat or not s.playerAlive then ns.ResetTargets() end
    if not s.inCombat or not s.target or s.targetInCombat~=true or s.scanBlocked or (s.ranged~=true and s.melee~=true) then
        ns.targetScan=nil
        local kept=T.Suspend(ns.targetEstimate,s.now)
        -- A live target that is readably not fighting is not part of the pack.
        local code=not s.inCombat and "idle" or s.scanBlocked and "scan" or not s.target and "notarget"
            or s.targetInCombat==false and "unengaged" or s.targetInCombat~=true and "combat" or "range"
        if code=="idle" or code=="scan" or code=="unengaged" then kept=1 end
        local reason=not s.target and (s.targetReason or "目标无效") or not s.inCombat and "玩家未进入战斗"
            or s.targetInCombat~=true and "目标交战未确认" or s.scanBlocked and "技能扫描中" or "目标射程未确认"
        ns.targetStatus={count=0,effective=kept,code=code,reason=reason..(kept>1 and "，暂时保留上次数量" or "，回退单体")};return kept
    end
    local probes={};local ranged=ns.known.arcane or ns.known.auto
    if ranged then probes[#probes+1]=ranged end
    for _,key in ipairs({"raptor","mongoose","strider"}) do if ns.known[key] then probes[#probes+1]=ns.known[key] end end
    local checkIsolation=false
    local key=table.concat(probes,":")..(checkIsolation and ":isolated" or "");local c=ns.targetScan
    if not c or c.key~=key or s.now<c.at or s.now-c.at>=.5 then
        c=TargetScan(probes,checkIsolation);c.at=s.now;c.key=key;ns.targetScan=c
        if c.valid then
            c.effective,c.targetIsolated=T.Observe(ns.targetEstimate,s.now,c.count,c.isolated)
            if c.effective<T.Category(c.count) then c.reason="等待连续确认" end
        end
    end
    if not c.valid then
        -- Asked on every refresh, not only on a new scan: the time limit is exact.
        c.effective=T.Suspend(ns.targetEstimate,s.now)
    end
    s.targetIsolated=c.targetIsolated==true
    ns.targetStatus=c
    return c.effective
end
function ns.TargetStatusText()
    local t=ns.targetStatus or {count=0,effective=1,reason="等待采样"}
    return (ns.singleLock and "临时单体" or ns.db.targets==0 and "自动估算" or "手动").." / 确认 "..t.count..(t.count>=6 and "+" or "")
        .." / 当前策略 "..t.effective.." / "..t.reason
        ..((t.unknown or 0)>0 and " / 未确认 "..t.unknown or "")..(t.partial and " / 部分采样" or "")..(t.victims and " / 正在攻击本队 "..t.victims or "")
end
-- Creature type ID -> hunter tracking spell ID. Read the active build independently
-- of the rotation profile, since MM and BM hunters can purchase Survival talents.
local trackingSpells={[1]=1494,[2]=19879,[3]=19878,[4]=19880,[5]=19882,[6]=19884,[7]=19883}
local trackingCache={}
local function TalentConfig()
    local spec=C_SpecializationInfo
    local config
    if spec and spec.GetActiveSpecGroup and spec.GetCombatConfigIDForSpecGroup then
        local group,ok=Call(spec.GetActiveSpecGroup)
        if not ok then return false end
        if type(group)=="number" then
            config,ok=Call(spec.GetCombatConfigIDForSpecGroup,group)
            if not ok then return false end
        end
    end
    if config==nil then config=Call(C_ClassTalents and C_ClassTalents.GetActiveConfigID) end
    if not Num(config) or config<=0 then return false end
    return config
end
local function ImprovedTracking()
    local config=TalentConfig();if not config then return false end
    local node=Call(C_Traits and C_Traits.GetNodeInfo,config,104996)
    local rank=Num(Field(node,"activeRank"))
    return Field(node,"ID")==104996 and Field(Field(node,"activeEntry"),"entryID")==129660
        and rank~=nil and rank>=1 and rank<=5 and rank==math.floor(rank)
end
-- Improved Arcane Shot (talent spell 19454): 0.3 s off Arcane Shot per rank.
-- Read out of combat by walking the active talent tree; nil when unreadable.
local ARCANE_TALENT=19454
local function ArcaneCut()
    local config=TalentConfig();if not config then return nil end
    local traits=C_Traits;if not traits then return nil end
    local info=Call(traits.GetConfigInfo,config)
    local trees=Field(info,"treeIDs");if type(trees)~="table" then return nil end
    local seen=0
    for _,tree in ipairs(trees) do
        local nodes=Call(traits.GetTreeNodes,tree)
        if type(nodes)=="table" then
            for _,node in ipairs(nodes) do
                seen=seen+1;if seen>400 then return nil end
                local data=Call(traits.GetNodeInfo,config,node)
                local entry=Field(Field(data,"activeEntry"),"entryID")
                local rank=Num(Field(data,"activeRank"))
                if entry and rank and rank>0 then
                    local definition=Field(Call(traits.GetEntryInfo,config,entry),"definitionID")
                    local spell=definition and Field(Call(traits.GetDefinitionInfo,definition),"spellID")
                    if spell==ARCANE_TALENT then return math.min(1.5,rank*0.3) end
                end
            end
        end
    end
    return seen>0 and 0 or nil
end
local clockConfigAt
-- Out of combat only: talent and base cooldowns for the player's own clock.
local function RefreshClockConfig(now,combat)
    if combat or (clockConfigAt and now-clockConfigAt<5) then return end
    clockConfigAt=now
    local cut=ArcaneCut()
    ns.clockTalent=cut
    if cut~=nil then ns.ClockConfig(cut>0 and cut or nil) end
    for _,key in ipairs({"sniper","volley"}) do
        local id=ns.known[key]
        local base=id and Num((Pair(GetSpellBaseCooldown,id)))
        if base and base>=1000 and base<=600000 then ns.ClockBase(key,base/1000) end
    end
end
local creatureBySpell={}
for kind,spell in ipairs(trackingSpells) do creatureBySpell[spell]=kind end

-- Only public menu data enters this table. An active/ambiguous category has
-- no image. Missing spellID on a normal non-spell filter is valid.
local function InactiveTrackingIcons()
    local map=C_Minimap
    local count=Num(Call(map and map.GetNumTrackingTypes))
    if not count or count<1 or count>128 or count~=math.floor(count) then return nil end
    local icons,seen={},{}
    for i=1,count do
        local row=Call(map.GetTrackingInfo,i)
        if type(row)~="table" then return nil end
        local id,ok=Field(row,"spellID")
        if not ok then return nil end
        local kind=creatureBySpell[id]
        if kind then
            local texture=Num(Field(row,"texture"))
            if not seen[kind] and Field(row,"active")==false and texture and texture>0 then
                icons[kind]=texture
            else
                icons[kind]=nil
            end
            seen[kind]=true
        end
    end
    return icons
end
function ns.InvalidateTracking(talent)
    trackingCache.nextScan=nil;trackingCache.icons=nil
    if talent then trackingCache.nextTalent=nil end
    if ns.HideTracking then ns.HideTracking() end
end
function ns.TrackingIcon(s)
    trackingCache.spell=nil
    if not ns.db.trackingReminder or not s.target or s.scanBlocked then return nil end
    local now=s.now
    if not trackingCache.nextTalent or now>=trackingCache.nextTalent then
        trackingCache.talented=ImprovedTracking()
        trackingCache.nextTalent=now+2
    end
    if not trackingCache.talented then return nil end
    if not trackingCache.nextScan or now>=trackingCache.nextScan then
        trackingCache.icons=InactiveTrackingIcons()
        trackingCache.nextScan=now+.25
    end
    local icons=trackingCache.icons
    if not icons or not next(icons) then return nil end
    local ok,_,kind=pcall(UnitCreatureType,"target")
    if not ok then return nil end
    if issecretvalue and issecretvalue(kind) then
        -- Display sink only: do not store or inspect this value or the
        -- resulting layout. The snapshot contains only public menu images.
        if ns.SetTrackingDisplayValue and ns.SetTrackingDisplayValue(kind) then
            s.nativeTrackingIcons=icons
        end
        return nil
    end
    trackingCache.spell=trackingSpells[kind]
    return icons[kind]
end
local trackingTalentEvents={PLAYER_ENTERING_WORLD=true,PLAYER_TALENT_UPDATE=true,ACTIVE_TALENT_GROUP_CHANGED=true,
    CHARACTER_POINTS_CHANGED=true,SPELLS_CHANGED=true,TRAIT_CONFIG_UPDATED=true,TRAIT_CONFIG_LIST_UPDATED=true}
function ns.Snapshot(observeSting)
    local now=Now();local db=ns.db
    ns.ResolvePendingScan()
    ns.ReadHawkSlots()
    local s={now=now,spells={},spec=ns.Profile(),targets=db.targets,targetsManual=ns.singleLock and 1 or db.targets,aoeVolley=db.aoeVolley,
        cooldowns=db.cooldowns,hawks={},readiness=false,stingEnabled=db.stingEnabled}
    for _,h in ipairs(ns.hawks) do s.hawks[#s.hawks+1]={arrives=h.arrives,expires=h.expires} end
    s.hawkPhase=ns.hawkState and ns.hawkState.phase
    s.hawkUnknown=not ns.known.hawk and ns.unknownSpells and ns.unknownSpells.hawk
    s.arcaneUnknown=not ns.known.arcane and ns.unknownSpells and ns.unknownSpells.arcane
    s.scanBlocked=ns.talentSwitchPending==true;s.mmSniper=db.mmSniper
    s.generation=ns.generation;s.actionSerial=ns.actionSerial or 0
    s.lastActionAt=ns.lastActionAt;s.lastActionKey=ns.lastActionKey;s.lastBurstAt=ns.lastBurstAt
    s.selectionBlockedUntil=now
    for key,untilTime in pairs(ns.fences) do
        if key~="auto" and not ns.burstOption[key] and ns.known[key] and untilTime>s.selectionBlockedUntil then
            s.selectionBlockedUntil=untilTime
        end
    end
    s.burstRacial=db.burstRacial;s.burstRapid=db.burstRapid;s.burstWrath=db.burstWrath
    s.markReminder=db.markReminder;s.markInCombat=db.markInCombat;s.markOut=db.markOut
    s.classification=Call(UnitClassification,"target");s.targetInCombat=Call(UnitAffectingCombat,"target")
    if s.classification~="worldboss" and db.markReminder=="priority" then
        for i=1,5 do
            if Call(UnitIsUnit,"target","boss"..i)==true then s.bossTarget=true;break end
        end
    end
    s.inCombat=ns.enteringCombat==true or Call(InCombatLockdown)==true
    RefreshClockConfig(now,s.inCombat)
    local dead=Call(UnitIsDeadOrGhost,"player")
    local feigning=Call(UnitIsFeignDeath,"player")
    s.playerAlive=dead==false and feigning~=true
    -- Ammunition slot. An empty slot reads as "no item" (its count then reads
    -- 1), so an ID must have been seen before that is taken as "ran out".
    local ammoID,ammoRead=Call(GetInventoryItemID,"player",0)
    if type(ammoID)=="number" then ns.ammoSeen=true;s.noAmmo=Call(GetInventoryItemCount,"player",0)==0
    elseif ammoRead and ammoID==nil then s.noAmmo=ns.ammoSeen==true end
    -- PLAYER_DEAD is authoritative. A snapshot cannot distinguish Feign Death
    -- when the dedicated predicate is missing or protected, so retain history.
    if dead==true and feigning==false then ns.ResetHawks(0);s.hawks={};s.hawkPhase=0 end
    local exists=Call(UnitExists,"target")
    local down=Call(UnitIsDeadOrGhost,"target")
    local human=Call(UnitIsPlayer,"target")
    local attack=Call(UnitCanAttack,"player","target")
    if not s.playerAlive then s.targetReason="玩家未存活或假死"
    elseif exists~=true then s.targetReason=exists==false and "未选目标" or "目标存在状态未知"
    elseif down~=false then s.targetReason=down and "目标已死亡" or "目标生死未知"
    elseif human~=false then s.targetReason=human and "目标是玩家" or "目标类型未知"
    elseif attack~=true then s.targetReason=attack==false and "目标不可攻击" or "攻击资格未知" end
    s.target=s.targetReason==nil
    if ns.TrackVisible(db,s) then s.trackingIcon=ns.TrackingIcon(s) end
    local cast,castOK,castKey,castRemaining,castStartedAt,castID,castHint=CastInfo(now)
    local channel,channelOK=Call(UnitChannelInfo,"player")
    s.casting=not castOK or not channelOK or cast~=nil or channel~=nil
    if channelOK and channel==nil and castOK then
        s.castHint=castHint;s.castKey=castKey;s.castRemaining=castRemaining;s.castStartedAt=castStartedAt;s.castID=castID
    end
    local speed=Num(Call(GetUnitSpeed,"player"));if speed then s.moving=speed>0
    else
        local moving=Call(IsPlayerMoving)
        if type(moving)=="boolean" then s.moving=moving end
    end
    ns.ClockTick(now,s.casting)
    s.mana=Num(Call(UnitPower,"player",0));s.maxMana=Num(Call(UnitPowerMax,"player",0))
    local _,regen=Pair(GetManaRegen);s.regen=Num(regen)
    s.pet=Call(UnitExists,"pet")==true and Call(UnitIsDeadOrGhost,"pet")==false
    local gcd=Cooldown(61304)
    local gcdObject,gcdZero,gcdTime=Duration(61304,false)
    -- Supplement missing GCD flags only with consistent, readable native facts.
    if gcd.active==nil and gcd.enabled~=false then
        if gcdTime~=nil and (gcdZero==nil or gcdZero==(gcdTime==0)) then
            gcd.active=gcdTime>0
        elseif gcdTime==nil and gcdZero~=nil then
            gcd.active=not gcdZero
        end
    end
    gcd.remaining=gcdTime or Remaining(gcd,now)
    if gcd.active==false then estimatedGCD=nil end
    if gcd.active==true and not gcd.remaining and estimatedGCD and estimatedGCD>now then
        gcd.remaining=estimatedGCD-now;gcd.estimated=true
    end
    if gcd.active==nil and gcd.enabled~=false then
        -- The shared cooldown is not readable on this client: time it ourselves.
        local due,running=ns.ClockOtherDue(now),ns.ClockOtherRunning(now)
        if due or running then
            local flags={}
            for _,key in ipairs(ns.futureKeys) do
                if ns.known[key] then flags[key]=Cooldown(ns.known[key]).active end
            end
            if due then ns.ClockOtherJudge(now,flags)
            else for _,active in pairs(flags) do if active==false then ns.ClockOtherOver(now);break end end end
        end
        local left,started=ns.ClockGCD(now)
        gcd.clock=true;gcd.active=left>0;gcd.remaining=left>0 and left or nil;gcd.start=started
    end
    -- Whatever the game reports, a global cooldown the addon timed itself has a
    -- known start and end: use them for the sweep.
    if gcd.active==true and not gcd.remaining then
        local left,started=ns.ClockGCD(now)
        if left>0 then gcd.remaining=left;gcd.start=started end
    end
    s.gcdClock=gcd.clock
    s.gcdEstimated=gcd.estimated
    s.gcd=gcd.active==true;s.gcdKnown=gcd.active~=nil;s.gcdStart=gcd.start;s.gcdRemaining=gcd.remaining;s.gcdDuration=gcdObject
    local showBurst=ns.BurstVisible(db,s) and s.playerAlive and not s.scanBlocked
    for key,id in pairs(ns.known) do
        local toggle=ns.burstOption[key]
        if toggle and not (showBurst and db[toggle]) then
            s.spells[key]={id=id,burstReason="当前显示条件未满足"}
        else
            local sample=toggle and Cooldown(id) or nil
            local ready,remaining,oom,usable,burstReady,facts=Availability(key,id,gcd,now,sample)
            local burstReason
            if ns.burstOption[key] then burstReady,burstReason=BurstAvailability(key,id,gcd,now,usable,oom,sample) end
            local range,rangeReadable=SpellAPI("IsSpellInRange",id,"target")
            if rangeReadable and range==nil and (key=="sniper" or key=="aimed" or key=="arcane" or key=="mark") then
                local name=SpellAPI("GetSpellName",id)
                if type(name)=="string" then range=SpellAPI("IsSpellInRange",name,"target") end
            end
            if s.spec=="mm" and (key=="aimed" or key=="sniper") then
                facts.castMS=Num(Field(SpellAPI("GetSpellInfo",id),"castTime"))
                facts.instant=facts.castMS==0
            end
            -- Base cooldown ignores talented reductions. Do not sort MM by it.
            if s.spec=="mm" and facts.estimated and not gcd.clock then remaining=nil;facts.estimated=nil end
            s.spells[key]={id=id,ready=ready,remaining=remaining,oom=oom,range=range,usable=usable,burstReady=burstReady,burstReason=burstReason,
                queued=Call(IsCurrentSpell,id),cost=Cost(id),succeededAt=ns.successAt[key]}
            for k,v in pairs(facts or {}) do s.spells[key][k]=v end
            if key=="mark" and range==false and db.rangeAlert then
                local info=SpellAPI("GetSpellInfo",id)
                local min,max=Num(Field(info,"minRange")),Num(Field(info,"maxRange"))
                s.spells.mark.wideProbe=min==0 and max and max>=35
            end
            if key~="auto" and ready~=nil then s.readiness=true end
        end
    end
    s.melee=ProbeRange(s.spells,{"raptor","mongoose","strider"})
    s.ranged=ProbeRange(s.spells,{"arcane","auto"})
    -- Read the actual spell ranges, not the recommendation or its cooldown.
    local arc,sni=s.spells.arcane,s.spells.sniper
    if db.rangeAlert and s.target and s.spec=="mm" and arc and arc.range==false and sni and sni.range==true then
        local a,b=SpellAPI("GetSpellInfo",arc.id),SpellAPI("GetSpellInfo",sni.id)
        local amin,amax=Num(Field(a,"minRange")),Num(Field(a,"maxRange"))
        local bmin,bmax=Num(Field(b,"minRange")),Num(Field(b,"maxRange"))
        s.longShot=amin and amin>0 and bmin==amin and amax and amax>amin and bmax and bmax>amax or false
    end
    s.targets=ns.EffectiveTargets(s)
    if s.melee==true then ns.meleeSince=ns.meleeSince or now;s.meleeDwell=now-ns.meleeSince
    else ns.meleeSince=nil end
    s.sinceAuto=ns.lastAuto and now-ns.lastAuto
    s.markLead=db.markLead
    s.mark,s.markEstimated,s.markBackoff,s.markRemaining=AuraState("mark",now)
    local held=ns.markHeld
    if held and (held.expires<=now or (ns.markRestAt and held.at<=ns.markRestAt and now-ns.markRestAt>=MARK_REST)) then
        -- Only a Mark from the fight that ended; one cast since is for the next pull.
        ns.markHeld=nil;held=nil
    end
    s.markElsewhere=false
    if held and db.markOnce and s.mark~=true then
        local guid=Call(UnitGUID,"target")
        if type(guid)=="string" and held.guid then s.markElsewhere=guid~=held.guid
        else s.markElsewhere=held.generation~=ns.generation end
    end
    local stingActive,stingEstimated,unused,stingRemaining=AuraState("sting",now,observeSting)
    s.sting,s.stingEstimated,s.stingRemaining=stingActive,stingEstimated,stingRemaining
    s.markPending=ns.attempts.mark~=nil and now-ns.attempts.mark.at<2
    s.stingQuietReason=ns.StingQuietReason(now)
    return s
end
function ns.SpellName(key)
    local id=ns.known[key] or (ns.spells[key] and ns.spells[key][1])
    return (id and SpellAPI("GetSpellName",id)) or key or "等待"
end
function ns.SpellIcon(key)
    local id=ns.known[key] or (ns.spells[key] and ns.spells[key][1])
    return (id and SpellAPI("GetSpellTexture",id)) or 134400
end
function ns.DrawCooldown(frame,key)
    local id=key and ns.known[key]
    if id and C_Spell and C_Spell.GetSpellCooldownDuration and frame.SetCooldownFromDurationObject then
        local object=SpellAPI("GetSpellCooldownDuration",id,false)
        if object then
            local ok=pcall(frame.SetCooldownFromDurationObject,frame,object)
            if ok then return end
        end
    end
    frame:Clear()
end
-- Colour: a mask for the wait until the player can act. Grey: a countdown.
-- Returns whether anything was drawn.
function ns.DrawMainCooldown(frame,key,s,out,preview)
    local now=s.now or Now()
    local shown,nativeNumbers=false,false
    local function Timer(kind,start,duration)
        if frame.hcfTimerKind~=kind or not frame.hcfTimerStart or math.abs(frame.hcfTimerStart+frame.hcfTimerSpan-start-duration)>.05 then
            frame.hcfTimerKind=kind;frame.hcfTimerStart=start;frame.hcfTimerSpan=duration
        end
        return pcall(frame.SetCooldown,frame,frame.hcfTimerStart,frame.hcfTimerSpan)
    end
    local function Native(object)
        frame.hcfTimerKind=nil
        return object~=nil and frame.SetCooldownFromDurationObject~=nil
            and pcall(frame.SetCooldownFromDurationObject,frame,object)
    end
    local p=s.spells and s.spells[key]
    if preview then shown=Timer("preview",now,2)
    elseif out.grey then
        if type(out.remaining)=="number" and out.remaining>0 then shown=Timer("grey:"..key,now,out.remaining)
        else
            shown=Native(p and p.ownDuration) or Native(SpellAPI("GetSpellCooldownDuration",ns.known[key],false))
            nativeNumbers=shown
        end
    elseif out.mask=="cast" and out.maskStart and out.maskDuration and out.maskDuration>0 then
        shown=Timer("cast",out.maskStart,out.maskDuration)
    elseif out.mask=="gcd" then
        -- The addon's own timing first: it is what decided the icon.
        if out.maskStart and out.maskDuration and out.maskDuration>0 then shown=Timer("gcd",out.maskStart,out.maskDuration)
        elseif frame.hcfTimerKind=="gcd" and frame.hcfTimerStart and frame.hcfTimerStart+frame.hcfTimerSpan>now then
            shown=true -- a sweep already running is left alone when one refresh lacks the timing
        else shown=Native(s.gcdDuration) end
    elseif out.mask=="own" and out.maskStart and out.maskDuration and out.maskDuration>0 then
        shown=Timer("own:"..key,out.maskStart,out.maskDuration)
    elseif out.mask=="spell" then
        shown=Native(SpellAPI("GetSpellCooldownDuration",ns.known[key],false))
    else frame.hcfTimerKind=nil end
    if not shown then frame:Clear() end
    frame:SetHideCountdownNumbers(not (nativeNumbers and ns.db.previewNumbers and not (ns.db.cueLabels and ns.db.mainSize<44)))
    return shown
end
function ns.SavePosition(x,y)
    ns.db.x=x;ns.db.y=y
end
function ns.LayoutLockedByCombat() return ns.enteringCombat==true or Call(InCombatLockdown)~=false end
local function Say(text) print("|cff75c9ffHunterCue:|r "..text) end
function ns.HawkStatus()
    if not ns.HawkTracker then Say("请完全退出并重启游戏，加载新版雄鹰模块。");return end
    local t=ns.hawkState;if not t then return end
    Say("雄鹰阶段："..(t.phase==nil and "未知，等待实际施放或消失确认" or t.phase==2 and "下一发奥术" or "下一发雄鹰").." / "..t.reason)
    for i,h in ipairs(t.records) do Say("鹰 "..i.."："..h.source.." / "..string.format("%.1f",math.max(0,h.expires-Now())).." 秒 / 槽 "..(h.slot or "未知")) end
end
local function Yes(v)
    if v==nil then return "未知" end
    return v and "是" or "否"
end
local function Clocks(s)
    return "公共冷却 "..(s.gcdKnown and (s.gcd and "进行中" or "已结束") or "未知")
        .." / 施法中 "..Yes(s.casting).." / 移动 "..Yes(s.moving)
end
local function ShotText(s,key)
    local p=s.spells[key]
    if not p then return ns.SpellName(key).." 未学或未识别" end
    local cd=p.combinedActive==nil and "未知" or p.combinedActive and "进行中" or "已结束"
    return ns.SpellName(key).." / 射程内 "..Yes(p.range).." / 可用 "..Yes(p.usable).." / 蓝量不足 "..Yes(p.oom)
        .." / 自身冷却结束 "..Yes(p.ownClear)..(type(p.remaining)=="number" and string.format("（剩 %.1f 秒）",p.remaining) or "")
        .." / 含公共冷却 "..cd..(p.instant~=nil and (" / 瞬发 "..Yes(p.instant)) or "")
end
function ns.Command(message)
    if not ns.db then Say("需要 Forever 客户端上的猎人角色。");return end
    local cmd,arg=message:lower():match("^%s*(%S*)%s*(.-)%s*$")
    if cmd=="" or cmd=="config" or cmd=="options" then
        if ns.LayoutLockedByCombat() then Say("请脱战后打开设置。");return end
        if ns.OpenOptions then ns.OpenOptions() end;return
    elseif cmd=="toggle" then HunterCueForever_ToggleSingle();return
    elseif cmd=="buffs" then ns.CheckPrep(true);return
    elseif cmd=="probe" then
        if ns.ProbeReport then for _,line in ipairs(ns.ProbeReport()) do Say(line) end end
        return
    elseif cmd=="mode" or cmd=="weave" or cmd=="traps" or cmd=="stable" or cmd=="sample" then
        Say("该选项已在 2.0 移除。");return
    elseif cmd=="spec" and ns.specNames[arg] then ns.db.spec=arg;ns.ResetTracking()
    elseif cmd=="targets" and arg=="next" then ns.db.targets=({[0]=1,[1]=3,[3]=6,[6]=0})[ns.db.targets];ns.ResetTargets()
    elseif cmd=="targets" and arg=="auto" then ns.db.targets=0;ns.ResetTargets()
    elseif cmd=="targets" and (arg=="1" or arg=="3" or arg=="6") then ns.db.targets=tonumber(arg);ns.ResetTargets()
    elseif cmd=="burst" and (arg=="on" or arg=="off") then
        if ns.db.joint and ns.LayoutLockedByCombat() then Say("统一布局请在脱战后调整爆发栏");return end
        ns.db.cooldowns=arg=="on"
    elseif cmd=="volley" and (arg=="on" or arg=="off") then ns.db.aoeVolley=arg=="on"
    elseif cmd=="show" then ns.db.enabled=true
    elseif cmd=="hide" then ns.db.enabled=false
    elseif cmd=="lock" then
        if ns.LayoutLockedByCombat() then Say("请脱战后调整布局。");return end
        ns.db.locked=not ns.db.locked
    elseif cmd=="reset" then
        if ns.LayoutLockedByCombat() then Say("请脱战后重置。");return end
        ns.OpenOptions();ns.resetArmed=true;ns.RefreshOptions();return
    elseif cmd=="scale" then
        Say("请用 /hcf 设置里的主图标/爆发图标大小，现已独立调整。");return
    elseif cmd=="pos" then
        local x,y=arg:match("^([+-]?%d+)%s+([+-]?%d+)$")
        if not ns.LayoutLockedByCombat() and x and y and math.abs(tonumber(x))<=4000 and math.abs(tonumber(y))<=4000 then ns.SavePosition(tonumber(x),tonumber(y)) end
    elseif cmd=="hawks" then ns.ReadHawkSlots(nil,true);ns.HawkStatus();return
    elseif cmd=="status" then
        local s=ns.Snapshot();local count=0;for _ in pairs(ns.known) do count=count+1 end
        Say(ns.version.." / "..(ns.specNames[s.spec] or "通用").." / 已学技能组 "..count)
        Say(ns.TargetStatusText())
        Say(Clocks(s))
        if not s.target then Say(s.targetReason.."，当前射程无法判断") end
        if ns.ManaStatus then Say("团本补蓝 "..ns.ManaStatus()) end
        local mark=ns.MarkCue(s)
        Say("印记 "..(mark=="missing" and "缺失" or mark=="soon" and "将到期" or "无提醒")
            ..(s.mark==nil and " / 减益与目标身份均不可读" or s.markEstimated and " / 按施放与读取记录" or " / 按目标减益"))
        if s.target then
            for _,key in ipairs(ns.RotationOrder(s)) do Say(ShotText(s,key)) end
        end
        Say("毒蛇补放提醒："..(s.stingQuietReason or "按原有目标条件判断"))
        Say("强化追踪："..(not ns.db.trackingReminder and "提醒已关闭" or not s.target and "没有有效目标"
            or s.nativeTrackingIcons and "目标类型受限，已交给原生控件显示"
            or s.trackingIcon and ("请开启 "..(SpellAPI("GetSpellName",trackingCache.spell) or "对应追踪"))
            or not trackingCache.talented and "天赋未确认" or "当前无需提醒或追踪信息不可读")
            ..(ns.db.joint and " / 位于主图标上方" or " / 位于主图标"..(ns.db.trackingSide=="left" and "左侧" or "右侧").."（屏幕边缘可换侧）"))
        if s.target then
            local memo={};for k,v in pairs(ns.RotationState()) do memo[k]=v end
            if memo.pin then local pin={};for k,v in pairs(memo.pin) do pin[k]=v end;memo.pin=pin end
            memo.usable={};for k,v in pairs(ns.RotationState().usable or {}) do memo.usable[k]=v end
            local nextAction=ns.Rotate(s,memo)
            Say("下一技能："..(nextAction.key and ns.SpellName(nextAction.key) or nextAction.text or "无")
                ..(nextAction.key and (nextAction.grey and " / 灰色" or " / 彩色") or "")
                ..(nextAction.remaining and string.format(" / 还需 %.1f 秒",nextAction.remaining) or "")
                ..(nextAction.mask and " / 遮罩 "..nextAction.mask or ""))
        end
        ns.HawkStatus()
        if ns.scanDegraded then Say("技能扫描部分受限：仅使用确认已学技能；可手动选择专精。") end
        Say("蓝量:"..(s.mana and "可读" or "受限").." 回蓝:"..(s.regen and "可读" or "受限")
            .." 技能状态:"..(s.readiness and "可读" or "不可读").." 射程:"..(s.ranged==nil and "未知" or "可读")
            .." 钉刺:"..(s.sting==nil and "未知" or s.stingEstimated and "估算" or "可读"))
        for _,key in ipairs(ns.burstOrder) do
            local p=s.spells[key]
            if p then Say(ns.SpellName(key).."："..(p.burstReason or "未知")
                ..(key=="wrath" and not s.pet and " / 无存活宠物" or "")) end
        end
        if #ns.missingEvents>0 then Say("未注册事件："..table.concat(ns.missingEvents,", ")) end
        if ns.lastError then Say("最近一次状态/界面更新失败；请 /reload 后再次检查。");end
        return
    else
        Say("/hcf 打开设置；/hcf spec auto|bm|mm|sv · targets auto|1|3|6|next · volley on|off · burst on|off")
        Say("/hcf toggle 切换单体锁定 · /hcf buffs 检查团本增益")
        Say("/hcf show|hide|lock|reset|status|probe · pos x y · /hcf help 查看命令")
        return
    end
    if cmd=="targets" then ns.singleLock=nil;ns.ClearRotation();ns.Snapshot();Say(ns.TargetStatusText()) end
    if ns.ApplyUI then ns.ApplyUI() end
    if ns.RefreshOptions then ns.RefreshOptions() end
end
local events=CreateFrame("Frame")
ns.events=events
ns.missingEvents={}
local function Register(method,event,...)
    local ok=pcall(method,events,event,...)
    if not ok then ns.missingEvents[#ns.missingEvents+1]=event end
end
for _,event in ipairs({"PLAYER_LOGIN","PLAYER_ENTERING_WORLD","PLAYER_TARGET_CHANGED","PLAYER_DEAD",
    "SPELLS_CHANGED","PLAYER_TALENT_UPDATE","CHARACTER_POINTS_CHANGED","PLAYER_REGEN_ENABLED","PLAYER_REGEN_DISABLED",
    "UI_SCALE_CHANGED","DISPLAY_SIZE_CHANGED","SPELL_UPDATE_COOLDOWN","PLAYER_TOTEM_UPDATE","PLAYER_LOGOUT","ACTIVE_TALENT_GROUP_CHANGED",
    "GROUP_ROSTER_UPDATE","UNIT_PET","MINIMAP_UPDATE_TRACKING","TRAIT_CONFIG_UPDATED","TRAIT_CONFIG_LIST_UPDATED"}) do Register(events.RegisterEvent,event) end
for _,event in ipairs({"UNIT_SPELLCAST_START","UNIT_SPELLCAST_STOP","UNIT_SPELLCAST_INTERRUPTED","UNIT_SPELLCAST_FAILED","UNIT_SPELLCAST_FAILED_QUIET"}) do
    Register(events.RegisterUnitEvent,event,"player")
end
Register(events.RegisterUnitEvent,"UNIT_SPELLCAST_SENT","player")
Register(events.RegisterUnitEvent,"UNIT_SPELLCAST_SUCCEEDED","player")
local function Event(_,event,...)
    -- Event name is also sanitized before use, just like event payloads.
    event=ns.Clean(event);if not event then return end
    if event=="PLAYER_LOGIN" then
        local _,class=Pair(UnitClass,"player")
        local ok,_,_,_,interface=pcall(GetBuildInfo)
        interface=ns.Clean(interface)
        if not ok or class~="HUNTER" or type(interface)~="number" or interface<16000 or interface>=20000 then return end
        local saved=HunterCueForeverDB
        ns.db=ns.Settings(saved)
        if type(saved)~="table" or next(saved)==nil or saved.applyJoint260==true then ns.SelectJoint(ns.db,true) end
        HunterCueForeverDB=ns.db
        ns.ResetHawks(nil)
        if ns.HawkTracker then ns.hawkState=ns.HawkTracker.Restore(HunterCueHawkState,Now(),Num(Call(GetServerTime))) or ns.hawkState end
        ns.hawks=ns.hawkState and ns.hawkState.records or {};ns.ScanSpells();ns.ReadHawkSlots(nil,true)
        if ns.CreateUI then ns.CreateUI() end
        if ns.InitSting then ns.InitSting() end
        if ns.InitPrep then pcall(ns.InitPrep) end
        if ns.InitTrueshot then pcall(ns.InitTrueshot) end
        if ns.InitHawkBars then pcall(ns.InitHawkBars) end
        if ns.InitSwingBar then pcall(ns.InitSwingBar) end
        if ns.InitOptions then ns.InitOptions() end
        return
    end
    if not ns.db then return end
    if event=="PLAYER_TARGET_CHANGED" or event=="UNIT_SPELLCAST_SUCCEEDED" or event=="UNIT_SPELLCAST_START"
        or event=="UNIT_SPELLCAST_STOP" or event=="UNIT_SPELLCAST_INTERRUPTED" then ns.refreshShot=true end
    if event=="PLAYER_DEAD" or event=="PLAYER_ENTERING_WORLD" or event=="ACTIVE_TALENT_GROUP_CHANGED" then
        estimatedEnds={};estimatedGCD=nil;ns.ClockReset()
    end
    if event=="UNIT_SPELLCAST_FAILED" or event=="UNIT_SPELLCAST_FAILED_QUIET" then
        local _,guid,id=...
        guid=ns.Clean(guid);id=ns.Clean(id);local key=type(id)=="number" and ns.byID[id] or nil
        if key then
            if ns.ClockProvisional(key) then ns.ClockFailed(key,Now(),guid);FenceProvisional(key) end
            ns.refreshShot=true
        end
    end
    if event=="UNIT_SPELLCAST_START" or event=="UNIT_SPELLCAST_INTERRUPTED" then
        local _,guid,id=...
        guid=ns.Clean(guid);id=ns.Clean(id);local key=type(id)=="number" and ns.byID[id] or nil
        local at=Now()
        if event=="UNIT_SPELLCAST_START" then
            if key and key~="auto" and not ns.burstOption[key] then ns.ClockStart(key,at) end
        else
            if key and ns.ClockProvisional(key) then ns.ClockFailed(key,at,guid);FenceProvisional(key)
            else ns.ClockInterrupt(key,at) end
        end
        if ns.TraceEvent then pcall(ns.TraceEvent,event=="UNIT_SPELLCAST_START" and "start" or "fail",key or "other",at) end
    end
    if trackingTalentEvents[event] then clockConfigAt=nil end
    if trackingTalentEvents[event] or event=="PLAYER_TARGET_CHANGED" or event=="MINIMAP_UPDATE_TRACKING" then
        ns.InvalidateTracking(trackingTalentEvents[event])
    end
    if event=="GROUP_ROSTER_UPDATE" or event=="UNIT_PET" then ns.ResetTargets(false);return end
    if event=="PLAYER_TARGET_CHANGED" then
        ns.ResetTargets(false)
    elseif event=="PLAYER_DEAD" or event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_REGEN_ENABLED" or event=="PLAYER_REGEN_DISABLED" then ns.ResetTargets() end
    if event=="PLAYER_REGEN_ENABLED" or event=="PLAYER_ENTERING_WORLD" then ns.enteringCombat=nil end
    -- The fight is over: the next pull gets its own Mark reminder. Field
    -- 2026-12-15: Feign Death drops combat for a second or two in the middle of
    -- a fight, so leaving combat only counts once it has lasted MARK_REST seconds.
    if event=="PLAYER_ENTERING_WORLD" or event=="PLAYER_DEAD" then ns.markHeld=nil;ns.markRestAt=nil
    elseif event=="PLAYER_REGEN_ENABLED" then ns.markRestAt=Now()
    elseif event=="PLAYER_REGEN_DISABLED" then ns.markRestAt=nil end
    if event=="PLAYER_REGEN_ENABLED" or event=="PLAYER_REGEN_DISABLED" then ns.layoutRefreshPending=true end
    if event=="PLAYER_REGEN_DISABLED" then
        ns.enteringCombat=true -- Lockdown can still be false inside this event callback.
        ns.ResolvePendingScan()
        if ns.EndPreview then ns.EndPreview() end
        if ns.RefreshOptions then ns.RefreshOptions() end
    elseif event=="UI_SCALE_CHANGED" or event=="DISPLAY_SIZE_CHANGED" then
        if ns.ApplyUI then ns.ApplyUI() end
        if ns.RefreshOptions then ns.RefreshOptions() end
    elseif event=="UNIT_SPELLCAST_SENT" then ns.Sent(...)
    elseif event=="UNIT_SPELLCAST_SUCCEEDED" then ns.Succeeded(...)
    elseif event=="SPELL_UPDATE_COOLDOWN" then ns.CooldownEvent();ns.refreshCooldown=true
    elseif event=="PLAYER_TARGET_CHANGED" then ns.TargetChanged()
    elseif event=="PLAYER_LOGOUT" then
        ns.SaveHawks()
    elseif event=="PLAYER_TOTEM_UPDATE" then local slot=...;ns.ReadHawkSlots(slot,true)
    elseif event=="PLAYER_DEAD" then ns.ResetTracking(true);ns.SaveHawks()
    elseif event=="PLAYER_ENTERING_WORLD" then
        ns.markSeen={}
        local initial,reloading=...;initial=ns.Clean(initial);reloading=ns.Clean(reloading)
        if initial==true and reloading~=true then ns.ResetHawks(0) end
        ns.ResetTracking();ns.ScanSpells();ns.ReadHawkSlots(nil,true)
    elseif event=="ACTIVE_TALENT_GROUP_CHANGED" or event=="PLAYER_TALENT_UPDATE" then ns.ScanSpells(true)
    elseif event=="SPELLS_CHANGED" or event=="PLAYER_TALENT_UPDATE" or event=="CHARACTER_POINTS_CHANGED"
        or (event=="PLAYER_REGEN_ENABLED" and ns.scanPending) then ns.ScanSpells() end
    if event=="PLAYER_REGEN_ENABLED" and ns.db.joint and ns.ApplyUI then ns.ApplyUI() end
    if event=="PLAYER_REGEN_ENABLED" and ns.RefreshOptions then ns.RefreshOptions() end
end
events:SetScript("OnEvent",function(...)
    local ok=pcall(Event,...)
    if not ok then ns.lastError=true end -- no secret-bearing error string is persisted/printed.
end)
local elapsedTotal,nextShotCheck=0,nil
events:SetScript("OnUpdate",function(_,elapsed)
    if not ns.db then return end
    elapsedTotal=elapsedTotal+elapsed
    if elapsedTotal<(ns.refreshCooldown and .05 or .1) and not ns.refreshShot and (not nextShotCheck or Now()<nextShotCheck) then return end
    elapsedTotal=0;ns.refreshShot=nil;ns.refreshCooldown=nil;nextShotCheck=nil
    local ok=pcall(function()
        local locked=ns.LayoutLockedByCombat()
        if ns.layoutRefreshPending or locked~=ns.lastLayoutLock then
            ns.layoutRefreshPending=nil;ns.lastLayoutLock=locked;if ns.RefreshOptions then ns.RefreshOptions() end
        end
        if ns.nextScan and Now()>=ns.nextScan and not locked then ns.ScanSpells() end
        local s=ns.Snapshot(true);local out=ns.Rotate(s)
        -- Turn grey into colour on time instead of at the next 0.1 s tick.
        if out.grey and out.remaining and out.remaining>0 then nextShotCheck=s.now+out.remaining end
        ns.UpdateUI(s,out)
        if ns.ProbeTick then pcall(ns.ProbeTick,s) end
        if ns.TraceIcon then pcall(ns.TraceIcon,s,out) end
    end)
    if not ok then ns.ClearRotation();ns.lastError=true;if ns.ShowError then ns.ShowError() end end
end)
SLASH_HUNTERCUEFOREVER1="/hcf"
SlashCmdList.HUNTERCUEFOREVER=ns.Command
