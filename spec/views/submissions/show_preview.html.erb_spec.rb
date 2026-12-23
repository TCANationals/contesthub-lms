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

require_relative "../views_helper"

describe "submissions/show_preview" do
  it "renders" do
    course_with_student
    view_context
    a = @course.assignments.create!(title: "some assignment")
    assign(:assignment, a)
    assign(:submission, a.submit_homework(@user))
    render "submissions/show_preview"
    expect(response).not_to be_nil
  end
  it "renders a visible 'click here to view' link for media recording submissions" do
    course_with_student
    view_context
    a = @course.assignments.create!(title: "media assignment", submission_types: "media_recording")
    media_object(context: @user, user: @user, media_id: "1_abc12345")
    sub = a.submit_homework(@user, submission_type: "media_recording", media_comment_id: "1_abc12345", media_comment_type: "video")
    assign(:assignment, a)
    assign(:submission, sub)
    render "submissions/show_preview"
    link = Nokogiri::HTML5.fragment(response.body).at_css("a.play_media_recording_link")
    expect(link).not_to be_nil
    expect(link.text).to eq("click here to view.")
  end

  it "gives a user-friendly explanation why there's no preview" do
    course_with_student
    view_context
    a = @course.assignments.create!(title: "some assignment", submission_types: "on_paper")
    assign(:assignment, a)
    assign(:submission, a.submit_homework(@user))
    render "submissions/show_preview"
    expect(response.body).to match(/No Preview Available/)
  end

  context "when assignment involves private document preview" do
    before(:once) do
      course_with_student
    end

    before do
      @attachment = pdf_attachment_model(context: @student)
      view_context
    end

    it "renders a private document preview url that includes the submission id when assignment takes file uploads" do
      assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_upload")
      submission = assignment.submit_homework(@user, attachments: [@attachment])
      assign(:assignment, assignment)
      assign(:submission, submission)
      render template: "submissions/show_preview"
      expect(response.body.include?("submission_id=#{submission.id}")).to be true
    end

    it "renders multiple private document preview urls that do not have null attributes because of hash attribute deletions in code" do
      assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_upload")
      another_attachment = pdf_attachment_model(context: @student, filename: "second.pdf")
      submission = assignment.submit_homework(@user, attachments: [@attachment, another_attachment])
      assign(:assignment, assignment)
      assign(:submission, submission)
      render template: "submissions/show_preview"
      expect(Nokogiri::HTML5.fragment(response.body).css("[data-document_preview_url]").size).to eq(2)
    end

    it "renders an iframe with a src to the private preview when assignment is a student annotation" do
      assignment = @course.assignments.create!(
        annotatable_attachment: @attachment,
        submission_types: "student_annotation",
        title: "some assignment"
      )
      submission = assignment.submit_homework(
        @user,
        annotatable_attachment_id: @attachment.id,
        submission_type: "student_annotation"
      )
      assign(:assignment, assignment)
      assign(:submission, submission)
      render template: "submissions/show_preview"
      element = Nokogiri::HTML5.fragment(response.body).at_css("iframe.ef-file-preview-frame")

      aggregate_failures do
        expect(element).not_to be_nil
        expect(element["src"]).to match(%r{/private_documents/})
      end
    end
  end

  describe "media recording submissions" do
    it "renders data attributes with underscores for JavaScript compatibility" do
      course_with_student
      view_context
      assignment = @course.assignments.create!(title: "media assignment", submission_types: "media_recording")
      media_object(context: @user, user: @user, media_id: "test_media_id")
      submission = assignment.submit_homework(@user, submission_type: "media_recording", media_comment_id: "test_media_id", media_comment_type: "video")
      assign(:assignment, assignment)
      assign(:submission, submission)

      render "submissions/show_preview"

      # Verify data attributes use underscores (data-media_comment_id) not hyphens (data-media-comment-id)
      # This is required for the JavaScript thumbnail generation to find the media ID
      expect(response.body).to include('data-media_comment_id="test_media_id"')
      expect(response.body).to include('data-media_comment_type="video"')
      expect(response.body).to include('class="play_media_recording_link"')
    end
  end
end
