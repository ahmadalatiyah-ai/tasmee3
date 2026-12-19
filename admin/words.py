#!/usr/bin/env python3
"""Writes admin/words.json: the wording the apps show, for the panel's «عبارات التطبيق».
Run from the repo root after changing the apps' wording: python3 admin/words.py"""
import glob, json, re

AR = re.compile(r"[\u0600-\u06FF]")
# A plain literal: no interpolation, no escapes.
MARKS = re.compile(r"[\u064B-\u0652\u0670\u06E1]")
LIT = re.compile(r'"((?:[^"\\$])+)"')
# Not wording: the apps' own checks, and the engines' vocabulary.
SKIP = ("Look.swift", "Look.kt", "Tests.swift", "Bench.swift", "TestRecording.swift", "Arabic.swift", "TilawaText.swift", "Voice.swift", "Session.swift", "SpeechEngine.swift")

def strings(pattern, comment):
    out = {}
    for path in sorted(glob.glob(pattern, recursive=True)):
        if path.endswith(SKIP) or "/test/" in path or "/core/" in path: continue
        for line in open(path, encoding="utf-8"):
            code = line.split(comment)[0] if line.lstrip().startswith(comment) else line
            if "assert(" in code or "print(" in code or "Log." in code: continue
            for s in LIT.findall(code):
                s = s.strip()
                # Fully vowelled is a sample of a sacred text (the basmala, a line of a ziyara), not wording.
                if AR.search(s) and len(s) > 1 and len(MARKS.findall(s)) * 4 < len(s): out.setdefault(s, path.split("/")[-1])
    return out

words = strings("ios/Tasmee3/*.swift", "//")
for k, v in strings("android/app/src/main/java/**/*.kt", "//").items(): words.setdefault(k, v)
rows = sorted(([k, v] for k, v in words.items()), key=lambda r: (r[1], r[0]))
json.dump(rows, open("admin/words.json", "w", encoding="utf-8"), ensure_ascii=False, indent=0)
print(len(rows), "strings")
