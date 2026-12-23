# frozen_string_literal: true

#
# Copyright (C) 2015 - present Instructure, Inc.
#
# This file is part of Canvas.
#
# Canvas is free software: you can redistribute it and/or modify it under
# the terms of the GNU Affero General Public License as published by the Free
# Software Foundation, version 3 of the License.
#
# Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
# WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
# A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
# details.
#
# You should have received a copy of the GNU Affero General Public License along
# with this program. If not, see <http://www.gnu.org/licenses/>.

require_relative "../common"

describe "brandableCss JS integration specs" do
  include_context "in-process server selenium tests"

  it "sets ENV.asset_host correctly" do
    expect(Canvas::Cdn.config).to receive(:host).at_least(:once).and_return(app_url)
    get "/login/canvas"
    expect(driver.execute_script("return ENV.ASSET_HOST")).to eq(app_url)
  end

  it "sets ENV.locale_translation_file correctly" do
    expect(Canvas::Cdn.config).to receive(:host).at_least(:once).and_return(app_url)
    get "/login/canvas"
    expect(driver.execute_script("return ENV.LOCALE_TRANSLATION_FILE")).to include("javascripts/translations/en")
  end

end