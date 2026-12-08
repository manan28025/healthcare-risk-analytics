#!/bin/bash
# Runs the whole pipeline end to end. Needs PostgreSQL running locally.
set -e
cd "$(dirname "$0")"
createdb healthcare_risk 2>/dev/null || true
[ -d .venv ] || { python3 -m venv .venv && .venv/bin/pip install -q -r requirements.txt; }
PY=.venv/bin/python
$PY src/load.py
$PY src/features.py
$PY src/train.py
$PY src/export_powerbi.py
