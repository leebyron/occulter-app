#!/bin/bash
set -eu
number='(0|[1-9][0-9]*)'
if [[ ! ${1:-} =~ ^v$number\.$number(\.$number)?$ ]]; then
    echo 'Expected a final version tag like v0.121 or v1.2.3' >&2
    exit 2
fi
