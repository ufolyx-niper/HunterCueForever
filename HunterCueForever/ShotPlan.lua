-- SPDX-License-Identifier: MIT
-- Pure three-shot search. All times in seconds from the next free action.
local _,ns=...
local keys={"arcane","aimed","sniper"}
local max,min,abs=math.max,math.min,math.abs
local INF,EPS=1e6,1e-6

-- Every branch starts the chosen spell at its earliest legal time, including
-- deliberate waits. Compare all first and second choices. Prune later
-- idle gaps, then use the earliest-ready tail after six decisions.
-- No per-node tables. Discard an incomplete search at the hard work limit.
function ns.ScoreShots(m)
    local endAt=min(m.life or 60,60)
    local fade=m.life and min(endAt,m.life*.8) or 30
    local ready={m.ready[1],m.ready[2],m.ready[3]}
    local score,steps={},0
    local function Weight(impact)
        if impact>=endAt then return 0 end
        if impact<=fade then return 1 end
        return (endAt-impact)/(endAt-fade)
    end
    local function Cast(i,at,depth)
        if i==1 or (depth==1 and m.instant[i]) then return 0 end
        local duration=m.cast[i]
        if at>=m.hasteEnd then return m.normal[i] end
        return duration
    end
    local function Search(t,mana,sting,depth)
        if t>=endAt or depth>40 then return 0 end
        -- The separate monitor owns Sting. Only a confirmed existing DoT
        -- schedules maintenance. No hypothetical cast advances the live state.
        local dot=0
        if depth>1 and sting then
            local refresh=max(t,sting)
            if sting<=max(t,min(ready[1],ready[2],ready[3])) and refresh+3+m.stingFlight<endAt
                and mana+(refresh-t)*m.regen>=m.stingCost then
                for tick=1,5 do dot=dot+.5*Weight(refresh+m.stingFlight+3*tick) end
                mana=mana-m.stingCost+(refresh-t+1.5)*m.regen
                sting=refresh+15
                t=refresh+1.5
            end
        end
        local first,last=1,3
        if depth>6 then
            local earliest=INF
            for i=1,3 do
                local at=max(t,ready[i])
                if at<earliest and mana+(at-t)*m.regen>=m.cost[i]
                    and at+Cast(i,at,depth)+m.flight[i]<endAt then
                    earliest=at;first=i;last=i
                end
            end
            if earliest==INF then return dot end
        end
        local best=0
        -- Later turns only: skip an idle interval if a whole other action
        -- fits in it. This is a speed heuristic, not a dominance proof.
        local available=INF
        if depth>2 and depth<=6 then
            for j=1,3 do
                local e=max(t,ready[j])
                if e<endAt and mana+(e-t)*m.regen>=m.cost[j] then
                    available=min(available,e+max(1.5,Cast(j,e,depth)))
                end
            end
        end
        for i=first,last do
            if steps>=10000 then return 0 end
            steps=steps+1
            local at=max(t,ready[i])
            if at<available and at<endAt and (depth~=1 or m.first[i]) and mana+(at-t)*m.regen>=m.cost[i] then
                local duration=Cast(i,at,depth)
                local finish=at+duration
                local reward=m.value[i]*Weight(finish+m.flight[i])
                if reward>0 then
                    local old=ready[i]
                    ready[i]=finish+m.cd[i]
                    local nextTime=at+max(1.5,duration)
                    local left=mana+(nextTime-t)*m.regen-m.cost[i]
                    local total=reward+Search(nextTime,left,sting,depth+1)
                    ready[i]=old
                    if depth==1 then score[i]=total end
                    if total>best then best=total end
                end
            end
        end
        return best+dot
    end
    Search(0,m.mana,m.sting,1)
    if steps>=10000 then return nil,steps end
    return score,steps
end

local function Best(m,scores)
    local best
    for i=1,3 do
        if scores[i] then
            local earlier=best and m.ready[i]<m.ready[best]-EPS
            if not best or scores[i]>scores[best]+EPS or
                (abs(scores[i]-scores[best])<=EPS and earlier) then best=i end
        end
    end
    return best
end
local function Same(a,b)
    if not a or a.context~=b.context or a.mana~=b.mana or a.regen~=b.regen
        or a.cd[1]~=b.cd[1] or a.stingCost~=b.stingCost or a.estimated~=b.estimated then return false end
    local function Changed(x,y)
        if not x or not y then return x~=y end
        return abs((a.base+x)-(b.base+y))>.05
    end
    if not a.waiting and abs(a.base-b.base)>.05 then return false end
    if (b.life or b.buff or b.sting) and abs(a.base-b.base)>.05 then return false end
    if Changed(a.sting,b.sting) or Changed(a.life,b.life) or Changed(a.buff,b.buff) then return false end
    for i=1,3 do
        if a.first[i]~=b.first[i] or a.instant[i]~=b.instant[i] or a.cost[i]~=b.cost[i]
            or abs(a.cast[i]-b.cast[i])>.005 or a.normal[i]~=b.normal[i] or a.value[i]~=b.value[i] then return false end
        local x,y=a.ready[i],b.ready[i]
        if (x==INF)~=(y==INF) then return false end
        if x~=INF and (x>0 or y>0) and Changed(x,y) then return false end
    end
    return true
end

function ns.PlanShots(s,f,delay,memo)
    local x=s.shotModel
    if not x or s.targets~=1 or s.gcdKnown~=true or (s.gcd and not s.gcdRemaining) then return end
    local base=s.now+delay
    local life=x.life and x.life-delay
    local buff=x.hasteUntil and max(0,x.hasteUntil-base)
    local m={base=base,life=life,buff=buff,hasteEnd=buff or INF,
        context=table.concat({s.generation or 0,s.actionSerial or 0,s.mode or "",tostring(s.moving),
            s.castKey or "",s.castStartedAt or 0,tostring(s.mmSniper),tostring(s.stingEnabled)},"/"),
        ready={},first={},instant={},cast=x.cast,normal=x.normal,cd={x.arcCD or 6,6,15},
        cost={},value=x.value,flight={.75,.75,.50},mana=f.mana or INF,regen=max(0,f.regen or 0),
        stingFlight=.75,stingCost=0}
    local sting=f.spells.sting
    if f.stingEnabled and f.sting and not f.stingEstimated and f.stingRemaining and sting and sting.range==true
        and sting.usable==true and not f.stingQuietReason then
        m.sting=f.stingRemaining;m.stingCost=sting.cost or 0
    end
    local count=0
    for i,key in ipairs(keys) do
        local p=f.spells[key];local live=s.spells[key]
        m.ready[i]=INF;m.cost[i]=p and p.cost or 0
        if p and live and live.range==true and (i~=3 or s.mmSniper~=false) and (i~=2 or s.mode~="conserve") then
            if s.castKey==key and s.casting and not live.oom and live.usable==true then
                m.ready[i]=max(0,s.castRemaining+m.cd[i]-delay)
            elseif p.syncing and live.usedAt and live.usable==true then
                m.ready[i]=max(0,live.usedAt+m.cd[i]-base)
            elseif not p.syncing and not p.blocked and p.usable==true and not p.oom then
                local t=p.ready and 0 or p.remaining
                local estimated=false
                if not t and live.ownActive and live.modelEnd and live.modelEnd>s.now then
                    t=max(0,live.modelEnd-base);estimated=true
                end
                if t and (t>0 or p.ready or estimated) then
                    m.ready[i]=t
                    if t+delay<=10 and ns.ChoiceValid(f,key,t>0 or estimated) then
                        m.first[i]=true;count=count+1
                        if estimated then m.estimated=true end
                    end
                end
            end
            m.instant[i]=p.instant==true
        end
    end
    if count==0 then return end
    local cache=memo.shots
    local scores,steps
    if cache and Same(cache.model,m) then scores=cache.scores;steps=cache.steps
    else
        scores,steps=ns.ScoreShots(m)
        if not scores then return end
        memo.shots={model=m,scores=scores,steps=steps}
    end
    local pick=Best(m,scores)
    local info=string.format("先奥 %.2f / 先瞄 %.2f / 先狙 %.2f",scores[1] or 0,scores[2] or 0,scores[3] or 0)
        ..(m.estimated and " / 含冷却估时" or "")..(life and " / 目标濒死估时" or "")
        ..(not f.mana and " / 法力未知" or "")
    if not pick then
        if life then return {reason="预计无法及时命中",move="",tooLate=true,comparison=info} end
        return
    end
    -- Instant actions remain actionable on the move. Do not ask the player
    -- to stop when a legal instant is already available.
    if s.moving~=false and pick~=1 and not m.instant[pick] then
        for i=1,3 do
            if scores[i] and m.ready[i]==0 and f.spells[keys[i]].ready and (i==1 or m.instant[i]) then pick=i;break end
        end
    end
    local key=keys[pick]
    if not cache or memo.shots~=cache then m.waiting=m.ready[pick]>0 end
    local p=f.spells[key]
    local wait=m.ready[pick]>0 or not p.ready
    return {key=key,wait=wait or nil,waitRemaining=wait and m.ready[pick] or nil,
        estimated=not p.ready and not p.remaining or nil,comparison=info,move="",
        reason=wait and "等待下一次出手" or "按后续射击收益选择"}
end
