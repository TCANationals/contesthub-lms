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

module Messages
  describe NameHelper do
    let(:course) { instance_double(Course, account_membership_allows: false) }
    let(:author) { instance_double(User, short_name: "Author Name") }
    let(:user) { instance_double(User, short_name: "User Name") }
    let(:message_recipient) { instance_double(User) }
    let(:assignment) { instance_double(Assignment, context: course) }
    let(:submission) { instance_double(Submission, assignment:, user:) }

    def asset_for(notification_name, a)
      NameHelper.new(
        asset: a,
        message_recipient:,
        notification_name:
      )
    end

    describe "#reply_to_name" do
      it "is nil for notification types that dont have source users" do
        expect(asset_for("Nonsense", submission).reply_to_name).to be_nil
      end

      it "uses the user name for messages belonging to users" do
        expect(asset_for("Assignment Submitted", submission).reply_to_name).to eq "User Name via Canvas Notifications"
      end
    end

    describe "#from_name" do
      it "is nil for notification types that dont have source users" do
        expect(asset_for("Nonsense", submission).from_name).to be_nil
      end
      it "is nil for missing asset" do
        expect(asset_for("Submission Comment", nil).from_name).to be_nil
      end

      it "uses the user name for messages belonging to users" do
        expect(asset_for("Assignment Resubmitted", submission).from_name).to eq "User Name"
      end

      it "returns the author's name when the message recipient is the author" do
        asset2 = instance_double(SubmissionComment, author:, submission:, can_read_author?: true)
        from_name = NameHelper.new(
          asset: asset2,
          message_recipient: author,
          notification_name: "Submission Comment"
        ).from_name
        expect(from_name).to eq "Author Name"
      end
    end

    describe "anonymized notifications" do
      let(:anon_comment) { instance_double(SubmissionComment, author:, recipient: user, submission:, can_read_author?: false) }

      it "hides a comment author when the recipient lacks permission" do
        expect(asset_for("Submission Comment For Teacher", anon_comment).from_name).to eq "Anonymous User"
      end
    end
  end
end
