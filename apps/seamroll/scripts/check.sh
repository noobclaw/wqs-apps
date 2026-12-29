#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -O -module-cache-path .build/modules ios/SeamRoll/{Raster,Join,Export,Store}.swift scripts/main.swift -o .build/engine
.build/engine
python3 - <<'PY'
import zlib, struct
f=open('.build/stress.png','rb')
assert f.read(8)==b'\x89PNG\r\n\x1a\n'
d=zlib.decompressobj()
buf=b''
n=0
while True:
    length,tag=struct.unpack('>I4s',f.read(8))
    data=f.read(length)
    assert zlib.crc32(tag+data)==int.from_bytes(f.read(4),'big')
    if tag==b'IHDR': assert struct.unpack('>II',data[:8])==(1080,72000)
    if tag==b'IEND': break
    if tag==b'IDAT':
        buf+=d.decompress(data)
        for i in range(len(buf)//4321):
            assert buf[4321*i:4321*i+5]==bytes([0,n//2400+1,64,137,255])
            n+=1
        buf=buf[len(buf)//4321*4321:]
assert d.eof and n==72000 and not buf
print('PNG CRC, stream and all 72000 rows verified')
PY
