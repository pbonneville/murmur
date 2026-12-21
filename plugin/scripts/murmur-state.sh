#!/bin/sh
# Tells Murmur what Claude Code is doing. The hooks run it with one word:
# thinking, waiting or done. It sends only that word and the session's id,
# and only to Murmur on this Mac. If Murmur isn't running it does nothing.
state=$1
input=$(cat)
first() { printf '%s' "$input" | grep -oE "\"$1\"[[:space:]]*:[[:space:]]*\"[A-Za-z0-9._-]+\"" | head -n 1 | sed -E 's/.*"([^"]+)"$/\1/'; }
# A subagent carrying on ends a wait, but shouldn't set a finished session
# back to thinking.
if [ "$state" = thinking ] && [ -n "$(first agent_id)" ]; then state=resumed; fi
curl -s -o /dev/null --connect-timeout 0.3 --max-time 1 \
  -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
  -d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"set_claude_state\",\"arguments\":{\"state\":\"$state\",\"session\":\"$(first session_id)\"}}}" \
  "http://127.0.0.1:${MURMUR_PORT:-7531}/mcp" 2>/dev/null
exit 0
