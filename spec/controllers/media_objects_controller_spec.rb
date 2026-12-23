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

describe MediaObjectsController do
  render_views

  before do
    course_with_teacher(active_all: true)
    @file = attachment_model(context: @course, user: @teacher, uploaded_data: stub_file_data("lecture.mp4", "video", "video/mp4"))
    user_session(@teacher)
  end

  it "serves HTML5 playback and caption links for the authorized file, ignoring a supplied source" do
    track = @file.media_tracks.create!(media_object: @file.media_object, locale: "en", kind: "subtitles", content: "WEBVTT")
    get :iframe_media_player, params: { attachment_id: @file.id, mediahref: "https://example.org/movie.mp4" }
    player = Nokogiri::HTML5(response.body).at_css("video[controls]")
    expect(player["src"]).to eq media_attachment_redirect_path(@file)
    expect(player.at_css("track[srclang='en']")["src"]).to eq show_media_attachment_tracks_path(@file, track)
    expect(response.body).not_to include("example.org")
  end

  it "supports authorized byte-range requests for seeking" do
    request.headers["Range"] = "bytes=1-3"
    get :media_object_redirect, params: { attachment_id: @file.id }
    expect(response).to have_http_status(:partial_content)
    expect(response.headers["Content-Range"]).to eq "bytes 1-3/5"
    expect(response.body.to_a.join).to eq "ide"
  end

  it "does not let an unrelated user substitute an authorized attachment for a private object" do
    stranger = user_factory(active_all: true)
    user_session(stranger)
    other = media_object(context: stranger, user: stranger)
    get :show, params: { media_object_id: @file.media_entry_id, attachment_id: other.attachment_id, verifier: @file.uuid }
    expect(response).not_to be_successful
  end

  it "denies playback even with the private file's verifier" do
    user_session(user_factory(active_all: true))
    get :media_object_redirect, params: { attachment_id: @file.id, verifier: @file.uuid }
    expect(response).not_to be_successful
    expect(response.headers["Location"]).to be_nil
  end
end
