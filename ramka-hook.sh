#!/bin/sh
# Hook Claude Code -> kolorowa ramka na ekranie (apka „Jasność monitora” obserwuje folder D).
# Stan wynika ze zdarzenia na stdin. Nic nie wypisuje i zawsze kończy się 0, żeby nie wpływać na Claude.
D="$HOME/Library/Application Support/JasnoscMonitora/claude"
[ -d "$D" ] || exit 0
case "$CLAUDE_CODE_ENTRYPOINT" in sdk-*) exit 0;; esac # przebiegi bez człowieka (claude -p) nie migają
exec 2>/dev/null
W=$(/usr/bin/jq -r '
  def czysc: tostring | gsub("[^A-Za-z0-9_-]"; "");
  (.session_id // "" | czysc) as $s | (.agent_id // "" | czysc) as $a |
  (if .hook_event_name == "PermissionRequest" or .hook_event_name == "PreToolUse" then
     (if (.tool_name | IN("AskUserQuestion", "ExitPlanMode")) then "pytanie" elif .hook_event_name == "PermissionRequest" then "zgoda" else "nic" end)
   elif .hook_event_name == "StopFailure" then (if $a == "" then "blad" else "nic" end)
   elif .hook_event_name == "Stop" then
     (if any(.background_tasks[]?; .status == "running" and (.type | IN("subagent", "workflow"))) then "zgas"
      elif (.last_assistant_message // "" | test("\\?[*_\\s]*$")) then "pytanie" else "gotowe" end)
   else "zgas" end) as $stan |
  # Narzędzie podagenta gasi tylko jego prośbę; koniec tury gasi całą sesję.
  (if .hook_event_name | IN("PostToolUse", "PostToolUseFailure", "PermissionRequest", "PreToolUse", "SubagentStop") then "agent" else "sesja" end) as $zakres |
  "\($s) \($stan) \($zakres) \($a)"')
set -- $W
S=$1; T=$2; Z=$3; A=$4
[ -n "$T" ] && [ "$T" != nic ] || exit 0
K="$S+$A"
if [ "$Z" = agent ]; then set -- "$D/$K".*; else set -- "$D/$S+"*; fi
for f; do [ -e "$f" ] && [ "$f" != "$D/$K.$T" ] && rm -f "$f"; done
[ "$T" = zgas ] || : > "$D/$K.$T"
exit 0
