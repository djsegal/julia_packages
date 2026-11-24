class UiController < ActionController::Base
  def show
    response.set_header("X-Robots-Tag", "noindex")
    response.set_header("Cache-Control", "no-store")
    render "components/reference", layout: false
  end
end
