import hashlib
import json
from pathlib import Path
import struct
import sys
import uuid

work = Path(sys.argv[1])
manifest = json.loads((work / 'package.manifest.json').read_text())
inputs = json.loads((work / 'runtime/inputs.json').read_text())
assert manifest['configuration'] == 'sheng_macos_defconfig'
assert manifest['os_profile'] == 'macos-27.3-26C5035r'
arguments = manifest['kernel_command_line'].split()
assert 'data-persist=2' in arguments and not any(arg.startswith('data-reset=') for arg in arguments)
assert uuid.UUID(inputs['data_volume_uuid']).int
seed = (work / 'runtime/data.dbr').read_bytes()
assert seed[:8] == b'DBRDISK1' and struct.unpack_from('<Q', seed, 16)[0] == 697 << 30
assert hashlib.sha256(seed).hexdigest() == inputs['inputs']['data_ramdisk']['sha256']
for item, path in [('boot.img', 'boot/boot-16gb.img'), ('payload.img', 'payload/payload.img')]:
    data = (work / path).read_bytes()
    assert manifest['outputs'][item]['bytes'] == len(data)
    assert manifest['outputs'][item]['sha256'] == hashlib.sha256(data).hexdigest()
    if item == 'boot.img':
        assert data.startswith(b'ANDROID!') and len(data) <= 192 << 20
    else:
        assert b'Initialize macOS Data and boot' in data
print('Verified boot, payload, Data seed and installation settings')
