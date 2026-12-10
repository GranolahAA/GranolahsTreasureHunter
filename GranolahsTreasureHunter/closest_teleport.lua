-- Granolah's Treasure Hunter - nearest teleport integration (v1.2.3)
-- Read-only portal data and native book search. Never activates a portal.
ADDON:ImportAPI(GTH_API_TYPE.WARP.id)
ADDON:ImportAPI(GTH_API_TYPE.BAG.id)
ADDON:ImportAPI(GTH_API_TYPE.CHAT.id)
ADDON:ImportAPI(GTH_API_TYPE.UNIT.id)

local M = {}
local function say(s)
    X2Chat:DispatchChatMessage(CMF_SYSTEM, "[Granolah's Treasure Hunter] "..tostring(s))
end
local function norm(s)
    return tostring(s or ''):lower():gsub('’', "'"):gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', '')
end
local function number(v)
    local n=tonumber(v)
    if n and n==n and n~=math.huge and n~=-math.huge then return n end
end
local function disabled(v)
    return v==true or v==1 or v=='1' or v=='true'
end
local function valid(r)
    return type(r)=='table' and type(r.name)=='string' and r.portal_type=='return'
        and not norm(r.name):find('[dungeon]',1,true) and number(r.zone_id)~=nil
        and number(r.x)~=nil and number(r.y)~=nil and (number(r.x)~=0 or number(r.y)~=0)
end
local function grid(n) return math.floor(n/1024+0.5)*1024 end
local function dist(x,y) return math.sqrt(x*x+y*y) end
local function getList()
    local ok, list = pcall(function() return X2Warp:GetReturnList('',1) end)
    if not ok or type(list)~='table' then return nil end
    local all={}
    for _,r in pairs(list) do if type(r)=='table' and type(r.name)=='string' then all[#all+1]=r end end
    return all
end

-- Coordinates are evidence from user screenshots, not guessed world positions.
-- Use approximate screenshot position only to recover the zone origin; actual ranking
-- uses exact native local position + origin. Zone 191, 141 and 139 independently verified.
local fixed = { [191]={x=15360,y=8192}, [141]={x=14336,y=6144}, [139]={x=18432,y=11264} }
local records = GTHPortalSamples or {}
local function key(name,zone) return norm(zone)..'|'..norm(name) end
local exact, prefixes = {}, {}
for _,r in ipairs(records) do
    local n=norm(r.name)
    if n:sub(-1)=='*' then prefixes[#prefixes+1]=r
    else exact[key(r.name,r.zone)]=r end
end
local function sampleFor(r)
    local s=exact[key(r.name,r.zone_name)]
    if s then return s end
    for _,p in ipairs(prefixes) do
        local prefix=norm(p.name):sub(1,-2)
        if norm(r.zone_name)==norm(p.zone) and norm(r.name):sub(1,#prefix)==prefix then return p end
    end
    -- The screenshot spellings may have one transcription discrepancy. Only allow
    -- explicitly known alternative names, not arbitrary fuzzy matches.
    if norm(r.name)=='redempton' then return exact[key('Redemption',r.zone_name)] end
    if norm(r.name)=='redemption' then return exact[key('Redempton',r.zone_name)] end
end
local function originKey(x,y) return tostring(x)..','..tostring(y) end
local function candidates(all)
    local zones, groups, origins, audit = {}, {}, {}, {eligible=0,covered=0,matched=0,unmatched={},rejected={},missing={},zones=0,calibrated=0}
    for id,o in pairs(fixed) do origins[id]=o end
    for _,r in ipairs(all) do
        if valid(r) then
            local id=number(r.zone_id)
            zones[id]=zones[id] or r
            if not disabled(r.is_disable) then audit.eligible=audit.eligible+1 end
            local s=sampleFor(r)
            if s then
                audit.matched=audit.matched+1
                local lx,ly=number(r.x),number(r.y)
                local ox,oy=grid(s.x-lx),grid(s.y-ly)
                local err=dist(s.x-lx-ox,s.y-ly-oy)
                if origins[id] then
                    local o=origins[id]
                    local residual=dist(s.x-lx-o.x,s.y-ly-o.y)
                    if residual>150 then audit.rejected[#audit.rejected+1]=r.name..' (shot '..s.shot..', verified-origin residual '..math.floor(residual+0.5)..'m)' end
                elseif err<=150 then
                    local g=groups[id] or {}; groups[id]=g
                    local k=originKey(ox,oy)
                    local v=g[k] or {x=ox,y=oy,count=0};g[k]=v
                    v.count=v.count+1
                else
                    audit.rejected[#audit.rejected+1]=r.name..' (shot '..s.shot..', residual '..math.floor(err+0.5)..'m)'
                end
            else
                audit.unmatched[#audit.unmatched+1]=r.name..' / '..tostring(r.zone_name)
            end
        end
    end
    for id,g in pairs(groups) do
        local best,total,num=nil,0,0
        for _,v in pairs(g) do
            total=total+v.count;num=num+1
            if not best or v.count>best.count then best=v end
        end
        -- A lone plausible screenshot is enough; conflicting estimates require a
        -- strict majority with at least two independent matching destinations.
        if best and (num==1 or (best.count>=2 and best.count>total/2)) then
            origins[id]={x=best.x,y=best.y}
            if num>1 then audit.rejected[#audit.rejected+1]='Zone '..id..' conflicting samples; majority used' end
        else audit.rejected[#audit.rejected+1]='Zone '..id..' conflicting samples; omitted' end
    end
    local result={}
    for id,r in pairs(zones) do
        audit.zones=audit.zones+1
        if origins[id] then audit.calibrated=audit.calibrated+1
        else
            local s=sampleFor(r)
            audit.missing[#audit.missing+1]=r.name..' / zone '..id..(s and (' / shot '..s.shot) or '')
        end
    end
    for _,r in ipairs(all) do
        if valid(r) and not disabled(r.is_disable) then
            local o=origins[number(r.zone_id)]
            if o then
                result[#result+1]={x=number(r.x)+o.x,y=number(r.y)+o.y,z=number(r.z),entry=r}
                audit.covered=audit.covered+1
            end
        end
    end
    table.sort(audit.missing);table.sort(audit.rejected);table.sort(audit.unmatched)
    return result,audit
end
local function emitAudit(a)
    say(string.format('Coverage: %d/%d usable destinations; %d/%d surface zones; %d screenshot matches.',a.covered,a.eligible,a.calibrated,a.zones,a.matched))
    for _,r in ipairs(a.missing) do say('UNCALIBRATED: '..r) end
    for _,r in ipairs(a.rejected) do say('CHECK: '..r) end
    for _,r in ipairs(a.unmatched) do say('NO SAMPLE: '..r) end
end
local auditShown=false
function M.Find(tx,ty,showAudit)
    if not number(tx) or not number(ty) then return nil,'Treasure coordinates unavailable.' end
    local all=getList()
    if not all or #all==0 then return nil,'Teleport Book list unavailable. Open your book once and retry.' end
    local locations,a=candidates(all)
    if showAudit and not auditShown then emitAudit(a);auditShown=true end
    local best,bestDist
    for _,p in ipairs(locations) do
        local d=dist(p.x-tx,p.y-ty)
        if not best or d<bestDist or (d==bestDist and p.entry.name<best.entry.name) then best,bestDist=p,d end
    end
    if not best then return nil,'No calibrated, usable surface teleport found.' end
    best.distance=bestDist;best.audit=a;best.all=all
    return best
end

-- Book detection and native search use the working residentboard/BSB method.
local bookTypes={4045,52808,52325,52805,52326,52806,52327,52807,54415,54619,52963,53299,53810,54115,54311,54390,54701,54702,54718,54849,54904,54905,55173,55174,55175}
local lookup={};for _,id in ipairs(bookTypes) do lookup[id]=true end
local bookType,bookKnown=4045,false
local ok,saved=pcall(function() return ADDON:LoadData('gthPortalItemType') end)
if ok and type(saved)=='table' and type(saved.itemType)=='number' and saved.itemType>0 then bookType=saved.itemType;bookKnown=true end
local function findBook()
    if bookKnown then return bookType end
    for bag=1,2 do for slot=1,150 do
        local found,info=pcall(function() return X2Bag:GetBagItemInfo(bag,slot) end)
        if found and type(info)=='table' and lookup[info.itemType] then bookType=info.itemType;bookKnown=true;return bookType end
    end end
    return bookType
end
local function selectionIndex(best)
    local q=norm(best.entry.name)
    local matching={}
    for _,r in ipairs(best.all) do
        if norm(r.name):find(q,1,true) or norm(r.zone_name):find(q,1,true) then matching[#matching+1]=r end
    end
    table.sort(matching,function(a,b)
        if a.name~=b.name then return a.name>b.name end
        return tostring(a.zone_name or '')>tostring(b.zone_name or '')
    end)
    for i,r in ipairs(matching) do if r==best.entry then return i end end
    return 1
end
function M.Open(tx,ty)
    local best,err=M.Find(tx,ty,true)
    if not best then say(err);return false end
    -- Read a fresh player position on every click. Never rely on the compass's
    -- cached distance; it can be stale when the player moves or changes maps.
    local positionOk,px,py=pcall(function()
        return X2Unit:GetUnitWorldPositionByTarget("player", false)
    end)
    px,py=number(px),number(py)
    if not positionOk or not px or not py or (px==0 and py==0) then
        say('Current position unavailable. No teleport recommended; retry when your position is available.')
        return false
    end
    local currentDistance=dist(px-tx,py-ty)
    if currentDistance<=best.distance then
        say(string.format('No teleport needed! You are %.1f m from the treasure; the nearest usable calibrated teleport is %.1f m away. Follow the compass.',currentDistance,best.distance))
        return false
    end
    local r=best.entry
    local index=selectionIndex(best)
    local itemType=findBook()
    say(string.format('Closest teleport: %s (%s) | %.1f m to treasure (you: %.1f m; saves %.1f m)%s',r.name,tostring(r.zone_name),best.distance,currentDistance,currentDistance-best.distance,best.audit.covered<best.audit.eligible and ' | partial coverage' or ''))
    local success,e=pcall(function() X2Warp:SearchAndShowReturnPortalList(r.name,1,itemType,index) end)
    if not success then say('Book search failed: '..tostring(e));return false end
    if not bookKnown then say('If the book did not open, open your own Teleport Book once and retry.') end
    return true
end

-- Publish the complete interface before optional UI setup. A failed watcher
-- must never prevent nearest-portal lookup or native book search.
GTHClosestTeleport = M
local watcherOk, watcherError = pcall(function()
    ADDON:ImportObject(GTH_OBJECT_TYPE.WINDOW)
    local watcher=UIParent:CreateWidget('window','gthClosestPortalWatcher','UIParent')
    watcher:Show(false)
    watcher:SetHandler('OnEvent',function(self,event,...)
        local itemType, search=select(3,...)
        if search==nil and type(itemType)=='number' and itemType>0 then
            bookType=itemType;bookKnown=true
            pcall(function() ADDON:SaveData('gthPortalItemType',{itemType=itemType}) end)
        end
    end)
    watcher:RegisterEvent('TOGGLE_PORTAL_DIALOG')
end)
if not watcherOk then
    pcall(say, 'Book watcher unavailable; bag detection remains active: '..tostring(watcherError))
end
pcall(say, 'v1.2.3 closest teleport ready.')
