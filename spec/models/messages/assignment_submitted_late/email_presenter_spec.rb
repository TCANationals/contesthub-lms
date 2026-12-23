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

describe Messages::AssignmentSubmittedLate::EmailPresenter do
  let(:course) { course_model(name: "MATH-101") }
  let(:assignment) { course.assignments.create!(name: "Introductions", due_at: 1.day.ago) }
  let(:teacher) { course_with_teacher(course:, active_all: true).user }

  let(:student) do
    course_with_user("StudentEnrollment", course:, name: "Adam Jones", active_all: true).user
  end
  let(:submission) do
    @submission = assignment.submit_homework(student)
    assignment.grade_student(student, grade: 5, grader: teacher)
    @submission.reload
  end

  describe "Presenter instance" do
    let(:message) { Message.new(context: submission, user: teacher) }
    let(:presenter) { Messages::AssignmentSubmittedLate::EmailPresenter.new(message) }

    it "#body includes the name of the student" do
      expect(presenter.body).to include("Adam Jones")
    end

    it "#link is a url for the submission" do
      expect(presenter.link).to eql(
        message.course_assignment_submission_url(course, assignment, submission.user_id)
      )
    end

    it "#subject includes the name of the student" do
      expect(presenter.subject).to include("Adam Jones")
    end
  end

  describe "HTML message" do
    let(:message) { generate_message(:assignment_submitted_late, :email, submission, {}) }
    let(:presenter) do
      msg = Message.new(context: submission, user: teacher)
      Messages::AssignmentSubmittedLate::EmailPresenter.new(msg)
    end

    it "#html_body includes the name of the student" do
      expect(message.html_body).to include("Adam Jones")
    end

    it "#html_body includes a link for the submission" do
      expect(message.html_body).to include(presenter.link)
    end

    it "#subject includes the name of the student" do
      expect(message.subject).to include("Adam Jones")
    end
  end

  describe "Plain Text message" do
    let(:message) { generate_message(:assignment_submitted_late, :email, submission, {}) }
    let(:presenter) do
      msg = Message.new(context: submission, user: teacher)
      Messages::AssignmentSubmittedLate::EmailPresenter.new(msg)
    end

    it "#body includes the name of the student" do
      expect(message.body).to include("Adam Jones")
    end

    it "#body includes a link for the submission" do
      expect(message.body).to include(presenter.link)
    end

    it "#subject includes the name of the student" do
      expect(message.subject).to include("Adam Jones")
    end
  end
end
