class EvidencePassage < ApplicationRecord
  DEPRECATION_PATH = "(^|/)deprecat[^/]*(/|$)"
  # Reviewed against the exact Tables 1.14.0 archive and current extractor.
  DOCUMENTATION_CORRECTIONS = {
    "935cfa99d33bee8e2292f4de93646e3cefd059494a9a2e598c7db2d414f8c324" => nil,
    "61b9d1f57bc1c421d28744a8d2856872bc0729288fea16975cb1c3e6677615dd" => "Tables.rows"
  }.merge(Rails.root.join("config/syntax_documentation_corrections.jsonl").each_line.to_h do |line|
    row = JSON.parse(line)
    [row.fetch("id"), row.fetch("symbol")]
  end).freeze
  QUALIFIED_SYMBOL = /\A([\p{L}_][\p{L}\p{N}_]*)\.(@?[\p{L}_][\p{L}\p{N}_.]*!?|:[^\p{L}\p{N}\s]+)\z/
  POINT_DISTANCE_TASK = /\A(?:how (?:do I|to) )?(?:calculate|compute|find) (?:the )?(?:(?:great[- ]circle|geodesic|surface|straight[- ]line) distance between (?:two )?(?:latitude[ ,\/-]+longitude|longitude[ ,\/-]+latitude|gps|geodetic) (?:points|coordinates)|angular separation between two sky positions)\b/i
  HISTOGRAM_RECOVERY = /\A(?:(?:weighted )?histogram that exactly (?:recovers|reconstructs) (?:every |the )?original (?:floating[- ]point )?samples? (?:solely|only) from (?:its |the )?(?:bin )?counts|(?:can (?:I|you)|how (?:do I|to)) (?:exactly )?(?:recover|reconstruct) (?:the )?original (?:floating[- ]point )?samples? (?:exactly )?(?:from (?:only |solely )?(?:the )?histogram (?:bin )?counts(?: alone)?|(?:solely|only) from (?:the )?histogram (?:bin )?counts))[.?!]?\z/i
  REVIEWED_TASKS = {
    "spherical_point_distance" => [/\A(?:how (?:do I|to) )?(?:calculate|compute|find) (?:the )?great[- ]circle distance between (?:two )?(?:latitude[ ,\/-]+longitude|longitude[ ,\/-]+latitude|gps) (?:points|coordinates)(?: on (?:a|the) (?:sphere|spherical earth))?(?: in met(?:er|re)s)?(?: (?:without specifying a radius|using the default (?:earth )?radius))?[.?!]?\z/i],
    "ellipsoidal_point_distance" => [/\A(?:how (?:do I|to) )?(?:calculate|compute|find) (?:the )?(?:geodesic|great[- ]circle|surface) distance between (?:two )?(?:latitude[ ,\/-]+longitude|longitude[ ,\/-]+latitude|gps) (?:points|coordinates) (?:on (?:an? (?:earth )?ellipsoid|wgs\s?84)|using wgs\s?84)(?: in met(?:er|re)s)?[.?!]?\z/i],
    "geodetic_straight_line_distance" => [/\A(?:calculate|compute|find) (?:the )?straight[- ]line distance between two geodetic coordinates[.?!]?\z/i],
    "astronomical_angular_separation" => [/\A(?:calculate|compute|find) (?:the )?angular separation between two sky positions in radians[.?!]?\z/i],
    "zarr_chunk_slice" => [/\A(?:how (?:do I|to) )?(?:slice|read) (?:a |an )?chunked compressed Zarr array (?:on disk|from disk) without (?:reading|loading) (?:the )?(?:whole|entire) (?:array|dataset)[.?!]?\z/i],
    "jld2_dictionary_compression" => [/\A(?:how (?:do I|to) )?save (?:a |the )?(?:Julia )?dictionary with compressed data (?:in|to) (?:a )?JLD2 file[.?!]?\z/i],
    "hilbert_analytic_signal" => [/\A(?:compute|construct|obtain) (?:an? |the )?analytic (?:signal|representation) (?:from|of) (?:a )?real (?:array|vector|signal) (?:using|with|via) (?:the )?Hilbert transform[.?!]?\z/i],
    "reverse_mode_jacobian" => [/\A(?:compute|calculate|evaluate) (?:a |the )?Jacobian (?:using|with|via) (?:automatic differentiation in reverse mode|reverse[- ]mode (?:automatic differentiation|AD))[.?!]?\z/i],
    "shapefile_coordinates" => [/\A(?:read|extract|get) (?:the )?(?:polygon|geometry) coordinates from (?:an? )?(?:ESRI )?shapefile (?:through|via|with|using) GeoInterface[.?!]?\z/i],
    "periodic_spectrum" => [/\A(?:estimate|compute) (?:a |the )?(?:periodic spectrum|periodogram|power spectrum) (?:from|of) (?:irregularly|unevenly) spaced (?:time )?samples[.?!]?\z/i],
    "geographic_crs_plotting" => [/\A(?:draw|plot) (?:a )?(?:geographic )?map with (?:a |an )?(?:selectable|specified|custom) (?:coordinate reference system|crs)[.?!]?\z/i],
    "dynamic_time_warping" => [/\Aalign (?:two )?(?:audio waveforms|signals|sequences) (?:with|using) (?:dynamic[- ]time warping|dtw)[.?!]?\z/i],
    "signal_time_alignment" => [/\Aalign (?:two )?(?:audio waveforms|signals) (?:with|using) (?:dynamic[- ]time warping|dtw)[.?!]?\z/i],
    "pandas_comparison" => [/\A(?:what is )?(?:a )?Julia alternative to pandas for tabular data manipulation[.?!]?\z/i],
    "decode_http_json_response" => [/\A(?:(?:retrieve|fetch|get) (?:a )?json response over http and (?:decode|parse) it|(?:decode|parse) (?:an )?http response (?:body )?as json)[.?!]?\z/i],
    "arrow_mapped_columns" => [/\barrow\b/i, /\bcolumns?\b/i, /\b(?:mmap\w*|memory[- ]map\w*|without loading (?:the )?(?:complete|entire|whole) file)\b/i,
                               /\A(?!.*\b(?:encrypt\w*|writ\w*|mutat\w*|guarantee\w*)\b)/i],
    "measurement_arithmetic" => [/\b(?:propagat\w*)\b/i, /\b(?:uncertaint\w*|error bars?)\b/i,
                                  /\b(?:arithmetic|mathematical operations)\b/i,
                                  /\A(?!.*\b(?:without|guarantee\w*|compar\w*)\b)/i],
    "audio_sample_rate" => [/\b(?:audio|waveform)\b/i, /\bresampl\w*\b/i, /\bsampl(?:e|ing)[- ]?rates?\b/i,
                            /\A(?!.*\b(?:without|guarantee\w*|exact\w*|pitch|multichannel)\b)/i],
    "kernel_density_estimate" => [/\bkernel\b/i, /\bdensity\b/i, /\b(?:estimat\w*|kde)\b/i,
                                  /\A(?!.*\b(?:without|guarantee\w*|exact\w*|stream\w*)\b)/i],
    "arrow_columnar_exchange" => [/\b(?:arrow|pyarrow)\b/i, /\b(?:ipc|columnar|interchange|pyarrow)\b/i,
                                  /\A(?!.*\b(?:encrypt\w*|password|without|unsupported)\b)/i],
    "welch_power_density" => [/\b(?:welch|overlapping windows)\b/i, /\bpower (?:spectr\w*|density)\b/i,
                              /\A(?!.*\b(?:unknown|missing|recover\w*|without|gpu|exact\w*|guarantee\w*)\b)/i],
    "read_nifti_volume" => [/\b(?:nifti|nii\.gz)\b/i, /\b(?:read|load|open|memory.map|mmap)\b/i,
                            /\A(?!.*\b(?:corrupt\w*|restor\w*|metadata|without|encrypt\w*|guarantee\w*)\b)/i],
    "read_geotiff_raster" => [/\b(?:geotiff|(?:georeferenced|geospatial) (?:raster )?tiff)\b/i,
                              /\b(?:read|open|load)\b/i, /\A(?!.*\b(?:without|missing|recover\w*|exact\w*)\b)/i],
    "symbolic_derivative_simplification" => [/\bsymbolic\b/i, /\bderivative\w*\b/i, /\b(?:simplif\w*|expand\w*)\b/i,
                                             /\A(?!.*\b(?:prov\w*|arbitrary|equivalen\w*|guarantee\w*)\b)/i],
    "correlated_uncertainty_propagation" => [/\b(?:uncertaint\w*|error bars?)\b/i,
                                             /\b(?:correlat\w*|shared inputs?|by itself)\b/i,
                                             /\A(?!.*\b(?:infer\w*|hidden|without|independent|guarantee\w*)\b)/i],
    "weighted_shortest_paths" => [/\b(?:shortest (?:paths?|routes?)|graph distances?)\b/i, /\b(?:weights?|weighted)\b/i,
                                  /\A(?!.*\b(?:negative|without|time[- ]dependent|guarantee\w*)\b)/i],
    "bibtex_exchange" => [/\bbibtex\b/i, /\b(?:read|parse|load|import)\b/i,
                          /\A(?!.*\b(?:without|export|unchanged|byte[- ]for[- ]byte|encrypt\w*|verif\w*|guarantee\w*)\b)/i],
    "matrix_free_eigenvalues" => [/\b(?:eigenvalues?|eigensolvers?)\b/i,
                                  /\b(?:matrix[- ]free|sparse matrix|callable|linear operator)\b/i,
                                  /\A(?!.*\b(?:guarantee\w*|exact\w*|one operator evaluation)\b)/i],
    "netcdf_aggregation" => [/\bnetcdf\b/i, /\b(?:append\w*|aggregat\w*|concat\w*|combin\w*|multi[- ]?file)\b/i],
    "monotone_interpolation" => [/\binterpolat\w*\b/i, /\b(?:extrema|overshoot\w*|monoton\w*|shape[- ]preserv\w*|pchip)\b/i],
    "kd_neighbors" => [/\bk[- ]?d[- ]?tree\b/i, /\b(?:neighbors?|closest|knn)\b/i],
    "frequency_weights" => [/\b(?:regression|linear model|glm)\b/i, /\b(?:frequency weights?|fweights|FrequencyWeights)\b/i],
    "gzip_stream" => [/\bgzip\b/i, /\b(?:stream\w*|iobuffer)\b/i, /\b(?:compress\w*|binary|bytes?|io)\b/i],
    "keyed_priority" => [/\bpriority queue\b/i, /\b(?:chang\w*|updat\w*|replac\w*|mutable|decrease)\b/i, /\b(?:keys?|existing|present)\b/i],
    "unit_conversion" => [/\b(?:convert\w*|rescal\w*|express)\b/i, /\b(?:units?|dimension\w*)\b/i, /\b(?:compatib\w*|quantit\w*|velocity|physical)\b/i],
    "outward_rounding" => [/\b(?:enclos\w*|intervals?)\b/i, /\bround\w*\b/i, /\b(?:outward|endpoints?|bounds?)\b/i],
    "response_stream" => [/\bhttp\b/i, /\b(?:response|body)\b/i, /\b(?:file|disk|writable io)\b/i, /\b(?:chunk\w*|stream\w*)\b/i],
    "numpy_array_sharing" => [/\bjulia\b/i, /\b(?:python|numpy)\b/i, /\barrays?\b/i, /\b(?:without (?:a )?cop\w*|zero[- ]copy|same data)\b/i],
    "minimum_assignment" => [/\b(?:workers?|jobs?|tasks?)\b/i, /\b(?:assign\w*|pair\w*|match\w*)\b/i, /\b(?:costs?|weights?)\b/i,
                             /\b(?:minimum|minimi[sz]\w*|as small as possible)\b/i, /\b(?:one[- ]to[- ]one|one \w+ per \w+)\b/i],
    "vector_pdf" => [/\bvector pdf\b/i, /\b(?:export\w*|sav\w*|writ\w*)\b/i, /\b(?:chart|plot|figure|graphic)\b/i,
                     /\A(?!.*\b(?:headless|display server|interactive|animation)\b)/i],
    "automatic_cli_help" => [/\b(?:cli|command[- ]line)\b/i, /\bpars\w*\b/i, /\b(?:flags?|options?)\b/i,
                             /\b(?:help|usage)\b/i, /\b(?:automat\w*|generat\w*)\b/i,
                             /\A(?!.*\b(?:no|without|dependencies|dependency|completion|interactive|plugins?|config)\b)/i],
    "improper_quadrature" => [/\b(?:quadrature|integral\w*|integrat\w*)\b/i, /\b(?:infinite|improper)\b/i,
                              /\b(?:estimat\w*|report\w*|return\w*)\b/i, /\berror\b/i,
                              /\A(?!.*\b(?:gpu|certif\w*|rigorous|bounds?|multidimensional|symbolic|without)\b)/i],
    "sparse_jacobian_coloring" => [/\bspars(?:e|ity)\b/i, /\bjacobians?\b/i, /\bcolor(?:s|ing)\b/i,
                                   /\A(?!.*\b(?:without|guarantee\w*|exactly|gpu|distributed|hessian)\b)/i],
    "optimizer_checkpoint" => [/\b(?:checkpoint\w*|persist\w*|sav\w*)\b/i, /\bmodel\b/i, /\boptimi[sz]er state\b/i,
                               /\b(?:resum\w*|restart\w*)\b/i,
                               /\A(?!.*\b(?:without|deterministic|guarantee\w*|onnx|pytorch|gpu|distributed)\b)/i],
    "stata_import" => [/\b(?:read|import|load|open)\b/i, /(?:\bstata\b|\.dta\b)/i,
                       /\A(?!.*\b(?:without|preserv\w*|encrypt\w*|password|stream\w*|writ\w*|export\w*|chunk\w*)\b)/i],
    "streaming_mean_variance" => [/\b(?:mean|average)\b/i, /\bvariance\b/i,
                                  /\b(?:stream\w*|incremental\w*|online|one (?:\w+ )?at a time|single[- ]pass|constant memory|running|incoming|arriv\w*)\b/i,
                                  /\A(?!.*\b(?:sliding|rolling|window\w*|decay\w*|weight\w*|median|quantile\w*|covariance|gpu|distribut\w*|merge\w*|remov\w*|delet\w*|subtract\w*|exact\w*|guarantee\w*|reset\w*|persist\w*|checkpoint\w*|missing|nan)\b)/i],
    "strongly_connected_groups" => [/\b(?:directed|digraph)\b/i,
                                    /\b(?:strongly connected|mutually reachable|reach one another in both directions)\b/i,
                                    /\A(?!.*\b(?:weakly|sort\w*|order\w*|guarantee\w*)\b)/i],
    "incoming_link_pagerank" => [/\b(?:page[ -]?rank|incoming links?)\b/i,
                                 /\b(?:directed|centrality|damping|importance|incoming)\b/i,
                                 /\A(?!.*\b(?:weight\w*|gpu|approximat\w*|guarantee\w*|error bounds?)\b)/i],
    "weighted_directed_shortest_path" => [/\b(?:dijkstra|shortest paths?)\b/i, /\b(?:directed|digraph)\b/i,
                                           /\b(?:edge weights?|edge costs?|weights? matrix)\b/i,
                                           /\A(?!.*\b(?:negative|time[- ]dependent|turn restrictions?|gpu)\b)/i],
    "pivot_measurements_wide" => [/\b(?:pivot|unstack|one column per measurement)\b/i,
                                 /\b(?:long|wider?|measurements?)\b/i,
                                 /\A(?!.*\b(?:without allocat\w*|zero[- ]allocat\w*|preserv\w* .*duplicates?|duplicate cells)\b)/i],
    "csv_row_iteration" => [/(?:\bcsv\b|\bdelimited\b)/i, /\b(?:rows?|records?)\b/i,
                            /\b(?:iterat\w*|read\w*|typed)\b/i,
                            /\A(?!.*\b(?:bounded[- ]memory|constant[- ]memory|incremental|stream\w*|reusebuffer|without (?:scann?\w*|index\w*))\b)/i],
    "css_select_html" => [/\bcss selectors?\b/i, /\b(?:html|document|gumbo)\b/i,
                          /\A(?!.*\b(?:browser|javascript|render\w*|dynamic|live dom)\b)/i],
    "netcdf_cf_calendar" => [/\bnetcdf\b/i, /\bcalendar\b/i, /\b(?:time|date|cf|360[- ]day|no[- ]leap)\b/i,
                             /\A(?!.*\b(?:timezone|time zone|leap seconds?|(?:to|into) (?:the )?gregorian|guarantee\w*)\b)/i],
    "reuse_fft_plan" => [/\b(?:fft\w*|fourier|transform)\b/i, /\bplans?\b/i,
                         /\b(?:reus\w*|same|precomputed)\b/i, /\b(?:matching|same)\b/i,
                         /\b(?:size|shape|dimensions?|types?)\b/i,
                         /\A(?!.*\b(?:arbitrar\w*|guarantee\w*|unchanged|without replanning)\b)/i],
    "mirror_image_boundary" => [/\b(?:image|pixels?)\b/i, /\b(?:mirror\w*|reflect\w*|symmetric)\b/i,
                                /\b(?:pad\w*|boundary|borders?|edge)\b/i,
                                /\A(?!.*\b(?:wrapp?\w*|circular|periodic)\b)(?!.*\breflect\w*\b.*(?<!without )\b(?:duplicat\w*|repeat\w*)\b)/i],
    "integer_linear_model_variables" => [/\b(?:integer|whole numbers?)\b/i, /\bvariables?\b/i,
                                          /\b(?:linear|jump|mixed integer|optimi[sz]\w*)\b/i,
                                          /\A(?!.*\b(?:guarantee\w*|regardless|mathematically exact)\b)/i],
    "symbolic_subexpression_replacement" => [/\bsymbolic\b/i, /\b(?:replac\w*|substitut\w*)\b/i,
                                           /\b(?:variables?|subexpressions?|expressions?)\b/i,
                                           /\A(?!.*\b(?:capture[- ]avoiding|lambda|binders?)\b)/i],
    "stop_ode_at_crossing" => [/\b(?:stop|terminat\w*|halt)\b/i, /\b(?:ode|integration|differential equations?)\b/i,
                               /\b(?:threshold|cross\w*|continuous callback)\b/i,
                               /\A(?!.*\b(?:certif\w*|exact|without root|no root)\b)/i],
    "read_wav_pcm_frames" => [/\b(?:wav|wave file)\b/i, /\b(?:read|extract|load)\b/i,
                              /\b(?:samples?|pcm|frames?)\b/i,
                              /\A(?!.*\b(?:mp3|transcod\w*|compressed)\b)/i],
    "stem_spanish_words" => [/\bspanish\b/i, /\bstem\w*\b/i,
                             /\A(?!.*\b(?:lemmas?|lemmati\w*|morpholog\w*|tokeniz\w*|guarantee\w*)\b)/i],
    "convert_affine_temperature" => [/\b(?:convert\w*|conversion)\b/i,
                                    /\b(?:fahrenheit\b.*\bcelsius|celsius\b.*\bfahrenheit|affine\b.*\btemperature)\b/i],
    "join_tables_with_duplicate_keys" => [/\b(?:join\w*|innerjoin)\b/i,
                                          /\b(?:duplicat\w*|more than once|all combinations)\b/i,
                                          /\b(?:tables?|rows?|dataframes?|keys?)\b/i,
                                          /\A(?!.*\b(?:first|silent\w*|deduplicat\w*|one match)\b)/i],
    "resolve_repeated_dst_hour" => [/\b(?:daylight sav\w*|zoneddatetime|time\s?zone)\b/i,
                                    /\b(?:repeat\w*|ambigu\w*|fall[- ]back|second occurrence)\b/i,
                                    /\A(?!.*\b(?:nonexistent|spring[- ]forward)\b)/i],
    "pairwise_matrix_column_distance" => [/\bdistances?\b/i, /\bcolumns?\b/i, /\b(?:pairwise|every pair)\b/i,
                                          /\A(?!.*\b(?:different numbers? of rows|without padding|gpu)\b)/i],
    "query_nearest_points" => [/\b(?:k[- ]?d[- ]?tree|coordinate dataset)\b/i, /\bnearest (?:points?|neighbors?)\b/i,
                               /\b(?:ind(?:ices|exes)|distances?|column points?)\b/i,
                               /\A(?!.*\b(?:guarantee\w*|arbitrary|user[- ]defined)\b)/i],
    "mutable_fixed_length_vector" => [/\b(?:vector|mvector)\b/i, /\b(?:fixed[- ](?:size|length)|length encoded|type[- ]level length)\b/i,
                                      /\b(?:mutable|updat\w*|change|in place)\b/i,
                                      /\A(?!.*\b(?:resiz\w*|dynamic\w*)\b)/i],
    "export_static_plot_svg" => [/\b(?:svg|scalable vector graphics)\b/i, /\b(?:sav\w*|export\w*)\b/i, /\b(?:plot|figure|cairomakie)\b/i,
                                 /\A(?!.*\b(?:guarantee\w*|every object|interactive|animation)\b)/i],
    "distinguish_no_tangent_zero_tangent" => [/\b(?:zero derivative|zerotangent)\b/i,
                                            /\b(?:no tangent space|notangent|discrete index)\b/i,
                                            /\A(?!.*\b(?:interchangeably|first[- ]class numeric)\b)/i],
    "summarize_grouped_table" => [/\b(?:groups?|grouped|groupby)\b/i,
                                  /\b(?:summary|summari[sz]\w*|mean|average|combine)\b/i,
                                  /\b(?:tables?|rows?|data\s?frames?)\b/i, /\A(?!.*\btransform\b)/i],
    "parse_json_typed_struct" => [/\bjson\b/i, /\b(?:struct|typed fields?|concrete Julia type)\b/i,
                                  /\b(?:read|pars\w*|deseriali[sz]\w*)\b/i,
                                  /\A(?!.*\b(?:by default|automatically)\b)/i],
    # The reviewed examples cover complete basic read tasks. Extra clauses need their own evidence.
    "decode_png_pixels" => [/\A(?:how\ (?:to|do\ I)\ )?(?:
      (?:read|load|open|decode)\ (?:a\ )?PNG(?:\ (?:file|image|picture))?\x20
        (?:pixels?(?:\ values)?|as\ an\ image\ matrix|and\ (?:get|return)\ (?:the\ decoded\ pixel\ values|a\ matrix\ of\ pixels)) |
      (?:read|load|decode)\ pixels\ from\ (?:a\ )?PNG(?:\ (?:file|image|picture))?(?:\ (?:in|with)\ Julia)? |
      decode\ (?:a\ )?PNG(?:\ (?:file|image|picture))?\ into\ (?:a\ )?pixel\ array(?:\ in\ Julia)? |
      convert\ (?:a\ )?PNG\ on\ disk\ into\ pixels |
      which\ Julia\ package\ reads\ PNG\ images?\ into\ (?:a\ )?matrix |
      opening\ (?:a\ )?PNG(?:\ (?:file|image|picture))?\ and\ reading\ its\ pixels |
      PNG\ decoder\ for\ (?:reading|loading)\ images\ from\ disk |
      use\ (?:the\ )?PNGFiles\ backend\ directly\ to\ (?:read|load|open)\ (?:a\ )?PNG\ from\ a\ filename
    )[.?!]?\z/ix],
    "load_png_with_registered_backend" => [/\A(?:how\ (?:to|do\ I)\ )?(?:
      (?:read|load|open)\ (?:a\ )?PNG(?:\ (?:file|image|picture))?(?:\ in\ Julia)?\x20
        (?:through|via|using)\ (?:FileIO\ with\ ImageIO\ installed|a\ file[- ]format\ registry\ and\ installed\ decoder)
    )[.?!]?\z/ix],
    "inspect_method_invalidations" => [/\binvalidat\w*\b/i, /\b(?:methods?|snoopcompile|loading a Julia package)\b/i,
                                       /\A(?!.*\b(?:allocations?|execution time|profil\w*)\b)/i],
    "solve_spd_with_conjugate_gradient" => [/\bpositive[- ]definite\b/i, /\b(?:iterativ\w*|conjugate gradients?)\b/i,
                                            /\b(?:solv\w*|systems?)\b/i, /\A(?!.*\b(?:guarantee\w*|nonsymmetric|indefinite)\b)/i],
    "repeat_random_stream_for_tests" => [/\b(?:random\w*|stablerngs?)\b/i, /\b(?:tests?|fixtures?)\b/i,
                                         /\b(?:across versions|future Julia releases|explicit seed|seeded)\b/i,
                                         /\A(?!.*\b(?:without (?:providing )?a seed|default generator)\b)/i],
    "draw_terminal_line_plot" => [/\b(?:terminal|command.line|ascii)\b/i, /\b(?:line (?:plot|chart)|lineplot)\b/i,
                                   /\A(?!.*\b(?:webgl|dashboard|browser)\b)/i],
    "memory_map_nifti" => [/\A(?:memory[- ]map|mmap) (?:a )?(?:brain scan in \.nii format|(?:uncompressed )?NIfTI (?:file|image))[.?!]?\z/i],
    "cancel_repeated_measurement" => [/\A(?:show )?uncertainty cancellation when the same measured variable appears twice[.?!]?\z/i],
    "parse_bibtex_buffer" => [/\A(?:convert a BibTeX text buffer into structured bibliography records|parse a BibTeX text buffer)[.?!]?\z/i],
    "median_substitution" => [/\A(?:substitute|replace|impute|fill) missing values (?:with|using) (?:the )?median[.?!]?\z/i],
    "rolling_median" => [/\A(?:calculate|compute|find) (?:a |the )?(?:rolling|moving|sliding[- ]window) median[.?!]?\z/i],
    "iterate_disk_backed_chunks" => [/\Aiterate (?:the )?chunks of (?:a )?disk[- ]backed arrays?(?: without loading the complete dataset)?[.?!]?\z/i],
    "draw_force_directed_graph" => [/\Adraw (?:the )?graph edges with a force[- ]directed layout[.?!]?\z/i],
    "matrix_duplication" => [/\A(?:compute|construct) (?:a |the )?matrix (?:vectorization and duplication operators|duplication operator)[.?!]?\z/i],
    "triangular_mesh_contours" => [/\A(?:compute|draw|plot) (?:the )?contour lines from (?:scalar )?values at (?:the )?nodes of an? (?:unstructured )?triangular mesh[.?!]?\z/i],
    "system_mpi_library" => [/\A(?:configure (?:the )?Julia MPI package to use (?:the )?system[- ]installed MPI library|select (?:a |the )?system MPI library in Julia)[.?!]?\z/i],
    "reuse_lapack_qr_workspace" => [/\A(?:reuse (?:a )?workspace when repeatedly doing LAPACK QR factorization|reuse (?:a )?LAPACK QR workspace)[.?!]?\z/i],
    "pluto_widget_initial_value" => [/\A(?:add a custom input widget to (?:a )?Pluto notebook (?:with Julia )?showing its initial value|set (?:the )?initial value of a custom Pluto widget)[.?!]?\z/i],
    "weighted_histogram_edges" => [/\A(?:make|build|fit|compute|create) (?:a )?(?:weighted (?:1D |one[- ]dimensional )?histogram with (?:user[- ]specified|explicit|custom|nonuniform) (?:bin )?edges|(?:a )?(?:1D )?histogram with (?:per[- ]observation|observation|sample) weights and (?:user[- ]specified|explicit|custom|nonuniform) (?:bin )?edges)[.?!]?\z/i],
    "json_lines_table" => [/\A(?:read one JSON object per line and expose the records as a Julia table|(?:read|parse|load) (?:a )?(?:JSON[ -]Lines|NDJSON)(?: file)? (?:as|into|through) (?:a )?(?:Julia tables?|Tables\.jl(?: rows?| tables?)?))[.?!]?\z/i],
    "host_cpu_features" => [/\A(?:(?:inspect|check|query|detect) (?:the )?(?:host )?CPU SIMD (?:instruction support|features?) at (?:run time|runtime)|(?:check|query|detect) (?:the )?(?:host (?:CPU )?)?(?:CPU )?SIMD features (?:on (?:this|the) (?:host|machine)|at (?:run time|runtime)))[.?!]?\z/i],
    "smith_integer_transformations" => [/\A(?:compute|calculate|find) (?:the )?Smith normal form (?:of|for) (?:an? )?integer matrix with (?:(?:both )?(?:left and right |unimodular )?(?:integer )?transformation matrices|both unimodular transforms)[.?!]?\z/i],
    "join_distinct_paired_keys" => [/\b(?:inner[ -]?join|equijoin)\b/i, /\b(?:two|multiple|several|pairs of)\b/i,
                                    /\b(?:keys?|columns?)\b/i, /\b(?:different|differ|distinct|unequal)\b/i],
    "split_posterior_diagnostics" => [/\bsplit\b/i, /\b(?:r[ -]?hat|r̂|ess_rhat)\b/i,
                                      /\b(?:effective sample size|ess|ess_rhat)\b/i],
    "read_backed_coordinate_subset" => [/\b(?:raster|georeferenced)\b/i, /\b(?:subset|window|slice)\b/i,
                                        /\b(?:longitude|latitude|coordinate intervals?)\b/i,
                                        /\b(?:lazy|backed|without loading)\b/i],
    "write_named_compressed_text" => [/\b(?:write|save|store|add)\b/i, /\bzip\b/i, /\b(?:entry|member)\b/i,
                                     /\b(?:chosen|named|name|filename)\b/i, /\b(?:text|utf-8|string)\b/i,
                                     /\b(?:compress\w*|deflate)\b/i],
    "rolling_sum_views" => [/\b(?:sums?|rollsum)\b/i, /\b(?:rolling|sliding|overlapping|moving)\b/i,
                            /\b(?:views?|without allocating each slice|without copying (?:each|the) (?:slice|window))\b/i],
    "log_heatmap_colorbar" => [/\bheatmap\b/i, /\b(?:log(?:arithmic|10)?|colorscale)\b/i, /\bcolor\s*bar\b/i],
    "time_limited_objective" => [/\b(?:time[- ]limit|timeout)\b/i, /\b(?:incumbent|primal|best feasible)\b/i, /\b(?:objective|bound)\b/i, /\bbound\b/i],
    "manual_cross_references" => [/\b(?:manual|docs|documentation|documenter)\b/i, /\bdocstrings?\b/i, /(?:\blinks?\b|\bcross[- ]reference\w*\b|@ref\b)/i],
    "bayesian_inference_frameworks" => [
      /\A(?:bayesian inference(?: (?:with|in) julia)?|bayesian probabilistic programming(?: in julia)?|(?:fit|infer|estimate) (?:a |the )?bayesian posterior(?: in julia)?)[.?!]?\z/i
    ],
    "reversible_conditioning" => [/\b(?:probabilistic|DynamicPPL|Turing)\b/i, /\b(?:condition\w*|fix)\b/i, /\b(?:undo|decondition|unfix|reverse|remove)\b/i],
    "buffer_local_gzip_csv" => [/\b(?:gzip\w*|gz)\b/i, /\bcsv\b/i, /\b(?:comment\w*)\b/i, /\b(?:memory|buffer_in_memory)\b/i,
                                /\A(?!.*\b(?:url|https?|stream\w*)\b)/i],
    "named_tuple_columns" => [/\b(?:table\w*|columntable)\b/i, /\b(?:named\s*tuple|named columns?)\b/i, /\bcolumns?\b/i],
    "stable_random_stream" => [/\b(?:rng|random\w*)\b/i, /\b(?:deterministic|stable|reproducible|repeat\w*)\b/i, /\b(?:julia releases?|versions?)\b/i,
                                /\A(?!.*\b(?:default|unseeded|cryptograph\w*)\b)/i],
    "adjacency_isolated_vertices" => [/\b(?:adjacency|adjmx)\b/i, /\b(?:matrix|matrices)\b/i, /\b(?:isolated|zero[- ]degree)\b/i,
                                       /\A(?!.*\b(?:directed|asymmetric|rectangular|nonsymmetric)\b)/i],
    "netcdf_fill_lazy_variable" => [/\b(?:netcdf|ncdatasets)\b/i, /\b(?:fill\s*value|_FillValue)\b/i, /\b(?:lazy|lazily|subset|slice)\b/i],
    "inverse_longitude_first" => [/\b(?:invert|inverse|reverse)\b/i, /\b(?:crs|coordinate reference system|transformation)\b/i,
                                   /\b(?:longitude[- ](?:always )?first|always_xy)\b/i],
    "throttle_observable_updates" => [/\b(?:throttl\w*|rate[- ]limit\w*)\b/i, /\b(?:observable\w*|reactive signals?)\b/i,
                                       /\A(?!.*\b(?:every event|no drops?|debounc\w*)\b)/i],
    "pairwise_transpositions" => [/\b(?:pairwise|all pairs?)\b/i, /\b(?:edit distances?|DamerauLevenshtein|OptimalStringAlignment)\b/i,
                                    /\b(?:transposition\w*|DamerauLevenshtein|OptimalStringAlignment)\b/i],
    "named_matrix_indices" => [/\b(?:matrix|array)\b/i, /\brows?\b/i, /\bcolumns?\b/i,
                               /\b(?:names?|labels?|named indices)\b/i, /\b(?:select|index|look up|access)\b/i],
    "ordered_weighted_sample" => [/\bweight\w*\b/i, /\bsampl\w*\b/i,
                                  /\bwithout (?:replacement|repeat\w*)\b/i, /\b(?:original order|ordered)\b/i],
    "reusable_gradient_config" => [/\bgradient\b/i, /\bconfig\w*\b/i,
                                   /\b(?:reus\w*|repeat\w*)\b/i, /\b(?:automatic differentiation|forwarddiff)\b/i],
    "load_table_in_memory" => [/\bsqlite\b/i, /\bin[- ]memory\b/i, /\btables?\b/i, /\b(?:load|import)\b/i],
    "operate_double_ended_queue" => [/\b(?:double[- ]ended queue|deque)\b/i, /\b(?:front|head)\b/i, /\b(?:back|tail)\b/i],
    "compose_invert_affine" => [/\baffine\b/i, /\b(?:combin\w*|compos\w*)\b/i, /\b(?:invert\w*|inverse)\b/i,
                                /\A(?!.*\b(?:singular|noninvertible|non-invertible)\b)/i],
    "rotate_explicit_image_axes" => [/\b(?:rotat\w*|imrotate)\b/i, /\bimages?\b/i, /\bradians\b/i, /\b(?:axes|indices)\b/i],
    "independent_logger_filters" => [/\blog\w*\b/i, /\b(?:two|multiple|tee)\b/i, /\b(?:filter\w*|filtering)\b/i,
                                     /\b(?:own|independent\w*|separate\w*|each)\b/i],
    "rename_serialized_fields" => [/\bjson\b/i, /\bstruct\w*\b/i, /\bfields?\b/i, /\b(?:renam\w*|different property name)\b/i],
    "struct_array_components" => [/\b(?:struct\w*|records?)\b/i, /\bfields?\b/i,
                                   /\b(?:separate|component|column) arrays?\b/i, /\b(?:convert\w*|construct\w*)\b/i],
    "group_consecutive_keys" => [/\bgroup\w*\b/i, /\bconsecutive\b/i, /\bkeys?\b/i,
                                 /\b(?:runs?|disconnected|separate)\b/i, /\A(?!.*\bsort\w*\b)/i],
    "skip_aligned_missing" => [/\b(?:skip|omit|drop)\b/i, /\bmissing\b/i, /\b(?:positions?|indices|aligned)\b/i,
                               /\b(?:two|both|either|multiple)\b/i, /\b(?:vectors?|arrays?|iterables?)\b/i]
  }.freeze
  WORKFLOW_TASKS = %w[join_distinct_paired_keys split_posterior_diagnostics read_backed_coordinate_subset
                      write_named_compressed_text rolling_sum_views log_heatmap_colorbar
                      time_limited_objective manual_cross_references reversible_conditioning buffer_local_gzip_csv
                      named_tuple_columns stable_random_stream adjacency_isolated_vertices netcdf_fill_lazy_variable
                      inverse_longitude_first throttle_observable_updates pairwise_transpositions
                      named_matrix_indices ordered_weighted_sample reusable_gradient_config load_table_in_memory
                      operate_double_ended_queue compose_invert_affine rotate_explicit_image_axes independent_logger_filters
                      rename_serialized_fields struct_array_components group_consecutive_keys skip_aligned_missing].freeze
  UNSUPPORTED_WORKFLOW = /\b(?:guarantee\w*|gpu|distributed|arbitrary|zero allocations?|allocation[- ]free|without (?:any )?allocat(?:ing|ions?) (?!each slice)|without (?:an? |the )?(?:output|result)|password|encrypt\w*|zip64)\b/i
  COORDINATE_FIELDS = %w[uuid registry tree blob kind path first_line last_line].freeze
  REVIEWED_TASK_IDS = %w[1377y 1377z 1377za 1377zb 1377zc 1377zd 1377ze 1377zf 1377zh 1377zi 1377zj 1377zl 1377zo 1377zv 1377zzd 1377zzk 1377zzm 1377zzn 1377zzo 1377zzp 1377zzq 1377zzr 1377zzs 1377zzt].flat_map { |lane| Rails.root.join("docs/evidence", lane, "task-passages.jsonl").readlines }
    .concat(Rails.root.join("docs/evidence/1377zzw/workflow-passages.jsonl").readlines)
    .concat(Rails.root.join("docs/evidence/owner-bayesian-inference/task-passages.jsonl").readlines)
    .each_with_object(Hash.new { |hash, task| hash[task] = [] }) do |line, by_task|
      row = JSON.parse(line)
      next unless row.key?("task")

      coordinate = row.values_at(*COORDINATE_FIELDS)
      coordinate.concat(row.values_at("start_byte", "end_byte")) if row.key?("start_byte")
      id = Digest::SHA256.hexdigest(coordinate.to_json)
      [row.fetch("task"), *row.fetch("additional_tasks", [])].each { |task| by_task[task] << id }
    end.freeze
  # Query wording varies from release documentation. Keep these expansions small and auditable.
  TASK_QUERIES = {
    /\A(?=.*\b(?:ambiguous|repeated)\b)(?=.*\b(?:local time|local timestamp|daylight saving)\b)(?=.*\b(?:second occurrence|fall back|dst)\b)/ =>
      "ambiguoustimeerror & (fall <-> back | ambiguous | occurrence)",
    /\A(?=.*\bgroup\w*\b)(?=.*\b(?:columns?|keys?)\b)(?=.*\bmissing\b)(?=.*\b(?:skip|omit|exclud|drop)\w*\b)/ =>
      ["skipmissing & missing & (group:* | column)", %w[dataframes]],
    /\A(?=.*\bconnected\b)(?=.*\b(?:pixels?|image|components?)\b)(?=.*\b(?:diagonal\w*|corner[- ]touch\w*|eight[- ]neighbor\w*|c8)\b)/ =>
      "(label_components | strel_box) & (c8 | box)",
    /\A(?=.*\b(?:infeasib\w*|inconsistent)\b)(?=.*\bconflict\w*\b)(?=.*\bconstraints?\b)/ =>
      "compute_conflict & (infeasib:* | conflict) & constraint",
    /\A(?=.*\b(?:return code|retcode|success symbol)\b)(?=.*\b(?:succeed\w*|success\w*)\b)(?=.*\b(?:solver|solution|integrator)\b)/ =>
      ["successful_retcode & (success | terminated)", %w[scimlbase]],
    /\A(?=.*\bpullbacks?\b)(?=.*\b(?:derivatives?|tangents?)\b)(?=.*\b(?:discrete|non[- ]?differentiable)\b)(?!.*\b(?:any|every|all) (?:functions?|arguments?)\b)/ =>
      ["notangent & (primal | zerotangent)", %w[chainrulescore]],
    /\A(?=.*\bmultipart\b)(?=.*\b(?:post|upload)\b)(?=.*\b(?:file|stream)\b)(?=.*\b(?:media type|content[ -]?type)\b)/ =>
      ["multipart & (contenttype | (content <-> type)) & (file:* | io | iobuffer)", %w[http]],
    /\A(?=.*\b(?:hamiltonian monte carlo|hmc)\b)(?=.*\bchains?\b)(?=.*\bthreads?\b)/ =>
      "hmc & (mcmcthreads | thread:*) & (sample | chain)",
    /\A(?=.*\b(?:celsius|fahrenheit)\b)(?=.*\bkelvin\b)(?=.*\b(?:absolut\w*|offsets?|temperature differences?)\b)/ =>
      "(kelvin | thermodynamic) & (celsius | fahrenheit | absolute) & (temperature | offset)",
    /\A(?=.*\b(?:raster|gdal)\b)(?=.*\b(?:georeferenc\w*|geotransform)\b)(?=.*\b(?:affine|coefficients?|transform)\b)/ =>
      "getgeotransform & (raster | dataset | georeferenc:* | affine)",
    /\A(?=.*\bderivative[- ]free\b)(?=.*\boptimi[sz]\w*\b)(?=.*\b(?:bounds?|ranges?)\b)(?=.*\b(?:each|different|individual|per[- ])\b)/ =>
      "bboptimize & searchrange & (numdimensions | dimension | range)",
    /(?=.*\b(?:reproject\w*|resampl\w*|sinusoidal)\b)(?=.*\b(?:crs|coordinate reference systems?)\b)/ =>
      "(reproject | resampl:* | sinusoidal) & (crs | coordinate <-> reference <-> system)",
    /(?=.*\b(?:imput\w*|missing values?|substitut\w*|non.numeric values?)\b)(?=.*\b(?:most frequent categor\w*|statistical mode|modal categor\w*)\b)/ =>
      "(imput:* | missing | substitut:*) & (mode | most <-> frequent) & (non <-> numeric | nonnumeric | categor:*)",
    /\bbit flags?\b.*\b(?:enum|enumeration)\b/ => "bit <-> flag & (enum | enumeration)",
    /\binteger (?:linear )?programming\b/ => "integer & (linear <-> programming | mixed <-> integer)",
    /\btoml\b.*\bconfig(?:uration)?\b/ => "toml & (config | configuration | option) & (read | parse)",
    /\b(?:ode|differential equation) solvers?\b.*\bevents?\b/ => "(ode | differential <-> equation) & (event | callback)",
    /\bcsv\b.*\b(?:streaming|stream)\b/ => "csv & (stream | streaming | row <-> iteration)",
    /\b(?:praat|textgrids?)\b/ => ["textgrid | textgrids | praat", %w[textgrids]],
    /(?=.*\bparquet\b)(?=.*\bcolumn(?:s)?\b)(?=.*\b(?:select(?:ed)?|specific|projection)\b)/ =>
      ["column & (select | specific | projection) & (load | read)", %w[parquet parquet2]],
    /(?=.*\barrow\b)(?=.*\bipc\b)/ =>
      ["ipc & (write | stream)", %w[arrow]],
    /\Aapache arrow\b.*\b(?:interchange|cross[- ]language)\b/ =>
      ["columnar & (arrow | interchange)", %w[arrow]],
    /\A(?:load|read|open)\b(?=.*\bnifti\b)(?=.*\b(?:volume|image|file)\b)(?!.*\b(?:without|convert|encrypt\w*|guarantee\w*)\b)/ =>
      ["niread | (nifti & (read | load))", %w[nifti]],
    /\A(?=.*\b(?:welch|overlapping windows)\b)(?=.*\b(?:power spectrum|power density|power spectral density)\b)(?!.*\b(?:without|gpu|exactly|guarantee\w*)\b)/ =>
      ["welch_pgram | (welch & (power | overlap | periodogram))", %w[dsp]],
    /\A(?:read|parse|load)\b(?=.*\bbibtex\b)(?=.*\b(?:file|references?|entries)\b)(?!.*\b(?:without|export|encrypt\w*)\b)/ =>
      ["bibtex & (read | parse | import | entries)", %w[bibliography bibparser]],
    /\A(?:find|compute|calculate)\b(?=.*\bdijkstra\b)(?=.*\bshortest paths?\b)(?!.*\b(?:negative|without|time[- ]dependent)\b)/ =>
      ["dijkstra_shortest_paths | (dijkstra & shortest <-> path)", %w[graphs simpleweightedgraphs]],
    /(?=.*\bfinite[- ]element\b)(?=.*\bpoisson\b)/ => "poisson & (mesh | triangulation | finite <-> element)",
    /(?=.*\bphylogenetic networks?\b)(?=.*\bhybrid\w*\b)/ => "phylogenetic & network & (hybrid | hybridization)",
    /(?=.*\bvideo\b)(?=.*\bframes?\b)(?=.*\b(?:encode|compressed|mp4)\b)/ =>
      "(video | mp4) & frame & (encode | write | compress)",
    /\bderivative[- ]free\b.*\boptimi[sz]/ => "optim & (derivative | differentiable)",
  }.freeze
  TASK_VERB = /\A(?:assemble|build|calculate|compute|convert|encode|estimate|extract|find|fit|group|integrate|interpolate|load|map|open|parse|plot|read|reshape|solve|write)\b/
  # Independent concepts combine across tasks. Each group matches documented vocabulary.
  TASK_CONCEPTS = {
    /\b(?:read\w*|open\w*|load\w*|input)\b/ => "(read | open | load | input | pars:*)",
    /\b(?:zero[- ]cop\w*|(?:no|without|avoid\w*) (?:\w+ ){0,2}(?:cop\w*|allocat\w*))\b/ =>
      "(zero <-> cop:* | extra <-> memory | (view & raw & bytes))",
    /\b(?:memory.map\w*|mmap\w*)\b/ => "(mmap:* | memory <-> map:*)",
    /\b(?:views? (?:over|into)|raw bytes)\b/ => "(view | raw <-> bytes)",
    /\b(?:forecasts?|predict\w*)\b/ => "(forecast | predict:*)",
    /\b(?:seasonal\w*|seasonality|sarima)\b/ => "(seasonal | sarima)",
    /\b(?:differencing|autoregress\w*|arima|sarima)\b/ => "(differenc:* | autoregress:* | arima | seasonal_order)",
    /\b(?:classes|classif\w*)\b/ => "(classifi:* | classif:* | classifier)",
    /\b(?:ensembles?|forests?)\b/ => "(ensemble | forest)",
    /\b(?:sample|sampl\w*|draw\w*)\b/ => "(sample | draw)",
    /\b(?:unequal|weights?|weighted|probabilit\w*)\b/ => "(weight | probability | weightsvector)",
    /\b(?:without replacement|no duplicates|prohibit duplicates|distinct draws)\b/ =>
      "(replacement | replace <-> false | withoutrep:*)",
    /\b(?:groups?|grouped|grouping|groupby)\b/ => "(group | groupby)",
    /\b(?:aggregate\w*|summari[sz]\w*|summaries)\b/ => "(aggregat:* | summar:* | combine)",
    /\b(?:derivatives?|differentiat\w*|jacobians?)\b/ => "(differenti:* | jacobian | deriv:*)",
    /(?=.*\b(?:derivatives?|differentiat\w*|jacobians?)\b)(?=.*\b(?:vectors?|jacobians?)\b)/ => "(vector | jacobian)",
    /\b(?:dual numbers?|automatic differentiation)\b/ => "(dual | automatic <-> differentiation)",
    /\b(?:column types?|typed columns?|types specified|explicit schema)\b/ => "(type | schema)",
    /\b(?:csv|delimit\w*)\b/ => "(csv | delimiter | delimited)",
    /\b(?:stiff)\b/ => "stiff",
    /\b(?:ode|odes|differential equations?)\b/ => "(ode | differential <-> equation)",
    /\b(?:root events?|callbacks?|zero crossings?)\b/ => "(root | callback | event)",
    /\b(?:adaptive|gauss.kronrod)\b/ => "(adaptive | gauss <-> kronrod | quadgk)",
    /\b(?:quadrature|integrat\w*)\b/ => "(quadrature | integration | quadgk)",
    /\b(?:custom table|tabular interface|table source)\b/ => "(table | tabular)",
    /\b(?:row\w* (?:iteration|access)|iterate rows|row interface)\b/ => "(row | rowaccess | rows)"
  }.freeze

  FILE_WRITER_FORMATS = {
    /\bparquet\b/ => "parquet",
    /\bnetcdf\b/ => "netcdf",
    /\bhdf5\b/ => "hdf5",
    /\b(?:apache arrow|arrow (?:ipc|files?|streams?|record batches?))\b/ => "arrow",
    /\b(?:xlsx|excel)\b/ => "xlsx",
    /\bzarr\b/ => "zarr",
    /\bcsv\b/ => "csv"
  }.freeze
  FILE_WRITE_INTENT = /\A(?:writ(?:e|es|ing)|export\w*|sav(?:e|es|ing)|serializ\w*)\b/

  def self.writer_search_format(normalized)
    return unless FILE_WRITE_INTENT.match?(normalized)

    formats = FILE_WRITER_FORMATS.filter_map { |pattern, name| name if pattern.match?(normalized) }
    formats.first if formats.one?
  end

  def self.task_concepts(normalized)
    TASK_CONCEPTS.filter_map { |pattern, expression| expression if pattern.match?(normalized) }
  end

  def self.task_query(normalized)
    TASK_QUERIES.find { |pattern, _| pattern.match?(normalized) }&.last
  end

  def self.task_terms(normalized)
    return [] unless normalized.include?(" ")

    text = normalized.sub(/\A(?:how (?:to|do i)|can i|show me how to)\s+/, "")
    text = text.sub(/\A\w+ /, "") if TASK_VERB.match?(text)
    text = text.gsub(/[‐‑‒–—]/, "-")
    lexemes = connection.select_value("SELECT to_tsvector('english', #{connection.quote(text)})::text")
    lexemes.scan(/'([a-z0-9_]+)':/).flatten
  end

  def self.unsupported_task?(query)
    return true if HISTOGRAM_RECOVERY.match?(query)
    if query.match?(/\b(?:throttl\w*|debounc\w*|rate[- ]limit\w*)\b/i) &&
       query.match?(/\b(?:no drops?|lossless|without dropping|deliver(?:ing)? every event)\b/i)
      return true
    end

    query.match?(/\b(?:guarantee\w*|universal\w*)\b/i) && query.match?(/\b(?:all|every|any)\b/i) &&
      ((query.match?(/\bgpu\b/i) && query.match?(/\b(?:zero|no|without)\b.{0,32}\b(?:memory|allocat\w*)\b/i)) ||
       (query.match?(/\b(?:identical|deterministic|reproducible)\b/i) &&
        query.match?(/\b(?:architectures?|platforms?|hardware|cpus?|operating systems?|random seeds?)\b/i)))
  end

  # Recognize a single Julia call with balanced delimiters and quoted literals.
  # The arguments are discarded. Definition lookup never infers their types.
  CALL = /\A
    (?<callee>[\p{L}_][\p{L}\p{N}_]*(?:\.[\p{L}_][\p{L}\p{N}_]*)*!?)\s*
    (?<parens>\(\g<body>\))
    (?<body>(?:[^()\[\]{}"'\x60\#]++|"(?:(?:\\.)|[^"\\])*+"|'(?:\\.|[^'\\])'|
      \g<parens>|\[\g<body>\]|\{\g<body>\})*){0}
    \z/x

  def self.call_callee(query)
    CALL.match(query)&.[](:callee)
  end

  def self.call_definitions(callee, packages:, version:, runtime:)
    if (qualified = QUALIFIED_SYMBOL.match(callee))
      owner, tail = qualified.captures
      leaf = tail.split(".").last
      namespace = callee.delete_suffix(".#{leaf}")
      packages = packages.where(name: owner)
    else
      leaf = callee
    end
    rows = release_scope(packages, version, runtime: runtime).where(kind: "declaration", symbol: [callee, leaf])
    if namespace
      rows = rows.where("locator->>'declaration_namespace' = ? OR (locator->>'declaration_namespace' IS NULL AND symbol = ?)",
                        namespace, namespace == owner ? leaf : callee)
    end
    rows.order(Arel.sql("CASE WHEN lower(locator->>'path') ~ '#{DEPRECATION_PATH}' THEN 1 ELSE 0 END"), :id)
  end

  def self.reviewed_task_ids(query)
    comparison = /\b(?:compar\w*|versus|vs)\b/i.match?(query)
    matched = REVIEWED_TASKS.filter_map do |task, concepts|
      next if comparison && task != "distinguish_no_tangent_zero_tangent"
      next if WORKFLOW_TASKS.include?(task) && UNSUPPORTED_WORKFLOW.match?(query)
      next unless concepts.all? { |pattern| pattern.match?(query) }

      [task, concepts.count { |pattern| !pattern.source.start_with?('\A(?!') }]
    end
    matched.sort_by.with_index { |(_, specificity), index| [-specificity, index] }
      .flat_map { |task, _| REVIEWED_TASK_IDS.fetch(task) }
  end

  def self.reviewed_task(query, version:, packages:, runtime: nil)
    ids = reviewed_task_ids(query)
    return [] if ids.empty?

    releases = release_scope(packages, version, runtime: runtime).in_order_of(:id, ids).limit(13)
      .select { |passage| !passage.locator.key?("composition") || passage.current_composition }
    return releases if releases.any? || version || runtime

    current_source_passages(packages).in_order_of(:id, ids).limit(13).to_a
  end

  def self.source_commit_match_sql(package, passage)
    readme_path = "coalesce(#{package}.catalog_metadata #>> '{readme,path}', " \
      "concat_ws('/', NULLIF(#{package}.catalog_metadata->>'subdir', ''), 'README.md'))"
    <<~SQL.squish
      #{passage}.locator->>'source_scope' = 'verified_publisher_commit'
      AND NOT #{package}.registered AND NOT #{package}.fixture_excluded AND #{package}.canonical_package_id IS NULL
      AND #{package}.catalog_metadata->'source_authority'->>'status' IS DISTINCT FROM 'unresolved'
      AND #{package}.repository_url = #{passage}.locator->>'repository'
      AND #{package}.catalog_metadata #>> '{forge,defaultBranchRef,target,oid}' = #{passage}.locator->>'commit'
      AND #{package}.catalog_metadata->'readme'->>'oid' = #{passage}.locator->>'readme_blob'
      AND #{package}.catalog_metadata->'readme'->>'source' =
        (#{passage}.locator->>'repository') ||
        CASE WHEN starts_with(#{passage}.locator->>'source', (#{passage}.locator->>'repository') || '/-/blob/')
             THEN '/-/blob/'
             WHEN starts_with(#{passage}.locator->>'repository', 'https://codeberg.org/')
             THEN '/src/commit/' ELSE '/blob/' END || (#{passage}.locator->>'commit') || '/' ||
        CASE WHEN #{passage}.locator->>'review_scope' = 'package_readme' THEN
          #{readme_path}
        ELSE 'README.md' END
      AND (#{passage}.locator->>'review_scope' IS DISTINCT FROM 'package_readme' OR (
        #{package}.name = #{passage}.locator->>'name'
        AND #{package}.catalog_metadata->'stdlib' IS NULL
        AND #{package}.catalog_metadata->'source_authority' IS NULL
        AND #{package}.catalog_metadata->'readme_source_conflict' IS NULL
        AND coalesce(#{package}.catalog_metadata->>'module_oid', #{passage}.locator->>'module_blob')
          IS NOT DISTINCT FROM #{passage}.locator->>'module_blob'
        AND coalesce(#{package}.catalog_metadata->>'project_blob',
                     #{package}.catalog_metadata #>> '{project_declarations,project_blob}', #{passage}.locator->>'project_blob')
          IS NOT DISTINCT FROM #{passage}.locator->>'project_blob'
        AND (length(#{passage}.locator->>'commit') = 40 OR (
          coalesce(#{package}.catalog_metadata->>'project_blob', #{package}.catalog_metadata #>> '{project_declarations,project_blob}')
            = #{passage}.locator->>'project_blob'
          AND coalesce(#{package}.catalog_metadata->>'module_oid', #{package}.catalog_metadata #>> '{project_declarations,module,blob}')
            = #{passage}.locator->>'module_blob'
          AND #{package}.catalog_metadata #>> '{project_declarations,tree}' = #{passage}.tree
          AND #{package}.catalog_metadata #>> '{project_declarations,revision}' = #{passage}.locator->>'commit'
        ))
        AND #{package}.catalog_metadata #>> '{forge,isPrivate}' = 'false'
        AND #{package}.catalog_metadata #>> '{forge,url}' = #{passage}.locator->>'repository'
        AND #{package}.catalog_metadata #>> '{readme,revision}' = #{passage}.locator->>'commit'
        AND #{passage}.locator->>'path' = concat_ws('/', NULLIF(#{package}.catalog_metadata->>'subdir', ''),
                                                  regexp_replace(#{readme_path}, '^.*/', ''))
        AND (NOT starts_with(#{passage}.locator->>'repository', 'https://codeberg.org/') OR (
          #{package}.catalog_metadata #>> '{readme,tree}' = #{passage}.tree
          AND #{package}.catalog_metadata #>> '{project_declarations,revision}' = #{passage}.locator->>'commit'
          AND #{package}.catalog_metadata #>> '{project_declarations,repository}' = #{passage}.locator->>'repository'
          AND #{package}.catalog_metadata #>> '{project_declarations,uuid}' = #{package}.uuid::text
          AND #{package}.catalog_metadata #>> '{project_declarations,name}' = #{package}.name
          AND #{package}.catalog_metadata #>> '{project_declarations,verification}' = 'verified_archive_pinned_blobs_at_live_publisher_head'
          AND #{package}.catalog_metadata #>> '{project_declarations,path}' IN ('Project.toml', 'JuliaProject.toml')
          AND #{package}.catalog_metadata #>> '{project_declarations,module,path}' = 'src/' || #{package}.name || '.jl'
          AND #{package}.catalog_metadata #>> '{project_declarations,module,blob}' = #{passage}.locator->>'module_blob'
          AND #{package}.catalog_metadata #>> '{project_declarations,project_blob}' = #{passage}.locator->>'project_blob'
        ))
      ))
    SQL
  end

  def self.current_source_passages(packages)
    joins("INNER JOIN packages ON packages.uuid = evidence_passages.package_uuid")
      .where(packages: { id: packages.reselect(:id) })
      .where(source_commit_match_sql("packages", "evidence_passages"))
  end

  def source_only?
    has_attribute?(:locator) && locator["source_scope"] == "verified_publisher_commit"
  end

  def self.publisher_readmes(packages)
    current_source_passages(packages).where("locator->>'review_scope' = 'package_readme'")
  end

  PUBLISHER_README_SEARCHABLE = "locator->>'searchable' = 'true'".freeze
  PUNCTUATED_EXCERPTS = "(strpos(excerpt, '@') > 0 OR strpos(excerpt, '!') > 0)".freeze

  scope :attributable, -> {
    where(<<~SQL.squish)
      NOT EXISTS (
        SELECT 1 FROM packages AS owner
        WHERE owner.uuid = evidence_passages.package_uuid
          AND (owner.catalog_metadata ? 'release_identity_conflicts'
            OR (owner.catalog_metadata #> '{readme_source_conflict,release_project_conflict}') IS NOT NULL)
          AND #{Package.release_identity_conflict_sql("owner", "evidence_passages.locator->>'registry'",
                                                      "evidence_passages.locator->>'version'", "evidence_passages.tree::text")}
      )
    SQL
  }

  def self.release_scope(packages, version, runtime: nil)
    unless version
      # Comparing the three fields together avoids estimating independent release
      # predicates and scanning each package's passages for broad lexical terms.
      current = attributable.joins(<<~SQL.squish).where(current_evidence_releases: { package_id: packages.reselect(:id) })
        INNER JOIN current_evidence_releases
          ON current_evidence_releases.package_uuid = evidence_passages.package_uuid
          AND ARRAY[current_evidence_releases.registry, current_evidence_releases.version, current_evidence_releases.tree] =
            ARRAY[evidence_passages.locator->>'registry', evidence_passages.locator->>'version', evidence_passages.tree::text]
      SQL
      return runtime ? current.merge(CurrentEvidenceRelease.declared_compatible(runtime)) : current
    end

    attributable.joins("INNER JOIN packages ON packages.uuid = evidence_passages.package_uuid")
      .where(packages: { id: packages.reselect(:id) })
      .where(<<~SQL.squish)
        #{connection.quote(version)} = evidence_passages.locator->>'version' AND EXISTS (
          SELECT 1 FROM jsonb_array_elements(packages.catalog_metadata->'registrations') AS registration
          WHERE registration->'registry'->>'uuid' = evidence_passages.locator->>'registry'
          AND registration->'versions'->(evidence_passages.locator->>'version')->>'git-tree-sha1' = evidence_passages.tree
          AND registration->'versions'->(evidence_passages.locator->>'version')->>'yanked' IS DISTINCT FROM 'true'
        )
      SQL
  end

  def self.current_coverage
    connection.select_all(<<~SQL).to_a
      WITH stored AS MATERIALIZED (
        SELECT package_uuid, tree, locator->>'registry' AS registry, locator->>'version' AS version,
               count(*) AS passages
        FROM (#{attributable.select(:package_uuid, :tree, :locator).to_sql}) AS visible
        GROUP BY 1, 2, 3, 4
      ), measured AS (
        SELECT release.package_id, sum(coalesce(stored.passages, 0)) AS passages
        FROM current_evidence_releases AS release
        LEFT JOIN stored USING (package_uuid, registry, version, tree)
        GROUP BY release.package_id
      ), cohorts AS (
        SELECT measured.*, CASE
          WHEN packages.catalog_metadata ? 'stdlib' THEN 'stdlib'
          WHEN right(packages.name, 4) = '_jll' THEN 'jll'
          WHEN nullif(packages.catalog_metadata->>'subdir', '') IS NOT NULL THEN 'monorepo'
          ELSE 'ordinary' END AS cohort
        FROM measured JOIN packages ON packages.id = measured.package_id
        WHERE packages.canonical_package_id IS NULL AND NOT packages.fixture_excluded
      )
      SELECT cohort, count(*) AS eligible_uuids, count(*) FILTER (WHERE passages > 0) AS covered_uuids,
             sum(passages)::bigint AS passages
      FROM cohorts GROUP BY cohort ORDER BY cohort
    SQL
  end

  def self.search(query, version: nil, packages: Package.all, distinct_packages: false, package_uuids: nil, runtime: nil,
                  documentation: false, publisher_readme: false)
    if publisher_readme
      return none if version || runtime || !documentation || package_uuids.blank?

      return search_publisher_readmes(query, packages, package_uuids)
    end

    packages = packages.except(:select, :order, :limit, :offset)
    uuids_for_name = lambda do |name|
      ids = packages.where("lower(packages.name) = ?", name).where.not(uuid: nil).distinct.pluck(:uuid)
      ids.empty? ? "false" : "evidence_passages.package_uuid IN (#{ids.map { |uuid| connection.quote(uuid) }.join(', ')})"
    end
    normalized = query.downcase
    token = connection.quote(normalized)
    tsquery = "plainto_tsquery('english', #{token})"
    vector = "excerpt_vector"
    stiff_vector = nil
    matches = "lower(symbol) = #{token}"
    owner_match = "false"
    owner_symbol_match = "false"
    owner_exact_spelling = "false"
    owner_namespace_match = "false"
    other_namespace = "false"
    qualified_docstring = "false"
    # A single backticked qualified binding in prose selects its owner and namespace.
    # The same exact-binding path serves standalone lookups.
    references = query.scan(/`([^`\s]+)`/).flatten
    inline = references.grep(QUALIFIED_SYMBOL).uniq
    spelling = inline.one? ? inline.first : query
    qualified_name = spelling.downcase
    if (qualified = QUALIFIED_SYMBOL.match(qualified_name))
      owner_name, tail = qualified.captures
      nested, separator, leaf = tail.start_with?(":") ? ["", "", tail] : tail.rpartition(".")
      symbol = separator.empty? ? tail : leaf
      namespace = separator.empty? ? owner_name : "#{owner_name}.#{nested}"
      scoped_namespace = "lower(locator->>'declaration_namespace')"
      namespace_match = "#{scoped_namespace} = #{connection.quote(namespace)}"
      api_binding = "(kind IN ('export', 'public') AND #{literal_match(symbol)})"
      own_symbol = "(lower(symbol) IN (#{connection.quote(qualified_name)}, #{connection.quote(symbol)}))"
      owner = uuids_for_name.call(owner_name)
      if documentation
        qualified_docstring = "(#{owner} AND lower(symbol) = #{connection.quote(qualified_name)} AND locator->>'source_role' = 'qualified_docstring')"
      end
      owner_namespace_match = "(#{owner} AND #{namespace_match} AND #{own_symbol})"
      other_namespace = "(#{owner} AND #{scoped_namespace} <> #{connection.quote(namespace)} AND #{own_symbol})"
      own_symbol = "(#{own_symbol} AND #{namespace_match})" unless separator.empty?
      owner_symbol_match = "(#{owner} AND #{own_symbol})"
      original_symbol = spelling.split(".", 2).last
      spellings = [spelling, original_symbol].map { |value| connection.quote(value) }.join(", ")
      owner_exact_spelling = "(#{owner} AND symbol IN (#{spellings}))"
      owner_entries = separator.empty? ? "#{own_symbol} OR #{api_binding}" : own_symbol
      owner_match = "(#{owner} AND (#{owner_entries} OR #{literal_match(qualified_name)}))"
      matches = spelling == query ? "(#{matches} OR #{owner_match})" : owner_match
    elsif normalized.match?(/\A(?:@[\p{L}_][\p{L}\p{N}_]*|[\p{L}_][\p{L}\p{N}_]*!)\z/)
      # A declaration can call a macro or mutating function without defining it.
      binding_match = matches
      matches = "(#{matches} OR #{literal_match(normalized)})"
    end
    prose = "#{vector} @@ #{tsquery}"
    preferred = "false"
    near = "false"
    if (task = normalized.match(/\A(?:read|write|load|open) ([a-z0-9_]+) (.+)\z/))
      subject = uuids_for_name.call(task[1])
      terms = connection.quote(task[2])
      prose = "(#{prose} OR (#{subject} AND #{vector} @@ plainto_tsquery('english', #{terms})))"
      if task[2].match?(/\bmissing values?\b/)
        preferred = "#{subject} AND #{vector} @@ to_tsquery('english', 'missingstring')"
        prose = "(#{prose} OR (#{preferred}))"
      end
    end
    if normalized.match?(/\bstiff (?:odes?|differential equations?)\b/)
      tsquery = "to_tsquery('english', 'stiff & (ode | (differential <-> equation))')"
      stiff_vector = "to_tsvector('english', regexp_replace(excerpt, 'non[- ]stiff', '', 'gi'))"
      prose = "(#{vector} @@ #{tsquery} AND #{stiff_vector} @@ #{tsquery})"
    end
    expanded, package_names = task_query(normalized)
    if expanded
      tsquery = "to_tsquery('english', #{connection.quote(expanded)})"
      prose = "#{vector} @@ #{tsquery} AND kind IN ('heading', 'paragraph', 'example')"
    elsif !normalized.match?(/\b[a-z0-9]{2,}\.[a-z0-9]{2,4}\b/) && (terms = task_terms(normalized)).size.between?(3, 9)
      # Allow more paraphrase when a recognized action anchors a longer request.
      omitted = terms.size >= 6 && TASK_VERB.match?(normalized) ? 2 : 1
      clauses = terms.combination([terms.size - omitted, 3].max).map { |group| "(#{group.join(' & ')})" }
      fallback = "to_tsquery('simple', #{connection.quote(clauses.join(' | '))})"
      if omitted == 1 && terms.size >= 7
        # Broader matches retain the longest stem and rank below closer matches.
        near = "#{vector} @@ #{fallback}"
        anchor = terms.max_by(&:length)
        clauses = (terms - [anchor]).combination(terms.size - 3).map { |group| "(#{([anchor] + group).join(' & ')})" }
        fallback = "to_tsquery('simple', #{connection.quote(clauses.join(' | '))})"
      end
      prose = "(#{prose} OR (#{vector} @@ #{fallback} AND kind IN ('heading', 'paragraph', 'example')))"
      preferred = "(#{preferred} OR #{vector} @@ #{tsquery})"
      tsquery = "to_tsquery('simple', #{connection.quote(terms.join(' | '))})"
    end
    concepts = task_concepts(normalized)
    named_subject = normalized[/\A[a-z][a-z0-9_]*(?= )/] if concepts.size == 1
    short_action = TASK_VERB.match?(normalized) && normalized.split.size <= 3
    if !expanded && !short_action && (concepts.size >= 2 || named_subject)
      concept_query = "to_tsquery('english', #{connection.quote(concepts.join(' & '))})"
      complete = ["#{vector} @@ #{concept_query}", "kind IN ('heading', 'paragraph', 'example')"]
      complete << "#{stiff_vector} @@ #{concept_query}" if stiff_vector
      complete << uuids_for_name.call(named_subject) if named_subject
      complete = "(#{complete.join(' AND ')})"
      preferred = "(#{preferred} OR #{complete})"
      prose = "(#{prose} OR #{complete})"
      tsquery = "to_tsquery('english', #{connection.quote(concepts.join(' | '))})"
    end
    memory_view = "false"
    if normalized.match?(/\b(?:zero[- ]copy|no[- ]copy|without copying|instead of copying)\b/) &&
       (format = normalized[/\A(?:read|load|open) (?:an? )?([a-z0-9_]+) /, 1])
      owner = uuids_for_name.call(format)
      vocabulary = "to_tsquery('english', '(mmapped | mmap | (memory <-> map) | view) & (byte | buffer | memory)')"
      memory_view = "#{owner} AND #{vector} @@ #{vocabulary} AND kind IN ('paragraph', 'example')"
      prose = "(#{prose} OR (#{memory_view}))"
    end
    if inline.one? || QUALIFIED_SYMBOL.match?(normalized.split("-tuple{", 2).first) ||
       (normalized.match?(/\A[\p{L}\p{N}_.!@]+\z/) && normalized.match?(/[.!@]/))
      prose = "false"
    end
    direct_format_writer = "false"
    if (format = writer_search_format(normalized))
      writer_names = [format, *2.upto(9).map { |number| "#{format}#{number}" }]
      writer_ids = packages.where(registered: true).where("lower(packages.name) IN (?)", writer_names)
        .where.not(uuid: nil).distinct.limit(40).pluck(:uuid)
      if writer_ids.any?
        owners = writer_ids.map { |uuid| connection.quote(uuid) }.join(", ")
        writer_symbol = "(?:write(?:file|table|_#{format})?!?|save(?:file|as)?!?|h5write|ncwrite|putvar|zcreate|rowwriter)"
        own_method = "lower(symbol) ~ #{connection.quote("^#{writer_symbol}$")}"
        reference = "(^|[^[:alnum:]_!])(?:#{writer_names.join('|')})\\.#{writer_symbol}($|[^[:alnum:]_!])"
        own_documentation = "lower(excerpt) ~ #{connection.quote(reference)} AND locator->>'path' ~ '(^docs/|^README)'"
        direct_format_writer = "evidence_passages.package_uuid IN (#{owners}) AND (#{own_method} OR (#{own_documentation})) " \
          "AND kind IN ('paragraph', 'example', 'declaration')"
        prose = "(#{prose} OR (#{direct_format_writer}))"
      end
    end
    with_current_release = release_scope(packages, version, runtime: runtime)
    if package_names
      owners = packages.where("lower(packages.name) IN (?)", package_names).reselect(:uuid)
      with_current_release = with_current_release.where(evidence_passages: { package_uuid: owners })
    end
    with_current_release = with_current_release.where(evidence_passages: { package_uuid: package_uuids }) if package_uuids
    priority = <<~SQL.squish
        CASE WHEN kind = 'declaration' AND lower(locator->>'path') ~ '#{DEPRECATION_PATH}' THEN 9
             WHEN #{owner_match} AND kind = 'public' THEN -4
             WHEN #{qualified_docstring} AND kind = 'paragraph' THEN -3.25
             WHEN #{owner_symbol_match} AND kind = 'paragraph' THEN -3
             WHEN #{other_namespace} AND kind = 'declaration' THEN 0.5
             WHEN #{owner_namespace_match} AND kind = 'declaration' THEN -2.75
             WHEN #{owner_exact_spelling} AND kind = 'declaration' THEN -2.5
             WHEN #{owner_match} AND kind = 'declaration' THEN -2
             WHEN #{owner_match} AND kind = 'export' THEN -1
             WHEN #{owner_match} AND kind IN ('heading', 'paragraph') THEN 0
             WHEN #{binding_match || "false"} AND kind = 'declaration' THEN 0
             WHEN #{binding_match || "false"} THEN 0.5
             WHEN #{matches} AND kind = 'declaration' THEN 1
             WHEN #{matches} THEN 2
             WHEN #{direct_format_writer} AND kind = 'paragraph' THEN 3
             WHEN #{direct_format_writer} THEN 4
             WHEN #{memory_view} THEN 3
             WHEN #{preferred} AND locator->>'path' LIKE '%reading%' THEN 3
             WHEN #{preferred} THEN 4 WHEN #{near} THEN 5 ELSE 6 END
    SQL
    score = "ts_rank_cd(#{vector}, #{tsquery}, 32)"
    rows = with_current_release.where("locator->>'review_scope' IS DISTINCT FROM 'task'").where("#{matches} OR #{prose}")
    return rows.order(Arel.sql("#{priority}, #{score} DESC, evidence_passages.id")) unless distinct_packages

    best = rows.select(Arel.sql("DISTINCT ON (evidence_passages.package_uuid) evidence_passages.id, " \
                              "evidence_passages.package_uuid, #{priority} AS priority, #{score} AS score"))
      .order(Arel.sql("evidence_passages.package_uuid, priority, score DESC, evidence_passages.id"))
    from(best, :evidence_passages).select(:id, :package_uuid).order(Arel.sql("priority, score DESC, id"))
  end

  def self.short_topic?(query)
    query.match?(/\A[\p{L}\p{N}]+(?: +[\p{L}\p{N}]+){1,2}\z/) && !TASK_VERB.match?(query)
  end

  def self.shorter_topics(query, packages)
    words = query.split
    return [] unless words.length == 3 && short_topic?(query.downcase)

    words.each_cons(2).map { |pair| pair.join(" ") }.uniq.select do |phrase|
      terms = "phraseto_tsquery('english', #{connection.quote(phrase)})"
      release_topic_passages(packages, terms).exists?
    end
  end

  scope :topic_matches, ->(terms) {
    where("excerpt_vector @@ #{terms}")
      .where(kind: %w[paragraph example heading])
      .where("locator->>'path' ~ '(^docs/|^README)' AND locator->>'review_scope' IS DISTINCT FROM 'task'")
  }

  def self.release_topic_passages(packages, terms)
    release_scope(packages.except(:order), nil).topic_matches(terms)
  end

  def self.release_phrase_candidates(query, packages)
    terms = "phraseto_tsquery('english', #{connection.quote(query)})"
    score = "ts_rank_cd(excerpt_vector, #{terms}, 32)"
    # Visibility and conflicts apply to a whole release coordinate. Keep its best
    # passage before checking eligibility, then choose the best eligible release.
    key = "package_uuid, tree, (locator->>'registry'), (locator->>'version')"
    winners = topic_matches(terms)
      .select(Arel.sql("DISTINCT ON (#{key}) id, package_uuid, tree, locator, #{score} AS phrase_score"))
      .order(Arel.sql("#{key}, phrase_score DESC, id"))
    best = release_scope(packages.except(:order), nil).from(winners, :evidence_passages)
      .select(Arel.sql("DISTINCT ON (evidence_passages.package_uuid) evidence_passages.id, " \
                       "evidence_passages.package_uuid, current_evidence_releases.package_id, phrase_score"))
      .order(Arel.sql("evidence_passages.package_uuid, phrase_score DESC, evidence_passages.id"))
    requests = "GREATEST(COALESCE(#{PackageDiscovery::DOWNLOADS}, 0), 0)"
    from(best, :evidence_passages).joins("INNER JOIN packages ON packages.id = evidence_passages.package_id")
      .order(Arel.sql("(1 + log(1 + #{requests})) * phrase_score DESC, evidence_passages.package_uuid"))
  end

  def self.search_publisher_readmes(query, packages, uuids = nil, distinct_packages: false, exact_phrase: false)
    normalized = query.downcase
    return none if QUALIFIED_SYMBOL.match?(normalized) || normalized.match?(/[!`@]/)

    parser = exact_phrase ? "phraseto_tsquery" : "plainto_tsquery"
    terms = "#{parser}('english', #{connection.quote(normalized)})"
    vector = "excerpt_vector"
    prose = "#{vector} @@ #{terms}"
    if normalized.match?(/\A[\p{L}][\p{L}\p{N}]*(?:_[\p{L}\p{N}]+)+\z/)
      literal = literal_match(normalized)
      prose = "(#{literal} OR #{prose})"
      priority = "(#{literal}) DESC, "
    end
    rows = publisher_readmes(packages.except(:select, :order, :limit, :offset))
      .where(PUBLISHER_README_SEARCHABLE)
    # Keep phrase matching inside the text index scan before checking publisher
    # coordinates. OFFSET 0 prevents PostgreSQL from flattening this subquery.
    rows = if exact_phrase && distinct_packages
      rows.from(where(prose).offset(0), :evidence_passages)
    else
      rows.where(prose)
    end
    rows = rows.where(evidence_passages: { package_uuid: uuids }) if uuids
    score = "ts_rank_cd(#{vector}, #{terms}, 32)"
    return rows.order(Arel.sql("#{priority}#{score} DESC, evidence_passages.id")) unless distinct_packages

    best = rows.select(Arel.sql("DISTINCT ON (evidence_passages.package_uuid) evidence_passages.id, " \
                                "evidence_passages.package_uuid, evidence_passages.locator, #{score} AS score"))
      .order(Arel.sql("evidence_passages.package_uuid, score DESC, evidence_passages.id"))
    from(best, :evidence_passages).select(:id, :package_uuid, :locator).order(Arel.sql("score DESC, id"))
  end

  def self.literal_match(symbol)
    pattern = "(^|[^[:alnum:]_!])#{Regexp.escape(symbol)}($|[^[:alnum:]_!])"
    # A literal substring is cheaper to reject before checking the Julia word boundaries.
    literal = "(strpos(lower(excerpt), #{connection.quote(symbol)}) > 0 AND lower(excerpt) ~ #{connection.quote(pattern)})"
    symbol.match?(/[@!]/) ? "(#{PUNCTUATED_EXCERPTS} AND #{literal})" : literal
  end

  def self.for_results(packages)
    ids = packages.filter_map { |package| package.try(:search_passage_id) }
    ids.empty? ? {} : attributable.where(id: ids).index_by(&:id)
  end

  def self.prefer_concrete_examples(passages, query)
    return passages unless query.match?(/\A[a-z]{2,20} [a-z]{2,20}\z/)

    originals = where(id: passages.map(&:id)).select(:package_uuid, :tree, :locator, :excerpt, :kind).offset(0)
    type = query.split.map(&:capitalize).join
    phrase = connection.quote("\\m#{query}\\M")
    identifier = connection.quote("\\m#{type}\\M")
    # Filter by indexed terms before joining the owners. Keep the final word
    # boundary checks and exact release coordinates for each replacement.
    examples = where(kind: "example")
      .where("excerpt_vector @@ (plainto_tsquery('english', ?) || plainto_tsquery('english', ?))", query, type)
      .offset(0)
    replacements = from(examples, :evidence_passages).joins(<<~SQL.squish)
      INNER JOIN (#{originals.to_sql}) original
        ON original.package_uuid = evidence_passages.package_uuid AND original.tree = evidence_passages.tree
       AND original.locator->>'registry' = evidence_passages.locator->>'registry'
       AND original.locator->>'version' = evidence_passages.locator->>'version'
    SQL
      .where("original.excerpt !~ #{identifier} AND (original.kind <> 'example' OR lower(original.excerpt) !~ #{phrase})")
      .where("length(evidence_passages.excerpt) >= 40 AND (evidence_passages.excerpt ~ #{identifier} OR lower(evidence_passages.excerpt) ~ #{phrase})")
      .select("DISTINCT ON (evidence_passages.package_uuid) evidence_passages.id, evidence_passages.package_uuid")
      .order(Arel.sql("evidence_passages.package_uuid, (evidence_passages.excerpt ~ #{identifier}) DESC, " \
                      "length(evidence_passages.excerpt), evidence_passages.id"))
      .index_by(&:package_uuid)
    passages.map { |passage| replacements.fetch(passage.package_uuid, passage) }
  end

  def current_composition
    return @current_composition if defined?(@current_composition)

    @current_composition = nil
    composition = locator["composition"]
    return unless composition

    if source_only?
      return @current_composition = composition if self.class.current_source_passages(Package.all).exists?(id: id)

      return
    end

    fields = %w[uuid registry version tree]
    coordinates = ([locator.merge("uuid" => package_uuid, "tree" => tree)] + composition.fetch("references"))
      .map { |row| row.values_at(*fields) }.uniq
    owners = Package.where(uuid: coordinates.map(&:first))
    current = CurrentEvidenceRelease.where(package_id: owners.select(:id))
      .pluck(:package_uuid, :registry, :version, :tree)
    @current_composition = composition if (coordinates - current).empty?
  end

  def evidence(reviewed_task_ids: nil)
    correction = corrected_documentation? ? { "original_kind" => kind, "original_symbol" => symbol } : {}
    fields = locator.except("composition")
    reviewed = !reviewed_task_ids || reviewed_task_ids.include?(id)
    composition = current_composition if reviewed
    fields = fields.merge("composition" => composition) if composition
    fields = fields.except("task") if !reviewed || (locator.key?("composition") && !composition)
    fields = fields.merge("source_observation" => "exact_bare_tree") if exact_bare_tree?
    fields.merge(correction).merge("uuid" => package_uuid, "tree" => tree, "kind" => evidence_kind, "symbol" => evidence_symbol,
                  "excerpt" => excerpt, "evidence_role" => evidence_role, "deprecation_source" => deprecation_source?,
                  "source" => public_source, "source_scope" => source_scope,
                  "url" => Rails.application.routes.url_helpers.evidence_path(id))
  end

  def exact_bare_tree?
    locator["source_scope"] == "exact_bare_tree" || locator["source_observation"] == "exact_bare_tree"
  end

  def corrected_documentation?
    DOCUMENTATION_CORRECTIONS.key?(id)
  end

  def evidence_kind
    corrected_documentation? ? "paragraph" : kind
  end

  def evidence_symbol
    DOCUMENTATION_CORRECTIONS.fetch(id, symbol)
  end

  def self.explicit_gitlab_locator?(locator)
    source, commit, path, first, last = locator.values_at("source", "commit", "path", "first_line", "last_line")
    return false unless git_oid_pattern(locator).match?(commit) && path.is_a?(String) &&
      path.split("/", -1).none? { |part| ["", ".", ".."].include?(part) } &&
      first.is_a?(Integer) && first.positive? && last.is_a?(Integer) && last >= first

    encoded_path = path.split("/").map { |part| ERB::Util.url_encode(part) }.join("/")
    suffix = "/-/blob/#{commit}/#{encoded_path}#L#{first}"
    suffix += "-#{last}" if first != last
    gitlab = %r{\Ahttps://gitlab\.com/(?:[\w.-]+/)+[\w.-]+\z}
    if locator["source_scope"] == "verified_publisher_commit" && locator["review_scope"] == "package_readme"
      repository = locator["repository"]
      (gitlab.match?(repository) || repository == "https://gitlab.emse.fr/pierrat/MeshPoreTracker.jl") &&
        source == "#{repository}#{suffix}"
    elsif locator["source_scope"] == "exact_release_locator"
      base = source.to_s.delete_suffix(suffix)
      base = source.to_s.delete_suffix("#{suffix}-#{last}") if base == source && first == last
      base != source && gitlab.match?(base)
    else
      false
    end
  end

  def self.git_oid_pattern(locator)
    if locator["source_scope"] == "verified_publisher_commit" && locator["review_scope"] == "package_readme" &&
       /\A[a-f0-9]{64}\z/.match?(locator["commit"])
      /\A[a-f0-9]{64}\z/
    else
      /\A[a-f0-9]{40}\z/
    end
  end

  def self.codeberg_readme_locator?(locator)
    repository, source, commit, path, first, last =
      locator.values_at("repository", "source", "commit", "path", "first_line", "last_line")
    return false unless locator["source_scope"] == "verified_publisher_commit" &&
      locator["review_scope"] == "package_readme" &&
      %r{\Ahttps://codeberg\.org/[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+\z}.match?(repository) &&
      !repository.split("/").last.in?(%w[. ..]) && git_oid_pattern(locator).match?(commit) &&
      /\Areadme\.md\z/i.match?(path) && first.is_a?(Integer) && first.positive? && last.is_a?(Integer) && last >= first

    source == "#{repository}/src/commit/#{commit}/#{path}#L#{first}-L#{last}"
  end

  def public_source
    source, commit = locator.values_at("source", "commit")
    if self.class.git_oid_pattern(locator).match?(commit) && source.to_s.match?(%r{\Ahttps://github\.com/[^/]+/[^/]+/blob/#{commit}/})
      source
    elsif self.class.explicit_gitlab_locator?(locator) || self.class.codeberg_readme_locator?(locator)
      source
    elsif locator["source_scope"] == "verified_public_archive" &&
          ["", ".tar.zst"].any? { |suffix| source == "https://storage.julialang.net/package/#{package_uuid}/#{tree}#{suffix}" }
      source
    elsif locator["source_scope"] == "verified_software_heritage_directory" &&
          source == "https://archive.softwareheritage.org/api/1/directory/#{tree}/"
      source
    end
  end

  def source_scope
    return "verified_publisher_commit" if source_only? && public_source
    return locator["commit"] ? "pinned_forge_file" : locator.fetch("source_scope") if public_source

    locator["source_scope"].presence_in(%w[exact_local_archive exact_bare_tree]) || "exact_release_locator"
  end

  def evidence_role
    return locator.fetch("source_role") if locator.key?("source_role")
    return "public_binding" if kind == "public"
    return evidence_symbol ? "api_documentation" : "documentation" if corrected_documentation?

    if (syntax_kind = locator.dig("parser", "kind")).in?(%w[function type])
      return "syntax_#{syntax_kind}_declaration"
    end

    namespace = symbol.split(".", 2).first if symbol&.include?(".")
    return "qualified_method_declaration" if kind == "declaration" && namespace && !namespace.casecmp?(locator["name"])
    return "api_documentation" if kind == "paragraph" && symbol

    { "heading" => "documentation", "paragraph" => "documentation", "example" => "documented_example",
      "declaration" => "declaration", "export" => "export" }.fetch(kind, kind)
  end

  def deprecation_source?
    kind == "declaration" && locator.fetch("path", "").downcase.match?(Regexp.new(DEPRECATION_PATH))
  end
end
