# frozen_string_literal: true

#
# Copyright (C) 2017 - present Instructure, Inc.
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

require_relative "../graphql_spec_helper"
require_relative "shared_examples/types_with_enumerable_workflow_states"

describe Types::AssignmentType do
  let_once(:course) { course_factory(active_all: true) }

  let_once(:teacher) { teacher_in_course(active_all: true, course:).user }
  let_once(:student) { student_in_course(course:, active_all: true).user }
  let_once(:admin_user) { account_admin_user_with_role_changes }

  let(:assignment) do
    course.assignments.create(title: "some assignment",
                              points_possible: 10,
                              submission_types: ["online_text_entry"],
                              workflow_state: "published",
                              allowed_extensions: %w[doc xlt foo])
  end

  let(:assignment_type) { GraphQLTypeTester.new(assignment, current_user: student) }
  let(:teacher_assignment_type) { GraphQLTypeTester.new(assignment, current_user: teacher) }
  let(:admin_user_assignment_type) { GraphQLTypeTester.new(assignment, current_user: admin_user) }

  let(:assignment_visibility) do
    AssignmentVisibility::AssignmentVisibilityService.assignments_with_user_visibilities(
      course, [assignment]
    )[assignment.id].map(&:to_s)
  end

  it "works" do
    expect(assignment_type.resolve("_id")).to eq assignment.id.to_s
    expect(assignment_type.resolve("name")).to eq assignment.name
    expect(assignment_type.resolve("state")).to eq assignment.workflow_state
    expect(assignment_type.resolve("onlyVisibleToOverrides")).to eq assignment.only_visible_to_overrides
    expect(assignment_type.resolve("assignmentGroup { _id }")).to eq assignment.assignment_group.id.to_s
    expect(assignment_type.resolve("allowedExtensions")).to eq assignment.allowed_extensions
    expect(Time.iso8601(assignment_type.resolve("createdAt")).to_i).to eq assignment.created_at.to_i
    expect(Time.iso8601(assignment_type.resolve("updatedAt")).to_i).to eq assignment.updated_at.to_i
    expect(assignment_type.resolve("gradeGroupStudentsIndividually")).to eq assignment.grade_group_students_individually
    expect(assignment_type.resolve("omitFromFinalGrade")).to eq assignment.omit_from_final_grade
    expect(assignment_type.resolve("canUnpublish")).to eq assignment.can_unpublish?
    expect(assignment_type.resolve("courseId")).to eq assignment.context_id.to_s
    expect(assignment_type.resolve("postManually")).to eq assignment.post_manually?
    expect(assignment_type.resolve("published")).to eq assignment.published?
    expect(assignment_type.resolve("importantDates")).to eq assignment.important_dates
    expect(assignment_type.resolve("muted")).to eq assignment.muted?
    expect(assignment_type.resolve("hasRubric")).to eq assignment.active_rubric_association?
  end

  describe "graded_submissions_exist" do
    it "returns true when graded submissions exist" do
      assignment.grade_student(student, grade: 5, grader: teacher)
      expect(assignment_type.resolve("gradedSubmissionsExist")).to be true
    end

    it "returns false when no graded submissions exist" do
      expect(assignment_type.resolve("gradedSubmissionsExist")).to be false
    end
  end

  it_behaves_like "types with enumerable workflow states" do
    let(:enum_class) { Types::AssignmentType::AssignmentStateType }
    let(:model_class) { Assignment }
  end

  describe "hasGroupCategory" do
    it "returns true for group assignments" do
      assignment.update!(group_category: course.group_categories.create!(name: "My Category"))
      expect(assignment_type.resolve("hasGroupCategory")).to be true
    end

    it "returns false for non-group assignments" do
      expect(assignment_type.resolve("hasGroupCategory")).to be false
    end
  end

  describe "gradeAsGroup" do
    it "returns true for group assignments being graded as group" do
      assignment.update!(group_category: course.group_categories.create!(name: "My Category"))
      expect(assignment_type.resolve("gradeAsGroup")).to be true
    end

    it "returns false for group assignments being graded individually" do
      assignment.update!(
        group_category: course.group_categories.create!(name: "My Category"),
        grade_group_students_individually: true
      )
      expect(assignment_type.resolve("gradeAsGroup")).to be false
    end

    it "returns false for non-group assignments" do
      expect(assignment_type.resolve("gradeAsGroup")).to be false
    end
  end

  context "top-level permissions" do
    it "requires read permission" do
      assignment.unpublish

      # node / legacy node
      expect(assignment_type.resolve("_id")).to be_nil

      # assignment
      expect(
        CanvasSchema.execute(<<~GQL, context: { current_user: student }).dig("data", "assignment")
          query { assignment(id: "#{assignment.id}") { id } }
        GQL
      ).to be_nil
    end
  end

  context "sis field" do
    let_once(:sis_assignment) do
      assignment.update!(sis_source_id: "sisAssignment")
      assignment
    end

    let(:admin) { account_admin_user_with_role_changes(role_changes: { read_sis: false }) }

    it "returns sis_id if you have read_sis permissions" do
      expect(
        CanvasSchema.execute(<<~GQL, context: { current_user: teacher }).dig("data", "assignment", "sisId")
          query { assignment(id: "#{sis_assignment.id}") { sisId } }
        GQL
      ).to eq("sisAssignment")
    end

    it "returns sis_id if you have manage_sis permissions" do
      expect(
        CanvasSchema.execute(<<~GQL, context: { current_user: admin }).dig("data", "assignment", "sisId")
          query { assignment(id: "#{sis_assignment.id}") { sisId } }
        GQL
      ).to eq("sisAssignment")
    end

    it "doesn't return sis_id if you don't have read_sis or management_sis permissions" do
      expect(
        CanvasSchema.execute(<<~GQL, context: { current_user: student }).dig("data", "assignment", "sisId")
          query { assignment(id: "#{sis_assignment.id}") { sisId } }
        GQL
      ).to be_nil
    end
  end

  it "works with rubric" do
    rubric_for_course
    rubric_association_model(context: course, rubric: @rubric, association_object: assignment, purpose: "grading")
    expect(assignment_type.resolve("rubric { _id }")).to eq @rubric.id.to_s
  end

  describe "rubric association" do
    before do
      rubric_for_course
      rubric_association_model(context: course, rubric: @rubric, association_object: assignment, purpose: "grading")
    end

    it "is returned if an association exists and is active" do
      expect(assignment_type.resolve("rubricAssociation { _id }")).to eq @rubric_association.id.to_s
    end

    it "is not returned if the association is soft-deleted" do
      @rubric_association.destroy!
      expect(assignment_type.resolve("rubric { _id }")).to be_nil
      expect(assignment_type.resolve("rubricAssociation { _id }")).to be_nil
    end
  end

  describe "rubric self assessments" do
    before do
      rubric_for_course
      rubric_association_model(context: course, rubric: @rubric, association_object: assignment, purpose: "grading")
      course.enable_feature!(:enhanced_rubrics)
      course.enable_feature!(:platform_service_speedgrader)
      course.root_account.enable_feature!(:rubric_self_assessment)
      assignment.update(rubric_self_assessment_enabled: true)
    end

    it "returns rubric self assessment enabled" do
      expect(assignment_type.resolve("rubricSelfAssessmentEnabled")).to be true
    end

    it "returns can_update_rubric_self_assessment" do
      expect(assignment_type.resolve("canUpdateRubricSelfAssessment")).to be true
    end

    it "returns can_update_rubric_self_assessment false if the due dates have passed" do
      assignment.update(due_at: 1.day.ago)
      expect(assignment_type.resolve("canUpdateRubricSelfAssessment")).to be false
    end
  end

  it "works with timezone stuffs" do
    assignment.time_zone_edited = "Mountain Time (US & Canada)"
    assignment.save!
    expect(assignment_type.resolve("timeZoneEdited")).to eq assignment.time_zone_edited
  end

  it "returns needsGradingCount" do
    assignment.submit_homework(student, { body: "so cool", submission_type: "online_text_entry" })
    expect(assignment_type.resolve("needsGradingCount", current_user: teacher)).to eq 1
  end

  it "can return a url for the assignment" do
    expect(
      assignment_type.resolve("htmlUrl", request: ActionDispatch::TestRequest.create)
    ).to eq "http://test.host/courses/#{assignment.context_id}/assignments/#{assignment.id}"
  end

  context "scoreStatistic" do
    it "returns null when there are no scores" do
      assignment.submissions.destroy_all
      expect(assignment_type.resolve("scoreStatistic { mean }")).to be_nil
    end

    context "when there are scores" do
      before do
        assignment.update!(grading_type: "points")
        assignment.grade_student(student, grade: 5, grader: teacher)
        student_2 = student_in_course(course:, active_all: true).user
        assignment.grade_student(student_2, grade: 10, grader: teacher)
        student_3 = student_in_course(course:, active_all: true).user
        assignment.grade_student(student_3, grade: 15, grader: teacher)
      end

      it "returns the scoreStatistic always for teachers" do
        expect(teacher_assignment_type.resolve("scoreStatistic { mean }")).to be 10.0
        expect(teacher_assignment_type.resolve("scoreStatistic { maximum }")).to be 15.0
        expect(teacher_assignment_type.resolve("scoreStatistic { minimum }")).to be 5.0
        expect(teacher_assignment_type.resolve("scoreStatistic { count }")).to be 3

        assignment.mute!

        expect(teacher_assignment_type.resolve("scoreStatistic { mean }")).to be 10.0
      end

      it "returns null for students when there are fewer than 5 submissions" do
        expect(assignment_type.resolve("scoreStatistic { mean }")).to be_nil
      end

      it "returns the scoreStatistic for students when there are 5 or more submissions" do
        student_4 = student_in_course(course:, active_all: true).user
        assignment.grade_student(student_4, grade: 10, grader: teacher)
        student_5 = student_in_course(course:, active_all: true).user
        assignment.grade_student(student_5, grade: 10, grader: teacher)

        # students should see statistics if there are 5 or more submissions
        expect(assignment_type.resolve("scoreStatistic { mean }")).to be 10.0
      end

      it "returns null for students when the assignment is muted" do
        assignment.mute!
        expect(assignment_type.resolve("scoreStatistic { mean }")).to be_nil
      end

      it "returns stats for admins" do
        expect(admin_user_assignment_type.resolve("scoreStatistic { mean }")).to be 10.0
      end

      context "with manual posting and selective grade posting" do
        let(:viewing_student) { student_in_course(course:, active_all: true).user }
        let(:viewing_student_type) { GraphQLTypeTester.new(assignment, current_user: viewing_student) }

        before do
          # Grade additional students so we have 5+ submissions (3 from outer before + 2 more + viewing_student)
          student_4 = student_in_course(course:, active_all: true).user
          assignment.grade_student(student_4, grade: 10, grader: teacher)
          # Grade the viewing student last so their submission is NOT first in the DB
          assignment.grade_student(viewing_student, grade: 10, grader: teacher)

          assignment.post_policy.update!(post_manually: true)
          assignment.hide_submissions
        end

        it "checks the current user's submission, not another student's" do
          # Post only the viewing student's grade; the first submission in the DB is still hidden
          viewing_submission = assignment.submissions.find_by(user_id: viewing_student.id)
          assignment.post_submissions(submission_ids: [viewing_submission.id])

          # The viewing student should see stats since their own grade is posted
          expect(viewing_student_type.resolve("scoreStatistic { mean }")).to be_present
        end

        it "returns null when the current user's grade is not posted" do
          # Post another student's grade but NOT the viewing student's
          other_submission = assignment.submissions.where.not(user_id: viewing_student.id).first
          assignment.post_submissions(submission_ids: [other_submission.id])

          # The viewing student should NOT see stats since their grade is hidden
          expect(viewing_student_type.resolve("scoreStatistic { mean }")).to be_nil
        end
      end
    end
  end

  context "description" do
    before do
      assignment.update(description: %(Hi <img src="/courses/#{course.id}/files/12/download"<h1>Content</h1>), saving_user: teacher)
    end

    it "includes description when lock settings allow" do
      expect_any_instance_of(Assignment)
        .to receive(:low_level_locked_for?)
        .and_return(can_view: true)
      expect(assignment_type.resolve("description", request: ActionDispatch::TestRequest.create)).to include "Content"
    end

    it "returns null when not allowed" do
      expect_any_instance_of(Assignment)
        .to receive(:low_level_locked_for?)
        .and_return(can_view: false)
      expect(assignment_type.resolve("description", request: ActionDispatch::TestRequest.create)).to be_nil
    end

    it "does not expose descriptions through a legacy public flag" do
      course.update!(is_public: true, saving_user: teacher)
      expect(
        assignment_type.resolve(
          "description",
          request: ActionDispatch::TestRequest.create,
          current_user: nil
        )
      ).to be_nil
    end

    it "uses api_user_content for the description" do
      expect(
        assignment_type.resolve("description", request: ActionDispatch::TestRequest.create)
      ).to include "http://test.host/courses/#{course.id}/files/12/download"
    end

    it "tags attachments with location when file_association_access is enabled" do
      assignment_type =  GraphQLTypeTester.new(assignment, current_user: teacher, domain_root_account: course.root_account)
      course.root_account.enable_feature!(:file_association_access)
      attachment = attachment_model(context: course)
      assignment.update(description: "<img src='/courses/#{course.id}/files/#{attachment.id}/download'>", saving_user: teacher)
      expect(
        assignment_type.resolve("description", request: ActionDispatch::TestRequest.create)
      ).to include "http://test.host/courses/#{course.id}/files/#{attachment.id}/download?location=#{assignment.asset_string}"
    end
  end

  it "returns nil when allowed_attempts is unset" do
    expect(assignment_type.resolve("allowedAttempts")).to be_nil
  end

  it "returns nil when allowed_attempts is an invalid non-positive value" do
    assignment.update allowed_attempts: 0
    expect(assignment_type.resolve("allowedAttempts")).to be_nil
    assignment.update allowed_attempts: -1
    expect(assignment_type.resolve("allowedAttempts")).to be_nil
  end

  it "returns allowed_attempts value set on the assignment" do
    assignment.update allowed_attempts: 7
    expect(assignment_type.resolve("allowedAttempts")).to eq 7
  end

  describe "gradingStandard" do
    context "is set" do
      before do
        @grading_standard = course.grading_standards.create!(title: "Win/Lose", data: [["Winner", 0.94], ["Loser", 0]])
        assignment.update(grading_type: "letter_grade", grading_standard_id: @grading_standard.id)
        assignment.save!
      end

      it "returns the grading standard id" do
        expect(assignment_type.resolve("gradingStandardId")).to eq @grading_standard.id.to_s
      end

      it "returns the grading standard" do
        expect(assignment_type.resolve("gradingStandard { title }")).to eq @grading_standard.title
      end
    end

    context "is not set" do
      it "returns null if no grading standard is set" do
        expect(assignment_type.resolve("gradingStandardId")).to be_nil
        expect(assignment_type.resolve("gradingStandard { title }")).to be_nil
      end
    end
  end

  describe "submissionsConnection" do
    let_once(:other_student) { student_in_course(course:, active_all: true).user }

    # This is kind of a catch-all test the assignment.submissionsConnection
    # graphql plumbing. The submission search specs handle testing the
    # implementation. This makes sure the graphql inputs are hooked up right.
    # Other tests below were already here to test specific cases, and I think
    # they still have value as a sanity check.
    it "plumbs through filter options to SubmissionSearch" do
      allow(SubmissionSearch).to receive(:new).and_call_original
      assignment_type.resolve(<<~GQL, current_user: teacher)
        submissionsConnection(
          filter: {
            states: submitted,
            sectionIds: 42,
            enrollmentTypes: StudentEnrollment,
            userSearch: "foo",
            scoredLessThan: 3
            scoredMoreThan: 1
            gradingStatus: needs_grading
          }
          orderBy: {field: username, direction: descending}
        ) { nodes { _id } }
      GQL
      expect(SubmissionSearch).to have_received(:new).with(assignment, teacher, nil, {
                                                             states: ["submitted"],
                                                             section_ids: ["42"],
                                                             enrollment_types: ["StudentEnrollment"],
                                                             user_search: "foo",
                                                             scored_less_than: 3.0,
                                                             scored_more_than: 1.0,
                                                             grading_status: :needs_grading,
                                                             order_by: [{
                                                               field: "username",
                                                               direction: "descending"
                                                             }]
                                                           })
    end

    context "include_unsubmitted" do
      it "returns unsubmitted submission when include_unsubmitted is true" do
        assignment_unsubmitted = course.assignments.create!
        assignment_unsubmitted.update!(submission_types: "online_text_entry")
        assignment_type_2 = GraphQLTypeTester.new(assignment_unsubmitted, current_user: student)

        result = assignment_type_2.resolve(<<~GQL, current_user: student)
          submissionsConnection(
            filter: {
              includeUnsubmitted: true
            }
          ) { nodes { state } }
        GQL

        expect(result.count).to eq 1
        expect(result[0]).to eq "unsubmitted"
      end

      it "does not return unsubmitted submission when include_unsubmitted is false" do
        assignment_unsubmitted = course.assignments.create!
        assignment_unsubmitted.update!(submission_types: "online_text_entry")
        assignment_type_2 = GraphQLTypeTester.new(assignment_unsubmitted, current_user: student)

        result = assignment_type_2.resolve(<<~GQL, current_user: student)
          submissionsConnection(
            filter: {
              includeUnsubmitted: false
            }
          ) { nodes { state } }
        GQL

        expect(result.count).to eq 0
      end
    end

    it "returns 'real' submissions from with permissions" do
      submission1 = assignment.submit_homework(student, { body: "sub1", submission_type: "online_text_entry" })
      submission2 = assignment.submit_homework(other_student, { body: "sub1", submission_type: "online_text_entry" })

      expect(
        assignment_type.resolve(
          "submissionsConnection { edges { node { _id } } }",
          current_user: teacher
        )
      ).to match_array [submission1.id.to_s, submission2.id.to_s]

      expect(
        assignment_type.resolve(
          "submissionsConnection { edges { node { _id } } }",
          current_user: student
        )
      ).to eq [submission1.id.to_s]
    end

    it "returns nil when not logged in" do
      course.update(is_public: true)

      expect(
        assignment_type.resolve("_id", current_user: nil)
      ).to be_nil

      expect(
        assignment_type.resolve(
          "submissionsConnection { nodes { _id } }",
          current_user: nil
        )
      ).to be_nil
    end

    it "can filter submissions according to workflow state" do
      expect(
        assignment_type.resolve(
          "submissionsConnection { edges { node { _id } } }",
          current_user: teacher
        )
      ).to eq []

      expect(
        assignment_type.resolve(<<~GQL, current_user: teacher)
          submissionsConnection(filter: {states: [unsubmitted]}) {
            edges { node { _id } }
          }
        GQL
      ).to match_array assignment.submissions.pluck(:id).map(&:to_s)
    end

    context "filtering by section" do
      let(:assignment) { course.assignments.create! }
      let(:course) { Course.create! }
      let(:section1) { course.course_sections.create! }
      let(:section2) { course.course_sections.create! }
      let(:teacher) { course.enroll_user(User.create!, "TeacherEnrollment", enrollment_state: "active").user }

      before do
        section1_student = section1.enroll_user(User.create!, "StudentEnrollment", "active").user
        section2_student = section2.enroll_user(User.create!, "StudentEnrollment", "active").user
        @section1_student_submission = assignment.submit_homework(section1_student, body: "hello world")
        @section2_student_submission = assignment.submit_homework(section2_student, body: "hello universe")
      end

      it "returns submissions only for the given section" do
        gql = "submissionsConnection(filter: {sectionIds: [#{section1.id}]}) {
            edges { node { _id } }
          }"
        section1_submission_ids = assignment_type.resolve(gql, current_user: teacher)
        expect(section1_submission_ids.map(&:to_i)).to contain_exactly(@section1_student_submission.id)
      end

      it "respects visibility for limited teachers" do
        teacher.enrollments.first.update! course_section: section2,
                                          limit_privileges_to_course_section: true
        submissions = assignment_type.resolve("submissionsConnection { nodes { _id } }", current_user: teacher)

        expect(submissions).not_to include @section1_student_submission.id.to_s
        expect(submissions).to include @section2_student_submission.id.to_s
      end
    end
  end

  describe "groupSubmissionConnection" do
    before(:once) do
      course_with_teacher
      assignment_model(group_category: "GROUPS!")
      @group_category.create_groups(2)
      2.times do
        student_in_course
        @group_category.groups.first.add_user(@user)
      end
      2.times do
        student_in_course
        @group_category.groups.last.add_user(@user)
      end
      @assignment.submit_homework(@group_category.groups.first.users.first, body: "Submit!")
      @assignment.submit_homework(@group_category.groups.last.users.first, body: "Submit!")

      @assignment_type = GraphQLTypeTester.new(@assignment, current_user: @teacher)
    end

    it "plumbs through filter options to SubmissionSearch" do
      allow(SubmissionSearch).to receive(:new).and_call_original
      @assignment_type.resolve(<<~GQL, current_user: @teacher)
        groupSubmissionsConnection(
          filter: {
            states: submitted,
            sectionIds: 42,
            enrollmentTypes: StudentEnrollment,
            userSearch: "foo",
            scoredLessThan: 3
            scoredMoreThan: 1
            gradingStatus: needs_grading
          }
        ) { nodes { _id } }
      GQL
      expect(SubmissionSearch).to have_received(:new).with(@assignment, @teacher, nil, {
                                                             states: ["submitted"],
                                                             section_ids: ["42"],
                                                             enrollment_types: ["StudentEnrollment"],
                                                             user_search: "foo",
                                                             scored_less_than: 3.0,
                                                             scored_more_than: 1.0,
                                                             grading_status: :needs_grading,
                                                             order_by: []
                                                           })
    end

    it "returns nil if not a group assignment" do
      assignment = @course.assignments.create!
      type = GraphQLTypeTester.new(assignment, current_user: @teacher)
      result = type.resolve(<<~GQL, current_user: @teacher)
        groupSubmissionsConnection {
          edges { node { _id } }
        }
      GQL
      expect(result).to be_nil
    end

    it "returns submissions grouped up" do
      result = @assignment_type.resolve(<<~GQL, current_user: @teacher)
        groupSubmissionsConnection(
          filter: {
            states: submitted
          }
        ) {
          edges { node { _id } }
        }
      GQL
      expect(result.count).to eq 2
    end
  end

  it "can access it's parent course" do
    expect(assignment_type.resolve("course { _id }")).to eq course.to_param
  end

  it "has an assignmentGroup" do
    expect(assignment_type.resolve("assignmentGroup { _id }")).to eq assignment.assignment_group.to_param
  end

  it "has an assignmentGroupID" do
    expect(assignment_type.resolve("assignmentGroupId")).to eq assignment.assignment_group.id.to_s
  end

  it "has modules" do
    module1 = assignment.course.context_modules.create!(name: "Module 1")
    module2 = assignment.course.context_modules.create!(name: "Module 2")
    assignment.context_module_tags.create!(context_module: module1, context: assignment.course, tag_type: "context_module")
    assignment.context_module_tags.create!(context_module: module2, context: assignment.course, tag_type: "context_module")
    expect(assignment_type.resolve("modules { _id }").to_set).to eq [module1.id.to_s, module2.id.to_s].to_set
  end

  it "only returns valid submission types" do
    assignment.update_attribute :submission_types, "none,foodfight"
    expect(assignment_type.resolve("submissionTypes")).to eq ["none"]
  end

  it "can return multiple submission types" do
    assignment.update_attribute :submission_types, "online_upload,online_url"
    expect(assignment_type.resolve("submissionTypes")).to eq ["online_upload", "online_url"]
  end

  it "returns (valid) grading types" do
    expect(assignment_type.resolve("gradingType")).to eq assignment.grading_type

    assignment.update_attribute :grading_type, "fakefakefake"
    expect(assignment_type.resolve("gradingType")).to be_nil
  end

  it "returns grading period id" do
    grading_period_group = GradingPeriodGroup.create!(title: "foo", course_id: @course.id)
    grading_period = GradingPeriod.create!(title: "foo", start_date: 1.day.ago, end_date: 1.day.from_now, grading_period_group_id: grading_period_group.id)
    gp_assignment = @course.assignments.create! name: "asdf", points_possible: 10

    grading_period_assignment_type = GraphQLTypeTester.new(gp_assignment, current_user: student)

    expect(grading_period_assignment_type.resolve("gradingPeriodId")).to eq grading_period.id.to_s
  end

  it "exposes one schedule to the teacher and targeted student" do
    assignment.update!(due_at: 2.weeks.from_now, unlock_at: 1.week.from_now, lock_at: 3.weeks.from_now)
    target = assignment_override_model(assignment:)
    target.assignment_override_students.create!(user: student)
    [teacher, student].each do |viewer|
      expect(assignment_type.resolve("dueAt", current_user: viewer)).to eq assignment.due_at.iso8601
      expect(assignment_type.resolve("dueAt(applyOverrides: false)", current_user: viewer)).to eq assignment.due_at.iso8601
      expect(assignment_type.resolve("lockAt", current_user: viewer)).to eq assignment.lock_at.iso8601
      expect(assignment_type.resolve("unlockAt", current_user: viewer)).to eq assignment.unlock_at.iso8601
    end
  end

  describe Types::AssignmentOverrideType do
    it "works for groups" do
      gc = assignment.group_category = GroupCategory.create! name: "asdf", context: course
      group = gc.groups.create! name: "group", context: course
      assignment.update group_category: gc
      assignment.assignment_overrides.create!(set: group)
      expect(
        assignment_type.resolve(<<~GQL, current_user: teacher)
          assignmentOverrides { edges { node { set {
            ... on Group {
              _id
            }
          } } } }
        GQL
      ).to eq [group.id.to_s]
    end

    it "works for sections" do
      section = course.course_sections.create! name: "section"
      assignment.assignment_overrides.create!(set: section)
      expect(
        assignment_type.resolve(<<~GQL, current_user: teacher)
          assignmentOverrides { edges { node { set {
            ... on Section {
              _id
            }
          } } } }
        GQL
      ).to eq [section.id.to_s]
    end

    it "works for adhoc students" do
      adhoc_override = assignment.assignment_overrides.new(set_type: "ADHOC")
      adhoc_override.assignment_override_students.build(
        assignment:,
        user: student,
        assignment_override: adhoc_override
      )
      adhoc_override.save!

      expect(
        assignment_type.resolve(<<~GQL, current_user: teacher)
          assignmentOverrides { edges { node { set {
            ... on AdhocStudents {
              students {
                _id
              }
            }
          } } } }
        GQL
      ).to eq [[student.id.to_s]]
    end


    it "works for Course tags" do
      assignment.assignment_overrides.create!(set: course)

      expect(
        assignment_type.resolve(<<~GQL, current_user: teacher)
          assignmentOverrides { edges { node { set {
            ... on Course {
              _id
            }
          } } } }
        GQL
      ).to eq [course.id.to_s]
    end
  end

  describe Types::LockInfoType do
    it "works when lock_info is false" do
      expect(
        assignment_type.resolve("lockInfo { isLocked }")
      ).to be false

      %i[lockAt unlockAt canView].each do |field|
        expect(
          assignment_type.resolve("lockInfo { #{field} }")
        ).to be_nil
      end
    end

    it "works when lock_info is a hash" do
      assignment.update! unlock_at: 1.month.from_now
      expect(assignment_type.resolve("lockInfo { isLocked }")).to be true
    end
  end

  describe "PostPolicy" do
    let(:assignment) { course.assignments.create! }
    let(:course) { Course.create!(workflow_state: "available") }
    let(:student) { course.enroll_user(User.create!, "StudentEnrollment", enrollment_state: "active").user }
    let(:teacher) { course.enroll_user(User.create!, "TeacherEnrollment", enrollment_state: "active").user }

    before do
      post_policy = assignment.post_policy
      post_policy.update!(post_manually: true)
      @scheduled_post = ScheduledPost.new(
        assignment:,
        post_policy:,
        root_account_id: assignment.root_account_id,
        post_comments_at: 2.days.from_now,
        post_grades_at: 2.days.from_now
      )
      @scheduled_post.save!
    end

    context "when user has manage_grades permission" do
      let(:context) { { current_user: teacher } }

      it "returns the PostPolicy related to the assignment" do
        resolver = GraphQLTypeTester.new(assignment, context)
        expect(resolver.resolve("postPolicy {_id}").to_i).to eql assignment.post_policy.id
      end

      it "returns the ScheduledPost when it exists" do
        resolver = GraphQLTypeTester.new(assignment, context)
        expect(resolver.resolve("scheduledPost { _id }")).to eq @scheduled_post.id.to_s
      end
    end

    context "when user does not have manage_grades permission" do
      let(:context) { { current_user: student } }

      it "returns null in place of the PostPolicy" do
        resolver = GraphQLTypeTester.new(assignment, context)
        expect(resolver.resolve("postPolicy {_id}")).to be_nil
      end

      it "returns null in place of the ScheduledPost" do
        resolver = GraphQLTypeTester.new(assignment, context)
        expect(resolver.resolve("scheduledPost { _id }")).to be_nil
      end
    end
  end

  describe "restrictQuantitativeData" do
    it "returns false when restrictQuantitativeData is off" do
      expect(
        assignment_type.resolve("restrictQuantitativeData")
      ).to be false
    end

    context "when RQD is enabled" do
      before :once do
        # truthy feature flag
        Account.default.enable_feature! :restrict_quantitative_data

        # truthy setting
        Account.default.settings[:restrict_quantitative_data] = { value: true, locked: true }
        Account.default.save!
        course.restrict_quantitative_data = true
        course.save!
      end

      context "default RQD state" do
        it "returns true for student" do
          expect(
            assignment_type.resolve("restrictQuantitativeData")
          ).to be true
        end

        it "returns true for teacher" do
          expect(
            teacher_assignment_type.resolve("restrictQuantitativeData")
          ).to be true
        end
      end

      context "checkExtraPermissions RQD state" do
        it "returns true for student" do
          expect(
            assignment_type.resolve("restrictQuantitativeData(checkExtraPermissions: true)")
          ).to be true
        end

        it "returns false for teacher" do
          expect(
            teacher_assignment_type.resolve("restrictQuantitativeData(checkExtraPermissions: true)")
          ).to be false
        end
      end
    end
  end

  describe "supportsGradeByQuestion" do
    it "returns false when the assignment does not support grade by question" do
      expect(assignment_type.resolve("supportsGradeByQuestion")).to be false
    end

    it "returns true when the assignment supports grade by question" do
      assignment.update!(submission_types: "online_quiz")
      expect(assignment_type.resolve("supportsGradeByQuestion")).to be true
    end
  end

  describe "gradeByQuestionEnabled" do
    context "when the assignment does not support grade by question" do
      it "returns false, even if the user's preference is set to true" do
        teacher.update!(preferences: { enable_speedgrader_grade_by_question: true })
        expect(teacher_assignment_type.resolve("gradeByQuestionEnabled")).to be false
      end

      it "returns false when the user's preference is set to false" do
        expect(teacher_assignment_type.resolve("gradeByQuestionEnabled")).to be false
      end
    end

    context "when the assignment supports grade by question" do
      before do
        assignment.update!(submission_types: "online_quiz")
      end

      it "returns true when the user's preference is set to true" do
        teacher.update!(preferences: { enable_speedgrader_grade_by_question: true })
        expect(teacher_assignment_type.resolve("gradeByQuestionEnabled")).to be true
      end

      it "returns false when the user's preference is set to false" do
        expect(teacher_assignment_type.resolve("gradeByQuestionEnabled")).to be false
      end
    end
  end

  describe "submission stats" do
    let_once(:student2) { student_in_course(course:, active_all: true).user }
    let(:assignment2) do
      course.assignments.create(title: "another assignment",
                                points_possible: 10,
                                submission_types: ["online_text_entry"],
                                workflow_state: "published")
    end
    let(:teacher_assignment2_type) { GraphQLTypeTester.new(assignment2, current_user: teacher) }

    before do
      assignment.submit_homework(student, { body: "submission 1", submission_type: "online_text_entry" })
      assignment.submit_homework(student2, { body: "submission 2", submission_type: "online_text_entry" })
    end

    context "total_submissions" do
      context "when user has permissions to manage assignments" do
        it "returns the total submissions for an assignment" do
          expect(teacher_assignment_type.resolve("totalSubmissions")).to eq 2
        end

        it "calculates properly the total submissions for an assignment" do
          assignment2.submit_homework(student, { body: "submission 1, assignment 2", submission_type: "online_text_entry" })
          expect(teacher_assignment2_type.resolve("totalSubmissions")).to eq 1
        end
      end

      context "when user does not have permissions to manage assignments" do
        it "returns nil" do
          expect(assignment_type.resolve("totalSubmissions")).to be_nil
        end
      end
    end

    context "total_graded_submissions" do
      before do
        assignment.grade_student(student, grade: 5, grader: teacher)
      end

      context "when user has permissions to manage assignments" do
        it "returns the total graded submissions for an assignment" do
          expect(teacher_assignment_type.resolve("totalGradedSubmissions")).to eq 1
        end

        it "calculates properly the total graded submissions for an assignment" do
          assignment2.submit_homework(student, { body: "submission 1, assignment 2", submission_type: "online_text_entry" })
          assignment2.grade_student(student, grade: 5, grader: teacher)
          expect(teacher_assignment2_type.resolve("totalGradedSubmissions")).to eq 1
        end
      end

      context "when user does not have permissions to manage assignments" do
        it "returns nil" do
          expect(assignment_type.resolve("totalGradedSubmissions")).to be_nil
        end
      end
    end
  end

  describe "assignmentTargetConnection" do
    before(:once) do
      @overridden_assignment = course.assignments.create!(title: "assignment with overrides",
                                                          workflow_state: "published",
                                                          due_at: 5.weeks.from_now)

      @override1 = assignment_override_model(assignment: @overridden_assignment,
                                             title: "First override")
      @override1.assignment_override_students.build(user: student)
      @override1.save!

      @override2 = assignment_override_model(assignment: @overridden_assignment,
                                             title: "Second override")

      @override2.assignment_override_students.build(user: student2)
      @override2.save!
    end

    let_once(:student2) { student_in_course(course:, active_all: true).user }
    let(:overridden_assignment_type) { GraphQLTypeTester.new(@overridden_assignment, current_user: teacher) }
    let(:student_overridden_assignment_type) { GraphQLTypeTester.new(@overridden_assignment, current_user: student) }

    def create_context_module_and_override_adhoc(context: @course, assignment: @overridden_assignment, name: "Module 1", student: student2)
      context_module = context.context_modules.create!(name:)
      assignment.context_module_tags.create! context_module:, context:, tag_type: "context_module"
      module_override = context_module.assignment_overrides.create! title: "1 Student"
      override_student = module_override.assignment_override_students.build
      override_student.user = student
      override_student.save!
      module_override
    end

    def sorted_results(field, sort_by, direction = "ascending")
      overridden_assignment_type.resolve(
        "assignmentTargetConnection (orderBy: { field: #{sort_by}, direction: #{direction} }) { edges { node { #{field} } } }"
      )
    end

    def paginated_results(field, first = 1)
      overridden_assignment_type.resolve(
        "assignmentTargetConnection (first: #{first}) { edges { node { #{field} } } }"
      )
    end

    def paginated_results_next_page(first = 1)
      overridden_assignment_type.resolve(
        "assignmentTargetConnection (first: #{first}) { pageInfo { hasNextPage } }"
      )
    end

    def expect_error(result, message)
      errors = result["errors"] || result.dig("data", "assignmentTargetConnection", "errors")
      expect(errors).not_to be_nil
      expect(errors[0]["message"]).to match(message)
    end

    context "when user has permissions to manage assignments" do
      it "returns assignment overrides for the assignment" do
        expect(overridden_assignment_type.resolve(
                 "assignmentTargetConnection { edges { node { title } } }"
               )).to match_array([@override1.title, @override2.title])
      end

      it "returns module overrides for the assignment" do
        module_override = create_context_module_and_override_adhoc
        expect(overridden_assignment_type.resolve(
                 "assignmentTargetConnection { edges { node { title } } }"
               )).to match_array([@override1.title, @override2.title, module_override.title])
      end

      it "returns only active overrides for the assignment" do
        @override2.assignment_override_students.first.delete
        @override2.delete
        expect(overridden_assignment_type.resolve(
                 "assignmentTargetConnection { edges { node { title } } }"
               )).to match_array([@override1.title])
      end

      context "sorting" do
        it "sorts by title in ascending order" do
          expect(sorted_results("title", "title")).to eq([@override1.title, @override2.title])
        end

        it "sorts by title in descending order" do
          expect(sorted_results("title", "title", "descending")).to eq([@override2.title, @override1.title])
        end

        context "argument validation" do
          it "raises graphql error if sort field is invalid" do
            expect { sorted_results("title", "invalid_sort_field") }.to raise_error(GraphQLTypeTester::Error)
          end

          it "raises graphql error if sort direction is invalid" do
            expect { sorted_results("title", "title", "invalid_sort_direction") }.to raise_error(GraphQLTypeTester::Error)
          end
        end
      end

      context "pagination" do
        it "paginates results" do
          expect(paginated_results("title", 1).length).to eq 1
          expect(paginated_results_next_page(1)).to be true
          expect(paginated_results("title", 2).length).to eq 2
          expect(paginated_results_next_page(2)).to be false
        end
      end
    end

    context "when user does not have permissions to manage assignments" do
      it "returns nil" do
        expect(student_overridden_assignment_type.resolve(
                 "assignmentTargetConnection { edges { node { title } } }"
               )).to be_nil
      end
    end

    context "anonymous_student_identities" do
      context "when user does not have manage_grades permission" do
        let(:context) { { current_user: student } }

        it "returns null in place of student aliases" do
          resolver = GraphQLTypeTester.new(assignment, context)
          expect(resolver.resolve("anonymousStudentIdentities {anonymousId}")).to be_nil
        end
      end

      context "when user has manage_grades permission" do
        let(:context) { { current_user: teacher } }
        let(:resolver) { GraphQLTypeTester.new(assignment, context) }

        it "returns the anonymous student identities for the assignment" do
          result = resolver.resolve("anonymousStudentIdentities {anonymousId}")
          expect(result).to match_array(assignment.submissions.pluck(:anonymous_id))
        end
      end
    end
  end

  describe "assignmentVisibility" do
    it "returns assignment visiblity for teachers" do
      expect(teacher_assignment_type.resolve("assignmentVisibility")).to eq assignment_visibility
    end

    it "returns nil as assignment visiblity for non-authorized users" do
      expect(assignment_type.resolve("assignmentVisibility")).to be_nil
    end
  end

  describe "module_items" do
    let_once(:module_1) { course.context_modules.create!(name: "module 1") }
    let_once(:module_2) { course.context_modules.create!(name: "module 2") }

    let(:regular_assignment) do
      assignment = course.assignments.create!(
        title: "regular assignment",
        submission_types: "online_text_entry"
      )
      module_1.add_item(type: "assignment", id: assignment.id)
      assignment
    end

    let(:multi_module_assignment) do
      assignment = course.assignments.create!(
        title: "multi module assignment",
        submission_types: "online_text_entry,online_upload"
      )
      module_1.add_item(type: "assignment", id: assignment.id)
      module_2.add_item(type: "assignment", id: assignment.id)
      assignment
    end

    let(:quiz_assignment) do
      quiz = course.quizzes.create!(title: "test quiz")
      quiz.publish!
      module_1.add_item(type: "quiz", id: quiz.id)
      quiz.assignment
    end

    let(:orphaned_assignment) do
      course.assignments.create!(title: "orphaned assignment")
    end

    it "returns module items for regular assignment" do
      resolver = GraphQLTypeTester.new(regular_assignment, current_user: teacher)
      expect(resolver.resolve("moduleItems { _id }")).to eq(regular_assignment.context_module_tags.map { |tag| tag.id.to_s })
      expect(resolver.resolve("moduleItems { position }")).to eq(regular_assignment.context_module_tags.map(&:position))
      expect(resolver.resolve("moduleItems { content { type } }")).to eq ["Assignment"]
      expect(resolver.resolve("moduleItems { module { _id } }")).to eq [module_1.id.to_s]
    end

    it "returns module items for quiz assignment" do
      resolver = GraphQLTypeTester.new(quiz_assignment, current_user: teacher)
      expect(resolver.resolve("moduleItems { _id }")).to eq(quiz_assignment.quiz.context_module_tags.map { |tag| tag.id.to_s })
      expect(resolver.resolve("moduleItems { position }")).to eq(quiz_assignment.quiz.context_module_tags.map(&:position))
      expect(resolver.resolve("moduleItems { content { type } }")).to eq ["Quizzes::Quiz"]
      expect(resolver.resolve("moduleItems { module { _id } }")).to eq [module_1.id.to_s]
    end

    it "returns empty array when assignment is not in any module" do
      resolver = GraphQLTypeTester.new(orphaned_assignment, current_user: teacher)
      module_items = resolver.resolve("moduleItems { id }")

      expect(module_items).to eq []
    end

    it "returns multiple module items for an assignment in multiple modules" do
      resolver = GraphQLTypeTester.new(multi_module_assignment, current_user: teacher)

      expect(resolver.resolve("moduleItems { _id }")).to eq(multi_module_assignment.context_module_tags.map { |tag| tag.id.to_s })
      expect(resolver.resolve("moduleItems { position }")).to eq(multi_module_assignment.context_module_tags.map(&:position))
      expect(resolver.resolve("moduleItems { content { type } }")).to eq ["Assignment", "Assignment"]
      expect(resolver.resolve("moduleItems { module { _id } }")).to eq [module_1.id.to_s, module_2.id.to_s]
    end

    it "returns nil for module_items when quiz is nil (CNVS-15477)" do
      orphaned_quiz = course.assignments.create!(title: "orphaned quiz")
      orphaned_quiz.update_column(:submission_types, "online_quiz")

      expect(orphaned_quiz.submission_types).to eq "online_quiz"
      expect(orphaned_quiz.quiz).to be_nil

      resolver = GraphQLTypeTester.new(orphaned_quiz, current_user: teacher)
      expect(resolver.resolve("moduleItems { id }")).to be_nil
    end

  end

  describe "assigned_students" do
    let(:regular_assignment) do
      course.assignments.create!(
        title: "regular assignment",
        submission_types: "online_text_entry"
      )
    end

    let_once(:student2) do
      user = user_factory(name: "First Last", account: @account)
      student_in_course(course:, user:, active_all: true).user
    end

    let_once(:fake_student) { course.student_view_student }

    it "returns students with assignment visibility when user has :manage_grades permission" do
      resolver = GraphQLTypeTester.new(regular_assignment, current_user: teacher)
      expect(resolver.resolve("assignedStudents { nodes { _id } }")).to match_array [student.id.to_s, student2.id.to_s]
    end

    it "returns nil when user doesn't have :manage_grades permission" do
      resolver = GraphQLTypeTester.new(regular_assignment, current_user: student)
      expect(resolver.resolve("assignedStudents { nodes { _id } }")).to be_nil
    end

    it "doesn't include fake students" do
      resolver = GraphQLTypeTester.new(regular_assignment, current_user: teacher)
      expect(resolver.resolve("assignedStudents { nodes { _id } }")).not_to include(fake_student.id.to_s)
    end

    it "filters by search term" do
      resolver = GraphQLTypeTester.new(regular_assignment, current_user: teacher)
      expect(resolver.resolve("assignedStudents (filter: { searchTerm: \"First\" }) { edges { node { name } } }")).to include(student2.name)
    end

    it "raises an error if search term is too short" do
      resolver = GraphQLTypeTester.new(regular_assignment, current_user: teacher)
      expect_error = "search term must be at least"
      expect do
        resolver.resolve("assignedStudents (filter: { searchTerm: \"a\" }) { edges { node { name } } }")
      end.to raise_error(GraphQLTypeTester::Error, /#{Regexp.escape(expect_error)}/)
    end

    it "only returns students who have visibility for the assignment" do
      create_adhoc_override_for_assignment(regular_assignment, student2)
      regular_assignment.update!(only_visible_to_overrides: true)
      resolver = GraphQLTypeTester.new(regular_assignment, current_user: teacher)
      result = resolver.resolve("assignedStudents { nodes { _id } }")
      expect(result).to eq [student2.id.to_s]
      expect(result).not_to include(student.id.to_s)
    end

    describe "section-limited visibility" do
      before(:once) do
        @section1 = course.course_sections.create!(name: "Section 1")
        @section2 = course.course_sections.create!(name: "Section 2")

        @student_section1 = user_factory(name: "Student Section 1", account: @account)
        student_in_course(course:, user: @student_section1, section: @section1, active_all: true)

        @student_section2 = user_factory(name: "Student Section 2", account: @account)
        student_in_course(course:, user: @student_section2, section: @section2, active_all: true)

        @section_limited_teacher = user_factory(name: "Section Limited Teacher", account: @account)
        teacher_in_course(
          course:,
          user: @section_limited_teacher,
          section: @section1,
          active_all: true,
          limit_privileges_to_course_section: true
        )
      end

      it "returns only students from teacher's section when teacher has limited section privileges" do
        resolver = GraphQLTypeTester.new(regular_assignment, current_user: @section_limited_teacher)
        result = resolver.resolve("assignedStudents { nodes { _id } }")
        expect(result).to include(@student_section1.id.to_s)
        expect(result).not_to include(@student_section2.id.to_s)
      end

      it "returns all students when teacher has no section limits" do
        resolver = GraphQLTypeTester.new(regular_assignment, current_user: teacher)
        result = resolver.resolve("assignedStudents { nodes { _id } }")
        expect(result).to include(@student_section1.id.to_s)
        expect(result).to include(@student_section2.id.to_s)
      end

      it "respects both section visibility and differentiated assignments" do
        create_adhoc_override_for_assignment(regular_assignment, @student_section1)
        regular_assignment.update!(only_visible_to_overrides: true)

        resolver = GraphQLTypeTester.new(regular_assignment, current_user: @section_limited_teacher)
        result = resolver.resolve("assignedStudents { nodes { _id } }")
        expect(result).to eq([@student_section1.id.to_s])
        expect(result).not_to include(@student_section2.id.to_s)
      end

      it "filters by search term within section-limited scope" do
        resolver = GraphQLTypeTester.new(regular_assignment, current_user: @section_limited_teacher)
        result = resolver.resolve("assignedStudents (filter: { searchTerm: \"Section 1\" }) { nodes { name } }")
        expect(result).to eq([@student_section1.name])
        expect(result).not_to include(@student_section2.name)
      end

      it "returns empty when section-limited teacher has no students in their section assigned to the assignment" do
        create_adhoc_override_for_assignment(regular_assignment, @student_section2)
        regular_assignment.update!(only_visible_to_overrides: true)

        resolver = GraphQLTypeTester.new(regular_assignment, current_user: @section_limited_teacher)
        result = resolver.resolve("assignedStudents { nodes { _id } }")
        expect(result).to be_empty
      end

      it "excludes students with enrollments that are not active by date" do
        course.update!(
          conclude_at: 1.day.ago,
          restrict_enrollments_to_course_dates: true
        )
        course.reload

        @student_concluded = user_factory(name: "Student Concluded", account: @account)
        student_in_course(course:, user: @student_concluded, active_all: true)

        resolver = GraphQLTypeTester.new(regular_assignment, current_user: teacher)
        result = resolver.resolve("assignedStudents { nodes { _id } }")

        expect(result).not_to include(@student_concluded.id.to_s)
        expect(result).not_to include(student.id.to_s)
      end
    end
  end

  describe "assignedToDates field" do
    it "includes assignment overrides when present" do
      override = assignment_override_model(assignment:)
      override.assignment_override_students.build(user: student)
      override.save!

      result = assignment_type.resolve("assignedToDates { id dueAt title base }")
      expect(result).to be_an(Array)
      expect(result.length).to eq(1)
    end
  end

  describe "N+1 query prevention" do
    it "prevents N+1 queries when accessing assignment overrides and dates" do
      # Create assignments with context modules
      module1 = course.context_modules.create!(name: "Module 1")
      assignments = []
      5.times do |i|
        assignment = course.assignments.create!(title: "Assignment #{i}")
        assignment.context_module_tags.create!(context_module: module1, context: course, tag_type: "context_module")
        assignments << assignment
      end

      # Create some overrides
      module1.assignment_overrides.create!

      # Build GraphQL query that accesses fields that could cause N+1 queries
      query = <<~GQL
        query {
          course(id: "#{course.id}") {
            assignmentsConnection {
              nodes {
                id
                visibleToEveryone
                assignmentOverrides {
                  nodes {
                    id
                  }
                }
              }
            }
          }
        }
      GQL

      # Track N+1 queries to module_ids/assignment_context_modules
      module_query_count = 0
      override_query_count = 0

      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |_name, _start, _finish, _id, payload|
        # Check for module_ids N+1 queries
        if /FROM\s+["`]?context_modules["`]?\s+WHERE.*context_modules\.workflow_state.*context_modules\.id.*IN.*SELECT.*context_module_id/i.match?(payload[:sql])
          module_query_count += 1
        end
        # Check for assignment override N+1 queries
        if /FROM\s+["`]?assignment_overrides["`]?\s+WHERE.*assignment_overrides\.assignment_id.*LIMIT\s+1/i.match?(payload[:sql])
          override_query_count += 1
        end
      end

      # Execute the GraphQL query
      result = CanvasSchema.execute(query, context: { current_user: teacher, request: ActionDispatch::TestRequest.create })

      # Should be bulk loading, not N+1 queries
      expect(module_query_count).to be <= 1
      expect(override_query_count).to be <= 1

      # Verify the query succeeded
      expect(result["errors"]).to be_nil
      expect(result.dig("data", "course", "assignmentsConnection", "nodes")).to be_present

      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    it "prevents N+1 queries when accessing overridden date fields (OverrideAssignmentLoader)" do
      # Create multiple assignments with different due dates
      assignments = []
      5.times do |i|
        assignment = course.assignments.create!(
          title: "Assignment #{i}",
          due_at: (i + 1).days.from_now,
          lock_at: (i + 2).days.from_now,
          unlock_at: i.days.from_now
        )
        assignments << assignment
      end

      # Create some overrides that would trigger the loader logic
      assignments.first.assignment_overrides.create!(
        set_type: "CourseSection",
        set_id: course.course_sections.first.id
      )

      # Build GraphQL query that accesses overridden date fields
      query = <<~GQL
        query {
          course(id: "#{course.id}") {
            assignmentsConnection {
              nodes {
                _id
                dueAt
                lockAt
                unlockAt
              }
            }
          }
        }
      GQL

      # Track queries that would indicate N+1 issues in override calculations
      override_query_count = 0
      student_query_count = 0

      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |_name, _start, _finish, _id, payload|
        sql = payload[:sql]

        # Check for individual assignment override queries (N+1 pattern)
        if /assignment_overrides.*WHERE.*assignment_id.*= \?.*LIMIT/i.match?(sql) ||
           /assignment_overrides.*WHERE.*assignment_overrides\.assignment_id IN \(\?\)/i.match?(sql)
          override_query_count += 1
        end

        # Check for individual assignment override student queries (N+1 pattern)
        if /assignment_override_students.*assignment_override_id.*= \?/i.match?(sql)
          student_query_count += 1
        end
      end

      # Execute the GraphQL query
      result = CanvasSchema.execute(query, context: { current_user: teacher, request: ActionDispatch::TestRequest.create })

      # Should use bulk loading from OverrideAssignmentLoader, not individual queries per assignment
      expect(override_query_count).to be <= 2, "Expected ≤2 bulk override queries, got #{override_query_count} (indicates N+1)"
      expect(student_query_count).to be <= 2, "Expected ≤2 bulk student queries, got #{student_query_count} (indicates N+1)"

      # Verify the query succeeded and returned data
      expect(result["errors"]).to be_nil
      expect(result.dig("data", "course", "assignmentsConnection", "nodes")).to be_present
      expect(result.dig("data", "course", "assignmentsConnection", "nodes").length).to eq 5

      ActiveSupport::Notifications.unsubscribe(subscriber)
    end
  end

  describe "postable submission counts" do
    let(:manually_posted_assignment) do
      assignment = course.assignments.create!(
        title: "Test Assignment",
        points_possible: 10,
        submission_types: ["online_text_entry"],
        workflow_state: "published"
      )
      assignment.ensure_post_policy(post_manually: true)
      assignment
    end

    let(:manually_posted_assignment_type) { GraphQLTypeTester.new(manually_posted_assignment, current_user: teacher) }

    let_once(:student2) { student_in_course(course:, active_all: true).user }

    def postable_count_query(assignment_type = manually_posted_assignment_type)
      query = <<~GQL
        submissionsConnection(filter: { postingStatus: postable, includeUnsubmitted: true }) {
          pageInfo {
            totalCount
          }
        }
      GQL
      assignment_type.resolve(query)
    end

    it "excludes submissions without any activity on them" do
      expect(postable_count_query).to eq 0
    end

    it "excludes already posted submissions with feedback" do
      submission = manually_posted_assignment.grade_student(student, grade: 8, grader: teacher).first

      expect do
        manually_posted_assignment.post_submissions(submission_ids: [submission.id])
      end.to change { postable_count_query }.from(1).to(0)
    end

    it "excludes submissions where the student has turned in work but there's no feedback" do
      expect do
        manually_posted_assignment.submit_homework(student, body: "my submission", submission_type: "online_text_entry")
      end.not_to change { postable_count_query }.from(0)
    end

    it "includes unposted graded submissions" do
      expect do
        manually_posted_assignment.grade_student(student, grade: 8, grader: teacher)
      end.to change { postable_count_query }.from(0).to(1)
    end

    it "excludes unposted graded submissions for deactivated students" do
      manually_posted_assignment.grade_student(student, grade: 8, grader: teacher)
      expect do
        course.enrollments.find_by(user: student).deactivate
      end.to change { postable_count_query }.from(1).to(0)
    end

    it "excludes unposted graded submissions for concluded students" do
      manually_posted_assignment.grade_student(student, grade: 8, grader: teacher)
      expect do
        course.enrollments.find_by(user: student).conclude
      end.to change { postable_count_query }.from(1).to(0)
    end

    it "includes unposted excused submissions" do
      expect do
        manually_posted_assignment.grade_student(student, excused: true, grader: teacher)
      end.to change { postable_count_query }.from(0).to(1)
    end

    it "includes unposted submissions with a sticker" do
      submission = manually_posted_assignment.submissions.find_by(user: student)

      expect do
        submission.update!(sticker: "star")
      end.to change { postable_count_query }.from(0).to(1)
    end

    it "includes submissions with unposted non-draft comments" do
      submission = manually_posted_assignment.submissions.find_by(user: student)

      expect do
        submission.submission_comments.create!(
          author: teacher,
          comment: "hidden comment",
          hidden: true
        )
      end.to change { postable_count_query }.from(0).to(1)
    end

    it "excludes submissions with unposted draft comments" do
      submission = manually_posted_assignment.submissions.find_by(user: student)
      expect do
        submission.submission_comments.create!(
          author: teacher,
          comment: "draft comment",
          hidden: true,
          draft: true
        )
      end.not_to change { postable_count_query }.from(0)
    end

    context "section-limited teachers" do
      before do
        @original_teacher = teacher
        @original_student = student
        @limited_section = course.course_sections.create!(name: "Limited Access Section")
        @limited_teacher = teacher_in_course(course:, section: @limited_section, active_all: true).user
        @limited_student = student_in_course(course:, section: @limited_section, active_all: true).user
        Enrollment.limit_privileges_to_course_section!(@course, @limited_teacher, true)
      end

      let(:limited_teacher_assignment_type) { GraphQLTypeTester.new(manually_posted_assignment, current_user: @limited_teacher) }

      it "includes submissions for students in a visible section" do
        expect do
          manually_posted_assignment.grade_student(@limited_student, grade: 8, grader: @original_teacher)
        end.to change { postable_count_query }.from(0).to(1)
      end

      it "excludes submissions for students in a non-visible section" do
        expect do
          manually_posted_assignment.grade_student(@original_student, grade: 8, grader: @original_teacher)
        end.not_to change { postable_count_query(limited_teacher_assignment_type) }.from(0)
      end
    end

    it "treats test (fake) students just like regular students. No special treatment" do
      fake_student = course.student_view_student
      expect do
        manually_posted_assignment.grade_student(fake_student, score: 10, grader: teacher)
      end.to change { postable_count_query }.from(0).to(1)
    end

    it "includes submissions graded with 0" do
      expect do
        manually_posted_assignment.grade_student(student, score: 0, grader: teacher)
      end.to change { postable_count_query }.from(0).to(1)
    end

    it "excludes submissions when their original grade is removed" do
      manually_posted_assignment.grade_student(student, score: 5, grader: teacher)

      expect do
        manually_posted_assignment.grade_student(student, score: nil, grader: teacher)
      end.to change { postable_count_query }.from(1).to(0)
    end

    it "returns 0 when an assignment is assigned to no students" do
      empty_course = course_factory(active_all: true)
      empty_teacher = teacher_in_course(active_all: true, course: empty_course).user
      empty_assignment = empty_course.assignments.create!(
        title: "Empty Assignment",
        points_possible: 10,
        workflow_state: "published"
      )
      empty_type = GraphQLTypeTester.new(empty_assignment, current_user: empty_teacher)

      expect(postable_count_query(empty_type)).to eq 0
    end

    it "excludes students with feedback that were originally assigned and then got unassigned" do
      manually_posted_assignment.grade_student(student, grade: 8, grader: teacher).first

      expect do
        manually_posted_assignment.update!(only_visible_to_overrides: true)
        adhoc_override = manually_posted_assignment.assignment_overrides.create!(set_type: "ADHOC")
        adhoc_override.assignment_override_students.create!(user: student2)
        run_jobs
      end.to change { postable_count_query }.from(1).to(0)
    end
  end

  describe "hideable submission counts" do
    let(:manually_posted_assignment) do
      assignment = course.assignments.create!(
        title: "Test Assignment",
        points_possible: 10,
        submission_types: ["online_text_entry"],
        workflow_state: "published"
      )
      assignment.ensure_post_policy(post_manually: true)
      assignment
    end

    let(:manually_posted_assignment_type) { GraphQLTypeTester.new(manually_posted_assignment, current_user: teacher) }

    let_once(:student2) { student_in_course(course:, active_all: true).user }

    def hideable_count_query(assignment_type = manually_posted_assignment_type)
      query = <<~GQL
        submissionsConnection(filter: { postingStatus: hideable, includeUnsubmitted: true }) {
          pageInfo {
            totalCount
          }
        }
      GQL
      assignment_type.resolve(query)
    end

    it "includes posted submissions" do
      submission = manually_posted_assignment.grade_student(student, grade: 8, grader: teacher).first

      expect do
        manually_posted_assignment.post_submissions(submission_ids: [submission.id])
      end.to change { hideable_count_query }.from(0).to(1)
    end

    it "excludes unposted submissions" do
      manually_posted_assignment.grade_student(student, grade: 8, grader: teacher)

      expect(hideable_count_query).to eq 0
    end

    it "excludes posted submissions for deactivated students" do
      submission = manually_posted_assignment.grade_student(student, grade: 8, grader: teacher).first
      manually_posted_assignment.post_submissions(submission_ids: [submission.id])

      expect do
        course.enrollments.find_by(user: student).deactivate
      end.to change { hideable_count_query }.from(1).to(0)
    end

    it "excludes posted submissions for concluded students" do
      submission = manually_posted_assignment.grade_student(student, grade: 8, grader: teacher).first
      manually_posted_assignment.post_submissions(submission_ids: [submission.id])

      expect do
        course.enrollments.find_by(user: student).conclude
      end.to change { hideable_count_query }.from(1).to(0)
    end

    context "section-limited teachers" do
      before do
        @original_teacher = teacher
        @original_student = student
        @limited_section = course.course_sections.create!(name: "Limited Access Section")
        @limited_teacher = teacher_in_course(course:, section: @limited_section, active_all: true).user
        @limited_student = student_in_course(course:, section: @limited_section, active_all: true).user
        Enrollment.limit_privileges_to_course_section!(@course, @limited_teacher, true)
      end

      let(:limited_teacher_assignment_type) { GraphQLTypeTester.new(manually_posted_assignment, current_user: @limited_teacher) }

      it "includes posted submissions for students in a visible section" do
        submission = manually_posted_assignment.grade_student(@limited_student, grade: 8, grader: @original_teacher).first

        expect do
          manually_posted_assignment.post_submissions(submission_ids: [submission.id])
        end.to change { hideable_count_query }.from(0).to(1)
      end

      it "excludes posted submissions for students in a non-visible section" do
        submission = manually_posted_assignment.grade_student(@original_student, grade: 8, grader: @original_teacher).first
        manually_posted_assignment.post_submissions(submission_ids: [submission.id])

        expect(hideable_count_query(limited_teacher_assignment_type)).to eq 0
      end
    end

    it "treats test (fake) students just like regular students. No special treatment" do
      fake_student = course.student_view_student
      submission = manually_posted_assignment.grade_student(fake_student, score: 10, grader: teacher).first

      expect do
        manually_posted_assignment.post_submissions(submission_ids: [submission.id])
      end.to change { hideable_count_query }.from(0).to(1)
    end

    it "includes posted submissions even when their grade is removed" do
      submission = manually_posted_assignment.grade_student(student, score: 5, grader: teacher).first
      manually_posted_assignment.post_submissions(submission_ids: [submission.id])

      expect do
        manually_posted_assignment.grade_student(student, score: nil, grader: teacher)
      end.not_to change { hideable_count_query }.from(1)
    end

    it "returns 0 when an assignment is assigned to no students" do
      empty_course = course_factory(active_all: true)
      empty_teacher = teacher_in_course(active_all: true, course: empty_course).user
      empty_assignment = empty_course.assignments.create!(
        title: "Empty Assignment",
        points_possible: 10,
        workflow_state: "published"
      )
      empty_type = GraphQLTypeTester.new(empty_assignment, current_user: empty_teacher)

      expect(hideable_count_query(empty_type)).to eq 0
    end

    it "excludes posted students that were originally assigned and then got unassigned" do
      submission = manually_posted_assignment.grade_student(student, grade: 8, grader: teacher).first
      manually_posted_assignment.post_submissions(submission_ids: [submission.id])

      expect do
        manually_posted_assignment.update!(only_visible_to_overrides: true)
        adhoc_override = manually_posted_assignment.assignment_overrides.create!(set_type: "ADHOC")
        adhoc_override.assignment_override_students.create!(user: student2)
        run_jobs
      end.to change { hideable_count_query }.from(1).to(0)
    end
  end
end
