"""Generate Android mipmaps + Windows .ico from assets/icon.png (placeholder
option 1 until Mohamed picks the final icon)."""
import pathlib, sys
from PIL import Image
root = pathlib.Path(sys.argv[1])
src = Image.open(root/'assets/icon.png').convert('RGBA')
mobile = root/'apps/aura_mobile/android/app/src/main/res'
sizes = {'mipmap-mdpi':48,'mipmap-hdpi':72,'mipmap-xhdpi':96,
         'mipmap-xxhdpi':144,'mipmap-xxxhdpi':192}
for folder, size in sizes.items():
    d = mobile/folder
    d.mkdir(parents=True, exist_ok=True)
    src.resize((size,size), Image.LANCZOS).save(d/'ic_launcher.png')
win = root/'apps/aura_windows/windows/runner/resources'
win.mkdir(parents=True, exist_ok=True)
src.save(win/'app_icon.ico', sizes=[(16,16),(32,32),(48,48),(64,64),(128,128),(256,256)])
print('icons generated')
