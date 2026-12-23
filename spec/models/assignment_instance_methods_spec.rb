# frozen_string_literal: true

#
# Copyright (C) 2022 - present Instructure, Inc.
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

describe Assignment do
  describe "asset strings" do
    it "can be found via asset string" do
      course = Course.create!
      assignment = course.assignments.create!
      expect(ActiveRecord::Base.find_by_asset_string(assignment.asset_string)).to eq assignment
    end
  end

  describe "cross-shard" do
    specs_require_sharding
    before(:once) do
      @shard1.activate do
        @cross_shard_student = User.create!
      end

      @shard2.activate do
        account = @account = Account.create!
        @course2 = Course.create!(account:, workflow_state: "available")
        @teacher = course_with_teacher(active_all: true, course: @course2).user
        @student1 = student_in_course(active_all: true).user
        @student2 = student_in_course(active_all: true).user
        @student3 = student_in_course(active_all: true).user
        @course2.enroll_student(@cross_shard_student, enrollment_state: "active")

        @assignment = @course2.assignments.create(points_possible: 100)
        @assignment.submit_homework @student1, body: "EHLO"
        @assignment.submit_homework @student2, body: "EHLO"
        @assignment.submit_homework @cross_shard_student, body: "EHLO_cross"
        @assignment.grade_student @student1, score: 99, grader: @teacher
        @assignment.grade_student(@cross_shard_student, grade: 9, grader: @teacher)
      end
    end

    it "returns all representatives with assignment overrides" do
      # we could spec some examples, but this way it works for any overrides.
      allow_any_instance_of(AbstractAssignment).to receive(:differentiated_assignments_applies?).and_return(true)
      @shard1.activate do
        expect(Assignment.find(@assignment.global_id).representatives(user: @teacher).map(&:id).sort).to match([@cross_shard_student.id, @student1.global_id, @student2.global_id, @student3.global_id].sort)
      end
    end
  end

  describe "serialization" do
    before do
      course = Course.create!
      @assignment = course.assignments.create!
    end

    it "uses assignment as the root key for as_json" do
      expect(@assignment.as_json).to have_key "assignment"
    end

    it "uses assignment as the root key for to_json" do
      expect(JSON.parse(@assignment.to_json)).to have_key "assignment"
    end
  end

  describe "unsupported_in_speedgrader_2?" do
    before do
      @course = Course.create!
      course_with_student(course: @course, active_all: true)
    end

    context "based on submission types" do
      it "allows dynamically dropping support for particular assignment types" do
        a = @course.assignments.create!(submission_types: "online_upload")

        expect { Setting.set("submission_types_unsupported_in_sg2", "online_upload") }.to change {
          a.unsupported_in_speedgrader_2?
        }.from(false).to(true)
      end

      it "for assignments with multiple types, does not support that assignment if any of its types are unsupported" do
        a = @course.assignments.create!(submission_types: "online_text_entry,online_upload")

        expect { Setting.set("submission_types_unsupported_in_sg2", "online_upload") }.to change {
          a.unsupported_in_speedgrader_2?
        }.from(false).to(true)
      end

      it "continues to support assignment types not specified in the Setting" do
        a = @course.assignments.create!(submission_types: "online_upload")

        expect { Setting.set("submission_types_unsupported_in_sg2", "online_text_entry") }.not_to change {
          a.unsupported_in_speedgrader_2?
        }.from(false)
      end

      it "ignores leading/trailing spaces in the Setting value" do
        a = @course.assignments.create!(submission_types: "online_upload")

        expect { Setting.set("submission_types_unsupported_in_sg2", " online_upload  ") }.to change {
          a.unsupported_in_speedgrader_2?
        }.from(false).to(true)
      end
    end

    context "based on grading type" do
      it "allows dynamically dropping support for particular grading types" do
        a = @course.assignments.create!(submission_types: "online_text_entry", grading_type: "letter_grade")

        expect { Setting.set("grading_types_unsupported_in_sg2", "letter_grade") }.to change {
          a.unsupported_in_speedgrader_2?
        }.from(false).to(true)
      end

      it "continues to support grading types not specified in the Setting" do
        a = @course.assignments.create!(submission_types: "online_text_entry", grading_type: "points")

        expect { Setting.set("grading_types_unsupported_in_sg2", "letter_grade") }.not_to change {
          a.unsupported_in_speedgrader_2?
        }.from(false)
      end

      it "ignores leading/trailing spaces in the Setting value" do
        a = @course.assignments.create!(submission_types: "online_text_entry", grading_type: "letter_grade")

        expect { Setting.set("grading_types_unsupported_in_sg2", " letter_grade ") }.to change {
          a.unsupported_in_speedgrader_2?
        }.from(false).to(true)
      end
    end

    context "based on features" do
      it "allows dynamically dropping support for group assignments" do
        group_category = @course.group_categories.create!(name: "My Group Category")
        a = @course.assignments.create!(group_category:)
        expect do
          Setting.set("assignment_features_unsupported_in_sg2", "group")
        end.to change { a.unsupported_in_speedgrader_2? }.from(false).to(true)
      end

      it "allows dynamically dropping support for group assignments graded as group" do
        group_category = @course.group_categories.create!(name: "My Group Category")
        group_grade = @course.assignments.create!(group_category:, grade_group_students_individually: false)
        individual_grade = @course.assignments.create!(group_category:, grade_group_students_individually: true)
        expect do
          Setting.set("assignment_features_unsupported_in_sg2", "group_graded_group")
        end.to change { [group_grade.unsupported_in_speedgrader_2?, individual_grade.unsupported_in_speedgrader_2?] }.from([false, false]).to([true, false])
      end

      it "allows dynamically dropping support for group assignments graded individually" do
        group_category = @course.group_categories.create!(name: "My Group Category")
        group_grade = @course.assignments.create!(group_category:, grade_group_students_individually: false)
        individual_grade = @course.assignments.create!(group_category:, grade_group_students_individually: true)
        expect do
          Setting.set("assignment_features_unsupported_in_sg2", "group_graded_ind")
        end.to change { [group_grade.unsupported_in_speedgrader_2?, individual_grade.unsupported_in_speedgrader_2?] }.from([false, false]).to([false, true])
      end

      it "allows dynamically dropping support for assignments with rubrics attached" do
        rubric = rubric_model({
                                context: @course,
                                title: "Test Rubric",
                                data: [{
                                  description: "Some criterion",
                                  points: 10,
                                  id: "crit1",
                                  ignore_for_scoring: true,
                                  ratings: [
                                    { description: "Good", points: 10, id: "rat1", criterion_id: "crit1" }
                                  ]
                                }]
                              })
        a = @course.assignments.create!(submission_types: "online_text_entry")
        rubric.associate_with(a, @course, purpose: "grading")
        expect do
          Setting.set("assignment_features_unsupported_in_sg2", "rubric")
        end.to change { a.unsupported_in_speedgrader_2? }.from(false).to(true)
      end

      it "supports multiple features" do
        group_category = @course.group_categories.create!(name: "My Group Category")
        group = @course.assignments.create!(group_category:)
        regular = @course.assignments.create!
        individual = @course.assignments.create!(group_category:, grade_group_students_individually: true)
        expect do
          Setting.set("assignment_features_unsupported_in_sg2", "group_graded_group,group_graded_ind")
        end.to change { [group, regular, individual].map(&:unsupported_in_speedgrader_2?) }.from([false, false, false]).to([true, false, true])
      end

      it "ignores bogus values stored in the setting" do
        a = @course.assignments.create!(group_category: @course.group_categories.create!(name: "Team"))
        expect do
          Setting.set("assignment_features_unsupported_in_sg2", "hackerman,group,sql_injection_evil, ")
        end.to change { a.unsupported_in_speedgrader_2? }.from(false).to(true)
      end
    end
  end

  describe "#anonymous_student_identities" do
    before(:once) do
      @course = Course.create!
      @teacher = User.create!
      @first_student = User.create!
      @second_student = User.create!
      course_with_teacher(course: @course, user: @teacher, active_all: true)
      course_with_student(course: @course, user: @first_student, active_all: true)
      course_with_student(course: @course, user: @second_student, active_all: true)
      @assignment = @course.assignments.create!
    end

    it "returns an anonymous student name and position for each assigned student" do
      @assignment.submissions.find_by(user: @first_student).update!(anonymous_id: "A")
      @assignment.submissions.find_by(user: @second_student).update!(anonymous_id: "B")
      identity = @assignment.anonymous_student_identities[@first_student.id]
      aggregate_failures do
        expect(identity[:name]).to eq "Student 1"
        expect(identity[:position]).to eq 1
      end
    end

    it "sorts identities by anonymous_id, case sensitive" do
      @assignment.submissions.find_by(user: @first_student).update!(anonymous_id: "A")
      @assignment.submissions.find_by(user: @second_student).update!(anonymous_id: "B")

      expect do
        @assignment.submissions.find_by(user: @first_student).update!(anonymous_id: "a")
      end.to change {
        Assignment.find(@assignment.id).anonymous_student_identities.dig(@first_student.id, :position)
      }.from(1).to(2)
    end

    it "performs a secondary sort on hashed ID" do
      sub1 = @assignment.submissions.find_by(user: @first_student)
      sub1.update!(anonymous_id: nil)
      sub2 = @assignment.submissions.find_by(user: @second_student)
      sub2.update!(anonymous_id: nil)
      initial_student_first = Digest::MD5.hexdigest(sub1.id.to_s) < Digest::MD5.hexdigest(sub2.id.to_s)
      first_student_position = @assignment.anonymous_student_identities.dig(@first_student.id, :position)
      expect(first_student_position).to eq(initial_student_first ? 1 : 2)
    end
  end

  describe "due date validation" do
    before do
      course_with_teacher(active_all: true)
    end

    describe "#due_date_ok?" do
      context "with availability date constraints" do
        before do
          @assignment = @course.assignments.create!(title: "Assignment with dates")
        end

        it "validates due_at is between unlock_at and lock_at" do
          @assignment.unlock_at = 2.days.from_now
          @assignment.due_at = 1.day.from_now
          @assignment.lock_at = 3.days.from_now

          expect(@assignment.valid?).to be false
          expect(@assignment.errors[:due_at]).to include("must be between availability dates")
        end
      end
    end
  end

end
