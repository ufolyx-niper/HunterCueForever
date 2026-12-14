-- SPDX-License-Identifier: MIT
-- The main icon. One meaning: the spell to press at the next moment the
-- player can act. Pure policy over the adapter snapshot; no game reads here.
--
-- Colour  = press this next. A mask over it shows the wait until then.
-- Grey    = nothing comes off cooldown by then; this is the soonest one.
-- Hidden  = no valid target, talents being scanned, or a cast whose end is
--           not readable (channels).
--
-- Nothing but the shots themselves feeds this file: no mana budget, no burst,
-- Mark, Sting or consumable state.
local _,ns=...
local TOL,SYNC,IDLE,GREY_STICK,EPS=0.1,0.5,3,0.3,0.000001
local state
function ns.ClearRotation() state={usable={}} end
ns.ClearRotation()
function ns.RotationState() return state end

-- 1.x target-count thresholds. Volley only when the player enabled it.
local function GroupOrder(s)
    if (s.targets or 1)<2 then return nil end
    if s.aoeVolley~=true or s.targets==2 or (s.spec=="bm" and s.targets==3) then return {"multi"} end
    if s.targets>=6 and s.spec~="mm" and s.spec~="bm" then return {"volley","multi"} end
    return {"multi","volley"}
end
function ns.RotationOrder(s)
    local list=GroupOrder(s) or {}
    local function Add(...) for _,k in ipairs({...}) do list[#list+1]=k end end
    if s.spec=="bm" then
        if s.hawkPhase==2 then Add("arcane","hawk","aimed") else Add("hawk","arcane","aimed") end
    elseif s.spec=="mm" then
        Add("arcane","aimed")
        if s.mmSniper~=false then Add("sniper") end
    elseif s.spec=="sv" then Add("aimed","arcane")
    else Add("arcane","aimed") end
    return list
end
-- Two-Hawks-one-Arcane eligibility, unchanged from 1.x.
local function Cadence(s,k)
    if k=="hawk" then
        if s.spec~="bm" then return false end
        if s.hawkUnknown or s.hawkPhase==nil or (s.hawkPhase==2 and (s.spells.arcane or s.arcaneUnknown)) then return false end
    elseif k=="arcane" then
        if s.spec=="bm" then
            if s.hawkUnknown or (s.spells.hawk and s.hawkPhase~=2) then return false end
        elseif s.spec=="generic" and (s.spells.hawk or s.hawkUnknown) then return false end
    elseif k=="sniper" then
        if s.spec~="mm" or s.mmSniper==false then return false end
    end
    return true
end
-- nil when the spell cannot be offered at all. Otherwise its own cooldown
-- remainder (nil = running but unreadable) and whether it needs standing.
local function Facts(s,k,m)
    local p=s.spells[k]
    if not p or not Cadence(s,k) then return nil end
    if p.unavailable or type(p.usable)~="boolean" or p.oom~=false then return nil end
    if not ns.selfSpell[k] and p.range~=true and not (k=="volley" and p.range==nil and s.ranged==true) then return nil end
    if p.usable then m.usable[k]=s.now
    else
        -- Some clients report "not usable" for the length of a GCD or cast.
        -- Accept that only for a spell seen usable shortly before this busy
        -- stretch began (a Sniper Shot cast alone lasts four seconds).
        local seen=m.usable[k]
        if not (m.busySince and seen and seen<=s.now and m.busySince-seen<=3) then return nil end
    end
    local left,estimated
    if p.ownClear==true then left=0
    elseif type(p.remaining)=="number" and p.remaining>=0 then left=p.remaining;estimated=p.estimated==true or nil end
    return {left=left,estimated=estimated,stand=ns.castTime[k]==true and p.instant~=true}
end
local function Family(set,k)
    set[k]=true
    for _,member in ipairs(ns.family[k] or {}) do set[member]=true end
end
local function Hidden(text) return {text=text} end
-- The time until the player can act again, and what to draw for it.
local function Horizon(s)
    local T,mask,start,duration=0,nil,nil,nil
    if s.casting then
        if not s.castRemaining or not s.castStartedAt then return nil end
        T=s.castRemaining;mask="cast";start=s.castStartedAt;duration=s.now+s.castRemaining-s.castStartedAt
    end
    if s.gcd then
        local g=s.gcdRemaining
        if not g and s.lastActionAt then
            g=1.5-(s.now-s.lastActionAt)
            if g<=0 or g>1.5 then g=nil end
        end
        if (g or 0)>T or not mask then
            T=math.max(T,g or 0);mask="gcd";start=g and s.now or nil;duration=g
        end
    end
    return T,mask,start,duration
end
function ns.Rotate(s,memo)
    local m=memo or state
    m.usable=m.usable or {}
    if s.target~=true or s.scanBlocked then m.pin=nil;m.grey=nil;m.last=nil;return Hidden() end
    local now=s.now or 0
    local T,mask,maskStart,maskDuration=Horizon(s)
    if not T then m.pin=nil;m.grey=nil;m.last=nil;return Hidden("施法中") end
    -- Brief steps and jumps are not "moving".
    -- Unreadable movement counts as standing: hiding every cast-time shot on a guess would be worse.
    if s.moving==true then m.movingSince=m.movingSince or now else m.movingSince=nil end
    local moving=m.movingSince~=nil and now-m.movingSince>=0.25
    -- Settings and target changes drop the pin. So does any player action,
    -- except finishing the very cast the pin was announced for: what was
    -- shown during the cast stays when it lands.
    local base=table.concat({s.generation or 0,s.spec or "",tostring(s.mmSniper),tostring(s.aoeVolley),s.targetsManual or 0},"|")
    local act=(s.actionSerial or 0).."|"..(s.casting and tostring(s.castID or s.castStartedAt) or "")
    if m.base~=base then m.base=base;m.pin=nil end
    if m.act~=act then
        local pin=m.pin
        if pin and pin.castKey and not s.casting and s.actionSerial==pin.serial then
            -- The cast bar is gone and its success event has not arrived yet.
        elseif pin and pin.castKey and not s.casting and s.lastActionKey==pin.castKey and s.actionSerial==pin.serial+1 then pin.castKey=nil
        else m.pin=nil end
        m.act=act
    end
    if s.gcd or s.casting then m.busySince=m.busySince or now else m.busySince=nil end
    local order=ns.RotationOrder(s)
    local facts,casting,synced={},{},{}
    if s.casting and s.castKey then Family(casting,s.castKey) end
    local syncing=false
    -- A cast bar that just ended: its spell's cooldown may not have started
    -- in the client yet, so it is not offered again for a moment.
    -- A bar that vanished well before its end was interrupted: nothing was spent.
    if s.casting then m.castEnd=nil;m.wasCasting=s.castKey;m.castDue=now+s.castRemaining
    elseif m.wasCasting then
        if m.castDue and now>=m.castDue-0.3 then m.castEnd={key=m.wasCasting,at=now} end
        m.wasCasting=nil;m.castDue=nil
    end
    if m.castEnd then
        if now>=m.castEnd.at and now-m.castEnd.at<SYNC then Family(synced,m.castEnd.key);syncing=true else m.castEnd=nil end
    end
    for _,k in ipairs(order) do
        facts[k]=Facts(s,k,m) or false
        local p=s.spells[k]
        if p and (p.syncing or (p.succeededAt and now>=p.succeededAt and now-p.succeededAt<SYNC and p.ownClear~=false)) then
            Family(synced,k);syncing=true
        end
    end
    local held=m.pin and m.pin.key
    if held and facts[held]==nil then facts[held]=Facts(s,held,m) or false end
    local function Colour(k,ignoreMovement,pinned)
        local f=facts[k]
        if not f or casting[k] or synced[k] or f.estimated or not f.left then return false end
        if f.stand and moving and not ignoreMovement then return false end
        -- A pinned spell keeps the tolerance through the last instant of the wait.
        return f.left<=EPS or ((T>0 or pinned) and f.left<=T+TOL)
    end
    local function Output(k)
        local p=s.spells[k]
        local out={key=k,mask=mask,maskStart=maskStart,maskDuration=maskDuration}
        -- Free to act but the spell itself has a sliver left: its own sweep, or grey.
        if not mask and facts[k].left>EPS then
            out.mask="own";out.needMask=true;out.maskStart=now;out.maskDuration=facts[k].left;return out
        end
        if not mask and not (s.gcdKnown and not s.gcd) and p.combinedActive~=false then
            -- The shared clock is unreadable: colour only with a native mask.
            out.mask="spell";out.needMask=true
        end
        if mask=="gcd" and not maskDuration and not s.gcdDuration then out.mask="spell";out.needMask=true end
        return out
    end
    local function Pick(ignoreMovement)
        local pin=m.pin
        if pin and not ignoreMovement and Colour(pin.key,false,true) then
            if T<=0 then
                pin.idleSince=pin.idleSince or now
                if now-pin.idleSince<IDLE then return Output(pin.key) end
            else pin.idleSince=nil;return Output(pin.key) end
        end
        m.pin=nil
        for _,k in ipairs(order) do
            if Colour(k,ignoreMovement) then
                -- Moving with no instant at all: the shot to cast after stopping.
                -- It cannot be pressed now, so it is grey and is not held.
                if ignoreMovement then m.grey=nil;return {key=k,grey=true,stand=true} end
                m.pin={key=k,castKey=s.casting and s.castKey or nil,serial=s.actionSerial or 0};m.grey=nil
                return Output(k)
            end
        end
        -- Nothing is ready by then: the soonest one, grey.
        local best,bestLeft,unknown
        for _,k in ipairs(order) do
            local f=facts[k]
            if f and not casting[k] and not (f.stand and moving and not ignoreMovement) then
                if f.left and f.left>EPS then
                    if not bestLeft or f.left<bestLeft-0.000001 then best=k;bestLeft=f.left end
                elseif not f.left and not unknown then unknown=k end
            end
        end
        if best then
            local old=m.grey and facts[m.grey]
            if old and m.grey~=best and not casting[m.grey] and old.left and old.left>EPS
                and not (old.stand and moving and not ignoreMovement) and old.left<=bestLeft+GREY_STICK then
                best=m.grey;bestLeft=old.left
            end
            m.grey=best
            return {key=best,grey=true,remaining=bestLeft,estimated=facts[best].estimated}
        end
        if unknown then m.grey=unknown;return {key=unknown,grey=true} end
    end
    local out=Pick(false) or (moving and Pick(true)) or nil
    if out then m.last=out;return out end
    m.grey=nil
    -- Right after a cast the cooldown read may lag and nothing can be judged.
    -- Keep the same spell on screen, grey: it is not known to be castable.
    if syncing and m.last and m.last.key and facts[m.last.key] then return {key=m.last.key,grey=true} end
    m.last=nil
    if s.ranged==false then return Hidden("调距离") end
    for _,k in ipairs(order) do
        local p=s.spells[k]
        if p and p.oom==true and Cadence(s,k) then return Hidden("法力不足") end
    end
    return Hidden()
end
