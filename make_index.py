# -*- coding: utf-8 -*-
import json
import os
import shutil

TEMPLATE = r"C:\AndroidBuild\tools\template.html"
ASSETS = r"C:\AndroidBuild\assets_yuhui"
OUT = r"C:\AndroidBuild\ios-public\Resources\web"
TITLE = "玉汇看图"

os.makedirs(OUT, exist_ok=True)
with open(TEMPLATE, encoding="utf-8") as f:
    html = f.read()

names = [line.strip() for line in open(os.path.join(ASSETS, "index.txt"), encoding="utf-8-sig") if line.strip()]
html = html.replace("__TITLE__", TITLE).replace("__DATA__", json.dumps(names, ensure_ascii=False))

meta = '''<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover">
<meta name="apple-mobile-web-app-capable" content="yes">
<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
<meta name="apple-mobile-web-app-title" content="玉汇看图">
<meta name="theme-color" content="#0e070a">
<meta name="format-detection" content="telephone=no">
<link rel="manifest" href="manifest.webmanifest">
<link rel="apple-touch-icon" href="icon-180.png">'''
html = html.replace('<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">', meta, 1)

safe = '''
#top{padding-top:calc(12px + env(safe-area-inset-top));}
#hud{padding-bottom:calc(10px + env(safe-area-inset-bottom));}
#panel{max-height:84vh;overflow:auto;}
'''
html = html.replace("</style>", safe + "</style>", 1)

old_import = """document.getElementById('btnImport').onclick = function(){
  if (window.Android && Android.pickFolder) Android.pickFolder(nextChapterNo());
  else toast('当前环境不支持导入');
};"""
new_import = """document.getElementById('btnImport').onclick = function(){
  if (window.Android && Android.pickFolder) { Android.pickFolder(nextChapterNo()); return; }
  const inp = document.createElement('input');
  inp.type = 'file';
  inp.accept = 'image/*';
  inp.multiple = true;
  inp.onchange = function(){
    const fs = Array.from(inp.files || []);
    if (!fs.length) return;
    const firstNew = items.length;
    fs.forEach(function(f){
      const u = URL.createObjectURL(f);
      items.push({ n: f.name, s: u, bg: u, c: 'IMP', l: '导入', imp: true });
    });
    rebuildChapters();
    show(firstNew);
    toast('已导入 ' + fs.length + ' 张（本次有效）');
  };
  inp.click();
};"""
assert old_import in html, "import handler not found"
html = html.replace(old_import, new_import, 1)

with open(os.path.join(OUT, "index.html"), "w", encoding="utf-8") as f:
    f.write(html)

for name in ("manifest.webmanifest", "icon-180.png", "icon-192.png", "icon-512.png"):
    shutil.copy2(os.path.join(ASSETS, name), os.path.join(OUT, name))

print("ios index built", len(names))
