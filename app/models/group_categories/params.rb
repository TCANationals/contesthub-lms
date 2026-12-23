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

module GroupCategories
  Params = Struct.new(:name, :group_limit) do
    attr_reader :raw_params

    def initialize(args, opts = {})
      super(args[:name], args[:group_limit])
      @boolean_translator = opts.fetch(:boolean_translator) { Canvas::Plugin }
      @raw_params = args
    end

    def non_collaborative
      value_to_boolean raw_params[:non_collaborative]
    end

    def create_group_count
      return nil unless split_group_enabled?
      return nil if split_by_member_count_enabled?

      split_group_count
    end

    def create_group_member_count
      return nil if split_by_group_count_enabled?
      return nil unless split_group_enabled?

      raw_params[:create_group_member_count].to_i
    end

    def assign_unassigned_members
      return false unless split_group_enabled?

      if create_group_count
        create_group_count > 0
      elsif create_group_member_count
        create_group_member_count > 0
      else
        false
      end
    end

    def group_by_section
      value_to_boolean(raw_params[:group_by_section])
    end

    def assign_async
      value_to_boolean(raw_params[:assign_async])
    end

    private

    def value_to_boolean(value)
      @boolean_translator.value_to_boolean(value)
    end

    def split_group_enabled?
      raw_params[:split_groups] != "0"
    end

    def split_by_group_count_enabled?
      raw_params[:split_groups] == "1"
    end

    def split_by_member_count_enabled?
      raw_params[:split_groups] == "2"
    end

    def split_group_count
      if raw_params[:split_group_count]
        raw_params[:split_group_count].to_i
      else
        _create_group_count
      end
    end

    def _create_group_count
      raw_params[:create_group_count].to_i
    end
  end
end
