import pathlib
import struct
import sys
folder = pathlib.Path(sys.argv[1])
chunks = []
for kind, name in [(b"icp4","16x16"),(b"icp5","32x32"),(b"ic07","128x128"),(b"ic08","256x256"),(b"ic09","512x512"),(b"ic10","512x512@2x")]:
    data = (folder / ("icon_" + name + ".png")).read_bytes()
    chunks.append(kind + struct.pack(">I",len(data)+8) + data)
body = b"".join(chunks)
pathlib.Path(sys.argv[2]).write_bytes(b"icns" + struct.pack(">I",len(body)+8) + body)
