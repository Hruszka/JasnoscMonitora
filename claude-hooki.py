#!/usr/bin/env python3
"""Dodaje (lub z --usun zdejmuje) hooki ramki w ~/.claude/settings.json. Przed zmianą robi kopię."""
import json, os, pathlib, shlex, shutil, sys, time

HOOK = pathlib.Path(__file__).resolve().parent / "ramka-hook.sh"
KOMENDA = shlex.quote(str(HOOK))
ZDARZENIA = {"UserPromptSubmit": None, "PreToolUse": "AskUserQuestion|ExitPlanMode", "PermissionRequest": "*", "PostToolUse": "*",
             "PostToolUseFailure": "*", "Stop": None, "StopFailure": None, "SubagentStop": None, "Interrupt": None, "SessionEnd": None}

plik = pathlib.Path(os.environ.get("CLAUDE_CONFIG_DIR", "~/.claude")).expanduser() / "settings.json"
if not plik.parent.is_dir(): sys.exit("Nie znalazłem Claude Code, pomijam ramkę.")
stare = plik.read_text() if plik.exists() else "{}"
u = json.loads(stare or "{}")
h = u.setdefault("hooks", {})
for z in list(h):  # najpierw usuń nasze wpisy, cudzych nie ruszaj
    for g in h[z]: g["hooks"] = [x for x in g.get("hooks", []) if "ramka-hook.sh" not in x.get("command", "")]
    h[z] = [g for g in h[z] if g["hooks"]]
    if not h[z]: del h[z]
if "--usun" not in sys.argv:
    for z, m in ZDARZENIA.items():
        h.setdefault(z, []).append(({"matcher": m} if m else {}) | {"hooks": [{"type": "command", "command": KOMENDA, "timeout": 5}]})
if not h: del u["hooks"]
nowe = json.dumps(u, indent=2, ensure_ascii=False) + "\n"
if nowe != stare:
    if plik.exists(): shutil.copy2(plik, plik.with_name(f"settings.json.kopia-{time.strftime('%Y%m%d-%H%M%S')}"))
    plik.write_text(nowe)
print("Hooki Claude:", "usunięte" if "--usun" in sys.argv else "gotowe")
