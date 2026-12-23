# frozen_string_literal: true

#
# Copyright (C) 2011 - present Instructure, Inc.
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

# @API Search

class SearchController < ApplicationController
  before_action :get_context

  def rubrics
    contexts = begin
      @current_user.management_contexts
    rescue
      []
    end
    res = []
    contexts.each do |context|
      res += begin
        context.rubrics
      rescue
        []
      end
    end
    res += Rubric.publicly_reusable.matching(params[:q])
    res = res.select { |r| r.title.downcase.match(params[:q].downcase) }
    render json: res
  end
end
