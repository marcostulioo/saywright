#!/bin/zsh
# Checks the LLM's cleanup on fixed dictations. Costs a fraction of a cent on OpenRouter.
#   OPENROUTER_API_KEY=… scripts/eval-rewrite.sh [model]
#   LLM_BASE_URL=http://localhost:11434/v1 scripts/eval-rewrite.sh qwen3.5:4b
set -e
cd "${0:a:h}/.."
swift run -q SaywrightEval evals/clean.json "$@"
