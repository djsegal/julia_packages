module UiHelper
  FOCUS = "focus-visible:outline-2! focus-visible:outline-offset-2! focus-visible:outline-indigo-700! dark:focus-visible:outline-indigo-300! data-[preview=focus]:outline-2 data-[preview=focus]:outline-offset-2 data-[preview=focus]:outline-indigo-700 dark:data-[preview=focus]:outline-indigo-300".freeze
  BUTTON = "relative isolate inline-flex cursor-pointer items-center justify-center gap-2 rounded-lg border px-3.5 py-2.5 text-base/6 font-semibold sm:px-3 sm:py-1.5 sm:text-sm/6 disabled:cursor-not-allowed disabled:opacity-50 aria-disabled:cursor-not-allowed aria-disabled:opacity-50".freeze
  BUTTON_STYLES = {
    primary: "border-indigo-700 bg-indigo-600 text-white shadow-sm inset-shadow-[0_1px_--theme(--color-white/15%)] dark:border-white/15 [&:is(:hover,[data-preview=hover]):not(:disabled,[aria-disabled=true])]:bg-indigo-700 [&:is(:active,[data-preview=active]):not(:disabled,[aria-disabled=true])]:bg-indigo-800 disabled:shadow-none aria-disabled:shadow-none",
    outline: "border-gray-950/10 text-gray-950 dark:border-white/15 dark:text-white [&:is(:hover,[data-preview=hover]):not(:disabled,[aria-disabled=true])]:bg-gray-950/5 dark:[&:is(:hover,[data-preview=hover]):not(:disabled,[aria-disabled=true])]:bg-white/5 [&:is(:active,[data-preview=active]):not(:disabled,[aria-disabled=true])]:bg-gray-950/10 dark:[&:is(:active,[data-preview=active]):not(:disabled,[aria-disabled=true])]:bg-white/10",
    plain: "border-transparent text-gray-950 dark:text-white [&:is(:hover,[data-preview=hover]):not(:disabled,[aria-disabled=true])]:bg-gray-950/5 dark:[&:is(:hover,[data-preview=hover]):not(:disabled,[aria-disabled=true])]:bg-white/10 [&:is(:active,[data-preview=active]):not(:disabled,[aria-disabled=true])]:bg-gray-950/10 dark:[&:is(:active,[data-preview=active]):not(:disabled,[aria-disabled=true])]:bg-white/15"
  }.freeze
  LINK = "rounded-sm p-0.5 text-gray-950 underline decoration-gray-950/50 underline-offset-2 dark:text-white dark:decoration-white/50 [&:is(:hover,[data-preview=hover])]:decoration-gray-950 dark:[&:is(:hover,[data-preview=hover])]:decoration-white [&:is(:hover,[data-preview=hover])]:decoration-2 [&:is(:active,[data-preview=active])]:text-indigo-700 dark:[&:is(:active,[data-preview=active])]:text-indigo-300 [&[aria-current]:not([aria-current=false])]:font-semibold aria-disabled:pointer-events-none aria-disabled:cursor-not-allowed aria-disabled:opacity-50".freeze
  FIELD = "block w-full rounded-lg border-1 border-gray-950/10 bg-white px-3.5 py-2.5 text-base/6 text-gray-950 shadow-sm sm:px-3 sm:py-1.5 sm:text-sm/6 dark:border-white/10 dark:bg-white/5 dark:text-white dark:shadow-none [&:is(:hover,[data-preview=hover]):not(:disabled)]:border-gray-950/30 dark:[&:is(:hover,[data-preview=hover]):not(:disabled)]:border-white/30 [&:is(:active,[data-preview=active]):not(:disabled)]:border-gray-950/40 dark:[&:is(:active,[data-preview=active]):not(:disabled)]:border-white/40 disabled:cursor-not-allowed disabled:border-gray-950/20 disabled:bg-gray-950/5 disabled:opacity-60 disabled:shadow-none dark:disabled:border-white/20 dark:disabled:bg-white/5 [&[aria-invalid=true]]:border-red-500 [&[aria-invalid=true]:is(:hover,:active)]:border-red-500 dark:[&[aria-invalid=true]]:border-red-600 dark:[&[aria-invalid=true]:is(:hover,:active)]:border-red-600".freeze
  NAV = "relative flex items-center gap-3 rounded-lg px-2 py-2.5 text-base/6 font-normal text-gray-600 sm:py-2 sm:text-sm/5 dark:text-gray-400 [&:is(:hover,[data-preview=hover])]:bg-gray-950/5 [&:is(:hover,[data-preview=hover])]:text-gray-950 dark:[&:is(:hover,[data-preview=hover])]:text-white dark:[&:is(:hover,[data-preview=hover])]:bg-white/5 [&:is(:active,[data-preview=active])]:bg-gray-950/10 dark:[&:is(:active,[data-preview=active])]:bg-white/10 [&[aria-current]:not([aria-current=false])]:font-medium [&[aria-current]:not([aria-current=false])]:text-indigo-700 dark:[&[aria-current]:not([aria-current=false])]:text-indigo-300 [&[aria-current]:not([aria-current=false])]:before:absolute [&[aria-current]:not([aria-current=false])]:before:inset-y-2 [&[aria-current]:not([aria-current=false])]:before:-left-4 [&[aria-current]:not([aria-current=false])]:before:w-0.5 [&[aria-current]:not([aria-current=false])]:before:rounded-full [&[aria-current]:not([aria-current=false])]:before:bg-current".freeze
  TAB = "inline-flex shrink-0 items-center rounded-t-sm border-b-2 border-transparent px-1 py-4 text-sm font-medium text-gray-500 dark:text-gray-400 [&:is(:hover,[data-preview=hover])]:bg-gray-950/5 dark:[&:is(:hover,[data-preview=hover])]:bg-white/5 [&:is(:active,[data-preview=active])]:bg-gray-950/10 dark:[&:is(:active,[data-preview=active])]:bg-white/10 [&[aria-current]:not([aria-current=false])]:border-indigo-600 [&[aria-current]:not([aria-current=false])]:text-indigo-700 dark:[&[aria-current]:not([aria-current=false])]:border-indigo-400 dark:[&[aria-current]:not([aria-current=false])]:text-indigo-300".freeze
  BADGES = {
    neutral: "bg-gray-600/10 text-gray-700 dark:bg-white/10 dark:text-gray-300",
    success: "bg-green-500/15 text-green-700 dark:bg-green-500/10 dark:text-green-400",
    warning: "bg-amber-400/20 text-amber-700 dark:bg-amber-400/10 dark:text-amber-400",
    error: "bg-red-500/15 text-red-700 dark:bg-red-500/10 dark:text-red-400",
    info: "bg-indigo-500/15 text-indigo-700 dark:bg-indigo-500/10 dark:text-indigo-300"
  }.freeze

  def ui_button(label = nil, href: nil, variant: :primary, disabled: false, **options, &content)
    label = capture(&content) if content
    options = ui_attributes(class_names(BUTTON, BUTTON_STYLES.fetch(variant)), options)
    if href
      return tag.span(label, **options, aria: options.fetch(:aria, {}).merge(disabled: true)) if disabled

      link_to(label, href, options)
    else
      tag.button(label, **{ type: "button", disabled: disabled }.merge(options))
    end
  end

  def ui_link(label, href, current: nil, disabled: false, **options, &content)
    label = capture(&content) if content
    options = ui_attributes(LINK, options)
    options[:aria] = options.fetch(:aria, {}).merge(current: current, disabled: (true if disabled)).compact
    disabled ? tag.span(label, **options) : link_to(label, href, options)
  end

  def ui_input(name, label:, label_class: nil, value: nil, error: nil, hint: nil, **options)
    render "components/field", name:, label:, label_class:, error:, hint:, options:,
      control: ->(attributes) { text_field_tag(name, value, attributes) }
  end

  def ui_select(name, choices, label:, selected: nil, error: nil, hint: nil, **options)
    render "components/field", name:, label:, error:, hint:, options:,
      select: true, control: ->(attributes) { select_tag(name, options_for_select(choices, selected), attributes) }
  end

  def ui_tabs(items, label:, current:)
    tag.nav(class: "flex flex-wrap gap-x-8 border-b border-gray-950/10 dark:border-white/10", aria: { label: label }) do
      safe_join(items.map do |name, href|
        link_to(name, href, ui_attributes(TAB, aria: { current: ("page" if href == current) }.compact))
      end)
    end
  end

  def ui_nav_item(label, href, current: false, **options, &content)
    label = capture(&content) if content
    options[:aria] = options.fetch(:aria, {}).merge(current: (current == true ? "page" : current.presence)).compact
    link_to(label, href, ui_attributes(NAV, options))
  end

  def ui_badge(label, tone: :neutral)
    tag.span(label, class: class_names("inline-flex items-center gap-x-1.5 rounded-md px-1.5 py-0.5 text-sm/5 font-medium sm:text-xs/5", BADGES.fetch(tone)))
  end

  def ui_dropdown(label, items, open: false, **options)
    render "components/dropdown", label:, items:, open:, options:
  end

  def ui_pagination(pages, current:, previous: nil, following: nil)
    render "components/pagination", pages:, current:, previous:, following:
  end

  def ui_list_row(title, href, description: nil, badge: nil, detail: nil, **options)
    render "components/list_row", title:, href:, description:, badge:, detail:, options:
  end

  def ui_description_list(entries)
    render "components/description_list", entries:
  end

  def ui_alert(id:, title:, description:, variant: :alert, &actions)
    render "components/alert", id:, title:, description:, variant:, actions:
  end

  def ui_empty_state(title, description:, action: nil)
    render "components/empty_state", title:, description:, action:
  end

  private

  def ui_attributes(base, options)
    options.merge(class: class_names(base, FOCUS, options[:class]))
  end
end
