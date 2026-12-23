# frozen_string_literal: true

#
# Copyright (C) 2014 - present Instructure, Inc.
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

require_relative "../../support/boolean_translator"

module GroupCategories
  describe Params do
    let(:param_options) do
      { boolean_translator: BooleanTranslator }
    end

    def build_params(args)
      Params.new(args, param_options)
    end

    it "delegates through properties that need no transformation" do
      params = build_params(name: "SomeName", group_limit: 42)
      expect(params.name).to eq "SomeName"
      expect(params.group_limit).to eq 42
    end

    describe "#create_group_count" do
      it "passes through the count parameter" do
        params = build_params(create_group_count: "3")
        expect(params.create_group_count).to eq 3
      end

      it "is nil when splitting groups is disabled" do
        params = build_params(split_groups: "0")
        expect(params.create_group_count).to be_nil
      end

      it "uses split_group_count when splitting by group count" do
        args = {
          split_groups: "1",
          split_group_count: "3",
          create_group_count: "2"
        }
        params = build_params(args)
        expect(params.create_group_count).to eq 3
      end

      it "defaults to the create group count if the split group count isnt set" do
        args = {
          split_groups: "1",
          create_group_count: "2"
        }
        params = build_params(args)
        expect(params.create_group_count).to eq 2
      end
    end

    describe "#create_group_member_count" do
      it "is nil if the option to split by member count was not selected" do
        params = build_params(split_groups: "1", create_group_member_count: "5")
        expect(params.create_group_member_count).to be_nil
      end

      it "passes on the parameter value" do
        params = build_params(split_groups: "2", create_group_member_count: "5")
        expect(params.create_group_member_count).to eq 5
      end
    end

    describe "#assign_unassigned_members" do
      it "is false if split groups arent set" do
        params = build_params(split_groups: "0")
        expect(params.assign_unassigned_members).to be(false)
      end

      it "is false if create_group_count is empty" do
        params = build_params(split_groups: "1",
                              create_group_count: nil,
                              split_group_count: nil)
        expect(params.assign_unassigned_members).to be(false)
      end

      it "is true with a split count" do
        params = build_params(split_groups: "1",
                              create_group_count: nil,
                              split_group_count: "3")
        expect(params.assign_unassigned_members).to be(true)
      end
    end
  end
end
