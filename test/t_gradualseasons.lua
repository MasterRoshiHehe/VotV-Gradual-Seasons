-- Offline test for Gradual Seasons main.lua with a mocked UE4SS + game. Run: lua5.4 test/t_gradualseasons.lua Scripts/main.lua
local MAIN = arg[1] or "Scripts/main.lua"
local tmp = os.tmpname(); os.remove(tmp); os.execute("mkdir -p " .. tmp .. "/VotV")
local pass, fail = 0, 0
local function check(name, cond) if cond then pass = pass + 1 else fail = fail + 1; io.stderr:write("FAIL " .. name .. "\n") end end
local real_getenv = os.getenv
os.getenv = function(k) if k == "LOCALAPPDATA" then return tmp end return real_getenv(k) end
local real_open = io.open
io.open = function(p, m) return real_open((p:gsub("\\", "/")), m) end
local logs = {}
print = function(s) logs[#logs + 1] = s end
local function logged(pat) for _, l in ipairs(logs) do if l:find(pat, 1, true) then return true end end return false end

local O = {}; O.__index = O
local function obj(name, t) t = t or {}; t._name = name; return setmetatable(t, O) end
function O:IsValid() return not self.dead end
function O:GetFullName() return self._name end
function O:GetFName() local n = self._name; return { ToString = function() return n end } end

local meshes = {}
for _, n in ipairs({ "pine2_summer", "pine2_autumn", "pine2_snow", "pine2_spring" }) do meshes[n] = obj(n) end
local comps = {}
local ncomp = 0
local function newcomp(m, ninst)
    ncomp = ncomp + 1
    local c = obj("hism" .. ncomp, { StaticMesh = m and meshes[m] or nil, inst = {}, InstanceStartCullDistance = 1, InstanceEndCullDistance = 2 })
    for i = 1, (ninst or 0) do c.inst[i] = { Translation = { X = i, Y = 0, Z = 0 }, Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Scale3D = { X = 1, Y = 1, Z = 1 } } end
    function c:SetMobility(v) self.mob = v end
    function c:SetStaticMesh(x) self.StaticMesh = x end
    function c:GetInstanceCount() return #self.inst end
    function c:GetInstanceTransform(i, t, ws) local s0 = self.inst[i + 1]; t.Translation = s0.Translation; t.Rotation = s0.Rotation; t.Scale3D = s0.Scale3D; return true end
    function c:AddInstanceWorldSpace(t) self.inst[#self.inst + 1] = t; return #self.inst - 1 end
    function c:UpdateInstanceTransform(i, t) self.inst[i + 1] = t; return true end
    function c:MarkRenderStateDirty() end
    function c:SetCullDistances() end
    function c:GetCollisionProfileName() return "x" end
    function c:SetCollisionProfileName() end
    return c end
comps = { newcomp("pine2_summer", 40), newcomp("pine2_summer", 25) }
local ifa = obj("ifa")
function ifa:AddComponentByClass() local c = newcomp(nil, 0); comps[#comps + 1] = c; return c end
function ifa:K2_GetComponentsByClass() local arr = { GetArrayNum = function() return #comps end }
    -- like UE4SS 1.3.2 in game: elements are RemoteUnrealParam wrappers (:get() gives the component)
    return setmetatable(arr, { __index = function(_, i) local c = comps[i]; if not c then return nil end
        return { get = function() return c end } end }) end

local REAL = 1  -- game's real-date weekly pick (autumn)
local rules = { enablePermanentSeason_34_91867AC94AFC6F69138000922C46EE6C = false,
    permanentSeason_5_25DDA26D4DCFE7B671B7EBB4683CADD8 = 0, weeklySeason_66_BB921D484B8DE14E2FB16382BB12E686 = true }
local gi = obj("gi", { gameRules = rules, folderSlotName = { ToString = function() return "Actually playing the game" end }, loadedSlotName = { ToString = function() return "" end } })
local slot = obj("slot", { savedtime = { X = 0, Y = 0, Z = 0 } })
local calls = 0
local gm = obj("mainGamemode_C_0", { GameInstance = gi, save_slot = slot, isChristmas = false, currentSeason = REAL })
local PINE = { [0] = "pine2_summer", "pine2_autumn", "pine2_snow", "pine2_spring" }
gm["Update Season"] = function(self, upd)
    calls = calls + 1
    self.currentSeason = rules.enablePermanentSeason_34_91867AC94AFC6F69138000922C46EE6C and rules.permanentSeason_5_25DDA26D4DCFE7B671B7EBB4683CADD8 or REAL
    if self.isChristmas then self.currentSeason = 2 end
    for _, c in ipairs(comps) do if c.StaticMesh == meshes.pine2_summer then c.StaticMesh = meshes[PINE[self.currentSeason]] end end
    if HOOKFN then local me = self; HOOKFN({ get = function() return setmetatable({}, { __index = me, __newindex = me }) end }) end
end
local world = { gm }
function O:GetAddress() return "addr:" .. self._name end
-- like UE4SS: a NEW wrapper for the same object on every FindAllOf call
local function wrap(g) return setmetatable({}, { __index = g, __newindex = g }) end
FindAllOf = function(cls) if cls == "autumnLeafSpawner_C" then return { leaf } end if cls == "prop_sled_C" then return { sled } end if cls == "indoorAmbienceMaster_C" then return { amb } end if cls == "mainGamemode_C" then local out = {}; for i, g in ipairs(world) do out[i] = wrap(g) end return out end if cls == "InstancedFoliageActor" then return { ifa } end end
StaticFindObject = function(p) for n, m in pairs(meshes) do if p:find(n .. "." .. n, 1, true) then return m end end return obj(p) end
FName = function(n) return n end
-- daynightCycle weather (as in the dumps: isSnow via intComs_triggerSnow, rain via setRainProperties)
function O:intComs_triggerSnow(v) self.isSnow = v; self.snowCalls = (self.snowCalls or 0) + 1 end
function O:setRainProperties(on, str, l, d, w) self.isRaining = on; if on then self.rainStrength = str; self.rainDeactivateChance = d end end
function O:SetActorTickInterval(v) self.tickInterval = v end
-- game's updateLandscapeVT: snowness 0/1 from currentSeason, then RVT Invalidate (counted)
VT = 0
function O:updateLandscapeVT() VT = VT + 1; if MPCV_REF then MPCV_REF.snowness = (self.currentSeason == 2) and 1 or 0 end end
function O:SetActorTickEnabled(v) self.tickOn = v end
function O:SetPhysMaterialOverride(m) self.physmat = m end
leaf = obj("leaf1", { frequency = 1 }); sled = obj("sled1", { bottom = obj("bottom") }); amb = obj("amb1")
local REVERB = {}
local gps = obj("gps"); function gps:DeactivateReverbEffect() REVERB.off = true end; function gps:ActivateReverbEffect(c, rv, tag, prio, vol, fade) REVERB.on = rv and rv._name end
local MPCV = {}; MPCV_REF = MPCV
local kml = obj("kml"); function kml:SetScalarParameterValue(ctx, coll, name, v) MPCV[name] = v end
local oldSFO = StaticFindObject
StaticFindObject = function(p) if p:find("KismetMaterialLibrary") then return kml end if p:find("GameplayStatics") then return gps end return oldSFO(p) end
gm.daynightCycle = obj("dnc", { Day = 0, MaxTime = 4500 })
local loop
LoopInGameThreadWithDelay = function(ms, f) loop = f end
-- like UE4SS RegisterHook on a BP function: runs after every call of Update Season (ours too)
RegisterHook = function(name, fn) if name:find("mainGamemode_C:Update Season", 1, true) then HOOKFN = fn end return 1, 2 end

do local f0 = io.open(tmp .. "/VotV/gradualseasons_settings.txt", "w"); f0:write("enabled=1\nmin_days=7\nmax_days=7\nmidgame=1\n"); f0:close() end
dofile(MAIN)
local function run(sec) for _ = 1, math.floor(sec * 10) do loop() end end
-- the game's own load-time pick is autumn (real date); the save is on day 1
run(3); check("waits for settle", calls == 0 and gm.currentSeason == 1)
run(4); check("day 1 -> summer", gm.currentSeason == 0 and calls == 1)
check("rule restored", rules.enablePermanentSeason_34_91867AC94AFC6F69138000922C46EE6C == false and rules.permanentSeason_5_25DDA26D4DCFE7B671B7EBB4683CADD8 == 0)
check("pines summer", comps[1].StaticMesh == meshes.pine2_summer)
check("log load", logged("save loaded"))
-- day 7 still summer, day 8 autumn, day 15 winter, 22 spring, 29 summer
slot.savedtime.Z = 6; run(3); check("day 7 summer", gm.currentSeason == 0 and calls == 1)
slot.savedtime.Z = 7; run(3); check("day 8 autumn", gm.currentSeason == 1 and comps[1].StaticMesh == meshes.pine2_autumn)
slot.savedtime.Z = 14; run(3); check("day 15 winter + pines snow (reset first)", gm.currentSeason == 2 and comps[1].StaticMesh == meshes.pine2_snow)
do local f2 = io.open(tmp .. "/VotV/gradualseasons_status.txt", "r"); local t2 = f2:read("*a"); f2:close()
check("status while acting", t2:find("season=Winter (day 15, winter ends after day 21)", 1, true) ~= nil) end
slot.savedtime.Z = 21; run(3); check("day 22 spring", gm.currentSeason == 3 and comps[2].StaticMesh == meshes.pine2_spring)
slot.savedtime.Z = 28; run(3); check("day 29 summer", gm.currentSeason == 0 and comps[1].StaticMesh == meshes.pine2_summer)
check("log new week", logged("new week"))
-- weekly rule off: hands off
rules.weeklySeason_66_BB921D484B8DE14E2FB16382BB12E686 = false; local c0 = calls
slot.savedtime.Z = 7; run(3); check("weekly off: untouched", calls == c0 and logged("Weekly season rule is off"))
rules.weeklySeason_66_BB921D484B8DE14E2FB16382BB12E686 = true
run(3); check("weekly back on -> autumn", gm.currentSeason == 1)
-- permanent season: hands off
rules.enablePermanentSeason_34_91867AC94AFC6F69138000922C46EE6C = true; rules.permanentSeason_5_25DDA26D4DCFE7B671B7EBB4683CADD8 = 3
slot.savedtime.Z = 14; c0 = calls; run(3); check("permanent: untouched", calls == c0)
rules.enablePermanentSeason_34_91867AC94AFC6F69138000922C46EE6C = false; rules.permanentSeason_5_25DDA26D4DCFE7B671B7EBB4683CADD8 = 0
run(3); check("winter after permanent off", gm.currentSeason == 2)
-- setting: turn off -> game's own pick back
local f = io.open(tmp .. "/VotV/gradualseasons_settings.txt", "w"); f:write("enabled=0\nmin_days=7\nmax_days=7\nmidgame=1\n"); f:close()
run(3); check("off -> real pick", gm.currentSeason == REAL and logged("turned off"))
check("menu file", io.open(tmp .. "/VotV/gradualseasons_menu.txt", "r") ~= nil)
f = io.open(tmp .. "/VotV/gradualseasons_settings.txt", "w"); f:write("enabled=1\nmin_days=3\nmax_days=3\nmidgame=1\n"); f:close()
run(3); check("3 days per season, day 15 -> (14/3)%4=0 summer", gm.currentSeason == 0)
-- game keeps overriding: stops after 3 tries
local saved = gm["Update Season"]; gm["Update Season"] = function(self) calls = calls + 1 end
slot.savedtime.Z = 3; c0 = calls; run(20); check("max 3 tries", calls - c0 == 3 and logged("MISMATCH"))
gm["Update Season"] = saved
-- new save loaded (new gamemode), midgame off -> only at load
f = io.open(tmp .. "/VotV/gradualseasons_settings.txt", "w"); f:write("enabled=1\nmin_days=7\nmax_days=7\nmidgame=0\n"); f:close()
local gm2 = setmetatable({}, { __index = gm }); for k, v in pairs(gm) do gm2[k] = v end; gm2._name = "mainGamemode_C_1"; gm2.currentSeason = REAL
setmetatable(gm2, O); world[1] = gm2; slot.savedtime.Z = 14
run(7); check("new load midgame off -> winter", gm2.currentSeason == 2)
slot.savedtime.Z = 21; c0 = calls; run(3); check("midgame off: no change", gm2.currentSeason == 2 and calls == c0)
local sf = io.open(tmp .. "/VotV/gradualseasons_status.txt", "r"); local st = sf and sf:read("*a") or ""; if sf then sf:close() end
check("status line", st:find("season=Winter (day 22; game decides: changing while playing is off", 1, true) ~= nil)
local mf = io.open(tmp .. "/VotV/gradualseasons_menu.txt", "r"):read("*a"); check("info row in menu", mf:find("season|Current season|info|", 1, true) ~= nil)
-- 1.1.0 random lengths 10..20, fixed per save
f = io.open(tmp .. "/VotV/gradualseasons_settings.txt", "w"); f:write("enabled=1\nmin_days=10\nmax_days=20\nmidgame=1\n"); f:close()
run(3)
local function status() local f3 = io.open(tmp .. "/VotV/gradualseasons_status.txt", "r"); local t3 = f3:read("*a"); f3:close(); return t3 end
-- walk days 1..120, record season boundaries via status "ends after day N"
local lens, prev, startd = {}, nil, 1
for d = 0, 119 do slot.savedtime.Z = d; run(2.1)
    local c = gm2.currentSeason
    if prev and c ~= prev then lens[#lens + 1] = d - (startd - 1); startd = d + 1 end
    prev = c end
local okl = #lens >= 5
for _, L in ipairs(lens) do if L < 10 or L > 20 then okl = false end end
check("random lengths within 10..20 (" .. table.concat(lens, ",") .. ")", okl)
local alleq = true; for _, L in ipairs(lens) do if L ~= lens[1] then alleq = false end end
check("lengths vary", not alleq)
check("status names end day", status():find("ends after day", 1, true) ~= nil)
-- same save, reload: same season for same day
slot.savedtime.Z = 33; run(2.1); local s33 = gm2.currentSeason; local st33 = status()
local gm3 = setmetatable({}, O); for k, v in pairs(gm2) do gm3[k] = v end; gm3._name = "mainGamemode_C_2"; gm3.currentSeason = REAL; world[1] = gm3
run(9); check("reload same calendar", gm3.currentSeason == s33 and status() == st33)
-- other save name: different calendar somewhere in first 120 days
local function cal_for(name)
    gi.folderSlotName = { ToString = function() return name end }
    local out = {}
    for d = 0, 119, 3 do slot.savedtime.Z = d; local g = setmetatable({}, O); for k, v in pairs(gm3) do g[k] = v end; g._name = "gm_" .. name .. d; g.currentSeason = REAL; world[1] = g; run(9); out[#out + 1] = g.currentSeason end
    return table.concat(out, "")
end
check("different saves differ", cal_for("A save") ~= cal_for("B save"))
-- 1.2.0 fade over 2 days, fixed 7-day seasons: boundary summer->autumn at Z=7
f = io.open(tmp .. "/VotV/gradualseasons_settings.txt", "w"); f:write("enabled=1\nmin_days=7\nmax_days=7\nfade_days=2\nmidgame=1\n"); f:close()
gi.folderSlotName = { ToString = function() return "x" end }
local g = setmetatable({}, O); for k, v in pairs(gm3) do g[k] = v end; g._name = "gm_fade"; g.daynightCycle = obj("dnc", { Day = 0, MaxTime = 4500 }); world[1] = g
slot.savedtime.Z = 3; run(9); check("steady summer: snow 0 season 0", MPCV.snowness == 0 and MPCV.season == 0)
slot.savedtime.Z = 6; g.daynightCycle.Day = 2250; run(2.1)   -- x = 6.5, fade start 6 -> t=0.25
check("fade 25% summer->autumn", math.abs(MPCV.season - 0.25) < 0.01 and MPCV.snowness == 0 and g.currentSeason == 0, MPCV.season)
slot.savedtime.Z = 7; g.daynightCycle.Day = 2250; run(2.1)   -- x = 7.5, t=0.75, boundary passed
check("fade 75% after boundary", g.currentSeason == 1 and math.abs(MPCV.season - 0.75) < 0.01)
slot.savedtime.Z = 9; run(2.1); check("steady autumn", MPCV.season == 1 and MPCV.snowness == 0)
-- autumn->winter: snow fades in
local vt0 = VT
slot.savedtime.Z = 13; g.daynightCycle.Day = 1125; run(2.1)  -- x=13.25, start 13 -> t=0.125
check("snow 12.5% before winter", math.abs(MPCV.snowness - 0.125) < 0.01 and math.abs(MPCV.season - 1.125) < 0.01)
check("1.5.2 ground redrawn during fade", VT > vt0, VT)
do local v1 = VT; run(6); check("1.5.2 no redraw without a snow step", VT == v1 and math.abs(MPCV.snowness - 0.125) < 0.01, VT - v1) end
g.daynightCycle.Day = 1125 + 4500 * 0.05; run(2.1)
check("1.5.2 redraw after a step keeps fade value", math.abs(MPCV.snowness - 0.15) < 0.01 and logged("ground snow redrawn"), MPCV.snowness)
check("status shows change", status():find("changing: autumn to winter", 1, true) ~= nil, status())
-- spring->summer: season jumps at boundary
slot.savedtime.Z = 27; g.daynightCycle.Day = 3375; run(2.1)  -- x=27.75 t=0.375, still spring
check("spring->summer before boundary holds 3", MPCV.season == 3)
slot.savedtime.Z = 28; g.daynightCycle.Day = 0; run(2.1)
check("spring->summer after boundary 0", MPCV.season == 0 and g.currentSeason == 0)
-- fade off
f = io.open(tmp .. "/VotV/gradualseasons_settings.txt", "w"); f:write("enabled=1\nmin_days=7\nmax_days=7\nfade_days=0\nmidgame=1\n"); f:close()
slot.savedtime.Z = 34; g.daynightCycle.Day = 3375; run(2.1); check("fade off: steady summer", MPCV.season == 0)
-- 1.3.0 trees one by one (switch on), 7-day seasons, fade 2
f = io.open(tmp .. "/VotV/gradualseasons_settings.txt", "w"); f:write("enabled=1\nmin_days=7\nmax_days=7\nfade_days=2\ntree_mix=1\ntree_ops=1000\nmidgame=1\n"); f:close()
local g2 = setmetatable({}, O); for k, v in pairs(g) do g2[k] = v end; g2._name = "gm_trees"; g2.daynightCycle = obj("dnc", { Day = 0, MaxTime = 4500 }); world[1] = g2
for _, c in ipairs(comps) do c.StaticMesh = meshes.pine2_summer end
slot.savedtime.Z = 3; run(9)
check("no twins when steady", #comps == 2)
local function shown(c) local n = 0; for _, t in ipairs(c.inst) do if t.Scale3D.X > 0.5 then n = n + 1 end end return n end
slot.savedtime.Z = 6; g2.daynightCycle.Day = 2250; run(3)   -- t = 0.25 summer->autumn
check("twins added", #comps == 4)
local c1, t1 = comps[1], comps[3]
check("twin autumn mesh", t1.StaticMesh == meshes.pine2_autumn and c1.StaticMesh == meshes.pine2_summer)
check("every tree shown exactly once", shown(c1) + shown(t1) == 40 and #t1.inst == 40)
local a25 = shown(t1)
check("about 25% autumn (" .. a25 .. "/40)", a25 >= 3 and a25 <= 18)
slot.savedtime.Z = 7; g2.daynightCycle.Day = 2250; run(3)   -- t = 0.75, boundary passed: C autumn, twin summer
check("after boundary C autumn, twin summer", c1.StaticMesh == meshes.pine2_autumn and t1.StaticMesh == meshes.pine2_summer, tostring(c1.StaticMesh and c1.StaticMesh._name) .. " " .. tostring(t1.StaticMesh and t1.StaticMesh._name))
local a75 = shown(c1)
check("about 75% autumn and more than before (" .. a75 .. ")", a75 > a25 and shown(c1) + shown(t1) == 40)
slot.savedtime.Z = 9; g2.daynightCycle.Day = 0; run(3)
check("steady: all in C (autumn)", shown(c1) == 40 and shown(t1) == 0 and shown(comps[2]) == 25 and shown(comps[4]) == 0)
check("tree log", logged("trees: 2 pine component(s), 65 trees"))
-- switch off mid fade: all back to C
slot.savedtime.Z = 13; g2.daynightCycle.Day = 2250; run(3)
check("autumn->winter: no tree by tree (snow everywhere at once)", shown(t1) == 0 and shown(c1) == 40)
slot.savedtime.Z = 6; g2.daynightCycle.Day = 2250; run(3)   -- back in a summer->autumn fade (new calendar position)
check("summer->autumn fade has twins in use", shown(comps[3]) > 0 or shown(comps[4]) > 0)
f = io.open(tmp .. "/VotV/gradualseasons_settings.txt", "w"); f:write("enabled=1\nmin_days=7\nmax_days=7\nfade_days=2\ntree_mix=0\ntree_ops=1000\nmidgame=1\n"); f:close()
run(3); check("tree_mix off: all in C", shown(c1) == 40 and shown(t1) == 0)
-- 1.4.0 season content + snowfall lead-up. 7-day seasons, fade 2, lead 1: autumn days 8-14, winter from Z=14.
-- cover fade starts x=13 (boundary 14 - 1), snowfall from x=12 to 14.
f = io.open(tmp .. "/VotV/gradualseasons_settings.txt", "w"); f:write("enabled=1\nmin_days=7\nmax_days=7\nfade_days=2\nsnow_lead=1\ntree_mix=0\nmidgame=1\n"); f:close()
local g4 = setmetatable({}, O); for k, v in pairs(g2) do g4[k] = v end; g4._name = "gm_snow"; local d4 = obj("dnc4", { Day = 0, MaxTime = 4500, isSnow = false, isRaining = false }); g4.daynightCycle = d4; world[1] = g4
gi.folderSlotName = { ToString = function() return "x" end }
slot.savedtime.Z = 10; g4.currentSeason = 0; run(9)
check("leaf spawner refreshed for autumn", leaf.tickInterval == 200 and leaf.tickOn == true)
check("reverb refreshed (autumn = Mountains2)", REVERB.on == "/Game/audio/misc/Mountains2.Mountains2")
check("no snow mid autumn", not d4.isSnow and not d4.isRaining)
slot.savedtime.Z = 11; d4.Day = 2250; run(2.1)   -- x = 11.5: before lead-up
check("no snow at 11.5", not d4.isSnow)
slot.savedtime.Z = 12; d4.Day = 1125; run(2.1)   -- x = 12.25: snowing, no cover yet
check("snowing at 12.25, cover 0", d4.isSnow and d4.isRaining and MPCV.snowness == 0 and d4.rainDeactivateChance == 0.05)
check("status says snowing", status():find("snowing before winter", 1, true) ~= nil, status())
d4.isRaining = false; run(2.1); check("re-started when the game stops it", d4.isRaining)
slot.savedtime.Z = 13; d4.Day = 2250; run(2.1)   -- x = 13.5: cover building, still snowing
check("cover building while snowing", MPCV.snowness > 0.2 and MPCV.snowness < 0.3 and d4.isSnow)
slot.savedtime.Z = 14; d4.Day = 1125; run(2.1)   -- winter began
check("winter: snowing handed to game", g4.currentSeason == 2 and d4.rainDeactivateChance == 0.25)
check("leaf spawner off in winter", leaf.tickOn == false and leaf.tickInterval == -1)
check("sled icy in winter", sled.bottom.physmat ~= nil and sled.bottom.physmat._name:find("physSnd_ice", 1, true) ~= nil)
check("reverb winter = noreverb", REVERB.on == "/Game/audio/misc/noreverb.noreverb")
slot.savedtime.Z = 21; d4.Day = 1125; run(2.1)
check("spring: sled not icy", g4.currentSeason == 3 and sled.bottom.physmat == nil)
check("no loop errors", not logged("ERROR"))
-- 1.5.1: a new save loads; the game's own load-time Update Season fires the hook -> ours applies within 0.2 s
check("hook registered", HOOKFN ~= nil and logged("load hook on"))
local gm3 = setmetatable({}, O); for k, v in pairs(world[1]) do gm3[k] = v end; gm3._name = "mainGamemode_C_2"; gm3.currentSeason = REAL
world[1] = gm3; slot.savedtime.Z = 14; run(2.1)  -- world seen, game has not picked yet: no change
check("hook: waits for the game's pick", gm3.currentSeason == REAL)
c0 = calls; gm3["Update Season"](gm3, true)        -- the game's own load-time pick (vanilla season)
run(0.2); check("hook: winter right after the game's pick", gm3.currentSeason == 2 and calls == c0 + 2 and logged("right after the game's load-time pick"))
print = io.write
io.stdout:write(string.format("%d passed, %d failed\n", pass, fail))
if fail > 0 then for _, l in ipairs(logs) do io.stderr:write(l) end os.exit(1) end
