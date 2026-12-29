import json
from pathlib import Path
from xml.sax.saxutils import escape
root=Path(__file__).resolve().parents[1]
langs='en zh-Hant zh-Hans ja ko de fr es pt-BR it'.split()
rows=[row.split('|') for row in (root/'scripts/strings.txt').read_text().splitlines()]
assert all(len(row)==11 for row in rows)
for n,lang in enumerate(langs,1):
    items={row[0]:row[n] for row in rows}
    folder=root/'ios/TileGrid'/(lang+'.lproj')
    folder.mkdir(exist_ok=True)
    for name,table in [('Localizable',items),('InfoPlist',dict(CFBundleDisplayName='TileGrid',NSPhotoLibraryAddUsageDescription=items['permission']))]:
        (folder/(name+'.strings')).write_text(''.join(f'"{k}" = {json.dumps(v,ensure_ascii=False)};\n' for k,v in table.items()))
    suffix={'en':'','zh-Hans':'-b+zh+Hans','zh-Hant':'-b+zh+Hant','pt-BR':'-pt-rBR'}.get(lang,'-'+lang)
    folder=root/'android/app/src/main/res'/('values'+suffix)
    folder.mkdir(exist_ok=True)
    (folder/'strings.xml').write_text('<resources>\n'+''.join(f'    <string name="tg_{k}">"{escape(v)}"</string>\n' for k,v in items.items())+'</resources>\n')
