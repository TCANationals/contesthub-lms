# frozen_string_literal: true

#
# Copyright (C) 2023 - present Instructure, Inc.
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

describe LearningObjectDatesController do
  before :once do
    Account.site_admin.enable_feature! :differentiated_files
    course_with_teacher(active_all: true)
  end

  before do
    user_session(@teacher)
  end

  describe "GET 'show'" do
    before :once do
      @assignment = @course.assignments.create!(
        title: "Locked Assignment",
        due_at: "2022-01-02T00:00:00Z",
        unlock_at: "2022-01-01T00:00:00Z",
        lock_at: "2022-01-03T01:00:00Z",
        only_visible_to_overrides: true
      )
      @override = @assignment.assignment_overrides.create!(course_section: @course.default_section)
    end

    it "returns date details for an assignment" do
      get :show, params: { course_id: @course.id, assignment_id: @assignment.id }
      expect(response).to be_successful
      expect(json_parse).to eq({
                                 "id" => @assignment.id,
                                 "due_at" => "2022-01-02T00:00:00Z",
                                 "unlock_at" => "2022-01-01T00:00:00Z",
                                 "lock_at" => "2022-01-03T01:00:00Z",
                                 "only_visible_to_overrides" => true,
                                 "group_category_id" => nil,
                                 "graded" => true,
                                 "visible_to_everyone" => false,
                                 "overrides" => [{
                                   "id" => @override.id,
                                   "assignment_id" => @assignment.id,
                                   "title" => "Unnamed Course",
                                   "course_section_id" => @course.default_section.id,
                                   "unassign_item" => false,
                                 }]
                               })
    end

    it "returns date details for a quiz" do
      @quiz = @course.quizzes.create!(title: "quiz", due_at: "2022-01-10T00:00:00Z")
      @override.assignment_id = nil
      @override.quiz_id = @quiz.id
      @override.save!

      get :show, params: { course_id: @course.id, quiz_id: @quiz.id }
      expect(response).to be_successful
      expect(json_parse).to eq({
                                 "id" => @quiz.id,
                                 "due_at" => "2022-01-10T00:00:00Z",
                                 "unlock_at" => nil,
                                 "lock_at" => nil,
                                 "only_visible_to_overrides" => false,
                                 "graded" => true,
                                 "group_category_id" => nil,
                                 "visible_to_everyone" => true,
                                 "overrides" => [{
                                   "id" => @override.id,
                                   "quiz_id" => @quiz.id,
                                   "title" => "Unnamed Course",
                                   "course_section_id" => @course.default_section.id,
                                   "unassign_item" => false,
                                 }]
                               })
    end

    it "returns date details for a module" do
      context_module = @course.context_modules.create!(name: "module")
      @override.assignment_id = nil
      @override.due_at = nil
      @override.due_at_overridden = false
      @override.context_module_id = context_module.id
      @override.save!

      get :show, params: { course_id: @course.id, context_module_id: context_module.id }
      expect(response).to be_successful
      expect(json_parse).to eq({
                                 "id" => context_module.id,
                                 "unlock_at" => nil,
                                 "only_visible_to_overrides" => true,
                                 "visible_to_everyone" => false,
                                 "graded" => false,
                                 "overrides" => [{
                                   "id" => @override.id,
                                   "context_module_id" => context_module.id,
                                   "context_module_name" => "module",
                                   "title" => "Unnamed Course",
                                   "course_section_id" => @course.default_section.id,
                                   "unassign_item" => false,
                                 }]
                               })
    end

    it "returns date details for a regular page" do
      wiki_page = @course.wiki_pages.create!(title: "My Page",
                                             unlock_at: "2022-01-05T00:00:00Z",
                                             lock_at: "2022-03-05T00:00:00Z")
      override = wiki_page.assignment_overrides.create!(set: @course.default_section,
                                                        unlock_at: "2022-01-04T00:00:00Z",
                                                        unlock_at_overridden: true)
      get :show, params: { course_id: @course.id, url_or_id: wiki_page.id }
      expect(response).to be_successful
      expect(json_parse).to eq({
                                 "id" => wiki_page.id,
                                 "unlock_at" => "2022-01-05T00:00:00Z",
                                 "lock_at" => "2022-03-05T00:00:00Z",
                                 "only_visible_to_overrides" => false,
                                 "graded" => false,
                                 "visible_to_everyone" => true,
                                 "overrides" => [{
                                   "id" => override.id,
                                   "wiki_page_id" => wiki_page.id,
                                   "title" => "Unnamed Course",
                                   "course_section_id" => @course.default_section.id,
                                   "unlock_at" => "2022-01-04T00:00:00Z",
                                   "unassign_item" => false,
                                 }]
                               })
    end

    it "returns date details for a file" do
      attachment = @course.attachments.create!(filename: "coolpdf.pdf",
                                               uploaded_data: StringIO.new("test"),
                                               unlock_at: "2022-01-05T00:00:00Z",
                                               lock_at: "2022-03-05T00:00:00Z")
      override = attachment.assignment_overrides.create!(set: @course.default_section,
                                                         unlock_at: "2022-01-04T00:00:00Z",
                                                         unlock_at_overridden: true)
      get :show, params: { course_id: @course.id, attachment_id: attachment.id }
      expect(response).to be_successful
      expect(json_parse).to eq({
                                 "id" => attachment.id,
                                 "unlock_at" => "2022-01-05T00:00:00Z",
                                 "lock_at" => "2022-03-05T00:00:00Z",
                                 "only_visible_to_overrides" => false,
                                 "graded" => false,
                                 "visible_to_everyone" => true,
                                 "overrides" => [{
                                   "id" => override.id,
                                   "attachment_id" => attachment.id,
                                   "title" => "Unnamed Course",
                                   "course_section_id" => @course.default_section.id,
                                   "unlock_at" => "2022-01-04T00:00:00Z",
                                   "unassign_item" => false,
                                 }]
                               })
    end

    it "includes an unassigned assignment override" do
      @override.unassign_item = true
      @override.save!
      get :show, params: { course_id: @course.id, assignment_id: @assignment.id }
      expect(response).to be_successful
      expect(json_parse).to eq({
                                 "id" => @assignment.id,
                                 "due_at" => "2022-01-02T00:00:00Z",
                                 "unlock_at" => "2022-01-01T00:00:00Z",
                                 "lock_at" => "2022-01-03T01:00:00Z",
                                 "only_visible_to_overrides" => true,
                                 "graded" => true,
                                 "group_category_id" => nil,
                                 "visible_to_everyone" => false,
                                 "overrides" => [{
                                   "id" => @override.id,
                                   "assignment_id" => @assignment.id,
                                   "title" => "Unnamed Course",
                                   "course_section_id" => @course.default_section.id,
                                   "unassign_item" => true,
                                 }]
                               })
    end

    it "includes an assignment's modules' overrides" do
      module1 = @course.context_modules.create!(name: "module 1")
      module1_override = module1.assignment_overrides.create!
      module1.content_tags.create!(content: @assignment, context: @course, tag_type: "context_module")
      module1.content_tags.create!(content: @assignment, context: @course, tag_type: "context_module") # make sure we don't duplicate

      module2 = @course.context_modules.create!(name: "module 2")
      module2_override = module2.assignment_overrides.create!
      module2.content_tags.create!(content: @assignment, context: @course, tag_type: "context_module")

      module3 = @course.context_modules.create!(name: "module 3") # make sure we don't count unrelated modules
      module3.assignment_overrides.create!

      get :show, params: { course_id: @course.id, assignment_id: @assignment.id }
      expect(response).to be_successful
      overrides = json_parse["overrides"]
      expect(overrides.pluck("id")).to contain_exactly(@override.id, module1_override.id, module2_override.id)
    end

    it "includes group_category_id on a group assignment" do
      category = @course.group_categories.create(name: "Student Groups")
      @assignment.update!(group_category_id: category.id)

      get :show, params: { course_id: @course.id, assignment_id: @assignment.id }
      expect(response).to be_successful
      json = json_parse
      expect(json["group_category_id"]).to eq category.id
    end

    it "paginates overrides" do
      override2 = @assignment.assignment_overrides.create!
      get :show, params: { course_id: @course.id, assignment_id: @assignment.id, per_page: 1 }

      expect(response).to be_successful
      json = json_parse
      expect(json["id"]).to eq @assignment.id
      expect(json["overrides"].length).to eq 1
      expect(json["overrides"][0]["id"]).to eq @override.id

      get :show, params: { course_id: @course.id, assignment_id: @assignment.id, per_page: 1, page: 2 }
      expect(response).to be_successful
      json = json_parse
      expect(json["id"]).to eq @assignment.id
      expect(json["overrides"].length).to eq 1
      expect(json["overrides"][0]["id"]).to eq override2.id
    end

    it "paginates overrides for wiki pages using page id" do
      wiki_page = @course.wiki_pages.create!(title: "My Page")
      override1 = wiki_page.assignment_overrides.create!
      override2 = wiki_page.assignment_overrides.create!

      get :show, params: { course_id: @course.id, url_or_id: wiki_page.id, per_page: 1 }

      expect(response).to be_successful
      json = json_parse
      expect(json["id"]).to eq wiki_page.id
      expect(json["overrides"].length).to eq 1
      expect(json["overrides"][0]["id"]).to eq override1.id

      get :show, params: { course_id: @course.id, url_or_id: wiki_page.id, per_page: 1, page: 2 }

      expect(response).to be_successful
      json = json_parse
      expect(json["id"]).to eq wiki_page.id
      expect(json["overrides"].length).to eq 1
      expect(json["overrides"][0]["id"]).to eq override2.id
    end

    it "paginates overrides for wiki pages using page url" do
      wiki_page = @course.wiki_pages.create!(title: "My Page")
      override1 = wiki_page.assignment_overrides.create!
      override2 = wiki_page.assignment_overrides.create!

      get :show, params: { course_id: @course.id, url_or_id: wiki_page.url, per_page: 1 }

      expect(response).to be_successful
      json = json_parse
      expect(json["id"]).to eq wiki_page.id
      expect(json["overrides"].length).to eq 1
      expect(json["overrides"][0]["id"]).to eq override1.id

      get :show, params: { course_id: @course.id, url_or_id: wiki_page.url, per_page: 1, page: 2 }

      expect(response).to be_successful
      json = json_parse
      expect(json["id"]).to eq wiki_page.id
      expect(json["overrides"].length).to eq 1
      expect(json["overrides"][0]["id"]).to eq override2.id
    end

    it "includes student names on ADHOC overrides" do
      student1 = student_in_course(name: "Student 1").user
      student2 = student_in_course(name: "Student 2").user
      @override.update!(set_id: nil, set_type: "ADHOC")
      @override.assignment_override_students.create!(user: student1)
      @override.assignment_override_students.create!(user: student2)

      get :show, params: { course_id: @course.id, assignment_id: @assignment.id }
      expect(response).to be_successful
      json = json_parse
      expect(json["overrides"].length).to eq 1
      expect(json["overrides"][0]["student_ids"]).to contain_exactly(student1.id, student2.id)
      expect(json["overrides"][0]["students"]).to contain_exactly({ "id" => student1.id, "name" => "Student 1" },
                                                                  { "id" => student2.id, "name" => "Student 2" })
    end

    it "does not include deleted overrides" do
      @assignment.assignment_overrides.destroy_all
      get :show, params: { course_id: @course.id, assignment_id: @assignment.id }
      expect(response).to be_successful
      expect(json_parse["overrides"]).to eq []
    end

    it "prefers the section name over the override title" do
      section = @course.course_sections.create!(name: "Old Section Name")
      @override.set = section
      @override.save!
      section.update_column(:name, "New Section Name")
      section.save!
      get :show, params: { course_id: @course.id, assignment_id: @assignment.id }
      expect(response).to be_successful
      expect(json_parse["overrides"][0]["title"]).to eq section.name
    end

    it "prefers the group name over the override title" do
      category = @course.group_categories.create(name: "Group Category")
      @assignment.update!(group_category_id: category.id)
      category.create_groups(2)
      group = category.groups.first
      group.update_column(:name, "Old Group Name")
      @override.set = group
      @override.save!
      group.update_column(:name, "New Group Name")
      group.save!
      get :show, params: { course_id: @course.id, assignment_id: @assignment.id }
      expect(response).to be_successful
      expect(json_parse["overrides"][0]["title"]).to eq group.name
    end

    it "returns unauthorized for students" do
      course_with_student_logged_in(course: @course)
      get :show, params: { course_id: @course.id, assignment_id: @assignment.id }
      expect(response).to be_unauthorized
    end

    it "returns unauthorized for modules if user doesn't have manage_course_content_edit permission" do
      RoleOverride.create!(context: @course.account, permission: "manage_course_content_edit", role: teacher_role, enabled: false)
      context_module = @course.context_modules.create!(name: "module")
      get :show, params: { course_id: @course.id, context_module_id: context_module.id }
      expect(response).to be_unauthorized
    end

    it "returns not_found if assignment is deleted" do
      @assignment.destroy!
      get :show, params: { course_id: @course.id, assignment_id: @assignment.id }
      expect(response).to be_not_found
    end

    it "returns not_found if assignment is not in course" do
      course_with_teacher(active_all: true, user: @teacher)
      get :show, params: { course_id: @course.id, assignment_id: @assignment.id }
      expect(response).to be_not_found
    end

    it "returns bad_request if attempting to get a file's details and differentiated_files is disabled" do
      Account.site_admin.disable_feature! :differentiated_files
      attachment = @course.attachments.create!(filename: "coolpdf.pdf", uploaded_data: StringIO.new("test"))
      get :show, params: { course_id: @course.id, attachment_id: attachment.id }
      expect(response).to be_bad_request
    end

    context "with non-collaborative groups overrides" do
      before do
        @course.account.settings = { allow_assign_to_differentiation_tags: { value: true } }
        @course.account.save

        @group_category = @course.group_categories.create!(name: "Non-Collaborative Group", non_collaborative: true)
        @group_category.create_groups(2)
        @group = @group_category.groups.first
        @group.add_user(@student, "accepted")
      end

      def returns_non_collaborative_field_for_group_overrides(hide_group_name: false)
        override2 = @assignment.assignment_overrides.create!(set: @group)

        get :show, params: { course_id: @course.id, assignment_id: @assignment.id }
        expect(response).to be_successful
        expected_response = {
          "id" => @assignment.id,
          "due_at" => "2022-01-02T00:00:00Z",
          "unlock_at" => "2022-01-01T00:00:00Z",
          "lock_at" => "2022-01-03T01:00:00Z",
          "only_visible_to_overrides" => true,
          "group_category_id" => nil,
          "graded" => true,
          "visible_to_everyone" => false,
          "overrides" => [
            {
              "id" => @override.id,
              "assignment_id" => @assignment.id,
              "title" => "Unnamed Course",
              "course_section_id" => @course.default_section.id,
              "unassign_item" => false,
            },
            {
              "id" => override2.id,
              "assignment_id" => @assignment.id,
              "title" => "Non-Collaborative Group 1",
              "unassign_item" => false,
              "group_id" => @group.id,
              "non_collaborative" => true,
              "group_category_id" => @group.group_category.id,
            }
          ]
        }

        if hide_group_name
          expected_response["overrides"][1].delete("title")
        end

        expect(json_parse).to eq(expected_response)
      end

      it "returns the non_collaborative field for group overrides" do
        returns_non_collaborative_field_for_group_overrides
      end

      context "as a TA" do
        before do
          @ta = user_factory(active_all: true)
          @course.enroll_user(@ta, "TaEnrollment", enrollment_state: "active")

          user_session(@ta)
        end

        it "returns the non_collaborative field for group overrides" do
          # TA should not see the group name for non-collaborative groups
          returns_non_collaborative_field_for_group_overrides(hide_group_name: true)
        end
      end
    end


  end

  describe "PUT 'update'" do
    before do
      request.content_type = "application/json"
    end

    shared_examples_for "learning object updates" do |support_due_at, custom_availability = false|
      it "updates base dates" do
        request_params = { **default_params,
          due_at: "2023-01-02T05:00:00Z",
          unlock_at: "2023-01-01T00:00:00Z",
          lock_at: "2023-01-07T08:00:00Z",
          only_visible_to_overrides: false }
        request_params.delete(:due_at) unless support_due_at
        put :update, params: request_params
        expect(response).to be_no_content
        differentiable.reload
        expect(differentiable.due_at.iso8601).to eq "2023-01-02T05:00:00Z" if support_due_at
        expect(differentiable.unlock_at.iso8601).to eq "2023-01-01T00:00:00Z"
        expect(differentiable.lock_at.iso8601).to eq "2023-01-07T08:00:00Z"
        expect(differentiable.only_visible_to_overrides).to be false
      end

      it "does not touch other object attributes" do
        original_title = learning_object.title
        put :update, params: { **default_params, due_at: "2022-01-02T01:00:00Z" }
        expect(response).to be_no_content
        expect(learning_object.reload.title).to eq original_title
      end

      it "works if only some arguments are passed" do
        differentiable.assignment_overrides.create!(course_section: @course.default_section)
        put :update, params: { **default_params, unlock_at: "2020-01-01T00:00:00Z" }
        expect(response).to be_no_content
        differentiable.reload
        expect(differentiable.unlock_at.iso8601).to eq "2020-01-01T00:00:00Z"
        expect(differentiable.lock_at.iso8601).to eq "2022-01-03T01:00:00Z"
        expect(differentiable.assignment_overrides.active.count).to eq 1
      end

      it "removes overrides" do
        differentiable.assignment_overrides.create!(course_section: @course.default_section)
        put :update, params: { **default_params, assignment_overrides: [] }
        expect(response).to be_no_content
        differentiable.reload
        expect(differentiable.assignment_overrides.active.count).to eq 0
      end

      if support_due_at
        it "rejects divergent dates without updating the common schedule" do
          original = differentiable.due_at
          put :update, params: { **default_params, due_at: "2022-01-02T02:00:00Z",
            assignment_overrides: [{ course_section_id: @course.default_section.id, due_at: "2022-01-02T03:00:00Z" }] }
          expect(response).to be_bad_request
          expect(response.body).to include("common date")
          expect(differentiable.reload.due_at).to eq(original)
          expect(differentiable.assignment_overrides.active).to be_empty
        end
      elsif custom_availability
        it "updates overrides" do
          override1 = differentiable.assignment_overrides.create!(course_section: @course.default_section,
                                                                  unlock_at: nil,
                                                                  unlock_at_overridden: true)
          override2 = differentiable.assignment_overrides.create!(unlock_at: "2022-02-01T01:00:00Z",
                                                                  unlock_at_overridden: true,
                                                                  lock_at: "2022-02-02T01:00:00Z",
                                                                  lock_at_overridden: true)
          override2.assignment_override_students.create!(user: student_in_course.user)
          override_params = [{ id: override1.id, unlock_at: "2020-02-01T01:00:00Z" },
                             { id: override2.id, unlock_at: "2022-03-01T01:00:00Z" }]
          put :update, params: { **default_params, assignment_overrides: override_params }
          expect(response).to be_no_content
          expect(differentiable.assignment_overrides.active.count).to eq 2
          override1.reload
          expect(override1.unlock_at).to eq "2020-02-01T01:00:00Z"
          expect(override1.lock_at).to be_nil
          override2.reload
          expect(override2.unlock_at.iso8601).to eq "2022-03-01T01:00:00Z"
          expect(override2.unlock_at_overridden).to be true
          expect(override2.lock_at).to be_nil
          expect(override2.lock_at_overridden).to be false
        end
      end

      it "updates multiple overrides" do
        override1 = differentiable.assignment_overrides.create!(course_section: @course.default_section)
        student1 = student_in_course(name: "Student 1").user
        student2 = student_in_course(name: "Student 2").user
        section2 = @course.course_sections.create!(name: "Section 2")
        override2 = differentiable.assignment_overrides.create!
        override2.assignment_override_students.create!(user: student1)
        put :update, params: { **default_params,
          assignment_overrides: [{ course_section_id: section2.id },
                                 { id: override2.id, student_ids: [student2.id] }] }
        expect(response).to be_no_content
        expect(differentiable.assignment_overrides.active.count).to eq 2
        expect(override1.reload).to be_deleted
        override2.reload
        expect(override2.assignment_override_students.pluck(:user_id)).to eq [student2.id]
        expect(override2.lock_at).to be_nil
        new_override = differentiable.assignment_overrides.active.last
        expect(new_override.course_section.id).to eq section2.id
        expect(new_override.unlock_at).to be_nil
      end

      it "doesn't duplicate module overrides on a learning object" do
        context_module = @course.context_modules.create!(name: "module")
        module1_override = context_module.assignment_overrides.create!
        context_module.content_tags.create!(content: learning_object, context: @course, tag_type: "context_module")

        override2 = differentiable.assignment_overrides.create!
        override2.assignment_override_students.create!(user: student_in_course.user)
        override_params = [{ id: module1_override.id },
                           { id: override2.id }]
        put :update, params: { **default_params, assignment_overrides: override_params }
        expect(response).to be_no_content
        expect(differentiable.assignment_overrides.active.count).to eq 1
        expect(differentiable.all_assignment_overrides.active.count).to eq 2
        override2.reload
        expect(override2.unlock_at).to be_nil
        expect(override2.unlock_at_overridden).to be false
        expect(override2.lock_at).to be_nil
        expect(override2.lock_at_overridden).to be false
      end

      it "allows creating an override for a student who's previously been deleted" do
        student_in_course
        ao = differentiable.assignment_overrides.create!
        aos = ao.assignment_override_students.create!(user: @student)
        aos.destroy
        put :update, params: { **default_params, assignment_overrides: [{ student_ids: [@student.id] }] }
        expect(response).to be_no_content
        expect(differentiable.assignment_overrides.active.count).to eq 1
        expect(differentiable.assignment_overrides.active.first.assignment_override_students.active.pluck(:user_id)).to eq [@student.id]
        expect(aos.reload).to be_deleted
      end

      it "allows removing differentiation tag overrides when account setting is disabled" do
        @course.account.settings = { allow_assign_to_differentiation_tags: { value: true } }
        @course.account.save

        @group_category = @course.group_categories.create!(name: "Non-Collaborative Group", non_collaborative: true)
        @group_category.create_groups(2)
        @group = @group_category.groups.first
        @group.add_user(@student, "accepted")

        differentiable.assignment_overrides.create!(set_type: "Group", set: @group)
        expect(differentiable.assignment_overrides.active.count).to eq 1

        # disable account setting
        @course.account.settings = { allow_assign_to_differentiation_tags: { value: false } }
        @course.account.save

        put :update, params: { **default_params, assignment_overrides: [] }
        expect(response).to be_no_content
        expect(differentiable.assignment_overrides.active.count).to eq 0
      end

      it "returns bad_request if trying to create duplicate overrides" do
        put :update, params: { **default_params,
          assignment_overrides: [{ course_section_id: @course.default_section.id },
                                 { course_section_id: @course.default_section.id }] }
        expect(response.code.to_s.start_with?("4")).to be_truthy
      end

      it "returns not_found if object is deleted" do
        learning_object.destroy!
        put :update, params: { **default_params, due_at: "2020-03-02T05:59:00Z" }
        expect(response).to be_not_found
      end

      it "returns not_found if object is not in course" do
        course_with_teacher(active_all: true, user: @teacher)
        put :update, params: { **default_params, course_id: @course.id, due_at: "2020-03-02T05:59:00Z" }
        expect(response).to be_not_found
      end

      it "returns unauthorized for students" do
        course_with_student_logged_in(course: @course)
        put :update, params: { **default_params, unlock_at: "2020-03-02T05:59:00Z" }
        expect(response).to be_unauthorized
      end
    end

    shared_examples_for "learning objects without due dates" do
      it "returns 422 if due_at is passed in an override" do
        put :update, params: { **default_params,
          assignment_overrides: [{ course_section_id: @course.default_section.id, due_at: "2022-01-02T05:00:00Z" }] }
        expect(response).to be_unprocessable
      end

      it "ignores base due_at if provided" do
        put :update, params: { **default_params, unlock_at: "2022-01-01T05:00:00Z", due_at: "2022-01-02T05:00:00Z" }
        expect(response).to be_no_content
        expect(differentiable.reload.unlock_at.iso8601).to eq "2022-01-01T05:00:00Z"
      end
    end

    let(:default_availability_dates) do
      {
        unlock_at: "2022-01-01T00:00:00Z",
        lock_at: "2022-01-03T01:00:00Z",
        only_visible_to_overrides: true
      }
    end

    let(:default_due_date) do
      {
        due_at: "2022-01-02T00:00:00Z"
      }
    end

    context "assignments" do
      let_once(:learning_object) do
        @course.assignments.create!(
          title: "Locked Assignment",
          **default_availability_dates,
          **default_due_date
        )
      end

      let_once(:differentiable) do
        learning_object
      end

      let_once(:default_params) do
        {
          course_id: @course.id,
          assignment_id: learning_object.id
        }
      end

      it_behaves_like "learning object updates", true

      it "returns bad_request if dates are invalid" do
        put :update, params: { **default_params, unlock_at: "2023-01-" }
        expect(response).to be_bad_request
        expect(response.body).to include "Invalid datetime for unlock_at"
      end

      it "returns unauthorized if user doesn't have manage_assignments_edit permission" do
        RoleOverride.create!(context: @course.account, permission: "manage_assignments_edit", role: teacher_role, enabled: false)
        put :update, params: { **default_params, unlock_at: "2021-01-01T00:00:00Z" }
        expect(response).to be_unauthorized
      end

      context "with non-collaborative groups overrides" do
        before do
          @course.account.settings = { allow_assign_to_differentiation_tags: { value: true } }
          @course.account.save

          @group_category = @course.group_categories.create!(name: "Non-Collaborative Group", non_collaborative: true)
          @group_category.create_groups(2)
          @group = @group_category.groups.first
          @group.add_user(@student, "accepted")
        end

        def adds_an_override_for_a_group
          put :update, params: { **default_params, assignment_overrides: [{ group_id: @group.id }] }

          expect(response).to be_no_content
          expect(differentiable.assignment_overrides.active.count).to eq 1

          assignment_override = differentiable.assignment_overrides.active.first

          expect(assignment_override.set_id).to eq @group.id
          expect(assignment_override.set.non_collaborative?).to be true
        end

        it "adds an override for a group" do
          adds_an_override_for_a_group
        end

        it "throws error if setting is disabled" do
          @course.account.settings = { allow_assign_to_differentiation_tags: { value: false } }
          @course.account.save

          put :update, params: { **default_params, assignment_overrides: [{ group_id: @group.id }] }
          expect(response).to be_bad_request
        end

        it "allows assigning differentiation tag group to group assignment" do
          collab_group_cat = @course.group_categories.create!(name: "Collaborative Group", non_collaborative: false)
          collab_group_cat.create_groups(1)
          collab_group = collab_group_cat.groups.first
          collab_group.add_user(@student, "accepted")

          group_assignment = @course.assignments.create!(
            title: "Group Assignment",
            **default_availability_dates,
            **default_due_date,
            group_category_id: collab_group_cat.id
          )

          { course_id: @course.id,
            assignment_id: group_assignment.id }

          adds_an_override_for_a_group
        end

        it "successful when removing differentiation tag overrides and account setting is disabled" do
          # Add diff tag override
          put :update, params: { **default_params, assignment_overrides: [{ group_id: @group.id }] }
          expect(response).to be_no_content
          expect(differentiable.assignment_overrides.active.count).to eq 1

          @course.account.settings = { allow_assign_to_differentiation_tags: { value: false } }
          @course.account.save

          # Remove diff tag override
          put :update, params: { **default_params, assignment_overrides: [] }
          expect(response).to be_no_content
          expect(differentiable.assignment_overrides.active.count).to eq 0
        end

        context "works with TAs" do
          before do
            @ta = user_factory(active_all: true)
            @course.enroll_user(@ta, "TaEnrollment", enrollment_state: "active")

            user_session(@ta)
          end

          it "adds an override for a group" do
            adds_an_override_for_a_group
          end
        end
      end

    end
    context "quizzes" do
      let_once(:learning_object) do
        @course.quizzes.create!(
          title: "Locked Assignment",
          **default_availability_dates,
          **default_due_date
        )
      end

      let_once(:differentiable) do
        learning_object
      end

      let_once(:default_params) do
        {
          course_id: @course.id,
          quiz_id: learning_object.id
        }
      end

      it_behaves_like "learning object updates", true

      it "returns unauthorized if user doesn't have manage_assignments_edit permission" do
        RoleOverride.create!(context: @course.account, permission: "manage_assignments_edit", role: teacher_role, enabled: false)
        put :update, params: { **default_params, unlock_at: "2021-01-01T00:00:00Z" }
        expect(response).to be_unauthorized
      end
    end

    context "regular pages" do
      let_once(:learning_object) do
        @course.wiki_pages.create!(title: "My Page", **default_availability_dates)
      end

      let_once(:differentiable) do
        learning_object
      end

      let_once(:default_params) do
        {
          course_id: @course.id,
          url_or_id: learning_object.id
        }
      end

      it_behaves_like "learning object updates", false, true
      it_behaves_like "learning objects without due dates"


      it "returns unauthorized if user doesn't have manage_wiki_update permission" do
        RoleOverride.create!(context: @course.account, permission: "manage_wiki_update", role: teacher_role, enabled: false)
        put :update, params: { **default_params, unlock_at: "2021-01-01T00:00:00Z" }
        expect(response).to be_unauthorized
      end
    end

    context "PUT convert differentiation tags to ADHOC overrides" do
      before do
        @course.account.settings[:allow_assign_to_differentiation_tags] = { value: true }
        @course.account.save!

        @diff_tag_category = @course.group_categories.create!(name: "Learning Levels", non_collaborative: true)
        @honors_tag = @course.groups.create!(name: "Honors", group_category: @diff_tag_category, non_collaborative: true)
        @standard_tag = @course.groups.create!(name: "Standard", group_category: @diff_tag_category, non_collaborative: true)

        @student1 = student_in_course(name: "Student 1").user
        @student2 = student_in_course(name: "Student 2").user
        @student3 = student_in_course(name: "Student 3").user

        # Add student 1 to honors
        @honors_tag.add_user(@student1, "accepted")

        # Add students 2 and 3 to standard
        @standard_tag.add_user(@student2, "accepted")
        @standard_tag.add_user(@student3, "accepted")
      end

      def create_diff_tag_override_for(learning_object, tag, dates)
        learning_object.assignment_overrides.create!(
          set_type: "Group",
          set: tag,
          unlock_at: dates[:unlock_at],
          due_at: dates[:due_at],
          lock_at: dates[:lock_at]
        )
      end

      def successfully_removes_diff_tag_overrides(learning_object, honors_dates, standard_dates, date_key)
        adhoc_overrides = learning_object.assignment_overrides.adhoc
        expect(adhoc_overrides.count).to eq 2

        honors_override = adhoc_overrides.find { |o| o.send(date_key) == honors_dates[date_key] }
        expect(honors_override.assignment_override_students.pluck(:user_id)).to eq [@student1.id]

        standard_override = adhoc_overrides.find { |o| o.due_at == standard_dates[:due_at] }
        expect(standard_override.assignment_override_students.pluck(:user_id)).to eq([@student2.id, @student3.id])
      end

      it "converts diff tags for Assignments" do
        assignment = @course.assignments.create!(name: "Assignment")

        honors_dates = { unlock_at: 1.day.from_now, due_at: 2.days.from_now, lock_at: 3.days.from_now }
        standard_dates = { unlock_at: 4.days.from_now, due_at: 5.days.from_now, lock_at: 6.days.from_now }

        create_diff_tag_override_for(assignment, @honors_tag, honors_dates)
        create_diff_tag_override_for(assignment, @standard_tag, standard_dates)

        put :convert_tag_overrides_to_adhoc_overrides, params: { course_id: @course.id, assignment_id: assignment.id }

        expect(response).to be_no_content

        successfully_removes_diff_tag_overrides(assignment, honors_dates, standard_dates, :due_at)
      end

      it "converts diff tags for Quizzes" do
        quiz = @course.quizzes.create!(title: "My Quiz")

        honors_dates = { unlock_at: 1.day.from_now, due_at: 2.days.from_now, lock_at: 3.days.from_now }
        standard_dates = { unlock_at: 4.days.from_now, due_at: 5.days.from_now, lock_at: 6.days.from_now }

        create_diff_tag_override_for(quiz, @honors_tag, honors_dates)
        create_diff_tag_override_for(quiz, @standard_tag, standard_dates)

        put :convert_tag_overrides_to_adhoc_overrides, params: { course_id: @course.id, quiz_id: quiz.id }

        expect(response).to be_no_content

        successfully_removes_diff_tag_overrides(quiz, honors_dates, standard_dates, :due_at)
      end

      it "converts diff tags for Wiki Pages" do
        page = @course.wiki_pages.create!(title: "My Page")

        honors_dates = { unlock_at: 1.day.from_now, lock_at: 3.days.from_now }
        standard_dates = { unlock_at: 4.days.from_now, lock_at: 6.days.from_now }

        create_diff_tag_override_for(page, @honors_tag, honors_dates)
        create_diff_tag_override_for(page, @standard_tag, standard_dates)

        put :convert_tag_overrides_to_adhoc_overrides, params: { course_id: @course.id, url_or_id: page.id }

        expect(response).to be_no_content

        successfully_removes_diff_tag_overrides(page, honors_dates, standard_dates, :lock_at)
      end
    end

    context "files" do
      let_once(:learning_object) do
        @course.attachments.create!(filename: "coolpdf.pdf",
                                    uploaded_data: StringIO.new("test"),
                                    **default_availability_dates)
      end

      let_once(:differentiable) do
        learning_object
      end

      let_once(:default_params) do
        {
          course_id: @course.id,
          attachment_id: learning_object.id
        }
      end

      it_behaves_like "learning object updates", false, true
      it_behaves_like "learning objects without due dates"

      it "returns unauthorized if user doesn't have manage_files_edit permission" do
        RoleOverride.create!(context: @course.account, permission: "manage_files_edit", role: teacher_role, enabled: false)
        put :update, params: { **default_params, unlock_at: "2021-01-01T00:00:00Z" }
        expect(response).to be_unauthorized
      end

      it "returns bad_request if differentiated_files is disabled" do
        Account.site_admin.disable_feature! :differentiated_files
        put :update, params: { **default_params, unlock_at: "2021-01-01T00:00:00Z" }
        expect(response).to be_bad_request
      end
    end
  end
end
