#!/usr/bin/env bash
# Fails if an ELF file needs a newer glibc than the given baseline (default: GLIBC_BASE or 2.31).
# The Linux packages must start on older distributions than the build machine (docs/release.md).
#   scripts/check-glibc.sh <file> [max]
set -euo pipefail
FILE="$1"
MAX="${2:-${GLIBC_BASE:-2.31}}"
NEED=$(objdump -T "$FILE" | grep -o 'GLIBC_[0-9.]*' | sed 's/GLIBC_//' | sort -uV | tail -1)
[ -n "$NEED" ] || { echo "check-glibc: no glibc symbols in $FILE" >&2; exit 1; }
if [ "$(printf '%s\n%s\n' "$NEED" "$MAX" | sort -V | tail -1)" != "$MAX" ]; then
  echo "check-glibc: $FILE needs glibc $NEED, the baseline is $MAX:" >&2
  objdump -T "$FILE" | grep -E "GLIBC_$NEED\b" | awk '{print "  " $NF}' >&2
  exit 1
fi
echo "check-glibc: $(basename "$FILE") needs glibc $NEED (baseline $MAX) ok"
