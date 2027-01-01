#!/bin/bash
# Claude Code TTS Hook - Reads Claude's responses using kokoro-tts

# Mute switch: `/tts off` creates this file, `/tts on` removes it
if [ -f "$HOME/.claude/tts-muted" ]; then
  cat >/dev/null
  exit 0
fi

# Mode, set by `/tts summary` or `/tts handsfree`
TTS_MODE=$(cat "$HOME/.claude/tts-mode" 2>/dev/null)

# Matches the speaker by its full command line. macOS lists it as "python", so
# matching the name "kokoro-tts" finds nothing. Starting at ^ keeps this from
# matching a shell or editor that merely mentions kokoro-tts.
SPEAKER='^[^ ]*[Pp]ython[^ ]* [^ ]*/kokoro-tts /tmp/kokoro-'

# Voice configuration - can be set via KOKORO_VOICE env var in ~/.claude/settings.json
VOICE="${KOKORO_VOICE:-af_sky}"

# Audio ducking configuration - lowers Apple Music volume while TTS plays (like Google Maps in CarPlay)
# macOS only - uses AppleScript to control Apple Music's internal volume
AUDIO_DUCK_ENABLED="${AUDIO_DUCK_ENABLED:-true}"
AUDIO_DUCK_SCRIPT="__CLAUDE_TTS_PROJECT_DIR__/scripts/audio-duck.sh"

# Debug logging
echo "[$(date)] Kokoro TTS hook triggered" >> /tmp/kokoro-hook.log

# Read the hook input JSON from stdin
input=$(cat)

# Debug: Log the input
echo "[$(date)] Hook input: $input" >> /tmp/kokoro-hook.log

# Claude Code passes the finished reply directly, so there is no need to search
# the transcript, where an older reply could be picked up by mistake
last_message=$(echo "$input" | jq -r '.last_assistant_message // empty')

# Remember this reply so the PreToolUse hook never repeats it. The text is cut to
# the same length as in that hook, so the hashes match.
if [ -n "$last_message" ]; then
  echo "${last_message:0:5000}" | md5sum | awk '{print $1}' > /tmp/kokoro-pretool-last-hash.txt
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
  echo "[$(date)] Sending to kokoro-tts with $VOICE voice" >> /tmp/kokoro-hook.log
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

  # Claim the audio before stopping the old speaker, so the old speaker's watcher
  # does not turn the music back up while the new one talks
  echo "starting" > /tmp/kokoro-owner

  # Kill any existing TTS processes to prevent overlapping audio
  # This ensures the final response "wins" over any PreToolUse audio still playing
  if pkill -9 -f "$SPEAKER" 2>/dev/null; then
    echo "[$(date)] Killed existing kokoro-tts process" >> /tmp/kokoro-hook.log
  fi

  # Save response to secure temp file to avoid pipe blocking issues
  # Use mktemp with restrictive permissions for security
  tmpfile=$(mktemp /tmp/kokoro-input.XXXXXX)
  chmod 600 "$tmpfile"
  echo "$claude_response" > "$tmpfile"

  # Audio ducking: lower other audio before TTS starts
  if [ "$AUDIO_DUCK_ENABLED" = "true" ] && [ -x "$AUDIO_DUCK_SCRIPT" ]; then
    echo "[$(date)] Ducking audio before TTS" >> /tmp/kokoro-hook.log
    "$AUDIO_DUCK_SCRIPT" duck
  fi

  # Run kokoro-tts in background and capture PID for audio ducking restore
  kokoro-tts "$tmpfile" --voice "$VOICE" --stream --model "MODEL_PATH_PLACEHOLDER/kokoro-v1.0.onnx" --voices "MODEL_PATH_PLACEHOLDER/voices-v1.0.bin" >>/tmp/kokoro-hook.log 2>&1 &
  TTS_PID=$!
  echo "$TTS_PID" > /tmp/kokoro-owner
  echo "[$(date)] Started kokoro-tts with PID: $TTS_PID" >> /tmp/kokoro-hook.log

  # In background: wait for TTS to finish, then restore audio volume
  if [ "$AUDIO_DUCK_ENABLED" = "true" ] && [ -x "$AUDIO_DUCK_SCRIPT" ]; then
    (
      while kill -0 "$TTS_PID" 2>/dev/null; do
        sleep 0.5
      done
      # Newer speech may have taken over; then it restores the audio instead
      if [ "$(cat /tmp/kokoro-owner 2>/dev/null)" = "$TTS_PID" ]; then
        echo "[$(date)] TTS finished, restoring audio" >> /tmp/kokoro-hook.log
        "$AUDIO_DUCK_SCRIPT" restore
      fi
    ) &
  fi
else
  echo "[$(date)] No response found" >> /tmp/kokoro-hook.log
fi

# Exit successfully (non-blocking)
exit 0
