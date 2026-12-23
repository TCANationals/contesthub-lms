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

describe MediaObject do
  before :once do
    course_factory
  end

  context "loading with legacy support" do
    it "loads by either media_id or old_media_id" do
      mo = MediaObject.create!(media_id: "0_abcdefgh", old_media_id: "1_01234567", context: @course)

      expect(MediaObject.by_media_id("0_abcdefgh").first).to eq mo
      expect(MediaObject.by_media_id("1_01234567").first).to eq mo
    end

    it "does not find an arbitrary MediaObject when given a nil id" do
      MediaObject.create!(media_id: "0_abcdefgh", context: @course)
      expect(MediaObject.by_media_id(nil).first).to be_nil
    end

    it "raises an error if someone tries to use find_by_media_id" do
      expect { MediaObject.find_by(media_id: "fjdksl") }.to raise_error("Do not look up MediaObjects by media_id - use the scope by_media_id instead to support migrated content.")
    end
  end

  describe ".guaranteed_title" do
    before :once do
      @mo = media_object_model
      @mo.title = nil
      @mo.user_entered_title = nil
    end

    it "returns 'Untitled' if there is no title" do
      expect(@mo.guaranteed_title).to eq "Untitled"
    end

    it "returns the title if available" do
      @mo.title = "The title"
      expect(@mo.guaranteed_title).to eq "The title"
    end

    it "returns the user_entered_title if available" do
      @mo.user_entered_title = "User title"
      expect(@mo.guaranteed_title).to eq "User title"
    end
  end

  describe "#attachments_by_media_id" do
    let(:recording) { media_object }

    it "returns attachments with the given media_id" do
      attachment = recording.attachment
      other_attachment = attachment_model(media_entry_id: recording.media_id)
      attachment_model(media_entry_id: "something else")
      expect(recording.attachments_by_media_id).to match_array([attachment, other_attachment])
    end

    it "returns soft-deleted attachments with the given media_id" do
      attachment = recording.attachment
      attachment.destroy
      other_attachment = attachment_model(media_entry_id: recording.media_id)
      attachment_model(media_entry_id: "something else")
      expect(recording.attachments_by_media_id).to match_array([attachment, other_attachment])
    end
  end
  it "registers the original recording without contacting a transcoder" do
    file = attachment_model(context: @course, uploaded_data: stub_file_data("voice.webm", "audio", "audio/webm"))
    expect(file.media_object.media_type).to eq "audio"
    expect(file.media_object.media_sources.first).to include(url: "/media_attachments/#{file.id}/redirect", content_type: "audio/webm")
  end
end