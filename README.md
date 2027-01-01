# Kokoro TTS Hook for Claude Code

Automatic TTS (text-to-speech) integration for Claude Code using the [Kokoro TTS model](https://github.com/nazdridoy/kokoro-tts). This project provides voice feedback that reads Claude's responses aloud as you work.

## Features

- **Automatic TTS Playback**: Claude's responses are automatically read aloud using Kokoro TTS
- **Smart Interruption**: Audio stops automatically when you submit a new message
- **Non-Blocking**: Audio plays in the background without interfering with your workflow
- **Clean Speech**: Automatically strips markdown and technical formatting for clear audio
- **TTS Summary Mode**: Optional summary extraction for concise audio feedback
- **Hands-Free Mode**: Optionally hear whole replies, written for listening
- **`/tts` Command**: Turn speech on or off and switch modes from Claude Code
- **Audio Ducking** (macOS): Automatically lowers Apple Music volume while TTS speaks, like Google Maps in CarPlay

## What's Included

This repository contains:

- `install.sh` - Automated installation script for setting up hooks
- `hooks/` - Reference copies of the TTS hook scripts
- `docs/TTS_HOOK_DOCUMENTATION.md` - Comprehensive documentation and troubleshooting guide
- `CLAUDE.md` - Repository context for Claude Code

Note: Model files are excluded. When you run `./install.sh`, it will automatically download them from the [kokoro-onnx GitHub releases](https://github.com/thewh1teagle/kokoro-onnx/releases) if they're not present.

## Prerequisites

- **Claude Code** - Get it from [claude.ai/code](https://claude.ai/code)
- **uv** - Fast Python package installer (get it from [astral.sh/uv](https://astral.sh))
- **kokoro-tts CLI** - Will be installed via uv
- **jq** - JSON processor (usually pre-installed on Linux/Mac)
- **curl or wget** - For downloading model files (usually pre-installed)

### Installing kokoro-tts

```bash
# Install using uv (recommended)
uv tool install kokoro-tts

# Verify installation
kokoro-tts --help
```

## Quick Start

1. **Clone this repository**:

   ```bash
   git clone <repository-url>
   cd claude-code-tts
   ```

2. **Run the installer**:

   ```bash
   ./install.sh
   ```

   The installer will:
   - Check for required dependencies
   - Download model files if not present
   - Set up TTS hooks in `~/.claude/hooks/`
   - Configure Claude Code settings
   - Add TTS summary instructions to `~/.claude/CLAUDE.md` (preserves existing content)

3. **Start using Claude Code**:
   The TTS system will automatically activate and read responses aloud.

## How It Works

The system uses Claude Code's hook system to automatically:

1. **Capture responses**: When Claude finishes responding, a Stop event triggers
2. **Get the text**: Claude Code passes the finished reply to the hook
3. **Process for TTS**: Strips markdown formatting and technical elements
4. **Play audio**: Streams to kokoro-tts with the af_sky voice
5. **Handle interruptions**: Kills TTS playback when you submit a new prompt

### Keeping Old Speech Out of New Speech

This fork fixes two bugs that together made several replies play at once.

**Old speech was never stopped.** The hooks ran `pkill kokoro-tts`, which matches
a program's short name. kokoro-tts is a Python program, and macOS lists it as
`python`, so nothing matched and the failure was hidden. The hooks now match the
full command line, including the temporary file being read, so no other Python
program is affected.

**The previous reply was read again.** Before Claude uses a tool, the PreToolUse
hook speaks Claude's latest text. It searched backward through the transcript and
skipped over user messages, so when Claude had not said anything new yet, it
found the previous reply. Now:

- When you send a message, the UserPromptSubmit hook records the length of the
  transcript. The PreToolUse hook reads only what was added after that.
- The Stop hook does not read the transcript. It speaks the
  `last_assistant_message` that Claude Code passes to it.
- The PreToolUse hook waits in the background, for up to about 10 seconds, until
  Claude's text reaches the transcript. It used to look once after half a second,
  which missed about half of the updates.
- As a backup, each session remembers the last text it spoke (as a hash), and the
  PreToolUse hook will not speak it again.

Starting and stopping speech now happens in one place, `hooks/tts-common.sh`, and
only one hook can do it at a time, using a file lock (taken with perl, since macOS
has no `flock` command). That covers two sessions finishing together, and
a message arriving while speech is still being prepared. It also keeps the original
music volume from being lost when new speech replaces old speech.

#### If a Claude Code update breaks speech

The transcript is Claude Code's internal file, and its format can change without
notice. These are the parts that depend on Claude Code:

| What we rely on | Used for | If it changes |
|-----------------|----------|---------------|
| `last_assistant_message` in the Stop hook input | Final replies | Final replies go silent |
| Transcript lines with `type: assistant` and `text` or `tool_use` content | Short updates before tool use | Updates go silent |
| The transcript only ever growing | Finding the current turn | Updates may go silent |
| `<task-notification>` and `<agent-message` in automatic messages | Not cutting off speech when a background agent reports in | Those messages stop speech |

None of these should cause old text to repeat. To investigate, look at
`/tmp/kokoro-hook.log`, which records the input each hook received and why it
skipped speaking. This was last checked with Claude Code 2.1.358.

Speech is shared by every session on the computer, so a new reply or message in
one session stops speech from another. Ending a session stops only its own speech.

## Configuration

### Hook Location

After installation, hooks are located at:
- `~/.claude/hooks/tts-stop-hook.sh` - Main TTS playback hook (Stop event)
- `~/.claude/hooks/tts-pretooluse-hook.sh` - Pre-tool narration (PreToolUse event)
- `~/.claude/hooks/tts-interrupt-hook.sh` - Interruption handler (UserPromptSubmit event)
- `~/.claude/hooks/tts-session-end-hook.sh` - Session cleanup (SessionEnd event)

### Changing Voice

Set the `KOKORO_VOICE` environment variable in `~/.claude/settings.json`:

```json
{
  "env": {
    "KOKORO_VOICE": "af_bella"
  }
}
```

The default voice is `af_sky`. Changes take effect on the next Claude Code session.

#### Available Voices (54 total)

**American English:**

- Female: `af_alloy`, `af_aoede`, `af_bella`, `af_heart`, `af_jessica`, `af_kore`, `af_nicole`, `af_nova`, `af_river`, `af_sarah`, `af_sky`
- Male: `am_adam`, `am_echo`, `am_eric`, `am_fenrir`, `am_liam`, `am_michael`, `am_onyx`, `am_puck`

**British English:**

- Female: `bf_alice`, `bf_emma`, `bf_isabella`, `bf_lily`
- Male: `bm_daniel`, `bm_fable`, `bm_george`, `bm_lewis`

**Other Languages:**

- French: `ff_siwis`
- Italian: `if_sara`, `im_nicola`
- Japanese: `jf_alpha`, `jf_gongitsune`, `jf_nezumi`, `jf_tebukuro`, `jm_kumo`
- Mandarin: `zf_xiaobei`, `zf_xiaoni`, `zf_xiaoxiao`, `zf_xiaoyi`, `zm_yunjian`, `zm_yunxi`, `zm_yunxia`, `zm_yunyang`

See [Kokoro VOICES.md](https://huggingface.co/hexgrad/Kokoro-82M/blob/main/VOICES.md) for the complete list

### Audio Ducking (macOS)

Audio ducking automatically lowers your music volume when TTS speaks, then restores it when done - just like Google Maps does in CarPlay.

**How it works:**
- When TTS starts, Apple Music volume drops to 5% of its current level
- When TTS finishes, volume is restored to the original level
- If you interrupt TTS by sending a new message, volume is also restored

**Configuration via environment variables in `~/.claude/settings.json`:**

```json
{
  "env": {
    "AUDIO_DUCK_ENABLED": "true",
    "DUCK_LEVEL": "5"
  }
}
```

| Variable | Default | Description |
|----------|---------|-------------|
| `AUDIO_DUCK_ENABLED` | `true` | Set to `false` to disable audio ducking |
| `DUCK_LEVEL` | `5` | Percentage of original volume during TTS (lower = quieter music) |

**Note:** Audio ducking currently supports Apple Music on macOS. It uses AppleScript to control the app's volume directly, so other audio (including TTS) remains at full volume.

### The `/tts` Command

| Command | Effect |
|---------|--------|
| `/tts on` / `/tts off` | Turn speech on or off, keeping the current mode |
| `/tts summary` | Speak only the short summary at the end of each reply (default) |
| `/tts handsfree` | Speak whole replies, and ask Claude to write them for listening |
| `/tts status` | Show the current setting |
| `/tts` | Flip between on and off |

Choosing a mode also turns speech on. Only one mode can be active, because the
mode is a single value in `~/.claude/tts-mode`. The setting applies to every
Claude Code session.

While speech is on, the UserPromptSubmit hook adds a short note to each prompt
telling Claude how to write its reply for the current mode.

### TTS Summary Mode

The installer automatically adds TTS summary instructions to `~/.claude/CLAUDE.md`. This enables Claude to provide concise, spoken summaries at the end of each response.

The configuration tells Claude to include a special TTS-friendly summary:

```markdown
<!-- TTS_SUMMARY
Brief, natural language summary of what you did. No URLs, no technical jargon.
TTS_SUMMARY -->
```

The hook automatically detects and reads only the summary portion, providing shorter and more focused audio feedback.

## Troubleshooting

### No audio playing?

1. Check if kokoro-tts is installed: `kokoro-tts --help`
2. Check hook logs: `tail -f /tmp/kokoro-hook.log`
3. Verify hooks are executable: `ls -l ~/.claude/hooks/`

### Audio cuts off mid-sentence?

Increase `MAX_CHARS` in `tts-stop-hook.sh` (default: 5000 characters, or 20000
in hands-free mode).

### Audio continues after interruption?

Check that the interrupt hook is properly installed:

```bash
cat ~/.claude/hooks/tts-interrupt-hook.sh
```

### Detailed Troubleshooting

See `docs/TTS_HOOK_DOCUMENTATION.md` for comprehensive troubleshooting steps.

## Manual Installation

If you prefer manual setup instead of using `install.sh`:

1. **Copy model files**:

   ```bash
   # Models can stay in this directory or be moved elsewhere
   # The hooks don't need to reference them directly
   ```

2. **Create hook directory**:

   ```bash
   mkdir -p ~/.claude/hooks
   ```

3. **Create TTS hook** (`~/.claude/hooks/tts-stop-hook.sh`):
   See `docs/TTS_HOOK_DOCUMENTATION.md` for the full hook script.

4. **Create interrupt hook** (`~/.claude/hooks/tts-interrupt-hook.sh`):
   See `docs/TTS_HOOK_DOCUMENTATION.md` for the full hook script.

5. **Make hooks executable**:

   ```bash
   chmod +x ~/.claude/hooks/tts-stop-hook.sh
   chmod +x ~/.claude/hooks/tts-interrupt-hook.sh
   ```

6. **Configure hooks in `~/.claude/settings.json`**:

   ```json
   {
     "hooks": {
       "Stop": [{"hooks": [{"type": "command", "command": "bash ~/.claude/hooks/tts-stop-hook.sh", "timeout": 10}]}],
       "UserPromptSubmit": [{"hooks": [{"type": "command", "command": "bash ~/.claude/hooks/tts-interrupt-hook.sh", "timeout": 5}]}]
     }
   }
   ```

## Project Structure

```text
claude-code-tts/
├── README.md                      # This file
├── LICENSE                        # MIT License
├── install.sh                     # Automated setup script
├── CLAUDE.md                      # Repository context for Claude Code
├── pyproject.toml                 # Python project config (uv)
├── .pre-commit-config.yaml        # Pre-commit hooks config
├── docs/                          # Documentation directory
│   └── TTS_HOOK_DOCUMENTATION.md  # Detailed technical documentation
├── hooks/                         # Reference copies of hook scripts
│   ├── tts-common.sh              # Shared by the hooks: start and stop speech
│   ├── tts-stop-hook.sh           # Main TTS playback hook
│   ├── tts-pretooluse-hook.sh     # PreToolUse narration hook
│   ├── tts-interrupt-hook.sh      # Interrupt handler hook
│   ├── tts-session-end-hook.sh    # Session cleanup hook
│   └── tts-toggle.sh              # Script behind the /tts command
├── commands/
│   └── tts.md                     # The /tts command
├── scripts/                       # Utilities
│   ├── strip_markdown.py          # Markdown stripping with mistune
│   └── audio-duck.sh              # Audio ducking helper (macOS)
├── tests/                         # Test suite
│   └── test_strip_markdown.py     # Pytest tests for markdown stripping
├── kokoro-v1.0.onnx              # TTS model (310MB, not in git)
├── voices-v1.0.bin               # Voice embeddings (25MB, not in git)
└── .gitignore                    # Git ignore rules
```

## Development

This project uses [uv](https://astral.sh/uv) for Python package management and [pre-commit](https://pre-commit.com/) with [shellcheck](https://www.shellcheck.net/) for shell scripts, [ruff](https://docs.astral.sh/ruff/) for Python linting/formatting, and [pymarkdown](https://github.com/jackdewinter/pymarkdown) for markdown linting.

### Setup

```bash
# Install dev dependencies
uv sync --dev

# Install pre-commit hooks
uv run pre-commit install
```

### Running Linters

```bash
# Run all linters (shellcheck, ruff, pymarkdown)
uv run pre-commit run --all-files
```

### Running Tests

```bash
# Run pytest test suite
uv run pytest tests/ -v
```

## Contributing

Contributions are welcome. For bugs, issues, or feature requests, please submit a ticket at
[todo.sr.ht/~cg/claude-code-tts](https://todo.sr.ht/~cg/claude-code-tts).

## Support This Project

If you find this integration useful, consider supporting me to build more cool things in the future:
[![Ko-fi](https://ko-fi.com/img/githubbutton_sm.svg)](https://ko-fi.com/orbrx)

## License

This project is licensed under the ISC License - see the LICENSE file for details.

## Credits

- **Kokoro TTS** - [hexgrad/kokoro](https://github.com/hexgrad/kokoro)
- **Claude Code** - [Anthropic](https://www.anthropic.com)

## Acknowledgments

Thanks to the Kokoro TTS team for creating an open-source text-to-speech model.
