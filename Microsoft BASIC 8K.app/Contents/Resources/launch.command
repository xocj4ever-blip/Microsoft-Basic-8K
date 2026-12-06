#!/bin/bash
DIR="$(cd "$(dirname "$0")" && pwd)"
clear
echo "Microsoft Altair 8K BASIC Version 3.0 (1975) — Apple Silicon ARM64"
echo "Keys: Ctrl-C = BREAK | Ctrl-D = Exit | Delete = Backspace ('_')"
echo "-------------------------------------------------------------------"
exec "$DIR/msbasic-macos-arm64"