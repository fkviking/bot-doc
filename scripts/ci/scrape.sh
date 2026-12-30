#!/usr/bin/env bash
set -euo pipefail

: "${APPLICATION_ID:?}" "${API_KEY:?}"
CONFIG=$(cat scribe.config.json)
export CONFIG

docker run --rm -e APPLICATION_ID -e API_KEY -e CONFIG "$1" 2>&1 | tee scrape.log
if grep -qE 'AlgoliaException|RequestException' scrape.log; then
  echo "::error::Algolia rejected part of the records, the index is incomplete"
  exit 1
fi
