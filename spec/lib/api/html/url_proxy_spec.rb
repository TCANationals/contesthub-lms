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
#

module Api
  module Html
    class StubUrlHelper
      include Rails.application.routes.url_helpers
    end

    describe UrlProxy do
      let(:context) do
        c = Course.new
        c.id = 1
        c
      end
      let(:proxy) { UrlProxy.new(StubUrlHelper.new, context, "example.com", "http") }

      describe "url helpers" do
        it "uses the protected media route" do
          expect(proxy.media_redirect_url("123")).to eq("http://example.com/media_objects/123/redirect")
        end

      end
      describe "#api_endpoint_info" do
        it "maps quizzes" do
          endpoint_info = proxy.api_endpoint_info("/courses/42/quizzes/24")
          expect(endpoint_info["data-api-returntype"]).to eq("Quiz")
          expect(endpoint_info["data-api-endpoint"]).to eq("http://example.com/api/v1/courses/42/quizzes/24")
        end

        it "maps course files" do
          endpoint_info = proxy.api_endpoint_info("/courses/1/files/230/preview")
          expect(endpoint_info["data-api-returntype"]).to eq("File")
          expect(endpoint_info["data-api-endpoint"]).to eq("http://example.com/api/v1/courses/1/files/230")

          endpoint_info = proxy.api_endpoint_info("/courses/1/files/230/download")
          expect(endpoint_info["data-api-returntype"]).to eq("File")
          expect(endpoint_info["data-api-endpoint"]).to eq("http://example.com/api/v1/courses/1/files/230")

          endpoint_info = proxy.api_endpoint_info("/courses/1/files/230?wrap=1")
          expect(endpoint_info["data-api-returntype"]).to eq("File")
          expect(endpoint_info["data-api-endpoint"]).to eq("http://example.com/api/v1/courses/1/files/230")
        end

        it "does not map folders" do
          endpoint_info = proxy.api_endpoint_info("/courses/1/files/folder/this_is_a_folder")
          expect(endpoint_info["data-api-returntype"]).to be_nil
          expect(endpoint_info["data-api-endpoint"]).to be_nil
        end

        it "maps user files" do
          endpoint_info = proxy.api_endpoint_info("/users/1/files/2?wrap=1")
          expect(endpoint_info["data-api-returntype"]).to eq("File")
          expect(endpoint_info["data-api-endpoint"]).to eq("http://example.com/api/v1/users/1/files/2")

          endpoint_info = proxy.api_endpoint_info("/users/1/files/2/preview")
          expect(endpoint_info["data-api-returntype"]).to eq("File")
          expect(endpoint_info["data-api-endpoint"]).to eq("http://example.com/api/v1/users/1/files/2")
        end

        it "maps group files" do
          endpoint_info = proxy.api_endpoint_info("/groups/1/files/2?wrap=1")
          expect(endpoint_info["data-api-returntype"]).to eq("File")
          expect(endpoint_info["data-api-endpoint"]).to eq("http://example.com/api/v1/groups/1/files/2")

          endpoint_info = proxy.api_endpoint_info("/groups/1/files/2/preview")
          expect(endpoint_info["data-api-returntype"]).to eq("File")
          expect(endpoint_info["data-api-endpoint"]).to eq("http://example.com/api/v1/groups/1/files/2")
        end

        it "maps root files" do
          endpoint_info = proxy.api_endpoint_info("/files/1")
          expect(endpoint_info["data-api-returntype"]).to eq("File")
          expect(endpoint_info["data-api-endpoint"]).to eq("http://example.com/api/v1/files/1")
        end

      end
    end
  end
end
