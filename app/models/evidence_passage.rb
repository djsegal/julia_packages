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
  REVIEWED_TASKS = {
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
    "load_png_with_registered_backend" => [/\bpng\b/i, /\b(?:read|load|open|decod\w*)\b/i,
                                            /\b(?:fileio|imageio|pngfiles|file.format registry)\b/i,
                                            /\A(?!.*\b(?:no format backend|without (?:a |an )?(?:format )?(?:backend|decoder)|only FileIO)\b)/i],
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
    "matrix_duplication" => [/\A(?:compute|construct) (?:a |the )?matrix (?:vectorization and duplication operators|duplication operator)[.?!]?\z/i]
  }.freeze
  COORDINATE_FIELDS = %w[uuid registry tree blob kind path first_line last_line].freeze
  REVIEWED_TASK_IDS = %w[1377y 1377z 1377za 1377zb 1377zc 1377zd 1377ze 1377zf 1377zh 1377zi 1377zj 1377zl 1377zo 1377zv 1377zzd].flat_map { |lane| Rails.root.join("docs/evidence", lane, "task-passages.jsonl").readlines }
    .map { |line| JSON.parse(line) }.select { |row| row.key?("task") }.group_by { |row| row.fetch("task") }
    .transform_values { |rows| rows.map { |row| Digest::SHA256.hexdigest(row.values_at(*COORDINATE_FIELDS).to_json) } }.freeze
  # Query wording varies from release documentation. Keep these expansions small and auditable.
  TASK_QUERIES = {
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

    text = TASK_VERB.match?(normalized) ? normalized.sub(/\A\w+ /, "") : normalized
    lexemes = connection.select_value("SELECT to_tsvector('english', #{connection.quote(text)})::text")
    lexemes.scan(/'([a-z0-9_]+)':/).flatten
  end

  def self.reviewed_task_ids(query)
    comparison = /\b(?:compar\w*|versus|vs)\b/i.match?(query)
    REVIEWED_TASKS.flat_map do |task, concepts|
      next [] if comparison && task != "distinguish_no_tangent_zero_tangent"

      concepts.all? { |pattern| pattern.match?(query) } ? REVIEWED_TASK_IDS.fetch(task) : []
    end
  end

  def self.reviewed_task(query, version:, packages:, runtime: nil)
    ids = reviewed_task_ids(query)
    return [] if ids.empty?

    release_scope(packages, version, runtime: runtime).in_order_of(:id, ids).limit(13).to_a
  end

  scope :attributable, -> {
    where(<<~SQL.squish)
      NOT EXISTS (
        SELECT 1 FROM packages AS owner
        WHERE owner.uuid = evidence_passages.package_uuid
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

  def self.search(query, version: nil, packages: Package.all, distinct_packages: false, package_uuids: nil, runtime: nil,
                  documentation: false)
    packages = packages.except(:select, :order, :limit, :offset)
    uuids_for_name = lambda do |name|
      ids = packages.where("lower(packages.name) = ?", name).where.not(uuid: nil).distinct.pluck(:uuid)
      ids.empty? ? "false" : "evidence_passages.package_uuid IN (#{ids.map { |uuid| connection.quote(uuid) }.join(', ')})"
    end
    normalized = query.downcase
    token = connection.quote(normalized)
    tsquery = "plainto_tsquery('english', #{token})"
    vector = "to_tsvector('english', excerpt)"
    stiff_vector = nil
    matches = "lower(symbol) = #{token}"
    owner_match = "false"
    owner_symbol_match = "false"
    owner_exact_spelling = "false"
    owner_namespace_match = "false"
    other_namespace = "false"
    qualified_docstring = "false"
    if (qualified = QUALIFIED_SYMBOL.match(normalized))
      owner_name, tail = qualified.captures
      nested, separator, leaf = tail.start_with?(":") ? ["", "", tail] : tail.rpartition(".")
      symbol = separator.empty? ? tail : leaf
      namespace = separator.empty? ? owner_name : "#{owner_name}.#{nested}"
      scoped_namespace = "lower(locator->>'declaration_namespace')"
      namespace_match = "#{scoped_namespace} = #{connection.quote(namespace)}"
      api_binding = "(kind IN ('export', 'public') AND #{literal_match(symbol)})"
      own_symbol = "(#{matches} OR lower(symbol) = #{connection.quote(symbol)})"
      owner = uuids_for_name.call(owner_name)
      if documentation
        qualified_docstring = "(#{owner} AND #{matches} AND locator->>'source_role' = 'qualified_docstring')"
      end
      owner_namespace_match = "(#{owner} AND #{namespace_match} AND #{own_symbol})"
      other_namespace = "(#{owner} AND #{scoped_namespace} <> #{connection.quote(namespace)} AND #{own_symbol})"
      own_symbol = "(#{own_symbol} AND #{namespace_match})" unless separator.empty?
      owner_symbol_match = "(#{owner} AND #{own_symbol})"
      original_symbol = query.split(".", 2).last
      spellings = [query, original_symbol].map { |value| connection.quote(value) }.join(", ")
      owner_exact_spelling = "(#{owner} AND symbol IN (#{spellings}))"
      owner_entries = separator.empty? ? "#{own_symbol} OR #{api_binding}" : own_symbol
      owner_match = "(#{owner} AND (#{owner_entries} OR #{literal_match(normalized)}))"
      matches = "(#{matches} OR #{owner_match})"
    elsif normalized.match?(/\A(?:@[\p{L}_][\p{L}\p{N}_]*|[\p{L}_][\p{L}\p{N}_]*!)\z/)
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
    if QUALIFIED_SYMBOL.match?(normalized.split("-tuple{", 2).first) ||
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

  def self.literal_match(symbol)
    pattern = "(^|[^[:alnum:]_!])#{Regexp.escape(symbol)}($|[^[:alnum:]_!])"
    "lower(excerpt) ~ #{connection.quote(pattern)}"
  end

  def self.for_results(packages)
    ids = packages.filter_map { |package| package.try(:search_passage_id) }
    ids.empty? ? {} : attributable.where(id: ids).index_by(&:id)
  end

  def self.prefer_concrete_examples(passages, query)
    return passages unless query.match?(/\A[a-z]{2,20} [a-z]{2,20}\z/)

    originals = where(id: passages.map(&:id)).select(:package_uuid, :tree, :locator, :excerpt, :kind)
    type = query.split.map(&:capitalize).join
    phrase = connection.quote("\\m#{query}\\M")
    identifier = connection.quote("\\m#{type}\\M")
    replacements = joins(<<~SQL.squish)
      INNER JOIN (#{originals.to_sql}) original
        ON original.package_uuid = evidence_passages.package_uuid AND original.tree = evidence_passages.tree
       AND original.locator->>'registry' = evidence_passages.locator->>'registry'
       AND original.locator->>'version' = evidence_passages.locator->>'version'
    SQL
      .where(kind: "example")
      .where("original.excerpt !~ #{identifier} AND (original.kind <> 'example' OR lower(original.excerpt) !~ #{phrase})")
      .where("length(evidence_passages.excerpt) >= 40 AND (evidence_passages.excerpt ~ #{identifier} OR lower(evidence_passages.excerpt) ~ #{phrase})")
      .select("DISTINCT ON (evidence_passages.package_uuid) evidence_passages.id, evidence_passages.package_uuid")
      .order(Arel.sql("evidence_passages.package_uuid, (evidence_passages.excerpt ~ #{identifier}) DESC, " \
                      "length(evidence_passages.excerpt), evidence_passages.id"))
      .index_by(&:package_uuid)
    passages.map { |passage| replacements.fetch(passage.package_uuid, passage) }
  end

  def evidence(reviewed_task_ids: nil)
    correction = corrected_documentation? ? { "original_kind" => kind, "original_symbol" => symbol } : {}
    fields = locator
    if reviewed_task_ids && locator.key?("task") && !reviewed_task_ids.include?(id)
      fields = locator.except("task")
    end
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
    return false unless locator["source_scope"] == "exact_release_locator" &&
      /\A[a-f0-9]{40}\z/.match?(commit) && path.is_a?(String) &&
      first.is_a?(Integer) && first.positive? && last.is_a?(Integer) && last >= first

    encoded_path = path.split("/").map { |part| ERB::Util.url_encode(part) }.join("/")
    source.to_s.match?(%r{\Ahttps://gitlab\.com/(?:[\w.-]+/)+[\w.-]+/-/blob/#{commit}/#{Regexp.escape(encoded_path)}#L#{first}(?:-#{last})?\z}) &&
      (first == last || source.end_with?("-#{last}"))
  end

  def public_source
    source, commit = locator.values_at("source", "commit")
    if /\A[a-f0-9]{40}\z/.match?(commit) && source.to_s.match?(%r{\Ahttps://github\.com/[^/]+/[^/]+/blob/#{commit}/})
      source
    elsif self.class.explicit_gitlab_locator?(locator)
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
