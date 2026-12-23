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

describe EnrollmentTypes do
  describe ".definitions" do
    it "returns enrollment type definitions" do
      definitions = EnrollmentTypes.definitions
      expect(definitions).to be_a(Hash)
      expect(definitions).to have_key("StudentEnrollment")
      expect(definitions).to have_key("TeacherEnrollment")
      expect(definitions).to have_key("TaEnrollment")
      expect(definitions).to have_key("DesignerEnrollment")
    end

    it "includes required fields for each enrollment type" do
      definitions = EnrollmentTypes.definitions
      definitions.each_value do |definition|
        expect(definition).to have_key(:base_role_name)
        expect(definition).to have_key(:name)
        expect(definition).to have_key(:label)
        expect(definition).to have_key(:plural_label)
        expect(definition[:label]).to respond_to(:call)
        expect(definition[:plural_label]).to respond_to(:call)
      end
    end
  end

  describe ".labels" do
    it "returns the singular and plural student labels" do
      student = EnrollmentTypes.labels.find { |label| label[:name] == "StudentEnrollment" }
      expect(student[:label].call).to eq("Student")
      expect(student[:plural_label].call).to eq("Students")
    end
  end
end
