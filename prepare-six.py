"""Prepare a private copy of the pinned mixed-KV export."""
import hashlib
import struct
import sys
from pathlib import Path

source = Path(sys.argv[1])
blob = (source / "aoti_cuda_blob.ptd").resolve(strict=True)
data = bytearray((source / "model.pte").read_bytes())
if hashlib.sha256(data).hexdigest() != "d4f4e28bd6d9fb2af4f9833a98489d20d4de9793b65d9cae4bbc7e44b1866c03":
    sys.exit("Unexpected model.pte checksum")
offset = 0
edits = []
while True:
    start = data.find(b"\x7fELF\x02\x01", offset)
    if start < 0:
        break
    offset = start + 1
    if data[start+18:start+20] != b">\0":
        continue
    table = start + struct.unpack_from("<Q", data, start + 32)[0]
    size, count = struct.unpack_from("<HH", data, start + 54)
    if size != 56:
        sys.exit("Unexpected ELF header")
    for pos in range(table, table + count * size, size):
        if struct.unpack_from("<II", data, pos) == (0x6474E551, 7):
            edits.append(pos + 4)
if len(edits) != 15:
    sys.exit("Unexpected GNU stack flags")
for pos in edits:
    data[pos] = 6  # RW, no execute
dest = Path("safe-nvfp4")
dest.mkdir()
(dest / "model.pte").write_bytes(data)
(dest / "aoti_cuda_blob.ptd").symlink_to(blob)
