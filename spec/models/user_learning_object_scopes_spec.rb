# frozen_string_literal: true

#
# Copyright (C) 2018 - present Instructure, Inc.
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

describe UserLearningObjectScopes do
  describe "assignments_visible_in_course" do
    before do
      @teacher_enrollment = course_with_teacher(active_course: true)
      @course_section = @course.course_sections.create
      @student1 = User.create
      @student2 = User.create
      @student3 = User.create
      @assignment = Assignment.create!(title: "title", context: @course, only_visible_to_overrides: true)
      @unpublished_assignment = Assignment.create!(title: "title", context: @course, only_visible_to_overrides: false)
      @unpublished_assignment.unpublish
      @course.enroll_student(@student2, enrollment_state: "active")
      @section = @course.course_sections.create!(name: "test section")
      student_in_section(@section, user: @student1)
      create_section_override_for_assignment(@assignment, { course_section: @section })
      @course.reload
    end

    context "as student" do
      it "returns assignments only when a student has overrides" do
        expect(@student1.assignments_visible_in_course(@course)).to include @assignment
        expect(@student2.assignments_visible_in_course(@course)).not_to include @assignment
        expect(@student1.assignments_visible_in_course(@course)).not_to include @unpublished_assignment
      end
    end

    context "as teacher" do
      it "returns all assignments" do
        expect(@teacher_enrollment.user.assignments_visible_in_course(@course)).to include @assignment
        expect(@teacher_enrollment.user.assignments_visible_in_course(@course)).to include @unpublished_assignment
      end
    end
  end
end
