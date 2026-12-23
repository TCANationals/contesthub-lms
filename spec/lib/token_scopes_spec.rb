# frozen_string_literal: true

#
# Copyright (C) 2018 - present Instructure, Inc.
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

describe TokenScopes do
  describe ".api_routes" do
    it "exposes the classic quizzes API without the external quiz service" do
      paths = TokenScopes.api_routes.pluck(:path)
      expect(paths).to include("/api/v1/courses/:course_id/quizzes")
      expect(paths.grep(%r{^/api/quiz/v1/})).to be_empty
    end
  end

  describe ".all_scopes" do
    describe "generated_scopes" do
      let(:generated_scopes) { TokenScopes.all_scopes }

      it "formats the scopes with url:http_verb|api_path and url:http|file_access_path" do
        generated_scopes.each do |scope|
          regex = %r{^url:(?:GET|OPTIONS|POST|PUT|PATCH|DELETE)\|/(api/.+|.+/download|.+/preview)$}
          expect(regex =~ scope).not_to be_nil
        end
      end

      it "does not include the optional format part of the route path" do
        generated_scopes.each do |scope|
          expect(scope.include?("(.:format)")).to be false
        end
      end

      it "does not include the optional type part of the route path" do
        generated_scopes.each do |scope|
          expect(scope.include?("(.:type)")).to be false
        end
      end
    end
  end
end
