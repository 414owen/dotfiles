# voice: implementation notes

How the front ends work, for whoever maintains them. The command reference is
in `docs/voice.md`.

`scripts/voice` is a thin front end over local speech recognition. Everything
runs on this machine: `pw-record` captures the default source, `whisper-cli`
runs a whisper.cpp model on the GPU through the Vulkan backend when the package
ships one (Arch's `whisper-cpp` loads `/usr/lib/ggml/libggml-vulkan.so`) and on
the CPU otherwise, and `wtype` types text into the focused window. No network at
runtime, `install` downloads the model once.

Two front ends:

| Command          | Binding          | What it does                          |
| ---------------- | ---------------- | ------------------------------------- |
| `voice dictate`  | `Super+grave`    | record once, insert the transcript    |
| `voice navigate` | `Super+Alt+grave` | keep listening, run commands          |

`install` links `scripts/voice` into `~/.local/bin`, so sway can exec it by
name. It resolves its own path to find `voice-parse` and `voice-cut` beside it.

## Requirements

`whisper-cpp` (provides `whisper-cli`), `wtype`, `libnotify` (`notify-send`),
pipewire (`pw-record`), `ffmpeg`. `voice navigate` also needs `foot` for its
overlay, sway (`swaymsg`) for its actions and to place the overlay, `jq` to read
what sway reports, and `makoctl` to dismiss its notices.

`install` downloads `ggml-base.en.bin` into
`${XDG_DATA_HOME:-$HOME/.local/share}/whisper.cpp`.

## dictate

Press the binding to start recording, press it again to stop. The take is
transcribed and typed into whatever surface holds keyboard focus, so start
dictation from the field you want the text in. The transcript is text verbatim:
no keywords, no parsing.

A notification reports the state. Starting replaces the previous notice in
place rather than stacking a new one. The notice reads `recording, press again
to insert`, then `transcribing`, then is dismissed once the text is in.

A take is dropped with a notice rather than transcribed when

- it holds no speech, by the speech gate below
- the transcript is empty

whisper reports a sound it did not dictate with a bracketed annotation
(`[silence]`, `[BLANK_AUDIO]`, `(music playing)`), and a take that runs quiet
after speech gets one appended. The list of them is the `silent` rule of
`scripts/voice.gbnf`, which dictate reads, and only those exact strings are
removed, matched regardless of case. A dictated `(optional)` is typed, a
`[silence]` is not, and a transcript that held only annotations counts as
empty. Adding a form whisper emits means adding it to that rule.

## navigate

Press the binding to start a session, press it again to stop. A pid file in the
state directory means a session is live, so a second press stops it instead of
starting a second one.

One continuous `pw-record` stream forks into two consumers: a headerless s16le
16 kHz mono file, and `ffmpeg`'s `silencedetect` filter for `0.3s`, preceded by
`afftdn` for the reason below.
`scripts/voice-cut` turns the silence log into byte ranges, one per utterance.
Each completed utterance is cut out with `ffmpeg`, transcribed with
`whisper-cli`, parsed by `scripts/voice-parse`, and its actions run.

The detector runs on a denoised copy of the stream, not on the recording. On
this microphone the noise floor sits about 2 dB under the mean level of speech,
so a plain level threshold is fragile in a way that hits short words hardest:
`right` and `left` are one syllable, and their whole duration could stay under
a `-30dB` threshold, in which case no utterance was cut at all and nothing
happened, with nothing in the log. `afftdn` tracks the noise and subtracts it,
which buys about 10 dB, and the threshold then sits at `-40dB`, well under
speech instead of a few dB over the noise. `VOICE_SILENCE_DB` moves it.

The cut is widened 0.25 s into the silence on each side. `silencedetect` marks
the moment the level crosses its threshold, and a soft onset crosses it late, so
a tight cut started after the "des" of "desktop" and whisper heard only "top".
A gap lasts at least the 0.3 s the detector requires, so 0.25 s on each side
cannot reach the neighbouring utterance.

That dwell, plus the poll that notices a closed cut, is the latency the session
itself adds. Measured with a paced take and `whisper-cli` replaced by a shim,
the action runs 0.59 s after the last speech sample with a `0.3s` dwell and a
`0.05 s` poll. A `0.5s` dwell measured 0.65 s, and the old `0.2s` poll added up
to 0.15 s on top of that. `whisper-cli` adds about 0.19 s: 0.11 s to load the
model, 0.035 s to encode the 30 s window on the RX 6600, 0.003 s to decode a
short command. The same encode without the GPU (`-ng`) is 0.59 s, which is why
`-ng` must stay off. The dwell only has to outlast the gap between two words,
and `VOICE_SILENCE_S` moves it.

A narrow floating `foot` window (app id `voice-overlay`) shows the session at
the bottom right of the focused output, on a 16 pixel margin. It sticks to
every workspace, so it is on screen whatever workspace is focused, and sway's
`no_focus` keeps keyboard focus on the application, so the window you are
navigating is the window `wtype` types into. A window rule cannot measure the
window and a `ppt` position counts from the output's top left corner, so
`voice` asks sway for the focused output's rectangle and the overlay's own size
once the window maps, then moves it to the difference less the margin.

The window shows the current mode dim at the top, the commands recognised so
far in grey below it, and the scratch buffer in white at the bottom. It redraws only when those files
change, and erases each line as it writes it, because a full clear every 0.2 s
flickers. Only the buffer takes edits, since `type` and `untype` act on it, so a
`type` utterance appears as white text and every other command as a grey
`<transcript> -> <action>` line. A session of focus, move and workspace
commands therefore leaves the white section empty while still changing the
screen. `sway` floats the window without keyboard focus.

Recognised text accumulates in a buffer for the whole session. It is typed into
the focused window from `cleanup`, the one place a session ends, so the target
window can change while the session runs and still receives the text. Every way
a session ends writes it: the `end` action, the second press on the binding
that signals the session, and a microphone stream that dies. Typing it in the
`end` action alone dropped it on the second press.

### Modes
A session is in one of two modes, written to the state file `mode` and shown
dim at the top of the overlay.

- command mode, the default: every utterance is a command, decoded under the
  grammar.
- transcription mode, entered by saying `in transcription`: every utterance is
  text and is appended to the buffer, decoded without a grammar, since a
  grammar of commands would refuse the words the user meant to write. Exit with
  `command mode`. `end recording` still ends the session and types the buffer,
  wherever the mode is.

Each utterance is its own `whisper-cli` call, so the mode picks the grammar per
utterance rather than starting a second decoder.

Transcription mode accepts only two-word phrases as commands. A free decoder
transcribes a single word far more readily as text than as a command, so a take
that says just `cancel` is text and a take that says `never mind` clears the
buffer.

### Utterance matching

Before matching, the transcript is normalised: bracketed non-speech such as
`[BLANK_AUDIO]` and `(silence)` dropped, lowercased, punctuation stripped,
number words `one` to `ten` turned into digits, runs of spaces collapsed.

A command must match the whole utterance and hold at most four words, so `left
the room` is not a command and `move it down` is ignored. Anything unmatched
writes no action and is silently ignored.

whisper sometimes splits a keyword across two words, and no keyword matches a
fragment, so an utterance opening with `desk top` or `un type` is joined before
matching: `desk top two` switches to workspace 2. The join is anchored at the
start, so `type desk top` still types `desk top`.

### Grammar

`scripts/voice.gbnf` is a GBNF grammar of the canonical phrasings, passed to
`whisper-cli` as `--grammar scripts/voice.gbnf --grammar-rule root` in command
mode only. Synonyms are not in it: every alternative added to a grammar widens
the set of prefixes the decoder may stop on, and end-of-text is never
penalised, so a grammar of synonyms decodes worse than a grammar of one
phrasing. Measured on the same four recorded utterances, a synonyms grammar
turned `up` and `[MUSIC PLAYING]` into the fragment `in`, while the canonical
grammar heard both.

So a take that produces no action is decoded a second time without the grammar,
and `voice-parse` folds the synonyms in then. That is how `stop recording` is
heard when `end recording` is the phrasing the grammar allows. An utterance
that matches nothing, such as `left the room`, is decoded twice for the same
answer, which costs a fraction of a second and changes nothing. It refuses
tokens that cannot start a command, so `desktop` cannot decode as `desk top`
and `two` cannot decode as `to`. Delete or rename the file and decoding is
free again, as it was before the grammar existed.

Token matching is character by character across token boundaries, which is why
it fixes the split: whisper is forced to use the `top` token without a leading
space. Terminals carry the space that whisper's BPE tokens include, and the
first letter may be capitalised, so a keyword starts with a character class:
`[dD]"esktop"`. The quote is not optional. A bare word after a class parses as
a reference to a rule of that name, and whisper checks none, so `[dD]esktop`
crashes the decoder rather than reporting a bad grammar.

whisper's GBNF parser is a port of llama.cpp's, and older: one rule per line, no
`{m,n}` repetition. How it hooks into sampling has two consequences:

- end-of-text is never suppressed, so a cut can stop mid-rule and decode to a
  fragment such as `M`. `voice-parse` ignores it.
- a grammar of commands alone leaves non-speech no path, so a noise cut is
  pushed into the nearest allowed phrase. The `silent` rule gives it one: the
  annotations whisper emits for non-speech (`[BLANK_AUDIO]`, `(silence)`,
  `(beeping)` and the like), which `voice-parse` drops. The trade is that a
  blank can also win over marginal speech, which is why the speech gate still
  matters.

A noisy cut measured both ways: a click decoded to `M` as a fragment without the
`silent` rule and to `[BLANK_AUDIO]` with it, while both real commands in the
same recordings decoded unchanged (`left.`, `desktop 2.`).

### Commands

| Utterance            | Effect                                                |
| -------------------- | ----------------------------------------------------- |
| `left`               | `swaymsg focus left`                                  |
| `right`              | `swaymsg focus right`                                 |
| `up`                 | `swaymsg focus up`                                    |
| `down`               | `swaymsg focus down`                                  |
| `move left`          | `swaymsg move left`                                   |
| `move right`         | `swaymsg move right`                                  |
| `move up`            | `swaymsg move up`                                     |
| `move down`          | `swaymsg move down`                                   |
| `desktop`            | `swaymsg workspace number 2`                          |
| `desktop 1` to `desktop 10` | `swaymsg workspace number <n>`                |
| `type <words>`       | append the remaining words to the buffer              |
| `untype`             | delete the buffer's last line                         |
| `untype line`        | delete the buffer's last line                         |
| `untype word`        | delete the buffer's last word                         |
| `end recording`      | end the session, which types the buffer with `wtype`    |

`workspace` is the word sway itself uses, and `go to` is how the wish is
usually phrased, so both are folded into `desktop` before matching. Bare
`desktop` means workspace 2: that convention is a variable in `voice-parse` and
nowhere else. `workspace 3` is not a command, and neither is
`desktop 0` or `desktop 1000`. Sway numbers workspaces without a bound, but a
spoken number above 999 is not a thing, so three digits is the cap. The `1` to
`10` this used to stop at came from sway's default workspace bindings and meant
nothing here.

`type` takes at most four words including the keyword itself, so it adds at
most three words. Longer phrases are ignored whole rather than partly typed.
Deleting from
an empty buffer is a no-op with a `buffer is empty` notice rather than an
error. `end recording` on an empty buffer ends the session with the same
notice.

## Speech gate

`whisper-cli` has no silence detector and invents text out of quiet audio
(` you`, `(machinery whirring)`), so every take is measured before the model is
spent on it. A take passes when it holds at least 0.25 s of samples and its
peak loudness is above `VOICE_MIN_DB`. The gate uses peak and not mean, so one
word inside a long take still passes.

`voice navigate` applies the same gate to each utterance before its
`whisper-cli` call, so a cut of pure noise never reaches the parser.

## Environment

| Variable          | Default                                     | Effect                                   |
| ----------------- | ------------------------------------------- | ---------------------------------------- |
| `DICTATE_MODEL`   | `~/.local/share/whisper.cpp/ggml-base.en.bin` | model file. `ggml-small.en.bin` gets names and jargon right at about 3x the decode time |
| `VOICE_MIN_DB`    | `-40`                                       | speech gate peak threshold in dB         |
| `VOICE_SILENCE_DB` | `-40` | detector threshold in dB, measured after denoising |
| `VOICE_SILENCE_S` | `0.3` | seconds of quiet that end an utterance |
| `VOICE_NOTICE_MS` | `2000`                                      | expiry of a one-shot notice              |
| `VOICE_AUDIO_FILE`| unset                                       | read this WAV instead of the microphone  |
| `VOICE_DRY_RUN`   | unset                                       | with `1`, print each action instead of running it |
| `VOICE_LOG`       | `~/.local/state/voice/navigate.log`         | session log, appended per utterance      |

The last two are for tests and for replaying a recording.

## Troubleshooting

Nothing happens when the microphone stream never falls silent: with no gap
below the threshold for `0.3s`, no utterance is ever cut and nothing reaches
the parser. Check that the default source is the one you speak into
(`wpctl status`, `wpctl set-default <id>`), and watch the scratch buffer in the
overlay for text as you speak.

An utterance that leaves no `heard [...]` line in the log was never cut: the
detector did not find speech, not the parser ignoring it. A short word is the
likely one, since it has the least chance to clear the threshold. Move
`VOICE_SILENCE_DB` down a few dB and try again.

`VOICE_DRY_RUN=1 voice navigate` from a terminal prints each action instead of
running it (`navigate` writes those lines to stdout, so sway's `exec` discards
them), and `VOICE_AUDIO_FILE=<wav>` replays a recording through the same path
without a microphone.

## Log

Every session appends to `${VOICE_LOG:-$HOME/.local/state/voice/navigate.log}`:
the model and audio source at start, then one block per utterance with its
offset in the stream, what `whisper-cli` heard, which decoder heard it
(`grammar` or `free`), and either the actions it produced or `no command
matched`. An utterance the speech gate drops is
recorded as such. This is the only record of a command that was heard but not
understood, since a session prints nothing and the overlay shows only the
buffer.

## State

Both front ends keep state under `${XDG_RUNTIME_DIR:-/tmp}`.

`dictate/` holds `audio.wav`, `pid` and `notify-id`.
`voice-navigate/` holds `raw.pcm`, `silence.log`, `cuts`, `actions`,
`utterance.wav`, `buffer`, `heard`, `mode`, `pid`, `notify-id` and `overlay`.

A pid file naming a live process means the front end is running. Cleanup
removes the whole set, so a stale pid file is ignored.

## Files

- `scripts/voice` - the two front ends, the speech gate, notices, the overlay
- `scripts/voice.gbnf` - the GBNF grammar that holds navigate decoding
- `scripts/voice-parse` - transcript to actions, one action per line
- `scripts/voice-cut` - silence log to utterance byte ranges
- `scripts/voice-test` - table test, and the authoritative list of accepted
  and rejected utterances. Needs no microphone, display or network:
  `timeout 60 scripts/voice-test`
