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

describe ContextModulesController do
  include TextHelper

  describe "GET 'index'" do
    before :once do
      course_with_teacher(active_all: true)
      student_in_course(active_all: true)
    end

    it "requires authorization" do
      get "index", params: { course_id: @course.id }
      assert_unauthorized
    end

    it "redirects 'disabled', if disabled by the teacher" do
      user_session(@student)
      @course.update_attribute(:tab_configuration, [{ "id" => 10, "hidden" => true }])
      get "index", params: { course_id: @course.id }
      expect(response).to be_redirect
      expect(flash[:notice]).to match(/That page has been disabled/)
    end

    it "assigns variables" do
      user_session(@teacher)
      get "index", params: { course_id: @course.id }
      expect(response).to be_successful
    end

    it "lists active quizzes by title for the module picker" do
      user_session(@teacher)
      q1 = @course.quizzes.create!(title: "A")
      q2 = @course.quizzes.create!(title: "C")
      get "index", params: { course_id: @course.id }
      expect(assigns(:active_quizzes)).to eq [[q1.id, "A"], [q2.id, "C"]]
    end

    it "touches modules if necessary" do
      time = 2.days.ago
      Timecop.freeze(time) do
        @mod1 = @course.context_modules.create!(unlock_at: 1.day.from_now)
        @mod2 = @course.context_modules.create!(unlock_at: 1.day.ago)
        expect(@mod1.updated_at.to_i).to eq time.to_i
      end
      user_session(@student)
      get "index", params: { course_id: @course.id }
      expect(response).to be_successful
      expect(@mod1.reload.updated_at.to_i).not_to eq time.to_i # should be touched in case view for old unlock time was cached
      expect(@mod2.reload.updated_at.to_i).to eq time.to_i # should not be touched since the unlock_at was already in the past the last time it was updated
    end

    context "unpublished modules" do
      before :once do
        @m1 = @course.context_modules.create(name: "unpublished oi")
        @m1.workflow_state = "unpublished"
        @m1.save!
        @m2 = @course.context_modules.create!(name: "published hey")
      end

      it "shows all modules for teachers" do
        user_session(@teacher)
        get "index", params: { course_id: @course.id }
        expect(assigns[:modules]).to eq [@m1, @m2]
      end

      it "does not show unpublished for students" do
        user_session(@student)
        get "index", params: { course_id: @course.id }
        expect(assigns[:modules]).to eq [@m2]
      end
    end

    context "module selection features" do
      before :once do
        @mod1 = @course.context_modules.create!(name: "Module 1")
        @mod2 = @course.context_modules.create!(name: "Module 2")
        @mod3 = @course.context_modules.create!(name: "Module 3")
      end

      context "with modules_student_module_selection enabled" do
        before :once do
          @course.account.enable_feature!(:modules_student_module_selection)
          @course.update!(show_student_only_module_id: @mod2.id)
        end

        it "shows all modules to teachers regardless of student module selection" do
          user_session(@teacher)
          get "index", params: { course_id: @course.id }
          expect(assigns[:module_show_setting]).to be_nil
          expect(assigns[:modules].map(&:name)).to contain_exactly("Module 1", "Module 2", "Module 3")
        end

        it "shows only selected module to students" do
          user_session(@student)
          get "index", params: { course_id: @course.id }
          expect(assigns[:module_show_setting]).to eq(@mod2.id)
        end

        it "shows all modules to teachers even when course is concluded" do
          user_session(@teacher)
          @course.complete!
          get "index", params: { course_id: @course.id }
          expect(assigns[:module_show_setting]).to be_nil
          expect(assigns[:modules].map(&:name)).to contain_exactly("Module 1", "Module 2", "Module 3")
        end
      end

      context "with modules_teacher_module_selection enabled" do
        before :once do
          @course.account.enable_feature!(:modules_teacher_module_selection)
          @course.update!(show_teacher_only_module_id: @mod1.id)
        end

        it "shows selected module to teachers when teacher selection is enabled" do
          user_session(@teacher)
          get "index", params: { course_id: @course.id }
          expect(assigns[:module_show_setting]).to eq(@mod1.id)
        end

        it "shows all modules to students when only teacher selection is enabled" do
          user_session(@student)
          get "index", params: { course_id: @course.id }
          expect(assigns[:module_show_setting]).to be_nil
        end

        it "shows all modules to TAs when teacher selection is enabled (TAs don't get teacher filtering)" do
          ta_in_course(active_all: true)
          user_session(@ta)
          get "index", params: { course_id: @course.id }
          expect(assigns[:module_show_setting]).to be_nil
          expect(assigns[:modules].map(&:name)).to contain_exactly("Module 1", "Module 2", "Module 3")
        end
      end

      context "with both module selection features enabled" do
        before :once do
          @course.account.enable_feature!(:modules_student_module_selection)
          @course.account.enable_feature!(:modules_teacher_module_selection)
          @course.update!(show_student_only_module_id: @mod2.id, show_teacher_only_module_id: @mod1.id)
        end

        it "shows teacher-selected module to teachers" do
          user_session(@teacher)
          get "index", params: { course_id: @course.id }
          expect(assigns[:module_show_setting]).to eq(@mod1.id)
        end

        it "shows student-selected module to students" do
          user_session(@student)
          get "index", params: { course_id: @course.id }
          expect(assigns[:module_show_setting]).to eq(@mod2.id)
        end
      end

      context "with no module selection features enabled" do
        it "shows all modules to teachers" do
          user_session(@teacher)
          get "index", params: { course_id: @course.id }
          expect(assigns[:module_show_setting]).to be_nil
        end

        it "shows all modules to students" do
          user_session(@student)
          get "index", params: { course_id: @course.id }
          expect(assigns[:module_show_setting]).to be_nil
        end
      end

      context "edge cases" do
        before :once do
          @course.account.enable_feature!(:modules_student_module_selection)
          @course.update!(show_student_only_module_id: @mod2.id)
        end

        it "handles TA enrollments correctly (should see all modules)" do
          ta_in_course(active_all: true)
          user_session(@ta)
          get "index", params: { course_id: @course.id }
          expect(assigns[:module_show_setting]).to be_nil
          expect(assigns[:modules].map(&:name)).to contain_exactly("Module 1", "Module 2", "Module 3")
        end

        it "handles designer enrollments correctly (should see all modules)" do
          course_with_designer(course: @course, active_all: true)
          user_session(@designer)
          get "index", params: { course_id: @course.id }
          expect(assigns[:module_show_setting]).to be_nil
          expect(assigns[:modules].map(&:name)).to contain_exactly("Module 1", "Module 2", "Module 3")
        end

        it "handles site admins correctly (should see all modules)" do
          site_admin = site_admin_user
          user_session(site_admin)
          get "index", params: { course_id: @course.id }
          expect(assigns[:module_show_setting]).to be_nil
          expect(assigns[:modules].map(&:name)).to contain_exactly("Module 1", "Module 2", "Module 3")
        end
      end
    end

    context "complex feature flag combinations" do
      before :once do
        @mod1 = @course.context_modules.create!(name: "Module 1")
        @mod2 = @course.context_modules.create!(name: "Module 2")
        @mod3 = @course.context_modules.create!(name: "Module 3")
      end

      context "modules_page_rewrite + module selection combinations" do
        before :once do
          @course.account.enable_feature!(:modules_page_rewrite)
        end

        context "with modules_student_module_selection" do
          before :once do
            @course.account.enable_feature!(:modules_student_module_selection)
            @course.update!(show_student_only_module_id: @mod2.id)
          end

          it "teachers see all modules with page rewrite enabled" do
            user_session(@teacher)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to be_nil
            expect(assigns[:modules].map(&:name)).to contain_exactly("Module 1", "Module 2", "Module 3")
          end

          it "students see filtered modules with page rewrite enabled" do
            user_session(@student)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to eq(@mod2.id)
          end
        end

        context "with modules_teacher_module_selection" do
          before :once do
            @course.account.enable_feature!(:modules_teacher_module_selection)
            @course.update!(show_teacher_only_module_id: @mod1.id)
          end

          it "teachers see filtered modules when teacher selection is enabled with page rewrite" do
            user_session(@teacher)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to eq(@mod1.id)
          end

          it "students see all modules when only teacher selection is enabled with page rewrite" do
            user_session(@student)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to be_nil
          end
        end
      end

      context "modules_page_rewrite_student_view + module selection combinations" do
        before :once do
          @course.account.enable_feature!(:modules_page_rewrite_student_view)
        end

        context "with modules_student_module_selection" do
          before :once do
            @course.account.enable_feature!(:modules_student_module_selection)
            @course.update!(show_student_only_module_id: @mod2.id)
          end

          it "teachers see all modules with student view rewrite enabled" do
            user_session(@teacher)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to be_nil
            expect(assigns[:modules].map(&:name)).to contain_exactly("Module 1", "Module 2", "Module 3")
          end

          it "students see filtered modules with student view rewrite enabled" do
            user_session(@student)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to eq(@mod2.id)
          end
        end

        context "with modules_teacher_module_selection" do
          before :once do
            @course.account.enable_feature!(:modules_teacher_module_selection)
            @course.update!(show_teacher_only_module_id: @mod1.id)
          end

          it "teachers see filtered modules when teacher selection enabled with student view rewrite" do
            user_session(@teacher)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to eq(@mod1.id)
          end

          it "students see all modules when only teacher selection enabled with student view rewrite" do
            user_session(@student)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to be_nil
          end
        end
      end

      context "modules_perf + module selection combinations" do
        before :once do
          @course.account.enable_feature!(:modules_perf)
        end

        context "with modules_student_module_selection" do
          before :once do
            @course.account.enable_feature!(:modules_student_module_selection)
            @course.update!(show_student_only_module_id: @mod2.id)
          end

          it "teachers see all modules with performance features enabled" do
            user_session(@teacher)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to be_nil
            expect(assigns[:modules].map(&:name)).to contain_exactly("Module 1", "Module 2", "Module 3")
          end

          it "students see filtered modules with performance features enabled" do
            user_session(@student)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to eq(@mod2.id)
          end
        end

        context "with modules_teacher_module_selection" do
          before :once do
            @course.account.enable_feature!(:modules_teacher_module_selection)
            @course.update!(show_teacher_only_module_id: @mod1.id)
          end

          it "teachers see filtered modules when teacher selection enabled with perf features" do
            user_session(@teacher)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to eq(@mod1.id)
          end

          it "students see all modules when only teacher selection enabled with perf features" do
            user_session(@student)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to be_nil
          end
        end
      end

      context "all module-related flags enabled together" do
        before :once do
          @course.account.enable_feature!(:modules_page_rewrite)
          @course.account.enable_feature!(:modules_page_rewrite_student_view)
          @course.account.enable_feature!(:modules_perf)
          @course.account.enable_feature!(:modules_student_module_selection)
          @course.account.enable_feature!(:modules_teacher_module_selection)
          @course.update!(show_student_only_module_id: @mod2.id, show_teacher_only_module_id: @mod1.id)
        end

        it "teachers see teacher-selected module with all flags enabled" do
          user_session(@teacher)
          get "index", params: { course_id: @course.id }
          expect(assigns[:module_show_setting]).to eq(@mod1.id)
        end

        it "students see student-selected module with all flags enabled" do
          user_session(@student)
          get "index", params: { course_id: @course.id }
          expect(assigns[:module_show_setting]).to eq(@mod2.id)
        end

        it "TAs see all modules with all flags enabled" do
          ta_in_course(active_all: true)
          user_session(@ta)
          get "index", params: { course_id: @course.id }
          expect(assigns[:module_show_setting]).to be_nil
          expect(assigns[:modules].map(&:name)).to contain_exactly("Module 1", "Module 2", "Module 3")
        end
      end

      context "problematic flag combinations from the original bug report" do
        context "modules_page_rewrite_student_view OFF, modules_teacher_module_selection ON, modules_page_rewrite OFF, modules_student_module_selection ON" do
          before :once do
            # Ensure these are explicitly disabled
            @course.account.disable_feature!(:modules_page_rewrite_student_view)
            @course.account.disable_feature!(:modules_page_rewrite)
            # Enable the problematic combination
            @course.account.enable_feature!(:modules_teacher_module_selection)
            @course.account.enable_feature!(:modules_student_module_selection)
            @course.update!(show_student_only_module_id: @mod2.id)
          end

          it "teachers see all modules (not filtered by student selection)" do
            user_session(@teacher)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to be_nil
            expect(assigns[:modules].map(&:name)).to contain_exactly("Module 1", "Module 2", "Module 3")
          end

          it "students see filtered modules" do
            user_session(@student)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to eq(@mod2.id)
          end
        end

        context "only modules_student_module_selection ON (original failing case)" do
          before :once do
            # Ensure all other flags are disabled
            @course.account.disable_feature!(:modules_page_rewrite_student_view)
            @course.account.disable_feature!(:modules_page_rewrite)
            @course.account.disable_feature!(:modules_teacher_module_selection)
            # Enable only student selection
            @course.account.enable_feature!(:modules_student_module_selection)
            @course.update!(show_student_only_module_id: @mod2.id)
          end

          it "teachers see all modules (this was the original bug - teachers saw only student module)" do
            user_session(@teacher)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to be_nil
            expect(assigns[:modules].map(&:name)).to contain_exactly("Module 1", "Module 2", "Module 3")
          end

          it "students see filtered modules" do
            user_session(@student)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to eq(@mod2.id)
          end

          it "works correctly with modules_perf enabled as well" do
            @course.account.enable_feature!(:modules_perf)
            user_session(@teacher)
            get "index", params: { course_id: @course.id }
            expect(assigns[:module_show_setting]).to be_nil
            expect(assigns[:modules].map(&:name)).to contain_exactly("Module 1", "Module 2", "Module 3")
          end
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
        get "index", params: { course_id: @course.id }
        expect(controller.js_env[:ALLOW_ASSIGN_TO_DIFFERENTIATION_TAGS]).to be true
      end

      it "is false if account setting is off" do
        @course.account.tap do |a|
          a.settings[:allow_assign_to_differentiation_tags] = { value: false }
          a.save!
        end

        user_session(@teacher)
        get "index", params: { course_id: @course.id }
        expect(controller.js_env[:ALLOW_ASSIGN_TO_DIFFERENTIATION_TAGS]).to be false
      end

      it "'CAN_MANAGE_DIFFERENTIATION_TAGS' env variable is true for permitted users" do
        user_session(@teacher)
        get "index", params: { course_id: @course.id }
        expect(controller.js_env[:CAN_MANAGE_DIFFERENTIATION_TAGS]).to be true
      end

      it "'CAN_MANAGE_DIFFERENTIATION_TAGS' env variable is false for non permitted users" do
        user_session(@student)
        get "index", params: { course_id: @course.id }
        expect(controller.js_env[:CAN_MANAGE_DIFFERENTIATION_TAGS]).to be false
      end
    end

    context "student viewing modules" do
      before :once do
        course_with_student(active_all: true)
        @module1 = @course.context_modules.create!(name: "Module 1")
        @module2 = @course.context_modules.create!(name: "Module 2")
        @module3 = @course.context_modules.create!(name: "Module 3")
      end

      it "does not trigger N+1 queries when evaluating module progressions" do
        [@module1, @module2, @module3].each { |m| m.evaluate_for(@student) }
        user_session(@student)

        expect do
          get "index", params: { course_id: @course.id }
        end.to make_database_queries(count: 0..1, matching: /SELECT.*context_module_progressions.*WHERE.*context_module_id.*=/)
      end

      it "preloads progressions in a single query" do
        [@module1, @module2, @module3].each { |m| m.evaluate_for(@student) }
        user_session(@student)

        query_count = 0
        allow(ContextModuleProgression).to receive(:where).and_wrap_original do |method, *args|
          query_count += 1 if args.any? { |arg| arg.is_a?(Hash) && arg.key?(:context_module_id) }
          method.call(*args)
        end

        get "index", params: { course_id: @course.id }
        expect(query_count).to eq 1
      end
    end
  end

  describe "PUT 'update'" do
    before :once do
      course_with_teacher(active_all: true)
      @m1 = @course.context_modules.create(name: "unpublished")
      @m1.workflow_state = "unpublished"
      @m1.save!
      @m2 = @course.context_modules.create!(name: "published")
    end

    before do
      user_session(@teacher)
    end

    it "publishes modules" do
      put "update", params: { course_id: @course.id, id: @m1.id, publish: "1" }
      @m1.reload
      expect(@m1.active?).to be true
    end

    it "unpublishes modules" do
      put "update", params: { course_id: @course.id, id: @m2.id, unpublish: "1" }
      @m2.reload
      expect(@m2.unpublished?).to be true
    end

    it "updates the name" do
      put "update", params: { course_id: @course.id, id: @m1.id, context_module: { name: "new name" } }
      @m1.reload
      expect(@m1.name).to eq "new name"
    end
  end

  describe "GET 'module_redirect'" do
    it "skips leading and trailing sub-headers" do
      course_with_student_logged_in(active_all: true)
      @module = @course.context_modules.create!
      ag = @course.assignment_groups.create!
      assignment1 = ag.assignments.create!(context: @course)
      assignment2 = ag.assignments.create!(context: @course)

      @module.add_item type: "context_module_sub_header"
      assignmentTag1 = @module.add_item type: "assignment", id: assignment1.id
      assignmentTag2 = @module.add_item type: "assignment", id: assignment2.id
      @module.add_item type: "context_module_sub_header"

      get "module_redirect", params: { course_id: @course.id, context_module_id: @module.id, first: 1 }
      expect(response).to redirect_to course_assignment_url(@course.id, assignment1.id, module_item_id: assignmentTag1.id)

      get "module_redirect", params: { course_id: @course.id, context_module_id: @module.id, last: 1 }
      expect(response).to redirect_to course_assignment_url(@course.id, assignment2.id, module_item_id: assignmentTag2.id)

      assignmentTag1.destroy
      assignmentTag2.destroy

      get "module_redirect", params: { course_id: @course.id, context_module_id: @module.id, first: 1 }
      expect(response).to redirect_to course_context_modules_url(@course.id, anchor: "module_#{@module.id}")

      get "module_redirect", params: { course_id: @course.id, context_module_id: @module.id, last: 1 }
      expect(response).to redirect_to course_context_modules_url(@course.id, anchor: "module_#{@module.id}")
    end
  end

  describe "GET 'item_redirect'" do
    before :once do
      course_with_teacher(active_all: true)
      student_in_course(active_all: true)
    end

    it "requires authorization" do
      @module = @course.context_modules.create!
      ag = @course.assignment_groups.create!
      assignment1 = ag.assignments.create!(context: @course)

      assignmentTag1 = @module.add_item type: "assignment", id: assignment1.id

      get "item_redirect", params: { course_id: @course.id, id: assignmentTag1.id }
      assert_unauthorized
    end

    it "still redirects for unpublished modules if teacher" do
      user_session(@teacher)

      @module = @course.context_modules.create!
      ag = @course.assignment_groups.create!
      assignment1 = ag.assignments.create!(context: @course)

      assignmentTag1 = @module.add_item type: "assignment", id: assignment1.id

      assignmentTag1.unpublish

      get "item_redirect", params: { course_id: @course.id, id: assignmentTag1.id }
      expect(response).to be_redirect
      expect(response).to redirect_to course_assignment_url(@course, assignment1, module_item_id: assignmentTag1.id)
    end

    it "still redirects for unpublished modules if teacher and course is concluded" do
      user_session(@teacher)

      @module = @course.context_modules.create!
      ag = @course.assignment_groups.create!
      assignment1 = ag.assignments.create!(context: @course)

      assignmentTag1 = @module.add_item type: "assignment", id: assignment1.id

      assignmentTag1.unpublish
      @course.complete!

      get "item_redirect", params: { course_id: @course.id, id: assignmentTag1.id }
      expect(response).to be_redirect
      expect(response).to redirect_to course_assignment_url(@course, assignment1, module_item_id: assignmentTag1.id)
    end

    it "does not redirect for unpublished modules if student" do
      user_session(@student)

      @module = @course.context_modules.create!
      ag = @course.assignment_groups.create!
      assignment1 = ag.assignments.create!(context: @course)

      assignmentTag1 = @module.add_item type: "assignment", id: assignment1.id

      assignmentTag1.unpublish

      get "item_redirect", params: { course_id: @course.id, id: assignmentTag1.id }
      assert_unauthorized
    end

    it "redirects to an assignment page" do
      user_session(@student)

      @module = @course.context_modules.create!
      ag = @course.assignment_groups.create!
      assignment1 = ag.assignments.create!(context: @course)

      assignmentTag1 = @module.add_item type: "assignment", id: assignment1.id

      get "item_redirect", params: { course_id: @course.id, id: assignmentTag1.id }
      expect(response).to be_redirect
      expect(response).to redirect_to course_assignment_url(@course, assignment1, module_item_id: assignmentTag1.id)
    end

    it "redirects to a wiki page" do
      user_session(@student)

      @module = @course.context_modules.create!
      page = wiki_page_model(course: @course)

      page_tag = @module.add_item type: "wiki_page", id: page.id

      get "item_redirect", params: { course_id: @course.id, id: page_tag.id }
      expect(response).to be_redirect
      expect(response).to redirect_to course_wiki_page_url(@course, page, module_item_id: page_tag.id)
    end

    it "redirects to a quiz page" do
      user_session(@student)

      @module = @course.context_modules.create!
      quiz = @course.quizzes.create!
      quiz.publish!

      tag = @module.add_item type: "quiz", id: quiz.id
      tag.publish if tag.unpublished?

      get "item_redirect", params: { course_id: @course.id, id: tag.id }
      expect(response).to be_redirect
      expect(response).to redirect_to course_quiz_url(@course, quiz, module_item_id: tag.id)
    end

    it "marks an external url item read" do
      user_session(@student)
      @module = @course.context_modules.create!
      tag = @module.add_item type: "external_url", url: "http://lolcats", title: "lol"
      tag.publish if tag.unpublished?
      @module.completion_requirements = { tag.id => { type: "must_view" } }
      @module.save!
      expect(@module.evaluate_for(@user)).to be_unlocked
      get "item_redirect", params: { course_id: @course.id, id: tag.id }
      requirements_met = @module.evaluate_for(@user).requirements_met
      expect(requirements_met[0][:type]).to eq "must_view"
      expect(requirements_met[0][:id]).to eq tag.id
    end

    it "does not mark a locked external url item read" do
      user_session(@student)
      @module = @course.context_modules.create! unlock_at: 1.week.from_now
      tag = @module.add_item type: "external_url", url: "http://lolcats", title: "lol"
      @module.completion_requirements = { tag.id => { type: "must_view" } }
      @module.save!
      expect(@module.evaluate_for(@user)).to be_locked
      get "item_redirect", params: { course_id: @course.id, id: tag.id }
      expect(@module.evaluate_for(@user).requirements_met).to be_blank
    end

    it "does not mark an unpublished external url item read" do
      user_session(@student)
      @module = @course.context_modules.create!
      @module.unpublish
      tag = @module.add_item type: "external_url", url: "http://lolcats", title: "lol"
      @module.completion_requirements = { tag.id => { type: "must_view" } }
      @module.save!
      expect(@module.evaluate_for(@user)).to be_locked
      get "item_redirect", params: { course_id: @course.id, id: tag.id }
      expect(@module.evaluate_for(@user).requirements_met).to be_blank
    end

    context "with seamless redirect feature flag" do
      before do
        Account.site_admin.enable_feature!(:module_external_url_seamless_redirect)
      end

      it "redirects directly to external URL for new_tab items when follow_redirect param present" do
        user_session(@student)
        @module = @course.context_modules.create!
        tag = @module.add_item type: "external_url", url: "http://example.com/lolcats", title: "lol", new_tab: true
        tag.publish if tag.unpublished?
        @module.completion_requirements = { tag.id => { type: "must_view" } }
        @module.save!
        get "item_redirect", params: { course_id: @course.id, id: tag.id, follow_redirect: "1" }
        expect(response).to redirect_to("http://example.com/lolcats")
        requirements_met = @module.evaluate_for(@user).requirements_met
        expect(requirements_met[0][:type]).to eq "must_view"
        expect(requirements_met[0][:id]).to eq tag.id
      end

      it "renders intermediate page for prev/next navigation (no follow_redirect param)" do
        user_session(@student)
        @module = @course.context_modules.create!
        tag = @module.add_item type: "external_url", url: "http://example.com/lolcats", title: "lol", new_tab: true
        tag.publish if tag.unpublished?
        @module.save!
        get "item_redirect", params: { course_id: @course.id, id: tag.id }
        expect(response).to render_template("context_modules/url_show")
      end

      it "still renders view for non-new_tab external URLs" do
        user_session(@student)
        @module = @course.context_modules.create!
        tag = @module.add_item type: "external_url", url: "http://example.com/lolcats", title: "lol", new_tab: false
        tag.publish if tag.unpublished?
        @module.save!
        get "item_redirect", params: { course_id: @course.id, id: tag.id, follow_redirect: "1" }
        expect(response).to render_template("context_modules/url_show")
      end
    end
  end

  describe "POST 'reorder'" do
    it "works" do
      course_with_teacher_logged_in(active_all: true)
      m1 = @course.context_modules.create!
      m2 = @course.context_modules.create!
      time = 1.minute.ago
      ContextModule.where(id: [m1, m2]).update_all(updated_at: time)

      post "reorder", params: { course_id: @course.id, order: "#{m2.id},#{m1.id}" }
      expect(response).to be_successful
      expect(m1.reload.position).to eq 2
      expect(m1.updated_at > time).to be_truthy
      expect(m2.reload.position).to eq 1
      expect(m2.updated_at > time).to be_truthy
    end
  end

  describe "POST 'reorder_items'" do
    def make_content_tag(assignment, course, mod)
      ct = ContentTag.new
      ct.content_id = assignment.id
      ct.content_type = "Assignment"
      ct.context_id = course.id
      ct.context_type = "Course"
      ct.title = "Assignment #{assignment.id}"
      ct.tag_type = "context_module"
      ct.context_module_id = mod.id
      ct.context_code = "course_#{course.id}"
      ct.save!
      ct
    end

    it "reorders items" do
      course_with_teacher_logged_in(active_all: true)

      ag = @course.assignment_groups.create!
      a1 = ag.assignments.create!(context: @course)
      a1.points_possible = 10
      a1.save
      a2 = ag.assignments.create!(context: @course)
      m1 = @course.context_modules.create!
      m2 = @course.context_modules.create!

      ct1 = make_content_tag(a1, @course, m1)
      ct2 = make_content_tag(a2, @course, m1)

      post "reorder_items", params: { course_id: @course.id, context_module_id: m2.id, order: ct2.id.to_s }
      ct2.reload
      expect(ct2.context_module).to eq m2
      ct1.reload
      expect(ct1.context_module).to eq m1
    end

    it "reorders unpublished items" do
      course_with_teacher_logged_in(active_all: true)
      pageA = @course.wiki_pages.create title: "pageA"
      pageA.workflow_state = "unpublished"
      pageA.save
      pageB = @course.wiki_pages.create! title: "pageB"
      m1 = @course.context_modules.create!
      tagB = m1.add_item({ type: "wiki_page", id: pageB.id }, nil, position: 1)
      expect(tagB).to be_published
      tagA = m1.add_item({ type: "wiki_page", id: pageA.id }, nil, position: 2)
      expect(tagA).to be_unpublished
      expect(m1.reload.content_tags.ordered.pluck(:id)).to eq [tagB.id, tagA.id]
      post "reorder_items", params: { course_id: @course.id, context_module_id: m1.id, order: "#{tagA.id},#{tagB.id}" }
      tags = m1.reload.content_tags.ordered.to_a
      expect(tags.map(&:position)).to eq [1, 2]
      expect(tags.map(&:id)).to eq [tagA.id, tagB.id]
    end

    it "only touches module once on reorder" do
      course_with_teacher_logged_in(active_all: true)
      assign_group = @course.assignment_groups.create!
      mod = @course.context_modules.create!

      tags = []
      5.times do
        assign = assign_group.assignments.create!(context: @course)
        tags << make_content_tag(assign, @course, mod)
      end

      expect(ContentTag).to receive(:touch_context_modules).once
      order = tags.reverse.map(&:id)
      post "reorder_items", params: { course_id: @course.id, context_module_id: mod.id, order: order.join(",") }
      expect(mod.reload.content_tags.map(&:id)).to eq order
    end
  end

  describe "POST 'add_item'" do
    before :once do
      course_with_teacher(active_all: true)
      @module = @course.context_modules.create!
    end

    before do
      user_session(@teacher)
    end

    it "sets position" do
      @module.add_item({ type: "context_module_sub_header", title: "foo!" }, nil, position: 1)
      post "add_item", params: { course_id: @course.id, context_module_id: @module.id, item: { type: "context_module_sub_header", title: "bar!", position: 3 } }
      expect(@module.content_tags.map { |tag| [tag.title, tag.position] }).to match_array([["foo!", 1], ["bar!", 3]])
    end

    it "does not duplicate an existing position" do
      @module.add_item({ type: "context_module_sub_header", title: "foo!" }, nil, position: 3)
      post "add_item", params: { course_id: @course.id, context_module_id: @module.id, item: { type: "context_module_sub_header", title: "bar!", position: 3 } }
      expect(@module.content_tags.map { |tag| [tag.title, tag.position] }).to match_array([["foo!", 3], ["bar!", 4]])
    end

    it "allows a user with only manage_course_content_add permissions to add a module item" do
      RoleOverride.create!(context: @course.account, permission: "manage_course_content_edit", role: teacher_role, enabled: false)
      assignment = @course.assignments.create! title: "An Assignment"
      post "add_item", params: { course_id: @course.id, context_module_id: @module.id, item: { type: "assignment", title: "Assignment", id: assignment.id } }
      expect(response).to be_successful
      assignment_item = ContentTag.last
      expect(assignment_item.content_id).to eq(assignment.id)
    end

    describe "update_module_link_default_tab" do
      it "updates the user preference value to true when external_url is added" do
        @teacher.set_preference(:module_links_default_new_tab, false)
        post "add_item", params: { course_id: @course.id, context_module_id: @module.id, item: { type: "external_url", title: "URL", url: "http://example.org", new_tab: 1 } }
        expect(@teacher.get_preference(:module_links_default_new_tab)).to be_truthy
      end

      it "updates the user preference value to false when external_url is added" do
        @teacher.set_preference(:module_links_default_new_tab, true)
        post "add_item", params: { course_id: @course.id, context_module_id: @module.id, item: { type: "external_url", title: "URL", url: "http://example.org", new_tab: 0 } }
        expect(@teacher.get_preference(:module_links_default_new_tab)).to be_falsey
      end

      it "does not update the user preference value when assignment is added" do
        @teacher.set_preference(:module_links_default_new_tab, false)
        assignment = @course.assignments.create! title: "An Assignment"
        post "add_item", params: { course_id: @course.id, context_module_id: @module.id, item: { type: "assignment", title: "Assignment", id: assignment.id, new_tab: 1 } }
        expect(@teacher.get_preference(:module_links_default_new_tab)).to be_falsey
      end
    end
  end

  describe "PUT 'update_item'" do
    before :once do
      course_with_teacher(active_all: true)
      @module = @course.context_modules.create!
      @assignment = @course.assignments.create! title: "An Assignment"
      @assignment_item = @module.add_item type: "assignment", id: @assignment.id
      @external_url_item = @module.add_item type: "external_url", title: "Example URL", url: "http://example.org"
    end

    before do
      user_session(@teacher)
    end

    it "updates the tag title" do
      put "update_item", params: { course_id: @course.id, id: @assignment_item.id, content_tag: { title: "New Title" } }
      expect(@assignment_item.reload.title).to eq "New Title"
    end

    it "updates the asset title" do
      put "update_item", params: { course_id: @course.id, id: @assignment_item.id, content_tag: { title: "New Title" } }
      expect(@assignment.reload.title).to eq "New Title"
    end

    it "updates indent" do
      put "update_item", params: { course_id: @course.id, id: @external_url_item.id, content_tag: { indent: 2 } }
      expect(@external_url_item.reload.indent).to eq 2
    end

    it "updates the url for an external url item" do
      new_url = "http://example.org/new_url"
      put "update_item", params: { course_id: @course.id, id: @external_url_item.id, content_tag: { url: new_url } }
      expect(@external_url_item.reload.url).to eq new_url
    end

    it "ignores the url for a non-applicable type" do
      put "update_item", params: { course_id: @course.id, id: @assignment_item.id, content_tag: { url: "http://example.org/new_url" } }
      expect(@assignment_item.reload.url).to be_nil
    end

    describe "update_module_link_default_tab" do
      it "updates the user preference value to true when external_url is updated" do
        @teacher.set_preference(:module_links_default_new_tab, false)
        put "update_item", params: { course_id: @course.id, id: @external_url_item.id, content_tag: { url: "http://newurl.org", new_tab: 1 } }
        expect(@teacher.get_preference(:module_links_default_new_tab)).to be_truthy
      end

      it "updates the user preference value to false when external_url is updated" do
        @teacher.set_preference(:module_links_default_new_tab, true)
        @external_url_item.new_tab = true
        @external_url_item.save!
        put "update_item", params: { course_id: @course.id, id: @external_url_item.id, content_tag: { url: "http://newurl.org", new_tab: 0 } }
        expect(@teacher.get_preference(:module_links_default_new_tab)).to be_falsey
      end

      it "does not update the user preference value when assignment is updated" do
        @teacher.set_preference(:module_links_default_new_tab, false)
        put "update_item", params: { course_id: @course.id, id: @assignment_item.id, content_tag: { new_tab: 1 } }
        expect(@teacher.get_preference(:module_links_default_new_tab)).to be_falsey
      end
    end

  end

  describe "GET item_details" do
    before :once do
      course_with_teacher(active_all: true)
      student_in_course(active_all: true)
      @m1 = @course.context_modules.create!(name: "first module")
      @m1.publish
      @m2 = @course.context_modules.create(name: "middle foo")
      @m2.workflow_state = "unpublished"
      @m2.save!
      @m3 = @course.context_modules.create!(name: "last module")
      @m3.publish

      @page = @course.wiki_pages.create!(title: "Page", workflow_state: "active")
      @page_tag = @m1.add_item type: "wiki_page", id: @page.id
    end

    it "shows unpublished modules for teachers" do
      user_session(@teacher)
      get "item_details", params: { course_id: @course.id, module_item_id: @page_tag.id, id: "wiki_page_#{@page.id}" }
      json = json_parse(response.body)
      expect(json["next_module"]["context_module"]["id"]).to eq @m2.id
    end

    it "skips unpublished modules for students" do
      user_session(@student)
      get "item_details", params: { course_id: @course.id, module_item_id: @page_tag.id, id: "wiki_page_#{@page.id}" }
      json = json_parse(response.body)
      expect(json["next_module"]["context_module"]["id"]).to eq @m3.id
    end

    it "parses namespaced quiz as id" do
      user_session(@teacher)
      quiz = @course.quizzes.create!
      quiz.publish!

      quiz_tag = @m2.add_item type: "quiz", id: quiz.id

      get "item_details", params: { course_id: @course.id, module_item_id: quiz_tag.id, id: "quizzes:quiz_#{quiz.id}" }
      json = json_parse(response.body)
      expect(json["current_item"]["content_tag"]["content_type"]).to eq "Quizzes::Quiz"
    end
  end

  describe "GET progressions" do
    context "unauthenticated user in public course" do
      before(:once) do
        course_factory(is_public: true, active_all: true)
        @user = nil
        @mod1 = @course.context_modules.create!(name: "unlocked")
        @mod2 = @course.context_modules.create!(name: "locked", unlock_at: 1.week.from_now)
      end

      it "requires authentication even for legacy public module progressions" do
        get "progressions", params: { course_id: @course.id }, format: "json"
        expect(response).to have_http_status :unauthorized
      end

      it "requires authentication to read assignment data" do
        assignment = @course.assignments.create!(title: "hello")
        @mod1.add_item(type: "assignment", id: assignment.id)
        get "content_tag_assignment_data", params: { course_id: @course.id }, format: "json"
        expect(response).to have_http_status :unauthorized
      end

      it "allows item_redirect for published module items" do
        assignment = @course.assignments.create!(title: "hello")
        tag = @mod1.add_item(type: "assignment", id: assignment.id)
        get "item_redirect", params: { course_id: @course.id, id: tag.id }
        expect(response).to be_redirect
      end

      it "allows module_redirect for published modules" do
        assignment = @course.assignments.create!(title: "hello")
        @mod1.add_item(type: "assignment", id: assignment.id)
        get "module_redirect", params: { course_id: @course.id, context_module_id: @mod1.id, first: 1 }
        expect(response).to be_redirect
      end
    end

    before :once do
      course_with_teacher(active_all: true)
      student_in_course(active_all: true)
      @module = @course.context_modules.create!(name: "first module")
      @module.publish
      @wiki = @course.wiki_pages.create!(title: "wiki", body: "hi")

      @tag = @module.add_item(id: @wiki.id, type: "wiki_page")
      @module.completion_requirements = { @tag.id => { type: "must_view" } }
    end

    before do
      @progression = @module.update_for(@student, :read, @tag)
    end

    it "returns all student progressions to teacher" do
      user_session(@teacher)
      get "progressions", params: { course_id: @course.id }, format: "json"
      json = json_parse(response.body)
      expect(json.length).to eq 1
    end

    it "returns a single student progression" do
      user_session(@student)
      get "progressions", params: { course_id: @course.id }, format: "json"
      json = json_parse(response.body)
      expect(json.length).to eq 1
    end

    context "with large_roster" do
      before :once do
        @course.large_roster = true
        @course.save!
      end

      it "returns a single student progression" do
        user_session(@student)
        get "progressions", params: { course_id: @course.id }, format: "json"
        json = json_parse(response.body)
        expect(json.length).to eq 1
      end

      it "does not return any student progressions to teacher" do
        user_session(@teacher)
        get "progressions", params: { course_id: @course.id }, format: "json"
        json = json_parse(response.body)
        expect(json.length).to eq 0
      end
    end
  end

  describe "GET assignment_info" do
    it "returns updated due dates/points possible" do
      Timecop.freeze(1.minute.ago) do
        course_with_student_logged_in active_all: true
        @mod = @course.context_modules.create!
        @assign = @course.assignments.create! title: "WHAT", points_possible: 123
        @tag = @mod.add_item(type: "assignment", id: @assign.id)
      end
      enable_cache do
        get "content_tag_assignment_data", params: { course_id: @course.id }, format: "json" # precache
        @assign.points_possible = 456
        @assign.save!
        get "content_tag_assignment_data", params: { course_id: @course.id }, format: "json"
        json = json_parse(response.body)
        expect(json[@tag.id.to_s]["points_possible"].to_i).to be 456
      end
    end

    it "returns the common date to a targeted student" do
      course_with_student_logged_in(active_all: true)
      mod = @course.context_modules.create!
      assignment = @course.assignments.create!(title: "Upload", due_at: 1.week.from_now, only_visible_to_overrides: true)
      override = assignment.assignment_overrides.create!(set_type: "ADHOC")
      override.assignment_override_students.create!(user: @student)
      tag = mod.add_item(type: "assignment", id: assignment.id)
      get "content_tag_assignment_data", params: { course_id: @course.id }, format: "json"
      expect(json_parse(response.body).fetch(tag.id.to_s).fetch("due_date").to_date).to eq(assignment.due_at.to_date)
    end

    it "does not cache 'past_due'" do
      course_with_student_logged_in(active_all: true)
      @mod = @course.context_modules.create!
      @assign = @course.assignments.create!(title: "sad", due_at: 1.week.from_now, submission_types: "online_text_entry")
      @tag = @mod.add_item(type: "assignment", id: @assign.id)

      enable_cache do
        get "content_tag_assignment_data", params: { course_id: @course.id }, format: "json" # precache
        json = json_parse(response.body)
        expect(json[@tag.id.to_s]["past_due"]).to be_nil

        Timecop.freeze(2.weeks.from_now) do
          get "content_tag_assignment_data", params: { course_id: @course.id }, format: "json"
          json = json_parse(response.body)
          expect(json[@tag.id.to_s]["past_due"]).to be_truthy
        end
      end
    end

    it "returns past_due if survey quiz is past due" do
      course_with_student_logged_in(active_all: true)
      @mod = @course.context_modules.create!
      @quiz = @course.quizzes.create!(title: "sad", due_at: 1.week.ago, quiz_type: "survey")
      @quiz.publish!
      @tag = @mod.add_item(type: "quiz", id: @quiz.id)

      get "content_tag_assignment_data", params: { course_id: @course.id }, format: "json"
      json = json_parse(response.body)
      expect(json[@tag.id.to_s]["past_due"]).to be_present
    end

    it "does not return past_due if survey quiz is completed" do
      course_with_student_logged_in(active_all: true)
      @mod = @course.context_modules.create!
      @quiz = @course.quizzes.create!(title: "sad", due_at: 1.week.ago, quiz_type: "survey")
      @quiz.publish!
      @tag = @mod.add_item(type: "quiz", id: @quiz.id)

      @quiz.generate_submission(@student).complete!

      get "content_tag_assignment_data", params: { course_id: @course.id }, format: "json" # precache
      json = json_parse(response.body)
      expect(json[@tag.id.to_s]["past_due"]).to be_blank
    end

    it "returns external urls properly" do
      course_with_teacher_logged_in(active_all: true)
      @module = @course.context_modules.create!
      @module.add_item type: "external_url", url: "http://lolcats", title: "lol"
      get "content_tag_assignment_data", params: { course_id: @course.id }, format: "json"
      expect(response).to be_successful
    end
  end

  describe "GET show" do
    before :once do
      course_with_teacher(active_all: true)
    end

    it "redirects to the module on the index page" do
      @m2 = @course.context_modules.create!(name: "published hey")
      user_session(@teacher)
      get "show", params: { course_id: @course.id, id: @m2.id }
      expect(response).to redirect_to course_context_modules_url(course_id: @course.id, anchor: "module_#{@m2.id}")
    end

    it "unauthorizeds for students and unpublished modules" do
      @m1 = @course.context_modules.create(name: "unpublished oi")
      @m1.workflow_state = "unpublished"
      @m1.save!
      student_in_course active_all: true
      user_session(@student)
      get "show", params: { course_id: @course.id, id: @m1.id }
      assert_unauthorized
    end
  end


  describe "POST 'toggle_collapse_all'" do
    it "collapses all modules as teacher when passed collapse=1" do
      course_with_teacher_logged_in(active_all: true)
      page1 = @course.wiki_pages.create title: "test 1"
      page2 = @course.wiki_pages.create title: "test 2"
      module1 = @course.context_modules.create!
      module2 = @course.context_modules.create!
      module1.add_item type: "page", id: page1.id
      module2.add_item type: "page", id: page2.id

      post "toggle_collapse_all", params: { collapse: "1", course_id: @course.id }
      expect(response).to be_successful
      progression1 = module1.evaluate_for(@teacher)
      progression2 = module2.evaluate_for(@teacher)
      expect(progression1.collapsed).to be_truthy
      expect(progression2.collapsed).to be_truthy
    end

    it "expands all modules as student when passed collapse=0" do
      course_with_student_logged_in(active_all: true)
      page1 = @course.wiki_pages.create title: "test 1"
      page2 = @course.wiki_pages.create title: "test 2"
      module1 = @course.context_modules.create!
      module2 = @course.context_modules.create!
      module1.add_item type: "page", id: page1.id
      module2.add_item type: "page", id: page2.id

      post "toggle_collapse_all", params: { collapse: "0", course_id: @course.id }
      expect(response).to be_successful
      progression1 = module1.evaluate_for(@student)
      progression2 = module2.evaluate_for(@student)
      expect(progression1.collapsed).to be_falsey
      expect(progression2.collapsed).to be_falsey
    end

    it "works multiple times in a row as a student" do
      course_with_student_logged_in(active_all: true)
      page1 = @course.wiki_pages.create title: "test 1"
      module1 = @course.context_modules.create!
      module1.add_item type: "page", id: page1.id

      post "toggle_collapse_all", params: { collapse: "1", course_id: @course.id }
      post "toggle_collapse_all", params: { collapse: "0", course_id: @course.id }
      post "toggle_collapse_all", params: { collapse: "0", course_id: @course.id }
      expect(response).to be_successful
      progression1 = module1.evaluate_for(@student)
      expect(progression1.collapsed).to be_falsey
    end
  end

  describe "POST 'toggle_collapse'" do
    it "should not create N+1 queries for assignment content tags" do
      course_with_teacher_logged_in(active_all: true)

      @module = @course.context_modules.create!(name: "Test Module")

      # Create multiple assignments and add them to the module
      assignments = []
      5.times do |i|
        assignment = @course.assignments.create!(title: "Assignment #{i + 1}")
        assignments << assignment
        @module.add_item(type: "assignment", id: assignment.id)
      end

      # Ensure module is not collapsed initially
      progression = @module.evaluate_for(@teacher)
      progression.update!(collapsed: false)

      # Count queries to ensure no N+1 when rendering JSON
      query_count = 0
      query_counter = lambda do |_name, _started, _finished, _unique_id, payload|
        query_count += 1 if payload[:sql]&.include?("SELECT assignments.* FROM")
      end

      ActiveSupport::Notifications.subscribed(query_counter, "sql.active_record") do
        post "toggle_collapse", params: {
          course_id: @course.id,
          context_module_id: @module.id,
          collapse: "1",
          format: "json"
        }
      end

      expect(response).to be_successful
      expect(query_count).to be <= 1, "Expected at most 1 assignment query, got #{query_count}"

      response_data = response.parsed_body
      expect(response_data).to eq(JSON.parse(progression.reload.to_json))
    end
  end
end
