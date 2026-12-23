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
#

require_relative "../graphql_spec_helper"

describe Types::MediaObjectType do
  before(:once) do
    student_in_course(active_all: true)
    teacher_in_course(active_all: true)

    @media_object = media_object(
      user: @teacher
    )
  end

  let(:media_object_type) { GraphQLTypeTester.new(@media_object, current_user: @teacher) }

  context "with a valid media object" do
    def resolve_media_object_field(field, current_user: @teacher, request: nil)
      media_object_type.resolve(field, current_user:, request:)
    end

    [
      ["canAddCaptions", true],
      ["mediaType", "video"],
      ["title", "media_title"],
    ].each do |key, value|
      it "returns the correct #{key} for the media object" do
        expect(resolve_media_object_field(key)).to eq(value)
      end
    end

    it "returns only local sources" do
      expect(resolve_media_object_field("mediaSources { url }")).to eq(["/media_attachments/#{@media_object.attachment_id}/redirect"])
    end

    it "returns the correct media tracks for the media object" do
      @media_object.media_tracks.create!(kind: "subtitles", locale: "en", content: "blah")
      expect(resolve_media_object_field("mediaTracks { content }")).to eq(["blah"])
    end

    it "returns an empty list if there are no media tracks" do
      expect(resolve_media_object_field("mediaTracks { content }")).to eq([])
    end

    it "returns workflow_state for media tracks" do
      @media_object.media_tracks.create!(kind: "subtitles", locale: "en", content: "blah")
      expect(resolve_media_object_field("mediaTracks { workflowState }")).to eq(["ready"])
    end

    it "returns nil when presented with an unrecognized media type" do
      @media_object.media_type = "fakemediatype"
      @media_object.save!

      expect(resolve_media_object_field("mediaType")).to be_nil
    end

    it "checks permissions on canAddCaptions" do
      expect(resolve_media_object_field("canAddCaptions", current_user: @student)).to be(false)
    end

    it "returns media download url" do
      mock_request = instance_double(ActionDispatch::Request,
                                     host_with_port: "test.example.com",
                                     protocol: "https://")
      media_download_url = resolve_media_object_field("mediaDownloadUrl", request: mock_request)

      expect(media_download_url).to include("/download?download_frd=1")
      expect(media_download_url).to include("https://test.example.com")
    end

    it "hides the entire recording when its attachment is missing" do
      @media_object.update!(attachment: nil)
      expect { resolve_media_object_field("mediaDownloadUrl") }
        .to raise_error(GraphQLTypeTester::Error, /MediaObject was hidden/)
    end

    it "returns nil for media download url if request is not defined" do
      expect(resolve_media_object_field("mediaDownloadUrl")).to be_nil
    end

    it "returns nil for media download url if request is defined but host_with_port is missing" do
      mock_request = instance_double(ActionDispatch::Request,
                                     host_with_port: nil,
                                     protocol: "https://")
      media_download_url = resolve_media_object_field("mediaDownloadUrl", request: mock_request)

      expect(media_download_url).to be_nil
    end

    it "returns nil for media download url if request is defined but protocol is missing" do
      mock_request = instance_double(ActionDispatch::Request,
                                     host_with_port: "test.example.com",
                                     protocol: nil)
      media_download_url = resolve_media_object_field("mediaDownloadUrl", request: mock_request)

      expect(media_download_url).to be_nil
    end
  end
end
