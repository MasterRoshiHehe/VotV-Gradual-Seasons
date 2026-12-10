-- Settings carry-over from SeasonWeeks (1.5.0 rename). Run: lua5.4 test/t_migrate.lua Scripts/main.lua
local tmp = os.tmpname(); os.remove(tmp); os.execute("mkdir -p " .. tmp .. "/VotV")
os.getenv = function(k) if k == "LOCALAPPDATA" then return tmp end end
local ro = io.open; io.open = function(p, m) return ro((p:gsub("\\", "/")), m) end
local rr = os.remove; os.remove = function(p) return rr((p:gsub("\\", "/"))) end
print = function() end
local f = ro(tmp .. "/VotV/seasonweeks_settings.txt", "w"); f:write("enabled=1\nmin_days=3\nmax_days=4\nfade_days=1\n"); f:close()
f = ro(tmp .. "/VotV/seasonweeks_menu.txt", "w"); f:write("x"); f:close()
FindAllOf = function() return nil end; LoopInGameThreadWithDelay = function() end; StaticFindObject = function() end
dofile(arg[1])
local n = ro(tmp .. "/VotV/gradualseasons_settings.txt"):read("a")
io.stdout:write((n:find("min_days=3", 1, true) and "migrated OK" or "MIGRATION FAIL"), " / old menu ", (ro(tmp .. "/VotV/seasonweeks_menu.txt") and "STILL THERE" or "removed"), " / new menu title ", (ro(tmp .. "/VotV/gradualseasons_menu.txt"):read("a"):find("title=Gradual Seasons", 1, true) and "OK" or "FAIL"), "\n")
