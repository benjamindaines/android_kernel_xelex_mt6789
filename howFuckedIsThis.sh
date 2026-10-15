#!/bin/bash

# what actually landed locally?
echo "== remote-tracking branches =="; git for-each-ref refs/remotes/ack
echo "== do the tags exist locally? =="; git tag -l 'android12-5.10.149_r00' 'android12-5.10.205_r00' 'ASB-2026-08-03_12-5.10'

# fetch the specific tags (single-tag fetch; avoids pulling kernel/common's entire tag universe)
git fetch ack tag android12-5.10.149_r00
git fetch ack tag android12-5.10.205_r00
git fetch ack tag ASB-2026-08-03_12-5.10

# confirm they resolve now
echo "== resolve check =="
for t in android12-5.10.149_r00 android12-5.10.205_r00 ASB-2026-08-03_12-5.10; do
  printf '%s -> %s\n' "$t" "$(git rev-parse --short "$t" 2>&1)"
done
