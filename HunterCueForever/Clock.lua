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
function ns.ClockSent(key,now) c.fuzzyUntil=math.max(c.fuzzyUntil,now+1) end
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
    if not left and previous and configured and (c.ends[key] or 0)>now then
        local gap=now-previous
        if gap<(c.learned[key] or configured) and gap>=configured-2 then c.learned[key]=gap end
    end
    c.ends[key]=left and left>0 and now+left or nil
end
