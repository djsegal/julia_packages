class CategoriesController < ApplicationController
  LEGACY_TOPICS = {
    "ai" => "statistics-and-machine-learning", "api" => "web-and-interoperability",
    "actuarial-science" => "economics-and-society", "algorithms" => "algorithms-and-data-structures",
    "biology" => "life-sciences", "data-science" => "statistics-and-machine-learning",
    "database" => "databases", "devops" => "developer-tools", "file-io" => "data-and-i-o",
    "graphics" => "visualization", "machines" => "engineering",
    "probability-statistics" => "statistics-and-machine-learning", "programming-paradigms" => "developer-tools",
    "publications" => "bibliography-and-citations", "qa" => "testing", "resources" => "education-and-applications",
    "server" => "web-and-interoperability", "space-science" => "astronomy",
    "super-computing" => "parallel-computing", "utilities" => "general-utilities", "i18n-l10n" => "text-processing",
    "2d-vector-graphics" => "scientific-graphics", "3d" => "graphics-rendering",
    "algebra" => "abstract-algebra", "algebraic-geometry" => "geometry", "astro-libraries" => "astronomy",
    "bayesian" => "bayesian-inference", "binaries" => "binary-artifacts", "bioinformatics" => "biological-data-analysis",
    "biomedicine" => "life-sciences", "black-box-testing" => "testing", "build-automation" => "build-and-deployment",
    "cartography" => "maps", "chemical-file-formats" => "scientific-file-formats", "climatology" => "climate",
    "compilers" => "compilers-and-interpreters", "computational-geometry" => "geometry",
    "computer-arithmetic" => "numerical-arithmetic", "continuous-integration" => "build-and-deployment",
    "densities" => "density-estimation", "distributed-computing" => "parallel-computing",
    "documentation-tools" => "documentation", "dsl" => "julia-language-utilities", "embedded-systems" => "embedded-hardware-interfaces",
    "fft" => "fourier-transforms", "feature-detection" => "computer-vision", "file-compression" => "compression",
    "fluid-dynamics" => "mechanics", "general-differential-equations" => "differential-equations",
    "gis" => "geospatial-analysis", "graphical-plotting" => "scientific-graphics", "gui" => "graphical-interfaces",
    "html-xml" => "serialization", "interpreters" => "compilers-and-interpreters",
    "julia-development" => "julia-language-utilities", "jupyter" => "notebooks", "jupyter-notebooks" => "notebooks",
    "laser-physics" => "physics", "linear-algebra" => "numerical-linear-algebra",
    "linear-programming-optimization" => "optimization", "logging" => "logging-and-observability",
    "markovian" => "markov-models", "matrix-theory" => "numerical-linear-algebra", "meteorology" => "weather",
    "microcontrollers" => "embedded-hardware-interfaces", "miocroscopy" => "image-processing",
    "multi-threading" => "parallel-computing", "neural-networks" => "deep-learning", "nlp" => "natural-language-processing",
    "non-graphical-plotting" => "scientific-graphics", "nonlinear-programming" => "optimization",
    "numerical-analysis" => "mathematics", "packaging" => "package-management", "pattern-matching" => "parsing-and-pattern-matching",
    "program-analysis" => "source-analysis", "publishing-software-tools" => "bibliography-and-citations",
    "puzzles" => "programming-puzzle-solutions", "quantum-mechanics" => "physics", "quantum-physics" => "physics",
    "regression" => "regression-models", "robots" => "robotics", "scientific-data-formats" => "scientific-file-formats",
    "single-cell-sequencing" => "sequence-analysis", "sorting" => "sorting-algorithms",
    "sparse-matrices" => "numerical-linear-algebra", "static-analysis" => "source-analysis", "symbolic-computation" => "symbolic-computing",
    "tabular-data" => "tabular-formats", "temporal" => "time-series", "thermochemistry" => "thermodynamics",
    "tutorials-and-workshops" => "examples-and-tutorials", "unicode" => "text-processing", "unit-tests" => "testing", "utils" => "general-utilities",
    "web" => "web-applications", "worker-processes" => "parallel-computing"
  }.merge(%w[c cxx erlang fortran go java javascript matlab objectivec perl processing python r reduce].index_with("language-bindings"))
    .merge(%w[avro bson json xml].index_with("serialization"))
    .merge(%w[lmdb mariadb-mysql mongodb nosql postgresql rdbms redis sqlite].index_with("databases"))
    .freeze

  def index
    @taxonomy_counts = Category.taxonomy_package_counts
    @selected_subject = Category.taxonomy_names_by_slug[params[:sub_category]]
    @subjects = $category_map
    @subjects = @subjects.slice(@selected_subject) if @subjects.key?(@selected_subject)
    @category_records = Category.where(name: @subjects.keys).index_by(&:name) if request.format.json?
  end

  def topics
    counts = Category.taxonomy_package_counts
    filter_slugs = Category.where(name: Category.taxonomy_names_by_slug.values).pluck(:name, :slug).to_h
    subjects = $category_map.map do |subject, _|
      slug = subject.parameterize
      { subject: subject, slug: filter_slugs.fetch(subject, slug), package_count: counts.fetch(subject, 0), url: cat_path(slug) }
    end
    topics = $category_map.flat_map do |subject, names|
      names.map do |topic|
        slug = topic.parameterize
        filter_slug = filter_slugs.fetch(topic, slug)
        { subject: subject, topic: topic, package_count: counts.fetch(topic, 0), slug: filter_slug,
          subject_slug: filter_slugs.fetch(subject) { subject.parameterize }, url: cat_path(slug), packages_url: api_v1_packages_path(topic: filter_slug),
          search_url: api_v1_search_path(topic: filter_slug) }
      end
    end
    render json: revision.merge(search_parameter: "search", subjects: subjects, topics: topics)
  end

  def show
    slug = params[:id].downcase
    name = Category.taxonomy_names_by_slug[slug]
    unless name
      target = LEGACY_TOPICS[slug] || Category.find_by(slug: slug)&.name&.parameterize
      filters = package_navigation_params.except("topic").merge(format: params[:format]).compact
      path = Category.taxonomy_names_by_slug.key?(target) ? cat_path(target, filters) : categories_path(filters)
      return redirect_to path, status: :moved_permanently
    end

    @topic_slug = slug
    @category = Category.find_by(name: name) || Category.new(name: name, slug: slug)
    @taxonomy_counts = Category.taxonomy_package_counts
    @reviewed_topic = @taxonomy_counts.fetch(name, 0).positive?
    set_packages Package.where(id: Category.reviewed_package_ids(name))
  end
end
