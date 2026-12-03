#!/usr/bin/env python3
"""Static consistency check: every task a pipeline references exists, every param it passes
is declared by the task, required task params are provided, and every
$(tasks.X.results.Y) points at a real result. Runs without a cluster."""
import re, sys, yaml
from pathlib import Path

root = Path(__file__).resolve().parent.parent / "platform-pipelines"
tasks = {}
for f in (root / "tasks").glob("*.yaml"):
    d = yaml.safe_load(f.read_text())
    tasks[d["metadata"]["name"]] = d["spec"]
errors = []
external = {"git-clone"}  # shipped by OpenShift Pipelines in openshift-pipelines ns
for f in (root / "pipelines").glob("*.yaml"):
    p = yaml.safe_load(f.read_text())
    pname = p["metadata"]["name"]
    pparams = {x["name"] for x in p["spec"]["params"]}
    pws = {x["name"] for x in p["spec"]["workspaces"]}
    by_name = {t["name"]: t for t in p["spec"]["tasks"]}
    for t in p["spec"]["tasks"]:
        ref = t["taskRef"]
        if ref.get("kind") == "ApprovalTask":
            continue
        tname = {x["name"]: x["value"] for x in ref["params"]}["name"]
        if tname in external:
            continue
        if tname not in tasks:
            errors.append(f"{pname}/{t['name']}: unknown task {tname}"); continue
        spec = tasks[tname]
        declared = {x["name"]: x for x in spec.get("params", [])}
        given = {x["name"] for x in t.get("params", [])}
        for g in given - declared.keys():
            errors.append(f"{pname}/{t['name']}: param {g} not declared by {tname}")
        for n, d in declared.items():
            if "default" not in d and n not in given:
                errors.append(f"{pname}/{t['name']}: required param {n} missing")
        twss = {w["name"] for w in spec.get("workspaces", [])}
        gws = {w["name"] for w in t.get("workspaces", [])}
        for w in twss - gws:
            errors.append(f"{pname}/{t['name']}: workspace {w} not bound")
        for w in gws - twss:
            errors.append(f"{pname}/{t['name']}: binds unknown workspace {w}")
        for w in t.get("workspaces", []):
            if w["workspace"] not in pws:
                errors.append(f"{pname}/{t['name']}: pipeline workspace {w['workspace']} missing")
        for a in t.get("runAfter", []):
            if a not in by_name:
                errors.append(f"{pname}/{t['name']}: runAfter unknown {a}")
    text = f.read_text()
    for m in re.finditer(r"\$\(params\.([\w-]+)", text):
        if m.group(1) not in pparams:
            errors.append(f"{pname}: $(params.{m.group(1)}) not declared")
    for m in re.finditer(r"\$\(tasks\.([\w-]+)\.results\.(\w+)\)", text):
        t = by_name.get(m.group(1))
        if not t:
            errors.append(f"{pname}: results from unknown task {m.group(1)}"); continue
        tname = {x["name"]: x["value"] for x in t["taskRef"]["params"]}["name"]
        if m.group(2) not in {r["name"] for r in tasks[tname].get("results", [])}:
            errors.append(f"{pname}: task {tname} has no result {m.group(2)}")
# task-internal: $(params.X) used must be declared
for name, spec in tasks.items():
    declared = {x["name"] for x in spec.get("params", [])}
    for m in re.finditer(r"\$\(params\.(\w+)\)", yaml.safe_dump(spec)):
        if m.group(1) not in declared:
            errors.append(f"task {name}: uses undeclared $(params.{m.group(1)})")
    rdeclared = {x["name"] for x in spec.get("results", [])}
    for m in re.finditer(r"\$\(results\.(\w+)\.path\)", yaml.safe_dump(spec)):
        if m.group(1) not in rdeclared:
            errors.append(f"task {name}: writes undeclared result {m.group(1)}")
print("\n".join(errors) if errors else f"OK: {len(tasks)} tasks, pipelines consistent")
sys.exit(1 if errors else 0)
