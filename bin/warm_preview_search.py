#!/usr/bin/env python3
"""Warm the recorded search queries on the loopback preview."""

import argparse
import csv
import json
from pathlib import Path
from time import monotonic
from urllib.parse import urlencode
from urllib.request import build_opener, ProxyHandler


QUERY_FILE = Path(__file__).resolve().parents[1] / "docs/evidence/ux1392/queries.tsv"


def warm_search(port, *, budget=420):
    origin = f"http://127.0.0.1:{port}"
    local = build_opener(ProxyHandler({}))
    with QUERY_FILE.open(newline="") as stream:
        queries = [query for _, query in csv.reader(stream, delimiter="\t")]
    assert len(queries) == len(set(queries)) == 30 and "plot" in queries
    deadline = monotonic() + budget

    def request(query, route):
        url = origin + route + "?" + urlencode({"search": query})
        started = monotonic()
        remaining = deadline - started
        if remaining <= 0:
            raise TimeoutError("Search warmup exceeded its deadline")
        with local.open(url, timeout=min(remaining, 60)) as response:
            if response.status != 200 or response.url != url or not response.read():
                raise RuntimeError(f"Search warmup failed for {route} and {query!r}")
        return round(monotonic() - started, 4)

    queries.remove("plot")
    queries.insert(0, "plot")
    samples = [{"query": query, "page_seconds": request(query, "/packages"),
                "preview_seconds": request(query, "/api/v1/search/preview")} for query in queries]
    return {"queries": samples, "first_live_plot_seconds": request("plot", "/packages")}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=3777)
    args = parser.parse_args()
    print(json.dumps(warm_search(args.port), indent=2))
