#!/bin/bash
# Shared by the TTS hooks: starting, stopping and remembering speech.
# Every session on the computer shares one voice, so the files without a session
# id are shared too.

LOG_FILE=/tmp/kokoro-hook.log
LOCK_FILE=/tmp/kokoro-lockfile  # locked while speech is being started or stopped
STAMP_FILE=/tmp/kokoro-stamp   # changes whenever speech is told to stop
OWNER_FILE=/tmp/kokoro-owner   # "<pid> <session id>" of the current speech
AUDIO_DUCK_SCRIPT="__CLAUDE_TTS_PROJECT_DIR__/scripts/audio-duck.sh"

# Matches the speaker by its full command line. macOS lists it as "python", so
# matching the name "kokoro-tts" finds nothing. Starting at ^ keeps this from
# matching a shell or editor that merely mentions kokoro-tts.
SPEAKER='^[^ ]*[Pp]ython[^ ]* [^ ]*/kokoro-tts /tmp/kokoro-'

log() { echo "[$(date)] $1" >> "$LOG_FILE"; }

is_muted() { [ -f "$HOME/.claude/tts-muted" ]; }

current_stamp() { cat "$STAMP_FILE" 2>/dev/null; }

# Identifies a piece of text. Cut to the length the PreToolUse hook reads, so the
# same text gives the same result in every hook.
text_hash() { echo "${1:0:5000}" | md5sum | awk '{print $1}'; }

# Only one hook at a time may start or stop speech. This is a system file lock on
# file descriptor 9, so it is released even if the hook is killed. macOS has no
# flock command, so perl takes the lock, and this script keeps it by holding the
# descriptor open. Anything started in the background must close it with 9>&-.
# Fails if another hook keeps the lock for 3 seconds.
lock() {
  exec 9>"$LOCK_FILE"
  perl -e '$SIG{ALRM} = sub { exit 1 }; alarm 3; open(my $f, ">&=", 9) or exit 1; flock($f, 2) or exit 1' 2>/dev/null
}

unlock() { exec 9>&-; }

# Cancel speech that other hooks are still preparing
new_stamp() { echo "$$-$RANDOM-$(date +%s)" > "$STAMP_FILE"; }

# Succeeds if this text is not the last one spoken in the session, and remembers
# it. Kept per session, so that speech in one session cannot make another forget
# what it already said.
claim_text() {
  local hash file="/tmp/kokoro-last-spoken.$2" claimed=1
  hash=$(text_hash "$1")
  lock
  if [ "$(cat "$file" 2>/dev/null)" != "$hash" ]; then
    echo "$hash" > "$file"
    claimed=0
  fi
  unlock
  return $claimed
}

# Stop all speech, including speech another hook is about to start.
silence() {
  new_stamp
  lock || log "Stopping speech without the lock"
  if pkill -9 -f "$SPEAKER" 2>/dev/null; then
    log "Stopped kokoro-tts"
  fi
  # Always restore: a hook may have been killed after lowering the music
  [ -x "$AUDIO_DUCK_SCRIPT" ] && "$AUDIO_DUCK_SCRIPT" restore >/dev/null
  unlock
}

# Whether a hook that started with this stamp may still speak
may_speak() { ! is_muted && [ "$(current_stamp)" = "$1" ]; }

# Speak text, replacing any current speech.
# Usage: speak <text> <stamp from when the hook started> <session id>
speak() {
  local text="$1" stamp="$2" session="$3" tmpfile pid duck=""
  tmpfile=$(mktemp "/tmp/kokoro-input.$session.XXXXXX")
  chmod 600 "$tmpfile"
  echo "$text" > "$tmpfile"

  if ! lock; then
    log "Not speaking - other speech is taking too long to start"
    unlock
    return
  fi
  if ! may_speak "$stamp"; then
    log "Not speaking - told to stop while getting ready"
    unlock
    return
  fi
  pkill -9 -f "$SPEAKER" 2>/dev/null && log "Replaced earlier speech"

  if [ "${AUDIO_DUCK_ENABLED:-true}" = "true" ] && [ -x "$AUDIO_DUCK_SCRIPT" ]; then
    duck=1
    "$AUDIO_DUCK_SCRIPT" duck
    # Lowering the music can be slow, so check again
    if ! may_speak "$stamp"; then
      log "Not speaking - told to stop while lowering the music"
      "$AUDIO_DUCK_SCRIPT" restore
      unlock
      return
    fi
  fi
  kokoro-tts "$tmpfile" --voice "${KOKORO_VOICE:-af_sky}" --stream --model "MODEL_PATH_PLACEHOLDER/kokoro-v1.0.onnx" --voices "MODEL_PATH_PLACEHOLDER/voices-v1.0.bin" >>"$LOG_FILE" 2>&1 9>&- &
  pid=$!
  echo "$pid $session" > "$OWNER_FILE"
  log "Started kokoro-tts with PID: $pid"
  unlock

  # In background: when this speech ends, turn the music back up, unless newer
  # speech has taken over
  if [ -n "$duck" ]; then
    (
      while kill -0 "$pid" 2>/dev/null; do sleep 0.5; done
      lock
      if [ "$(cat "$OWNER_FILE" 2>/dev/null)" = "$pid $session" ]; then
        log "TTS finished, restoring audio"
        "$AUDIO_DUCK_SCRIPT" restore
      fi
      unlock
    ) </dev/null >/dev/null 2>&1 &
  fi
}
