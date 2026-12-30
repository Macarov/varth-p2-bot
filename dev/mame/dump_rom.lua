-- dump_rom.lua : one-shot dump of the m68k program ROM region for offline hitbox analysis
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
local OUT = BASE .. "varth_maincpu_rom.bin"
local machine = manager.machine
local reg = machine.memory.regions[":maincpu"]
local f = assert(io.open(OUT, "wb"))
local CH = 1024
local n = reg.size
local t = {}
for base = 0, n - 1, CH do
  local cnt = math.min(CH, n - base)
  for i = 0, cnt - 1 do t[i + 1] = reg:read_u8(base + i) end
  f:write(string.char(table.unpack(t, 1, cnt)))
end
f:close()
local lf = io.open(BASE .. "varth_rom_dump.txt", "w")
lf:write("size=" .. tostring(n) .. "\n"); lf:close()
