class PackageTaskTopics
  # Query vocabulary for the catalog taxonomy. Phrases describe capabilities
  # across publishers and can select more than one topic.
  DESCRIPTIONS = {
    "Array representations" => "array axes|array view|fixed size|fixed length|lazy array|matrix storage|multidimensional climate|named axes|sparse arrays|starting index",
    "Accelerator programming" => "accelerator kernels|amd gpu|gpu array|gpu kernels|heterogeneous programming|kernel portability|nvidia gpu|rocm",
    "Audio processing" => "audio files|audio samples|sound recording|wav files",
    "Automatic differentiation" => "automatic derivatives|differentiate code|differentiate through|reverse mode|forward mode",
    "Bayesian inference" => "bayesian models|hierarchical model|posterior inference|posterior draws",
    "Benchmarking" => "benchmark functions|benchmark timing|execution timing|microbenchmarks|runtime measurements",
    "Clustering" => "cluster analysis|group similar|k means|kmeans|unsupervised clusters",
    "Command-line tools" => "cli|command line arguments|terminal output",
    "Dates and times" => "calendar dates|date parsing|time zones|timestamps",
    "Differential equations" => "differential equation solvers|dae|dde|ode|odes|sde|sdes|time integration",
    "Dimensionality reduction" => "dimension reduction|embedding high dimensional|high dimensional points|low dimensional embedding",
    "Documentation" => "api documentation|docs generator|documentation generator|publish docs|source docstrings",
    "File format interfaces" => "file io|file format dispatch",
    "Fourier transforms" => "fourier transform|frequency spectrum|spectrogram|short time fourier transform|stft",
    "Geometry" => "geometric operations|polygon intersection|polygon overlap|spatial geometry",
    "Geospatial analysis" => "coordinate reference system|crs|latitude and longitude|projected coordinate|geographic coordinates|georeferenced raster|map features|reproject|shapefile|shp",
    "HTTP clients and servers" => "http api|http requests|rest api|rest endpoint|web requests",
    "Image formats" => "image file|jpeg|png|tiff",
    "Image processing" => "binary image|connected components|image morphology|image segmentation|pixel operations",
    "Interpolation" => "interpolate|interpolating|interpolator|spline fit|spline interpolation",
    "Logging and observability" => "progress bar|progress indicator|progress reporting|progress meter|structured logging",
    "Monte Carlo methods" => "effective sample size|hamiltonian monte carlo|mcmc|no u turn sampler|nuts",
    "Network algorithms" => "shortest path|shortest route|minimum cost path",
    "Numerical arithmetic" => "arbitrary precision|interval arithmetic|rigorous bounds|validated numerics",
    "Numerical integration" => "area under|integrate a callable|numerical quadrature|quadrature",
    "Numerical linear algebra" => "diagonalize|eigenvalues|eigenvectors|iterative matrix|linear solve|matrix free|sparse matrix",
    "Optimization" => "linear programming|nonlinear objective|nonlinear optimization|semidefinite|solve optimization|constrained optimization",
    "Package management" => "generate a package|new julia package|package skeleton|package scaffolding|package template|starter repository",
    "Parallel computing" => "cpu cores|multithread|multithreading|parallel loops|threaded reductions",
    "Physical units" => "dimensional analysis|physical quantities|unit conversions|units of measure",
    "Probability distributions" => "distribution sampling|gaussian distribution|multivariate normal|probability density|random variates",
    "Regression models" => "curve fitting|fit a curve|linear regression|logistic regression|logit model|ordinary least squares",
    "Scientific file formats" => "climate grids|geotiff|netcdf|scientific data files|weather fields",
    "Scientific graphics" => "3d plotting|3d surface|plot 3d|scientific plots|surface plots",
    "Serialization" => "deserialize|line delimited json|ndjson|serialize",
    "Signal processing" => "digital filter|frequency drift|short time fourier|high pass|resample|sample rate|sampled signal|spectrogram|waveform",
    "Statistical inference" => "confidence interval|different means|hypothesis test|significance test|t test",
    "Symbolic computing" => "algebraic expression|symbolic algebra|symbolic expressions|symbolically",
    "Tabular formats" => "binary columnar|binary column store|excel workbook|spreadsheet|xlsx",
    "Templating" => "ci templates|project scaffolding|starter template",
    "Text processing" => "format columns|pretty print|terminal table",
    "Time series" => "indexed by time|sampled time series|temporal data",
    "Uncertainty propagation" => "error bars|propagate uncertainty|propagate the uncertainty",
    "Web frameworks" => "handler functions|http api|web app|web endpoints|web server"
  }.freeze

  CAPABILITIES = {
    /\b(?:binary (?:file|format|storage)|hierarchical data)\b/i => "hierarchical binary serialization",
    /\b(?:time zones?|meeting times?|daylight saving)\b/i => "time zone",
    /\b(?:yes or no|integer program|binary decision)/i => "mixed integer optimization",
    /\b(?:animation|animated gif|animate|plot frames)\b/i => "plotting graphics animation",
    /\b(?:video|mp4|movie|video frames)\b/i => "video input output",
    /\b(?:terminal|repl|ascii|text based)\b.*\b(?:plot|chart|graph)|\b(?:plot|chart|graph)\b.*\b(?:repl|terminal|ascii)\b/i => "unicode plotting terminal",
    /\b(?:recomputing|memoiz\w*|cache function results)\b/i => "memoization",
    /\b(?:pass messages|message passing|supercomputer)\b/i => "message passing interface",
    /\b(?:surviv\w*|censor\w*|time to event)\b/i => "survival analysis",
    /\b(?:random (?:intercept|effects?)|mixed effects?)\b/i => "mixed effects models",
    /\b(?:predictive uncertainty|kriging)\b/i => "gaussian processes",
    /\b(?:index notation|tensor contraction|einstein summation)\b/i => "einstein summation tensor contraction",
    /\b(?:standalone executable|executable|compile.*application)\b/i => "compiler applications",
    /\b(?:call|invoke|written in|interface to) R\b/ => "R interface",
    /\b(?:exchange|call|interop\w*|interface|between)\b.*\bpython\b/i => "python interface",
    /\b(?:crosses zero|find zeros?|zero crossings?|roots? of)\b/i => "root finding nonlinear equations",
    /\b(?:wave recording|wav files?|audio samples)\b/i => "wav audio",
    /\b(?:physical units|si units|unit conversion)\b/i => "physical units quantities",
    /\b(?:gpu kernels?|kernel.*(?:nvidia|amd)|backend independent)\b/i => "gpu kernel abstractions",
    /\b(?:docstrings?|generate docs|build docs)\b/i => "documentation generator",
    /\b(?:benchmark\w*|runtime and allocations|timing measurements)\b/i => "benchmarking performance",
    /\b(?:image coordinates|pixel grid|resample.*image)\b/i => "image transformations",
    /\b(?:amd gpu|rocm)\b/i => "amd rocm",
    /\b(?:nvidia gpu|cuda)\b/i => "nvidia cuda",
    /\b(?:weather fields|climate grids)\b/i => "raster netcdf dimensional array",
    /\b(?:shp|shapefiles?)\b/i => "shapefile",
    /\b(?:logit|binomial response)\b/i => "generalized linear logistic regression",
    /\b(?:sensitivity parameters?|parameter fitting)\b/i => "sensitivity estimation differential equation",
    /\b(?:eigenvectors?|diagonalize)\b/i => "linear algebra eigendecomposition",
    /\b(?:sparse matrix|sparse matrices)\b/i => "sparse arrays",
    /\b(?:short[- ]time fourier transform|stft)\b/i => "spectrogram signal processing",
    /\b(?:binary columnar|binary column store)\b/i => "columnar parquet arrow",
    /\bcvxpy\b/i => "convex optimization modeling"
  }.freeze

  VOCABULARY = DESCRIPTIONS.transform_values do |description|
    /\b(?:#{description.split("|").map { |phrase| Regexp.escape(phrase).gsub('\\ ', '[- ]') }.join('|')})\b/i
  end.freeze

  def self.capabilities(query)
    CAPABILITIES.filter_map { |pattern, phrase| phrase if pattern.match?(query) }.join(" ")
  end

  def self.match(query)
    normalized = query.downcase
    $sub_category_map.keys.select do |topic|
      normalized.include?(topic.downcase) || VOCABULARY[topic]&.match?(normalized)
    end
  end
end
