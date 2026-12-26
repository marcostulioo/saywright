#!/bin/zsh
# Checks the LLM's two modes on fixed dictations. Costs a fraction of a cent on OpenRouter.
#   OPENROUTER_API_KEY=… scripts/eval-rewrite.sh [model]
#   LLM_BASE_URL=http://localhost:11434/v1 scripts/eval-rewrite.sh qwen3.5:4b
set -e
cd "${0:a:h}/.."
swift build --product SaywrightEval >&2
failed=0
for mode in clean structured; do .build/debug/SaywrightEval evals/$mode.json "$@" || failed=1; echo; done
exit $failed
