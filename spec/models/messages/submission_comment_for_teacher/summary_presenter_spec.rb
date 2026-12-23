# frozen_string_literal: true

#
# Copyright (C) 2019 - present Instructure, Inc.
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

describe Messages::SubmissionCommentForTeacher::SummaryPresenter do
  let_once(:course) { course_model(name: "MATH-101") }
  let_once(:teacher) { course_with_teacher(course:, active_all: true).user }
  let_once(:submitter) do
    course_with_user("StudentEnrollment", course:, name: "Adam Jones", active_all: true).user
  end
  let_once(:commenter) do
    course_with_user("StudentEnrollment", course:, name: "Betty Ford", active_all: true).user
  end

  let(:assignment) { course.assignments.create!(name: "Introductions", due_at: 1.day.ago) }
  let(:submission) { assignment.submit_homework(submitter) }
  let(:submission_comment) { submission.add_comment(author: commenter, comment: "Looks good!") }

  describe "Presenter instance" do
    let(:message) { Message.new(context: submission_comment, user: teacher) }
    let(:presenter) { Messages::SubmissionCommentForTeacher::SummaryPresenter.new(message) }

    it "#body includes the name of the submitter" do
      expect(presenter.body).to include("Adam Jones")
    end

    it "#body includes the name of the comment author" do
      expect(presenter.body).to include("Betty Ford")
    end

    it "#link is a url for the submission" do
      expect(presenter.link).to eql(
        message.course_assignment_submission_url(course, assignment, submission.user_id)
      )
    end

    it "#subject includes the name of the submitter" do
      expect(presenter.subject).to include("Adam Jones")
    end
  end

  describe "generated message" do
    let(:message) { generate_message("Submission Comment For Teacher", :summary, submission_comment, {}) }

    it "#body includes the name of the submitter" do
      expect(message.body).to include("Adam Jones")
    end

    it "#body includes the name of the comment author" do
      expect(message.body).to include("Betty Ford")
    end

    it "#subject includes the name of the submitter" do
      expect(message.subject).to include("Adam Jones")
    end

    it "#url is a url for the submission" do
      expect(message.url).to eql(
        message.course_assignment_submission_url(course, assignment, submission.user_id)
      )
    end
  end
end
