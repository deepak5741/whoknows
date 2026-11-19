#!/bin/bash
pkill -f "WhoKnows" || true
pkill -f "GhostTeach" || true
sleep 0.5
open "/Applications/Who Knows.app"
echo "🎓 Who Knows launched!"
