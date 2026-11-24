#!/usr/bin/env python3
"""Replay frozen search for a staged catalog, using read-only loopback GETs."""

import argparse
import csv
import json
from pathlib import Path
from statistics import median
from time import perf_counter
from urllib.parse import urlencode, urlsplit
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener

ROOT = Path(__file__).resolve().parents[1]
FROZEN = ROOT / "docs/evidence/1377c"
EVAL = ROOT / "docs/evidence/retrieval-eval"
PERF = ROOT / "docs/evidence/perf1407"
IDENTITIES = {"Example.jl": "example", "7876af07-990d-54b4-ab0e-23690620f79a": "example"}
IDENTITY_UUIDS = {
    "example": "7876af07-990d-54b4-ab0e-23690620f79a",
    "makie": "ee78f7c6-11fb-53f2-987a-cfe4a2b5a57a",
    "csv": "336ed68f-0bac-5ca0-87d4-7b16caf5d00b",
    "dataframes": "a93c6f00-e57d-5684-b7b6-d8193f3e46c0",
    "plots": "91a5bcdd-55d7-5caf-9e0b-520d859cae80",
    "ordinarydiffeq": "1dea7af3-3e70-54e6-95c3-0bf5283fa5ed",
    "statsbase": "2913bbd2-ae8a-5f71-8c99-4fb6c76f3a91",
    "cairomakie": "13f3f980-e62b-5c42-98c6-ff1f3baf88f0",
}


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def cohort():
    with (FROZEN / "search-task-grades.tsv").open() as stream:
        grades = {row["query"]: row["known_target_slugs"].split(",")
                  for row in csv.DictReader(stream, delimiter="\t")}
    for line in (FROZEN / "search-baseline.jsonl").read_text().splitlines():
        row = json.loads(line)
        if "query" not in row:
            continue
        query = row["query"]
        if row["intent"] == "identity":
            targets = [IDENTITIES.get(query, query.casefold())]
        else:
            targets = grades.get(query, [])
        yield row, targets


def slug(url):
    return urlsplit(url).path.rsplit("/", 1)[-1].casefold()


def task_hit(row):
    if "target_uuids" in row:
        return bool({match["uuid"] for match in row["matches"]} & set(row["target_uuids"]))
    return bool({slug(url) for url in row["first_five"]} & set(row["targets"]))


def metrics(rows):
    exact = [r for r in rows if r["intent"] == "identity"]
    tasks = [r for r in rows if r["intent"] == "task"]

    def exact_hit(row):
        if "matches" in row:
            return bool(row["matches"]) and row["matches"][0]["uuid"] == IDENTITY_UUIDS[row["targets"][0]]
        return bool(row["first_five"]) and slug(row["first_five"][0]) in row["targets"]

    return {
        "queries": len(rows),
        "identity_top_one": sum(map(exact_hit, exact)),
        "identity_total": len(exact),
        "task_top_five": sum(map(task_hit, tasks)),
        "task_total": len(tasks),
        "zero_results": sum(not r["first_five"] for r in rows),
        "median_ms": median(r["ms"] for r in rows),
    }


def fetch_case(opener, port, expected_snapshot, query):
    encoded = urlencode({"search": query, "summary": "compact"})
    request = Request(f"http://127.0.0.1:{port}/api/v1/search?{encoded}",
                      headers={"Ahoy-Visit": "92b3e31e-268e-4e16-bc73-a8565089db71"})
    started = perf_counter()
    with opener.open(request, timeout=60) as response:
        payload = json.load(response)
    elapsed = round((perf_counter() - started) * 1000, 3)
    snapshot = expected_snapshot or payload["catalog_revision"]
    if not snapshot or payload["catalog_revision"] != snapshot:
        raise ValueError(f"{query}: expected catalog {snapshot}, got {payload['catalog_revision']}")
    return snapshot, elapsed, payload


def extended_replay(port, snapshot, split):
    opener = build_opener(ProxyHandler({}), NoRedirect())
    with (PERF / "splits.tsv").open() as stream:
        memberships = {row["id"]: row["split"] for row in csv.DictReader(stream, delimiter="\t")}
    with (PERF / "query-pairs.tsv").open() as stream:
        cases = list(csv.DictReader(stream, delimiter="\t"))
    results = []
    for index, row in enumerate(cases, 1):
        case_id = f"p{index:03d}"
        if memberships[case_id] != split:
            continue
        for variant in ("a", "b"):
            query = row[f"query_{variant}"]
            snapshot, elapsed, payload = fetch_case(opener, port, snapshot, query)
            results.append({"id": case_id, "variant": variant, "query": query, "intent": row["intent"],
                            "ms": elapsed, "packages": [{"uuid": match["uuid"], "slug": slug(match["url"])}
                                                        for match in payload["packages"][:5]],
                            "runtime_evidence": bool(payload.get("runtime_evidence"))})
    if len(results) != 170:
        raise ValueError(f"Incomplete {split} split: {len(results)} queries")
    return {"snapshot": snapshot, "split": split, "results": results}


def replay(port, expected_snapshot, transfer=False):
    opener = build_opener(ProxyHandler({}), NoRedirect())
    baseline, results = [], []
    snapshot = expected_snapshot
    cases = cohort()
    target_identities = json.loads((EVAL / "target-identities.json").read_bytes())
    known_uuids = target_identities["target_uuids"]
    unresolved = set(target_identities["unresolved_target_slugs"])
    if transfer:
        with (EVAL / "transfer-cohort.tsv").open() as stream:
            cases = [(row, row["targets"].split(",")) for row in csv.DictReader(stream, delimiter="\t")]
    for original, targets in cases:
        intent = original["intent"]
        if intent in {"task", "symbol"} and (unknown := set(targets) - known_uuids.keys() - unresolved):
            raise ValueError(f"{original['query']}: missing identities for {', '.join(sorted(unknown))}")
        snapshot, elapsed, payload = fetch_case(opener, port, snapshot, original["query"])
        rows = payload["packages"][:5]
        baseline.append({**original, "targets": targets})
        results.append({"intent": intent, "query": original["query"], "ms": elapsed,
                        "targets": targets, "target_uuids": [known_uuids[target] for target in targets if target in known_uuids],
                        "first_five": [r["url"] for r in rows],
                        "matches": [{k: r.get(k) for k in ("name", "uuid", "url", "match_reason")} for r in rows]})
    if transfer:
        identity = [r for r in results if r["intent"] == "identity"]
        tasks = [r for r in results if r["intent"] == "task"]
        symbols = [r for r in results if r["intent"] == "symbol"]
        negatives = [r for r in results if r["intent"] == "negative"]
        if (len(results), len(identity), len(tasks), len(symbols), len(negatives)) != (23, 10, 6, 4, 3):
            raise ValueError("Transfer cohort is incomplete")

        summary = {"queries": len(results), "identity_total": len(identity), "task_total": len(tasks),
                   "identity_top_one": sum(bool(r["matches"]) and r["matches"][0]["uuid"] in r["targets"] for r in identity),
                   "task_top_five": sum(map(task_hit, tasks)), "symbol_top_five": sum(map(task_hit, symbols)),
                   "negative_abstentions": sum(not r["matches"] for r in negatives),
                   "median_ms": median(r["ms"] for r in results)}
        return {"snapshot": snapshot, "summary": summary, "results": results}

    summary = metrics(results)
    if (summary["queries"], summary["identity_total"], summary["task_total"]) != (40, 10, 14):
        raise ValueError("Frozen cohort is incomplete")
    return {"snapshot": snapshot, "baseline": metrics(baseline), "summary": summary, "results": results}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=3778)
    parser.add_argument("--snapshot", help="Require every response to identify this staged snapshot")
    parser.add_argument("--minimum-task-hits", type=int, default=0, choices=range(15), metavar="0..14")
    parser.add_argument("--maximum-zero-results", type=int, help="Fail when the frozen cohort exceeds this number")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--transfer", action="store_true", help="Replay the independent six-task transfer cohort and controls")
    mode.add_argument("--extended", choices=("dev", "heldout"), help="Record top-five results for one split of the expanded cohort")
    args = parser.parse_args()
    if args.extended:
        if not args.snapshot or args.port == 3777:
            parser.error("--extended requires --snapshot and an isolated lane port")
        print(json.dumps(extended_replay(args.port, args.snapshot, args.extended), ensure_ascii=False))
        return 0
    receipt = replay(args.port, args.snapshot, args.transfer)
    print(json.dumps(receipt, ensure_ascii=False, indent=2))
    summary = receipt["summary"]
    return int(summary["identity_top_one"] != 10 or summary["task_top_five"] < args.minimum_task_hits
               or (not args.transfer and args.maximum_zero_results is not None
                   and summary["zero_results"] > args.maximum_zero_results)
               or (args.transfer and (summary["symbol_top_five"] < 3 or summary["negative_abstentions"] != 3)))


if __name__ == "__main__":
    raise SystemExit(main())
