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

describe "assignments/show" do
  it "renders" do
    course_with_teacher(active_all: true)
    view_context(@course, @user)
    g = @course.assignment_groups.create!(name: "some group")
    a = @course.assignments.create!(title: "some assignment")
    a.assignment_group_id = g.id
    a.save!
    assign(:assignment, a)
    assign(:assignment_groups, [g])
    assign(:current_user_rubrics, [])
    render "assignments/show"
    expect(response).not_to be_nil # have_tag()
    # for an assignment with no content
    expect(rendered).to include "No additional details were added for this assignment."
    expect(response).not_to have_tag(".assignment_header")
  end

  context "future locked assignments" do
    it "renders locked future assignments" do
      course_with_student(active_all: true)
      view_context(@course, @user)
      g = @course.assignment_groups.create!(name: "some group")
      a = @course.assignments.create!(title: "some assignment")
      a.assignment_group_id = g.id
      a.save!
      a.lock_at = 1.week.from_now
      a.due_at = 3.weeks.from_now
      a.unlock_at = 2.weeks.from_now
      assign(:assignment, a)
      assign(:assignment_groups, [g])
      assign(:current_user_rubrics, [])
      locked = a.locked_for?(@user, check_policies: true, deep_check_if_needed: true)
      assign(:show_locked_page, locked)

      render "assignments/show"

      expect(response).not_to be_nil # have_tag()
      expect(response).to have_tag(".assignment_header")
    end
  end

  it "renders webcam wrapper" do
    course_with_student(active_all: true)
    view_context(@course, @student)
    g = @course.assignment_groups.create!(name: "some group")
    a = @course.assignments.create!(title: "some assignment", submission_types: "online_upload")
    a.assignment_group_id = g.id
    a.save!
    assign(:assignment, a.overridden_for(@student))
    assign(:assignment_groups, [g])
    assign(:current_user_rubrics, [])
    allow(view).to receive_messages(show_confetti: false)
    render "assignments/show"
    expect(response).to have_tag(".attachment_wrapper")
  end

  context "confetti" do
    before do
      course_with_student(active_all: true)
      view_context(@course, @user)
      a = @course.assignments.create!(title: "Introduce Yourself")
      a.save!
      assign(:assignment, a.overridden_for(@user))
    end

    it "is rendered when 'show_confetti' is true" do
      allow(view).to receive_messages(show_confetti: true)
      render "assignments/show"
      expect(response).to render_template partial: "_confetti"
    end
  end
end
