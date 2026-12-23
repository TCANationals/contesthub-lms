# frozen_string_literal: true

#
# Copyright (C) 2017 - present Instructure, Inc.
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

describe MediaTracksController do
  before do
    course_with_teacher(active_all: true)
    @file = attachment_model(context: @course, user: @teacher, uploaded_data: stub_file_data("lecture.mp4", "video", "video/mp4"))
    user_session(@teacher)
  end

  it "serves uploaded SRT as a native text track" do
    post :create, params: { attachment_id: @file.id, kind: "subtitles", locale: "fr", content: "1\n00:00:01,000 --> 00:00:02,000\nÉcoute" }
    track = @file.media_tracks.find_by!(locale: "fr")
    get :show, params: { attachment_id: @file.id, id: track.id }
    expect(response.media_type).to eq "text/vtt"
    expect(response.body).to include("WEBVTT", "00:00:01.000", "Écoute")
  end

  it "rejects active XML in place of subtitles" do
    post :create, params: { attachment_id: @file.id, kind: "subtitles", locale: "en", content: "<tt xml:lang='en'><img onerror='alert(1)'/></tt>" }
    expect(response).not_to be_successful
    expect(@file.media_tracks).to be_empty
  end

  it "does not disclose captions to an unrelated user" do
    track = @file.media_tracks.create!(media_object: @file.media_object, kind: "subtitles", locale: "en", content: "Private text")
    user_session(user_factory(active_all: true))
    get :show, params: { attachment_id: @file.id, id: track.id }
    expect(response).not_to be_successful
    expect(response.body).not_to include("Private text")
  end

  it "denies caption changes to viewers" do
    student_in_course(active_all: true)
    user_session(@student)
    post :create, params: { attachment_id: @file.id, kind: "subtitles", locale: "en", content: "not allowed" }
    expect(response).not_to be_successful
    expect(@file.media_tracks).to be_empty
  end
end
