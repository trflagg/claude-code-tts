#!/bin/bash
# Claude Code TTS Hook - Reads Claude's responses using kokoro-tts

# shellcheck source=hooks/tts-common.sh
. "$(dirname "$0")/tts-common.sh"

# Mute switch: `/tts off` creates the file this checks, `/tts on` removes it
if is_muted; then
  cat >/dev/null
  exit 0
fi
# An update still being prepared must not cut off this final reply
new_stamp
stamp=$(current_stamp)

# Mode, set by `/tts summary` or `/tts handsfree`
TTS_MODE=$(cat "$HOME/.claude/tts-mode" 2>/dev/null)

# Debug logging
echo "[$(date)] Kokoro TTS hook triggered" >> /tmp/kokoro-hook.log

# Read the hook input JSON from stdin
input=$(cat)

# Debug: Log the input
echo "[$(date)] Hook input: $input" >> /tmp/kokoro-hook.log

# Claude Code passes the finished reply directly, so there is no need to search
# the transcript, where an older reply could be picked up by mistake
last_message=$(echo "$input" | jq -r '.last_assistant_message // empty')
session_id=$(echo "$input" | jq -r '.session_id')

# Remember this reply so the PreToolUse hook never repeats it
if [ -n "$last_message" ]; then
  claim_text "$last_message" "$session_id"
fi

# The steps below expect a single line
claude_response=$(echo "$last_message" | tr '\n' ' ')

# Truncate to 5000 characters, or 20000 when reading whole replies
MAX_CHARS=5000
[ "$TTS_MODE" = "handsfree" ] && MAX_CHARS=20000
# In summary mode, keep a reply that has a summary whole: the summary comes last
if [ "$TTS_MODE" = "handsfree" ] || [[ "$claude_response" != *"<!-- TTS_SUMMARY"* ]]; then
  claude_response="${claude_response:0:$MAX_CHARS}"
fi

# Debug: Log what was extracted
echo "[$(date)] Extracted response: $claude_response" >> /tmp/kokoro-hook.log

# Only proceed if we got a response
if [ -n "$claude_response" ]; then
  echo "[$(date)] Sending to kokoro-tts" >> /tmp/kokoro-hook.log
  echo "[$(date)] Response length: ${#claude_response}" >> /tmp/kokoro-hook.log

  # Check if response contains TTS_SUMMARY marker (hands-free mode ignores it)
  if [ "$TTS_MODE" != "handsfree" ] && echo "$claude_response" | grep -q "<!-- TTS_SUMMARY"; then
    # Extract only the TTS_SUMMARY content
    # Note: $claude_response is already flattened to a single line by tr '\n' ' ' earlier
    # Uses awk with index() to extract text between markers on a single line
    tts_summary=$(echo "$claude_response" | awk '
      {
        start = index($0, "<!-- TTS_SUMMARY")
        if (start > 0) {
          rest = substr($0, start + 16)  # 16 = length("<!-- TTS_SUMMARY")
          end = index(rest, "TTS_SUMMARY -->")
          if (end > 0) {
            content = substr(rest, 1, end - 1)
            gsub(/^[[:space:]]+/, "", content)
            gsub(/[[:space:]]+$/, "", content)
            print content
          }
        }
      }
    ')

    if [ -n "$tts_summary" ]; then
      echo "[$(date)] Found TTS_SUMMARY, using summary content only" >> /tmp/kokoro-hook.log
      # Strip any markdown from TTS_SUMMARY content (e.g., **bold** -> bold)
      claude_response=$(echo "$tts_summary" | uv run --project "__CLAUDE_TTS_PROJECT_DIR__" python "__CLAUDE_TTS_PROJECT_DIR__/scripts/strip_markdown.py" 2>>/tmp/kokoro-hook.log || echo "$tts_summary")
    else
      echo "[$(date)] TTS_SUMMARY marker found but empty, falling back to full response" >> /tmp/kokoro-hook.log
    fi
  else
    echo "[$(date)] Reading full response, stripping markdown via strip_markdown.py" >> /tmp/kokoro-hook.log

    # Strip markdown formatting using mistune Python library
    # Full absolute path ensures script works regardless of current working directory
    claude_response=$(echo "$claude_response" | uv run --project "__CLAUDE_TTS_PROJECT_DIR__" python "__CLAUDE_TTS_PROJECT_DIR__/scripts/strip_markdown.py" 2>>/tmp/kokoro-hook.log || echo "$claude_response")
  fi

  echo "[$(date)] Final response for TTS (length: ${#claude_response})" >> /tmp/kokoro-hook.log

  speak "$claude_response" "$stamp" "$session_id"
else
  echo "[$(date)] No response found" >> /tmp/kokoro-hook.log
fi

# Exit successfully (non-blocking)
exit 0
