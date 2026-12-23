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

RSpec.describe DynamicSettings do
  before do
    allow(Rails).to receive(:root).and_return(Pathname.new(__dir__).join("fixtures"))
    ConfigFile.reset_cache
  end

  after { ConfigFile.reset_cache }

  describe ".find" do
    it "selects the current environment and defaults to config/canvas" do
      expect(described_class.find("example")[:host]).to eq("test.example")
      expect(described_class.find.for_prefix(:example)["host"]).to eq("test.example")
    end

    it "selects a different tree or service" do
      expect(described_class.find(tree: "private")[:token]).to eq("private-value")
      expect(described_class.find(:example, service: "other")[:host]).to eq("other.example")
      expect(described_class.find("keys", tree: :store)["current"]).to eq("seed")
    end

    it "returns nil for absent settings and trees" do
      expect(described_class.find("missing")[:host]).to be_nil
      expect(described_class.find(tree: :missing)[:token]).to be_nil
    end

    it "reads changed settings after the configuration cache is reset" do
      ConfigFile.stub("dynamic_settings", {}.with_indifferent_access)
      expect(described_class.find("example")[:host]).to be_nil
      ConfigFile.reset_cache
      expect(described_class.find("example")[:host]).to eq("test.example")
    end

    it "allows lookups when there is no settings file" do
      allow(Rails).to receive(:root).and_return(Pathname.new(__dir__))
      expect(described_class.find("example")[:host]).to be_nil
    end
  end
end
