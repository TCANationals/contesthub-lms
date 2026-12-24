# frozen_string_literal: true

#
# Copyright (C) 2016 - present Instructure, Inc.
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

describe Latex::MathMl do
  subject(:math_ml) do
    Latex::MathMl.new(latex:)
  end

  let(:latex) do
    '\sqrt{25}+12^{12}'
  end

  describe "#parse" do
    it "delegates to Ritex::Parser" do
      expect_any_instance_of(Ritex::Parser).to receive(:parse).once
      math_ml.parse
    end
  end
end
