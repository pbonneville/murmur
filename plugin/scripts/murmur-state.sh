#!/bin/sh
# Tells Murmur what Claude Code is doing. The hooks run it with one word:
# thinking, waiting or done. It sends only that word, the session's and
# subagent's ids and the tool's name, and only to Murmur on this Mac. If
# Murmur isn't running it does nothing.
state=$1
# Drop the tool's own input and results, which could hold the same names.
input=$(sed -E 's/"tool_(input|calls)"[[:space:]]*:.*//')
first() { printf '%s' "$input" | grep -oE "\"$1\"[[:space:]]*:[[:space:]]*\"[A-Za-z0-9._:-]+\"" | head -n 1 | sed -E 's/.*"([^"]+)"$/\1/'; }
agent=$(first agent_id)
# A subagent carrying on ends its own wait, but shouldn't set a finished
# session back to thinking.
if [ "$state" = thinking ] && [ -n "$agent" ]; then state=resumed; fi
# The tool says which wait this is about, so another tool finishing at the
# same time doesn't end it.
curl -s -o /dev/null --connect-timeout 0.3 --max-time 1 \
  -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
  -d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"set_claude_state\",\"arguments\":{\"state\":\"$state\",\"session\":\"$(first session_id)\",\"agent\":\"$agent\",\"tool\":\"$(first tool_name)\"}}}" \
  "http://127.0.0.1:${MURMUR_PORT:-7531}/mcp" 2>/dev/null
exit 0
