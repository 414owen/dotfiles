#!/bin/sh
# A process with no controlling terminal is not an interactive user; it is an
# agent, cron job, or detached script. Tag it so gpg-agent uses a GUI pinentry
# rather than a curses one that would draw on a terminal it does not own.
# gpg-agent only forwards PINENTRY_USER_DATA, not arbitrary environment.
if ! ( : < /dev/tty ) 2>/dev/null; then
  PINENTRY_USER_DATA=${PINENTRY_USER_DATA:-noninteractive}
  export PINENTRY_USER_DATA
fi
exec /usr/bin/gpg "$@"
