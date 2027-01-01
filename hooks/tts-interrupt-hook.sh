#!/bin/bash
# TTS Interrupt Hook - Stops ongoing TTS playback when user submits a new prompt
# This hook is triggered when the user submits a new message to Claude

# shellcheck source=hooks/tts-common.sh
. "$(dirname "$0")/tts-common.sh"

# Debug logging
echo "[$(date)] TTS Interrupt hook triggered" >> /tmp/kokoro-hook.log

# Record how long the transcript is now, so the PreToolUse hook only reads text
# that Claude writes after this message
input=$(cat)
session_id=$(echo "$input" | jq -r '.session_id')
transcript_path=$(echo "$input" | jq -r '.transcript_path')
transcript_path="${transcript_path/#\~/$HOME}"
if [ -f "$transcript_path" ]; then
  turn_start=$(wc -c < "$transcript_path" | tr -d ' ')
elif [ -n "$transcript_path" ] && [ "$transcript_path" != "null" ]; then
  turn_start=0  # first message of a session: the file does not exist yet
else
  turn_start=unknown  # the PreToolUse hook stays silent
fi
echo "$turn_start" > "/tmp/kokoro-turn-start.$session_id"

# Claude Code also runs this hook when a background agent or another session
# reports in. Nobody asked for quiet then, so let the current speech go on.
prompt=$(echo "$input" | jq -r '.prompt // empty')
log "Message starts with: ${prompt:0:60}"
case "$prompt" in
  *"<task-notification>"*|*"<agent-message "*) log "Automatic message - not stopping speech" ;;
  *) silence ;;
esac

# Tell Claude how to write its reply. Anything printed here is added to the prompt.
if [ ! -f "$HOME/.claude/tts-muted" ]; then
  if [ "$(cat "$HOME/.claude/tts-mode" 2>/dev/null)" = "handsfree" ]; then
    cat <<'EOF'
TTS hands-free mode is on: the user is listening, not reading, and the whole
reply is spoken aloud. This replaces the TTS summary instructions in CLAUDE.md,
so do not add a TTS summary. Write for the ear: plain sentences in short
paragraphs, with no headings, lists, tables, code, file paths or URLs. Inline
code is silently dropped from speech, so describe commands and files in words.
If the user must see or copy something exact, say so and still show it. Keep it
brief, and put any question for the user at the very end.
If a slash command asks for a fixed reply, give only that reply.
EOF
  else
    cat <<'EOF'
TTS summary mode is on: only the summary is spoken aloud. End the reply with a
conversational summary of 1-3 sentences in exactly this format:
<!-- TTS_SUMMARY
summary text here
TTS_SUMMARY -->
If a slash command asks for a fixed reply, give only that reply.
EOF
  fi
fi

# Exit successfully (non-blocking)
exit 0
