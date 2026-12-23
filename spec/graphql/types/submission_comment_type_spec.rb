# frozen_string_literal: true

#
# Copyright (C) 2019 - present Instructure, Inc.
#
# This file is part of Canvas.
#
# Canvas is free software: you can redistribute it and/or modify it under the
# terms of the GNU Affero General Public License as published by the Free
# Software Foundation, version 3 of the License.
#
# Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
# WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
# A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
# details.
#
# You should have received a copy of the GNU Affero General Public License
# along with this program.  If not, see <http://www.gnu.org/licenses/>.
#

require_relative "../graphql_spec_helper"

describe Types::SubmissionCommentType do
  before(:once) do
    # Create users with distinct names for better testing
    @student1 = User.create!(name: "Alice Student")
    @student2 = User.create!(name: "Bob Student")
    @teacher = User.create!(name: "Charlie Teacher")
    course_with_teacher(user: @teacher, active_all: true)
    @course.enroll_student(@student1, enrollment_state: :active)
    @course.enroll_student(@student2, enrollment_state: :active)
    @assignment = @course.assignments.create! name: "asdf", points_possible: 10
    @submission = @assignment.grade_student(@student1, score: 8, grader: @teacher)[0]
    @submission.update!(attempt: 2)
    @comment1 = @submission.add_comment(author: @student1, comment: "test", attempt: nil)
    @comment2 = @submission.add_comment(author: @student2, comment: "test2", attempt: 1)
    @comment3 = @submission.add_comment(author: @teacher, comment: "test3", attempt: 2)
    @submission_comments = @submission.submission_comments
  end

  let(:submission_type) { GraphQLTypeTester.new(@submission, current_user: @teacher) }

  it "returns the comments for the current attempt" do
    expect(
      submission_type.resolve("commentsConnection { nodes { _id }}")
    ).to eq [@comment3.id.to_s]
  end

  it "returns the draft state" do
    expect(
      submission_type.resolve("commentsConnection { nodes { draft }}")
    ).to eq [false]
  end

  describe "comment" do
    before(:once) do
      @submission2 = @assignment.grade_student(@student2, score: 8, grader: @teacher)[0]
      @html_comment = @submission2.add_comment(author: @student2, comment: "<div>html comment</div>", attempt: nil)
      @html_submission_comments = @submission2.submission_comments
    end

    let(:submission_type2) { GraphQLTypeTester.new(@submission2, current_user: @teacher) }

    it "comment does not include html tags" do
      expect(
        submission_type2.resolve("commentsConnection(filter: {allComments: true}) { nodes { comment }}").first
      ).to eq("html comment")
    end

    describe "html_comment" do
      it "preserves safe HTML tags" do
        expect(
          submission_type2.resolve("commentsConnection(filter: {allComments: true}) { nodes { htmlComment }}").first
        ).to eql("<div>html comment</div>")
      end

      it "strips script tags" do
        @submission2.add_comment(
          author: @student2,
          comment: "<script>alert('xss')</script>injected text",
          attempt: nil
        )
        result = GraphQLTypeTester.new(@submission2, current_user: @teacher).resolve(
          "commentsConnection(filter: {allComments: true}) { nodes { htmlComment }}"
        ).last
        expect(result).not_to include("<script>")
        expect(result).not_to include("alert")
      end

      it "strips event handler attributes" do
        @submission2.add_comment(
          author: @student2,
          comment: '<img src="x" onerror="alert(1)">',
          attempt: nil
        )
        result = GraphQLTypeTester.new(@submission2, current_user: @teacher).resolve(
          "commentsConnection(filter: {allComments: true}) { nodes { htmlComment }}"
        ).last
        expect(result).not_to include("onerror")
      end
    end

    it "does not throw an error for poorly formatted html" do
      @submission2.add_comment(
        author: @student2,
        comment: "<div>test invalid html comment</div></div>",
        attempt: nil
      )
      expect(
        submission_type2.resolve("commentsConnection(filter: {allComments: true}) { nodes { comment }}").last
      ).to eq("test invalid html comment")
    end
  end

  describe "Submission Comment Read" do
    it "returns the correct read state" do
      @assignment.post_submissions
      expect(
        submission_type.resolve("commentsConnection { nodes { read }}")
      ).to eq [false]
    end

    it "returns the correct read state when submission is read" do
      @submission.mark_read(@teacher)
      expect(
        submission_type.resolve("commentsConnection { nodes { read }}")
      ).to eq [true]
      expect(
        submission_type.resolve(
          "commentsConnection { nodes { read }}",
          current_user: @student1
        )
      ).to eq [false]
    end

    it "returns the correct read state when submission comment is read" do
      @comment3.mark_read!(@teacher)
      expect(
        submission_type.resolve("commentsConnection { nodes { read }}")
      ).to eq [true]
      expect(
        submission_type.resolve(
          "commentsConnection { nodes { read }}",
          current_user: @student1
        )
      ).to eq [false]
    end
  end

  it "returns all the comments if allComments is true" do
    expect(
      submission_type.resolve("commentsConnection(filter: {allComments: true}) { nodes { _id }}")
    ).to eq(@submission_comments.map { |s| s.id.to_s })
  end

  it "author is only available if you have :read_author permission" do
    expect(
      submission_type.resolve(
        "commentsConnection(filter: {allComments: true}) { nodes { author { _id }}}",
        current_user: @student1
      )
    ).to eq [@student1.id.to_s, nil, nil]
  end

  it "keeps the feedback text but not the judge's visible name" do
    expect(submission_type.resolve("commentsConnection { nodes { comment }}", current_user: @student1)).to eq ["test3"]
    expect(submission_type.resolve("commentsConnection { nodes { authorVisibleName }}", current_user: @student1)).to eq ["Anonymous User"]
    expect(submission_type.resolve("commentsConnection { nodes { authorVisibleName }}")).to eq [@teacher.short_name]
  end

  it "shows judge identities to another teacher" do
    colleague = @course.enroll_teacher(User.create!, enrollment_state: "active").user
    expect(submission_type.resolve("commentsConnection { nodes { author { _id } } }", current_user: colleague)).to eq [@teacher.id.to_s]
    expect(submission_type.resolve("commentsConnection { nodes { authorVisibleName } }", current_user: colleague)).to eq [@teacher.short_name]
  end

  describe "publishable" do
    before(:once) do
      @submission.add_comment(author: @teacher, comment: "draft comment", draft_comment: true, attempt: 2)
    end

    it "exposes publishable_for? on the comment" do
      results = submission_type.resolve("commentsConnection(includeDraftComments: true) { nodes { publishable }}")
      expect(results).to include(true)
    end

    it "returns no comments when current_user is nil" do
      unauthenticated_type = GraphQLTypeTester.new(@submission, current_user: nil)
      results = unauthenticated_type.resolve("commentsConnection(includeDraftComments: true) { nodes { publishable }}")
      expect(results).to be_nil
    end
  end

  it "returns an empty list if there are no attachments" do
    expect(
      submission_type.resolve(
        "commentsConnection(filter: {allComments: true}) { nodes { attachments { _id } }}"
      )
    ).to eq [[], [], []]
  end

  it "does not return attachments if they are not in the assignment" do
    a1 = attachment_model
    comment = @submission_comments[0]
    comment.attachments = [a1]
    comment.save!
    @submission.reload
    expect(
      submission_type.resolve(
        "commentsConnection(filter: {allComments: true}) { nodes { attachments { _id } }}"
      )
    ).to eq [[], [], []]
  end

  it "properly returns attachments if they are in the assignment" do
    a1 = attachment_model
    a2 = attachment_model
    @assignment.attachments << a1
    @assignment.attachments << a2
    comment = @submission_comments[0]
    comment.attachments = [a1, a2]
    comment.save!
    @submission.reload
    expect(
      submission_type.resolve(
        "commentsConnection(filter: {allComments: true}) { nodes { attachments { _id } }}"
      )
    ).to eq [[a1.id.to_s, a2.id.to_s], [], []]
  end

  it "handles multiple attachments in multiple comments" do
    a1 = attachment_model
    a2 = attachment_model
    a3 = attachment_model
    @assignment.attachments << a1
    @assignment.attachments << a2
    @assignment.attachments << a3

    comment1 = @submission_comments[0]
    comment1.attachments = [a1]
    comment1.save!

    comment2 = @submission_comments[1]
    comment2.attachments = [a2, a3]
    comment2.save!

    @submission.reload

    expect(
      submission_type.resolve(
        "commentsConnection(filter: {allComments: true}) { nodes { attachments { _id } }}"
      )
    ).to eq [[a1.id.to_s], [a2.id.to_s, a3.id.to_s], []]
  end

  describe "#media_object" do
    context "with no media object" do
      it "returns nil" do
        expect(submission_type.resolve(
                 'commentsConnection(filter: {allComments: true}) {
            nodes {
              mediaObject {
                title
              }
            }
          }'
               )).to eq([nil, nil, nil])
      end
    end

    context "with a valid media object" do
      before do
        @media_title = SecureRandom.hex
        @media_object = media_object(
          title: @media_title, context: @submission_comments[0].author, user: @submission_comments[0].author
        )
        @submission_comments[0].update!(
          media_comment_id: @media_object.media_id
        )
      end

      it "returns the media object for the comment" do
        expect(submission_type.resolve(
                 'commentsConnection(filter: {allComments: true}) {
            nodes {
              mediaObject {
                title
              }
            }
          }'
               )).to eq([@media_title, nil, nil])
      end
    end
  end

  describe "#attempt" do
    it "translates nil to zero" do
      expect(
        submission_type.resolve("commentsConnection(filter: {allComments: true}) { nodes { attempt }}")
      ).to eq [0, 1, 2]
    end
  end

  describe "#can_reply" do
    context "course account limits student access" do
      before(:once) do
        account = @submission.course.account
        account.settings[:enable_limited_access_for_students] = true
        account.save!
        account.root_account.enable_feature!(:allow_limited_access_for_students)
      end

      it "returns false for students" do
        expect(
          GraphQLTypeTester.new(@submission, current_user: @student1).resolve("commentsConnection(filter: {allComments: true}) { nodes { canReply }}")
        ).to eq [false, false, false]
      end

      it "returns true for teachers" do
        expect(
          submission_type.resolve("commentsConnection(filter: {allComments: true}) { nodes { canReply }}")
        ).to eq [true, true, true]
      end
    end

    context "course account does not limit student access" do
      it "returns true for students" do
        expect(
          GraphQLTypeTester.new(@submission, current_user: @student1).resolve("commentsConnection(filter: {allComments: true}) { nodes { canReply }}")
        ).to eq [true, true, true]
      end

      it "returns true for teachers" do
        expect(
          submission_type.resolve("commentsConnection(filter: {allComments: true}) { nodes { canReply }}")
        ).to eq [true, true, true]
      end
    end

    context "course is concluded" do
      before(:once) do
        @course.update!(conclude_at: "2019-01-01", restrict_enrollments_to_course_dates: true)
      end

      it "returns false" do
        expect(
          GraphQLTypeTester.new(@submission, current_user: @student1).resolve("commentsConnection(filter: {allComments: true}) { nodes { canReply }}")
        ).to eq [false, false, false]
      end
    end
  end
end
