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

class EquationImagesController < ApplicationController
  skip_before_action :require_user, only: :show

  def show
    @latex = params[:id]

    # Usually, the latex string is stored in the db double escaped.  By the
    # time the value gets here as `params[:id]` it has been unescaped once.
    # However if it was stored in the db single escaped, we need to re-escape
    # it here
    @latex = URI::DEFAULT_PARSER.escape(@latex) if @latex == URI::DEFAULT_PARSER.unescape(@latex)

    # This is nearly how we want it to pass it on to the next service, except
    # `+` signs are in tact. Since normally the `+` signifies a space and we
    # want the `+` signs for real, we need to encode them.
    @latex = @latex.gsub("+", "%2B")
    redirect_to Setting.get("equation_image_url", "http://latex.codecogs.com/svg.latex?") + @latex
  end
end
