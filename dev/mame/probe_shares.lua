-- probe_shares.lua : check available RAM shares and whether region reads work
local machine = manager.machine
-- Output/input directory: VARTH_DEV_DIR, else %USERPROFILE%/varth-dev/
local BASE = nil
pcall(function()
  local override = os.getenv("VARTH_DEV_DIR")
  if override and override ~= "" then
    override = override:gsub("\\", "/")
    if override:sub(-1) ~= "/" then override = override .. "/" end
    BASE = override
  else
    local home = os.getenv("USERPROFILE") or os.getenv("HOME") or "."
    BASE = home:gsub("\\", "/") .. "/varth-dev/"
  end
end)
if not BASE then BASE = "./varth-dev/" end
local f = assert(io.open(BASE .. "shares.txt", "w"))
local function log(s) f:write(tostring(s), "\n"); f:flush() end
for k, v in pairs(machine.memory.shares) do
  local ok, size = pcall(function() return v.size end)
  log(string.format("share %s size=%s", tostring(k), tostring(size)))
end
local ok, s = pcall(function() return machine.memory.shares["gfxram"] end)
log("share gfxram direct: " .. tostring(ok) .. " -> " .. tostring(s))
if s then
  local ok2, v = pcall(function() return s:read_u8(0x18000) end)
  log("read gfxram[0x18000] => " .. tostring(ok2) .. " " .. tostring(v))
end
local cpu = machine.devices[":maincpu"]
log("cpu=" .. tostring(cpu))
if cpu then
  local ok3, v3 = pcall(function() return cpu.spaces.program:read_u8(0x918000) end)
  log("space read 0x918000 => " .. tostring(ok3) .. " " .. tostring(v3))
  for name, sp in pairs(cpu.spaces) do log("space " .. tostring(name)) end
end
f:close()
