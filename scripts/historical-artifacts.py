"""Resolve historical artifact selectors centrally and download exact verified ZIPs.

Only metadata is shared; application and SDK bytes remain in their original
artifact storage until a worker needs them. No fallback to discovery on workers.
"""
import fnmatch
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import zipfile


def require(condition, message):
    if not condition:
        raise ValueError(message)


def safe_name(name):
    return isinstance(name, str) and bool(re.fullmatch(r"[A-Za-z0-9_.+-]+", name)) and name not in (".", "..")


def valid_selector(mode, selector):
    if mode == "name":
        return safe_name(selector)
    return mode == "pattern" and isinstance(selector, str) and bool(re.fullmatch(r"[A-Za-z0-9_.+*?-]+", selector))


def matches(mode, selector, name):
    return name == selector if mode == "name" else fnmatch.fnmatchcase(name, selector)


def context(manifest):
    require(manifest.get("schemaVersion") == 1
            and manifest.get("repository") == os.environ["GITHUB_REPOSITORY"]
            and manifest.get("consumerRun") == os.environ["GITHUB_RUN_ID"]
            and manifest.get("consumerCommit") == os.environ["GITHUB_SHA"],
            "Source manifest is not for this workflow run and commit")


def source(manifest, run, commit):
    rows = [r for r in manifest["sources"] if str(r["id"]) == run]
    require(len(rows) == 1, f"Unverified or ambiguous source run {run}")
    row = rows[0]
    require(row["head_repository"]["full_name"] == manifest["repository"]
            and row["head_branch"] == "main" and re.fullmatch(r"[a-f0-9]{40}", row["head_sha"])
            and (not commit or row["head_sha"] == commit), f"Source identity mismatch: {run}")
    return row


def inventory(repo, run, row):
    raw = subprocess.check_output(["gh", "api", "--paginate", "--slurp",
        f"repos/{repo}/actions/runs/{run}/artifacts?per_page=100"])
    pages = json.loads(raw)
    require(isinstance(pages, list) and pages, f"Missing inventory for {run}")
    artifacts = [a for page in pages for a in page["artifacts"]]
    require(all(page["total_count"] == len(artifacts) for page in pages),
            f"Incomplete or changing inventory for {run}; rerun planning")
    require(len({a["id"] for a in artifacts}) == len(artifacts), f"Duplicate artifact ID for {run}")
    return artifacts


def project_artifact(a, run, row):
    require(type(a["id"]) is int and a["id"] > 0 and safe_name(a["name"]),
            "Unsafe artifact identity")
    require(a.get("expired") is False and re.fullmatch(r"sha256:[a-f0-9]{64}", a.get("digest") or ""),
            f"Expired artifact or missing native SHA-256 digest: {a['name']}")
    require(type(a["size_in_bytes"]) is int and a["size_in_bytes"] > 0, "Invalid artifact size")
    # The run-scoped API establishes membership. Check redundant identity when present.
    w = a.get("workflow_run")
    if w is not None:
        require(str(w["id"]) == run and w["head_sha"] == row["head_sha"]
                and w["head_branch"] == row["head_branch"], "Artifact source identity mismatch")
    return {k: a[k] for k in ("id", "name", "digest", "size_in_bytes")}



def frozen_catalog():
    path = os.environ.get("FROZEN_SOURCE_CATALOG")
    if not path:
        return {"runs": {}}
    data = json.loads(Path(path).read_text())
    require(data["schemaVersion"] == 1 and data["repository"] == os.environ["GITHUB_REPOSITORY"],
            "Invalid frozen catalog repository or schema")
    return data


def frozen_sources(requests):
    # Only reuse explicitly listed selections from completed, commit-pinned runs.
    # A mixed live/frozen run uses live verification for every selector.
    data = frozen_catalog()
    result = {}
    for run in sorted({r["run"] for r in requests}):
        entry = data["runs"].get(run)
        if entry is None:
            continue
        group = [r for r in requests if r["run"] == run]
        row = entry["source"]
        if not all(r["commit"] == row["head_sha"] and not r.get("allowInProgress")
                   and not r.get("workflowPath") and
                   (r.get("mode","") + ":" + r.get("selector","")) in entry["selections"]
                   for r in group):
            continue
        require(str(row["id"]) == run and row["status"] == "completed"
                and row["head_repository"]["full_name"] == data["repository"]
                and row["head_branch"] == "main", "Invalid frozen source identity")
        result[run] = entry
    return result


def frozen_inventory(entry, mode, selector):
    from datetime import datetime, timezone
    ids = entry["selections"][mode + ":" + selector]
    require(bool(ids) and len(set(ids)) == len(ids), "Invalid frozen selection")
    records = [entry["artifacts"][str(aid)] for aid in ids]
    for aid, artifact in zip(ids, records):
        require(aid == artifact["id"] and matches(mode, selector, artifact["name"]),
                "Frozen selection identity mismatch")
        expires = datetime.fromisoformat(artifact["expires_at"].replace("Z", "+00:00"))
        require(expires > datetime.now(timezone.utc), "Frozen artifact expired; explicit repin required")
    return records

def resolve(manifest, requests, list_inventory=inventory):
    context(manifest)
    selected = {}
    for req in requests:
        run, commit, mode, selector = (req[k] for k in ("run", "commit", "mode", "selector"))
        require(valid_selector(mode, selector), f"Unsupported artifact selector: {selector}")
        row = source(manifest, run, commit)
        require(row["status"] == "completed" or req.get("allowInProgress") is True,
                "Source not completed")
        key = (run, mode, selector)
        if key not in selected:
            selected[key] = None
    by_run = {}
    frozen = frozen_sources(requests)
    for run, mode, selector in selected:
        row = source(manifest, run, "")
        if run in frozen:
            require(row == frozen[run]["source"], "Frozen source differs from planned identity")
            candidates = frozen_inventory(frozen[run], mode, selector)
        else:
            if run not in by_run:
                by_run[run] = list_inventory(manifest["repository"], run, row)
            candidates = by_run[run]
        found = [a for a in candidates if matches(mode, selector, a["name"]) and a.get("expired") is False]
        require(bool(found), f"No unexpired artifacts match {run} {mode} {selector}")
        require(len({a["name"] for a in found}) == len(found),
                f"Ambiguous active artifact names: {run} {selector}")
        require(mode != "name" or len(found) == 1, "Exact name must resolve to one artifact")
        selected[run, mode, selector] = sorted((project_artifact(a, run, row) for a in found), key=lambda a: a["name"])
    # Store each artifact once even when several selectors overlap.
    catalog = {}
    selections = []
    for (run, mode, selector), artifacts in selected.items():
        for artifact in artifacts:
            key = str(artifact["id"])
            projected = dict(artifact, run=run)
            require(key not in catalog or catalog[key] == projected, "Conflicting artifact ID")
            catalog[key] = projected
        selections.append(dict(run=run, mode=mode, selector=selector, ids=[a["id"] for a in artifacts]))
    manifest.update(artifactInventoryVersion=1, inventoryRunCount=len(by_run),
                    frozenInventoryRunCount=len(frozen), uniqueArtifactCount=len(catalog), artifactSelectorCount=len(requests),
                    uniqueSelectorCount=len(selections), artifacts=catalog, selections=selections)
    return manifest


def extract(archive, destination):
    # GitHub uploads strip original mode bits; do not create links or special files.
    with zipfile.ZipFile(archive) as z:
        entries = []
        seen = set()
        root = destination.absolute()
        for info in z.infolist():
            name = info.filename
            path = PurePosixPath(name)
            mode = stat.S_IFMT(info.external_attr >> 16)
            require(name and not path.is_absolute() and "\\" not in name
                    and not any(part in ("", ".", "..") for part in name.rstrip("/").split("/"))
                    and mode in (0, stat.S_IFREG, stat.S_IFDIR),
                    f"Unsafe ZIP entry: {name}")
            target = root.joinpath(*path.parts)
            require(target not in seen, f"Duplicate ZIP entry: {name}")
            seen.add(target)
            require(target.resolve().is_relative_to(root.resolve())
                    and not any(p.is_symlink() for p in (target, *target.parents)),
                    f"Unsafe destination: {target}")
            entries.append((info, target))
        for info, target in entries:
            if info.is_dir():
                target.mkdir(parents=True, exist_ok=True)
            else:
                target.parent.mkdir(parents=True, exist_ok=True)
                with z.open(info) as src, target.open("wb") as dst:
                    shutil.copyfileobj(src, dst)


def verify_zip(archive, artifact):
    with archive.open("rb") as stream:
        digest = "sha256:" + hashlib.file_digest(stream, "sha256").hexdigest()
    require(digest == artifact["digest"], f"GitHub ZIP digest mismatch: {artifact['id']}")
    require(archive.stat().st_size == artifact["size_in_bytes"], f"GitHub ZIP size mismatch: {artifact['id']}")
    return digest


def fetch_zip(manifest, artifact, archive):
    with archive.open("wb") as out:
        subprocess.run(["gh", "api",
            f"repos/{manifest['repository']}/actions/artifacts/{artifact['id']}/zip"], stdout=out, check=True)
    verify_zip(archive, artifact)


def shared_zip_plan(manifest, requests, max_bytes):
    """Cache only repeated original ZIPs under a strict transfer-size budget."""
    from collections import Counter
    require(type(max_bytes) is int and max_bytes > 0, "Invalid shared ZIP budget")
    counts = Counter()
    selections = {(s["run"],s["mode"],s["selector"]): s["ids"] for s in manifest["selections"]}
    for r in requests:
        if "mode" in r:
            counts.update(selections[r["run"],r["mode"],r["selector"]])
    selected, used = [], 0
    # The native-reference route already deduplicates its four ZIPs locally;
    # prefer other repeated inputs. Native ZIPs can also be shared with byte tests.
    for aid in sorted(counts, key=lambda a: (-counts[a],manifest["artifacts"][str(a)]["size_in_bytes"],a)):
        artifact = manifest["artifacts"][str(aid)]
        size = artifact["size_in_bytes"]
        if counts[aid] > 1 and used + size <= max_bytes:
            selected.append(aid)
            used += size
    return dict(ids=sorted(selected), bytes=used, maxBytes=max_bytes,
                logicalRequests=sum(counts.values()), distinctArtifacts=len(counts),
                selectedRepeatedRequests=sum(counts[a] for a in selected),
                estimatedAvoidedHistoricalDownloads=sum(counts[a]-1 for a in selected))


def shared_zip(manifest, artifact):
    if artifact["id"] not in manifest.get("sharedZipPlan",{}).get("ids",[]):
        return None
    root = os.environ.get("SHARED_HISTORICAL_ZIP_CACHE")
    require(bool(root), "Planned shared ZIP cache was not supplied")
    archive = Path(root) / f"{artifact['id']}.zip"
    require(archive.is_file() and not archive.is_symlink(), "Planned shared ZIP missing")
    verify_zip(archive, artifact)
    return archive


def bundle_shared(manifest, dest):
    context(manifest)
    plan = manifest["sharedZipPlan"]
    ids = plan["ids"]
    require(len(set(ids))==len(ids), "Duplicate shared ZIP IDs")
    require(sum(manifest["artifacts"][str(a)]["size_in_bytes"] for a in ids)==plan["bytes"]
            and plan["bytes"]<=plan["maxBytes"], "Invalid shared ZIP byte budget")
    dest.mkdir(parents=True, exist_ok=False)
    for aid in ids:
        artifact = manifest["artifacts"][str(aid)]
        require(type(aid) is int and aid>0 and artifact["id"]==aid, "Invalid shared ZIP ID")
        fetch_zip(manifest, artifact, dest / f"{aid}.zip")
    (dest/"index.json").write_text(json.dumps(plan,sort_keys=True)+"\n")
    print("Shared original ZIP bundle: " + json.dumps(plan,sort_keys=True),file=sys.stderr)


def partition_shared(manifest, cache, plans, dest):
    """One historical fetch per ID, then family-specific short-lived bundles."""
    context(manifest)
    plan = manifest["sharedZipPlan"]
    cached = set(plan["ids"])
    selections = {(s["run"], s["mode"], s["selector"]): s["ids"]
                  for s in manifest["selections"]}
    covered = set()
    result = {}
    for family in ("relink", "byte", "payload", "modern"):
        requests = json.loads((plans / f"{family}.json").read_text())
        validate_plan(manifest, requests)
        ids = cached.intersection(aid for req in requests
            for aid in selections[req["run"], req["mode"], req["selector"]])
        covered.update(ids)
        target = dest / family
        target.mkdir(parents=True, exist_ok=False)
        size = 0
        for aid in sorted(ids):
            artifact = manifest["artifacts"][str(aid)]
            archive = cache / f"{aid}.zip"
            verify_zip(archive, artifact)
            shutil.copyfile(archive, target / archive.name)
            size += artifact["size_in_bytes"]
        index = dict(family=family, ids=sorted(ids), bytes=size,
                     originalBundleBytes=plan["bytes"],
                     bytesAvoidedPerRestore=plan["bytes"]-size)
        (target/"index.json").write_text(json.dumps(index,sort_keys=True)+"\n")
        result[family] = index
    require(covered == cached, "Shared ZIP partition omitted planned artifact IDs")
    print("Family ZIP partition: "+json.dumps(result,sort_keys=True), file=sys.stderr)
    return result


def bundle_native(manifest, dest):
    context(manifest)
    run = "48550211021"
    source(manifest, run, "f88000286d5e81fb15c8dac8ee1765d3c2fec4c5")
    rows = [s for s in manifest["selections"] if (s["run"],s["mode"],s["selector"]) == (run,"pattern","native-tools-*")]
    require(len(rows)==1 and len(rows[0]["ids"])==4, "Unexpected native reference set")
    dest.mkdir(parents=True, exist_ok=False)
    for aid in rows[0]["ids"]:
        artifact = manifest["artifacts"][str(aid)]
        require(artifact["run"]==run and artifact["id"]==aid and artifact["name"].startswith("native-tools-"),
                "Invalid native reference ID")
        cached = shared_zip(manifest, artifact)
        if cached is not None:
            shutil.copyfile(cached, dest / f"{aid}.zip")
        else:
            fetch_zip(manifest, artifact, dest / f"{aid}.zip")


def download(manifest, run, commit, mode, selector, dest, allow=False):
    context(manifest)
    require(manifest.get("artifactInventoryVersion") == 1, "Missing planned artifact inventory")
    require(valid_selector(mode, selector), "Invalid selector")
    row = source(manifest, run, commit)
    require(bool(commit) and (row["status"] == "completed" or allow), "Invalid source completion policy")
    selections = [s for s in manifest["selections"] if (s["run"], s["mode"], s["selector"]) == (run, mode, selector)]
    require(len(selections) == 1, f"Artifact selector absent or ambiguous in plan: {run} {selector}")
    ids = selections[0]["ids"]
    require(bool(ids) and len(set(ids)) == len(ids) and (mode != "name" or len(ids) == 1),
            "Invalid planned artifact IDs")
    names = set()
    for aid in ids:
        artifact = manifest["artifacts"][str(aid)]
        require(type(aid) is int and aid > 0 and artifact["id"] == aid and artifact["run"] == run
                and safe_name(artifact["name"]) and matches(mode, selector, artifact["name"])
                and artifact["name"] not in names
                and re.fullmatch(r"sha256:[a-f0-9]{64}", artifact["digest"]), "Invalid planned artifact metadata")
        names.add(artifact["name"])
        with tempfile.TemporaryDirectory() as tmp:
            native_cache = os.environ.get("NATIVE_ZIP_CACHE")
            if native_cache and run == "48550211021" and selector == "native-tools-*":
                archive = Path(native_cache) / f"{aid}.zip"
            else:
                archive = shared_zip(manifest, artifact)
                if archive is None:
                    archive = Path(tmp) / "artifact.zip"
                    fetch_zip(manifest, artifact, archive)
            digest = verify_zip(archive, artifact)
            target = dest / artifact["name"] if mode == "pattern" else dest
            extract(archive, target)
            print(f"Verified artifact {aid} {artifact['name']} {digest}", file=sys.stderr)


def budget_plan(manifest, requests, rate, reserve):
    """Conservative estimate of historical ZIP endpoint calls, not quota reservation."""
    require(type(reserve) is int and reserve >= 0, "Invalid API reserve")
    core = rate["resources"]["core"]
    remaining, limit, reset = (core[k] for k in ("remaining", "limit", "reset"))
    require(all(type(x) is int and x >= 0 for x in (remaining, limit, reset))
            and remaining <= limit, "Invalid GitHub API budget response")
    sizes = {(s["run"], s["mode"], s["selector"]): len(s["ids"])
             for s in manifest["selections"]}
    require(len(sizes) == len(manifest["selections"]), "Duplicate planned selector")
    downloads = sum(sizes[r["run"], r["mode"], r["selector"]]
                    for r in requests if "mode" in r)
    # The coordinator fetches each explicitly planned repeated ZIP once.
    # Keep the estimate conservative for other reuse and all unrelated API calls.
    saved = manifest.get("sharedZipPlan", {}).get("estimatedAvoidedHistoricalDownloads", 0)
    require(type(saved) is int and 0 <= saved <= downloads, "Invalid shared ZIP savings")
    estimate = downloads - saved
    result = dict(coreRemaining=remaining, coreLimit=limit, resetEpoch=reset,
                  logicalHistoricalZipRequests=downloads, sharedZipRequestsAvoided=saved,
                  plannedHistoricalZipRequests=estimate, reserve=reserve,
                  minimumRequired=estimate+reserve,
                  admitted=remaining >= estimate+reserve,
                  liveRunMetadataRequests=manifest["uniqueRunCount"]-manifest["frozenInventoryRunCount"],
                  liveInventoryTraversals=manifest["inventoryRunCount"])
    return result


def apply_budget(manifest, requests):
    reserve = os.environ.get("HISTORICAL_API_BUDGET_RESERVE")
    if reserve is None:
        return
    require(bool(re.fullmatch(r"[0-9]+", reserve)), "Invalid API reserve")
    rate = json.loads(subprocess.check_output(["gh", "api", "rate_limit"]))
    budget = budget_plan(manifest, requests, rate, int(reserve))
    manifest["apiBudget"] = budget
    # Preserve the blocked reason even when no manifest output is emitted.
    print("Historical API budget: " + json.dumps(budget, sort_keys=True), file=sys.stderr)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as stream:
            stream.write("\nHistorical API admission (estimate; not a quota reservation):\n\n")
            stream.write("~~~json\n" + json.dumps(budget, indent=2) + "\n~~~\n")
    require(budget["admitted"], "Insufficient GitHub core API budget; rerun planning after reset")


def validate_plan(manifest, requests):
    context(manifest)
    require(manifest.get("artifactInventoryVersion")==1, "Missing artifact inventory")
    require(manifest.get("apiBudget",{}).get("admitted") is True, "Central plan was not admitted")
    for req in requests:
        run, commit, mode, selector = (req[k] for k in ("run","commit","mode","selector"))
        row = source(manifest, run, commit)
        require(row["status"]=="completed" or req.get("allowInProgress") is True, "Source not completed")
        if req.get("workflowPath"):
            require(row.get("path")==req["workflowPath"], "Source workflow mismatch")
        selections = [x for x in manifest["selections"]
                      if (x["run"],x["mode"],x["selector"])==(run,mode,selector)]
        require(len(selections)==1 and bool(selections[0]["ids"]), "Central plan missing requested selection")
        for aid in selections[0]["ids"]:
            artifact = manifest["artifacts"][str(aid)]
            require(artifact["run"]==run and artifact["id"]==aid and
                    matches(mode,selector,artifact["name"]) and safe_name(artifact["name"]) and
                    re.fullmatch(r"sha256:[a-f0-9]{64}",artifact["digest"]), "Central plan artifact mismatch")


def main():
    if sys.argv[1] == "validate-plan":
        validate_plan(json.loads(Path(sys.argv[2]).read_text()), json.loads(Path(sys.argv[3]).read_text()))
    elif sys.argv[1] == "frozen-sources":
        requests = json.loads(Path(sys.argv[2]).read_text())
        print(json.dumps({run: entry["source"] for run, entry in frozen_sources(requests).items()}))
    elif sys.argv[1] == "bundle-shared":
        bundle_shared(json.loads(os.environ["SOURCE_MANIFEST"]), Path(sys.argv[2]))
    elif sys.argv[1] == "partition-shared":
        partition_shared(json.loads(os.environ["SOURCE_MANIFEST"]), Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4]))
    elif sys.argv[1] == "bundle-native":
        bundle_native(json.loads(os.environ["SOURCE_MANIFEST"]), Path(sys.argv[2]))
    elif sys.argv[1] == "resolve":
        manifest = json.load(sys.stdin)
        requests = json.loads(Path(sys.argv[2]).read_text())
        result = resolve(manifest, [r for r in requests if "mode" in r])
        cap = os.environ.get("HISTORICAL_SHARED_ZIP_MAX_BYTES")
        if cap is not None:
            result["sharedZipPlan"] = shared_zip_plan(result, requests, int(cap))
        apply_budget(result, requests)
        encoded = json.dumps(result, separators=(",", ":"))
        # GitHub job outputs are bounded and Linux env strings have a lower limit.
        require(len(encoded.encode()) <= 100_000, "Artifact manifest exceeds bounded job output; shard planning")
        print(encoded)
    elif sys.argv[1] == "download":
        run, commit, mode, selector, dest, allow = sys.argv[2:]
        require(allow in ("true", "false"), "Invalid completion policy")
        download(json.loads(os.environ["SOURCE_MANIFEST"]), run, commit, mode, selector, Path(dest), allow == "true")
    else:
        raise ValueError("Unknown artifact operation")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, OSError, subprocess.CalledProcessError, zipfile.BadZipFile) as exc:
        sys.exit(f"Historical artifact verification failed: {exc}")
