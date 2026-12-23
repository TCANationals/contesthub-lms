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

describe AssignmentsController do
  before :once do
    course_with_teacher(active_all: true)
    student_in_course(active_all: true)
    course_assignment
  end

  def course_assignment(course = nil)
    course ||= @course
    @group = course.assignment_groups.create(name: "some group")
    @assignment = course.assignments.create(
      title: "some assignment",
      assignment_group: @group,
      due_at: 1.week.from_now
    )
    @assignment
  end

  describe "GET 'index'" do
    it "throws 404 error without a valid context id" do
      user_session(@student)
      get "index", params: { course_id: "notvalid" }
      assert_status(404)
    end

    it "returns unauthorized without a valid session" do
      get "index", params: { course_id: @course.id }
      assert_unauthorized
    end

    it "redirects 'disabled', if disabled by the teacher" do
      user_session(@student)
      @course.update_attribute(:tab_configuration, [{ "id" => 3, "hidden" => true }])
      get "index", params: { course_id: @course.id }
      expect(response).to be_redirect
      expect(flash[:notice]).to match(/That page has been disabled/)
    end

    it "sets WEIGHT_FINAL_GRADES in js_env" do
      user_session @teacher
      get "index", params: { course_id: @course.id }

      expect(assigns[:js_env][:WEIGHT_FINAL_GRADES]).to eq(@course.apply_group_weights?)
    end

    it "js_env HAS_ASSIGNMENTS is true when the course has assignments" do
      user_session(@teacher)
      get "index", params: { course_id: @course.id }
      expect(assigns[:js_env][:HAS_ASSIGNMENTS]).to be(true)
    end

    it "js_env HAS_ASSIGNMENTS is false when the course does not have assignments" do
      user_session(@teacher)
      @assignment.workflow_state = "deleted"
      @assignment.save!
      get "index", params: { course_id: @course.id }
      expect(assigns[:js_env][:HAS_ASSIGNMENTS]).to be(false)
    end

    context "course grading scheme defaults" do
      it "sets COURSE_DEFAULT_GRADING_SCHEME_ID to 0 in js_env if default canvas grading scheme is selected" do
        Account.site_admin.enable_feature!(:grading_scheme_updates)

        user_session @teacher
        @course.update_attribute :grading_standard_id, 0
        expect(@course.grading_standard_id).to eq 0

        get "edit", params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:COURSE_DEFAULT_GRADING_SCHEME_ID]).to eq 0
      end

      it "sets COURSE_DEFAULT_GRADING_SCHEME_ID to grading scheme id in js_env if a grading scheme is selected" do
        Account.site_admin.enable_feature!(:grading_scheme_updates)

        user_session @teacher
        @standard = @course.grading_standards.create!(title: "course standard", standard_data: { a: { name: "A", value: "95" }, b: { name: "B", value: "80" }, f: { name: "F", value: "" } })
        @course.update_attribute :grading_standard, @standard
        expect(@course.grading_standard_id).to eq @standard.id

        get "edit", params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:COURSE_DEFAULT_GRADING_SCHEME_ID]).to eq @standard.id
      end

      it "sets COURSE_DEFAULT_GRADING_SCHEME_ID to nil in js_env if course grading schemes are not enabled" do
        Account.site_admin.enable_feature!(:grading_scheme_updates)

        user_session @teacher
        expect(@course.grading_standard_id).to be_nil

        get "edit", params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:COURSE_DEFAULT_GRADING_SCHEME_ID]).to be_nil
      end

      it "sets COURSE_DEFAULT_GRADING_SCHEME_ID to account value if course has none" do
        Account.site_admin.enable_feature!(:grading_scheme_updates)
        gs = GradingStandard.new(context: @course.account, title: "My Grading Standard", data: { "A" => 0.94, "B" => 0, })
        gs.save!
        @course.account.update_attribute :grading_standard_id, gs.id

        user_session @teacher
        get "edit", params: { course_id: @course.id, id: @assignment.id }

        expect(@course.account.grading_standard_id).to eq gs.id
        expect(assigns[:js_env][:COURSE_DEFAULT_GRADING_SCHEME_ID]).to eq gs.id
      end
    end

    context "draft state" do
      it "creates a default group if none exist" do
        user_session(@student)

        get "index", params: { course_id: @course.id }

        expect(@course.reload.assignment_groups.count).to eq 1
      end

      it "separates manage_assignments_edit and manage_grades permissions" do
        user_session(@teacher)
        @course.account.role_overrides.create! role: teacher_role, permission: "manage_assignments_edit", enabled: false
        get "index", params: { course_id: @course.id }
        expect(assigns[:js_env][:PERMISSIONS][:manage_grades]).to be_truthy
        expect(assigns[:js_env][:PERMISSIONS][:manage_assignments_edit]).to be_falsey
        expect(assigns[:js_env][:PERMISSIONS][:manage]).to be_falsey
        expect(assigns[:js_env][:PERMISSIONS][:manage_course]).to be_truthy
      end
    end

    context "assign to differentiation tags" do
      before :once do
        @course.account.tap do |a|
          a.settings[:allow_assign_to_differentiation_tags] = { value: true }
          a.save!
        end
      end

      it "is true if account setting is on" do
        user_session(@teacher)
        get "index", params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:ALLOW_ASSIGN_TO_DIFFERENTIATION_TAGS]).to be true
      end

      it "is false if account setting is off" do
        @course.account.tap do |a|
          a.settings[:allow_assign_to_differentiation_tags] = { value: false }
          a.save!
        end

        user_session(@teacher)
        get "index", params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:ALLOW_ASSIGN_TO_DIFFERENTIATION_TAGS]).to be false
      end

      it "CAN_MANAGE_DIFFERENTIATION_TAGS is true if user can manage tags" do
        user_session(@teacher)
        get "index", params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:CAN_MANAGE_DIFFERENTIATION_TAGS]).to be true
      end

      it "CAN_MANAGE_DIFFERENTIATION_TAGS is false if user cannot manage tags" do
        user_session(@student)
        get "index", params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:CAN_MANAGE_DIFFERENTIATION_TAGS]).to be false
      end
    end
  end

  describe "GET 'show'" do
    it "sets correct breadcrumb with assignment title for old assignments (non-enhancement)" do
      user_session(@student)
      get :show, params: { course_id: @course.id, id: @assignment.id }

      # Check that we have the expected 4 breadcrumbs: Home, Course, Assignments, Assignment ID
      expect(assigns[:_crumbs]).to have(4).items

      # Verify the assignment breadcrumb (4th item) contains the assignment title and URL
      assignment_crumb = assigns[:_crumbs][3]
      expect(assignment_crumb[0]).to eq(@assignment.title)
      expect(assignment_crumb[1]).to include("/courses/#{@course.id}/assignments/#{@assignment.id}")
    end

    it "returns 404 on non-existent assignment" do
      user_session(@student)

      get "show", params: { course_id: @course.id, id: Assignment.maximum(:id) + 100 }
      assert_status(404)
    end

    it "js_env MODULE_ITEM_ID is set when provided in params" do
      user_session(@student)
      a = @course.assignments.create(title: "some assignment")

      get "show", params: { course_id: @course.id, id: a.id, module_item_id: "12345" }
      expect(assigns[:js_env][:MODULE_ITEM_ID]).to eq "12345"
    end

    context "with public course" do
      let(:course) { course_factory(active_all: true, is_public: true) }
      let(:assignment) { assignment_model(course:, submission_types: "online_url") }

      it "doesn't fail on a public course with a nil user" do
        get "show", params: { course_id: course.id, id: assignment.id }
        assert_status(200)
      end

      it "doesn't fail on a public course with a nil user EVEN IF filter_speed_grader_by_student_group is in play" do
        course.root_account.enable_feature!(:filter_speed_grader_by_student_group)
        course.update!(filter_speed_grader_by_student_group: true)
        expect(course.reload.filter_speed_grader_by_student_group).to be_truthy
        get "show", params: { course_id: course.id, id: assignment.id }
        assert_status(200)
      end
    end

    it "returns unauthorized if not enrolled" do
      get "show", params: { course_id: @course.id, id: @assignment.id }
      assert_unauthorized
    end

    it "assigns variables" do
      user_session(@student)
      a = @course.assignments.create(title: "some assignment")

      get "show", params: { course_id: @course.id, id: a.id }
      expect(@course.reload.assignment_groups).not_to be_empty
      expect(assigns[:unlocked]).not_to be_nil
      expect(assigns[:js_env][:media_comment_asset_string]).to eq @student.asset_string
    end

    it "renders student-specific js_env" do
      user_session(@student)
      a = @course.assignments.create(title: "some assignment")
      get "show", params: { course_id: @course.id, id: a.id }
      expect(assigns[:js_env][:SUBMISSION_ID]).to eq a.submissions.find_by(user: @student).id
    end

    it "renders teacher-specific js_env" do
      user_session(@teacher)
      a = @course.assignments.create(title: "some assignment")
      get "show", params: { course_id: @course.id, id: a.id }
      expect(assigns[:js_env][:SUBMISSION_ID]).to be_nil
    end

    context "direct share options" do
      it "shows direct share options when the user can use it" do
        user_session(@teacher)
        get "show", params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:can_direct_share]).to be true
      end

      describe "with manage_course_content_add permission disabled" do
        before do
          RoleOverride.create!(context: @course.account, permission: "manage_course_content_add", role: teacher_role, enabled: false)
        end

        it "does not show direct share options if the course is active" do
          user_session(@teacher)
          get "show", params: { course_id: @course.id, id: @assignment.id }
          expect(assigns[:can_direct_share]).to be false
        end

        describe "when the course is concluded" do
          before do
            @course.complete!
          end

          it "shows direct share options when the user can use it" do
            user_session(@teacher)

            get "show", params: { course_id: @course.id, id: @assignment.id }
            expect(assigns[:can_direct_share]).to be true
          end

          it "does not show direct share options when the user can't use it" do
            user_session(@student)

            get "show", params: { course_id: @course.id, id: @assignment.id }
            expect(assigns[:can_direct_share]).to be false
          end
        end
      end
    end

    it "assigns submission variable if current user and submitted" do
      user_session(@student)
      @assignment.submit_homework(@student, submission_type: "online_url", url: "http://www.google.com")
      get "show", params: { course_id: @course.id, id: @assignment.id }
      expect(response).to be_successful
      expect(assigns[:current_user_submission]).not_to be_nil
    end

    it "doesn't explode when fielding a JSON request" do
      user_session(@student)
      get "show", params: { course_id: @course.id, id: @assignment.id }, format: :json
      expect(response.body).to include("endpoint does not support json")
      expect(response.code.to_i).to eq(400)
    end


    describe "assignments_2_student" do
      before do
        @course.enable_feature!(:assignments_2_student)
        @course.root_account.enable_feature!(:instui_nav)
        @course.save!
      end

      context "when not logged in" do
        it "redirects to the login page for a non-public course" do
          get :show, params: { course_id: @course.id, id: @assignment.id }
          expect(response).to redirect_to(login_url)
        end

        it "renders the 'old' assignment page layout for a public course" do
          @course.update!(is_public: true)
          get :show, params: { course_id: @course.id, id: @assignment.id }
          expect(response).to render_template("assignments/show")
        end
      end

      context "when logged in as a student" do
        before do
          user_session(@student)
        end

        it "sets crumb to the assignment title" do
          get "show", params: { course_id: @course.id, id: @assignment.id }
          expect(assigns[:_crumbs][3][1]).to include("/courses/#{@course.id}/assignments/#{@assignment.id}")
          expect(assigns[:_crumbs][3][0]).to include(@assignment.title)
        end

        it "does not render the 'old' assignment page layout" do
          get :show, params: { course_id: @course.id, id: @assignment.id }
          expect(response).not_to render_template("assignments/show")
        end

        it "renders the old layout in borderless mode" do
          get :show, params: { course_id: @course.id, id: @assignment.id, display: "borderless" }
          expect(response).to render_template("assignments/show")
        end

        it "sets unlock date as a prerequisite for date locked assignment" do
          @assignment.unlock_at = 1.week.from_now
          @assignment.lock_at = 2.weeks.from_now
          @assignment.due_at = 10.days.from_now
          @assignment.submission_types = "online_text_entry"
          @assignment.save!

          get "show", params: { course_id: @course.id, id: @assignment.id }

          expect(assigns[:js_env][:PREREQS][:unlock_at]).to eq(@assignment.unlock_at)
        end

        it "sets the previous assignment as a prerequisite for assignment in module with prerequisite requirement" do
          @mod = @course.context_modules.create!(name: "Module 1")
          @mod2 = @course.context_modules.create!(name: "Module 2")

          @assignment2 = @course.assignments.create(title: "another assignment")

          @tag = @mod.add_item(type: "assignment", id: @assignment.id)
          @mod2.add_item(type: "assignment", id: @assignment2.id)
          @mod.completion_requirements = { @tag.id => { type: "must_mark_done" } }
          @mod2.prerequisites = "module_#{@mod.id}"
          @mod.save!
          @mod2.save!

          get "show", params: { course_id: @course.id, id: @assignment2.id }

          expect(assigns[:js_env][:PREREQS][:items].first[:prev][:title]).to eq(@assignment.title)
        end

        it "sets belongs to unpublished module when assignment is part of a unpublished module" do
          @mod = @course.context_modules.create!(name: "Unpublished module")
          @mod.unpublish
          @mod.add_item(type: "assignment", id: @assignment.id)

          get "show", params: { course_id: @course.id, id: @assignment.id }
          expect(assigns[:js_env][:belongs_to_unpublished_module]).to be(true)
        end

        it "sets stickers_enabled in the ENV" do
          @course.root_account.enable_feature!(:submission_stickers)
          get :show, params: { course_id: @course.id, id: @assignment.id }
          expect(assigns[:js_env][:stickers_enabled]).to be true
        end

        it "sets correct breadcrumb with assignment title for assignment enhancements" do
          user_session(@student)
          get :show, params: { course_id: @course.id, id: @assignment.id }

          # Check that we have the expected 4 breadcrumbs: Home, Course, Assignments, Assignment ID
          expect(assigns[:_crumbs]).to have(4).items

          # Verify the assignment breadcrumb (4th item) contains the assignment title and URL
          assignment_crumb = assigns[:_crumbs][3]
          expect(assignment_crumb[0]).to eq(@assignment.title)
          expect(assignment_crumb[1]).to include("/courses/#{@course.id}/assignments/#{@assignment.id}")
        end
      end
    end

    describe "assignment_enhancements_teacher_view" do
      before do
        @course.enable_feature!(:assignment_enhancements_teacher_view)
        @course.save!
      end

      it "does not render the 'old' assignment page layout" do
        get :show, params: { course_id: @course.id, id: @assignment.id }
        expect(response).not_to render_template("assignments/show")
      end
    end

    describe "assignment_edit_enhancements_teacher_view" do
      before do
        @course.root_account.enable_feature!(:assignment_edit_enhancements_teacher_view)
        @course.save!
      end

      it "does not render the 'old' edit assignment page layout" do
        user_session(@teacher)
        get :edit, params: { course_id: @course.id, id: @assignment.id }
        expect(response).not_to render_template("assignments/edit")
      end

      it "does not render the 'old' create assignment page layout" do
        user_session(@teacher)
        get :new, params: { course_id: @course.id }
        expect(response).not_to render_template("assignments/edit")
      end
    end

    it "sets first_annotation_submission to true if it's the first submission and the assignment is annotatable" do
      user_session(@student)
      attachment = attachment_model(content_type: "application/pdf", display_name: "file.pdf", user: @teacher)
      assignment = @course.assignments.create!(
        title: "annotate",
        annotatable_attachment: attachment,
        submission_types: "student_annotation"
      )
      get :show, params: { course_id: @course.id, id: assignment.id }
      expect(assigns(:first_annotation_submission)).to be true
      expect(assigns.dig(:js_env, :FIRST_ANNOTATION_SUBMISSION)).to be true
    end

    it "sets first_annotation_submission to false if the assignment is not annotatable" do
      user_session(@student)
      assignment = @course.assignments.create!(title: "text", submission_types: "text_entry")
      get :show, params: { course_id: @course.id, id: assignment.id }
      expect(assigns(:first_annotation_submission)).to be false
      expect(assigns.dig(:js_env, :FIRST_ANNOTATION_SUBMISSION)).to be false
    end

    it "sets first_annotation_submission to false if the student has already submitted" do
      user_session(@student)
      attachment = attachment_model(content_type: "application/pdf", display_name: "file.pdf", user: @teacher)
      assignment = @course.assignments.create!(
        title: "annotate",
        annotatable_attachment: attachment,
        submission_types: "student_annotation"
      )
      assignment.submit_homework(
        @student,
        submission_type: "student_annotation",
        annotatable_attachment_id: attachment.id
      )
      get :show, params: { course_id: @course.id, id: assignment.id }
      expect(assigns(:first_annotation_submission)).to be false
      expect(assigns.dig(:js_env, :FIRST_ANNOTATION_SUBMISSION)).to be false
    end

    describe "js_env" do
      before do
        user_session @teacher
      end

      describe "filter_speed_grader_by_student_group" do
        it "is included in the SETTINGS hash" do
          get :show, params: { course_id: @course.id, id: @assignment.id }
          expect(assigns[:js_env][:SETTINGS]).to have_key :filter_speed_grader_by_student_group
        end

        describe "setting value" do
          context "when the course has the 'Filter SpeedGrader by Student Group' setting enabled" do
            before(:once) do
              @course.root_account.enable_feature!(:filter_speed_grader_by_student_group)
              @course.update!(filter_speed_grader_by_student_group: true)

              category = @course.group_categories.create!(name: "category")
              category.create_groups(2)
            end

            let(:category) { @course.group_categories.first }
            let(:group_filter_setting) { assigns[:js_env][:SETTINGS][:filter_speed_grader_by_student_group] }

            it "is set to true for non-group assignments" do
              get :show, params: { course_id: @course.id, id: @assignment.id }
              expect(group_filter_setting).to be true
            end

            it "is set to true for group assignments that grade students individually" do
              @assignment.update!(group_category: category, grade_group_students_individually: true)
              get :show, params: { course_id: @course.id, id: @assignment.id }
              expect(group_filter_setting).to be true
            end

            it "is set to false for non-group assignments that do not grade students individually" do
              @assignment.update!(group_category: category)
              get :show, params: { course_id: @course.id, id: @assignment.id }
              expect(group_filter_setting).to be false
            end

          end
        end

        context "when filter_speed_grader_by_student_group? is true" do
          before :once do
            @course.root_account.enable_feature!(:filter_speed_grader_by_student_group)
            @course.update!(filter_speed_grader_by_student_group: true)

            category = @course.group_categories.create!(name: "category")
            category.create_groups(2)
          end

          it "includes all group categories for the course if the assignment does not belong to a specific category" do
            get :show, params: { course_id: @course.id, id: @assignment.id }
            group_category_ids = assigns[:js_env][:group_categories].pluck("id")
            expect(group_category_ids).to eq @course.group_categories.map(&:id)
          end

          it "includes only the relevant group category if the assignment is a group assignment" do
            assignment_category = @course.group_categories.create!(name: "special category")
            @assignment.update!(group_category: assignment_category, grade_group_students_individually: true)

            get :show, params: { course_id: @course.id, id: @assignment.id }
            group_category_ids = assigns[:js_env][:group_categories].pluck("id")
            expect(group_category_ids).to contain_exactly(assignment_category.id)
          end

          it "includes the gradebook settings student group id if the group is valid for this assignment" do
            first_group_id = @course.groups.first.id.to_s
            @teacher.preferences[:gradebook_settings] = {
              @course.global_id => {
                "filter_rows_by" => {
                  "student_group_id" => first_group_id
                }
              }
            }
            get :show, params: { course_id: @course.id, id: @assignment.id }
            expect(assigns[:js_env][:selected_student_group_id]).to eq first_group_id
          end

          it "does not set selected_student_group_id if the selected group is not eligible for this assignment" do
            @teacher.preferences[:gradebook_settings] = {
              @course.global_id => {
                "filter_rows_by" => {
                  "student_group_id" => @course.groups.first.id.to_s
                }
              }
            }

            assignment_category = @course.group_categories.create!(name: "special category")
            @assignment.update!(group_category: assignment_category)

            get :show, params: { course_id: @course.id, id: @assignment.id }
            expect(assigns[:js_env]).not_to include(:selected_student_group_id)
          end

          it "does not set selected_student_group_id if no group is selected" do
            get :show, params: { course_id: @course.id, id: @assignment.id }
            expect(assigns[:js_env]).not_to include(:selected_student_group_id)
          end

          it "does not set selected_student_group_id if the selected group has been deleted" do
            @teacher.preferences[:gradebook_settings] = {
              @course.id => {
                "filter_rows_by" => {
                  "student_group_id" => @course.groups.second.id.to_s
                }
              }
            }
            @course.groups.second.destroy!

            get :show, params: { course_id: @course.id, id: @assignment.id }
            expect(assigns[:js_env]).not_to include(:selected_student_group_id)
          end

          context "differentiation tags" do
            before do
              Account.default.settings[:allow_assign_to_differentiation_tags] = { value: true }
              Account.default.save!
              Account.default.reload
              @non_collab_category = GroupCategory.create!(context: @course, name: "Tag Category", non_collaborative: true)
            end

            it "returns non collaborative group categories if the user has the correct permissions" do
              get :show, params: { course_id: @course.id, id: @assignment.id }
              group_category_ids = assigns[:js_env][:group_categories].pluck("id")
              expect(group_category_ids).to eq @course.active_combined_group_and_differentiation_tag_categories.map(&:id)
              expect(group_category_ids).to include(@non_collab_category.id)
            end

            it "returns only the normal group categories if the user does not have the correct manage tag permissions" do
              RoleOverride::GRANULAR_MANAGE_TAGS_PERMISSIONS.each do |permission|
                @course.account.role_overrides.create!(
                  permission:,
                  role: teacher_role,
                  enabled: false
                )
              end
              get :show, params: { course_id: @course.id, id: @assignment.id }
              group_category_ids = assigns[:js_env][:group_categories].pluck("id")
              expect(group_category_ids).to eq @course.group_categories.map(&:id)
              expect(group_category_ids).not_to include(@non_collab_category.id)
            end
          end
        end

        context "when filter_speed_grader_by_student_group? is false" do
          it "does not include the course group categories" do
            @course.group_categories.create!(name: "category")
            get :show, params: { course_id: @course.id, id: @assignment.id }
            expect(assigns[:js_env]).not_to have_key :group_categories
          end

          it "does not include the gradebook settings student group id" do
            @teacher.preferences[:gradebook_settings] = {
              @course.id => {
                "filter_rows_by" => {
                  "student_group_id" => "23"
                }
              }
            }
            get :show, params: { course_id: @course.id, id: @assignment.id }
            expect(assigns[:js_env]).not_to have_key :selected_student_group_id
          end
        end
      end

      describe "speed_grader_url" do
        it "is included when user can view SpeedGrader and assignment is published" do
          user_session @teacher
          get :show, params: { course_id: @course.id, id: @assignment.id }
          expect(assigns[:js_env]).to have_key :speed_grader_url
        end

        it "is not included when user cannot view SpeedGrader" do
          user_session @student
          get :show, params: { course_id: @course.id, id: @assignment.id }
          expect(assigns[:js_env]).not_to have_key :speed_grader_url
        end

        it "is not included when assignment is not published" do
          @assignment.unpublish
          user_session @teacher
          get :show, params: { course_id: @course.id, id: @assignment.id }
          expect(assigns[:js_env]).not_to have_key :speed_grader_url
        end

      end

      context "when viewing as a student with the assignments_2_student flag enabled" do
        let(:course) { @course }
        let(:assignment) { @assignment }
        let(:student) { @student }

        before do
          course.enable_feature!(:assignments_2_student)
          assignment.update!(submission_types: "online_upload")
          user_session(student)
        end

        describe "CONTEXT_MODULE_ITEM" do
          context "when viewing an assignment with a 'mark as done' requirement" do
            let(:module1) { course.context_modules.create!(name: "a module") }
            let(:module1_assignment_item) { module1.content_tags.find_by!(content_type: "Assignment", content_id: assignment.id) }

            before do
              module1.add_item(id: assignment.id, type: "assignment")
              module1.completion_requirements = [{ id: module1_assignment_item.id, type: "must_mark_done" }]
              module1.save!

              module1.context_module_progressions.create!(user: student)
            end

            it "sets 'id' to the module item ID" do
              get :show, params: { course_id: course.id, id: assignment.id }
              expect(assigns[:js_env][:CONTEXT_MODULE_ITEM][:id]).to eq module1_assignment_item.id
            end

            it "sets 'module_id' to the module ID" do
              get :show, params: { course_id: course.id, id: assignment.id }
              expect(assigns[:js_env][:CONTEXT_MODULE_ITEM][:module_id]).to eq module1.id
            end

            it "sets 'done' to true if the user has completed the item" do
              module1_assignment_item.context_module_action(student, :done)

              get :show, params: { course_id: course.id, id: assignment.id }
              expect(assigns[:js_env][:CONTEXT_MODULE_ITEM][:done]).to be true
            end

            it "sets 'done' to false if the user has not completed the item" do
              get :show, params: { course_id: course.id, id: assignment.id }
              expect(assigns[:js_env][:CONTEXT_MODULE_ITEM][:done]).to be false
            end

            it "uses the module item ID specified by the 'module_item_id' param if one is passed in" do
              module2 = course.context_modules.create!(name: "another module")
              module2.add_item(id: assignment.id, type: "assignment")

              module2_assignment_item = module2.content_tags.find_by!(content_type: "Assignment", content_id: assignment.id)
              module2.completion_requirements = [{ id: module2_assignment_item.id, type: "must_mark_done" }]
              module2.save!

              get :show, params: { course_id: course.id, id: assignment.id, module_item_id: module2_assignment_item.id }
              expect(assigns[:js_env][:CONTEXT_MODULE_ITEM][:id]).to eq module2_assignment_item.id
            end
          end

          it "is not included when the assignment does not have a 'mark as done' requirement" do
            get :show, params: { course_id: course.id, id: assignment.id }

            expect(assigns[:js_env]).not_to have_key :CONTEXT_MODULE_ITEM
          end
        end
      end

      it "sets can_manage_groups permissions in the ENV" do
        get :show, params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:PERMISSIONS]).to include can_manage_groups: true
      end

      it "does not sets can_edit_grades permissions in the ENV for students" do
        get :show, params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:PERMISSIONS]).not_to include :can_edit_grades
      end

      it "sets manage_rubrics to true for user with only manage_assignments_edit" do
        custom_role = custom_teacher_role("NoRubricsTeacher", account: @course.account)
        @course.account.role_overrides.create!(role: custom_role, permission: :manage_rubrics, enabled: false)
        @course.account.role_overrides.create!(role: custom_role, permission: :manage_assignments_edit, enabled: true)
        custom_teacher = course_with_user("TeacherEnrollment", {
                                            active_all: true,
                                            course: @course,
                                            role: custom_role
                                          }).user
        user_session(custom_teacher)

        get :show, params: { course_id: @course.id, id: @assignment.id }

        expect(assigns[:js_env][:PERMISSIONS]).to include manage_rubrics: true
      end

      context "default_due_time" do
        before do
          Account.default.update(settings: { default_due_time: { value: "22:00:00" } })
          user_session(@teacher)
        end

        it "sets DEFAULT_DUE_TIME in the ENV" do
          get :show, params: { course_id: @course.id, id: @assignment.id }
          expect(assigns[:js_env][:DEFAULT_DUE_TIME]).to eq "22:00:00"
        end
      end

      context "assigned_rubric and rubric_association" do
        before do
          Account.site_admin.enable_feature!(:enhanced_rubrics_assignments)
          @course.enable_feature!(:enhanced_rubrics)
          rubric = @course.rubrics.create! { |r| r.user = @teacher }
          rubric_association_params = ActiveSupport::HashWithIndifferentAccess.new({
                                                                                     hide_score_total: "0",
                                                                                     purpose: "grading",
                                                                                     skip_updating_points_possible: false,
                                                                                     update_if_existing: true,
                                                                                     use_for_grading: "1",
                                                                                     association_object: @assignment
                                                                                   })
          rubric_assoc = RubricAssociation.generate(@teacher, rubric, @course, rubric_association_params)
          @assignment.rubric_association = rubric_assoc
          @assignment.save!
        end

        it "sets assigned_rubric and rubric_association in the ENV when FF is ON" do
          get :show, params: { course_id: @course.id, id: @assignment.id }
          expect(assigns[:js_env][:assigned_rubric][:id]).to eq @assignment.rubric_association.rubric_id
          expect(assigns[:js_env][:assigned_rubric][:title]).to eq "Unnamed Course Rubric"
          expect(assigns[:js_env][:assigned_rubric][:can_update]).to be_truthy
          expect(assigns[:js_env][:assigned_rubric][:association_count]).to eq 1
          expect(assigns[:js_env][:rubric_association][:id]).to eq @assignment.rubric_association.id
        end

        it "does not set assigned_rubric and rubric_association in the ENV when FF is OFF" do
          Account.site_admin.disable_feature!(:enhanced_rubrics_assignments)
          get :show, params: { course_id: @course.id, id: @assignment.id }
          expect(assigns[:js_env][:assigned_rubric]).to be_nil
          expect(assigns[:js_env][:rubric_association]).to be_nil
        end

      end
    end

    context "assign to differentiation tags" do
      before :once do
        @course.account.tap do |a|
          a.settings[:allow_assign_to_differentiation_tags] = { value: true }
          a.save!
        end
      end

      it "is true if account setting is on" do
        user_session(@teacher)
        get "show", params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:ALLOW_ASSIGN_TO_DIFFERENTIATION_TAGS]).to be true
      end

      it "is false if account setting is off" do
        @course.account.tap do |a|
          a.settings[:allow_assign_to_differentiation_tags] = { value: false }
          a.save!
        end

        user_session(@teacher)
        get "show", params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:ALLOW_ASSIGN_TO_DIFFERENTIATION_TAGS]).to be false
      end

      it "CAN_MANAGE_DIFFERENTIATION_TAGS is true if user can manage tags" do
        user_session(@teacher)
        get "show", params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:CAN_MANAGE_DIFFERENTIATION_TAGS]).to be true
      end

      it "CAN_MANAGE_DIFFERENTIATION_TAGS is false if user cannot manage tags" do
        user_session(@student)
        get "show", params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:CAN_MANAGE_DIFFERENTIATION_TAGS]).to be false
      end
    end

    context "js_env CAN_EDIT_ASSIGNMENTS" do
      it "sets CAN_EDIT_ASSIGNMENTS in js_env as true if current user has assignment edit permissions" do
        user_session(@teacher)
        get :show, params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:CAN_EDIT_ASSIGNMENTS]).to be(true)
      end

      it "sets CAN_EDIT_ASSIGNMENTS in js_env as false if current user does not have assignment edit permissions" do
        user_session(@teacher)
        @course.account.role_overrides.create! role: teacher_role, permission: "manage_assignments_edit", enabled: false
        get :show, params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:CAN_EDIT_ASSIGNMENTS]).to be(false)
      end
    end

    it "shows assignment was submitted successfully alert if submitted in url" do
      user_session(@student)
      get :show, params: { course_id: @course.id, id: @assignment.id, submitted: 0 }
      expect(flash[:notice]).to match(/Assignment successfully submitted./)
    end
  end

  describe "GET 'syllabus'" do
    it "requires authorization" do
      # controller.use_rails_error_handling!
      get "syllabus", params: { course_id: @course.id }
      assert_unauthorized
    end

    it "redirects 'disabled', if disabled by the teacher" do
      user_session(@student)
      @course.update_attribute(:tab_configuration, [{ "id" => 1, "hidden" => true }])
      get "syllabus", params: { course_id: @course.id }
      expect(response).to be_redirect
      expect(flash[:notice]).to match(/That page has been disabled/)
    end

    it "assigns variables" do
      @course.update_attribute(:syllabus_body, "<p>Here is your syllabus.</p>")
      user_session(@student)
      get "syllabus", params: { course_id: @course.id }
      expect(assigns[:syllabus_body]).not_to be_nil
    end

    context "with file links in syllabus body" do
      before :once do
        @image = attachment_model(context: @course, display_name: "file.jpg")
        @video = attachment_model(context: @course, display_name: "file.mp4", media_entry_id: "cat_hugs")
        @doc = attachment_model(context: @course, display_name: "file.docx")
        @course.public_syllabus = true
        @course.syllabus_body = <<~HTML
          <p><img id="#{@image.id}" src="/courses/#{@course.id}/files/#{@image.id}/preview" alt="test-1.jpg" /></p>
          <p><iframe style="width: 300px; height: 225px; display: inline-block;" title="Video player for cat_hugs.mp4" data-media-type="video" src="/media_attachments_iframe/#{@video.id}" loading="lazy" allowfullscreen="allowfullscreen" allow="fullscreen" data-media-id="#{@video.media_entry_id}"></iframe></p>
          <p><a class="instructure_file_link auto_open" title="Link" href="/courses/#{@course.id}/files/#{@doc.id}?wrap=1" target="_blank" rel="noopener" data-canvas-previewable="true">#{@doc.display_name}</a></p>
        HTML
        @course.saving_user = @teacher
        @course.save!
      end

      shared_examples "with 'disable_file_verifiers_in_public_syllabus' feature flag enabled" do
        before :once do
          # The course is using the site_admin account by default, and it was having
          # caching issues if I tried to enable the feature flag on the course's root account.
          @course.root_account.enable_feature!(:disable_file_verifiers_in_public_syllabus)
        end

        it "adds location tags to file URLs instead of verifiers" do
          get "syllabus", params: { course_id: @course.id }
          body = assigns[:syllabus_body]
          expect(body).to include("src=\"/courses/#{@course.id}/files/#{@image.id}/preview?location=course_syllabus_#{@course.id}\"")
          expect(body).to include("src=\"/media_attachments_iframe/#{@video.id}?location=course_syllabus_#{@course.id}\"")
          expect(body).to include("href=\"/courses/#{@course.id}/files/#{@doc.id}?location=course_syllabus_#{@course.id}&amp;wrap=1\"")
          expect(body).not_to include("verifier=")
        end

        context "sharding" do
          specs_require_sharding

          it "handles short form cross-shard file URLs" do
            @shard1.activate do
              user_model
              @course.enroll_teacher(@user)
              @image1 = attachment_model(context: @user, display_name: "file1.jpg")
              @video1 = attachment_model(context: @user, display_name: "file1.mp4", media_entry_id: "cat_hugs1")
              @doc1 = attachment_model(context: @user, display_name: "file1.docx")
            end

            syllabus_body = <<~HTML
              <p><img id="#{@image1.id}" src="/users/#{Shard.short_id_for(@user.id)}/files/#{Shard.short_id_for(@image1.id)}/preview" alt="test-1.jpg" /></p>
              <p><iframe style="width: 300px; height: 225px; display: inline-block;" title="Video player for cat_hugs.mp4" data-media-type="video" src="/media_attachments_iframe/#{Shard.short_id_for(@video1.id)}" loading="lazy" allowfullscreen="allowfullscreen" allow="fullscreen" data-media-id="#{@video1.media_entry_id}"></iframe></p>
              <p><a class="instructure_file_link auto_open" title="Link" href="/users/#{Shard.short_id_for(@user.id)}/files/#{Shard.short_id_for(@doc1.id)}?wrap=1" target="_blank" rel="noopener" data-canvas-previewable="true">#{@doc1.display_name}</a></p>
            HTML

            @course.updating_user = @user
            @course.update!(syllabus_body:)

            get "syllabus", params: { course_id: @course.id }

            body = assigns[:syllabus_body]
            expect(body).to include("src=\"/users/#{Shard.short_id_for(@user.id)}/files/#{Shard.short_id_for(@image1.global_id)}/preview?location=course_syllabus_#{@course.id}\"")
            expect(body).to include("src=\"/media_attachments_iframe/#{Shard.short_id_for(@video1.global_id)}?location=course_syllabus_#{@course.id}\"")
            expect(body).to include("href=\"/users/#{Shard.short_id_for(@user.id)}/files/#{Shard.short_id_for(@doc1.global_id)}?location=course_syllabus_#{@course.id}&amp;wrap=1\"")
            expect(body).not_to include("verifier=")
          end
        end
      end

      context "when context grants :read permission to current_user" do
        it_behaves_like "with 'disable_file_verifiers_in_public_syllabus' feature flag enabled"

        it "doesn't make files publicly available" do
          user_session(@student)

          get "syllabus", params: { course_id: @course.id }
          body = assigns[:syllabus_body]
          expect(body).to include("src=\"/courses/#{@course.id}/files/#{@image.id}/preview?location=course_syllabus_#{@course.id}\"")
          expect(body).to include("src=\"/media_attachments_iframe/#{@video.id}?location=course_syllabus_#{@course.id}\"")
          expect(body).to include("href=\"/courses/#{@course.id}/files/#{@doc.id}?location=course_syllabus_#{@course.id}&amp;wrap=1\"")
          expect(body).not_to include("verifier=")
        end
      end

      context "when no user is logged in" do
        it_behaves_like "with 'disable_file_verifiers_in_public_syllabus' feature flag enabled"

        it "does make files publicly available with public syllabus when user does not have access" do
          @image.root_account.disable_feature!(:disable_adding_uuid_verifier_in_api)
          get "syllabus", params: { course_id: @course.id }
          body = assigns[:syllabus_body]
          expect(body).to include("src=\"/courses/#{@course.id}/files/#{@image.id}/preview?location=course_syllabus_#{@course.id}\"")
          expect(body).to include("src=\"/media_attachments_iframe/#{@video.id}?location=course_syllabus_#{@course.id}\"")
          expect(body).to include("href=\"/courses/#{@course.id}/files/#{@doc.id}?location=course_syllabus_#{@course.id}&amp;wrap=1\"")
          expect(body).not_to include("verifier=")
        end

        it "preserves existing UUIDs in saved HTML when flag is enabled" do
          existing_uuid = @image.uuid
          @course.syllabus_body = <<~HTML
            <p><img src="/courses/#{@course.id}/files/#{@image.id}/preview?verifier=#{existing_uuid}" alt="test.jpg" /></p>
          HTML
          @course.save!

          get "syllabus", params: { course_id: @course.id }
          body = assigns[:syllabus_body]
          expect(body).to include("verifier=#{existing_uuid}")
          expect(body).to include("location=course_syllabus_#{@course.id}")
        end
      end
    end
  end

  describe "PUT 'toggle_mute'" do
    it "requires authorization" do
      put "toggle_mute", params: { course_id: @course.id, assignment_id: @assignment.id, status: true }, format: "json"
      assert_unauthorized
    end

    context "while logged in" do
      before do
        user_session(@teacher)
      end

      it "mutes if status is true" do
        @assignment.update!(muted: false)
        put "toggle_mute", params: { course_id: @course.id, assignment_id: @assignment.id, status: true }, format: "json"
        @assignment.reload
        expect(@assignment).to be_muted
      end

      it "unmutes if status is false" do
        @assignment.update_attribute(:muted, true)
        put "toggle_mute", params: { course_id: @course.id, assignment_id: @assignment.id, status: false }, format: "json"
        @assignment.reload
        expect(@assignment).not_to be_muted
      end
    end
  end

  describe "GET 'new'" do
    it "requires authorization" do
      # controller.use_rails_error_handling!
      get "new", params: { course_id: @course.id }
      assert_unauthorized
    end

    it "defaults to unpublished for draft state" do
      user_session(@teacher)
      @course.require_assignment_group

      get "new", params: { course_id: @course.id }

      expect(assigns[:assignment].workflow_state).to eq "unpublished"
    end

    it "sets the root folder ID in the ENV" do
      user_session(@teacher)
      root_folder = Folder.root_folders(@course).first
      get "new", params: { course_id: @course.id, id: @assignment.id }
      expect(assigns[:js_env][:ROOT_FOLDER_ID]).to eq root_folder.id
    end

    it "set active_tab to assignments" do
      user_session(@teacher)
      get "new", params: { course_id: @course.id }
      expect(assigns[:active_tab]).to eq("assignments")
    end

    it "js_env GROUP_CATEGORIES excludes non_collaborative categories regardless of allow_assign_to_differentiation_tags? setting state" do
      @course.account.settings[:allow_assign_to_differentiation_tags] = { value: true }
      @course.account.save!
      @course.account.reload

      user_session(@teacher)
      @course.group_categories.create!(name: "non_colaborative_category", non_collaborative: true)
      regular_category = @course.group_categories.create!(name: "regular_category")

      get :new, params: { course_id: @course.id }
      expect(assigns[:js_env][:GROUP_CATEGORIES].pluck(:id)).to match_array [regular_category.id]

      @course.account.settings[:allow_assign_to_differentiation_tags] = { value: false }
      @course.account.save!
      @course.account.reload

      get :new, params: { course_id: @course.id }
      expect(assigns[:js_env][:GROUP_CATEGORIES].pluck(:id)).to match_array [regular_category.id]
    end
  end

  describe "POST 'create'" do
    it "requires authorization" do
      # controller.use_rails_error_handling!
      post "create", params: { course_id: @course.id, assignment: { title: "some assignment" } }
      assert_unauthorized
    end

    it "creates assignment" do
      user_session(@student)
      post "create", params: { course_id: @course.id, assignment: { title: "some assignment" } }
      expect(assigns[:assignment]).not_to be_nil
      expect(assigns[:assignment].title).to eql("some assignment")
      expect(assigns[:assignment].context_id).to eql(@course.id)
    end

    it "creates assignment when no groups exist yet" do
      user_session(@student)
      post "create", params: { course_id: @course.id, assignment: { title: "some assignment", assignment_group_id: "" } }
      expect(assigns[:assignment]).not_to be_nil
      expect(assigns[:assignment].title).to eql("some assignment")
      expect(assigns[:assignment].context_id).to eql(@course.id)
    end

    it "rejects a mixed unsupported submission type without creating an assignment" do
      user_session(@teacher)
      expect do
        post "create", params: { course_id: @course.id, assignment: { title: "Unsupported", submission_types: %w[online_upload discussion_topic] } }, format: :json
      end.not_to change { @course.assignments.count }
      expect(response).to have_http_status(:bad_request)
    end

    it "defaults to unpublished if draft state is enabled" do
      user_session(@teacher)
      post "create", params: { course_id: @course.id, assignment: { title: "some assignment" } }
      expect(assigns[:assignment]).to be_unpublished
    end

    it "assigns to a group" do
      user_session(@student)
      group2 = @course.assignment_groups.create!(name: "group2")
      post "create", params: { course_id: @course.id, assignment: { title: "some assignment", assignment_group_id: group2.to_param } }
      expect(assigns[:assignment]).not_to be_nil
      expect(assigns[:assignment].title).to eql("some assignment")
      expect(assigns[:assignment].context_id).to eql(@course.id)
      expect(assigns[:assignment].assignment_group).to eq group2
    end

    it "does not assign to a group from a different course" do
      user_session(@student)
      course2 = Account.default.courses.create!
      group2 = course2.assignment_groups.create!(name: "group2")
      post "create", params: { course_id: @course.id, assignment: { title: "some assignment", assignment_group_id: group2.to_param } }
      expect(response).to be_not_found
    end

    it "sets important_dates if provided" do
      user_session(@teacher)
      post "create", params: { course_id: @course.id, assignment: { important_dates: true } }
      expect(assigns[:assignment].important_dates).to be true
    end

  end

  describe "GET 'edit'" do
    include_context "grading periods within controller" do
      let(:course) { @course }
      let(:teacher) { @teacher }
      let(:request_params) { [:edit, params: { course_id: course, id: @assignment }] }
    end

    it "js_env CANCEL_TO points to assignments" do
      user_session(@teacher)
      get "new", params: { course_id: @course.id, id: @assignment.id }
      expect(assigns[:js_env][:CANCEL_TO]).to include("assignments")
    end

    it "sets the root folder ID in the ENV" do
      user_session(@teacher)
      root_folder = Folder.root_folders(@course).first
      get "edit", params: { course_id: @course.id, id: @assignment.id }
      expect(assigns[:js_env][:ROOT_FOLDER_ID]).to eq root_folder.id
    end

    it "sets can_manage_groups permissions in the ENV" do
      user_session(@teacher)
      get "edit", params: { course_id: @course.id, id: @assignment.id }
      expect(assigns[:js_env][:PERMISSIONS]).to include can_manage_groups: true
    end

    it "sets can_edit_grades permissions in the ENV for teachers" do
      user_session(@teacher)
      get "edit", params: { course_id: @course.id, id: @assignment.id }
      expect(assigns[:js_env][:PERMISSIONS]).to include can_edit_grades: true
    end

    it "sets manage_rubrics to true for user with only manage_assignments_edit" do
      custom_role = custom_teacher_role("NoRubricsTeacher", account: @course.account)
      @course.account.role_overrides.create!(role: custom_role, permission: :manage_rubrics, enabled: false)
      @course.account.role_overrides.create!(role: custom_role, permission: :manage_assignments_edit, enabled: true)
      custom_teacher = course_with_user("TeacherEnrollment", {
                                          active_all: true,
                                          course: @course,
                                          role: custom_role
                                        }).user
      user_session(custom_teacher)

      get "edit", params: { course_id: @course.id, id: @assignment.id }

      expect(assigns[:js_env][:PERMISSIONS]).to include manage_rubrics: true
    end

    it "requires authorization" do
      # controller.use_rails_error_handling!
      get "edit", params: { course_id: @course.id, id: @assignment.id }
      assert_unauthorized
    end

    it "finds assignment" do
      user_session(@student)
      get "edit", params: { course_id: @course.id, id: @assignment.id }
      expect(assigns[:assignment]).to eql(@assignment)
    end

    it "bootstraps the correct assignment info to js_env" do
      user_session(@teacher)

      get "edit", params: { course_id: @course.id, id: @assignment.id }
      expect(assigns[:js_env][:ASSIGNMENT]["id"]).to eq @assignment.id
      expect(assigns[:js_env][:ASSIGNMENT_OVERRIDES]).to eq []
      expect(assigns[:js_env][:COURSE_ID]).to eq @course.id
    end

    context "when the account has suppress_assignments setting on" do
      before do
        account = @course.root_account
        account.settings[:suppress_assignments] = true
        account.save
      end

      it "reflects assignment.suppress_assignment when given query parameter suppress_assignment" do
        user_session(@teacher)
        expect(@assignment.suppress_assignment).to be(false) # default
        get "edit", params: { course_id: @course.id, id: @assignment.id, suppress_assignment: true }
        expect(assigns[:assignment]).to eql(@assignment)
        expect(assigns[:assignment].suppress_assignment).to be(true)
      end
    end

    context "redirects" do
      before do
        user_session(@teacher)
      end

      it "to quiz" do
        assignment_quiz [], course: @course
        get "edit", params: { course_id: @course.id, id: @quiz.assignment.id }
        expect(response).to redirect_to controller.edit_course_quiz_path(@course, @quiz)
      end


      it "includes return_to" do
        assignment_quiz [], course: @course
        get "edit", params: { course_id: @course.id, id: @quiz.assignment.id, return_to: "flibberty" }
        expect(response.redirect_url).to match(/\?return_to=flibberty/)
      end
    end


    describe "ANNOTATED_DOCUMENT" do
      before(:once) do
        @attachment = attachment_model(content_type: "application/pdf", display_name: "file.pdf", user: @teacher)
        @assignment.update!(annotatable_attachment: @attachment)
      end

      before do
        @assignment.update!(annotatable_attachment: @attachment)
        user_session(@teacher)
      end

      it "is not present when the assignment is not annotatable" do
        @assignment.update!(annotatable_attachment: nil)
        get :edit, params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env]).not_to have_key(:ANNOTATED_DOCUMENT)
      end

      it "contains the attachment id when the assignment is annotatable" do
        get :edit, params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:ANNOTATED_DOCUMENT][:id]).to eq @assignment.annotatable_attachment_id
      end

      it "contains the attachment display_name when the assignment is annotatable" do
        get :edit, params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:ANNOTATED_DOCUMENT][:display_name]).to eq @attachment.display_name
      end

      it "contains the attachment context_type when the assignment is annotatable" do
        get :edit, params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:ANNOTATED_DOCUMENT][:context_type]).to eq @attachment.context_type
      end

      it "contains the attachment context_id when the assignment is annotatable" do
        get :edit, params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:ANNOTATED_DOCUMENT][:context_id]).to eq @attachment.context_id
      end
    end

    describe "js_env HIDE_ZERO_POINT_QUIZZES_OPTION_ENABLED" do
      it "sets HIDE_ZERO_POINT_QUIZZES_OPTION_ENABLED in js_env as true if enabled" do
        user_session(@teacher)
        Account.site_admin.enable_feature!(:hide_zero_point_quizzes_option)
        get "edit", params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:HIDE_ZERO_POINT_QUIZZES_OPTION_ENABLED]).to be(true)
      end

      it "sets HIDE_ZERO_POINT_QUIZZES_OPTION_ENABLED in js_env as false if disabled" do
        user_session(@teacher)
        Account.site_admin.disable_feature!(:hide_zero_point_quizzes_option)
        get "edit", params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:HIDE_ZERO_POINT_QUIZZES_OPTION_ENABLED]).to be(false)
      end
    end

    it "sets COURSE_ID in js_env if assignment_edit_enhancements_teacher_view FF is enabled" do
      user_session(@teacher)
      @course.root_account.enable_feature!(:assignment_edit_enhancements_teacher_view)
      get "edit", params: { course_id: @course.id, id: @assignment.id }
      expect(assigns[:js_env][:COURSE_ID]).to be(@course.id)
    end

    it "js_env GROUP_CATEGORIES excludes non_collaborative categories regardless of allow_assign_to_differentiation_tags? setting state" do
      @course.account.settings[:allow_assign_to_differentiation_tags] = { value: true }
      @course.account.save!
      @course.account.reload

      user_session(@teacher)
      @course.group_categories.create!(name: "non_colaborative_category", non_collaborative: true)
      regular_category = @course.group_categories.create!(name: "regular_category")

      get :edit, params: { course_id: @course.id, id: @assignment.id }
      expect(assigns[:js_env][:GROUP_CATEGORIES].pluck(:id)).to match_array [regular_category.id]

      @course.account.settings[:allow_assign_to_differentiation_tags] = { value: false }
      @course.account.save!
      @course.account.reload

      get :edit, params: { course_id: @course.id, id: @assignment.id }
      expect(assigns[:js_env][:GROUP_CATEGORIES].pluck(:id)).to match_array [regular_category.id]
    end

    context "assign to differentiation tags" do
      it "is true if account setting is on" do
        @course.account.tap do |a|
          a.settings[:allow_assign_to_differentiation_tags] = { value: true }
          a.save!
        end

        user_session(@teacher)
        get "edit", params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:ALLOW_ASSIGN_TO_DIFFERENTIATION_TAGS]).to be true
      end

      it "is false if account setting is off" do
        @course.account.tap do |a|
          a.settings[:allow_assign_to_differentiation_tags] = { value: false }
          a.save!
        end

        user_session(@teacher)
        get "edit", params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:ALLOW_ASSIGN_TO_DIFFERENTIATION_TAGS]).to be false
      end
    end

    context "assigned_rubric and rubric_association" do
      before do
        Account.site_admin.enable_feature!(:enhanced_rubrics_assignments)
        @course.enable_feature!(:enhanced_rubrics)
        rubric = @course.rubrics.create!(user: @teacher, data: [])
        rubric_association_params = ActiveSupport::HashWithIndifferentAccess.new({
                                                                                   hide_score_total: "0",
                                                                                   purpose: "grading",
                                                                                   skip_updating_points_possible: false,
                                                                                   update_if_existing: true,
                                                                                   use_for_grading: "1",
                                                                                   association_object: @assignment
                                                                                 })
        rubric_assoc = RubricAssociation.generate(@teacher, rubric, @course, rubric_association_params)
        @assignment.rubric_association = rubric_assoc
        @assignment.save!
        user_session(@teacher)
      end

      it "does not set assigned_rubric and rubric_association in the ENV when FF is OFF" do
        Account.site_admin.disable_feature!(:enhanced_rubrics_assignments)
        get :edit, params: { course_id: @course.id, id: @assignment.id }
        expect(assigns[:js_env][:assigned_rubric]).to be_nil
        expect(assigns[:js_env][:rubric_association]).to be_nil
      end
    end
  end

  describe "DELETE 'destroy'" do
    it "requires authorization" do
      delete "destroy", params: { course_id: @course.id, id: @assignment.id }
      assert_unauthorized
    end

    it "deletes assignments if authorized" do
      user_session(@teacher)
      delete "destroy", params: { course_id: @course.id, id: @assignment.id }
      expect(assigns[:assignment]).not_to be_nil
      expect(assigns[:assignment]).not_to be_frozen
      expect(assigns[:assignment]).to be_deleted
    end
  end

  describe "POST 'publish'" do
    it "requires authorization" do
      post "publish_quizzes", params: { course_id: @course.id, quizzes: [@assignment.id] }
      assert_unauthorized
    end

    it "publishes unpublished assignments" do
      user_session(@teacher)
      @assignment = @course.assignments.build(title: "New quiz!", workflow_state: "unpublished")
      @assignment.save!

      expect(@assignment).not_to be_published
      post "publish_quizzes", params: { course_id: @course.id, quizzes: [@assignment.id] }

      expect(@assignment.reload).to be_published
    end
  end

  describe "POST 'unpublish'" do
    it "requires authorization" do
      post "unpublish_quizzes", params: { course_id: @course.id, quizzes: [@assignment.id] }
      assert_unauthorized
    end

    it "unpublishes published quizzes" do
      user_session(@teacher)
      @assignment = @course.assignments.create(title: "New quiz!", workflow_state: "published")

      expect(@assignment).to be_published
      post "unpublish_quizzes", params: { course_id: @course.id, quizzes: [@assignment.id] }

      expect(@assignment.reload).not_to be_published
    end
  end

  describe "GET 'rubric_data'" do
    before do
      user_session(@teacher)
      @rubric = @course.rubrics.create!(user: @teacher, data: [])
      rubric_association_params = {
        purpose: "grading",
        use_for_grading: "1",
        association_object: @assignment
      }
      @assignment.rubric_association = RubricAssociation.generate(@teacher, @rubric, @course, rubric_association_params)
      @assignment.save!
    end

    it "returns rubric data when assignment has an active rubric association" do
      get :rubric_data, params: { course_id: @course.id, assignment_id: @assignment.id }, format: :json

      expect(response).to have_http_status(:ok)
      json = response.parsed_body
      expect(json["assigned_rubric"]).to be_present
      expect(json["assigned_rubric"]["id"]).to eq @rubric.id
      expect(json["rubric_association"]).to be_present
      expect(json["rubric_association"]["id"]).to eq @assignment.rubric_association.id
    end

    it "returns nil rubric data when assignment has no rubric association" do
      @assignment.rubric_association.destroy
      get :rubric_data, params: { course_id: @course.id, assignment_id: @assignment.id }, format: :json

      expect(response).to have_http_status(:ok)
      json = response.parsed_body
      expect(json["assigned_rubric"]).to be_nil
      expect(json["rubric_association"]).to be_nil
    end

    it "includes can_update permission in rubric data" do
      get :rubric_data, params: { course_id: @course.id, assignment_id: @assignment.id }, format: :json

      expect(response).to have_http_status(:ok)
      json = response.parsed_body
      expect(json["assigned_rubric"]["can_update"]).to be_truthy
    end

    it "includes association_count in rubric data" do
      get :rubric_data, params: { course_id: @course.id, assignment_id: @assignment.id }, format: :json

      expect(response).to have_http_status(:ok)
      json = response.parsed_body
      expect(json["assigned_rubric"]["association_count"]).to eq 1
    end

    it "returns 404 for non-existent assignment" do
      get :rubric_data, params: { course_id: @course.id, assignment_id: 99_999 }, format: :json

      expect(response).to have_http_status(:not_found)
    end

    context "as a student" do
      it "denies students access to rubric data" do
        user_session(@student)
        get :rubric_data, params: { course_id: @course.id, assignment_id: @assignment.id }, format: :json

        expect(response).to have_http_status(:forbidden)
      end
    end

    context "as a TA with grading permissions" do
      it "allows TAs with update permission to view rubric data" do
        ta = user_factory(active_all: true)
        @course.enroll_ta(ta, enrollment_state: "active")
        user_session(ta)

        get :rubric_data, params: { course_id: @course.id, assignment_id: @assignment.id }, format: :json

        expect(response).to have_http_status(:ok)
        json = response.parsed_body
        expect(json["assigned_rubric"]).to be_present
      end
    end

    context "without update permission" do
      it "denies access to users without update permission" do
        student_in_course(course: @course, active_all: true)
        user_session(@student)

        get :rubric_data, params: { course_id: @course.id, assignment_id: @assignment.id }, format: :json

        expect(response).to have_http_status(:forbidden)
      end
    end
  end
end
