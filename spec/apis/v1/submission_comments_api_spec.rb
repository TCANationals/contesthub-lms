# frozen_string_literal: true

#
# Copyright (C) 2011 - 2013 Instructure, Inc.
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

require_relative "../api_spec_helper"
require_relative "../file_uploads_spec_helper"

describe "Submissions Comment API", type: :request do
  def submission_with_comment
    course_with_student(active_all: true)
    teacher_in_course(course: @course, active_all: true)
    @assignment = @course.assignments.create!(
      title: "Test Assignment",
      description: "public stuff"
    )
    @student = @course.students.first
    @submission = @assignment.submissions.find_by(
      user: @student
    )
    @comment = @submission.submission_comments.create!(
      comment: "Hello world!",
      author: @teacher
    )
  end

  describe "#create_file" do
    before :once do
      teacher_in_course active_all: true
      student_in_course active_all: true
      @assignment = @course.assignments.create! name: "blah",
                                                submission_types: "online_upload"
    end

    it_behaves_like "file uploads api"
    def has_query_exemption?
      true
    end

    def preflight(preflight_params)
      api_call :post,
               "/api/v1/courses/#{@course.id}/assignments/#{@assignment.id}/submissions/#{@student.id}/comments/files",
               { controller: "submission_comments_api",
                 action: "create_file",
                 format: "json",
                 course_id: @course.to_param,
                 assignment_id: @assignment.to_param,
                 user_id: @student.to_param },
               preflight_params
    end

    it "checks permissions" do
      orig_course = @course
      course_with_student active_all: true
      @course = orig_course
      raw_api_call :post,
                   "/api/v1/courses/#{@course.id}/assignments/#{@assignment.id}/submissions/#{@student.id}/comments/files",
                   { controller: "submission_comments_api",
                     action: "create_file",
                     format: "json",
                     course_id: @course.to_param,
                     assignment_id: @assignment.to_param,
                     user_id: @student.to_param },
                   name: "whatever"
      expect(response).not_to be_successful
    end

    it "checks permissions for an assignment with a type of no submission and with the Assignment Enhancement - Student flag enabled" do
      @assignment = @course.assignments.create! name: "Hello",
                                                submission_types: "none"
      @course.enable_feature!(:assignments_2_student)
      preflight(name: "Hello World")
      expect(response).to be_successful
    end

    it "checks permissions for an assignment with a type of not_graded submission and with the Assignment Enhancement - Student flag enabled" do
      @assignment = @course.assignments.create! name: "Hello",
                                                submission_types: "not_graded"
      @course.enable_feature!(:assignments_2_student)
      preflight(name: "Hello World")
      expect(response).to be_successful
    end

    it "checks permissions for an assignment in a limited access account" do
      @course.account.root_account.enable_feature!(:allow_limited_access_for_students)
      @course.account.settings[:enable_limited_access_for_students] = true
      @course.account.save!
      preflight(name: "Hello World")
      assert_forbidden
    end

    it "creates an attachment with the right the user_id" do
      preflight(name: "blah blah blah")
      expect(response).to be_successful
      a = @assignment.attachments.first
      expect(a).not_to be_nil
      expect(a.user_id).to eq @user.id
    end
  end

  describe "#update" do
    before :once do
      submission_with_comment
    end

    context "user does not have the permission to edit the comment" do
      it "does not edit the submission comment" do
        @user = @student
        api_call(:put,
                 "/api/v1/courses/#{@course.id}/assignments/#{@assignment.id}/submissions/#{@student.id}/comments/#{@comment.id}",
                 {
                   controller: "submission_comments_api",
                   action: "update",
                   format: "json",
                   course_id: @course.id.to_s,
                   assignment_id: @assignment.id.to_s,
                   user_id: @student.id.to_s,
                   id: @comment.to_param
                 },
                 {
                   comment: "Goodbye world!"
                 },
                 {},
                 { expected_status: 403 })
        expect(@comment.reload.comment).to eq("Hello world!")
      end
    end

    context "user has permission to edit the comment" do
      it "edits the submission comment" do
        api_call(:put,
                 "/api/v1/courses/#{@course.id}/assignments/#{@assignment.id}/submissions/#{@student.id}/comments/#{@comment.id}",
                 {
                   controller: "submission_comments_api",
                   action: "update",
                   format: "json",
                   course_id: @course.id.to_s,
                   assignment_id: @assignment.id.to_s,
                   user_id: @student.id.to_s,
                   id: @comment.to_param
                 },
                 {
                   comment: "Goodbye world!"
                 },
                 {},
                 { expected_status: 200 })
        expect(@comment.reload.comment).to eq("Goodbye world!")
      end
    end
  end

  describe "#destroy" do
    before :once do
      submission_with_comment
    end

    context "user does not have the permission to delete the comment" do
      it "does not delete the submission comment" do
        @user = @student
        api_call(:delete,
                 "/api/v1/courses/#{@course.id}/assignments/#{@assignment.id}/submissions/#{@student.id}/comments/#{@comment.id}",
                 {
                   controller: "submission_comments_api",
                   action: "destroy",
                   format: "json",
                   course_id: @course.id.to_s,
                   assignment_id: @assignment.id.to_s,
                   user_id: @student.id.to_s,
                   id: @comment.to_param
                 },
                 {},
                 {},
                 { expected_status: 403 })
        expect(@submission.reload.submission_comments.length).to eq(1)
      end
    end

    context "user has permission to delete the comment" do
      it "deletes the submission comment" do
        api_call(:delete,
                 "/api/v1/courses/#{@course.id}/assignments/#{@assignment.id}/submissions/#{@student.id}/comments/#{@comment.id}",
                 {
                   controller: "submission_comments_api",
                   action: "destroy",
                   format: "json",
                   course_id: @course.id.to_s,
                   assignment_id: @assignment.id.to_s,
                   user_id: @student.id.to_s,
                   id: @comment.to_param
                 },
                 {},
                 {},
                 { expected_status: 200 })
        expect(@submission.reload.submission_comments).to be_empty
      end
    end
  end
end
