class ExploreController < ApplicationController
  before_action :load_signals

  def index
    landing = @signals.landing(:index)
    @rising, @notable, @favorites, @subjects, @owners =
      landing.values_at(:rising, :notable, :favorites, :subjects, :owners)
    load_packages(@rising, @notable, @favorites)
  end

  def ecosystems
    @query = params[:owner].is_a?(String) ? params[:owner].strip.first(120) : ""
    groups = @signals.owners.select { |owner, _| owner.include?(@query.downcase) }.to_a
    @pagy = Pagy.new(count: groups.size, page: browse_page, items: 30)
    @owners = groups.slice(@pagy.offset, @pagy.items)
  end

  def ecosystem
    @owner = params[:owner].downcase
    group = @signals.owners[@owner]
    return head :not_found unless group

    @owner_name = group.fetch(:name)
    ids = group.fetch(:ids)
    @member_count = ids.size
    @ecosystem = @signals.ecosystem(ids)
    @members = Package.where(id: ids).select(:id, :name, :slug).order(:name, :id)
    load_packages(*@ecosystem[:rankings], @ecosystem[:clusters], @ecosystem[:activity])
  end

  def topic
    @topic = @signals.topic(params[:slug])
    return head :not_found unless @topic

    @examples = @signals.examples(@topic[:ids])
    load_packages(*@topic[:rankings], @topic[:rising])
  end

  def weekly
    landing = @signals.landing(:weekly)
    @ending, @rising, @notable, @releases = landing.values_at(:ending, :rising, :notable, :releases)
    load_packages(@rising, @notable, @releases)
    respond_to do |format|
      format.html
      format.atom
    end
  end

  private

  def load_signals
    @snapshot = revision
    @signals = DiscoverySignals.new(@snapshot)
  end

  def load_packages(*lists)
    @packages = Package.where(id: lists.flatten.pluck(:id)).select(:id, :name, :slug).index_by(&:id)
  end
end
