# frozen_string_literal: true

#
# Copyright (C) 2025 - present Instructure, Inc.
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
#

module Analyzers
  class BaseAnalyzer < GraphQL::Analysis::Analyzer
    protected

    def argument_value(node, visitor, argument)
      field_defn = visitor.field_definition
      arguments = visitor.arguments_for(node, field_defn)

      input = arguments[:input]
      unless input.respond_to?(:to_h)
        Rails.logger.warn("Base Analyzer: unable to process input")
        return
      end

      input.to_h[argument]
    end
  end
end
