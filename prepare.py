import hashlib
from pathlib import Path


def replace_once(path, before, after):
    source = path.read_text()
    if source.count(before) != 1:
        raise ValueError(f"Unexpected input in {path}: {before}")
    path.write_text(source.replace(before, after))


device = Path('device')
driver = device / 'drivers/ShengUfs'
layout = driver / 'RootLayout.h'
if hashlib.sha256(layout.read_bytes()).hexdigest() != 'a188e7886917d5b8e02f6e7dbab648f5b6ca798584557f1216f5abfcdde67ea9':
    raise ValueError('Unknown layout parser')
replace_once(layout, 'static const char wanted[] = "userdata";', 'static const char wanted[] = "unixnu";')
for message in ['duplicate userdata partition', 'no userdata partition', 'userdata first block read']:
    replace_once(layout, message, message.replace('userdata', 'unixnu'))
storage = device / 'package/SourceStorage.cpp'
for label in ['native_ufs_part_find("userdata"', 'ufsbench: no userdata', 'ufsbench userdata']:
    replace_once(storage, label, label.replace('userdata', 'unixnu'))
replace_once(device / 'board.toml', '"timeout" = 1\n', '"timeout" = 10\n')

tests = driver / 'tests/RootLayout.cpp'
replace_once(tests, 'i<8;++i)entries[56+2*i]="userdata"', 'i<6;++i)entries[56+2*i]="unixnu"')
replace_once(tests, '  expect([]{},true,0);', '''  expect([]{},true,0);
  auto android=[] {
    for(unsigned index=0;index<8;++index)entries[56+2*index]="userdata"[index];
  };
  expect(android,false,0);
  assert(reads==2);
  expect([]{entries[68]='X';},false,0);
  expect([&]{
    memcpy(entries+128,entries,128);
    android();put64(entries+40,100);entries[128+16]=3;
    userdata=101;put64(entries+128+32,userdata);
  },true,0);''')
