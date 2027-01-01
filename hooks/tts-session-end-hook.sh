#!/bin/bash
# Claude Code SessionEnd Hook - Cleanup TTS processes and temporary files
# This hook is triggered when a Claude Code session ends

# shellcheck source=hooks/tts-common.sh
. "$(dirname "$0")/tts-common.sh"

# Read hook input
input=$(cat)

# Extract session information
session_id=$(echo "$input" | jq -r '.session_id')
reason=$(echo "$input" | jq -r '.reason')

# Log session end
echo "[$(date)] SessionEnd hook triggered for session $session_id (reason: $reason)" >> /tmp/kokoro-hook.log

# Stop speech from this session, but let another session keep talking
if [ "$(awk '{print $2}' "$OWNER_FILE" 2>/dev/null)" = "$session_id" ]; then
  silence
fi

# Clean up this session's temporary files. Others may be about to be read aloud.
rm -f "/tmp/kokoro-input.$session_id."?????? 2>/dev/null

# Forget what this session last said and where its last turn started
rm -f "/tmp/kokoro-turn-start.$session_id" "/tmp/kokoro-last-spoken.$session_id" 2>/dev/null

echo "[$(date)] Session cleanup completed for session $session_id" >> /tmp/kokoro-hook.log

# Exit successfully
exit 0
