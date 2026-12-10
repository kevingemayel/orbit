#!/usr/bin/env bash
# Work the Ask inbox from a Claude session, as the administrator's assistant.
#
# Nothing in Orbit calls an AI. When the administrator tells their Claude
# session to work the inbox, the session runs this script: it reads the open
# requests and posts replies that Orbit shows labelled "Assistant (Claude)"
# under the administrator's name. Every call runs as that administrator, so the
# same database checks apply as in the app (ask_queue / ask_post /
# ask_set_status only touch requests in companies they administer).
#
# Needs: the Supabase Management API reachable with its Authorization header
# added by the environment (cloud sessions), jq and curl.
#   ASK_AS_USER   the administrator's auth user id (uuid). Required.
#   SB_REF        project ref, default hlkwzbkgkwywomuvilwe.
#
# Usage:
#   supabase/ask-inbox.sh list            requests waiting on a reply (JSON)
#   supabase/ask-inbox.sh list all        every request, any status
#   supabase/ask-inbox.sh reply <id> <file|->   post the file's text (or stdin) as an assistant reply
#   supabase/ask-inbox.sh done <id>       mark a request done
#   supabase/ask-inbox.sh reopen <id>     reopen a request
set -euo pipefail
REF="${SB_REF:-hlkwzbkgkwywomuvilwe}"
: "${ASK_AS_USER:?set ASK_AS_USER to the administrator user id}"
[[ "$ASK_AS_USER" =~ ^[0-9a-f-]{36}$ ]] || { echo "ASK_AS_USER is not a uuid" >&2; exit 2; }

run_sql() {
  # One request = one transaction, so the claims set first are the caller for the rest.
  local claims="{\"sub\":\"$ASK_AS_USER\",\"role\":\"authenticated\"}"
  local sql="select set_config('request.jwt.claims', '$claims', true); $1"
  curl -sS -X POST "https://api.supabase.com/v1/projects/$REF/database/query" \
    -H 'Content-Type: application/json' \
    --data "$(jq -n --arg q "$sql" '{query:$q}')"
}
uuid() { [[ "${1:-}" =~ ^[0-9a-f-]{36}$ ]] || { echo "request id must be a uuid" >&2; exit 2; }; }
dq() { # dollar-quote text with a tag that cannot occur in it
  local tag="a$(od -An -N6 -tx1 /dev/urandom | tr -d ' \n')"
  printf '$%s$%s$%s$' "$tag" "$1" "$tag"
}

case "${1:-}" in
  list)
    all=false; [[ "${2:-}" == "all" ]] && all=true
    run_sql "select public.ask_queue($all) as queue;" | jq '.[0].queue // .' ;;
  reply)
    uuid "${2:-}"; src="${3:--}"
    if [[ "$src" == "-" ]]; then body="$(cat)"; else body="$(cat "$src")"; fi
    [[ -n "${body// }" ]] || { echo "empty reply" >&2; exit 2; }
    run_sql "select public.ask_post('$2'::uuid, $(dq "$body"), true) as message_id;" | jq . ;;
  done|reopen)
    uuid "${2:-}"; st=done; [[ "$1" == "reopen" ]] && st=open
    run_sql "select public.ask_set_status('$2'::uuid, '$st') as status;" | jq . ;;
  *)
    sed -n '2,22p' "$0"; exit 2 ;;
esac
