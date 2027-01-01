#!/bin/bash
# Control Claude Code TTS: whether it speaks, and which mode it uses.
# Usage: tts-toggle.sh [on|off|summary|handsfree|toggle|status]   (default: toggle)
#
# ~/.claude/tts-muted  exists while speech is off
# ~/.claude/tts-mode   holds one word, summary or handsfree, so the two modes
#                      can never both be active. Missing means summary.

# Matches the speaker by its full command line. macOS lists it as "python", so
# matching the name "kokoro-tts" finds nothing. Starting at ^ keeps this from
# matching a shell or editor that merely mentions kokoro-tts.
SPEAKER='^[^ ]*[Pp]ython[^ ]* [^ ]*/kokoro-tts /tmp/kokoro-'

MUTE_FILE="$HOME/.claude/tts-muted"
MODE_FILE="$HOME/.claude/tts-mode"

case "${1:-toggle}" in
  off)     touch "$MUTE_FILE" ;;
  on)      rm -f "$MUTE_FILE" ;;
  summary) echo summary > "$MODE_FILE"; rm -f "$MUTE_FILE" ;;
  handsfree|hands-free|handsoff|hands-off|hands)
           echo handsfree > "$MODE_FILE"; rm -f "$MUTE_FILE" ;;
  toggle)  if [ -f "$MUTE_FILE" ]; then rm -f "$MUTE_FILE"; else touch "$MUTE_FILE"; fi ;;
  status)  ;;
  *)       echo "Usage: /tts [on|off|summary|handsfree|status]"; exit 1 ;;
esac

if [ "$(cat "$MODE_FILE" 2>/dev/null)" = "handsfree" ]; then
  MODE="hands-free mode, reads whole replies"
else
  MODE="summary mode, reads a short summary"
fi

if [ -f "$MUTE_FILE" ]; then
  # Stop anything currently speaking
  pkill -9 -f "$SPEAKER" 2>/dev/null
  echo "TTS is OFF (when on: $MODE)"
else
  echo "TTS is ON ($MODE)"
fi
