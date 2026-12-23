# frozen_string_literal: true

# Copyright (C) 2021 - present Instructure, Inc.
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

module DynamicSettings
  RSpec.describe PrefixProxy do
    subject(:proxy) { described_class.new({ enabled: false, nested: { count: 42 } }) }

    it "distinguishes false from a missing key" do
      expect(proxy.fetch("enabled")).to eq("false")
      expect(proxy[:unknown]).to be_nil
    end

    it "reads nested settings without changing the original prefix" do
      expect(proxy.for_prefix("nested")[:count]).to eq("42")
      expect(proxy[:count]).to be_nil
    end

    it "allows lookups below missing prefixes" do
      expect(proxy.for_prefix(:missing).for_prefix(:nested)[:key]).to be_nil
    end
  end
end
