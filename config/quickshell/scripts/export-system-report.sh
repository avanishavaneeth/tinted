#!/usr/bin/env bash
# Export hardware/system report (JSON/CSV/TXT) using hardware_probe.py.
# Usage: export-system-report.sh [json|csv|txt] [output_path]
#        export-system-report.sh --format json|csv|txt [--out output_path]
set -euo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
FORMAT="json"
OUT=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --format) FORMAT="${2:-json}"; shift 2 ;;
    --out) OUT="${2:-}"; shift 2 ;;
    json|csv|txt) FORMAT="$1"; shift ;;
    -h|--help) echo "Usage: $0 [json|csv|txt] [output_path]"; exit 0 ;;
    *)
      if [[ -z "$OUT" ]]; then OUT="$1"; shift
      else echo "Usage: $0 [json|csv|txt] [output_path]" >&2; exit 2; fi
      ;;
  esac
done

case "$FORMAT" in json|csv|txt) ;; *) echo "Usage: $0 [json|csv|txt] [output_path]" >&2; exit 2 ;; esac

if [[ -n "$OUT" ]]; then
  python3 "$SCRIPT_DIR/hardware_probe.py" export --format "$FORMAT" --out "$OUT"
else
  python3 "$SCRIPT_DIR/hardware_probe.py" export --format "$FORMAT"
fi
