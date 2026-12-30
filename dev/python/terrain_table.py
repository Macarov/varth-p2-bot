import os, struct
BASE = os.environ.get("VARTH_DEV_DIR") or os.path.join(os.path.expanduser("~"), "varth-dev")
rom=open(os.path.join(BASE, "varth_maincpu_rom.bin"),"rb").read()
base=0x4A46
print("tileClass(byte2>>2) table 8 bytes: [0..7]")
for i in range(64):
 b=rom[base+8*i:base+8*i+8]
 print(f"{i:2d}: "+" ".join(f"{x:02X}" for x in b))
