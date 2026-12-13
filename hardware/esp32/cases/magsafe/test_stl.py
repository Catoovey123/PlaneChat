#!/usr/bin/env python3
import struct, pathlib, sys
base=pathlib.Path(__file__).parent
expect={'shell.stl':(80,90,10),'lid.stl':(70,90,5),'assembly.stl':(80,90,15),'exploded.stl':(80,90,30),
'shell_magsafe_power.stl':(80,90,15),'lid_magsafe_power.stl':(70,90,5),'assembly_magsafe_power.stl':(80,90,20),
'shell_battery.stl':(80,90,18),'lid_battery.stl':(70,90,5),'assembly_battery.stl':(80,90,23)}
for name,(mx,my,mz) in expect.items():
    d=(base/name).read_bytes(); n=struct.unpack('<I',d[80:84])[0]
    assert len(d)==84+50*n and n>500, name
    pts=[]
    for i in range(n):
        v=struct.unpack('<12fH',d[84+50*i:84+50*(i+1)]); pts+= [v[3:6],v[6:9],v[9:12]]
    bb=[max(p[i] for p in pts)-min(p[i] for p in pts) for i in range(3)]
    assert bb[0]>=mx and bb[1]>=my and bb[2]>=mz, (name,bb)
    print(name,n,'tris bbox',[round(x,1) for x in bb],'OK')
scad=(base/'planechat_magsafe_esp32.scad').read_text()
for k in ['magsafe_ring_d = 56','board_w = 28','board_l = 55','antenna_bump','lanyard','magsafe_ring_id = 46','glue_channels','retention_lips','align_slot_l','variant','coil_d','battery_w']:
    assert k in scad,k
print('scad params OK')
bom=(base/'../../BOM-detailed.md').read_text()
for k in ['Base version','MagSafe-powered version','Battery-powered version','Qi wireless receiver','TP4056','IP5306','LiPo','Required']:
    assert k in bom,k
print('BOM OK')
