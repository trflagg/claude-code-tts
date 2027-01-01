#!/bin/bash
# Claude Code PreToolUse TTS Hook - Reads text that appears before tool uses

# shellcheck source=hooks/tts-common.sh
. "$(dirname "$0")/tts-common.sh"

# Mute switch: `/tts off` creates the file this checks, `/tts on` removes it
if is_muted; then
  cat >/dev/null
  exit 0
fi
stamp=$(current_stamp)

# Debug logging
echo "[$(date)] PreToolUse TTS hook triggered" >> /tmp/kokoro-hook.log

# Read the hook input JSON from stdin
input=$(cat)

# Debug: Log the input
echo "[$(date)] PreToolUse hook input: $input" >> /tmp/kokoro-hook.log

# A subagent's tool calls never appear in this transcript, so there is nothing to
# wait for and nothing to speak
if [ -n "$(echo "$input" | jq -r '.agent_id // empty')" ]; then
  echo "[$(date)] Skipping - tool call from a subagent" >> /tmp/kokoro-hook.log
  exit 0
fi

# Extract the transcript path and tool_use_id
transcript_path=$(echo "$input" | jq -r '.transcript_path')
current_tool_use_id=$(echo "$input" | jq -r '.tool_use_id')

echo "[$(date)] Current tool_use_id: $current_tool_use_id" >> /tmp/kokoro-hook.log

# Expand tilde to home directory if present
transcript_path="${transcript_path/#\~/$HOME}"

# The UserPromptSubmit hook records how long the transcript was when the user last
# sent a message. Reading only what came after it means an older reply can never
# be picked up. With no record, stay silent rather than risk repeating one.
session_id=$(echo "$input" | jq -r '.session_id')
turn_start=$(cat "/tmp/kokoro-turn-start.$session_id" 2>/dev/null)
if ! [[ "$turn_start" =~ ^[0-9]+$ ]]; then
  echo "[$(date)] Skipping - no record of where this turn starts" >> /tmp/kokoro-hook.log
  exit 0
fi
current_turn() { tail -c "+$((turn_start + 1))" "$transcript_path"; }

# The rest runs in the background. Claude Code can take several seconds to write
# its text to the transcript, and waiting here would hold up the tool.
(
tries=0
until current_turn | grep -E '"type": ?"assistant"' | grep -qF "$current_tool_use_id"; do
  tries=$((tries + 1))
  if [ "$tries" -ge 50 ]; then
    echo "[$(date)] Skipping - this tool call never reached the transcript" >> /tmp/kokoro-hook.log
    exit 0
  fi
  sleep 0.2
done
echo "[$(date)] Tool call found after $tries waits" >> /tmp/kokoro-hook.log

# Take Claude's latest text in this turn. Several tool calls can find the same
# text; only the first one to claim it speaks.
claude_response=$(current_turn |
  jq -cR 'fromjson? | select(.type == "assistant") | .message.content[]? | select(.type == "text") | .text' |
  tail -n 1 | jq -r .)
# Truncate to 5000 characters
claude_response="${claude_response:0:5000}"

# Debug: Log what was extracted
echo "[$(date)] PreToolUse extracted text: $claude_response" >> /tmp/kokoro-hook.log

# Check if response contains TTS_SUMMARY marker
# If it does, skip playback - let the Stop hook handle TTS_SUMMARY extraction
if echo "$claude_response" | grep -q "<!-- TTS_SUMMARY"; then
  echo "[$(date)] Skipping - message contains TTS_SUMMARY, let Stop hook handle it" >> /tmp/kokoro-hook.log
  exit 0
fi

# Only proceed if we got a response and it's not empty
if [ -n "$claude_response" ] && [ ${#claude_response} -gt 10 ]; then
  if ! claim_text "$claude_response" "$session_id"; then
    echo "[$(date)] Skipping - same text already played in this session" >> /tmp/kokoro-hook.log
    exit 0
  fi

  echo "[$(date)] Sending to kokoro-tts" >> /tmp/kokoro-hook.log
  echo "[$(date)] Response length: ${#claude_response}, stripping markdown via strip_markdown.py" >> /tmp/kokoro-hook.log

  # Strip markdown formatting using mistune Python library
  # Full absolute path ensures script works regardless of current working directory
  claude_response=$(echo "$claude_response" | uv run --project "__CLAUDE_TTS_PROJECT_DIR__" python "__CLAUDE_TTS_PROJECT_DIR__/scripts/strip_markdown.py" 2>>/tmp/kokoro-hook.log || echo "$claude_response")

  echo "[$(date)] Response after markdown strip (length: ${#claude_response})" >> /tmp/kokoro-hook.log

  speak "$claude_response" "$stamp" "$session_id"
else
  echo "[$(date)] No text before tool uses, or text too short (${#claude_response} chars)" >> /tmp/kokoro-hook.log
fi
) </dev/null >/dev/null 2>&1 &

# Exit successfully (non-blocking)
exit 0
