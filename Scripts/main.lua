-- VotV Gradual Seasons (was SeasonWeeks until 1.4.0): the game's "Weekly season" rule follows in-game days instead of
-- the real PC date, with random season lengths and gradual changes (Voices of the Void).
-- UE4SS Lua, standalone, flat and VR. User 2026-12-10: "when I open up my game it will display the matching season".
--
-- Mapping (user's picks 2026-12-10, same order as the game's weekly rule): summer, autumn, winter, spring, repeat,
-- starting with summer on day 1. 1.0.0: 7 days each. 1.1.0 (user: "more realistic and less predictable"): each
-- season lasts a random 10..20 in-game days (settings), drawn from a hash of the save's name + season number, so
-- the same save always gets the same calendar (reloading doesn't reroll) and different saves differ.
-- One in-game day = 75 real min on Normal (daynightCycle.maxTime 4500 x difficulty 0.75/0.9/1/1.1/1.25 x day-speed rule).
-- Day 1 = save_slot.savedtime.Z 0 (save list shows Z+1).
-- Only acts when the save's "Weekly season" rule is ON, "Permanent season" is OFF and Christmas isn't forcing winter;
-- otherwise the game decides as before. The save's rules are never changed on disk (see apply()).
--
-- How the game does it (dumps CL-18319896, blueprints/main/mainGamemode.txt, checked 2026-12-10):
--   Update Season(updateLandscape): currentSeason = gameRules.enablePermanentSeason ? gameRules.permanentSeason
--     : getSeasonFromTime(gameRules.weeklySeason). getSeasonFromTime(weekly) = (REAL day-of-month / 7) % 4.
--     Then sets isSummer/Autumn/Winter/Spring, snow on coms, snow<->foliage swap (both ways), pine2_summer ->
--     season pine (ONE way only: lib_C.replaceFoliage finds only pine2_summer), landscape params, water freeze,
--     rivers, winter ambience, snowy footsteps, lake sounds, then broadcasts seasonUpdated (daynightCycle, birber).
--   enum_seasons: 0 summer, 1 autumn, 2 winter, 3 spring. isChristmas forces 2.
--   Called once at level start (ExecuteUbergraph 209F). Day counter: daynightCycle adds 1 to
--     gamemode.save_slot.savedtime.Z at midnight and broadcasts newDay.
-- What this mod does: when the wanted season differs from gamemode.currentSeason it puts pines back to pine2_summer
-- (so the one-way swap can run again), sets the permanent-season rule to the wanted season for the length of ONE call
-- of the game's own Update Season(true), and puts the rule back right after. Checked every 2 s, so it covers both
-- loading a save and the day a new week starts.
-- 1.2.0 gradual change (user pick 2026-12-10, "fade over 2 days", test build): the two scalars Update Season sets,
--   params_mat.snowness (0/1, game: 1 in winter) and params_weather.season (MPC float, game: 0 summer, 1 autumn,
--   2 winter, 3 spring), are faded from fade_days/2 before a season boundary to fade_days/2 after it, through the
--   game's own KismetMaterialLibrary::SetScalarParameterValue. The discrete parts (grass texture, pines, water ice,
--   winter sounds, snowy footsteps) still switch at the boundary, i.e. halfway through the fade. spring -> summer
--   would cross 3 -> 0, so 'season' jumps there at the boundary; snow still fades. Position in the day:
--   daynightCycle.Day / MaxTime (same counter that bumps savedtime.Z). Whether the game's materials show an
--   in-between 'season' value smoothly is unknown (not readable from the dumps); this build is the test.
-- 1.3.0 pines one by one (user 2026-12-10: "trees around the world randomly get swapped out during the build up"):
--   pines are foliage instances (InstancedFoliageActor > HISM components, one mesh per component: pine2_summer/
--   autumn/snow/spring), so one tree can't get its own mesh. For each pine component C we add a twin HISM C2 on the
--   same foliage actor holding a copy of every instance, with the other season's pine. Each tree has a fixed random
--   number r (hash of save, component, index); while fading at progress t, trees with r < t show the new season's
--   pine and the rest the old one. "Show" = normal transform in one component and scale 0.0001 in the other
--   (UpdateInstanceTransform keeps indices stable; RemoveInstance would reorder them). At the boundary the game's
--   own Update Season still swaps C's mesh (we reset it to pine2_summer first, twins excluded); C2 then takes the
--   other mesh and the same rule keeps every tree as it was. Outside a fade all trees sit in C, C2 all hidden.
--   Off by default in 1.3.0 so the 1.2.x fade test is unchanged; F7 switch turns it on.
--   1.4.0 (user): only for fades without winter; snowy pines come and go all at once.
-- 1.4.0 (user 2026-12-10: "make sure all the game's season related content is kept between the changes"; "make
--   sure it snows like half/a whole day before the terrain is covered in snow"):
--   * Things that read the season only at BeginPlay keep the load-time (real date) season, because we switch a few
--     seconds after load. Audit of every reader of currentSeason/isWinter/isAutumn/getSeason/seasonUpdated in
--     dumps: live readers (birber, daynightCycle grime + seasonalExponent via seasonUpdated, mainPlayer, snowballRoll,
--     ticker_bushSpawning) follow by themselves. BeginPlay-only readers are redone after every switch, same calls:
--     autumnLeafSpawner_C (tick interval {400,200,-1,1200}[season] / frequency, tick on unless winter),
--     indoorAmbienceMaster_C (reverb "def": noreverb in winter else Mountains2, ActivateReverbEffect(.., 0, 0.1, 2)),
--     prop_sled_C (bottom phys material physSnd_ice in winter; the game never removes it, we clear it otherwise).
--   * Snowfall lead-up: snow is the game's rain with daynightCycle.isSnow (intComs_triggerSnow -> setRainParticles:
--     eff_snow, no rain sound). From snow_lead days before the snow cover starts to build until winter begins, we keep
--     it snowing (intComs_triggerSnow(true) + setRainProperties(true, strength rising 0.4 -> 1.5, no lightning,
--     stop chance 0.05)). From winter on the game's own weather runs again (stop chance back to 0.25).
-- Settings: Haunt's F7 menu, page "Gradual Seasons" (live + autosaved). Without Haunt, edit
--   %LOCALAPPDATA%\VotV\gradualseasons_settings.txt while playing; it is re-read every second.
-- Log: [GradualSeasons] lines in UE4SS.log and %LOCALAPPDATA%\VotV\gradualseasons.log.
-- Threading (lessons from Haunt): one LoopInGameThreadWithDelay, no timers made inside callbacks, all in pcall.

local VERSION = "1.5.2"
local base = (os.getenv("LOCALAPPDATA") or ".") .. "\\VotV\\"
-- 1.5.0 rename (user 2026-12-10): files are gradualseasons_*; settings from seasonweeks_settings.txt are copied over once.
local SETTINGS = base .. "gradualseasons_settings.txt"
local OLD_SETTINGS = base .. "seasonweeks_settings.txt"
local STATUSF = base .. "gradualseasons_status.txt"
local MENUF = base .. "gradualseasons_menu.txt"
local OLD_MENUF = base .. "seasonweeks_menu.txt"
local LOGF = base .. "gradualseasons.log"

local R_PERM_ON = "enablePermanentSeason_34_91867AC94AFC6F69138000922C46EE6C"
local R_PERM    = "permanentSeason_5_25DDA26D4DCFE7B671B7EBB4683CADD8"
local R_WEEKLY  = "weeklySeason_66_BB921D484B8DE14E2FB16382BB12E686"
local NAMES = { [0] = "summer", [1] = "autumn", [2] = "winter", [3] = "spring" }
local PINE_SUMMER = "/Game/meshes/pine/pine2_summer.pine2_summer"
local PINE_OTHER = { pine2_autumn = true, pine2_snow = true, pine2_spring = true }

local function log(s)
    print("[GradualSeasons] " .. s .. "\n")
    local f = io.open(LOGF, "a")
    if f then f:write(os.date("%H:%M:%S ") .. s .. "\n"); f:close() end
end
local function valid(o) return o ~= nil and o:IsValid() end
local function sname(v) return NAMES[v] or tostring(v) end

-------------------------------------------------------------------------------- settings
local DEFS = {
    { key = "season",          label = "Current season",                      kind = "info", def = 0 },   -- read-only, text in gradualseasons_status.txt
    { key = "enabled",         label = "Seasons follow in-game weeks",        kind = "tog", def = 1 },
    { key = "min_days",        label = "Shortest season (in-game days)",      kind = "num", def = 10, min = 1, max = 120, step = 1 },
    { key = "max_days",        label = "Longest season (in-game days)",       kind = "num", def = 20, min = 1, max = 120, step = 1 },
    { key = "fade_days",       label = "Season change fade (in-game days, 0 = instant)", kind = "num", def = 2, min = 0, max = 6, step = 0.5 },
    { key = "snow_lead",       label = "Snowfall before snow cover (in-game days)", kind = "num", def = 1, min = 0, max = 3, step = 0.5 },
    { key = "tree_mix",        label = "Pines change one by one during the fade", kind = "tog", def = 0 },
    { key = "tree_ops",        label = "Pine swaps per tick (speed vs. stutter)", kind = "num", def = 150, min = 20, max = 1000, step = 10 },
    { key = "midgame",         label = "Change season while playing (new week)", kind = "tog", def = 1 },
}
local S, DEF = {}, {}
for _, d in ipairs(DEFS) do S[d.key] = d.def; DEF[d.key] = d end

local function fmt(v) if v == math.floor(v) then return string.format("%d", v) end return string.format("%.1f", v) end
local function clamp(d, v)
    if d.kind == "tog" then return (v ~= 0) and 1 or 0 end
    v = math.max(d.min, math.min(d.max, v))
    return math.floor(v / d.step + 0.5) * d.step
end
local function settings_line()
    local t = {}
    for _, d in ipairs(DEFS) do if d.kind ~= "info" then t[#t + 1] = d.key .. "=" .. fmt(S[d.key]) end end
    return table.concat(t, " ")
end

local settings_text = nil
local function save_settings()
    local out = { "# VotV Gradual Seasons settings (F7 > Gradual Seasons in game, or edit here while playing)" }
    for _, d in ipairs(DEFS) do if d.kind ~= "info" then out[#out + 1] = d.key .. "=" .. fmt(S[d.key]) end end
    local text = table.concat(out, "\n") .. "\n"
    local f = io.open(SETTINGS, "w")
    if f then f:write(text); f:close(); settings_text = text else log("could not write " .. SETTINGS) end
end
local function load_settings()
    local f = io.open(SETTINGS, "r")
    if not f then
        local o = io.open(OLD_SETTINGS, "r")      -- carry SeasonWeeks settings over once
        if o then
            local t = o:read("*a"); o:close()
            local w = io.open(SETTINGS, "w"); if w then w:write(t); w:close(); log("settings copied from " .. OLD_SETTINGS) end
            f = io.open(SETTINGS, "r")
        end
    end
    if not f then save_settings(); log("no settings file yet, wrote defaults to " .. SETTINGS); return true end
    local text = f:read("*a"); f:close()
    if text == settings_text then return false end
    settings_text = text
    for line in text:gmatch("[^\r\n]+") do
        local k, v = line:match("^%s*([%w_]+)%s*=%s*([%-%d%.]+)")
        if k and DEF[k] and DEF[k].kind ~= "info" and tonumber(v) then S[k] = clamp(DEF[k], tonumber(v)) end
    end
    return true
end

local function write_menu()
    os.remove(OLD_MENUF)   -- old SeasonWeeks page would show twice in Haunt's F7 menu
    local out = { "# VotV Gradual Seasons " .. VERSION .. " rows for Haunt's F7 menu (rewritten at every game start)", "title=Gradual Seasons" }
    for _, d in ipairs(DEFS) do
        out[#out + 1] = table.concat({ d.key, d.label, d.kind, fmt(d.def), fmt(d.min or 0), fmt(d.max or 1), fmt(d.step or 1) }, "|")
    end
    local f = io.open(MENUF, "w")
    if f then f:write(table.concat(out, "\n") .. "\n"); f:close() else log("could not write " .. MENUF) end
end

-------------------------------------------------------------------------------- season
local SETTLE = 5          -- s to wait after a new gamemode appears, so the game's own load-time Update Season ran
local MAX_TRIES = 3       -- per (gamemode, wanted season); stops a loop if the game keeps overriding us

-- Time = loop ticks x 0.1 s. Not os.clock(): that is process CPU time, which runs several times faster than the
-- wall clock in a game with many busy threads.
local TICKS = 0
local function clock() return TICKS * 0.1 end

local cur = { gm = nil, seen = 0, tries = 0, key = nil, done_load = false, ours = false, quiet = nil }
-- 1.5.1 (user 2026-12-10: save in winter loaded as vanilla season, winter came ~10 s later): the game calls
-- Update Season(true) once while loading (mainGamemode ubergraph 209F, after setJolly + Delay 0 + DelayFrames 2,
-- its only call site). A hook on it tells us the game's pick is done, so we apply ours on the next tick (0.1 s)
-- instead of waiting SETTLE. The SETTLE wait stays as the fallback when the hook can't be registered.
local UPDATE_SEASON_FN = "/Game/main/mainGamemode.mainGamemode_C:Update Season"
local APPLYING = false     -- true while our own apply() runs the game's Update Season
local PICKED_KEY = nil     -- address of the gamemode whose own load-time Update Season has run
local hook = { ok = false, tries = 0 }

-- "Current season" row in Haunt's F7 page: one line in gradualseasons_status.txt, rewritten only when it changes.
local status_text = nil
local function set_status(txt)
    if txt == status_text then return end
    local f = io.open(STATUSF, "w")
    if f then f:write("season=" .. txt .. "\n"); f:close(); status_text = txt end
end
local function cap(n) return (n:gsub("^%l", string.upper)) end

-- Season calendar. Length of season number k (0 = first summer) for this save: min..max days, from a string hash.
local function hash(str)
    local h = 2166136261
    for i = 1, #str do h = ((h ~ str:byte(i)) * 16777619) % 4294967296 end
    return h
end
-- Same plus a final mix (murmur3 fmix32), so strings that differ only at the end (tree numbers) spread over the
-- whole range. Separate from hash() so 1.1.x season calendars stay the same.
local function hash_mix(str)
    local h = hash(str)
    h = h ~ (h >> 16); h = (h * 0x85ebca6b) % 4294967296
    h = h ~ (h >> 13); h = (h * 0xc2b2ae35) % 4294967296
    h = h ~ (h >> 16)
    return h
end
local function season_len(seed, k)
    local lo, hi = math.min(S.min_days, S.max_days), math.max(S.min_days, S.max_days)
    local h = hash(seed .. "#" .. k)
    return lo + h % (hi - lo + 1)
end
-- day0 = savedtime.Z. Returns season (0..3), its first and last day (1-based), and the season number.
local function calendar(seed, day0)
    local start, k = 0, 0
    while true do
        local len = season_len(seed, k)
        if day0 < start + len then return k % 4, start + 1, start + len, k end
        start, k = start + len, k + 1
        if k > 100000 then return k % 4, start + 1, start + 1, k end
    end
end
local function save_name(gi)
    for _, f in ipairs({ "folderSlotName", "loadedSlotName" }) do
        local ok, v = pcall(function() return gi[f]:ToString() end)
        if ok and v and v ~= "" then return v end
    end
    return "default"
end

-- Fade: written only when the value moves by more than 0.002 (or the game's Update Season just rewrote it).
local MPC = {}
local last_set = {}
local function set_scalar(gm, coll, name, v)
    if last_set[name] and math.abs(last_set[name] - v) < 0.002 then return false end
    local mpc = MPC[coll]
    if not valid(mpc) then mpc = StaticFindObject("/Game/materials/collections/" .. coll .. "." .. coll); MPC[coll] = mpc end
    local kml = StaticFindObject("/Script/Engine.Default__KismetMaterialLibrary")
    if not valid(mpc) or not valid(kml) then return false end
    kml:SetScalarParameterValue(gm, mpc, FName(name), v)
    last_set[name] = v
    return true
end
local function snow_of(se) return se == 2 and 1 or 0 end
-- 1.5.2 (user 2026-12-11 screenshot: mid winter->spring fade, ground in big white/green triangles that move with the
-- player): the landscape draws its snow into a runtime virtual texture. The game re-renders it after every snowness
-- change (mainGamemode updateLandscapeVT: sets snowness 0/1 from currentSeason, then
-- RuntimeVirtualTextureComponent::Invalidate around the camera). The fade only changed the MPC value, so only freshly
-- streamed tiles near the player used it. Now: call the game's updateLandscapeVT, put our fade value back, in steps
-- of VT_STEP snowness.
local VT_STEP = 0.02
local function refresh_ground(gm, snow)
    local last = cur.vt_snow
    if last and math.abs(last - snow) < VT_STEP and not ((snow == 0 or snow == 1) and last ~= snow) then return end
    gm:updateLandscapeVT()
    last_set.snowness = nil
    set_scalar(gm, "params_mat", "snowness", snow)
    cur.vt_snow = snow
    if not last or math.floor(last * 10 + 0.5) ~= math.floor(snow * 10 + 0.5) then
        log(string.format("ground snow redrawn at snow %.2f", snow))
    end
end
-- Returns snowness, season value and a short text for the fade at fractional day x (0-based), or nil when steady.
local function fade_values(seed, x)
    local D = S.fade_days
    if D <= 0 then return nil end
    local want, first, last, k = calendar(seed, math.floor(x))
    local from, to, t
    if x >= last - D / 2 then from, to, t = want, (want + 1) % 4, (x - (last - D / 2)) / D
    elseif k > 0 and x < (first - 1) + D / 2 then from, to, t = (want + 3) % 4, want, (x - ((first - 1) - D / 2)) / D
    else return nil end
    t = math.max(0, math.min(1, t))
    local snow = snow_of(from) + (snow_of(to) - snow_of(from)) * t
    local sea = (to == 0) and (t < 0.5 and from or to) or (from + t)
    return snow, sea, string.format("%s to %s, %d%%", sname(from), sname(to), math.floor(t * 100 + 0.5)), { from = from, to = to, t = t }
end

-- Walks an array returned by a UFunction. UE4SS's form differs by version: a Lua table, or a TArray object with
-- GetArrayNum + [i] (how Haunt camera.lua reads K2_GetComponentsByClass), or one with ForEach. 1.0.0-1.3.1 used
-- only ForEach and failed in game ("attempt to call a nil value (method 'ForEach')", user's log 2026-12-10 22:34).
-- Elements can come wrapped as RemoteUnrealParam (1.3.2 in game: "attempt to call a RemoteUnrealParam value
-- (method 'IsValid')", 2026-12-10 22:50), so each one is unwrapped with :get() when it has one.
local function unwrap(v)
    if v == nil then return nil end
    local ok, o = pcall(function() return v:get() end)
    if ok and o ~= nil then return o end
    return v
end
local function each(arr, fn)
    if arr == nil then return end
    if type(arr) == "table" then for _, v in ipairs(arr) do fn(unwrap(v)) end return end
    local ok, n = pcall(function() return arr:GetArrayNum() end)
    if ok and type(n) == "number" then for i = 1, n do fn(unwrap(arr[i])) end return end
    arr:ForEach(function(_, e) fn(unwrap(e)) end)
end

-------------------------------------------------------------------------------- season content kept in step
local function asset(path) local o = StaticFindObject(path); if valid(o) then return o end return nil end
local LEAF_INTERVAL = { [0] = 400, [1] = 200, [2] = -1, [3] = 1200 }   -- autumnLeafSpawner ExecuteUbergraph 006F-00B4
local function refresh_readers(gm, season)
    local done = {}
    local okl, nl = pcall(function()
        local n = 0
        for _, a in ipairs(FindAllOf("autumnLeafSpawner_C") or {}) do
            if valid(a) and not a:GetFullName():find("Default__", 1, true) then
                local f = a.frequency; if not f or f == 0 then f = 1 end
                a:SetActorTickInterval(LEAF_INTERVAL[season] / f)
                a:SetActorTickEnabled(season ~= 2)
                n = n + 1
            end
        end
        return n
    end)
    done[#done + 1] = "leaf spawners " .. (okl and nl or ("ERROR " .. tostring(nl)))
    local okr, er = pcall(function()
        local gps = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        local rv = asset(season == 2 and "/Game/audio/misc/noreverb.noreverb" or "/Game/audio/misc/Mountains2.Mountains2")
        if not (valid(gps) and rv and #(FindAllOf("indoorAmbienceMaster_C") or {}) > 0) then return "skipped" end
        gps:DeactivateReverbEffect(gm, FName("def"))
        gps:ActivateReverbEffect(gm, rv, FName("def"), 0, 0.1, 2)
        return "ok"
    end)
    done[#done + 1] = "reverb " .. (okr and tostring(er) or ("ERROR " .. tostring(er)))
    local oks, ns = pcall(function()
        local ice, n = asset("/Game/materials/physical/physSnd_ice.physSnd_ice"), 0
        for _, a in ipairs(FindAllOf("prop_sled_C") or {}) do
            if valid(a) and valid(a.bottom) and not a:GetFullName():find("Default__", 1, true) then
                a.bottom:SetPhysMaterialOverride(season == 2 and ice or nil); n = n + 1
            end
        end
        return n
    end)
    done[#done + 1] = "sleds " .. (oks and ns or ("ERROR " .. tostring(ns)))
    log("season content refreshed for " .. sname(season) .. ": " .. table.concat(done, ", "))
end

-- Keeps it snowing in the lead-up to winter. `x` = fractional day (0-based). Returns a short text while active.
local function snowfall_now(gm, seed, x, want, last)
    local dnc = gm.daynightCycle
    if not valid(dnc) then return nil end
    local D, L = S.fade_days, S.snow_lead
    -- active from L days before the cover starts (boundary - D/2) until the boundary, only into winter
    local boundary = last
    local active = (want == 1) and L > 0 and x >= boundary - D / 2 - L and x < boundary
    if active then
        local span = D / 2 + L
        local p = math.max(0, math.min(1, (x - (boundary - span)) / span))
        if not dnc.isSnow then dnc:intComs_triggerSnow(true) end
        local strength = 0.4 + 1.1 * p
        if not dnc.isRaining or math.abs((dnc.rainStrength or 0) - strength) > 0.05 then
            dnc:setRainProperties(true, strength, 0, 0.05, 1)
        end
        if not cur.snowfall then cur.snowfall = true; log(string.format("snowfall before winter started (day %.2f, strength %.2f)", x + 1, strength)) end
        return string.format("snowing before winter, %d%%", math.floor(p * 100 + 0.5))
    elseif cur.snowfall then
        cur.snowfall = false
        if gm.currentSeason == 2 then
            dnc:setRainProperties(true, dnc.rainStrength or 1, 0, 0.25, 1)   -- winter: the game's weather decides when it stops
            log("snowfall lead-up ended: winter has started, normal weather")
        else
            dnc:setRainProperties(false, 1, 0.1, 0.25, 0)                     -- same values the game uses to stop rain
            dnc:intComs_triggerSnow(false)
            log("snowfall lead-up stopped (settings changed), back to " .. sname(gm.currentSeason))
        end
    end
    return nil
end

-- Stable identity of a UObject across Lua wrappers.
local function objkey(o)
    local ok, a = pcall(function() return o:GetAddress() end)
    if ok and a then return tostring(a) end
    return o:GetFullName()
end

local function gamemode()
    local all = FindAllOf("mainGamemode_C")
    if not all then return nil end
    for _, g in ipairs(all) do
        if valid(g) and not g:GetFullName():find("Default__", 1, true) then return g end
    end
end

-------------------------------------------------------------------------------- pines one by one
local PINE_OF = { [0] = "pine2_summer", [1] = "pine2_autumn", [2] = "pine2_snow", [3] = "pine2_spring" }
local VARIANT = { pine2_summer = 0, pine2_autumn = 1, pine2_snow = 2, pine2_spring = 3 }
TWIN_OF = {}                 -- full name of a twin component -> true (global so reset_pines above can see it)
local TREES = { list = {}, world = nil, seed = nil, want_t = nil, from = nil, to = nil, cursor = 0, built = false, quiet = false }
local HIDDEN_SCALE = 0.0001

local function pine_mesh(v) return StaticFindObject("/Game/meshes/pine/" .. PINE_OF[v] .. "." .. PINE_OF[v]) end
local function copyT(t)
    return { Translation = { X = t.Translation.X, Y = t.Translation.Y, Z = t.Translation.Z },
             Rotation = { X = t.Rotation.X, Y = t.Rotation.Y, Z = t.Rotation.Z, W = t.Rotation.W },
             Scale3D = { X = t.Scale3D.X, Y = t.Scale3D.Y, Z = t.Scale3D.Z } }
end
local function hiddenT(t)
    local h = copyT(t); h.Scale3D = { X = HIDDEN_SCALE, Y = HIDDEN_SCALE, Z = HIDDEN_SCALE }; return h
end

-- Finds the pine components and adds their twins (once per world). Returns false while something is missing.
local function trees_build(gm, seed)
    local hism = StaticFindObject("/Script/Engine.HierarchicalInstancedStaticMeshComponent")
    local ifas = FindAllOf("InstancedFoliageActor")
    if not ifas or not valid(hism) then return false end
    local list, total = {}, 0
    for _, a in ipairs(ifas) do
        if valid(a) then
            local found = {}
            each(a:K2_GetComponentsByClass(hism), function(c)
                if valid(c) and not TWIN_OF[c:GetFullName()] and valid(c.StaticMesh) and VARIANT[c.StaticMesh:GetFName():ToString()] then found[#found + 1] = c end
            end)
            for _, c in ipairs(found) do
                local n = c:GetInstanceCount()
                if n > 0 then
                    local T0 = { Rotation = { X = 0, Y = 0, Z = 0, W = 1 }, Translation = { X = 0, Y = 0, Z = 0 }, Scale3D = { X = 1, Y = 1, Z = 1 } }
                    local twin = a:AddComponentByClass(hism, false, T0, false)
                    if not valid(twin) then log("trees: could not add a twin component"); return false end
                    TWIN_OF[twin:GetFullName()] = true
                    twin:SetMobility(2)
                    pcall(function() twin:SetCullDistances(c.InstanceStartCullDistance, c.InstanceEndCullDistance) end)
                    pcall(function() twin:SetCollisionProfileName(c:GetCollisionProfileName()) end)
                    local entry = { c = c, twin = twin, n = n, T = {}, r = {}, inC = {}, cname = c:GetFName():ToString(), filled = 0 }
                    list[#list + 1] = entry
                    total = total + n
                end
            end
        end
    end
    TREES.list = list
    log(string.format("trees: %d pine component(s), %d trees, twins added", #list, total))
    return true
end

-- Copies instances into the twins, a few per tick (hidden). Returns true when all are filled.
local function trees_fill(seed, budget)
    for _, e in ipairs(TREES.list) do
        while e.filled < e.n and budget > 0 do
            local i = e.filled
            local t = {}
            e.c:GetInstanceTransform(i, t, true)
            if not (t.Translation and t.Rotation and t.Scale3D) then log("trees: could not read a tree's transform"); e.n = e.filled; break end
            e.T[i] = copyT(t)
            e.r[i] = hash_mix(seed .. "|" .. e.cname .. "|" .. i) / 4294967296
            e.inC[i] = true
            e.twin:AddInstanceWorldSpace(hiddenT(t))
            e.filled = i + 1; budget = budget - 1
        end
        if budget <= 0 then return false, budget end
    end
    return true, budget
end

-- Moves trees between each component and its twin: while fading, tree i shows `to` when r_i < t, else `from`;
-- steady (fade nil) or when C's own pine is neither (game not on this fade yet), every tree sits in C.
-- C's variant is read from its mesh, so the boundary swap of C's mesh is picked up by itself.
-- Skips a component when nothing changed since its last full pass.
local function trees_update(fade, budget)
    local changed = 0
    for _, e in ipairs(TREES.list) do
        if valid(e.c) and valid(e.twin) and valid(e.c.StaticMesh) then
            local vc = VARIANT[e.c.StaticMesh:GetFName():ToString()]
            -- user 2026-12-10: snow falls everywhere at once, so fades into or out of winter swap all pines together
            -- (at the season boundary, with the even ground-snow fade); only the other fades go tree by tree
            local fading = fade and vc and (vc == fade.from or vc == fade.to) and fade.from ~= fade.to
                and fade.from ~= 2 and fade.to ~= 2
            local other = fading and ((vc == fade.from) and fade.to or fade.from) or vc
            local key = tostring(vc) .. "/" .. tostring(other) .. "/" .. (fading and math.floor(fade.t * 1000) or -1)
            if key ~= e.key then
                if other ~= vc and (not valid(e.twin.StaticMesh) or e.twin.StaticMesh:GetFName():ToString() ~= PINE_OF[other]) then
                    local m = pine_mesh(other)
                    if valid(m) then e.twin:SetStaticMesh(m) end
                end
                local pending = false
                for i = 0, e.filled - 1 do
                    local in_c = true
                    if fading then in_c = (((e.r[i] < fade.t) and fade.to or fade.from) == vc) end
                    if in_c ~= e.inC[i] then
                        if budget <= 0 then pending = true; break end
                        e.c:UpdateInstanceTransform(i, in_c and e.T[i] or hiddenT(e.T[i]), true, false, true)
                        e.twin:UpdateInstanceTransform(i, in_c and hiddenT(e.T[i]) or e.T[i], true, false, true)
                        e.inC[i] = in_c; budget = budget - 1; changed = changed + 1
                    end
                end
                if changed > 0 then e.c:MarkRenderStateDirty(); e.twin:MarkRenderStateDirty() end
                if not pending then e.key = key end
            end
        end
    end
    return changed
end

-- Called every loop tick (0.1 s). fade = { from, to, t } while fading, nil when steady.
local function trees_tick(gm, seed, fade)
    local wk = gm and objkey(gm) or nil
    if TREES.world ~= wk then TREES = { list = {}, world = wk, built = false, filled = false }; TWIN_OF = {} end
    if not gm then return end
    local on = S.tree_mix == 1 and S.enabled == 1
    if not TREES.built then
        if not on or not fade then return end          -- only build the twins once a fade with the switch on needs them
        local ok, err = pcall(trees_build, gm, seed)
        TREES.built = true
        if not ok then log("trees: build ERROR " .. tostring(err)); TREES.list = {} end
        return
    end
    local budget = S.tree_ops
    if not TREES.filled then
        local ok, done, left = pcall(trees_fill, seed, budget)
        if not ok then log("trees: fill ERROR " .. tostring(done)); TREES.list = {}; TREES.filled = true; return end
        if not done then return end
        TREES.filled = true; budget = left
        log("trees: all trees copied into the twins")
    end
    local ok, n = pcall(trees_update, on and fade or nil, math.max(1, budget))
    if not ok then log("trees: update ERROR " .. tostring(n)); TREES.list = {}
    elseif n > 0 then TREES.moves = (TREES.moves or 0) + n end
end

-- Puts every season pine back to pine2_summer, the only mesh the game's one-way pine swap looks for
-- (same steps as lib_C.replaceFoliage: Movable, SetStaticMesh, Static).
local function reset_pines()
    local summer = StaticFindObject(PINE_SUMMER)
    if not valid(summer) then return 0 end
    local hism = StaticFindObject("/Script/Engine.HierarchicalInstancedStaticMeshComponent")
    local ifas = FindAllOf("InstancedFoliageActor")
    if not ifas or not valid(hism) then return 0 end
    local n = 0
    for _, a in ipairs(ifas) do
        if valid(a) then
            each(a:K2_GetComponentsByClass(hism), function(c)
                if valid(c) and not TWIN_OF[c:GetFullName()] and valid(c.StaticMesh) and PINE_OTHER[c.StaticMesh:GetFName():ToString()] then
                    c:SetMobility(2); c:SetStaticMesh(summer); c:SetMobility(0); n = n + 1
                end
            end)
        end
    end
    return n
end

-- Runs the game's Update Season once with the permanent-season rule set to `want` (nil = the game's own pick),
-- then restores the rule. The rule lives on the game instance and is only written to disk when the save list
-- edits it, so the temporary value never reaches the save.
local function apply(gm, want)
    local gi = gm.GameInstance
    -- every game call is guarded on its own, and the rule is always put back, whatever failed
    local okp, pines = pcall(reset_pines)
    if not okp then log("pine reset ERROR: " .. tostring(pines)); pines = 0 end
    local old_on, old_p = gi.gameRules[R_PERM_ON], gi.gameRules[R_PERM]
    local ok, err = pcall(function()
        if want ~= nil then gi.gameRules[R_PERM_ON] = true; gi.gameRules[R_PERM] = want end
        APPLYING = true
        gm["Update Season"](gm, true)
    end)
    APPLYING = false
    local okr, errr = pcall(function() gi.gameRules[R_PERM_ON] = old_on; gi.gameRules[R_PERM] = old_p end)
    if not ok then log("Update Season ERROR: " .. tostring(err)) end
    if not okr then log("rule restore ERROR: " .. tostring(errr)) end
    return ok, pines
end

local function step()
    local gm = gamemode()
    -- Compare worlds by address: UE4SS hands out a new Lua wrapper on every FindAllOf, so gm ~= cur.gm is always
    -- true (1.0.0-1.3.0 bug, user's log 2026-12-10 22:27: "game world found" every 2 s, season never set).
    local key = gm and objkey(gm) or nil
    if key ~= cur.key_gm then
        cur = { gm = gm, key_gm = key, seen = clock(), tries = 0, key = nil, done_load = false, ours = false, quiet = nil }
        last_set = {}   -- new world: the game wrote its own snow/season values, forget what we wrote in the old one
        if gm then log("game world found, waiting for the game's own season pick (hook " .. (hook.ok and "on" or "off, " .. SETTLE .. " s wait") .. ")") end
    end
    cur.gm = gm
    if not gm then set_status("no save loaded"); return end
    if clock() - cur.seen < SETTLE and PICKED_KEY ~= key then return end
    local slot, gi = gm.save_slot, gm.GameInstance
    if not valid(slot) or not valid(gi) then set_status("no save loaded"); return end

    local day = slot.savedtime.Z
    local weekly, perm, xmas = gi.gameRules[R_WEEKLY], gi.gameRules[R_PERM_ON], gm.isChristmas
    local have = gm.currentSeason

    local why
    if S.enabled ~= 1 then why = "Gradual Seasons is off"
    elseif not weekly then why = "this save's Weekly season rule is off (game uses the real month)"
    elseif perm then why = "this save has a permanent season"
    elseif xmas then why = "Christmas is on (game forces winter)"
    elseif cur.done_load and S.midgame ~= 1 then why = "changing while playing is off (applies at next load)" end

    if why then
        cur.tree_fade = nil
        if cur.ours and S.enabled ~= 1 then      -- turned off after we changed it: give the game its own pick back
            cur.ours = false
            local ok = apply(gm, nil)
            log("turned off: season back to the game's own pick, " .. sname(gm.currentSeason) .. (ok and "" or " (failed)"))
        end
        if cur.quiet ~= why then cur.quiet = why; log("not changing the season (" .. sname(gm.currentSeason) .. "): " .. why) end
        set_status(string.format("%s (day %d; game decides: %s)", cap(sname(gm.currentSeason)), day + 1, why))
        return
    end
    cur.quiet = nil

    local seed = save_name(gi)
    local want, first, last, k = calendar(seed, day)
    local function status_now()
        local c = gm.currentSeason
        if c == want then
            set_status(string.format("%s (day %d, %s ends after day %d)%s", cap(sname(c)), day + 1, sname(c), last,
                cur.fade_txt and ("  changing: " .. cur.fade_txt) or ""))
        else
            set_status(string.format("%s (day %d, should be %s%s)", cap(sname(c)), day + 1, sname(want),
                cur.tries >= MAX_TRIES and "; could not change it, see gradualseasons.log" or ""))
        end
    end
    local function fade_now()
        local dnc = gm.daynightCycle
        local frac = 0
        if valid(dnc) and dnc.MaxTime and dnc.MaxTime > 0 then frac = math.max(0, math.min(0.999, dnc.Day / dnc.MaxTime)) end
        local snow, sea, txt, fd = fade_values(seed, day + frac)
        cur.tree_fade, cur.tree_seed = fd, seed
        if not snow then
            if cur.fading then cur.fading = nil; log("season fade finished: " .. sname(gm.currentSeason)) end
            snow, sea = snow_of(gm.currentSeason), gm.currentSeason
        elseif cur.fading ~= txt:match("^(.-),") then
            cur.fading = txt:match("^(.-),"); log("season fade: " .. txt .. string.format(" (snow %.2f, season %.2f, day %.2f)", snow, sea, day + 1 + frac))
        end
        local okf, ef = pcall(function()
            set_scalar(gm, "params_mat", "snowness", snow)
            set_scalar(gm, "params_weather", "season", sea)
        end)
        if not okf and cur.fade_err ~= tostring(ef) then cur.fade_err = tostring(ef); log("fade ERROR: " .. cur.fade_err) end
        local okg, eg = pcall(refresh_ground, gm, snow)
        if not okg and cur.vt_err ~= tostring(eg) then cur.vt_err = tostring(eg); log("ground redraw ERROR: " .. cur.vt_err) end
        local oks, sf = pcall(snowfall_now, gm, seed, day + frac, want, last)
        if not oks then if cur.snow_err ~= tostring(sf) then cur.snow_err = tostring(sf); log("snowfall ERROR: " .. cur.snow_err) end; sf = nil end
        if sf then txt = txt and (txt .. "; " .. sf) or sf end
        cur.fade_txt = txt
    end
    if have == want then cur.done_load = true; fade_now(); status_now(); return end

    local key = k .. "/" .. S.min_days .. "/" .. S.max_days
    if cur.key ~= key then cur.key = key; cur.tries = 0 end
    if cur.tries >= MAX_TRIES then status_now(); return end
    cur.tries = cur.tries + 1

    local ok, pines = apply(gm, want)
    local got = gm.currentSeason
    cur.ours = true
    log(string.format("save '%s' day %d = season #%d, days %d-%d (%d-%d days each): season %s -> %s (wanted %s, %s, %d pines reset)%s",
        seed, day + 1, k + 1, first, last, S.min_days, S.max_days, sname(have), sname(got), sname(want),
        cur.done_load and "new week" or "save loaded", pines,
        (got == want) and "" or string.format(" MISMATCH, try %d/%d", cur.tries, MAX_TRIES)))
    last_set = {}
    if ok then refresh_readers(gm, got) end
    if got == want then cur.done_load = true; fade_now() end
    status_now()
end

-------------------------------------------------------------------------------- main loop
load_settings()
write_menu()
log("VotV Gradual Seasons " .. VERSION .. " loaded; settings in effect: " .. settings_line())

local next_set, next_step = 0, 0
local picked_seen = nil

-- Registered from the loop (the class may not be loaded at mod start); up to 10 tries, 2 s apart.
local function try_hook()
    if hook.ok or hook.tries >= 10 then return end
    hook.tries = hook.tries + 1
    local ok, err = pcall(RegisterHook, UPDATE_SEASON_FN, function(ctx)
        if APPLYING then return end
        pcall(function() PICKED_KEY = objkey(ctx:get()) end)
    end)
    if ok then hook.ok = true; log("load hook on: season is set right after the game's own load-time pick")
    elseif hook.tries >= 10 then log("load hook could not be set (" .. tostring(err) .. "), using the " .. SETTLE .. " s wait") end
end
LoopInGameThreadWithDelay(100, function()
    TICKS = TICKS + 1
    local ok, err = pcall(function()
        local now = clock()
        if now >= next_set then
            next_set = now + 1
            if load_settings() then log("settings changed: " .. settings_line()); next_step = 0 end
        end
        if PICKED_KEY and PICKED_KEY ~= picked_seen then picked_seen = PICKED_KEY; next_step = 0 end
        if now >= next_step then
            next_step = now + 2
            try_hook()
            local was = PICKED_KEY and PICKED_KEY == cur.key_gm and not cur.done_load
            step()
            if was and cur.done_load and not cur.picked_logged then
                cur.picked_logged = true
                log(string.format("season set %.1f s after the world appeared (right after the game's load-time pick)", clock() - cur.seen))
            end
        end
        trees_tick(cur.gm, cur.tree_seed or "default", cur.tree_fade)
    end)
    if not ok then log("loop ERROR: " .. tostring(err)) end
    return false
end)
