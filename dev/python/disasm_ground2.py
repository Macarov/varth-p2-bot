import os, capstone, struct
BASE = os.environ.get("VARTH_DEV_DIR") or os.path.join(os.path.expanduser("~"), "varth-dev")
rom=open(os.path.join(BASE, "varth_maincpu_rom.bin"),"rb").read()
md=capstone.Cs(capstone.CS_ARCH_M68K,capstone.CS_MODE_M68K_020)
for start,end in [(0x112B0,0x112F0),(0x44A0,0x4550),(0x4500,0x4570),(0x3E2A,0x3E60)]:
 print('='*15,hex(start),rom[start:end].hex(' '))
 for i in md.disasm(rom[start:end],start):
  print(f"{i.address:06X}: {i.mnemonic:8s} {i.op_str}")
