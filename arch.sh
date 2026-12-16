#!/bin/sh

sudo pacman -S --needed base-devel git rustup asahi-audio
if ! command -v paru &> /dev/null; then
  rustup toolchain install nightly
fi
if ! command -v paru &> /dev/null; then
  git clone https://aur.archlinux.org/paru.git
  cd paru
  makepkg -si
  cd ..
fi
paru -S --needed $(command cat packages) pipewire-pulse otf-font-awesome noto-fonts-emoji

# whisper.cpp model for scripts/dictate; packages only install the binary
modeldir="${XDG_DATA_HOME:-$HOME/.local/share}/whisper.cpp"
if [ ! -f "$modeldir/ggml-base.en.bin" ]; then
  mkdir -p "$modeldir"
  curl -fL -o "$modeldir/ggml-base.en.bin.part" \
    https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.en.bin &&
    mv "$modeldir/ggml-base.en.bin.part" "$modeldir/ggml-base.en.bin"
fi
