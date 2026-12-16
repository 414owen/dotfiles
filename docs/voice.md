# voice

Speak instead of typing, and drive sway by voice. Everything runs on this
machine and nothing leaves it.

| Keys | What it does |
| --- | --- |
| `Super+grave` | dictation: press, speak, press again, the words appear at the cursor |
| `Super+Alt+grave` | voice commands: press to start listening, press again to stop and write the buffer |

Speak, then pause. Each pause ends one command.

## Dictation

Press `Super+grave`, say what you want written, press `Super+grave` again. The
transcript lands in whatever window has the keyboard focus, capitals and
punctuation as whisper heard them. A take with no speech in it writes nothing,
and whisper's bracketed notes such as `[silence]` are dropped rather than
typed.

## Voice commands

Press `Super+Alt+grave` and speak commands in any order, pausing between them.
Each command works straight away. Press the binding again to stop listening,
and the text in the buffer is written out then, exactly as `end recording` does.

A command must be said on its own. `left the room` is not a command, and
anything unrecognised is ignored.

### Windows

| Say | Effect |
| --- | --- |
| `left`, `right`, `up`, `down` | focus the window in that direction |
| `go left`, `focus left`, `switch to left` | the same, for each direction |
| `move left`, `shift left`, `send left` | move the focused window that way |

### Workspaces

| Say | Effect |
| --- | --- |
| `desktop` | go to workspace 2 |
| `desktop 4`, `desktop four` | go to workspace 4, any number 1 to 999, in digits or in words `one` to `ten` |
| `workspace 4`, `go to desktop 4`, `go to workspace 4`, `switch to workspace 4` | the same |

### Typing

Text goes into a scratch buffer rather than straight into the window, so you can
fix it before it is written out. It is written out when the session ends,
whether that is `end recording` or a second press on the binding.

| Say | Effect |
| --- | --- |
| `type hello there` | add up to three words to the buffer |
| `write hello there`, `insert hello there` | the same |
| `add hello`, `note hello` | the same |
| `untype`, `scratch that` | delete the buffer's last line |
| `untype line`, `delete line`, `undo line` | delete the buffer's last line |
| `untype word`, `delete word`, `undo word`, `backspace` | delete the buffer's last word |
| `cancel`, `never mind`, `abort` | empty the buffer and keep listening |

### Modes

Command mode is the default, where every utterance is a command. Switch to
transcription mode and every utterance becomes text in the buffer until you
switch back, which is how you dictate a sentence without leaving the session.

| Say | Effect |
| --- | --- |
| `in transcription`, `transcribe`, `start dictation` | dictate into the buffer instead of running commands |
| `command mode`, `back to commands`, `stop transcription` | back to commands |

In transcription mode only the phrases above and `never mind` are commands,
since anything else is text you wanted written. Say those as two words to be
clear.

### Ending

| Say | Effect |
| --- | --- |
| `end recording`, `stop recording`, `stop listening`, `finish`, `that's all` | write the buffer into the focused window and stop listening |

Pressing `Super+Alt+grave` again ends the session the same way, so the buffer is
written out rather than dropped.

## The overlay

A small window at the bottom right of the screen, on every workspace, never
taking focus. It shows the current mode at the top, the commands it recognised
in grey, and the buffer in white.

If a command does not appear in the grey list, nothing was recognised: say it
again, a little louder, and pause after it. Whatever is in the buffer is
written into the focused window whenever the session ends, including when a
press ends it.

## Requirements

whisper.cpp with a model in `~/.local/share/whisper.cpp`, `wtype`, pipewire,
`ffmpeg`, `foot`, sway, `jq` and libnotify. `install` downloads the model.

The default model is `ggml-base.en.bin`, which is quick and gets everyday
words right. Names and jargon come out better from `ggml-small.en.bin`, about
three times the decode time: install it and point `DICTATE_MODEL` at its path.

## For maintainers

`docs/voice-implementation.md` covers the pipeline, the grammar, the state
directory, the log and the test suite.
