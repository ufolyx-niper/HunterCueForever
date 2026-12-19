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
ns.ReadAPI={Call=Call,Pair=Pair,Field=Field,Num=Num,Now=Now,CastInfo=CastInfo,SpellAPI=SpellAPI}
