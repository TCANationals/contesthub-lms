# frozen_string_literal: true

namespace :css do
  task :defaults do
    require "action_view/helpers"
    require "canvas/cdn/revved_asset_urls"
    require "brandable_css"
    ActionView::Base.include(Canvas::Cdn::RevvedAssetUrls)
    BrandableCSS.save_default_files!
  end

  task compile: :defaults do
    system("yarn run build:css")
    raise "error running brandable_css" unless $?.success?
  end
end
