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

# Confirm matching model manifests, app version and restored screens.
import hashlib,json
for name in ("Progress","World","Games","School","OnlineGames","Settings","Profile","MoreGames","Messenger","AvatarPhoto"):
    assert (root/f"ios/Sources/{name}.swift").is_file(),name
    assert (root/f"android/app/src/main/java/app/classplus/nativeapp/{name}.kt").is_file() or name=="Settings",name
for source in (root/"ios/Sources/LocalAI.swift",root/"android/app/src/main/java/app/classplus/nativeapp/LocalAI.kt"):
    s=source.read_text()
    assert "1673006784" in s and "0291773ce268bde3399b600674992e2085d828848377808805e149040a7d6578" in s
    assert "e8e713d99f327fd01e47f1992a910a9e4cacf312" in s and "428730208" in s
    assert "<think>" in s and "</think>" in s
for kind,count in (("room",2),("hero",3),("avatar",3)):
    for i in range(count):
        name=f"{kind}{i}"
        a=root/f"ios/Sources/Assets.xcassets/{name}.imageset/{name}.png"
        b=root/f"android/app/src/main/res/drawable-nodpi/{name}.png"
        assert a.read_bytes()==b.read_bytes()
assert '3.3.0' in (root/'ios/project.yml').read_text()
assert '3.3.0' in (root/'android/app/build.gradle.kts').read_text()
print('PASS: restored native modules, mirrored assets and model manifest.')

# Both native clients expose identical root destinations and mini-game catalogue.
android = (root/'android/app/src/main/java/app/classplus/nativeapp/MainActivity.kt').read_text()
ios = (root/'ios/Sources/GlassStyle.swift').read_text()
for tab in ("Чаты","Помощник","Игры","Мир","Профиль"):
    assert f'"{tab}"' in android and f'"{tab}"' in ios,tab
assert 'case inbox,ai,games,world,profile' in ios
for game in ("Против компьютера","Два игрока","Онлайн с друзьями","Математика","Числовые плитки","Найди пары","Камень, ножницы, бумага","Сапёр","Пятнашки","Четыре в ряд","Угадай число"):
    assert game in (root/'ios/Sources/Games.swift').read_text()
    assert game in (root/'android/app/src/main/java/app/classplus/nativeapp/Games.kt').read_text()
print("PASS: matching root navigation and mini-game catalogue")

# Original iOS 26 five-tab Liquid Glass, with school still reachable through Profile.
assert 'TabView(selection:selection)' in ios
assert '#available(iOS 26.0,*)' in ios
assert 'dockGlass()' in android and 'indicator.animate()' in android
assert 'SchoolView(progress:progress)' in (root/'ios/Sources/Profile.swift').read_text()
assert 'showSchool()' in (root/'android/app/src/main/java/app/classplus/nativeapp/Profile.kt').read_text()
print("PASS: original five-tab dock and preserved school access")
