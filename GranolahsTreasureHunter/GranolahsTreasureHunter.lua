-- Granolah's Treasure Hunter v1.2.3. Independent publication identity.
ADDON:ImportObject(GTH_OBJECT_TYPE.TEXT_STYLE)
ADDON:ImportObject(GTH_OBJECT_TYPE.DRAWABLE)
ADDON:ImportObject(GTH_OBJECT_TYPE.BUTTON)
ADDON:ImportObject(GTH_OBJECT_TYPE.COLOR_DRAWABLE)
ADDON:ImportObject(GTH_OBJECT_TYPE.WINDOW)
ADDON:ImportObject(GTH_OBJECT_TYPE.LABEL)
ADDON:ImportObject(GTH_OBJECT_TYPE.ICON_DRAWABLE)
ADDON:ImportObject(GTH_OBJECT_TYPE.IMAGE_DRAWABLE)
ADDON:ImportObject(GTH_OBJECT_TYPE.EFFECT_DRAWABLE)
ADDON:ImportAPI(GTH_API_TYPE.CHAT.id)
ADDON:ImportAPI(GTH_API_TYPE.UNIT.id)
ADDON:ImportAPI(GTH_API_TYPE.BAG.id)
local NAME="Granolah's Treasure Hunter"
local VERSION='1.2.3'
local ART='Addon/GranolahsTreasureHunter/Icones/'
local C={bg={.055,.085,.115, .97},panel={.085,.14,.18,1},line={.20,.32,.35,1},gold={.91,.73,.39,1},teal={.33,.89,.83,1},white={.91,.95,.94,1},muted={.60,.71,.73,1},dark={.10,.23,.26,1},selected={.15,.31,.32,1}}
local maps,target,page={},nil,1
local main,compass,launcher,timer
local menuReady=false
local MENU_ID=7532 -- independent addon content trigger; do not reuse native content IDs
local lastRotation,lastMarkerX,lastMarkerY
local PAGE=5
local function say(s) X2Chat:DispatchChatMessage(CMF_SYSTEM,'['..NAME..'] '..tostring(s)) end
local function number(x) return type(x)=='number' and x==x and math.abs(x)<math.huge end
local function pos()
    local ok,x,y,z,a=pcall(function() return X2Unit:GetUnitWorldPositionByTarget('player',false) end)
    if ok and number(x) and number(y) and (x~=0 or y~=0) then return x,y,a end
end
local function world(dir,d,m,s,offset)
    d,m,s=tonumber(d),tonumber(m),tonumber(s)
    if not d or not m or not s or m>=60 or s>=60 or d<0 or m<0 or s<0 then return nil end
    local n=(d+m/60+s/3600)*1024
    return offset+((dir=='W' or dir=='S') and -n or n)
end
local function distance(x,y,tx,ty) return math.sqrt((tx-x)^2+(ty-y)^2) end
local function atan2(y,x)
    if math.atan2 then return math.atan2(y,x) end
    if x>0 then return math.atan(y/x) elseif x<0 then return math.atan(y/x)+(y>=0 and math.pi or -math.pi) elseif y>0 then return math.pi/2 elseif y<0 then return -math.pi/2 end
    return 0
end
local function bearing(dx,dy) return (math.deg(atan2(dx,dy))+360)%360 end
local function delta(from,to) return (to-from+180)%360-180 end
local directions={'N','NNE','NE','ENE','E','ESE','SE','SSE','S','SSW','SW','WSW','W','WNW','NW','NNW'}
local function direction(b) return directions[math.floor((b+11.25)/22.5)%16+1] end
local function distText(d) if d>=1000 then return string.format('%.2f km',d/1000) end return string.format('%.1f m',d) end
local function box(w,x,y,ww,hh,c,layer)
    local a=w:CreateColorDrawable(c[1],c[2],c[3],c[4],layer or 'background')
    a:SetExtent(ww,hh);a:AddAnchor('TOPLEFT',w,x,y);return a
end
local function label(w,id,text,x,y,ww,hh,size,c,align)
    local l=w:CreateChildWidget('label',w.gthWidgetPrefix..'_'..id,0,false)
    l:SetExtent(ww,hh);l:AddAnchor('TOPLEFT',w,x,y);l:SetText(text);l.style:SetFontSize(size);l.style:SetAlign(align or ALIGN_CENTER);l.style:SetColor(c[1],c[2],c[3],c[4]);l:Show(true);return l
end
local function button(w,id,text,x,y,ww,hh,fn,primary)
    local b=w:CreateChildWidget('button',w.gthWidgetPrefix..'_'..id,0,true)
    b:SetExtent(ww,hh);b:AddAnchor('TOPLEFT',w,x,y);b:SetText(text)
    local col=primary and C.gold or C.white
    local bg=primary and C.selected or C.panel
    b.bg=box(b,0,0,ww,hh,bg)
    b:SetTextColor(col[1],col[2],col[3],col[4])
    b:SetHandler('OnClick',function(self,arg) if arg~='RightButton' then fn(self) end end)
    b:Show(true);return b
end
local function window(id,ww,hh,x,y)
    local w=UIParent:CreateWidget('window',id,'UIParent','');w.gthWidgetPrefix=id;w:SetExtent(ww,hh);w:AddAnchor('CENTER','UIParent',x,y);w:EnableDrag(true);w:SetCloseOnEscape(true)
    box(w,0,0,ww,hh,C.line);box(w,1,1,ww-2,hh-2,C.bg);box(w,1,1,ww-2,3,C.gold);box(w,1,44,ww-2,1,C.line)
    w:SetHandler('OnDragStart',function(self) self:StartMoving() end);w:SetHandler('OnDragStop',function(self) self:StopMovingOrSizing() end)
    button(w,'gthClose','X',ww-38,10,27,25,function() w:Show(false) end)
    w:Show(false);return w
end
-- The client may substitute its missing-texture icon for a custom dial DDS.
-- Build the static compass rose with the same native color drawables as the UI.
-- No DDS, texture loading, or per-frame widget creation is needed for the dial.
local function drawDial(w,cx,cy)
    local marks={}
    local function mark(a,r,size,color)
        local x=math.floor(cx+r*math.sin(a)-size/2+.5)
        local y=math.floor(cy-r*math.cos(a)-size/2+.5)
        local d=box(w,x,y,size,size,color,'artwork')
        marks[#marks+1]=d
    end
    for deg=0,355,5 do
        local a=math.rad(deg)
        if deg%45==0 then
            for _,r in ipairs({101,97,93}) do mark(a,r,3,C.gold) end
        elseif deg%15==0 then
            mark(a,101,2,C.muted);mark(a,98,2,C.muted)
        else
            mark(a,101,2,C.line)
        end
    end
    -- Inner reference marks and center pivot, all separate from the live arrow.
    for deg=0,315,45 do mark(math.rad(deg),43,2,C.line) end
    mark(0,0,3,C.line)
    return marks
end
local function scan()
    local unique,items={},{}
    for i=1,150 do
        local ok,r=pcall(function() return X2Bag:GetBagItemInfo(0,i) end)
        if ok and r and r.name=='Treasure Map with Coordinates' then
            local ld,ad=r.longitudeDir,r.latitudeDir
            local x=world(ld,r.longitudeDeg,r.longitudeMin,r.longitudeSec,21504)
            local y=world(ad,r.latitudeDeg,r.latitudeMin,r.latitudeSec,28672)
            if x and y and (ld=='E' or ld=='W') and (ad=='N' or ad=='S') then
                local key=string.format('%s %d°%d\' %d", %s %d°%d\' %d"',ld,r.longitudeDeg,r.longitudeMin,r.longitudeSec,ad,r.latitudeDeg,r.latitudeMin,r.latitudeSec)
                local n=unique[key];if n then n.count=n.count+1 else n={key=key,x=x,y=y,count=1};unique[key]=n;items[#items+1]=n end
            end
        end
    end
    local px,py=pos()
    for _,r in ipairs(items) do r.d=px and distance(px,py,r.x,r.y) or nil end
    table.sort(items,function(a,b) if a.d and b.d and a.d~=b.d then return a.d<b.d end return a.key<b.key end)
    return items,unique
end
local render,updateCompass,createCompass
local function refresh(resort)
    local new,byKey=scan()
    -- Keep rows stable while walking. A manual refresh or inventory change reorders by distance.
    if not resort then
        local old={};for i,r in ipairs(maps) do old[r.key]=i end
        local same=#new==#maps
        for _,r in ipairs(new) do if not old[r.key] then same=false end end
        if same then table.sort(new,function(a,b) return old[a.key]<old[b.key] end) end
    end
    maps=new
    if target then target=byKey[target.key];if not target and compass then compass:Show(false) end end
    if render and main and main:IsVisible() then render() end
end
local function clear()
    target=nil;if compass then compass:Show(false) end;if render then render() end
end
local function selectMap(r)
    target=r;if not compass then createCompass() end;compass:Show(true);updateCompass();render()
end
render=function()
    if not main then return end
    local count=0;for _,r in ipairs(maps) do count=count+r.count end
    local pages=math.max(1,math.ceil(#maps/PAGE));page=math.min(math.max(page,1),pages)
    main.summary:SetText(string.format('%d maps / %d locations',count,#maps));main.page:SetText(string.format('%d / %d',page,pages))
    for i,b in ipairs(main.rows) do
        local r=maps[(page-1)*PAGE+i];b.entry=r
        if r then
            local active=target and target.key==r.key
            b:SetText((active and '> ' or '')..(r.count>1 and r.count..'x  ' or '')..r.key)
            local c=active and C.gold or C.white;b:SetTextColor(c[1],c[2],c[3],1);b:Show(true)
            main.distances[i]:SetText(r.d and distText(r.d) or '--');main.distances[i]:Show(true)
        else b:Show(false);main.distances[i]:Show(false) end
    end
    main.empty:Show(#maps==0)
    main.status:SetText(target and 'Tracking: '..target.key or 'Select a map to begin tracking')
end
local function createMain()
    if main then return end
    main=window('gthMain',430,336,-245,-80)
    label(main,'title',NAME,14,8,368,27,18,C.gold,ALIGN_LEFT)
    main.summary=label(main,'summary','',14,52,260,24,15,C.white,ALIGN_LEFT)
    label(main,'version','v'..VERSION,326,52,88,24,12,C.muted)
    label(main,'colA','TREASURE COORDINATES',14,83,290,19,11,C.muted,ALIGN_LEFT)
    label(main,'colB','DISTANCE',326,83,88,19,11,C.muted)
    main.rows={};main.distances={}
    for i=1,PAGE do
        local y=105+(i-1)*32
        local b=button(main,'row'..i,'',14,y,300,28,function(self) if self.entry then selectMap(self.entry) end end)
        main.rows[i]=b;main.distances[i]=label(main,'distance'..i,'',318,y,98,28,13,C.teal)
    end
    main.empty=label(main,'empty','No treasure maps in inventory',15,135,400,46,15,C.muted)
    main.status=label(main,'status','',14,267,402,22,12,C.muted,ALIGN_LEFT)
    button(main,'prev','<',14,296,32,27,function() page=page-1;render() end)
    main.page=label(main,'page','1 / 1',47,296,58,27,13,C.white)
    button(main,'next','>',107,296,32,27,function() page=page+1;render() end)
    button(main,'refresh','Refresh',155,296,109,27,function() refresh(true) end)
    button(main,'clear','Clear tracking',274,296,142,27,clear)
end
createCompass=function()
    compass=window('gthCompass',280,372,245,-50)
    label(compass,'title','TREASURE NAVIGATOR',14,10,220,25,15,C.gold,ALIGN_LEFT)
    compass.distance=label(compass,'distance','--',12,49,256,33,27,C.white)
    compass.bearing=label(compass,'bearing','Bearing --',12,83,256,21,15,C.gold)
    local cx,cy=140,214
    compass.dial=drawDial(compass,cx,cy)
    for i=0,7 do
        local a=i*math.pi/4;local x=cx+75*math.sin(a);local y=cy-75*math.cos(a)
        label(compass,'dir'..i,directions[i*2+1],math.floor(x-19+.5),math.floor(y-10+.5),38,20, i%2==0 and 15 or 11,i==0 and C.gold or C.muted)
    end
    -- The movable target pip is a label with a native drawable, not a texture rotation.
    compass.marker=label(compass,'targetPip','',cx-5,cy-5,10,10,12,C.gold)
    box(compass.marker,0,0,10,10,C.gold,'artwork');compass.marker:Show(false)
    local arrow=compass:CreateEffectDrawable(ART..'Arrow.dds','overlay')
    if arrow then
        arrow:SetExtent(48,48);arrow:AddAnchor('TOPLEFT',compass,cx-24,cy-24);arrow:SetVisible(true)
        arrow:SetEffectPriority(1,'alpha',0.5,0.0);arrow:SetEffectInitialColor(1,1,1,1,1);arrow:SetEffectFinalColor(1,1,1,1,1);arrow:SetMoveEffectType(1,'circle',0,0,0,0);arrow:SetMoveEffectCircle(1,0,0);compass.arrow=arrow
    end
    compass.turn=label(compass,'turn','Gold = treasure / teal = you',9,320,262,19,12,C.muted)
    button(compass,'teleport','Closest Teleport',13,341,254,24,function()
        if not target then return end
        if not GTHClosestTeleport or type(GTHClosestTeleport.Open)~='function' then say('Teleport module unavailable.');return end
        local ok,err=pcall(GTHClosestTeleport.Open,target.x,target.y);if not ok then say('Teleport lookup failed: '..tostring(err)) end
    end,true)
end
updateCompass=function()
    if not compass or not compass:IsVisible() or not target then return end
    local px,py,a=pos()
    if not px then compass.distance:SetText('--');compass.bearing:SetText('Position unavailable');compass.turn:SetText('Waiting for player position');compass.marker:Show(false);if compass.arrow then compass.arrow:SetVisible(false) end;return end
    local dx,dy=target.x-px,target.y-py;local d=distance(px,py,target.x,target.y)
    compass.distance:SetText(distText(d));local color=d<=3 and C.teal or C.white;compass.distance.style:SetColor(color[1],color[2],color[3],1)
    local b=bearing(dx,dy)
    compass.bearing:SetText(d<=.1 and 'At treasure coordinates' or string.format('%05.1f°  %s',(math.floor(b*10+.5)%3600)/10,direction(b)))
    local rad=math.rad(b);local x=math.floor(140+99*math.sin(rad)-5+.5);local y=math.floor(214-99*math.cos(rad)-5+.5)
    if x~=lastMarkerX or y~=lastMarkerY then compass.marker:RemoveAllAnchors();compass.marker:AddAnchor('TOPLEFT',compass,x,y);lastMarkerX,lastMarkerY=x,y end
    compass.marker:Show(d>.1)
    if number(a) and compass.arrow then
        -- Preserve the original addon's heading/texture convention; gold bearing is independent.
        local heading=(-math.deg(a)+180)%360
        compass.arrow:SetVisible(true)
        if not lastRotation or math.abs(delta(lastRotation,heading))>=.25 then
            local start=lastRotation or heading;compass.arrow:SetMoveEffectCircle(1,start,start+delta(start,heading));compass.arrow:SetStartEffect(true);lastRotation=heading
        end
        local turn=delta(heading,b)
        if d<=3 then compass.turn:SetText('Search nearby - within 3 m')
        elseif math.abs(turn)<=3 then compass.turn:SetText('Aligned - continue straight')
        else compass.turn:SetText(string.format('Turn %s %.1f°',turn<0 and 'LEFT' or 'RIGHT',math.abs(turn))) end
    else
        if compass.arrow then compass.arrow:SetVisible(false) end
        compass.turn:SetText(d<=3 and 'Search nearby - within 3 m' or 'Gold marker = treasure bearing')
    end
end
local ensureTimer
local function toggleMain()
    local ok,err=pcall(function()
        if ensureTimer then ensureTimer() end
        createMain()
        if main:IsVisible() then main:Show(false) else refresh(true);main:Show(true);render() end
    end)
    if not ok then
        say('Unable to open treasure hunter: '..tostring(err))
        if main then pcall(function() main:Show(false) end) end
    end
end
local function createLauncher()
    if launcher then return end
    -- Text fallback is intentionally independent of DDS rendering.
    launcher=UIParent:CreateWidget('button','gthLauncher','UIParent');launcher:SetExtent(142,26);launcher:SetText('Treasure Hunter');launcher:EnableDrag(true)
    box(launcher,0,0,142,26,C.selected)
    launcher:SetTextColor(C.gold[1],C.gold[2],C.gold[3],1)
    local sx,sy;local ok,saved=pcall(function() return ADDON:LoadData('gthFallbackLauncherPosition') end)
    if ok and type(saved)=='table' and number(saved.x) and number(saved.y) then sx,sy=saved.x,saved.y end
    launcher:AddAnchor('TOPLEFT','UIParent',sx or 20,sy or 160)
    launcher:SetHandler('OnDragStart',function(self) self:StartMoving() end)
    launcher:SetHandler('OnDragStop',function(self) self:StopMovingOrSizing();pcall(function() local x,y=self:CorrectOffsetByScreen();local scale=UIParent:GetUIScale() or 1;ADDON:SaveData('gthFallbackLauncherPosition',{x=x/scale,y=y/scale}) end) end)
    launcher:SetHandler('OnClick',function(self,arg) if arg~='RightButton' then toggleMain() end end)
    launcher:Show(true)
end
ensureTimer=function()
    if timer then return end
    timer=UIParent:CreateWidget('window','gthUpdater','UIParent','');timer:SetExtent(1,1);timer:Show(true)
    local elapsed,fast=0,0
    timer:SetHandler('OnUpdate',function(self,dt)
        if not number(dt) or dt<0 then return end
        -- Client versions may supply milliseconds or seconds.
        local sec=dt>1 and dt/1000 or dt;elapsed=elapsed+sec;fast=fast+sec
        if fast>=.05 then fast=0;updateCompass() end
        if elapsed>=1 then elapsed=0;if target or (main and main:IsVisible()) then refresh(false) end end
    end)
end
local function registerMenu()
    local ok,err=pcall(function()
        local result=ADDON:RegisterContentTriggerFunc(MENU_ID,function(...) toggleMain() end)
        if result==false then error('content trigger rejected') end
    end)
    if not ok then return false,err end
    local registered,why=pcall(function()
        local result=ADDON:AddEscMenuButton(4,MENU_ID,'optimizer',NAME)
        if result==false then error('menu entry rejected') end
    end)
    if not registered then
        registered,why=pcall(function()
            local result=X2:AddEscMenuButton(4,MENU_ID,'optimizer',NAME)
            if result==false then error('menu entry rejected') end
        end)
    end
    return registered,why
end
-- Register during addon load, as in the native ESC menu integration of residentboard.
local menuError
menuReady,menuError=registerMenu()
if menuReady then
    pcall(say,'v'..VERSION..' Vocation menu registered. ESC > Vocation > '..NAME)
else
    pcall(say,'Vocation menu registration failed: '..tostring(menuError)..'; using fallback launcher.')
end
local function entered()
    if not menuReady then
        local ok,err=pcall(createLauncher)
        if not ok then pcall(say,'Fallback launcher failed: '..tostring(err)) end
    end
    ensureTimer()
    say('v'..VERSION..' ready. '..(menuReady and 'ESC > Vocation > '..NAME or 'Click Treasure Hunter on screen.'))
end
-- Prefer a private event receiver so the original addon can retain its own handler.
local eventOK,eventError=pcall(function()
    local receiver=UIParent:CreateWidget('window','gthWorldEntryReceiver','UIParent','')
    receiver:SetExtent(1,1)
    receiver:Show(false)
    receiver:SetHandler('OnEvent',function(self,event,...) if event==GTH_UIEVENT_TYPE.ENTERED_WORLD then entered() end end)
    receiver:RegisterEvent(GTH_UIEVENT_TYPE.ENTERED_WORLD)
end)
if not eventOK then
    -- Compatibility fallback for clients that disallow private world-entry events.
    pcall(say,'Private world-entry event unavailable; using standard startup handler: '..tostring(eventError))
    UIParent:SetEventHandler(GTH_UIEVENT_TYPE.ENTERED_WORLD,entered)
end
