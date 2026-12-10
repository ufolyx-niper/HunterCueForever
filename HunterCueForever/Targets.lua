-- SPDX-License-Identifier: MIT
-- Confirmed lower-bound categories, not an exact count of AoE hits.
local _,ns=...
local T={};ns.TargetEstimator=T
local thresholds={2,3,4,6}
function T.New() return {effective=1,since={}} end
function T.Category(count)
    for i=#thresholds,1,-1 do
        if count>=thresholds[i] then return thresholds[i] end
    end
    return 1
end
function T.CancelUpgrade(t)
    for _,n in ipairs(thresholds) do t.since[n]=nil end
    t.isolatedSince=nil
end
function T.Suspend(t,now)
    T.CancelUpgrade(t)
    if not t.last or now<t.last or now-t.last>1.001 then t.effective=1;t.last=nil end
    return 1
end
function T.Observe(t,now,count,isolated)
    if not t.last or now<t.last or now-t.last>1.001 then
        t.effective=1;T.CancelUpgrade(t)
    end
    t.last=now
    t.effective=math.min(t.effective,T.Category(count))
    for _,n in ipairs(thresholds) do
        if count>=n then
            t.since[n]=t.since[n] or now
            if now-t.since[n]>=1-.000001 then t.effective=math.max(t.effective,n) end
        else t.since[n]=nil end
    end
    if isolated and count==1 then t.isolatedSince=t.isolatedSince or now else t.isolatedSince=nil end
    return t.effective,t.isolatedSince~=nil and now-t.isolatedSince>=1-.000001
end
