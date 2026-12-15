from pathlib import Path
import re
root = Path(__file__).resolve().parents[1]
assert (root/'ios/Sources/ClassPlus.swift').is_file()
assert (root/'android/app/src/main/java/app/classplus/nativeapp/MainActivity.kt').is_file()
checks = {'.swift', '.kt', '.cpp', '.h', '.xml', '.kts', '.cmake'}
for p in root.rglob('*'):
    if not p.is_file(): continue
    if '.git' in p.parts: continue
    assert p.suffix not in {'.godot','.gd','.tscn','.pck','.dart'}, str(p)
    if p.suffix in checks or p.name=='CMakeLists.txt':
        s=p.read_text()
        assert not re.search(r'godot_cpp|godotengine|io\.flutter|WKWebView|android\.webkit|libgodot|libflutter',s,re.I), str(p)
assert len(list((root/'.github/workflows').glob('*.yml')))==1
print('PASS: native sources, no game engine, Flutter or embedded browser.')
