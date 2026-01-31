#!/usr/bin/env bash
# toggl.sh — Toggl Track CLI wrapper with local caching
# Usage: toggl.sh <command> [args...]
#
# Commands:
#   current                      Show currently running timer
#   start <description> [-p project] [-t tag1,tag2]  Start a timer
#   stop                         Stop the current timer
#   today                        Show today's time entries
#   week                         Show this week's summary
#   projects                     List projects (cached)
#   recent [n]                   Show last n entries (default 10)
#   log <description> <duration> [-p project] [-d YYYY-MM-DD] [-t tag1,tag2]
#                                Log a completed time entry

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ -f "$SCRIPT_DIR/.env" ]] && source "$SCRIPT_DIR/.env"

TOGGL_TOKEN="${TOGGL_API_TOKEN:?Set TOGGL_API_TOKEN in .env or environment}"
WORKSPACE_ID="${TOGGL_WORKSPACE_ID:?Set TOGGL_WORKSPACE_ID in .env or environment}"
CACHE_DIR="$SCRIPT_DIR/.cache"
mkdir -p "$CACHE_DIR"

API="https://api.track.toggl.com/api/v9"
AUTH="$TOGGL_TOKEN:api_token"

# Helper: API call with quota headers logged
_api() {
  local method="$1" url="$2"
  shift 2
  local response
  response=$(curl -s -w '\n%{http_code}' -X "$method" -u "$AUTH" \
    -H "Content-Type: application/json" "$@" "$url")
  local http_code body
  http_code=$(echo "$response" | tail -1)
  body=$(echo "$response" | sed '$d')
  if [[ "$http_code" =~ ^(2[0-9][0-9]) ]]; then
    echo "$body"
  else
    echo "ERROR: HTTP $http_code" >&2
    echo "$body" >&2
    return 1
  fi
}

_get()  { _api GET  "$@"; }
_post() { _api POST "$@"; }
_put()  { _api PUT  "$@"; }
_patch(){ _api PATCH "$@"; }

# Cache projects locally (refresh if older than 1 hour)
_projects_cache() {
  local cache="$CACHE_DIR/projects.json"
  local age=99999
  if [[ -f "$cache" ]]; then
    age=$(( $(date +%s) - $(stat -c %Y "$cache") ))
  fi
  if [[ $age -gt 3600 ]]; then
    _get "$API/workspaces/$WORKSPACE_ID/projects?active=true" > "$cache"
  fi
  cat "$cache"
}

# Resolve project name (fuzzy) to ID
_resolve_project() {
  local query="$1"
  _projects_cache | python3 -c "
import json, sys
query = '$query'.lower()
projects = json.load(sys.stdin)
# exact match first
for p in projects:
    if p['name'].lower() == query:
        print(p['id']); sys.exit(0)
# substring match
matches = [p for p in projects if query in p['name'].lower()]
if len(matches) == 1:
    print(matches[0]['id']); sys.exit(0)
elif len(matches) > 1:
    print('AMBIGUOUS', file=sys.stderr)
    for m in matches:
        print(f'  - {m[\"name\"]} ({m[\"client_name\"] or \"no client\"})', file=sys.stderr)
    sys.exit(1)
else:
    print('NOT_FOUND', file=sys.stderr); sys.exit(1)
"
}

cmd_current() {
  local result
  result=$(_get "$API/me/time_entries/current")
  if [[ "$result" == "null" ]] || [[ -z "$result" ]]; then
    echo "No timer running."
  else
    echo "$result" | python3 -c "
import json, sys
from datetime import datetime, timezone
e = json.load(sys.stdin)
start = datetime.fromisoformat(e['start'].replace('Z','+00:00'))
elapsed = datetime.now(timezone.utc) - start
hours, rem = divmod(int(elapsed.total_seconds()), 3600)
mins, secs = divmod(rem, 60)
desc = e.get('description') or '(no description)'
pid = e.get('project_id') or ''
tags = ', '.join(e.get('tags') or [])
print(f'🔴 {desc}')
print(f'   Elapsed: {hours}h {mins}m {secs}s')
if pid: print(f'   Project ID: {pid}')
if tags: print(f'   Tags: {tags}')
print(f'   Started: {start.strftime(\"%Y-%m-%d %H:%M:%S UTC\")}')
"
  fi
}

cmd_start() {
  local desc="" project_id="" tags_csv=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -p|--project) shift; project_id=$(_resolve_project "$1") ;;
      -t|--tags) shift; tags_csv="$1" ;;
      *) desc="$1" ;;
    esac
    shift
  done

  if [[ -z "$desc" ]]; then
    echo "Usage: toggl.sh start <description> [-p project] [-t tag1,tag2]" >&2
    return 1
  fi

  local tags_json="[]"
  if [[ -n "$tags_csv" ]]; then
    tags_json=$(echo "$tags_csv" | python3 -c "import json,sys; print(json.dumps(sys.stdin.read().strip().split(',')))")
  fi

  local payload
  payload=$(python3 -c "
import json
from datetime import datetime, timezone
d = {
    'description': '$desc',
    'workspace_id': $WORKSPACE_ID,
    'start': datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
    'duration': -1,
    'created_with': 'friday-toggl',
    'tags': $tags_json
}
pid = '$project_id'
if pid: d['project_id'] = int(pid)
print(json.dumps(d))
")

  local result
  result=$(_post "$API/workspaces/$WORKSPACE_ID/time_entries" -d "$payload")
  echo "$result" | python3 -c "
import json, sys
e = json.load(sys.stdin)
print(f'✅ Started: {e.get(\"description\", \"(no desc)\")}')
if e.get('project_id'): print(f'   Project ID: {e[\"project_id\"]}')
"
}

cmd_stop() {
  local current
  current=$(_get "$API/me/time_entries/current")
  if [[ "$current" == "null" ]] || [[ -z "$current" ]]; then
    echo "No timer running."
    return 0
  fi
  local entry_id
  entry_id=$(echo "$current" | python3 -c "import json,sys; print(json.load(sys.stdin)['id'])")

  local result
  result=$(_patch "$API/workspaces/$WORKSPACE_ID/time_entries/$entry_id/stop")
  echo "$result" | python3 -c "
import json, sys
e = json.load(sys.stdin)
dur = e.get('duration', 0)
hours, rem = divmod(dur, 3600)
mins, secs = divmod(rem, 60)
print(f'⏹️  Stopped: {e.get(\"description\", \"(no desc)\")}')
print(f'   Duration: {hours}h {mins}m {secs}s')
"
}

cmd_today() {
  local today tomorrow
  today=$(date -u +%Y-%m-%dT00:00:00Z)
  tomorrow=$(date -u -d "+1 day" +%Y-%m-%dT00:00:00Z)
  local result
  result=$(_get "$API/me/time_entries?start_date=$today&end_date=$tomorrow")
  echo "$result" | python3 -c "
import json, sys
from datetime import datetime, timezone
entries = json.load(sys.stdin)
if not entries:
    print('No entries today.'); sys.exit(0)
total = 0
for e in entries:
    desc = e.get('description') or '(no desc)'
    dur = e.get('duration', 0)
    if dur < 0:  # running
        start = datetime.fromisoformat(e['start'].replace('Z','+00:00'))
        dur = int((datetime.now(timezone.utc) - start).total_seconds())
        marker = ' 🔴'
    else:
        marker = ''
    total += dur
    h, rem = divmod(dur, 3600)
    m, s = divmod(rem, 60)
    tags = ', '.join(e.get('tags') or [])
    tag_str = f' [{tags}]' if tags else ''
    print(f'  {h:>2}h {m:02d}m  {desc}{tag_str}{marker}')
th, trem = divmod(total, 3600)
tm, _ = divmod(trem, 60)
print(f'\\n  Total: {th}h {tm:02d}m')
"
}

cmd_week() {
  # Get Monday of this week
  local monday
  monday=$(python3 -c "
from datetime import datetime, timedelta, timezone
now = datetime.now(timezone.utc)
monday = now - timedelta(days=now.weekday())
print(monday.strftime('%Y-%m-%dT00:00:00Z'))
")
  local result
  local sunday
  sunday=$(python3 -c "
from datetime import datetime, timedelta, timezone
now = datetime.now(timezone.utc)
sunday = now + timedelta(days=6-now.weekday())
print(sunday.strftime('%Y-%m-%dT23:59:59Z'))
")
  result=$(_get "$API/me/time_entries?start_date=$monday&end_date=$sunday")
  echo "$result" | python3 -c "
import json, sys
from datetime import datetime, timezone
from collections import defaultdict

entries = json.load(sys.stdin)
if not entries:
    print('No entries this week.'); sys.exit(0)

by_day = defaultdict(list)
total = 0
for e in entries:
    day = e['start'][:10]
    dur = e.get('duration', 0)
    if dur < 0:
        start = datetime.fromisoformat(e['start'].replace('Z','+00:00'))
        dur = int((datetime.now(timezone.utc) - start).total_seconds())
    total += dur
    by_day[day].append((e.get('description') or '(no desc)', dur))

for day in sorted(by_day.keys()):
    day_total = sum(d for _, d in by_day[day])
    h, rem = divmod(day_total, 3600)
    m, _ = divmod(rem, 60)
    dt = datetime.strptime(day, '%Y-%m-%d')
    print(f'\\n{dt.strftime(\"%a %b %d\")} — {h}h {m:02d}m')
    for desc, dur in by_day[day]:
        dh, drem = divmod(dur, 3600)
        dm, _ = divmod(drem, 60)
        print(f'  {dh:>2}h {dm:02d}m  {desc}')

th, trem = divmod(total, 3600)
tm, _ = divmod(trem, 60)
print(f'\\n  Week total: {th}h {tm:02d}m')
"
}

cmd_projects() {
  _projects_cache | python3 -c "
import json, sys
projects = json.load(sys.stdin)
by_client = {}
for p in projects:
    client = p.get('client_name') or '(no client)'
    by_client.setdefault(client, []).append(p)
for client in sorted(by_client):
    print(f'\\n{client}:')
    for p in sorted(by_client[client], key=lambda x: x['name']):
        hours = p.get('actual_hours') or 0
        print(f'  {p[\"name\"]} ({hours}h)')
"
}

cmd_recent() {
  local n="${1:-10}"
  local result
  result=$(_get "$API/me/time_entries")
  echo "$result" | python3 -c "
import json, sys
entries = json.load(sys.stdin)[:$n]
if not entries:
    print('No recent entries.'); sys.exit(0)
for e in entries:
    desc = e.get('description') or '(no desc)'
    dur = e.get('duration', 0)
    day = e['start'][:10]
    if dur < 0:
        print(f'  {day}  🔴 running  {desc}')
    else:
        h, rem = divmod(dur, 3600)
        m, _ = divmod(rem, 60)
        print(f'  {day}  {h:>2}h {m:02d}m    {desc}')
"
}

cmd_log() {
  local desc="" duration="" project_id="" date_str="" tags_csv=""
  local positional=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -p|--project) shift; project_id=$(_resolve_project "$1") ;;
      -d|--date) shift; date_str="$1" ;;
      -t|--tags) shift; tags_csv="$1" ;;
      *)
        if [[ $positional -eq 0 ]]; then desc="$1"; positional=1
        elif [[ $positional -eq 1 ]]; then duration="$1"; positional=2
        fi
        ;;
    esac
    shift
  done

  if [[ -z "$desc" ]] || [[ -z "$duration" ]]; then
    echo "Usage: toggl.sh log <description> <duration> [-p project] [-d YYYY-MM-DD] [-t tags]" >&2
    echo "  Duration: e.g. 1h30m, 2h, 45m" >&2
    return 1
  fi

  local tags_json="[]"
  if [[ -n "$tags_csv" ]]; then
    tags_json=$(echo "$tags_csv" | python3 -c "import json,sys; print(json.dumps(sys.stdin.read().strip().split(',')))")
  fi

  local payload
  payload=$(python3 -c "
import json, re
from datetime import datetime, timezone, timedelta

dur_str = '$duration'
total_secs = 0
h_match = re.search(r'(\d+)h', dur_str)
m_match = re.search(r'(\d+)m', dur_str)
if h_match: total_secs += int(h_match.group(1)) * 3600
if m_match: total_secs += int(m_match.group(1)) * 60
if not h_match and not m_match:
    # try plain number as minutes
    total_secs = int(dur_str) * 60

date_str = '$date_str' or datetime.now(timezone.utc).strftime('%Y-%m-%d')
start = datetime.strptime(date_str, '%Y-%m-%d').replace(hour=9, tzinfo=timezone.utc)

d = {
    'description': '$desc',
    'workspace_id': $WORKSPACE_ID,
    'start': start.strftime('%Y-%m-%dT%H:%M:%SZ'),
    'duration': total_secs,
    'created_with': 'friday-toggl',
    'tags': $tags_json
}
pid = '$project_id'
if pid: d['project_id'] = int(pid)
print(json.dumps(d))
")

  local result
  result=$(_post "$API/workspaces/$WORKSPACE_ID/time_entries" -d "$payload")
  echo "$result" | python3 -c "
import json, sys
e = json.load(sys.stdin)
dur = e.get('duration', 0)
h, rem = divmod(dur, 3600)
m, _ = divmod(rem, 60)
print(f'✅ Logged: {e.get(\"description\", \"(no desc)\")} — {h}h {m:02d}m on {e[\"start\"][:10]}')
"
}

# Dispatch
case "${1:-help}" in
  current)  cmd_current ;;
  start)    shift; cmd_start "$@" ;;
  stop)     cmd_stop ;;
  today)    cmd_today ;;
  week)     cmd_week ;;
  projects) cmd_projects ;;
  recent)   shift; cmd_recent "$@" ;;
  log)      shift; cmd_log "$@" ;;
  help|*)
    echo "toggl.sh — Toggl Track CLI"
    echo ""
    echo "Commands:"
    echo "  current                  Show running timer"
    echo "  start <desc> [-p proj] [-t tags]  Start timer"
    echo "  stop                     Stop timer"
    echo "  today                    Today's entries"
    echo "  week                     This week's summary"
    echo "  projects                 List projects"
    echo "  recent [n]               Last n entries"
    echo "  log <desc> <dur> [-p proj] [-d date] [-t tags]"
    echo "                           Log completed entry"
    ;;
esac
