empty!(LOAD_PATH)
push!(LOAD_PATH, "@stdlib")
@assert VERSION == v"1.13.5"
using LinearAlgebra, SparseArrays, TOML

# Solve a small symmetric system and check the residual.
matrix = Symmetric([4.0 1.0; 1.0 3.0])
rhs = [9.0, 7.0]
solution = cholesky(matrix) \ rhs
@assert isapprox(solution, [20 / 11, 19 / 11])
@assert norm(matrix * solution - rhs) <= 1e-12
println("LinearAlgebra residual ", norm(matrix * solution - rhs))

# Compute a sparse weighted adjacency matrix product without densifying it.
adjacency = sparse([1, 2, 2], [2, 1, 3], [3, 5, 7], 3, 3)
product = adjacency * [2, 4, 6]
@assert nnz(adjacency) == 3
@assert product == [12, 52, 0]
println("SparseArrays product ", product)

# Parse a nested TOML document and round-trip the typed data.
settings = TOML.parse("[solver]\nmax_steps = 8\nrelative_tolerance = 1e-5\n")
buffer = IOBuffer()
TOML.print(buffer, settings)
restored = TOML.parse(String(take!(buffer)))
@assert restored == settings
@assert restored["solver"]["max_steps"] isa Integer
println("TOML round trip ", restored["solver"]["max_steps"])
println("Platform ", Sys.MACHINE, " Julia ", VERSION)
