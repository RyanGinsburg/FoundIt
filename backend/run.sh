#!/bin/bash
# Starts the FoundIt backend on http://localhost:8000.
# The first run sets up a Python environment (venv) and installs the packages.
# Usage, from the repo root:  ./backend/run.sh
set -e
cd "$(dirname "$0")"

if [ ! -x venv/bin/python ]; then
    echo "First run: setting up the Python environment..."
    python3 -m venv venv
fi

# Reinstall packages only when requirements.txt changes
if [ ! -f venv/.installed ] || [ requirements.txt -nt venv/.installed ]; then
    echo "Installing packages..."
    venv/bin/pip install --quiet --upgrade pip
    venv/bin/pip install --quiet -r requirements.txt
    touch venv/.installed
fi

echo "Starting the backend on http://localhost:8000 (press Ctrl+C to stop)"
exec venv/bin/python app.py
