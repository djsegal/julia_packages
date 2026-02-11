#!/usr/bin/env python3
"""Replay the frozen 1377c search cohort against the loopback preview."""
import json
from statistics import median, quantiles
from time import perf_counter
from urllib.parse import urlencode
from urllib.request import urlopen


COHORT = {
    "identity": ["Example", "Example.jl", "Makie", "CSV", "DataFrames", "Plots", "OrdinaryDiffEq",
                 "StatsBase", "CairoMakie", "7876af07-990d-54b4-ab0e-23690620f79a"],
    "typo": ["Dataframse", "OrdinayDiffEq", "Makiee", "CairoMaki", "StatBase", "Plotss"],
    "task": ["stiff differential equations", "read csv missing values", "linear mixed models",
             "automatic differentiation", "sparse linear solve", "read netcdf", "fourier transform",
             "sparse jacobian", "bayesian inference", "integer programming", "survival analysis",
             "write parquet", "parallel hdf5", "spectral clustering"],
    "symbol": ["DataFrames.select!", "CSV.File", "Makie.Figure", "LinearAlgebra.mul!",
               "solve!", "@variable"],
    "alternatives": ["alternatives to DataFrames", "alternatives to Plots",
                     "ODE solvers with events", "CSV readers with streaming"],
}

results = []
for intent, queries in COHORT.items():
    timings = []
    for query in queries:
        started = perf_counter()
        params = urlencode({"search": query})
        with urlopen(f"http://127.0.0.1:3777/packages.json?{params}", timeout=60) as response:
            rows = json.load(response)
        elapsed = round(1000 * (perf_counter() - started), 1)
        timings.append(elapsed)
        result = {"intent": intent, "query": query, "total_on_page": len(rows),
                  "ms": elapsed, "first_five": [row["url"] for row in rows[:5]]}
        results.append(result)
        print(json.dumps(result), flush=True)
    print(json.dumps({"intent": intent, "p50_ms": median(timings),
                      "p95_ms": quantiles(timings, n=20, method="inclusive")[18],
                      "zero": sum(row["total_on_page"] == 0 for row in results if row["intent"] == intent)}))
