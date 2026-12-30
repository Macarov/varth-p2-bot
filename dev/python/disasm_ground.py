import os, capstone
BASE = os.environ.get("VARTH_DEV_DIR") or os.path.join(os.path.expanduser("~"), "varth-dev")
rom=open(os.path.join(BASE, "varth_maincpu_rom.bin"),"rb").read()
md=capstone.Cs(capstone.CS_ARCH_M68K,capstone.CS_MODE_M68K_020)
md.detail=False
for start,n in [(0x01123A,180),(0x0828A2,90)]:
 print('='*15,hex(start))
 ins=list(md.disasm(rom[start:start+n*10],start))
 for i in ins[:n]:
  print(f"{i.address:06X}: {i.mnemonic:8s} {i.op_str}")
