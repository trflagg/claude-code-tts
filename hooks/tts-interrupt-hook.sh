#!/bin/bash
# TTS Interrupt Hook - Stops ongoing TTS playback when user submits a new prompt
# This hook is triggered when the user submits a new message to Claude

# Matches the speaker by its full command line. macOS lists it as "python", so
# matching the name "kokoro-tts" finds nothing. Starting at ^ keeps this from
# matching a shell or editor that merely mentions kokoro-tts.
SPEAKER='^[^ ]*[Pp]ython[^ ]* [^ ]*/kokoro-tts /tmp/kokoro-'

# Audio ducking configuration - restores music volume when TTS is interrupted
AUDIO_DUCK_SCRIPT="__CLAUDE_TTS_PROJECT_DIR__/scripts/audio-duck.sh"

# Debug logging
echo "[$(date)] TTS Interrupt hook triggered - stopping ongoing TTS playback" >> /tmp/kokoro-hook.log

# Record how long the transcript is now, so the PreToolUse hook only reads text
# that Claude writes after this message
input=$(cat)
session_id=$(echo "$input" | jq -r '.session_id')
transcript_path=$(echo "$input" | jq -r '.transcript_path')
transcript_path="${transcript_path/#\~/$HOME}"
if [ -f "$transcript_path" ]; then
  wc -c < "$transcript_path" | tr -d ' ' > "/tmp/kokoro-turn-start.$session_id"
else
  echo 0 > "/tmp/kokoro-turn-start.$session_id"  # first message of a session
fi

# Kill all running kokoro-tts processes and log the result
if pkill -9 -f "$SPEAKER" 2>/dev/null; then
  echo "[$(date)] Successfully stopped kokoro-tts process" >> /tmp/kokoro-hook.log

  # Restore audio volume since TTS was interrupted
  if [ -x "$AUDIO_DUCK_SCRIPT" ]; then
    echo "[$(date)] Restoring audio after interrupt" >> /tmp/kokoro-hook.log
    "$AUDIO_DUCK_SCRIPT" restore >/dev/null
  fi
else
  echo "[$(date)] No kokoro-tts process was running" >> /tmp/kokoro-hook.log
fi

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
