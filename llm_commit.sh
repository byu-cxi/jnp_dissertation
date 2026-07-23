#!/bin/bash

# Start Ollama
ollama serve > /dev/null 2>&1 &
OLLAMA_PID=$!

# Wait until the server is actually ready
echo "Waiting for Ollama to start..."
for i in {1..20}; do
    if curl -s http://localhost:11434/api/tags | jq -e . >/dev/null 2>&1; then
        echo "Ollama is ready."
        break
    fi
    sleep 0.5
done

# Get unstaged changes diff
DIFF=$(git diff)
if [ -z "$DIFF" ]; then
    echo "No unstaged changes found."
    [ -n "$OLLAMA_PID" ] && kill $OLLAMA_PID 2>/dev/null
    exit 1
fi

# Create and escape the prompt
PROMPT="Analyze the following git diff and write a concise, imperative-style commit message (50-70 characters) summarizing the changes. Focus on the intent, not the mechanics. Omit prefix tags like \"fix:\" or \"feat:\".

Diff:
---
$DIFF
---"

PROMPT_JSON=$(printf '%s' "$PROMPT" | jq -Rs .)

# Query Ollama
RESPONSE=$(curl -s -X POST http://localhost:11434/api/generate \
    -H "Content-Type: application/json" \
    -d "{\"model\": \"mistral:7b\", \"prompt\": $PROMPT_JSON, \"stream\": false}" | jq -r '.response')

RESPONSE=$(echo "$RESPONSE" | tr -d '\n' | xargs)

echo "Suggested commit message:"
echo "$RESPONSE"
echo

# Stop Ollama if we started it
[ -n "$OLLAMA_PID" ] && kill $OLLAMA_PID 2>/dev/null

# Commit prompt
read -p "Commit with this message? [Y/n] " -n 1 -r
echo
if [[ $REPLY =~ ^[Yy]$ ]] || [[ -z $REPLY ]]; then
    git add -A
    git commit -m "$RESPONSE"
    echo "Committed."

    # Push prompt
    read -p "Push to remote? [Y/n] " -n 1 -r PUSH_REPLY
    echo
    if [[ $PUSH_REPLY =~ ^[Yy]$ ]] || [[ -z $PUSH_REPLY ]]; then
        git push
        echo "Pushed."
    else
        echo "Push aborted."
    fi
else
    echo "Commit aborted."
fi