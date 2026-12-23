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

describe SupportHelpers::Fixer do
  describe "#job_id" do
    it "generates a unique id" do
      fixer1 = SupportHelpers::Fixer.new("email")
      fixer2 = SupportHelpers::Fixer.new("email")
      expect(fixer1.job_id).not_to eq(fixer2.job_id)
    end
  end

  describe "#fixer_name" do
    it "returns the fixer class name and job id" do
      fixer = SupportHelpers::Fixer.new("email")
      expect(fixer.fixer_name).to eq "Fixer ##{fixer.job_id}"
    end
  end

  describe "#monitor_and_fix" do
    it "propagates the original failure without emailing the backtrace" do
      fixer = SupportHelpers::Fixer.new("email")
      expect(Mailer).not_to receive(:create_message)
      expect { fixer.monitor_and_fix }.to raise_error("SupportHelpers::Fixer must implement #fix")
    end
  end
end
