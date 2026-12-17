-- Copyright (c) 2026 djsanttu | DriveHelper Attribution License 1.0 | See LICENSE
-- https://github.com/sjaaksola | https://github.com/sjaaksola/DriveHelper
-- DriveHelper | VISE 0.6.2 / GTA VI 1.0.2.1 | offline
local VERSION="0.17.3"
local loaded,config=pcall(function() return require("drive_helper_config") end)
if not loaded or type(config)~="table" then config={} end
local main=if type(config.main)=="table" then table.clone(config.main) else {}
local keysConfig=if type(config.keys)=="table" then config.keys else config
local function bindings()
    local used={W=true,A=true,S=true,D=true,F=true}
    local keys={}
    for i,name in ipairs({"skip","autodrive","drivetype","camera"}) do
        local key=string.upper(tostring(keysConfig[name] or string.sub("JUIV",i,i)))
        if not string.match(key,"^[A-Z]$") or used[key] then
            vise.log("DriveHelper invalid key: "..name.." - using defaults")
            return "J","U","I","V"
        end
        keys[i]=key
        used[key]=true
    end
    return table.unpack(keys)
end
local KEY,AUTO_KEY,STYLE_KEY,VIEW_KEY=bindings()
local pad=if type(config.pad)=="table" then config.pad else {}
local modifier=pad.modifier or "LB"
local buttons={[KEY]=pad.skip or "DPAD_DOWN",[AUTO_KEY]=pad.autodrive or "DPAD_UP",
    [STYLE_KEY]=pad.drivetype or "DPAD_RIGHT",[VIEW_KEY]=pad.camera or "DPAD_LEFT"}
local input=vise.input
local connected,modified=false,false
local function updatePad()
    local on=main.controller==true and input.pad_connected~=nil and input.pad_connected()
    if on~=connected then vise.log("DriveHelper controller "..(if on then input.pad_type() else "off")) end
    connected=on
    modified=on and input.pad_is_down(modifier)
end
local function press(key)
    return input.just_pressed(key) or (modified and input.pad_just_pressed(buttons[key]))
end
local function heldKey(key)
    return input.is_key_down(string.byte(key)) or (modified and input.pad_is_down(buttons[key]))
end
local function feature(key)
    if main[key]~=nil then return main[key]~=false end
    return config[key]~=false
end
local lowFuel=math.clamp(tonumber(config.lowFuelPercent) or 15,0,100)/100
local HOLD, OFFSET, MIN_TRIP = 1.15, 85, 180
local call, valid = vise.native.call, vise.native.handle_valid
local ui = vise.ui
local trip, active, hint
local held, alpha, cooldown, poll = 0, 0, 0, 0
local armed = false
local FADE_ID = 0x534B4452
local function releaseFade(t)
    if t.fade then
        local ok=pcall(call,"CAMERA::_REVOKE_SCREEN_FADE_OUT","u32,i32,i32->",FADE_ID,500,21)
        if not ok then vise.log("DriveHelper fade release failed") end
        t.fade=false
    end
end
local empty = string.rep("\0",16)

local function current(passenger)
    local ped = call("PLAYER::PLAYER_PED_ID","->h")
    if not valid(ped) then return end
    local v = call("PED::GET_VEHICLE_PED_IS_USING","h,b->h",ped,false)
    if not valid(v) or call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",v,if passenger then 0 else -1) ~= ped then return end
    if call("ENTITY::IS_ENTITY_DEAD","h->b",v) or call("STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS","->b")
        or (not (trip and trip.fade) and not call("CAMERA::IS_SCREEN_FADED_IN","->b")) then return end
    return v, ped
end

local function kind(v)
    local model = call("ENTITY::GET_ENTITY_MODEL","h->u64",v)
    if call("VEHICLE::IS_THIS_MODEL_A_BOAT","u64->b",model)
        or call("VEHICLE::_IS_THIS_MODEL_A_JETSKI","u64->b",model) then return "boat" end
    if call("VEHICLE::IS_THIS_MODEL_A_BICYCLE","u64->b",model) then return "cycle" end
    if call("VEHICLE::IS_THIS_MODEL_A_CAR","u64->b",model)
        or call("VEHICLE::IS_THIS_MODEL_A_BIKE","u64->b",model)
        or call("VEHICLE::IS_THIS_MODEL_A_QUADBIKE","u64->b",model) then return "road" end
end

local function coords(v)
    return call("ENTITY::GET_ENTITY_COORDS","h,b->v3",v,true)
end

local function length(x,y) return math.sqrt(x*x+y*y) end
local function waypoint()
    if call("MAP::IS_WAYPOINT_ACTIVE","->b") then
        local x,y,z = call("MAP::_GET_WAYPOINT_COORDS","->v3")
        if math.abs(x)<100000 and math.abs(y)<100000 and (x~=0 or y~=0) then
            return x,y,if z > -20 and z < 500 then z else 15
        end
    end
end

local function seats(v)
    local n = call("VEHICLE::GET_VEHICLE_NUMBER_OF_PASSENGERS","h->i32",v)
    assert(n>=0 and n<=12,"Passenger count")
    local found = {}
    if n>0 then
        local limit = call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS","h->i32",v)
        for i=0,math.min(limit,16)-1 do
            local p = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",v,i)
            if p and p~=empty and valid(p) then found[i]=p; n-=1 end
            if n==0 then break end
        end
    end
    assert(n==0,"Passenger seats unavailable")
    return found
end

local function sameCrew(t)
    local v,p = current()
    if v~=t.v or p~=t.p then return false end
    for i,who in pairs(t.crew) do
        if call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",v,i)~=who then return false end
    end
    return true
end

local function free(t,x,y,z)
    return not call("MISC::IS_POSITION_OCCUPIED","v3,f32,b,b,b,b,b,h,b->b",
        x,y,z,3.5,false,true,true,false,false,t.v,false)
end

local function water(x,y,z)
    local out = buffer.create(16)
    if not call("WATER::GET_WATER_HEIGHT_NO_WAVES","v3,buf->b",x,y,z,out) then return end
    local w = buffer.readf32(out,0)
    if not (w > -20 and w < 300) then return end
    if call("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD","v3,buf,buf->b",x,y,w+4,out,buffer.create(16))
        and buffer.readf32(out,0)>w-1.6 then return end
    return w
end

-- Sample a ring around the pin, starting on the approach side.
local function candidate(t,i,height,radius,shift)
    local r=radius or OFFSET
    local angle = t.angle + (shift or 0) + math.rad(({0,30,-30,60,-60,90,-90,120,-120,150,-150,180})[i])
    local dx,dy = math.cos(angle),math.sin(angle)
    local x,y,z = t.wx-r*dx,t.wy-r*dy,height or t.wz
    if t.kind=="boat" then
        local w = water(x,y,z)
        if w and water(x+12*dx,y+12*dy,z) and water(x-6*dx,y-6*dy,z)
            and free(t,x,y,w) then return x,y,w+0.25,math.atan2(-dx,dy) end
        return
    end
    local pos,dir = buffer.create(16),buffer.create(16)
    if not call("PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING","v3,buf,buf,i32->b",x,y,z,pos,dir,1) then return end
    t.hits=(t.hits or 0)+1
    local nx,ny,nz = buffer.readf32(pos,0),buffer.readf32(pos,4),buffer.readf32(pos,8)
    local h = buffer.readf32(dir,0)
    local ax,ay = t.wx-nx,t.wy-ny
    local d = length(ax,ay)
    if not (d>=35 and d<=math.max(120,r+35) and nz > -80 and nz<1000 and math.abs(h)<6.4
        and length(nx-x,ny-y)<45) then return end
    local dot = (-math.sin(h)*ax+math.cos(h)*ay)/d
    if math.abs(dot)<0.42 or not free(t,nx,ny,nz+0.6) then return end
    if dot<0 then h+=math.pi end
    return nx,ny,nz+0.6,h
end
local function move(v,x,y,z,h)
    call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET","h,v3,b,b,b,f32->",v,x,y,z,false,false,false,0)
    call("ENTITY::SET_ENTITY_HEADING","h,f32->",v,h)
end

local function finish(message,success)
    local t = trip
    trip,active,held,armed,cooldown,hint = nil,nil,0,false,2.4,message
    if t then
        releaseFade(t)
        if t.hd then pcall(call,"STREAMING::CLEAR_HD_AREA","->") end
        if t.scene then pcall(call,"STREAMING::LOAD_SCENE_STOP","->") end
        if t.focus then pcall(call,"STREAMING::CLEAR_FOCUS","->") end
        if t.moved and not success then
            pcall(call,"STREAMING::REQUEST_COLLISION_AT_COORD","v3->",t.x,t.y,t.z)
            if not pcall(move,t.v,t.x,t.y,t.z,t.h) then vise.log("DriveHelper: return failed") end
        end
        if t.frozen then
            if not pcall(call,"ENTITY::FREEZE_ENTITY_POSITION","h,b->",t.v,false) then vise.log("DriveHelper: unfreeze failed") end
            if success then
                local limit = if t.kind=="cycle" then 5 elseif t.kind=="boat" then 7 else 10
                if not pcall(call,"VEHICLE::SET_VEHICLE_FORWARD_SPEED","h,f32,b->",t.v,math.clamp(t.speed,0,limit),false) then
                    vise.log("DriveHelper: speed unavailable")
                end
            end
        end
    end
    vise.log("DriveHelper: "..message)
end

local arrival
local function takeover()
    local key=vise.input.is_key_down
    return (connected and (math.abs(input.pad_axis("LX"))>0.38 or input.pad_axis("LT")>0.25 or input.pad_axis("RT")>0.25)) or key(87) or key(65) or key(83) or key(68) or key(32) or key(70)
end
-- Save the tail of the player's GPS before moving the streaming focus.
local function routeTail(t)
    local n=call("PATH::_GET_POINTS_COUNT_OF_ROUTE_IN_GPS_SLOT","i32->i32",0)
    if not n or n<2 or n>15000 then return end
    local idx,out=buffer.create(16),buffer.create(16)
    local list={}
    local distance=0
    for i=n-1,math.max(0,n-40),-1 do
        buffer.writei32(idx,0,i)
        if not call("PATH::_GET_POINT_OF_ROUTE_IN_GPS_SLOT","i32,buf,buf->b",0,idx,out) then break end
        local x,y,z=buffer.readf32(out,0),buffer.readf32(out,4),buffer.readf32(out,8)
        if not (math.abs(x)<100000 and math.abs(y)<100000 and z> -200 and z<2000) then return end
        local prev=list[#list]
        if not prev then
            if length(t.wx-x,t.wy-y)>110 then return end
        else
            local span=length(prev.x-x,prev.y-y)
            if span<0.5 then continue end
            if span>150 then break end
            distance+=span
        end
        table.insert(list,{x=x,y=y,z=z,s=distance})
        if distance>=95 then break end
    end
    if distance>=24 then return list end
end

local function lane(t)
    local list=t.tail
    local goal=list[1]
    local pos,dir=buffer.create(16),buffer.create(16)
    for i=#list,2,-1 do
        local p,q=list[i],list[i-1]
        local dx,dy=q.x-p.x,q.y-p.y
        local span=length(dx,dy)
        local d=length(goal.x-p.x,goal.y-p.y)
        if d<23 or d>110 then continue end
        -- Prefer the final straight after the last junction.
        local clear=true
        for j=i-1,2,-1 do
            local b,c=list[j],list[j-1]
            if (dx*(c.x-b.x)+dy*(c.y-b.y))<0.72*span*(b.s-c.s) then clear=false; break end
        end
        if not clear then continue end
        local id=call("PATH::GET_NTH_CLOSEST_VEHICLE_NODE_ID_WITH_HEADING","v3,i32,buf,buf,i32->i32",
            p.x,p.y,p.z,1,dir,pos,1)
        if not id or id==0 then continue end
        buffer.writef32(pos,0,math.huge)
        buffer.writef32(dir,0,math.huge)
        call("PATH::GET_SPAWN_COORDS_FOR_VEHICLE_NODE","i32,v3,buf,buf->",id,q.x,q.y,q.z,pos,dir)
        local x,y,z=buffer.readf32(pos,0),buffer.readf32(pos,4),buffer.readf32(pos,8)
        local h=math.rad(buffer.readf32(dir,0))
        if length(x-p.x,y-p.y)<12 and math.abs(z-p.z)<5 and math.abs(h)<7
            and (-math.sin(h)*dx+math.cos(h)*dy)>0.78*span and free(t,x,y,z+0.6) then
            vise.log(string.format("DriveHelper GPS lane %.1f %.1f -> %.1f %.1f",x,y,goal.x,goal.y))
            t.goal=goal
            return {x=x,y=y,z=z+0.6,h=h}
        end
    end
end

local function releaseArrival(reason,brake)
    local a=arrival
    arrival=nil
    if a and valid(a.v) then
        if a.sent then pcall(call,"TASK::_CLEAR_VEHICLE_TASKS_IMMEDIATELY","h->",a.v) end
        if brake then pcall(call,"VEHICLE::SET_VEHICLE_FORWARD_SPEED","h,f32,b->",a.v,0,false) end
    end
    hint,cooldown,armed=reason,1.5,false
    vise.log("DriveHelper arrival "..reason)
end

-- GPS road endpoint, never the raw pin inside a building.
local function arrivalSpeed(d)
    return if d<=6 then 1.5 elseif d<=13 then 3 elseif d<=29 then 6 else 10
end
local function settle(v,d,speed,dt)
    local limit=math.sqrt(5*math.max(0,d-1.8))
    if d<=2 or (d<5 and speed<0.35) then
        call("VEHICLE::SET_VEHICLE_FORWARD_SPEED","h,f32,b->",v,0,false)
        return true
    end
    if d<30 and speed>limit+0.15 then
        call("VEHICLE::SET_VEHICLE_FORWARD_SPEED","h,f32,b->",v,math.max(limit,speed-4*dt),false)
    end
    return false
end
local function approach(dt)
    local a=arrival
    if takeover() or (main.autodrive~=false and press(AUTO_KEY)) then return releaseArrival("MANUAL CONTROL",false) end
    local v,p=current()
    if not a.sent and not v and not call("CAMERA::IS_SCREEN_FADED_IN","->b") then
        a.fadeWait=(a.fadeWait or 0)+dt
        if a.fadeWait<2 then return end
    end
    if v~=a.v or p~=a.p then return releaseArrival("DRIVER CHANGED",false) end
    local x,y=coords(v)
    local g=a.goal
    local dx,dy=g.x-x,g.y-y
    local d=length(dx,dy)
    local wx,wy=waypoint()
    if wx and length(wx-a.wx,wy-a.wy)>4 then return releaseArrival("WAYPOINT CHANGED",true) end
    if not wx and d>30 then return releaseArrival("WAYPOINT CLEARED",true) end
    local speed=call("ENTITY::GET_ENTITY_SPEED","h->f32",v)
    if a.sent and settle(v,d,speed,dt) then return releaseArrival("ARRIVED",false) end
    local fx,fy=call("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",v)
    if (fx*dx+fy*dy)<d*(if a.sent then 0.05 else 0.63) or d>a.best+4 then
        return releaseArrival("CHECK ROUTE",true)
    end
    if d<a.best-1 then a.best=d; a.wait=0 end
    a.wait+=dt
    if a.wait>75 then return releaseArrival("ROUTE BLOCKED",true) end
    local cruise=arrivalSpeed(d)
    if not a.sent or cruise<a.cruise then
        a.cruise=cruise
        if call("TASK::_TASK_VEHICLE_IS_AUTOPILOT_ACTIVE","h->b",v) and not a.sent then
            return releaseArrival("MANUAL CONTROL",false)
        end
        call("TASK::_TASK_VEHICLE_AUTOPILOT_TO_COORD","h,i32,v3,f32,u32->",v,4,g.x,g.y,g.z,cruise,0x4083)
        a.sent=true
        a.age=0
    end
    a.age+=dt
    if a.age>1 and not call("TASK::_TASK_VEHICLE_IS_AUTOPILOT_ACTIVE","h->b",v) then
        return releaseArrival(if d<7 then "ARRIVED" else "APPROACH ENDED",true)
    end
end

local function advance(t,dt)
    if not t.checkedRoute and t.kind=="road" then
        t.checkedRoute=true
        t.tail=routeTail(t)
        if t.tail and not t.prefetch then
            t.target=lane(t)
            if not t.target then t.tail=nil end
        end
    end
    if t.moved and takeover() then t.manual=true end
    t.time+=dt
    if t.time>12 then
        vise.log("DriveHelper timeout: "..(if t.moved then "vehicle collision" elseif t.dest then "destination" else "scene"))
        return finish("LOADING TIMED OUT")
    end
    if not sameCrew(t) then return finish("OCCUPANTS CHANGED") end
    if not t.moved then
        local x,y=waypoint()
        if not x or length(x-t.wx,y-t.wy)>3 then return finish("WAYPOINT CHANGED") end
    end
    if t.kind~="boat" and not t.target and not t.prefetch then
        local i=t.i%12+1
        local height=({15,t.wz,65,150,300})[math.floor(t.i/12)+1]
        local x,y,z,h=candidate(t,i,height)
        t.i+=1
        if x then
            t.target={x=x,y=y,z=z,h=h}
        elseif t.i>=12 then
            t.prefetch=true
            t.i=0
        end
        return
    end
    if not t.fadeTried then
        t.fadeTried=true
        t.fade=pcall(call,"CAMERA::_INITIATE_SCREEN_FADE_OUT","i32,i32,i32,i32,i32,b,i32,i32->",FADE_ID,350,0,0,0,false,0,21)
    end
    alpha=math.min(1,alpha+dt/0.38)
    if alpha<1 then return end
    if not t.frozen then
        if call("STREAMING::IS_LOAD_SCENE_ACTIVE","->b") then return finish("AREA LOADING") end
        t.x,t.y,t.z=coords(t.v)
        t.h=call("ENTITY::GET_ENTITY_HEADING","h->f32",t.v)
        t.speed=call("ENTITY::GET_ENTITY_SPEED","h->f32",t.v)
        t.frozen=true
        call("ENTITY::FREEZE_ENTITY_POSITION","h,b->",t.v,true)
        local a=t.target or {x=t.wx,y=t.wy,z=if t.prefetch then 40 else t.wz}
        t.focus=true
        call("STREAMING::SET_FOCUS_POS_AND_VEL","v3,v3->",a.x,a.y,a.z,0,0,0)
        vise.log(string.format("DriveHelper streaming %.1f %.1f %.1f",a.x,a.y,a.z))
        t.scene=call("STREAMING::LOAD_SCENE_START_SPHERE","v3,f32,i32->b",a.x,a.y,a.z,if t.prefetch then 110 else 60,0)
        t.started=t.time
        if not t.scene then return finish("LOADING FAILED") end
        return
    end
    if not t.dest then
        local a=t.target or {x=t.wx,y=t.wy,z=if t.prefetch then 40 else t.wz}
        call("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",a.x,a.y,a.z)
        call("STREAMING::REQUEST_ADDITIONAL_COLLISION_AT_COORD","v3->",a.x,a.y,a.z)
        local loaded=call("STREAMING::IS_LOAD_SCENE_LOADED","->b")
        if t.prefetch and not t.target then
            local elapsed=t.time-t.started
            call("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",t.wx,t.wy,t.wz)
            if elapsed<0.5 or (not loaded and elapsed<1.4) then return end
            if t.tail then
                local dest=lane(t)
                if dest then
                    t.target=dest
                    t.dest=dest
                    t.ready=t.time+0.45
                    return
                end
                vise.log("DriveHelper no matching GPS lane")
                t.tail=nil
            end
            if elapsed>6 then
                vise.log(string.format("DriveHelper road queries %d hits %d pin Z %.1f",t.i,t.hits or 0,t.wz))
                return finish("NO SUITABLE ROAD")
            end
            for _=1,4 do
                local i=t.i%12+1
                local pass=math.floor(t.i/12)
                local radius=({OFFSET,55,125,170,215})[math.floor(pass/2)%5+1]
                local height=({15,t.wz,65,150,300,5})[(pass%2+2*math.floor(pass/10))%6+1]
                local shift=if math.floor(pass/10)%2==1 then math.rad(15) else 0
                local x,y,z,h=candidate(t,i,height,radius,shift)
                t.i+=1
                if x then
                    vise.log(string.format("DriveHelper road after %.2fs: %.1f %.1f %.1f",elapsed,x,y,z))
                    t.target={x=x,y=y,z=z,h=h}
                    call("STREAMING::SET_FOCUS_POS_AND_VEL","v3,v3->",x,y,z,0,0,0)
                    t.dest=t.target
                    t.ready=t.time+0.45
                    return
                end
            end
            return
        end
        if not loaded and t.time-t.started<2.5 then return end
        if t.target then
            vise.log("DriveHelper road ready="..tostring(loaded))
            t.dest=t.target
            t.ready=t.time+0.2
            return
        end
        if t.i==0 then vise.log("DriveHelper scene ready="..tostring(loaded)) end
        t.i+=1
        local x,y,z,h=candidate(t,t.i)
        if x then
            vise.log(string.format("DriveHelper node %.1f %.1f %.1f heading %.2f",x,y,z,h))
            t.dest={x=x,y=y,z=z,h=h}
            t.ready=t.time+0.25
        elseif t.i==12 then
            return finish(if t.kind=="boat" then "NO SUITABLE WATER" else "NO SUITABLE ROAD")
        end
        return
    end
    local d=t.dest
    call("STREAMING::REQUEST_COLLISION_AT_COORD","v3->",d.x,d.y,d.z)
    if not t.hdTried then
        t.hdTried=true
        t.hd=pcall(call,"STREAMING::SET_HD_AREA","v3,f32->",d.x,d.y,d.z,100)
        t.sampleStart=t.time
        t.samples=0
        -- A distant pin and the chosen road need separate streaming requests.
        if t.prefetch or t.kind=="boat" then
            call("STREAMING::LOAD_SCENE_STOP","->")
            t.scene=false
            call("STREAMING::SET_FOCUS_POS_AND_VEL","v3,v3->",d.x,d.y,d.z,0,0,0)
            t.scene=call("STREAMING::LOAD_SCENE_START_SPHERE","v3,f32,i32->b",d.x,d.y,d.z,60,0)
            if not t.scene then return finish("LOADING FAILED") end
        end
    end
    if not t.moved then
        local terrain=call("ENTITY::HAS_COLLISION_LOADED_AROUND_POSITION","v3->b",d.x,d.y,d.z)
        local sceneReady=call("STREAMING::IS_LOAD_SCENE_LOADED","->b")
        t.samples=if terrain and sceneReady then t.samples+1 else 0
        if t.time-t.sampleStart>3 and not t.warned then
            t.warned=true
            vise.log("DriveHelper waiting scene="..tostring(sceneReady).." terrain="..tostring(terrain))
        end
        if t.samples<3 or t.time-t.sampleStart<0.7 or t.time<t.ready then return end
        vise.log("DriveHelper scene and terrain ready, fade="..tostring(call("CAMERA::IS_SCREEN_FADED_OUT","->b")))
        if not free(t,d.x,d.y,d.z) then return finish("ARRIVAL POINT BLOCKED") end
        vise.log("DriveHelper moving vehicle")
        t.moved=true
        move(t.v,d.x,d.y,d.z,d.h)
        t.ready=t.time+0.28
        -- Restore camera-driven streaming under cover while the car stays frozen.
        call("STREAMING::LOAD_SCENE_STOP","->")
        t.scene=false
        call("STREAMING::CLEAR_FOCUS","->")
        t.focus=false
        t.stable=0
        return
    end
    if t.time<t.ready then return end
    local x,y,z=coords(t.v)
    if length(x-d.x,y-d.y)>5 or math.abs(z-d.z)>6 then return finish("TRAVEL FAILED") end
    local loaded=call("ENTITY::HAS_COLLISION_LOADED_AROUND_ENTITY","h->b",t.v)
    if not t.checked then
        vise.log(string.format("DriveHelper arrived %.1f %.1f %.1f collision=%s",x,y,z,tostring(loaded)))
        t.checked=true
    end
    local visible=not call("DLC::GET_IS_LOADING_SCREEN_ACTIVE","->b")
    t.stable=if loaded and visible then t.stable+dt else 0
    if t.stable<1.6 then return end
    if t.kind~="boat" and not call("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY","h,b,i32,b->b",t.v,true,0,true) then
        return finish("ROAD SURFACE UNAVAILABLE")
    end
    if not sameCrew(t) then return finish("OCCUPANTS CHANGED") end
    if t.goal then t.speed=0 end
    if main.arrivalDrive~=false and t.goal and not t.manual and not takeover() then
        arrival={v=t.v,p=t.p,goal=t.goal,wx=t.wx,wy=t.wy,best=math.huge,wait=0}
        finish("APPROACHING - WASD TO TAKE OVER",true)
    else
        finish("DRIVE RESUMED",true)
    end
end

-- Vehicle AI with optional native camera overrides.
local pilot=nil
local presets={
    GRANNY={speed=8,turn=8,rejoin=7,flags=0x4083,signals=true},
    NORMAL={speed=17,turn=12,rejoin=7,flags=0x104083,signals=true},
    RECKLESS={speed=34,turn=19,rejoin=14,flags=0x10903F,signals=false},
    PSYCHO={speed=65,turn=30,rejoin=18,flags=0x189334,signals=false},
}
local bits={laneChanges=0x100000,stopForCars=1,stopForPeds=2,stopAtLights=0x80,
    shoulder=0x100,oncoming=0x200,shortcuts=0x80000}
local function option(value,fallback)
    if type(value)=="boolean" then return value end
    return fallback
end
local function number(value,fallback,lo,hi)
    if type(value)=="number" and value>=lo and value<=hi then return value end
    return fallback
end
local modes={}
local function addMode(row)
    if type(row)~="table" then return end
    local id=row.base or "NORMAL"
    local base=presets[id]
    if not base then vise.log("DriveHelper unknown base "..tostring(id)); return end
    local name=row.name
    if type(name)~="string" or not name:find("%S") or name:find("%c") then name=id end
    local flags=base.flags
    for key,bit in pairs(bits) do
        local enabled=bit32.band(flags,bit)~=0
        if id=="RECKLESS" then
            if key=="shoulder" then enabled=config.recklessShoulder~=false end
            if key=="oncoming" then enabled=config.recklessOncoming~=false end
        end
        if option(row[key],enabled) then flags=bit32.bor(flags,bit)
        else flags=bit32.band(flags,bit32.bnot(bit)) end
    end
    local kmh=number(row.maxKmh,if id=="PSYCHO" then 0 else base.speed*3.6,0,600)
    table.insert(modes,{name=name,flags=flags,signals=option(row.indicators,base.signals),
        speed=if kmh==0 then base.speed else kmh/3.6,top=kmh==0,
        turn=number(row.turnKmh,base.turn*3.6,1,600)/3.6,
        rejoin=number(row.rejoinKmh,base.rejoin*3.6,1,600)/3.6,
        distance=number(row.followDistanceM,0,0,40)})
end
if type(config.profiles)=="table" then
    for _,row in ipairs(config.profiles) do addMode(row) end
end
if #modes==0 then
    for _,id in ipairs({"GRANNY","NORMAL","RECKLESS","PSYCHO"}) do addMode({base=id}) end
end
local modeIndex=math.floor(number(config.defaultProfile,math.min(2,#modes),1,#modes))
vise.log("DriveHelper profiles="..#modes.." default="..modes[modeIndex].name.." distance="..modes[modeIndex].distance)
local function cruise(mode,v)
    if mode.top then
        local max=call("VEHICLE::GET_VEHICLE_ESTIMATED_MAX_SPEED","h->f32",v)
        if max>0 and max<170 then return max end
    end
    return mode.speed
end
local function driving(v)
    return call("TASK::_TASK_VEHICLE_IS_AUTOPILOT_ACTIVE","h->b",v)
end
-- V is also NEXT_CAMERA in TrueKeys. Capture the previous view before its
-- own change completes and apply the requested native view after key release.
local function viewName()
    if call("CAMERA::IS_CINEMATIC_CAM_RENDERING","->b") then return "CINEMATIC" end
    if call("CAMERA::IS_FIRST_PERSON_CAMERA_ACTIVE","b,b,b->b",true,true,true)
        or call("CAMERA::_IS_IN_FULL_FIRST_PERSON_MODE","->b") then return "COCKPIT" end
    return "NORMAL"
end
local function releaseCamera(a)
    if a.cine then
        pcall(call,"CAMERA::_FORCE_CINEMATIC_VEHICLE_CAM","b->",false)
        pcall(call,"CAMERA::_FORCE_CINEMATIC_CAM_RENDERING","b,b->",false,false)
        pcall(call,"CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT","->")
        a.cine=false
    end
    if a.override then
        pcall(call,"CAMERA::_CLEAR_FOLLOW_PED_CAM_VIEW_MODE","->")
        pcall(call,"CAMERA::_SET_VIEW_MODE_FIRST_PERSON","b->",a.wasFirst)
        a.override=false
    end
end
local function selectCamera(a,name)
    releaseCamera(a)
    a.override=true
    local cockpit=name=="COCKPIT"
    call("CAMERA::_SET_VIEW_MODE_FIRST_PERSON","b->",cockpit)
    call("CAMERA::SET_FOLLOW_PED_CAM_VIEW_MODE","i32->",if cockpit then 2 else 0)
    if name=="CINEMATIC" then
        a.cine=true
        call("CAMERA::_FORCE_CINEMATIC_CAM_RENDERING","b,b->",true,false)
        call("CAMERA::_FORCE_CINEMATIC_VEHICLE_CAM","b->",true)
    elseif call("CAMERA::IS_CINEMATIC_CAM_RENDERING","->b") then
        call("CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT","->")
    end
    a.requested=name
    a.check=0.75
    vise.log("DriveHelper camera request "..name)
end
local cycle={NORMAL="COCKPIT",COCKPIT="CINEMATIC",CINEMATIC="NORMAL"}
local function cameraTick(a,dt)
    if not a.view then
        a.view=viewName()
        a.wasFirst=a.view=="COCKPIT"
    end
    if press(VIEW_KEY) then
        a.pending=cycle[a.pending or a.requested or a.view]
        a.delay=0.10
    end
    if a.pending then
        a.delay-=dt
        if a.delay<=0 and not heldKey(VIEW_KEY) then
            selectCamera(a,a.pending)
            a.pending=nil
        end
    end
    a.view=viewName()
    if a.requested then
        a.check-=dt
        if a.check<=0 then
            vise.log("DriveHelper camera requested="..a.requested.." active="..a.view)
            a.requested=nil
        end
    end
end

local function releaseSteering(a)
    if a.steering then
        pcall(call,"VEHICLE::SET_VEHICLE_STEER_BIAS","h,f32->",a.v,0)
        a.steering=nil
    end
end
-- Work in world XY. Positive signed cross product means left.
local function unit(x,y)
    local d=length(x,y)
    if d<0.01 then return 0,0 end
    return x/d,y/d
end
local function sample(path,s)
    for i=2,#path do
        local p,q=path[i-1],path[i]
        if q.s>=s then
            local f=math.clamp((s-p.s)/(q.s-p.s),0,1)
            return p.x+(q.x-p.x)*f,p.y+(q.y-p.y)*f,p.z+(q.z-p.z)*f
        end
    end
    local q=path[#path]
    return q.x,q.y,q.z
end
local function firstBend(path,limit,minimum)
    local best
    for i=2,#path-1 do
        local p=path[i]
        if p.s<minimum then continue end
        if p.s>limit or (best and p.s>best.s+19) then break end
        local x,y=sample(path,p.s-19)
        local u,v=sample(path,p.s+19)
        local ix,iy=unit(p.x-x,p.y-y)
        local ox,oy=unit(u-p.x,v-p.y)
        local dot=ix*ox+iy*oy
        local cross=ix*oy-iy*ox
        if dot<0.945 and math.abs(cross)>0.30 and (not best or dot<best.dot) then
            best={x=p.x,y=p.y,s=p.s,ix=ix,iy=iy,ox=ox,oy=oy,dot=dot,
                side=if cross>0 then 1 else 0}
        end
    end
    return best
end
local function signal(a,side)
    if a.signal==side then return end
    if a.signal~=nil then
        pcall(call,"VEHICLE::SET_VEHICLE_INDICATOR_LIGHTS","h,i32,b->",a.v,a.signal,false)
    end
    a.signal=nil
    if side~=nil then
        local ok=pcall(call,"VEHICLE::SET_VEHICLE_INDICATOR_LIGHTS","h,i32,b->",a.v,side,true)
        if ok then a.signal=side end
        vise.log("DriveHelper signal "..(if side==1 then "LEFT" else "RIGHT"))
    end
end
-- Project motion onto the closest segment, ignoring bends and tiny corrections.
local function project(path,x,y)
    local best,tx,ty,arc=math.huge,nil,nil,nil
    for i=2,#path do
        local p,q=path[i-1],path[i]
        local dx,dy=(q.x-p.x)/(q.s-p.s),(q.y-p.y)/(q.s-p.s)
        local t=math.clamp((x-p.x)*dx+(y-p.y)*dy,0,q.s-p.s)
        local d=(x-p.x-t*dx)^2+(y-p.y-t*dy)^2
        if d<best then best,tx,ty,arc=d,dx,dy,p.s+t end
    end
    return math.sqrt(best),tx,ty,arc
end
local function laneSignal(a,x,y,dt)
    local path=a.leg.path
    local offset,tx,ty,arc=project(path,x,y)
    local prev=a.lane
    a.lane={x=x,y=y,drift=0}
    if offset>15 or not tx or not prev or dt<=0 then return end
    local dx,dy=x-prev.x,y-prev.y
    local ahead=tx*dx+ty*dy
    local lateral=tx*dy-ty*dx
    local x0,y0=sample(path,arc-10)
    local x1,y1=sample(path,arc+14)
    local ux,uy=unit(x1-x0,y1-y0)
    if ahead>dt*4 and ahead<dt*48 and math.abs(lateral)<ahead*0.42
        and tx*ux+ty*uy>0.994 and math.abs(lateral)>dt*0.38 then
        a.lane.drift=lateral+(if prev.drift*lateral>0 then prev.drift else 0)
        if math.abs(a.lane.drift)>0.52 then
            a.laneSide=if lateral>0 then 1 else 0
            a.laneTime=1.35
        end
    end
    a.laneTime=math.max(0,(a.laneTime or 0)-dt)
    if a.laneTime>0 then return a.laneSide end
end
local function updateSignal(a,x,y,dt)
    local b=a.leg.bend
    local side=nil
    if modes[modeIndex].signals then
        if a.leg.turn then
            if a.steering then side=if a.steering<0 then 1 else 0 end
        elseif b and b.approach then
            side=b.side
        else
            side=laneSignal(a,x,y,dt)
            signal(a,side)
            return
        end
    end
    a.lane=nil
    a.laneTime=0
    signal(a,side)
end

local function mission(v)
    return call("TASK::GET_ACTIVE_VEHICLE_MISSION_TYPE","h->u32",v)
end
local function stopPilot(msg)
    local a=pilot
    pilot=nil
    if a then signal(a,nil); releaseSteering(a); releaseCamera(a) end
    if a and a.sent and valid(a.v) then
        local ok,owned=pcall(function()
            local v,p=current()
            if v~=a.v or p~=a.p then return false end
            local m=mission(v)
            return driving(v) or m==4 or (a.sent and (not m or m==0))
        end)
        if ok and owned then
            local stopped=pcall(call,"TASK::_CLEAR_VEHICLE_TASKS_IMMEDIATELY","h->",a.v)
            if not stopped then vise.log("DriveHelper: autopilot abort failed") end
        end
    end
    held,armed,hint,cooldown=0,false,msg,1.6
    vise.log("DriveHelper: "..msg)
end
-- Slot 0 is the user waypoint. Sample real road points, including elevation.
local function lockRoute(a,x,y)
    local n=call("PATH::_GET_POINTS_COUNT_OF_ROUTE_IN_GPS_SLOT","i32->i32",0)
    if n<2 or n>15000 then return nil end
    local idx,out=buffer.create(16),buffer.create(16)
    local function point(i)
        buffer.writei32(idx,0,i)
        if not call("PATH::_GET_POINT_OF_ROUTE_IN_GPS_SLOT","i32,buf,buf->b",0,idx,out) then return end
        local px,py,pz=buffer.readf32(out,0),buffer.readf32(out,4),buffer.readf32(out,8)
        if math.abs(px)<100000 and math.abs(py)<100000 and pz>-250 and pz<2000 then
            return {x=px,y=py,z=pz}
        end
    end
    local last=point(n-1)
    if not last or length(last.x-a.x,last.y-a.y)>120 then return end
    local prev=point(0)
    if not prev or length(prev.x-x,prev.y-y)>90 then return end
    prev.s=0
    local path={prev}
    for i=1,n-1 do
        local p=if i==n-1 then last else point(i)
        if not p then return end
        local span=length(p.x-prev.x,p.y-prev.y)
        if span>320 then return end
        if span<0.25 then continue end
        p.s=prev.s+span
        table.insert(path,p)
        prev=p
    end
    if #path<2 or call("PATH::_GET_POINTS_COUNT_OF_ROUTE_IN_GPS_SLOT","i32->i32",0)~=n then return end
    vise.log(string.format("DriveHelper locked %d GPS points %.0f m",#path,prev.s))
    return {path=path,span=prev.s,goal=prev}
end

-- Keep arc lengths in metres from the original start, even in the local window.
local function window(a)
    local path=a.route.path
    local i=a.index
    while i<#path-1 and path[i+1].s<a.arc-24 do i+=1 end
    a.index=i
    local points={}
    for j=i,#path do
        table.insert(points,path[j])
        if path[j].s>a.arc+150 then break end
    end
    a.leg={path=points}
    a.refresh=a.arc+16
end

local function track(a,x,y,z)
    local path=a.leg.path
    local best,arc,tx,ty=math.huge,a.arc,0,0
    local limit=a.arc+math.clamp(length(x-a.lastX,y-a.lastY)+8,12,48)
    a.lastX,a.lastY=x,y
    for i=2,#path do
        local p,q=path[i-1],path[i]
        if p.s>limit then break end
        if q.s<a.arc-16 then continue end
        local dx,dy=(q.x-p.x)/(q.s-p.s),(q.y-p.y)/(q.s-p.s)
        local d=math.clamp((x-p.x)*dx+(y-p.y)*dy,math.max(0,a.arc-16-p.s),math.min(q.s,limit)-p.s)
        local dz=math.max(0,math.abs(z-p.z-(q.z-p.z)*d/(q.s-p.s))-3)
        local score=(x-p.x-d*dx)^2+(y-p.y-d*dy)^2+4*dz*dz
        if score<best then best,arc,tx,ty=score,p.s+d,dx,dy end
    end
    if best<100 then a.arc=math.max(a.arc,arc) end
    if a.arc>=a.refresh then window(a) end
    return math.sqrt(best),tx,ty
end

local function roadPoint(a,s)
    local x,y,z=sample(a.leg.path,s)
    return {x=x,y=y,z=z,s=s}
end

local function junction(a,offset,fx,fy)
    local b=a.bend
    -- Do not release an exit based solely on projected progress across a junction.
    if b and offset and a.arc>=b.s+8 and offset<6 and fx*b.ox+fy*b.oy>0.78 then
        a.passed=b.s+17
        a.bend=nil
        b=nil
    end
    if not b and a.arc>=a.nextScan then
        a.nextScan=a.arc+4
        local path=a.leg.path
        b=firstBend(path,a.arc+85,math.max(a.passed,a.arc-3))
        if b then
            local following=firstBend(path,b.s+42,b.s+17)
            local exit=math.min(a.route.span,b.s+32,if following then following.s-3 else math.huge)
            b.exit=roadPoint(a,exit)
            a.bend=b
            vise.log(string.format("DriveHelper branch %.1f exit %.1f %.1f",b.s,b.exit.x,b.exit.y))
        end
    end
    a.leg.bend=b
    if b then b.approach=b.s-a.arc<=35 and b.s-a.arc> -5 end
    a.target=if b then b.exit else a.goal
end
local function issue(a)
    local mode=modes[modeIndex]
    local speed,flags=cruise(mode,a.v),mode.flags
    local g=a.rejoin or a.target
    speed=math.min(speed,a.cap or speed,a.spacing or speed,
        if a.rejoin then mode.rejoin elseif a.bend and a.bend.approach then mode.turn else speed)
    vise.log(string.format("DriveHelper GPS destination %.1f %.1f %.1f, %.1f m/s",g.x,g.y,g.z,speed))
    call("TASK::_TASK_VEHICLE_AUTOPILOT_MISSION_COORS_TARGET","h,v3,f32,i32,i32,f32->",a.v,g.x,g.y,g.z,speed,flags,4,2.0)
    a.sent=true
    a.age=0
    a.confirmed=a.confirmed or false
    local reason=if a.rejoin then "rejoin" elseif a.cap then "arrival" elseif a.spacing then "spacing" elseif a.bend then "branch" else "cruise"
    vise.log(string.format("DriveHelper auto request %.1f m/s %s %s",speed,mode.name,reason))
end
-- Probe occupied space only. Never fetch nearby vehicle handles.
local function spacing(a,dt,reset,x,y,z,fx,fy,speed)
    local mode=modes[modeIndex]
    local previous=a.spacing
    if a.rejoin or a.cap or mode.distance<4 or a.spacingFailed then
        a.spacing=nil
        a.checkSpace=0
        return previous~=nil
    end
    a.checkSpace=if reset then 0 else (a.checkSpace or 0)-dt
    if a.checkSpace>0 then return false end
    a.checkSpace=0.5
    local limit=nil
    for d=mode.distance,4,-3 do
        local ok,occupied=pcall(call,"MISC::IS_POSITION_OCCUPIED","v3,f32,b,b,b,b,b,h,b->b",
            x+d*fx,y+d*fy,z,1.35,false,true,false,false,false,a.v,false)
        if not ok then
            a.spacingFailed=true
            vise.log("DriveHelper spacing disabled "..tostring(occupied))
            limit=nil
            break
        end
        if occupied then
            limit=math.max(2,math.floor(math.min(speed+1,cruise(mode,a.v))*d/mode.distance*0.85))
        end
    end
    if previous and limit and not reset and math.abs(previous-limit)<2 then limit=previous end
    a.spacing=limit
    return limit~=previous
end
local function pilotTick(dt)
    local toggle=press(AUTO_KEY)
    local style=main.driveTypes~=false and press(STYLE_KEY)
    if not pilot and not toggle then return false end
    local v,p=current()
    local wx,wy,wz=waypoint()
    if not pilot then
        if not v or not wx or kind(v)~="road" then return false end
        if driving(v) then stopPilot("AUTODRIVE ALREADY ACTIVE"); return true end
        local x,y=coords(v)
        if length(wx-x,wy-y)<45 then stopPilot("WAYPOINT TOO CLOSE"); return true end
        pilot={v=v,p=p,x=wx,y=wy,z=wz,stall=0}
        held,armed=0,false
        pilot.route=lockRoute(pilot,x,y)
        if not pilot.route then stopPilot("GPS ROUTE UNAVAILABLE"); return true end
        pilot.startX,pilot.startY=x,y
        pilot.goal=pilot.route.goal
        pilot.index,pilot.arc,pilot.nextScan,pilot.passed=1,0,0,0
        pilot.lastX,pilot.lastY=x,y
        window(pilot)
        junction(pilot)
        vise.log(string.format("DriveHelper mission start %.1f %.1f pin %.1f %.1f",x,y,wx,wy))
        issue(pilot)
        toggle=false
    end
    local a=pilot
    if toggle or takeover()
        or v~=a.v or p~=a.p or (wx and length(wx-a.x,wy-a.y)>3) then
        stopPilot("MANUAL CONTROL")
        return true
    end
    local x,y,z=coords(v)
    local g=a.goal
    local gap=length(g.x-x,g.y-y)
    local near=gap<45 and math.abs(z-g.z)<6
    if not wx and not (near and gap<30) then stopPilot("WAYPOINT CLEARED"); return true end
    a.canSkip=main.teleport~=false and wx~=nil and length(x-wx,y-wy)>=MIN_TRIP
    if not heldKey(KEY) then
        held,armed=0,true
    elseif armed and a.canSkip then
        held+=dt
        if held>=HOLD then
            local crew=seats(v)
            stopPilot("SWITCHING TO SKIP DRIVE")
            trip={v=v,p=p,crew=crew,kind="road",wx=wx,wy=wy,wz=wz,
                angle=math.atan2(wy-y,wx-x),time=0,i=0,prefetch=length(wx-x,wy-y)>2500}
            hint=nil
            return true
        end
    else
        held=0
    end
    a.age+=dt
    local m=mission(v)
    local flag=driving(v)
    if a.mission~=m then
        a.mission=m
        vise.log("DriveHelper mission type="..tostring(m).." autopilot="..tostring(flag))
    end
    if flag or m==4 or length(x-a.startX,y-a.startY)>2 then a.confirmed=true end
    if not a.confirmed and a.age>12 then stopPilot("AUTODRIVE UNAVAILABLE"); return true end
    if a.sent then
        if main.camera~=false then cameraTick(a,dt) end
        local speed=call("ENTITY::GET_ENTITY_SPEED","h->f32",v)
        local old,tx,ty=track(a,x,y,z)
        local before=a.target
        local braking=a.bend and a.bend.approach
        local fx,fy=call("ENTITY::GET_ENTITY_FORWARD_VECTOR","h->v3",v)
        junction(a,old,fx,fy)
        local dot=fx*tx+fy*ty
        local retarget=before~=a.target or (not braking and a.bend and a.bend.approach)
        a.trace=(a.trace or 0)-dt
        if a.trace<=0 then
            a.trace=1
            vise.log(string.format("DriveHelper track %.1f %.1f heading %.2f %.2f road %.2f %.2f offset %.1f gap %.1f speed %.1f",x,y,fx,fy,tx,ty,old,gap,speed))
        end
        local outside=old>12 or (old>7 and dot<0.25 and speed>3)
        a.off=if outside then (a.off or 0)+dt else 0
        if a.rejoin then
            a.recovery+=dt
            retarget=false
            if old<6 and dot>0.55 then
                a.rejoin=nil
                a.off=0
                retarget=true
                vise.log("DriveHelper original route resumed")
            elseif a.recovery>25 or old>110 then
                stopPilot("REJOIN FAILED - MANUAL CONTROL")
                return true
            end
        elseif a.off>=0.45 then
            a.rejoin=if a.bend and a.bend.s-a.arc<40 then a.bend.exit else roadPoint(a,math.min(a.arc+28,a.route.span))
            a.recovery=0
            retarget=true
            vise.log(string.format("DriveHelper rejoin %.1f %.1f at %.1f",a.rejoin.x,a.rejoin.y,a.arc))
        end
        local aligned=fx*(g.x-x)+fy*(g.y-y)>gap*0.65
        local slow=false
        local detour=a.rejoin~=nil or a.route.span-a.arc>gap+24 or old>12
        if near and not detour and (aligned or gap<5) then
            if settle(v,gap,speed,dt) then stopPilot("ARRIVED"); return true end
            local cap=arrivalSpeed(gap)
            if cap<(a.cap or math.huge) then a.cap=cap; slow=true end
        elseif a.cap and (gap>50 or detour) then
            a.cap=nil; slow=true
        end
        if style then
            modeIndex=modeIndex%#modes+1
            vise.log("DriveHelper style "..modes[modeIndex].name)
        end
        local changed=spacing(a,dt,style,x,y,z,fx,fy,speed)
        if style or slow or retarget or changed then issue(a) end
        updateSignal(a,x,y,dt)
    end
    a.stall=if call("ENTITY::GET_ENTITY_SPEED","h->f32",v)<0.6 then a.stall+dt else 0
    if a.stall>90 then stopPilot("VEHICLE STOPPED"); return true end
    hint=modes[modeIndex].name
    return true
end

local hidden=false
local roadHint=false
-- Observe the existing task. Never claim it, replace it or clear it.
local partner
local function passengerTick(dt)
    local v,p=current(true)
    if not v or not driving(v) or call("TASK::_GET_CAR_AUTOPILOT_STATE","h->i32",v)~=2 then return false end
    local d=call("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",v,-1)
    if not valid(d) or d==p or kind(v)~="road" then return false end
    if not partner or partner.v~=v or partner.d~=d then
        partner={v=v,d=d,index=0}
        vise.log("DriveHelper passenger autopilot detected")
    end
    held,armed,poll=0,false,0
    if press(STYLE_KEY) then
        partner.index=partner.index%(#modes+1)+1
        if partner.index>#modes then partner.index=0 end
        partner.elapsed,partner.nextSend,partner.sample=0,0,0
    end
    if partner.index>0 then
        local m=modes[partner.index]
        local elapsed=partner.elapsed
        partner.kmh=math.floor(call("ENTITY::GET_ENTITY_SPEED","h->f32",v)*3.6+0.5)
        if elapsed>=partner.sample then
            vise.log("DriveHelper partner "..m.name.." t="..partner.sample.." km/h="..partner.kmh)
            partner.sample+=1
        end
        if elapsed>=10 then
            partner.index=0
        elseif elapsed>=partner.nextSend then
            partner.nextSend+=0.1
            call("TASK::SET_DRIVE_TASK_DRIVING_STYLE","h,u32->",d,m.flags)
            call("TASK::SET_DRIVE_TASK_CRUISE_SPEED","h,f32->",d,cruise(m,v))
        end
        partner.elapsed+=dt
    end
    hint="AUTODRIVE: PARTNER"
    return true
end
local function tick(dt)
    updatePad()
    dt=math.clamp(dt,0,0.1)
    local flags=call("MISC::_GET_PAUSE_STATE_FLAGS","->i32")
    hidden=bit32.band(flags,3)~=0 or (not call("CAMERA::IS_GAMEPLAY_CAM_RENDERING","->b")
        and not (pilot and (pilot.cine or pilot.requested or call("CAMERA::IS_CINEMATIC_CAM_RENDERING","->b"))))
    if trip then return advance(trip,dt) end
    alpha=math.max(0,alpha-dt/0.45)
    if arrival then
        if takeover() then return releaseArrival("MANUAL CONTROL",false) end
        if not hidden and alpha<=0 then approach(dt) end
        return
    end
    if not hidden and not pilot and main.partnerTest==true and main.autodrive~=false and main.driveTypes~=false then
        if passengerTick(dt) then return end
        if partner then partner=nil; hint=nil; poll=0 end
    end
    if hidden then
        held,armed,poll=0,false,0
        return
    end
    if main.autodrive~=false and pilotTick(dt) then return end
    if main.teleport==false and main.autodrive==false then return end
    cooldown-=dt
    if cooldown>0 then return end
    local down=main.teleport~=false and heldKey(KEY)
    poll-=dt
    if poll>0 and not down and held==0 then return end
    poll=0.16
    local v,p=current()
    if v~=active then active,armed,held=v,false,0 end
    hint=nil
    if not v then return end
    local k=kind(v)
    roadHint=k=="road"
    if not k or (not roadHint and main.teleport==false) then return end
    local wx,wy,wz=waypoint()
    if not wx then held,armed=0,false; return end
    local x,y=coords(v)
    if length(wx-x,wy-y)<MIN_TRIP then
        if main.autodrive~=false and roadHint and length(wx-x,wy-y)>=45 then hint="AUTO" end
        held,armed=0,false
        return
    end
    if main.teleport==false then hint="AUTO"; return end
    hint="READY"
    if not down then held,armed=0,true; return end
    if not armed then return end
    held+=dt
    if held>=HOLD then
        trip={v=v,p=p,crew=seats(v),kind=k,wx=wx,wy=wy,wz=wz,
            angle=math.atan2(wy-y,wx-x),time=0,i=0,prefetch=k~="boat" and length(wx-x,wy-y)>2500}
        held,armed,hint=0,false,nil
    end
end

local Draw=require("ui_kit_draw")
local white={252,251,249,1}
local ink={18,17,22,1}
local shadow={0,0,0,0.96}
local function labels(text,right,y,cap,face)
    local opts={face=face,size=Draw.cap_size(cap,face),capline=true,align="right",color=shadow,tracking=0.45}
    Draw.text(text,right+1.5,y+2,opts)
    Draw.text(text,right-1,y-0.8,opts)
    opts.color=white
    Draw.text(text,right,y,opts)
end
local function row(x,y,label,key,progress)
    labels(label,x-12,y+5,21,"condensed")
    Draw.round_rect(x-1,y,33,33,5,shadow)
    Draw.round_rect(x,y,31,31,4,white)
    Draw.text(key,x+15.5,y+8.5,{face="heavy",size=Draw.cap_size(14,"heavy"),capline=true,align="center",color=ink})
    if progress and progress>0 then
        Draw.rect(x,y+34,31,3,shadow)
        Draw.rect(x,y+34,31*math.min(1,progress),3,white)
    end
end
local meter
local function measure(v,dt,speed)
    if not meter or meter.v~=v then
        meter={v=v,t=0,metres=0,c=buffer.create(32),l=buffer.create(32)}
    end
    local m=meter
    if (not feature("range") and not feature("consumption")) or m.disabled then return end
    m.clock=(m.clock or 0)+dt
    if speed<1 or dt>0.5 then m.samples={}; m.rate=nil end
    m.metres+=speed*math.clamp(dt,0,0.1)
    m.t-=dt
    if m.t>0 then return end
    m.t=0.5
    local ok=pcall(call,"VEHICLE::_GET_VEHICLE_PETROL_CAPACITY_AND_LEVEL","h,buf,buf->",v,m.c,m.l)
    if not ok then m.disabled=true; m.rate=nil; m.label=nil; return end
    local c,l=buffer.readf32(m.c,0),buffer.readf32(m.l,0)
    if not m.logged then
        vise.log(string.format("DriveHelper fuel capacity %.4f level %.4f",c,l))
        m.logged=true
    end
    if not (c>0.01 and c<100000 and l>=0 and l<=c*1.001) then
        m.rate=nil; m.label=nil; m.start=nil; return
    end
    if not m.start or c~=m.capacity or l>m.last+0.00001 then
        m.start,m.capacity,m.metres=l,c,0
        m.samples={}
        m.changed=false
        m.rate=nil
    end
    if feature("consumption") and speed>=1 then
        local h=m.samples
        table.insert(h,{time=m.clock,metres=m.metres,level=l,speed=speed})
        while #h>1 and h[2].time<=m.clock-5 do table.remove(h,1) end
        local first=h[1]
        local distance=m.metres-first.metres
        local elapsed=m.clock-first.time
        local litres=first.level-l
        if litres>0 then m.changed=true end
        m.rate=nil
        if elapsed>=2 and distance>=15 and litres>=0 and m.changed then
            local rate=litres*100000/distance
            m.rate=string.format("%.1f L/100 KM",rate)
            if m.clock>=(m.report or 0) then
                vise.log(string.format("DriveHelper consumption %.4f L / %.1f m, %.1f -> %.1f km/h, %s",litres,distance,first.speed*3.6,speed*3.6,m.rate))
                m.report=m.clock+5
            end
        end
    end
    m.last=l
    local used=m.start-l
    m.low=l/c<=lowFuel
    local percent=string.format("FUEL %.0f%%",100*l/c)
    m.label=percent
    if m.metres>=150 and used>=c*0.0005 then
        local km=m.metres*l/used/1000
        if km<10000 then
            m.label=string.format("RANGE ~%.1f KM",km)
            if feature("showFuelPercent") then m.label..=" | "..percent end
        end
    end
end
-- Anchor in screen percentages. Per-line offsets use the UI kit's 1080-unit canvas.
local layout=if type(main.meterPosition)=="table" then table.clone(main.meterPosition) else {}
local function centered(label,y,size,color,line)
    local offset=if type(layout[line])=="table" then layout[line] else {}
    local width=Draw.width()
    local x=width*number(layout.x,50,0,100)/100+number(offset.x,0,-5000,5000)
    y=1080*number(layout.y,76,0,100)/100+(y-963)+number(offset.y,0,-1080,1080)
    x=math.clamp(x,0,width)
    y=math.clamp(y,0,1080-size-3)
    local opts={face="condensed",size=Draw.cap_size(size,"condensed"),capline=true,align="center",color=shadow}
    Draw.text(label,x+2,y+2,opts)
    opts.color=color
    Draw.text(label,x,y,opts)
end
local function speedHud(dt)
    local p=call("PLAYER::PLAYER_PED_ID","->h")
    if not valid(p) then meter=nil; return end
    local v=call("PED::GET_VEHICLE_PED_IS_USING","h,b->h",p,false)
    if not valid(v) or call("ENTITY::IS_ENTITY_DEAD","h->b",v) then meter=nil; return end
    local speed=call("ENTITY::GET_ENTITY_SPEED","h->f32",v)
    measure(v,dt,speed)
    if feature("speedometer") then centered(string.format("%.0f KM/H",speed*3.6),963,33,white,"speed") end
    if feature("range") and meter.label then centered(meter.label,1009,18,if meter.low then {255,148,42,255} else white,"range") end
    if meter.rate then centered(meter.rate,if not feature("range") then 1009 else 1038,17,white,"consumption") end
end
local lastSource
-- Hide only the overlay. Keep the vehicle task and manual takeover running.
local wheelTime=0
local wheelActions={
    0xF72F6DE8,0x970EED9E, -- show / switch character
    0xCD5E4FF4,0x22E0F7E7,0x9785CE13, -- radio power / next / previous
    0x46493F28,0xB8CF12DE,0xAC4BD4F1, -- audio selection and radial menu
}
local function wheelActive(dt)
    wheelTime=math.max(0,wheelTime-dt)
    local down=input.is_key_down
    if down(0x25) or down(0x27) or down(0x09)
        or call("STREAMING::IS_PLAYER_SWITCH_IN_PROGRESS","->b") then
        wheelTime=0.55
    else
        for _,action in ipairs(wheelActions) do
            if call("PAD::IS_CONTROL_PRESSED","i32,u32->b",0,action) then
                wheelTime=0.55
                break
            end
        end
    end
    return wheelTime>0
end
local function prompts(dt)
    local suppressed=not hidden and not trip and wheelActive(dt)
    Draw.begin_frame(dt)
    if suppressed then Draw.end_frame(); return end
    if not hidden and not trip and alpha<=0.1 then
        local ok,err=pcall(speedHud,dt)
        if not ok and lastSource~="meterError" then vise.log("DriveHelper meter "..tostring(err)); lastSource="meterError" end
    end
    if main.prompts~=false and not hidden and not trip and hint and alpha<=0.1 then
        local source=Draw.backend().."/"..Draw.font_source()
        if source~=lastSource then vise.log("DriveHelper HUD "..source); lastSource=source end
        local x=Draw.width()-math.max(44,Draw.width()*0.036)-31
        local y=1080-62-31
        local function add(label,key,progress)
            if modified then
                local mod=modifier
                local family=input.pad_type()
                if mod=="LB" and (family=="dualshock" or family=="dualsense") then mod="L1" end
                local direction=string.gsub(buttons[key],"DPAD_","")
                label=label.."  "..mod.." + "..direction
                labels(label,x+31,y+5,19,"condensed")
                if progress then Draw.rect(x-135,y+32,166*math.clamp(progress,0,1),3,white) end
            else
                row(x,y,label,key,progress)
            end
            y-=51
        end
        if pilot then
            if main.camera~=false then add("CAMERA VIEW: "..(pilot.view or "NORMAL"),VIEW_KEY) end
            if main.driveTypes~=false then add("DRIVETYPE: "..modes[modeIndex].name,STYLE_KEY) end
        end
        if partner and hint=="AUTODRIVE: PARTNER" then
            add(if partner.index==0 then "DRIVETYPE: IDLE" else "TEST "..modes[partner.index].name.." "..partner.kmh.." KM/H",STYLE_KEY)
        elseif pilot or (main.autodrive~=false and roadHint and (hint=="READY" or hint=="AUTO")) then
            add(if pilot and pilot.rejoin then "AUTODRIVE: REJOINING" elseif pilot and pilot.confirmed then "AUTODRIVE: ON" elseif pilot then "AUTODRIVE: STARTING" else "AUTODRIVE: OFF",AUTO_KEY)
        end
        if hint=="READY" or (pilot and pilot.canSkip) then
            add("SKIP DRIVE (HOLD)",KEY,held/HOLD)
        elseif not pilot and hint~="AUTO" then
            labels(hint,x+31,y+5,19,"condensed")
        end
    end
    Draw.end_frame()
end

-- VISE UI Kit, optional. A saved override only applies while its file value matches.
local function createSettings(UI)
    local key=if type(config.menuKey)=="string" then config.menuKey else "F7"
    local storeKey="driveHelperSettings1"
    local saved=vise.storage.get(storeKey)
    if type(saved)~="table" then saved={} end
    local tabs,fields={},{}
    local function tab(name)
        local rows={}
        table.insert(tabs,{name=name,rows=rows})
        return rows
    end
    local function field(rows,id,label,base,apply,lo,hi,step,help,choices)
        local old=saved[id]
        local value=base
        if type(old)=="table" and old.base==base and type(old.value)==type(base) then
            value=old.value
            if type(base)=="number" then value=number(value,base,lo,hi) end
        end
        local entry={base=base,value=value,apply=apply}
        fields[id]=entry
        apply(value)
        local function set(v) entry.value=v end
        if choices then
            table.insert(rows,UI.choice(label,choices,value,function(_,i) set(i) end,{desc=help}))
        elseif type(base)=="boolean" then
            table.insert(rows,UI.toggle(label,value,set,{desc=help}))
        else
            table.insert(rows,UI.slider(label,{min=lo,max=hi,step=step or 1,value=value,desc=help},set))
        end
        rows[#rows].id=id
    end
    local general=tab("Driving")
    local hud=tab("HUD")
    local keys=tab("Keys")
    local function switch(rows,id,label)
        local base=if id=="controller" then main.controller==true else feature(id)
        field(rows,id,label,base,function(v) main[id]=v end)
    end
    switch(general,"autodrive","AutoDrive")
    switch(general,"teleport","Skip Drive")
    switch(general,"arrivalDrive","Drive after teleport")
    switch(general,"driveTypes","Profile switching")
    switch(general,"camera","Camera switching")
    switch(general,"controller","Controller support")
    local names={}
    for i,m in ipairs(modes) do names[i]=m.name end
    local profileKey="default."..table.concat(names,".")
    field(general,profileKey,"Starting profile",modeIndex,function(v) modeIndex=v end,1,#modes,1,
        "Use I during AutoDrive to change the current profile.",names)
    switch(hud,"prompts","Button prompts")
    switch(hud,"speedometer","Speedometer")
    switch(hud,"range","Estimated range")
    switch(hud,"showFuelPercent","Fuel percentage with range")
    switch(hud,"consumption","Consumption")
    field(hud,"lowFuel","Low fuel (%)",lowFuel*100,function(v) lowFuel=v/100 end,0,100)
    for _,axis in ipairs({"x","y"}) do
        field(hud,"anchor."..axis,if axis=="x" then "Horizontal (%)" else "Vertical (%)",
            number(layout[axis],if axis=="x" then 50 else 76,0,100),
            function(v) layout[axis]=v end,0,100,1,"Smaller values move the HUD left or up.")
    end
    for _,line in ipairs({"speed","range","consumption"}) do
        layout[line]=if type(layout[line])=="table" then table.clone(layout[line]) else {}
        for _,axis in ipairs({"x","y"}) do
            local limit=if axis=="x" then 5000 else 1080
            field(hud,line.."."..axis,line.." offset "..string.upper(axis),number(layout[line][axis],0,-limit,limit),
                function(v) layout[line][axis]=v end,-limit,limit,2,"Offset in UI units. Screen height is 1080.")
        end
    end
    local alphabet={}
    for letter in string.gmatch("BCEGHIJKLMNOPQRTUVXYZ",".") do table.insert(alphabet,letter) end
    local original={KEY,AUTO_KEY,STYLE_KEY,VIEW_KEY}
    local map={}
    for i,label in ipairs({"Skip Drive","AutoDrive","Driving profile","Camera"}) do
        field(keys,"key"..i,label,table.find(alphabet,original[i]) or 1,function(v) map[i]=alphabet[v] end,
            1,#alphabet,1,"Choose four different keys. Duplicate keys restore file bindings.",alphabet)
    end
    local function remap()
        local seen={}
        for _,k in ipairs(map) do
            if seen[k] then
                map=table.clone(original)
                for i,k0 in ipairs(original) do fields["key"..i].value=table.find(alphabet,k0) end
                vise.log("DriveHelper duplicate keys - restored file bindings")
                break
            end
            seen[k]=true
        end
        KEY,AUTO_KEY,STYLE_KEY,VIEW_KEY=table.unpack(map)
        buttons={[KEY]=pad.skip or "DPAD_DOWN",[AUTO_KEY]=pad.autodrive or "DPAD_UP",
            [STYLE_KEY]=pad.drivetype or "DPAD_RIGHT",[VIEW_KEY]=pad.camera or "DPAD_LEFT"}
    end
    remap()
    for i,m in ipairs(modes) do
        local rows=tab(m.name)
        local prefix=tostring(i).."."..m.name.."."
        field(rows,prefix.."speed","Max speed (km/h)",if m.top then 0 else m.speed*3.6,
            function(v) m.top=v==0; if v>0 then m.speed=v/3.6 end end,0,600,1,"Zero requests the vehicle's top speed.")
        field(rows,prefix.."turn","Turn speed (km/h)",m.turn*3.6,function(v) m.turn=v/3.6 end,1,600)
        field(rows,prefix.."rejoin","Rejoin speed (km/h)",m.rejoin*3.6,function(v) m.rejoin=v/3.6 end,1,600)
        field(rows,prefix.."distance","Spacing (m)",m.distance,function(v) m.distance=v end,0,40,1,"0 to 3 disables the extra check.")
        field(rows,prefix.."signals","Indicators",m.signals,function(v) m.signals=v end)
        for _,item in ipairs({{"laneChanges","Lane changes"},{"stopAtLights","Stop at lights"},
            {"stopForCars","Stop for vehicles"},{"stopForPeds","Stop for pedestrians"},
            {"shoulder","Allow shoulder"},{"oncoming","Allow opposing lane"},{"shortcuts","Allow shortcuts"}}) do
            local bit=bits[item[1]]
            field(rows,prefix..item[1],item[2],bit32.band(m.flags,bit)~=0,function(v)
                m.flags=if v then bit32.bor(m.flags,bit) else bit32.band(m.flags,bit32.bnot(bit))
            end)
        end
    end
    local function commit(reset)
        local changes={}
        for id,f in pairs(fields) do
            if reset then f.value=f.base end
            if reset or id~=profileKey or f.value~=f.previous then f.apply(f.value) end
            f.previous=f.value
        end
        remap()
        for id,f in pairs(fields) do
            if f.value~=f.base then changes[id]={base=f.base,value=f.value} end
        end
        local ok=vise.storage.set(storeKey,changes)
        vise.log(if ok then "DriveHelper settings saved" else "DriveHelper settings active for this session only")
        hint=nil; poll=0; held=0; armed=false; partner=nil
        if meter and not feature("consumption") then meter.rate=nil end
    end
    fields[profileKey].previous=fields[profileKey].value
    local reset=false
    table.insert(general,UI.action("Restore file settings",function()
        UI.confirm("DriveHelper","Discard all menu changes and restore the config file?",function(yes)
            if yes then reset=true; UI.close_all() end
        end)
    end,{desc="Clears only DriveHelper menu overrides."}))
    local page=UI.page({title="DriveHelper",tabs=tabs,on_close=function() commit(reset) end})
    -- Keep the UI Kit's input and state, but stay within its 360-sprite budget.
    local peak=0
    function page:draw(top)
        local gamepad=main.controller==true and input.pad_connected and input.pad_connected()
        local G=UI.look.page
        local left=G.title_x
        local right=Draw.width()-left
        local pink={252,140,183,1}
        local muted={205,206,222,1}
        local function text(label,x,y,cap,align,color,limit)
            Draw.text(label,x,y,{face="condensed",size=Draw.cap_size(cap,"condensed"),
                color=color or white,capline=true,align=align or "left",tracking=0.3,max_width=limit})
        end
        local function width(label,cap)
            return Draw.measure(label,Draw.cap_size(cap,"condensed"),"condensed",0.3)
        end
        local function badge(label,x,y,w)
            Draw.rect(x,y,w,26,white)
            Draw.text(label,x+w/2,y+6,{face="heavy",size=Draw.cap_size(14,"heavy"),
                capline=true,align="center",color=ink})
        end
        UI.parts.backdrop(true)
        local title=string.upper(self.title)
        text(title,left,32,28)
        text("by djsanttu",left+width(title,28)+16,43,16,"left",muted)
        local bottom=math.min(G.hints_cap_top,1016)
        text("v"..VERSION,left,bottom,16,"left",muted)
        if top then
            local items=if gamepad then {{"LB / RB","TABS"},{"D-PAD","MOVE"},{"A","SELECT"},{"B","SAVE & CLOSE"}}
                else {{"Q / E","TABS"},{"UP / DOWN","MOVE"},{"LEFT / RIGHT","ADJUST"},{"ENTER","SELECT"},{"BACKSPACE","SAVE & CLOSE"}}
            local x,y=right,bottom
            for i=#items,1,-1 do
                local button,label=items[i][1],items[i][2]
                local w=Draw.measure(button,Draw.cap_size(14,"heavy"),"heavy",0)+18
                local span=width(label,16)+10+w
                if x-span<left+105 then x=right; y-=36 end
                text(label,x,y,16,"right")
                badge(button,x-span,y-5,w)
                x-=span+24
            end
        end
        local edge=math.min(right,left+1120)
        badge(if gamepad then "LB" else "Q",left,87,38)
        badge(if gamepad then "RB" else "E",edge-38,87,38)
        local n=math.min(#self.tabs,7)
        local first=math.clamp(self.tab-math.floor(n/2),1,#self.tabs-n+1)
        local pitch=(edge-left-100)/n
        for i=first,first+n-1 do
            local x=left+50+(i-first)*pitch
            local selected=i==self.tab
            Draw.rect(x,80,pitch-4,40,if selected then white else {51,51,70,0.94})
            text(string.upper(self.tabs[i].name),x+(pitch-4)/2,91,18,"center",
                if selected then ink else white,pitch-14)
        end
        local list=self.tabs[self.tab].list
        local rows=list.rows
        local at=list.selected or 1
        local count=math.min(7,#rows)
        list.first=math.clamp(list.first or 1,math.max(1,at-count+1),math.min(at,#rows-count+1))
        local w=math.min(edge-left-28,950)
        local y=163
        for i=list.first,list.first+count-1 do
            local row=rows[i]
            local selected=i==at
            local value=""
            if row.kind=="toggle" then value=if row.value then "ON" else "OFF"
            elseif row.kind=="choice" then value=tostring(row.options[row.index] or "")
            elseif row.kind=="slider" then value=string.format("%.1f",row.value):gsub("%.0$","") end
            if selected then UI.parts.highlight(left,y,w,64)
            else Draw.rect(left,y+63,w,1,{175,176,197,0.55}) end
            local color=if selected then ink else white
            text(row.label,left+18,y+21,21,"left",color,w*0.68)
            text(value,left+w-20,y+21,21,"right",if selected then ink elseif row.kind=="toggle" and row.value then pink else white,w*0.27)
            if row.kind=="slider" then
                local fraction=math.clamp((row.value-row.min)/(row.max-row.min),0,1)
                Draw.rect(left+w*0.56,y+30,w*0.27,4,{98,96,110,1})
                Draw.rect(left+w*0.56,y+30,w*0.27*fraction,4,pink)
            end
            y+=66
        end
        if #rows>count then UI.parts.scrollbar(left+w+12,163,count*66,list.first,count,#rows) end
        text(at.." / "..#rows,left+w,y+15,16,"right",muted)
        local desc=rows[at].desc
        if desc and Draw.count()<295 then text(desc,left,y+15,16,"left",muted,w-125) end
        if Draw.count()>peak then
            peak=Draw.count()
            vise.log("DriveHelper menu peak "..peak.." sprites")
        end
    end
    local tail=0
    return function(dt,shutdown)
        if shutdown then UI.close_all(); return end
        local showing=UI.busy()
        if input.just_pressed(key) then
            if showing then UI.close_all()
            elseif not trip and not arrival and alpha<=0 and bit32.band(call("MISC::_GET_PAUSE_STATE_FLAGS","->i32"),3)==0 then
                if pilot then stopPilot("MANUAL CONTROL") end
                reset=false
                for _,section in ipairs(page.tabs) do
                    for _,row in ipairs(section.list.rows) do
                        if row.id and fields[row.id] then section.list:set_value(row.id,fields[row.id].value) end
                    end
                end
                page:open()
                vise.log("DriveHelper settings opened")
            end
        end
        if showing or UI.busy() then tail=0.25 end
        if tail>0 then
            tail-=dt
            UI.tick(dt)
            return true
        end
        return false
    end
end
local settings
if vise.storage and config.menuKey~=false then
    local ok,result=pcall(function() return createSettings(require("ui_kit")) end)
    if ok then settings=result; vise.log("DriveHelper settings ready "..tostring(config.menuKey or "F7"))
    else vise.log("DriveHelper settings unavailable "..tostring(result)) end
end

vise.on_tick(function(dt)
    if main.enabled==false then return end
    if settings then
        local success,handled=pcall(settings,dt,false)
        if not success then
            vise.log("DriveHelper menu error "..tostring(handled))
            pcall(settings,0,true)
            settings=nil
        elseif handled then return end
    end
    local ok,err=pcall(tick,dt)
    if not ok then
        if arrival then releaseArrival("APPROACH ERROR",true) end
        vise.log("DriveHelper: "..tostring(err))
        if pilot then stopPilot("AUTODRIVE ERROR") else finish("TRAVEL CANCELLED") end
    end
    local drawn,why=pcall(prompts,dt)
    if not drawn and lastSource~="failed" then
        vise.log("DriveHelper HUD error "..tostring(why))
        lastSource="failed"
    end
end)
vise.on_unload(function()
    if settings then pcall(settings,0,true) end
    if arrival then releaseArrival("MANUAL CONTROL",false) end
    if pilot then stopPilot("AUTODRIVE STOPPED") end
    if trip then finish("SCRIPT STOPPED") end
end)

ui.on_hud(function()
    if not trip and alpha<=0 then return end
    local w,h=ui.viewport_size()
    if w<300 or h<150 then return end
    if alpha>0 then ui.draw_rect(0,0,w,h,0,0,0,alpha,0) end
    if trip then
        local x,y=w*0.965-234,h*0.90-42
        local label=if trip.moved then "LOADING SCENERY" elseif trip.frozen then "LOADING AREA" else "FINDING A ROUTE"
        ui.draw_rect(x,y,234,42,0.035,0.045,0.055,0.94,6)
        ui.draw_text(x+14,y+12,label,1,1,1,1)
        for i=0,11 do
            local a=(i+math.floor(trip.time*14))*math.pi/6
            ui.draw_rect(x+208+9*math.cos(a),y+19+9*math.sin(a),3,3,1,1,1,(i+1)/12,1.5)
        end
        return
    end
end)
vise.log("DriveHelper "..VERSION.." loaded | "..table.concat({KEY,AUTO_KEY,STYLE_KEY,VIEW_KEY}," "))
