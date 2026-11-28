#!/bin/sh
# gpg-agent forwards PINENTRY_USER_DATA from the client. Windowed pinentry for
# non-interactive callers, terminal pinentry otherwise.
if [ "${PINENTRY_USER_DATA:-}" = "noninteractive" ]; then
  exec /usr/bin/pinentry-gtk "$@"
fi
exec /usr/bin/pinentry-curses "$@"
