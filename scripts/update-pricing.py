#!/usr/bin/env python3
"""Explicit maintenance task; the app itself never downloads pricing."""
import datetime
import json
import pathlib
import urllib.request

url = "https://raw.githubusercontent.com/BerriAI/litellm/main/model_prices_and_context_window.json"
with urllib.request.urlopen(url, timeout=30) as response:
    source = json.load(response)

models = {}
for model, values in source.items():
    if not model.startswith(("gpt-", "o1", "o3", "o4", "codex-")) or not isinstance(values, dict):
        continue
    fields = {key: value for key, value in values.items()
              if key.startswith(("input_cost_per_token", "output_cost_per_token", "cache_read_input_token_cost"))
              and isinstance(value, (int, float))}
    if "input_cost_per_token" in fields and "output_cost_per_token" in fields:
        models[model] = fields

if len(models) < 10:
    raise SystemExit("Unexpected pricing schema; kept the existing snapshot.")
snapshot = {"updatedAt": datetime.datetime.now(datetime.timezone.utc).date().isoformat(),
            "source": "https://github.com/BerriAI/litellm/blob/main/model_prices_and_context_window.json",
            "models": models}
destination = pathlib.Path(__file__).resolve().parents[1] / "Sources/UsageCore/Resources/pricing.json"
destination.write_text(json.dumps(snapshot, indent=2, sort_keys=True) + "\n")
print(f"Updated {len(models)} model rates in {destination}")
