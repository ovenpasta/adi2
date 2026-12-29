#!/bin/sh
# Copies NEW to FILE if they differ, so that FILE keeps its time otherwise.
# Usage: if_changed.sh NEW FILE
cmp -s "$1" "$2" || cp "$1" "$2"
