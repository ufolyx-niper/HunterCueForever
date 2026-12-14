-- SPDX-License-Identifier: MIT
-- The player's own clock. In combat this client protects every cooldown read,
-- so the rotation times cooldowns from the player's own casts instead.
-- Pure logic: fed by events, never calls the game.
local _,ns=...
local GCD=1.5
-- Seconds between a cast being accepted and its success event, for spells
-- that have no cast bar. Multi-Shot needs a short stand before it fires.
local LAG={multi=0.45}
-- Cooldown put on `member` by casting `key`. Field-measured for this client.
local BASE={arcane={arcane=6,hawk=6},hawk={hawk=6,arcane=6},aimed={aimed=6,multi=6},multi={multi=6,aimed=6}}
local c
function ns.ClockReset()
    local keep=c or {}
    c={gcdEnd=0,gcdStart=0,fuzzyUntil=0,ends={},starts={},last={},learned={},base=keep.base or {},arcaneCut=keep.arcaneCut}
    ns.clock=c
end
ns.ClockReset()
-- Talent or spec changed: forget what was observed under the old one.
function ns.ClockConfig(arcaneCut)
    if c.arcaneCut~=arcaneCut then c.arcaneCut=arcaneCut;c.learned={} end
end
function ns.ClockBase(key,seconds) c.base[key]=seconds end
local function Configured(key,member)
    local row=BASE[key]
    if row then
        local d=row[member]
        if d and key=="arcane" and member=="arcane" and c.arcaneCut then d=d-c.arcaneCut end
        return d
    end
    if key==member then return c.base[key] end
end
function ns.ClockDuration(key,member)
    local d=Configured(key,member)
    if d and key==member and c.learned[key] then return c.learned[key] end
    return d
end
function ns.ClockGCD(now)
    local left=c.gcdEnd-now
    if left>0 then return left,c.gcdStart end
    return 0
end
-- A request went out or the shared clock may still be settling: the game's
-- "on cooldown" flag cannot be told apart from the global cooldown yet.
-- The same holds for a moment around the predicted end of the spell's own
-- cooldown: the clock may be a few frames ahead of the game.
function ns.ClockFuzzy(now,key)
    local e=key and c.ends[key]
    return now<c.gcdEnd+0.3 or now<c.fuzzyUntil or (e~=nil and now>=e-0.05 and now<e+0.3)
end
local function Revert(now)
    local p=c.provisional;c.provisional=nil
    if not p then return end
    for member,previous in pairs(p.previous) do c.ends[member]=previous or nil end
    c.starts[p.key]=nil
    if c.gcdEnd>now then c.gcdEnd=now end
    c.fuzzyUntil=math.max(c.fuzzyUntil,now+0.3)
end
-- A request left for the server. A spell without a cast bar (Multi-Shot)
-- counts as pressed from here: its global cooldown and cooldown start now,
-- provisionally, and are taken back if no success follows.
-- Returns true when the press was taken provisionally.
function ns.ClockSent(key,now,members)
    c.fuzzyUntil=math.max(c.fuzzyUntil,now+1)
    if not LAG[key] or c.provisional then return false end
    local previous={}
    for _,member in ipairs(members or {key}) do
        previous[member]=c.ends[member] or false
        local d=ns.ClockDuration(key,member)
        if d then c.ends[member]=now+LAG[key]+d end
    end
    c.provisional={key=key,at=now,previous=previous}
    c.starts[key]=now
    if now+GCD>c.gcdEnd then c.gcdEnd=now+GCD;c.gcdStart=now end
    return true
end
function ns.ClockProvisional(key) return c.provisional~=nil and c.provisional.key==key end
function ns.ClockFailed(key,now)
    if c.provisional and (not key or c.provisional.key==key) then Revert(now) end
end
-- Called every refresh. Takes back a provisional press that never fired, and
-- a cast bar that vanished without a success.
function ns.ClockTick(now,casting)
    if c.provisional and now-c.provisional.at>1 then Revert(now) end
    local pending=false
    for key in pairs(c.starts) do if not (c.provisional and c.provisional.key==key) then pending=true end end
    if pending and not casting then
        c.barGone=c.barGone or now
        if now-c.barGone>0.3 then
            local owned=false
            for key,at in pairs(c.starts) do
                if not (c.provisional and c.provisional.key==key) then
                    if at==c.gcdStart then owned=true end
                    c.starts[key]=nil
                end
            end
            -- Only the global cooldown that this vanished cast started is refunded.
            if owned and c.gcdEnd>now then c.gcdEnd=now end
            c.barGone=nil
        end
    else c.barGone=nil end
end
function ns.ClockStart(key,now)
    c.starts[key]=now
    if now+GCD>c.gcdEnd then c.gcdEnd=now+GCD;c.gcdStart=now end
end
function ns.ClockInterrupt(key,now)
    if key then c.starts[key]=nil end
    if c.gcdEnd>now then c.gcdEnd=now end
    c.fuzzyUntil=math.max(c.fuzzyUntil,now+0.3)
end
function ns.ClockCast(key,now,members)
    local started=c.starts[key];c.starts[key]=nil
    if c.provisional and c.provisional.key==key then c.provisional=nil end
    if not (started and now-started<=6) then started=now-(LAG[key] or 0) end
    if started+GCD>c.gcdEnd then c.gcdEnd=started+GCD;c.gcdStart=started end
    -- Seen only from above: a real cooldown is never longer than the gap
    -- between two casts. Bounded by the configured value, never chained.
    local previous,configured=c.last[key],Configured(key,key)
    if previous and configured then
        local gap=now-previous
        if gap<(c.learned[key] or configured) and gap>=configured-2 then c.learned[key]=gap end
    end
    c.last[key]=now
    for _,member in ipairs(members or {key}) do
        local d=ns.ClockDuration(key,member)
        if d then c.ends[member]=now+d;c.unknown=c.unknown or {};c.unknown[member]=nil
        else c.unknown=c.unknown or {};c.unknown[member]=now end
    end
end
-- Seconds left, and whether the answer is known at all.
function ns.ClockLeft(key,now)
    local cast=c.unknown and c.unknown[key]
    if cast then
        if now-cast<60 then return nil,false end
        c.unknown[key]=nil
    end
    local e=c.ends[key]
    if e and e>now then return e-now,true end
    return 0,true
end
-- A readable fact overrides the clock.
function ns.ClockCorrect(key,now,left)
    if c.unknown then c.unknown[key]=nil end
    -- Read as finished while the clock still counts: the real cooldown is
    -- shorter than configured. Same bounded correction as in ClockCast.
    local previous,configured=c.last[key],Configured(key,key)
    -- Right after a cast the game may still report the old "finished".
    if not left and previous and now-previous<0.5 then return end
    if not left and previous and configured and (c.ends[key] or 0)>now then
        local gap=now-previous
        if gap<(c.learned[key] or configured) and gap>=configured-2 then c.learned[key]=gap end
    end
    c.ends[key]=left and left>0 and now+left or nil
end
