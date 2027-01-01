#!/bin/bash
# Claude Code SessionEnd Hook - Cleanup TTS processes and temporary files
# This hook is triggered when a Claude Code session ends

# Matches the speaker by its full command line. macOS lists it as "python", so
# matching the name "kokoro-tts" finds nothing. Starting at ^ keeps this from
# matching a shell or editor that merely mentions kokoro-tts.
SPEAKER='^[^ ]*[Pp]ython[^ ]* [^ ]*/kokoro-tts /tmp/kokoro-'

# Read hook input
input=$(cat)

# Extract session information
session_id=$(echo "$input" | jq -r '.session_id')
reason=$(echo "$input" | jq -r '.reason')

# Log session end
echo "[$(date)] SessionEnd hook triggered for session $session_id (reason: $reason)" >> /tmp/kokoro-hook.log

# Kill any running kokoro-tts processes
if pkill -9 -f "$SPEAKER" 2>/dev/null; then
  echo "[$(date)] Killed running kokoro-tts processes" >> /tmp/kokoro-hook.log
fi

# Clean up TTS temporary files (both legacy fixed names and mktemp patterns)
rm -f /tmp/kokoro-input.txt /tmp/kokoro-pretool-input.txt 2>/dev/null
rm -f /tmp/kokoro-input.?????? /tmp/kokoro-pretool-input.?????? 2>/dev/null

# Forget where this session's last turn started
rm -f "/tmp/kokoro-turn-start.$session_id" 2>/dev/null

# Clean up hash tracking files for fresh start in next session
rm -f /tmp/kokoro-pretool-last-hash.txt /tmp/kokoro-pretool-last-time.txt 2>/dev/null

echo "[$(date)] Session cleanup completed for session $session_id" >> /tmp/kokoro-hook.log

# Exit successfully
exit 0
