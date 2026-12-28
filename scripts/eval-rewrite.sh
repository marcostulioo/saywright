#!/bin/zsh
# Checks the LLM's two modes on fixed dictations. Free but slow on Groq; a fraction of a cent on OpenRouter.
#   GROQ_API_KEY=… scripts/eval-rewrite.sh [model]
#   OPENROUTER_API_KEY=… scripts/eval-rewrite.sh [model]
#   LLM_BASE_URL=http://localhost:11434/v1 scripts/eval-rewrite.sh qwen3.5:4b
#   or fill in .env, from .env.example
set -e
cd "${0:a:h}/.."
if [[ -z $GROQ_API_KEY && -z $OPENROUTER_API_KEY && -z $LLM_BASE_URL && -f .env ]]; then set -a; source ./.env; set +a; fi
swift build --product SaywrightEval >&2
failed=0
for mode in clean structured; do .build/debug/SaywrightEval evals/$mode.json "$@" || failed=1; echo; done
exit $failed
