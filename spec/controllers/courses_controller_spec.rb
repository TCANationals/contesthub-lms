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

require_relative "../helpers/k5_common"

describe CoursesController do
  include K5Common

  describe "GET 'index'" do
    before do
      controller.instance_variable_set(:@domain_root_account, Account.default)
    end

    def get_index(user: nil, index_params: {})
      user_session(user) if user
      user ||= @user
      controller.instance_variable_set(:@current_user, user)
      get "index", params: index_params
      controller.load_enrollments_for_index
    end

    it "forces login" do
      course_with_student(active_all: true)
      get "index"
      expect(response).to be_redirect
    end

    it "assigns variables" do
      course_with_student_logged_in(active_all: true)
      get_index
      expect(response).to be_successful
      expect(assigns[:current_enrollments]).not_to be_nil
      expect(assigns[:current_enrollments]).not_to be_empty
      expect(assigns[:current_enrollments][0]).to eql(@enrollment)
      expect(assigns[:past_enrollments]).not_to be_nil
      expect(assigns[:future_enrollments]).not_to be_nil
      expect(assigns[:js_env][:CREATE_COURSES_PERMISSIONS][:PERMISSION]).to be_nil
      expect(assigns[:js_env][:CREATE_COURSES_PERMISSIONS][:RESTRICT_TO_MCC_ACCOUNT]).to be_truthy
      expect(assigns[:js_env][:CREATE_COURSES_PERMISSIONS][:VIEWABLE_ACCOUNT_IDS]).to be_nil
    end

    it "does not duplicate enrollments in variables" do
      course_with_student_logged_in(active_all: true)
      course_factory
      @course.start_at = 2.weeks.from_now
      @course.restrict_enrollments_to_course_dates = true
      @course.save!
      @course.offer!
      @course.enroll_student(@user)
      get_index
      expect(response).to be_successful
      assigns[:future_enrollments].each do |e|
        expect(assigns[:current_enrollments]).not_to include e
      end
    end

    it "sets k5_theme when k5 is enabled" do
      course_with_student_logged_in
      toggle_k5_setting(@course.account)

      get_index(user: @student)
      expect(assigns[:css_bundles].flatten).to include :k5_theme, :k5_font
    end

    it "does not set k5_theme when k5 is off" do
      course_with_student_logged_in

      get_index(user: @student)
      expect(assigns[:css_bundles].flatten).not_to include :k5_theme, :k5_font
    end

    it "does not include k5_font css bundle if use_classic_font? is true" do
      course_with_student_logged_in
      toggle_k5_setting(@course.account)
      toggle_classic_font_setting(@course.account)

      get_index(user: @student)
      expect(assigns[:css_bundles].flatten).to include :k5_theme
      expect(assigns[:css_bundles].flatten).not_to include :k5_font
    end

    context "when the user prefers the dyslexia friendly font" do
      before do
        course_with_student_logged_in(active_all: true)
        toggle_k5_setting(@course.account)
        @student.enable_feature!(:use_dyslexic_font)
      end

      it "does not include k5_font css bundle" do
        get_index(user: @student)
        expect(assigns[:css_bundles].flatten).to include :k5_theme
        expect(assigns[:css_bundles].flatten).not_to include :k5_font
      end
    end

    describe "homeroom courses" do
      before :once do
        @account = Account.default
        @account.enable_as_k5_account!

        @teacher1 = user_factory(active_all: true, account: @account)
        @student1 = user_factory(active_all: true, account: @account)

        @subject = course_factory(account: @account, course_name: "Subject", active_all: true)
        @homeroom = course_factory(account: @account, course_name: "Homeroom", active_all: true)
        @homeroom.homeroom_course = true
        @homeroom.save!

        @subject.enroll_teacher(@teacher1).accept!
        @subject.enroll_student(@student1).accept!
        @homeroom.enroll_teacher(@teacher1).accept!
        @homeroom.enroll_student(@student1).accept!
      end

      it "is not included for students" do
        controller.instance_variable_set(:@current_user, @student1)
        controller.load_enrollments_for_index
        expect(assigns[:current_enrollments].length).to be 1
        expect(assigns[:current_enrollments][0].course.name).to eq "Subject"
      end

      it "is included for teachers" do
        controller.instance_variable_set(:@current_user, @teacher1)
        controller.load_enrollments_for_index
        expect(assigns[:current_enrollments].length).to be 2
      end

      it "is included for users with teacher and student enrollments" do
        course_factory(active_all: true)
        @course.enroll_teacher(@student1).accept!
        controller.instance_variable_set(:@current_user, @student1)
        controller.load_enrollments_for_index
        expect(assigns[:current_enrollments].length).to be 3
      end
    end

    describe "_load_enrollments_for_index" do
      before do
        course_with_student_logged_in(active_all: true)
        controller.instance_variable_set(:@current_user, @student)
      end

      context "with optimized_load_enrollments_for_index feature flag enabled" do
        before { Account.site_admin.enable_feature!(:optimized_load_enrollments_for_index) }

        it "preloads role on enrollments" do
          enrollments = controller.send(:_load_enrollments_for_index)
          expect(enrollments.first.association(:role).loaded?).to be true
        end

        it "preloads enrollment_state on enrollments" do
          enrollments = controller.send(:_load_enrollments_for_index)
          expect(enrollments.first.association(:enrollment_state).loaded?).to be true
        end

        it "preloads course_section on enrollments" do
          enrollments = controller.send(:_load_enrollments_for_index)
          expect(enrollments.first.association(:course_section).loaded?).to be true
        end

        it "preloads course on enrollments" do
          enrollments = controller.send(:_load_enrollments_for_index)
          expect(enrollments.first.association(:course).loaded?).to be true
        end

        it "preloads enrollment_term through course" do
          enrollments = controller.send(:_load_enrollments_for_index)
          expect(enrollments.first.course.association(:enrollment_term).loaded?).to be true
        end

        it "produces the same enrollment classification as the old path" do
          Account.site_admin.disable_feature!(:optimized_load_enrollments_for_index)
          controller.load_enrollments_for_index
          old_current = assigns[:current_enrollments].map(&:id).sort

          Account.site_admin.enable_feature!(:optimized_load_enrollments_for_index)
          controller.load_enrollments_for_index
          new_current = assigns[:current_enrollments].map(&:id).sort

          expect(new_current).to eq old_current
        end
      end

      context "without optimized_load_enrollments_for_index feature flag" do
        before { Account.site_admin.disable_feature!(:optimized_load_enrollments_for_index) }

        it "does not preload role" do
          enrollments = controller.send(:_load_enrollments_for_index)
          expect(enrollments.first.association(:role).loaded?).to be false
        end
      end
    end

    describe "sort_enrollments" do
      it "only calls courses_with_primary_enrollment once when sorting by favorite" do
        course_with_student_logged_in(active_all: true)
        course_factory(active_all: true).enroll_student(@student).accept!

        expect(@student).to receive(:courses_with_primary_enrollment).once.and_call_original

        get_index(index_params: { cc_sort: "favorite" })
      end

      it "does not call courses_with_primary_enrollment when not sorting by favorite" do
        course_with_student_logged_in(active_all: true)

        expect(@student).not_to receive(:courses_with_primary_enrollment)

        get_index(index_params: { cc_sort: "course" })
      end
    end

    shared_examples "sorting" do
      before do
        @course1 = (type == "future") ? Account.default.courses.create!(name: "A", start_at: 1.month.from_now, restrict_enrollments_to_course_dates: true) : Account.default.courses.create!(name: "A")
        @course2 = (type == "future") ? Account.default.courses.create!(name: "Z", start_at: 1.month.from_now, restrict_enrollments_to_course_dates: true) : Account.default.courses.create!(name: "Z")

        # user is enrolled as a student in course 1
        enrollment1 = course_with_student user: @student, course: @course1
        enrollment1.invite!

        # publish course 2
        @course2.offer!
        # user is enrolled as a ta in course 2
        enrollment2 = course_with_ta course: @course2, user: @student, active_all: true

        term1 = @course1.root_account.enrollment_terms.create!(name: "Term 1")
        @course1.enrollment_term = term1
        @course1.save!

        term2 = @course2.root_account.enrollment_terms.create!(name: "Term 2")
        @course2.enrollment_term = term2
        @course2.save!

        @student.set_preference(:course_nicknames, @course1.id, "English")
        @student.set_preference(:course_nicknames, @course2.id, "Math")

        @student.favorites.create!(context: @course2)

        if type == "past"
          [enrollment1, enrollment2].each(&:complete!)
        end
      end

      context "on published column" do
        it "lists unpublished courses after published" do
          user_session(@student)
          get_index
          expect(assigns["#{type}_enrollments"].map(&:course_id)).to eq [@course2.id, @course1.id]
        end

        it "lists unpublished courses after published when descending order" do
          user_session(@student)
          get_index(index_params: { sort_column => "published", order_column => "desc" })
          expect(assigns["#{type}_enrollments"].map(&:course_id)).to eq [@course1.id, @course2.id]
        end
      end

      context "on enrolled as column" do
        it "lists enrollment type alphabetically" do
          user_session(@student)
          get_index(index_params: { sort_column => "enrolled_as" })
          expect(assigns["#{type}_enrollments"].map(&:course_id)).to eq [@course1.id, @course2.id]
        end

        it "lists enrollment type reverse alphabetically when descending order" do
          user_session(@student)
          get_index(index_params: { sort_column => "enrolled_as", order_column => "desc" })
          expect(assigns["#{type}_enrollments"].map(&:course_id)).to eq [@course2.id, @course1.id]
        end
      end

      context "on term column" do
        it "lists terms alphabetically" do
          user_session(@student)
          get_index(index_params: { sort_column => "term" })
          expect(assigns["#{type}_enrollments"].map(&:course_id)).to eq [@course1.id, @course2.id]
        end

        it "lists terms reverse alphabetically when descending order" do
          user_session(@student)
          get_index(index_params: { sort_column => "term", order_column => "desc" })
          expect(assigns["#{type}_enrollments"].map(&:course_id)).to eq [@course2.id, @course1.id]
        end
      end

      context "on nickname column" do
        it "lists course nicknames alphabetically" do
          user_session(@student)
          get_index(index_params: { sort_column => "nickname" })
          expect(assigns["#{type}_enrollments"].map(&:course_id)).to eq [@course1.id, @course2.id]
        end

        it "lists course nicknames reverse alphabetically when descending order" do
          user_session(@student)
          get_index(index_params: { sort_column => "nickname", order_column => "desc" })
          expect(assigns["#{type}_enrollments"].map(&:course_id)).to eq [@course2.id, @course1.id]
        end
      end

      context "on course name column" do
        it "lists course names alphabetically" do
          user_session(@student)
          get_index(index_params: { sort_column => "course" })
          expect(assigns["#{type}_enrollments"].map(&:course_id)).to eq [@course1.id, @course2.id]
        end

        it "lists course names reverse alphabetically when descending order" do
          user_session(@student)
          get_index(index_params: { sort_column => "course", order_column => "desc" })
          expect(assigns["#{type}_enrollments"].map(&:course_id)).to eq [@course2.id, @course1.id]
        end
      end

      context "on favorites column" do
        it "lists favorited courses first" do
          user_session(@student)
          get_index(index_params: { sort_column => "favorite" })
          if type == "past"
            # Only active courses can be favorited. Therefore, we don't expect the sorting to affect the order.
            expect(assigns["#{type}_enrollments"].map(&:course_id)).to eq [@course1.id, @course2.id]
          else
            expect(assigns["#{type}_enrollments"].map(&:course_id)).to eq [@course2.id, @course1.id]
          end
        end

        it "lists favorited courses last when descending order" do
          user_session(@student)
          get_index(index_params: { sort_column => "favorite", order_column => "desc" })
          if type == "past"
            # Only active courses can be favorited. Therefore, the list will just be reversed from its ascending order.
            expect(assigns["#{type}_enrollments"].map(&:course_id)).to eq [@course2.id, @course1.id]
          else
            expect(assigns["#{type}_enrollments"].map(&:course_id)).to eq [@course1.id, @course2.id]
          end
        end
      end

      context "on accessibility column" do
        before do
          account = Account.default
          account.enable_feature!(:a11y_checker)
          @course1.enable_feature!(:a11y_checker_eap)
          @course2.enable_feature!(:a11y_checker_eap)

          # Disable scan callbacks to avoid interference
          allow_any_instance_of(Course).to receive(:a11y_checker_enabled?).and_return(false)

          wiki_page = wiki_page_model(course: @course1, title: "Wiki Page", body: "<div><h1>Document Title</h1></div>")
          scan = AccessibilityResourceScan.create!(
            context: wiki_page,
            course: @course1,
            workflow_state: "completed",
            resource_name: wiki_page.title,
            resource_workflow_state: "published",
            resource_updated_at: wiki_page.updated_at,
            issue_count: 1
          )
          accessibility_issue_model(
            course: @course1,
            accessibility_resource_scan: scan,
            rule_type: Accessibility::Rules::HeadingsStartAtH2Rule.id,
            node_path: "./div/h1"
          )

          # Re-enable for the actual test
          allow_any_instance_of(Course).to receive(:a11y_checker_enabled?).and_call_original
        end

        it "lists courses with less accessibility issues first" do
          user_session(@student)
          get_index(index_params: { sort_column => "accessibility" })
          expect(assigns["#{type}_enrollments"].map(&:course_id)).to eq [@course2.id, @course1.id]
        end

        it "lists courses with less accessibility issues last when descending order" do
          user_session(@student)
          get_index(index_params: { sort_column => "accessibility", order_column => "desc" })
          expect(assigns["#{type}_enrollments"].map(&:course_id)).to eq [@course1.id, @course2.id]
        end
      end
    end

    describe "current_enrollments" do
      it "groups enrollments by course and type" do
        # enrollments with multiple sections of the same type should be de-duped
        course_factory(active_all: true)
        user_factory(active_all: true)
        sec1 = @course.course_sections.create!(name: "section1", end_at: 1.week.ago)
        sec2 = @course.course_sections.create!(name: "section2")
        ens = []
        ens << @course.enroll_student(@user, section: sec1, allow_multiple_enrollments: true)
        ens << @course.enroll_student(@user, section: sec2, allow_multiple_enrollments: true)
        ens << @course.enroll_teacher(@user, section: sec2, allow_multiple_enrollments: true)
        ens.each(&:accept!)

        ens[1].conclude # the current enrollment should take precedence over the concluded one

        user_session(@user)
        get_index
        expect(response).to be_successful
        current_ens = assigns[:current_enrollments]
        expect(current_ens.count).to be(2)

        student_e = current_ens.detect(&:student?)
        teacher_e = current_ens.detect(&:teacher?)
        expect(student_e.course_section).to eq sec2 # pick the "current" one
        expect(teacher_e.course_section).to eq sec2

        expect(assigns[:past_enrollments]).to eql([])
        expect(assigns[:future_enrollments]).to eql([])
      end

      it "includes courses with no applicable start/end dates" do
        # no dates at all
        enrollment1 = student_in_course active_all: true, course_name: "A"

        course2 = Account.default.courses.create! start_at: 2.weeks.ago,
                                                  conclude_at: 1.week.from_now,
                                                  restrict_enrollments_to_course_dates: false,
                                                  name: "B"
        course2.offer!
        enrollment2 = student_in_course user: @student, course: course2, active_all: true

        # future date that doesn't count
        course3 = Account.default.courses.create! start_at: 1.week.from_now,
                                                  conclude_at: 2.weeks.from_now,
                                                  restrict_enrollments_to_course_dates: false,
                                                  name: "C"
        course3.offer!
        enrollment3 = student_in_course user: @student, course: course3, active_all: true

        user_session(@student)
        get_index
        expect(response).to be_successful
        expect(assigns[:past_enrollments]).to be_empty
        expect(assigns[:current_enrollments]).to eq [enrollment1, enrollment2, enrollment3]
        expect(assigns[:future_enrollments]).to be_empty
      end

      it "includes courses with current start/end dates" do
        course1 = Account.default.courses.create! start_at: 1.week.ago,
                                                  conclude_at: 1.week.from_now,
                                                  restrict_enrollments_to_course_dates: true,
                                                  name: "A"
        course1.offer!
        enrollment1 = student_in_course course: course1

        enrollment2 = course_with_student user: @student, course_name: "B", active_all: true
        current_term = Account.default.enrollment_terms.create! name: "current term", start_at: 1.month.ago, end_at: 1.month.from_now
        enrollment2.course.enrollment_term = current_term
        enrollment2.course.save!

        user_session(@student)
        get_index
        expect(response).to be_successful
        expect(assigns[:past_enrollments]).to be_empty
        expect(assigns[:current_enrollments]).to eq [enrollment1, enrollment2]
        expect(assigns[:future_enrollments]).to be_empty
      end

      it "includes 'invited' enrollments, and list them before 'active'" do
        enrollment1 = course_with_student course_name: "Z"
        @student.register!
        @course.offer!
        enrollment1.invite!

        enrollment2 = course_with_student user: @student, course_name: "A", active_all: true

        user_session(@student)
        get_index
        expect(response).to be_successful
        expect(assigns[:past_enrollments]).to be_empty
        expect(assigns[:current_enrollments]).to eq [enrollment1, enrollment2]
        expect(assigns[:future_enrollments]).to be_empty
      end

      it "includes unpublished courses" do
        enrollment = course_with_student
        expect(@course).to be_unpublished
        enrollment.invite!

        user_session(@student)
        get_index
        expect(response).to be_successful
        expect(assigns[:past_enrollments]).to be_empty
        expect(assigns[:current_enrollments]).to eq [enrollment]
        expect(assigns[:future_enrollments]).to be_empty
      end

      context "as enrollment admin" do
        it "includes courses with no applicable start/end dates" do
          # no dates at all
          enrollment1 = teacher_in_course active_all: true, course_name: "A"

          course2 = Account.default.courses.create! start_at: 2.weeks.ago,
                                                    conclude_at: 1.week.from_now,
                                                    restrict_enrollments_to_course_dates: false,
                                                    name: "B"
          course2.offer!
          enrollment2 = teacher_in_course user: @teacher, course: course2, active_all: true

          # future date that doesn't count
          course3 = Account.default.courses.create! start_at: 1.week.from_now,
                                                    conclude_at: 2.weeks.from_now,
                                                    restrict_enrollments_to_course_dates: false,
                                                    name: "C"
          course3.offer!
          enrollment3 = teacher_in_course user: @teacher, course: course3, active_all: true

          user_session(@teacher)
          get_index
          expect(response).to be_successful
          expect(assigns[:past_enrollments]).to be_empty
          expect(assigns[:current_enrollments]).to eq [enrollment1, enrollment2, enrollment3]
          expect(assigns[:future_enrollments]).to be_empty
        end
      end

      context "when determining enrollment status based on course and section dates" do
        let(:course) do
          course = Account.default.courses.create!(
            name: "Future Course",
            start_at: 1.month.from_now,
            conclude_at: 2.months.from_now,
            restrict_enrollments_to_course_dates: true
          )
          course.update!(workflow_state: "available")
          course
        end
        let(:section) do
          course.course_sections.create!(
            name: "Past Section",
            start_at: 30.days.ago,
            end_at: 1.day.from_now,
            restrict_enrollments_to_section_dates: true
          )
        end
        let(:student) { user_with_pseudonym(active_user: true) }
        let(:teacher) { user_with_pseudonym(active_user: true) }

        before do
          course.enroll_student(student, section:).accept!
          course.enroll_teacher(teacher, section:).accept!
        end

        it "shows the course as current for the student when section restrictions are enabled" do
          section.update!(restrict_enrollments_to_section_dates: true)
          user_session(student)
          get_index
          expect(assigns(:current_enrollments).map(&:course_id)).to include(course.id)
          expect(assigns(:future_enrollments).map(&:course_id)).not_to include(course.id)
        end

        it "shows the course as future for the student when section restrictions are disabled" do
          section.update!(restrict_enrollments_to_section_dates: false)
          user_session(student)
          get_index

          expect(assigns(:future_enrollments).map(&:course_id)).to include(course.id)
          expect(assigns(:current_enrollments).map(&:course_id)).not_to include(course.id)
        end

        it "always shows the course as current for the teacher regardless of section restrictions" do
          section.update!(restrict_enrollments_to_section_dates: true)
          user_session(teacher)
          get_index

          expect(assigns(:current_enrollments).map(&:course_id)).to include(course.id)
          expect(assigns(:future_enrollments).map(&:course_id)).not_to include(course.id)

          section.update!(restrict_enrollments_to_section_dates: false)
          get_index

          expect(assigns(:current_enrollments).map(&:course_id)).to include(course.id)
          expect(assigns(:future_enrollments).map(&:course_id)).not_to include(course.id)
        end
      end

      describe "sorting" do
        it_behaves_like "sorting" do
          let(:type) { "current" }
          let(:sort_column) { "cc_sort" }
          let(:order_column) { "cc_order" }
        end
      end
    end

    describe "past_enrollments" do
      it "includes 'completed' courses" do
        enrollment1 = course_with_student active_all: true
        expect(enrollment1).to be_active
        enrollment1.course.complete!

        user_session(@student)
        get_index
        expect(response).to be_successful
        expect(assigns[:past_enrollments]).to eql([enrollment1])
        expect(assigns[:current_enrollments]).to eql([])
        expect(assigns[:future_enrollments]).to eql([])
      end

      it "includes 'rejected' and 'completed' enrollments" do
        active_enrollment = course_with_student name: "active", active_course: true
        active_enrollment.accept!
        rejected_enrollment = course_with_student user: @student, course_name: "rejected", active_course: true
        rejected_enrollment.update_attribute(:workflow_state, "rejected")
        completed_enrollment = course_with_student user: @student, course_name: "completed", active_course: true
        completed_enrollment.update_attribute(:workflow_state, "completed")

        user_session(@student)
        get_index
        expect(response).to be_successful
        expect(assigns[:past_enrollments]).to eq [completed_enrollment, rejected_enrollment]
        expect(assigns[:current_enrollments]).to eq [active_enrollment]
        expect(assigns[:future_enrollments]).to be_empty
      end

      it "prioritizes completed enrollments over inactive ones" do
        course_with_student(active_all: true)
        old_enroll = @student.enrollments.first

        section2 = @course.course_sections.create!
        inactive_enroll = @course.enroll_student(@student, section: section2, allow_multiple_enrollments: true)
        inactive_enroll.deactivate

        @course.update(start_at: 2.days.ago, conclude_at: 1.day.ago, restrict_enrollments_to_course_dates: true)

        user_session(@student)

        get_index
        expect(response).to be_successful
        expect(assigns[:past_enrollments]).to eq [old_enroll]
      end

      it "includes 'active' enrollments whose term is past" do
        @student = user_factory

        # by course date, unrestricted
        course1 = Account.default.courses.create! start_at: 2.months.ago,
                                                  conclude_at: 1.month.ago, # oh hey this already "ended" (not really because it's unrestricted) but whatever
                                                  restrict_enrollments_to_course_dates: false,
                                                  name: "One"
        course1.offer!
        enrollment1 = course_with_student course: course1, user: @student, active_all: true

        # by course date, restricted
        course2 = Account.default.courses.create! start_at: 2.months.ago,
                                                  conclude_at: 1.month.ago,
                                                  restrict_enrollments_to_course_dates: true,
                                                  name: "Two"
        course2.offer!
        enrollment2 = course_with_student course: course2, user: @student, active_all: true

        # by enrollment term
        enrollment3 = course_with_student user: @student, course_name: "Three", active_all: true
        past_term = Account.default.enrollment_terms.create! name: "past term", start_at: 1.month.ago, end_at: 1.day.ago
        enrollment3.course.enrollment_term = past_term
        enrollment3.course.save!

        # by course date, unrestricted but the course dates aren't over yet
        course4 = Account.default.courses.create! start_at: 2.months.ago,
                                                  conclude_at: 1.month.from_now,
                                                  restrict_enrollments_to_course_dates: false,
                                                  name: "Fore"
        course4.offer!
        enrollment4 = course_with_student course: course4, user: @student, active_all: true

        # by course date, unrestricted past view
        course5 = Account.default.courses.create! start_at: 2.months.ago,
                                                  conclude_at: 1.month.ago,
                                                  restrict_enrollments_to_course_dates: false,
                                                  name: "Phive",
                                                  restrict_student_past_view: false
        course5.offer!
        enrollment5 = course_with_student course: course5, user: @student, active_all: true

        # by course date, restricted past view & enrollment dates
        course6 = Account.default.courses.create! start_at: 2.months.ago,
                                                  conclude_at: 1.month.ago,
                                                  restrict_enrollments_to_course_dates: true,
                                                  name: "Styx",
                                                  restrict_student_past_view: true
        course6.offer!
        course_with_student course: course6, user: @student, active_all: true

        # past course date, restricted past view & enrollment dates not concluded
        course7 = Account.default.courses.create! start_at: 2.months.ago,
                                                  conclude_at: 1.month.ago,
                                                  restrict_enrollments_to_course_dates: false,
                                                  name: "Ptheven",
                                                  restrict_student_past_view: true
        course7.offer!
        enrollment7 = course_with_student course: course7, user: @student, active_all: true

        user_session(@student)
        get_index
        expect(response).to be_successful
        expect(assigns[:past_enrollments]).to match_array([enrollment7, enrollment5, enrollment3, enrollment2, enrollment1])
        expect(assigns[:current_enrollments]).to eq [enrollment4]
        expect(assigns[:future_enrollments]).to be_empty
      end

      it "does other terrible date logic based on sections" do
        @student = user_factory

        # section date in past
        course1 = Account.default.courses.create! start_at: 2.months.ago, conclude_at: 1.month.from_now
        course1.default_section.update(end_at: 1.month.ago)
        course1.offer!
        enrollment1 = course_with_student course: course1, user: @student, active_all: true

        # by section date, in future
        course2 = Account.default.courses.create! start_at: 2.months.ago, conclude_at: 1.month.ago
        course2.default_section.update(end_at: 1.month.from_now)
        course2.offer!
        enrollment2 = course_with_student course: course2, user: @student, active_all: true

        user_session(@student)
        get_index
        expect(response).to be_successful
        expect(assigns[:past_enrollments]).to eq [enrollment1]
        expect(assigns[:current_enrollments]).to eq [enrollment2]
        expect(assigns[:future_enrollments]).to be_empty
      end

      it "does even more terrible date logic based on sections" do
        @student = user_factory

        # both section dates in past
        course1 = Account.default.courses.create! start_at: 2.months.ago, conclude_at: 1.month.from_now
        course1.default_section.update(end_at: 1.month.ago)
        section2 = course1.course_sections.create!(end_at: 1.week.ago)
        course1.offer!
        course_with_student course: course1, user: @student, active_all: true
        course_with_student course: course1, section: section2, user: @student, active_all: true, allow_multiple_enrollments: true

        user_session(@student)
        get_index
        expect(response).to be_successful
        expect(assigns[:past_enrollments].count).to eq 1
        expect(assigns[:past_enrollments].first.course).to eq course1
        expect(assigns[:current_enrollments]).to be_empty
        expect(assigns[:future_enrollments]).to be_empty
      end

      it "does not include hard-inactive enrollments even in the future" do
        course1 = Account.default.courses.create!(start_at: 1.month.from_now, restrict_enrollments_to_course_dates: true)
        course1.offer!
        enrollment = course_with_student course: course1, user: @student, active_all: true
        enrollment.deactivate

        user_session(@student)
        get_index
        expect(response).to be_successful
        expect(assigns[:future_enrollments]).to be_empty
      end

      it "does not include 'invited' enrollments whose term is past" do
        @student = user_factory

        # by enrollment term
        enrollment = course_with_student user: @student, course_name: "Three", active_course: true
        past_term = Account.default.enrollment_terms.create! name: "past term", start_at: 1.month.ago, end_at: 1.day.ago
        enrollment.course.enrollment_term = past_term
        enrollment.course.save!
        enrollment.reload

        expect(enrollment.workflow_state).to eq "invited"
        expect(enrollment).not_to be_invited # state_based_on_date

        user_session(@student)
        get_index
        expect(response).to be_successful
        expect(assigns[:past_enrollments]).to be_empty
        expect(assigns[:future_enrollments]).to be_empty
      end

      it "does not include the course if the caller is a student and the course restricts students viewing courses after the end date" do
        course1 = Account.default.courses.create!(restrict_student_past_view: true)
        course1.offer!

        enrollment = course_with_student course: course1
        enrollment.accept!

        teacher = user_with_pseudonym(active_all: true)
        teacher_enrollment = course_with_teacher course: course1, user: teacher
        teacher_enrollment.accept!

        course1.start_at = 2.months.ago
        course1.conclude_at = 1.month.ago
        course1.save!

        course1.enrollment_term.update_attribute(:end_at, 1.month.ago)

        get_index(user: @student)
        expect(response).to be_successful
        expect(assigns[:past_enrollments]).to be_empty
        expect(assigns[:current_enrollments]).to be_empty
        expect(assigns[:future_enrollments]).to be_empty

        get_index(user: teacher)
        expect(response).to be_successful
        expect(assigns[:past_enrollments]).to eq [teacher_enrollment]
        expect(assigns[:current_enrollments]).to be_empty
        expect(assigns[:future_enrollments]).to be_empty
      end

      it "includes the student's course when the course restricts students viewing courses after the end date if they're not actually soft-concluded" do
        course1 = Account.default.courses.create!(restrict_student_past_view: true)
        course1.offer!

        enrollment = course_with_student course: course1
        enrollment.accept!

        course1.start_at = 2.months.ago
        course1.conclude_at = 1.month.ago
        course1.save!

        course1.enrollment_term.update_attribute(:end_at, 1.month.from_now)

        user_session(@student)
        get_index
        expect(response).to be_successful
        expect(assigns[:past_enrollments]).to eq [enrollment]
        expect(assigns[:current_enrollments]).to be_empty
        expect(assigns[:future_enrollments]).to be_empty
      end

      describe "unpublished_courses" do
        it "lists unpublished courses after published" do
          @student = user_factory

          # past unpublished course
          course1 = Account.default.courses.create! start_at: 2.months.ago, conclude_at: 1.month.ago, name: "A"
          course1.offer!
          enrollment1 = course_with_student course: course1, user: @student
          enrollment1.accept!
          course1.update! workflow_state: "created"

          # past published course
          course2 = Account.default.courses.create! start_at: 2.months.ago, conclude_at: 1.month.ago, name: "Z"
          course2.offer!
          course_with_student course: course2, user: @student, active_all: true

          user_session(@student)
          get_index
          expect(assigns[:past_enrollments].map(&:course_id)).to eq [course2.id, course1.id] # Z, then A
        end
      end

      describe "sorting" do
        it_behaves_like "sorting" do
          let(:type) { "past" }
          let(:sort_column) { "pc_sort" }
          let(:order_column) { "pc_order" }
        end
      end
    end

    describe "future_enrollments" do
      it "includes courses with a start date in the future, regardless of published state" do
        # published course
        course1 = Account.default.courses.create! start_at: 1.month.from_now, restrict_enrollments_to_course_dates: true, name: "A"
        course1.offer!
        course_with_student course: course1

        # unpublished course
        course2 = Account.default.courses.create! start_at: 1.month.from_now, restrict_enrollments_to_course_dates: true, name: "B"
        expect(course2).to be_unpublished
        course_with_student user: @student, course: course2

        user_session(@student)
        get_index
        expect(response).to be_successful
        expect(assigns[:past_enrollments]).to be_empty
        expect(assigns[:current_enrollments]).to be_empty
        expect(assigns[:future_enrollments].map(&:course_id)).to eq [course1.id, course2.id]
      end

      it "includes courses with accepted enrollments and future start dates" do
        course1 = Account.default.courses.create! start_at: 1.month.from_now, restrict_enrollments_to_course_dates: true, name: "A"
        course1.offer!
        student_in_course course: course1, active_all: true
        user_session(@student)
        get_index
        expect(assigns[:future_enrollments].map(&:course_id)).to eq [course1.id]
      end

      it "is not empty if the caller is a student and the root account restricts students viewing courses before the start date" do
        course1 = Account.default.courses.create! start_at: 1.month.from_now, restrict_enrollments_to_course_dates: true
        course1.offer!
        enrollment1 = course_with_student course: course1
        enrollment1.root_account.settings[:restrict_student_future_view] = true
        enrollment1.root_account.save!
        expect(course1.restrict_student_future_view?).to be_truthy # should inherit

        user_session(@student)
        get_index
        expect(response).to be_successful
        expect(assigns[:past_enrollments]).to be_empty
        expect(assigns[:current_enrollments]).to be_empty
        expect(assigns[:future_enrollments]).to eq [enrollment1]

        teacher = user_with_pseudonym(active_all: true)
        teacher_enrollment = course_with_teacher course: course1, user: teacher
        user_session(teacher)
        get_index
        expect(response).to be_successful
        expect(assigns[:past_enrollments]).to be_empty
        expect(assigns[:current_enrollments]).to be_empty
        expect(assigns[:future_enrollments]).to eq [teacher_enrollment]
      end

      it "does not include published course enrollments if account disallows future view and listing" do
        Account.default.tap do |a|
          a.settings.merge!(restrict_student_future_view: true, restrict_student_future_listing: true)
          a.save!
        end

        course1 = Account.default.courses.create! start_at: 1.month.from_now, restrict_enrollments_to_course_dates: true, workflow_state: "available"
        enrollment1 = course_with_student course: course1
        expect(enrollment1.workflow_state).to eq "invited"
        expect(enrollment1.restrict_future_listing?).to be_truthy

        user_session(@student)
        get_index
        expect(response).to be_successful
        expect(assigns[:future_enrollments]).to eq []
      end

      it "does not include unpublished course enrollments if account disallows future listing" do
        # even if it _would_ be accessible if it were published
        Account.default.tap do |a|
          a.settings.merge!(restrict_student_future_view: true, restrict_student_future_listing: true)
          a.save!
        end

        course1 = Account.default.courses.create! start_at: 1.month.from_now, restrict_enrollments_to_course_dates: true
        course1.restrict_student_future_view = false
        course1.save!
        enrollment1 = course_with_student course: course1
        expect(enrollment1.workflow_state).to eq "creation_pending"
        expect(enrollment1.restrict_future_listing?).to be_truthy

        user_session(@student)
        get_index
        expect(response).to be_successful
        expect(assigns[:future_enrollments]).to eq []

        course1.offer!
        get_index
        expect(response).to be_successful
        expect(assigns[:future_enrollments]).to eq [enrollment1] # show it because it's accessible now
      end

      describe "unpublished_courses" do
        it "lists unpublished courses after published" do
          # unpublished course
          course1 = Account.default.courses.create! start_at: 1.month.from_now, restrict_enrollments_to_course_dates: true, name: "A"
          expect(course1).to be_unpublished
          course_with_student user: @student, course: course1

          # published course
          course2 = Account.default.courses.create! start_at: 1.month.from_now, restrict_enrollments_to_course_dates: true, name: "Z"
          course2.offer!
          course_with_student user: @student, course: course2

          user_session(@student)
          get_index
          expect(assigns[:future_enrollments].map(&:course_id)).to eq [course2.id, course1.id] # Z, then A
        end
      end

      describe "sorting" do
        it_behaves_like "sorting" do
          let(:type) { "future" }
          let(:sort_column) { "fc_sort" }
          let(:order_column) { "fc_order" }
        end
      end
    end
  end

  describe "GET 'statistics'" do
    it "does not break using new student_ids method from course" do
      course_with_teacher_logged_in(active_all: true)
      get "statistics", params: { course_id: @course.id }, format: "json"
      expect(response).to be_successful
    end
  end

  describe "GET 'settings'" do
    before :once do
      course_with_teacher(active_all: true)
      student_in_course(active_all: true)
    end

    it "does not set settings permissions for roles not granted rights" do
      user_session(@student)
      get "settings", params: { course_id: @course.id }
      expect(controller.js_env[:PERMISSIONS]).to be_nil
    end

    it "only sets course color js_env vars for elementary courses" do
      @course.account.enable_as_k5_account!
      @course.course_color = "#BAD"
      @course.save!

      user_session(@teacher)
      get "settings", params: { course_id: @course.id }
      expect(controller.js_env[:COURSE_COLOR]).to eq "#BAD"
      expect(controller.js_env[:COURSE_COLORS_ENABLED]).to be true
    end

    it "does not set course color js_env vars for non-elementary courses" do
      @course.course_color = "#BAD"
      @course.save!

      user_session(@teacher)
      get "settings", params: { course_id: @course.id }
      expect(controller.js_env[:COURSE_COLOR]).to be_falsy
      expect(controller.js_env[:COURSE_COLORS_ENABLED]).to be false
    end

    describe "PERMISSIONS[:manage_course_details] in js_env" do
      context "when course_navigation_and_feature_options_permissions is disabled" do
        it "is true when teacher has manage_course_content_edit" do
          user_session(@teacher)
          get "settings", params: { course_id: @course.id }
          expect(controller.js_env[:PERMISSIONS][:manage_course_details]).to be(true)
        end

        it "is false when manage_course_content_edit is revoked" do
          @course.root_account.role_overrides.create!(permission: :manage_course_content_edit, role: teacher_role, enabled: false)
          user_session(@teacher)
          get "settings", params: { course_id: @course.id }
          expect(controller.js_env[:PERMISSIONS][:manage_course_details]).to be(false)
        end
      end

      context "when course_navigation_and_feature_options_permissions is enabled" do
        before do
          @course.root_account.enable_feature!(:course_navigation_and_feature_options_permissions)
        end

        it "is true when teacher has manage_course_details even when manage_course_content_edit is revoked" do
          @course.root_account.role_overrides.create!(permission: :manage_course_content_edit, role: teacher_role, enabled: false)
          user_session(@teacher)
          get "settings", params: { course_id: @course.id }
          expect(controller.js_env[:PERMISSIONS][:manage_course_details]).to be(true)
        end

        it "is false when manage_course_details is revoked" do
          @course.root_account.role_overrides.create!(permission: :manage_course_details, role: teacher_role, enabled: false)
          user_session(@teacher)
          get "settings", params: { course_id: @course.id }
          expect(controller.js_env[:PERMISSIONS][:manage_course_details]).to be(false)
        end
      end
    end

    it "requires authorization" do
      get "settings", params: { course_id: @course.id }
      assert_unauthorized
    end

    it "shoulds not allow students" do
      user_session(@student)
      get "settings", params: { course_id: @course.id }
      assert_unauthorized
    end

    it "renders properly" do
      user_session(@teacher)
      get "settings", params: { course_id: @course.id }
      expect(response).to be_successful
      expect(response).to render_template("settings")
    end

    it "gives a helpful error message for students that can't access yet" do
      user_session(@student)
      @course.workflow_state = "claimed"
      @course.save!
      get "settings", params: { course_id: @course.id }
      assert_status(401)
      expect(assigns[:unauthorized_reason]).to eq :unpublished
      expect(assigns[:unauthorized_message]).not_to be_nil

      @course.workflow_state = "available"
      @course.save!
      @enrollment.start_at = 2.days.from_now
      @enrollment.end_at = 4.days.from_now
      @enrollment.save!
      get "settings", params: { course_id: @course.id }
      assert_status(401)
      expect(assigns[:unauthorized_reason]).to eq :unpublished
      expect(assigns[:unauthorized_message]).not_to be_nil
    end

    it "does not record recent activity for unauthorize actions" do
      user_session(@student)
      @course.workflow_state = "available"
      @course.restrict_student_future_view = true
      @course.save!
      @enrollment.start_at = 2.days.from_now
      @enrollment.end_at = 4.days.from_now
      @enrollment.last_activity_at = nil
      @enrollment.save!
      get "settings", params: { course_id: @course.id }
      assert_status(401)
      expect(assigns[:unauthorized_reason]).to eq(:unpublished)
      expect(@enrollment.reload.last_activity_at).to be_nil
    end

    it "sets COURSE_DEFAULT_GRADING_SCHEME_ID when grading_scheme_updates feature is enabled" do
      Account.site_admin.enable_feature!(:grading_scheme_updates)
      grading_standard_data = [["A", 0.9], ["B", 0.8], ["C", 0.7], ["D", 0.6], ["F", 0.0]]
      grading_standard = GradingStandard.create!(
        context: @course.account,
        workflow_state: "active",
        data: grading_standard_data,
        title: "Test Grading Standard"
      )
      @course.update!(grading_standard_id: grading_standard.id)

      user_session(@teacher)
      get "settings", params: { course_id: @course.id }
      expect(controller.js_env[:COURSE_DEFAULT_GRADING_SCHEME_ID]).to eq grading_standard.id
    end

    it "sets COURSE_DEFAULT_GRADING_SCHEME_ID from account default when course has no grading standard" do
      Account.site_admin.enable_feature!(:grading_scheme_updates)
      grading_standard_data = [["A", 0.9], ["B", 0.8], ["C", 0.7], ["D", 0.6], ["F", 0.0]]
      account_grading_standard = GradingStandard.create!(
        context: @course.account,
        workflow_state: "active",
        data: grading_standard_data,
        title: "Account Default Grading Standard"
      )
      @course.account.update!(grading_standard_id: account_grading_standard.id)

      # Explicitly verify course has no grading_standard_id
      expect(@course.grading_standard_id).to be_nil

      user_session(@teacher)
      get "settings", params: { course_id: @course.id }
      expect(controller.js_env[:COURSE_DEFAULT_GRADING_SCHEME_ID]).to eq account_grading_standard.id
    end

    it "does not set COURSE_DEFAULT_GRADING_SCHEME_ID when grading_scheme_updates feature is disabled" do
      grading_standard_data = [["A", 0.9], ["B", 0.8], ["C", 0.7], ["D", 0.6], ["F", 0.0]]
      grading_standard = GradingStandard.create!(
        context: @course.account,
        workflow_state: "active",
        data: grading_standard_data,
        title: "Test Grading Standard"
      )
      @course.update!(grading_standard_id: grading_standard.id)

      user_session(@teacher)
      get "settings", params: { course_id: @course.id }
      expect(controller.js_env[:COURSE_DEFAULT_GRADING_SCHEME_ID]).to be_nil
    end
  end

  describe "GET 'enrollment_invitation'" do
    it "rejects invitation for logged-in user" do
      course_with_student_logged_in(active_course: true)
      post "enrollment_invitation", params: { course_id: @course.id, reject: "1", invitation: @enrollment.uuid }
      expect(response).to be_redirect
      expect(response).to redirect_to(dashboard_url)
      expect(assigns[:pending_enrollment]).to eql(@enrollment)
      expect(assigns[:pending_enrollment]).to be_rejected
    end

    it "rejects invitation for not-logged-in user" do
      course_with_student(active_course: true, active_user: true)
      post "enrollment_invitation", params: { course_id: @course.id, reject: "1", invitation: @enrollment.uuid }
      expect(response).to be_redirect
      expect(response).to redirect_to(root_url)
      expect(assigns[:pending_enrollment]).to eql(@enrollment)
      expect(assigns[:pending_enrollment]).to be_rejected
    end

    it "rejects temporary invitation" do
      user_with_pseudonym(active_all: 1)
      user_session(@user, @pseudonym)
      user = User.create! { |u| u.workflow_state = "creation_pending" }
      user.communication_channels.create!(path: @cc.path)
      course_factory(active_all: true)
      @enrollment = @course.enroll_student(user)
      post "enrollment_invitation", params: { course_id: @course.id, reject: "1", invitation: @enrollment.uuid }
      expect(response).to be_redirect
      expect(response).to redirect_to(root_url)
      expect(assigns[:pending_enrollment]).to eql(@enrollment)
      expect(assigns[:pending_enrollment]).to be_rejected
    end

    it "does not reject invitation for bad parameters" do
      course_with_student(active_course: true, active_user: true)
      post "enrollment_invitation", params: { course_id: @course.id, reject: "1", invitation: "#{@enrollment.uuid}https://canvas.instructure.com/courses/#{@course.id}?invitation=#{@enrollment.uuid}" }
      expect(response).to be_redirect
      expect(response).to redirect_to(course_url(@course.id))
      expect(assigns[:pending_enrollment]).to be_nil
    end

    it "accepts invitation for logged-in user" do
      course_with_student_logged_in(active_course: true, active_user: true)
      post "enrollment_invitation", params: { course_id: @course.id, accept: "1", invitation: @enrollment.uuid }
      expect(response).to be_redirect
      expect(response).to redirect_to(course_url(@course.id))
      expect(assigns[:context_enrollment]).to eql(@enrollment)
      expect(assigns[:context_enrollment]).to be_active
    end

    it "asks user to login for registered not-logged-in user" do
      user_with_pseudonym(active_course: true, active_user: true)
      course_factory(active_all: true)
      @enrollment = @course.enroll_user(@user)
      post "enrollment_invitation", params: { course_id: @course.id, accept: "1", invitation: @enrollment.uuid }
      expect(response).to be_redirect
      expect(response).to redirect_to(login_url)
    end

    it "defers to registration_confirmation for pre-registered not-logged-in user" do
      user_with_pseudonym
      course_factory(active_course: true, active_user: true)
      @enrollment = @course.enroll_user(@user)
      post "enrollment_invitation", params: { course_id: @course.id, accept: "1", invitation: @enrollment.uuid }
      expect(response).to be_redirect
      expect(response).to redirect_to(registration_confirmation_url(@pseudonym.communication_channel.confirmation_code, enrollment: @enrollment.uuid))
    end

    it "defers to registration_confirmation if logged-in user does not match enrollment user" do
      user_with_pseudonym
      @u2 = @user
      course_with_student_logged_in(active_course: true, active_user: true)
      @e2 = @course.enroll_user(@u2)
      post "enrollment_invitation", params: { course_id: @course.id, accept: "1", invitation: @e2.uuid }
      expect(response).to redirect_to(registration_confirmation_url(nonce: @pseudonym.communication_channel.confirmation_code, enrollment: @e2.uuid))
    end

    it "asks user to login if logged-in user does not match enrollment user, and enrollment user doesn't have an e-mail" do
      user_factory
      @user.register!
      @u2 = @user
      course_with_student_logged_in(active_course: true, active_user: true)
      @e2 = @course.enroll_user(@u2)
      post "enrollment_invitation", params: { course_id: @course.id, accept: "1", invitation: @e2.uuid }
      expect(response).to redirect_to(login_url(force_login: 1))
    end

    it "accepts an enrollment for a restricted by dates course" do
      course_with_student_logged_in(active_all: true)

      @course.update(restrict_enrollments_to_course_dates: true,
                     start_at: 2.weeks.from_now)
      @enrollment.update(workflow_state: "invited", last_activity_at: nil)

      post "enrollment_invitation", params: { course_id: @course.id,
                                              accept: "1",
                                              invitation: @enrollment.uuid }

      expect(response).to redirect_to(course_url(@course))
      @enrollment.reload
      expect(@enrollment.workflow_state).to eq("active")
      expect(@enrollment.last_activity_at).to be_nil
    end
  end

  describe "GET 'show'" do
    before :once do
      course_with_teacher(active_all: true)
      student_in_course(active_all: true)
    end

    it "requires authorization" do
      get "show", params: { id: @course.id }
      assert_unauthorized
    end

    it "does not find deleted courses" do
      user_session(@teacher)
      @course.destroy
      assert_page_not_found do
        get "show", params: { id: @course.id }
      end
    end

    it "assigns variables" do
      user_session(@student)
      get "show", params: { id: @course.id }
      expect(response).to be_successful
      expect(assigns[:context]).to eql(@course)
      expect(assigns[:modules].to_a).to eql([])
    end

    it "gives a helpful error message for students that can't access yet" do
      user_session(@student)
      @course.workflow_state = "claimed"
      @course.restrict_student_future_view = true
      @course.save!
      get "show", params: { id: @course.id }
      assert_status(401)
      expect(assigns[:unauthorized_reason]).to eq :unpublished
      expect(assigns[:unauthorized_message]).not_to be_nil

      @course.workflow_state = "available"
      @course.save!
      @enrollment.start_at = 2.days.from_now
      @enrollment.end_at = 4.days.from_now
      @enrollment.save!
      controller.instance_variable_set(:@js_env, nil)
      get "show", params: { id: @course.id }
      assert_status(401)
      expect(assigns[:unauthorized_reason]).to eq :unpublished
      expect(assigns[:unauthorized_message]).not_to be_nil
    end

    it "renders a flash with the appropriate param" do
      user_session(@teacher)
      get "show", params: { id: @course.id, for_reload: 1 }
      expect(flash[:notice]).to match(/Course was successfully updated./)
    end

    it "allows student view student to view unpublished courses" do
      @course.update_attribute :workflow_state, "claimed"
      user_session(@teacher)
      @fake_student = @course.student_view_student
      session[:become_user_id] = @fake_student.id

      get "show", params: { id: @course.id }
      expect(response).to be_successful
    end

    it "does not allow student view students to view other courses" do
      course_with_teacher_logged_in(active_user: true)
      @c1 = @course

      course_factory(active_course: true)
      @c2 = @course

      @fake1 = @c1.student_view_student
      session[:become_user_id] = @fake1.id

      get "show", params: { id: @c2.id }
      assert_unauthorized
    end

    def check_course_show(should_show)
      controller.instance_variable_set(:@context_all_permissions, nil)
      controller.instance_variable_set(:@js_env, nil)

      get "show", params: { id: @course.id }
      if should_show
        expect(response).to be_successful
        expect(assigns[:context]).to eql(@course)
      else
        assert_status(401)
      end
    end

    it "shows unauthorized/authorized to a student for a future course depending on restrict_student_future_view setting" do
      course_with_student_logged_in(active_course: 1)

      @course.start_at = 2.weeks.from_now
      @course.restrict_enrollments_to_course_dates = true
      @course.restrict_student_future_view = true
      @course.save!

      check_course_show(false)
      expect(assigns[:unauthorized_message]).not_to be_nil

      @course.restrict_student_future_view = false
      @course.save!

      check_course_show(true)
    end

    it "shows unauthorized/authorized to a student for a past course depending on restrict_student_past_view setting" do
      course_with_student_logged_in(active_course: 1)

      @course.start_at = 3.weeks.ago
      @course.conclude_at = 2.weeks.ago
      @course.restrict_enrollments_to_course_dates = true
      @course.restrict_student_past_view = true
      @course.save!

      check_course_show(false)

      # manually completed
      @course.conclude_at = 2.weeks.from_now
      @course.save!
      @student.enrollments.first.complete!

      check_course_show(false)

      @course.restrict_student_past_view = false
      @course.save!

      check_course_show(true)
    end

    context "when default_view is `syllabus`" do
      before do
        course_with_student_logged_in(active_course: 1)
        @course.default_view = "syllabus"
        @course.syllabus_body = "<p>This is your syllabus.</p>"
        @course.save!
      end

      it "assigns syllabus_body" do
        get :show, params: { id: @course.id }
        expect(assigns[:syllabus_body]).not_to be_nil
      end

      it "assigns groups" do
        get :show, params: { id: @course.id }
        expect(assigns[:groups]).not_to be_nil
      end
    end

    context "show feedback for the current course only on course front page" do
      before(:once) do
        course_with_teacher(active_all: true)
        @course1 = @course
        student_in_course(active_all: true, course: @course1)
        @me = @user

        course_with_teacher(active_all: true, user: @teacher)
        @course2 = @course
        student_in_course(active_all: true, course: @course2, user: @me)

        @a1 = @course1.assignments.new(title: "some assignment course 1")
        @a1.workflow_state = "published"
        @a1.save
        @s1 = @a1.submit_homework(@student)
        @c1 = @s1.add_comment(author: @teacher, comment: "some comment1")

        # this shouldn't show up in any course 1 list
        @a2 = @course2.assignments.new(title: "some assignment course 2")
        @a2.workflow_state = "published"
        @a2.save
        @s2 = @a2.submit_homework(@student)
        @c2 = @s2.add_comment(author: @teacher, comment: "some comment2")
      end

      context "as a teacher" do
        before do
          @course1.update!(default_view: "assignments")
          student_in_course(active_all: true, course: @course1)
          @assignment = @course1.assignments.create!(due_at: 1.day.from_now)
          user_session(@teacher)
        end

        it "shows unpublished upcoming assignments" do
          @assignment.unpublish
          get "show", params: { id: @course1.id }
          expect(assigns(:upcoming_assignments)).to include @assignment
        end

        it "does not show duplicate upcoming assignments" do
          create_adhoc_override_for_assignment(@assignment, @me, due_at: 2.days.from_now)
          get "show", params: { id: @course1.id }
          expect(assigns(:upcoming_assignments).count).to eq 1
        end

        it "includes assignments where at least one assigned student has the assignment upcoming" do
          create_adhoc_override_for_assignment(@assignment, @me, due_at: 1.day.ago)
          get "show", params: { id: @course1.id }
          expect(assigns(:upcoming_assignments)).to include @assignment
        end

        it "excludes assignments where no assigned students have the assignment upcoming" do
          @assignment.update!(only_visible_to_overrides: true)
          create_adhoc_override_for_assignment(@assignment, @me, due_at: 1.day.ago)
          get "show", params: { id: @course1.id }
          expect(assigns(:upcoming_assignments)).not_to include @assignment
        end

        it "sorts assignments by their earliest upcoming due date, ascending" do
          create_adhoc_override_for_assignment(@assignment, @me, due_at: 3.days.from_now)
          later_assignment = @course1.assignments.create!(due_at: 2.days.from_now)
          get "show", params: { id: @course1.id }
          expect(assigns(:upcoming_assignments)).to eq [@assignment, later_assignment]
        end

      end

      context "as a student" do
        before do
          user_session(@me)
        end

        it "works for module view" do
          @course1.default_view = "modules"
          @course1.save
          get "show", params: { id: @course1.id }
          expect(assigns(:recent_feedback).count).to eq 1
          expect(assigns(:recent_feedback).first.assignment_id).to eq @a1.id
        end

        it "works for assignments view" do
          @course1.default_view = "assignments"
          @course1.save!
          get "show", params: { id: @course1.id }
          expect(assigns(:recent_feedback).count).to eq 1
          expect(assigns(:recent_feedback).first.assignment_id).to eq @a1.id
        end

        it "disables management and set env urls on assignment homepage" do
          @course1.default_view = "assignments"
          @course1.save!
          get "show", params: { id: @course1.id }
          expect(controller.js_env[:URLS][:new_assignment_url]).not_to be_nil
          expect(controller.js_env[:PERMISSIONS][:manage]).to be_falsey
        end

        it "sets ping_url" do
          get "show", params: { id: @course1.id }
          expect(controller.js_env[:ping_url]).not_to be_nil
        end

        it "does not show unpublished assignments to students" do
          @course1.default_view = "assignments"
          @course1.save!
          @a1a = @course1.assignments.new(title: "some assignment course 1", due_at: 1.day.from_now)
          @a1a.save
          @a1a.unpublish
          get "show", params: { id: @course1.id }
          expect(assigns(:upcoming_assignments).map(&:id).include?(@a1a.id)).to be_falsey
        end

        it "works for wiki view" do
          @course1.default_view = "wiki"
          @course1.save
          get "show", params: { id: @course1.id }
          expect(assigns(:recent_feedback).count).to eq 1
          expect(assigns(:recent_feedback).first.assignment_id).to eq @a1.id
        end

        it "works for wiki view with draft state enabled" do
          @course1.wiki_pages.create!(title: "blah").set_as_front_page!
          @course1.reload
          @course1.default_view = "wiki"
          @course1.save!
          get "show", params: { id: @course1.id }
          expect(controller.js_env[:WIKI_RIGHTS].symbolize_keys).to eql({ read: true })
          expect(controller.js_env[:PAGE_RIGHTS].symbolize_keys).to eql({ read: true })
          expect(controller.js_env[:COURSE_TITLE]).to eql @course1.name
        end

        it "works for syllabus view" do
          @course1.default_view = "syllabus"
          @course1.save
          get "show", params: { id: @course1.id }
          expect(assigns(:recent_feedback).count).to eq 1
          expect(assigns(:recent_feedback).first.assignment_id).to eq @a1.id
        end

        it "works for feed view" do
          @course1.default_view = "feed"
          @course1.save
          get "show", params: { id: @course1.id }
          expect(assigns(:recent_feedback).count).to eq 1
          expect(assigns(:recent_feedback).first.assignment_id).to eq @a1.id
        end

        it "only shows recent feedback if user is student in specified course" do
          course_with_teacher(active_all: true, user: @student)
          @course3 = @course
          get "show", params: { id: @course3.id }
          expect(assigns(:show_recent_feedback)).to be_falsey
        end
      end
    end

    context "invitations" do
      before :once do
        Account.default.settings[:allow_invitation_previews] = true
        Account.default.save!
        course_with_teacher(active_course: true)
        @teacher_enrollment = @enrollment
        student_in_course(course: @course)
      end

      it "allows an invited user to see the course" do
        expect(@enrollment).to be_invited
        get "show", params: { id: @course.id, invitation: @enrollment.uuid }
        expect(response).to be_successful
        expect(assigns[:pending_enrollment]).to eq @enrollment
      end

      it "still shows unauthorized if unpublished, regardless of if previews are allowed" do
        # unpublished course with invited student in default account (allows previews)
        @course.workflow_state = "claimed"
        @course.save!

        get "show", params: { id: @course.id, invitation: @enrollment.uuid }
        assert_unauthorized
        expect(assigns[:unauthorized_message]).not_to be_nil

        # unpublished course with invited student in account that disallows previews
        @account = Account.create!
        course_with_student(account: @account)
        @course.workflow_state = "claimed"
        @course.save!

        controller.instance_variable_set(:@js_env, nil)
        get "show", params: { id: @course.id, invitation: @enrollment.uuid }
        assert_unauthorized
        expect(assigns[:unauthorized_message]).not_to be_nil
      end

      it "does not show unauthorized for invited teachers when unpublished" do
        # unpublished course with invited teacher
        @course.workflow_state = "claimed"
        @course.save!

        get "show", params: { id: @course.id, invitation: @teacher_enrollment.uuid }
        expect(response).to be_successful
      end

      it "re-invites an enrollment that has previously been rejected" do
        expect(@enrollment).to be_invited
        @enrollment.reject!
        get "show", params: { id: @course.id, invitation: @enrollment.uuid }
        expect(response).to be_successful
        @enrollment.reload
        expect(@enrollment).to be_invited
      end

      it "auto-accepts if previews are not allowed" do
        # Currently, previews are only allowed for the default account
        @account = Account.create!
        course_with_student_logged_in(active_course: 1, account: @account)
        get "show", params: { id: @course.id, invitation: @enrollment.uuid }
        expect(response).to be_successful
        expect(response).to render_template("show")
        expect(assigns[:context_enrollment]).to eq @enrollment
        @enrollment.reload
        expect(@enrollment).to be_active
      end

      it "does not error when navigating to unpublished course after admin enrollment invitation" do
        account = Account.create!
        account.settings[:allow_invitation_previews] = false
        account.save!

        course_factory(account:)
        user_factory(active_all: true)
        enrollment = @course.enroll_teacher(@user, enrollment_state: "invited")
        user_session(@user)

        get "show", params: { id: @course.id }

        expect(response).to be_successful
        expect(response).to render_template("show")
        expect(assigns[:context_enrollment]).to eq enrollment
        expect(enrollment.reload).to be_active
      end

      it "ignores invitations that have been accepted (not logged in)" do
        @enrollment.accept!
        get "show", params: { id: @course.id, invitation: @enrollment.uuid }
        assert_unauthorized
      end

      it "ignores invitations that have been accepted (logged in)" do
        @enrollment.accept!
        user_session(@student)
        get "show", params: { id: @course.id, invitation: @enrollment.uuid }
        expect(response).to be_successful
        expect(assigns[:pending_enrollment]).to be_nil
      end

      it "uses the invitation enrollment, rather than the current enrollment" do
        @student.register!
        user_session(@student)
        @student1 = @student
        @enrollment1 = @enrollment
        student_in_course
        expect(@enrollment).to be_invited

        get "show", params: { id: @course.id, invitation: @enrollment.uuid }
        expect(response).to be_successful
        expect(assigns[:pending_enrollment]).to eq @enrollment
        expect(assigns[:current_user]).to eq @student1
        expect(session[:enrollment_uuid]).to eq @enrollment.uuid
        expect(session[:permissions_key]).not_to be_nil
        @enrollment.reload
        expect(@enrollment).to be_invited

        controller.instance_variable_set(:@js_env, nil)
        get "show", params: { id: @course.id } # invitation should be in the session now
        expect(response).to be_successful
        expect(assigns[:pending_enrollment]).to eq @enrollment
        expect(assigns[:current_user]).to eq @student1
        expect(session[:enrollment_uuid]).to eq @enrollment.uuid
        expect(session[:permissions_key]).not_to be_nil
        @enrollment.reload
        expect(@enrollment).to be_invited
      end

      it "does not use the session enrollment if it's for the wrong course" do
        @enrollment1 = @enrollment
        @course1 = @course
        course_factory(active_course: 1)
        student_in_course(user: @user)
        @enrollment2 = @enrollment
        @course2 = @course
        user_session(@user)

        get "show", params: { id: @course1.id }
        expect(response).to be_successful
        expect(assigns[:pending_enrollment]).to eq @enrollment1
        expect(session[:enrollment_uuid]).to eq @enrollment1.uuid
        expect(session[:permissions_key]).not_to be_nil
        permissions_key = session[:permissions_key]

        controller.instance_variable_set(:@pending_enrollment, nil)
        controller.instance_variable_set(:@js_env, nil)
        get "show", params: { id: @course2.id }
        expect(response).to be_successful
        expect(assigns[:pending_enrollment]).to eq @enrollment2
        expect(session[:enrollment_uuid]).to eq @enrollment2.uuid
        expect(session[:permissions_key]).not_to eq permissions_key
      end

      it "finds invitations for a pending user that match the logged in user" do
        @temporary = User.create! { |u| u.workflow_state = "creation_pending" }
        @temporary.communication_channels.create!(path: "user@example.com")
        @enrollment = @course.enroll_student(@temporary)
        @user = user_with_pseudonym(active_all: 1, username: "user@example.com")
        expect(@enrollment).to be_invited
        user_session(@user)

        get "show", params: { id: @course.id }
        expect(response).to be_successful
        expect(assigns[:pending_enrollment]).to eq @enrollment
      end

      it "doesn't sticky `workflow_state` when changing from `created` to `claimed`" do
        @course.update workflow_state: "created", stuck_sis_fields: []
        user_session(@teacher)
        get "show", params: { id: @course.id }
        expect(response).to be_successful
        @course.reload
        expect(@course.workflow_state).to eq "claimed"
        expect(@course.stuck_sis_fields).to be_empty
      end

      it "accepts all section invites on opening the course page" do
        Account.default.settings[:allow_invitation_previews] = false
        Account.default.save!

        second_section = @course.course_sections.create!
        course_with_student course: @course, section: second_section, user: @student, allow_multiple_enrollments: true
        user_session(@student)

        expect { get "show", params: { id: @course.id } }.to change { @student.enrollments.invited.count }.from(2).to(0)
      end
    end

    it "sets ENV.COURSE_ID for assignments view" do
      course_with_teacher_logged_in(active_all: true)
      @course.default_view = "assignments"
      @course.save!
      get "show", params: { id: @course.id }
      expect(assigns(:js_env)[:COURSE_ID]).to eq @course.id.to_s
    end

    it "sets SpeedGrader link flags for assignments view" do
      course_with_teacher_logged_in(active_all: true)
      @course.default_view = "assignments"
      @course.save!
      get "show", params: { id: @course.id }
      expect(assigns(:js_env)[:FLAGS].keys).to include :show_additional_speed_grader_link
    end

    it "redirects html to settings page when user can :read_as_admin, but not :read" do
      # an account user on the site admin will always have :read_as_admin
      # permission to any course, but will not have :read permission unless
      # they've been granted the :read_course_content role override, which
      # defaults to false for everyone except those with the AccountAdmin role
      role = custom_account_role("LimitedAccess", account: Account.site_admin)
      user_factory(active_all: true)
      Account.site_admin.account_users.create!(user: @user, role:)
      user_session(@user)

      get "show", params: { id: @course.id }
      expect(response).to be_redirect
      expect(response.location).to match(%r{/courses/#{@course.id}/settings})
    end

    it "does not redirect xhr to settings page when user can :read_as_admin, but not :read" do
      role = custom_account_role("LimitedAccess", account: Account.site_admin)
      user_factory(active_all: true)
      Account.site_admin.account_users.create!(user: @user, role:)
      user_session(@user)

      get "show", params: { id: @course.id }, xhr: true
      expect(response).to be_successful
    end

    describe "redirecting to crosslisted courses" do
      before do
        @course1 = @course
        @course2 = course_factory(active_all: true)
        @student1 = @student
      end

      context "as a student" do
        before do
          user_session(@student1)
        end

        it "redirects to the xlisted course when there's no enrollment in the requested course" do
          @course1.default_section.crosslist_to_course(@course2, run_jobs_immediately: true)
          get "show", params: { id: @course1.id }
          expect(response).to redirect_to(course_url(@course2))
        end

        it "does not redirect to the xlisted course when there's an enrollment in the requested course" do
          section2 = @course1.course_sections.create!(name: "section2")
          @course1.enroll_student(@student1, section: section2, enrollment_state: "active", allow_multiple_enrollments: true)
          @course1.default_section.crosslist_to_course(@course2, run_jobs_immediately: true)
          get "show", params: { id: @course1.id }
          expect(response).not_to be_redirect
        end
      end

    end

    context "page views enabled" do
      before do
        Setting.set("enable_page_views", "db")
        @old_thread_context = Thread.current[:context]
        Thread.current[:context] = { request_id: SecureRandom.uuid }
      end

      after do
        Thread.current[:context] = @old_thread_context
      end

      it "logs an AUA with membership_type" do
        user_session(@student)
        get "show", params: { id: @course.id }
        expect(response).to be_successful
        aua = AssetUserAccess.where(user_id: @student, context_type: "Course", context_id: @course).first
        expect(aua.asset_category).to eq "home"
        expect(aua.membership_type).to eq "StudentEnrollment"
      end

      it "logs an asset user access for api requests" do
        allow(@controller).to receive(:api_request?).and_return(true)
        user_session(@student)
        get "show", params: { id: @course.id }
        expect(response).to be_successful
        aua = AssetUserAccess.where(user_id: @student, context_type: "Course", context_id: @course).first
        expect(aua.asset_category).to eq "home"
        expect(aua.membership_type).to eq "StudentEnrollment"
      end
    end

    describe "when account is enabled as k5 account" do
      before :once do
        toggle_k5_setting(@course.account)
      end

      it "sets the course_home_view to 'k5_dashboard'" do
        user_session(@student)

        get "show", params: { id: @course.id }
        expect(assigns[:course_home_view]).to eq "k5_dashboard"
      end

      it "registers k5_course js and css bundles and sets K5_USER = true in js_env" do
        user_session(@student)

        get "show", params: { id: @course.id }
        expect(assigns[:js_bundles].flatten).to include :k5_course
        expect(assigns[:css_bundles].flatten).to include :k5_common
        expect(assigns[:css_bundles].flatten).to include :k5_course
        expect(assigns[:css_bundles].flatten).to include :k5_theme
        expect(assigns[:css_bundles].flatten).to include :k5_font
        expect(assigns[:js_env][:K5_USER]).to be_truthy
      end

      it "does not include k5_font css bundle if account's use_classic_font_in_k5? is true, even if use_classic_font? is false" do
        allow(controller).to receive(:use_classic_font?).and_return(false)
        @course.account.settings[:use_classic_font_in_k5] = { value: true }
        @course.account.save!
        user_session(@student)

        get "show", params: { id: @course.id }
        expect(assigns[:css_bundles].flatten).to include :k5_theme
        expect(assigns[:css_bundles].flatten).not_to include :k5_font
      end

      it "registers module-related js and css bundles and sets CONTEXT_MODULE_ASSIGNMENT_INFO_URL in js_env" do
        user_session(@student)

        get "show", params: { id: @course.id }
        expect(assigns[:js_bundles].flatten).to include :context_modules
        expect(assigns[:css_bundles].flatten).to include :content_next
        expect(assigns[:css_bundles].flatten).to include :context_modules2
        expect(assigns[:js_env][:CONTEXT_MODULE_ASSIGNMENT_INFO_URL]).to be_truthy
      end

      it "does not render the sidebar navigation or breadcrumbs" do
        user_session(@student)

        get "show", params: { id: @course.id }
        expect(assigns[:show_left_side]).to be_falsy
        expect(assigns[:_crumbs].length).to be 1
      end

      it "sets PERMISSIONS appropriately in js_env" do
        user_session(@teacher)

        get "show", params: { id: @course.id }
        expect(assigns[:js_env][:PERMISSIONS]).to eq({ manage: true,
                                                       manage_groups: true,
                                                       read_as_admin: true })
      end

      it "sets COURSE.color appropriately in js_env" do
        @course.course_color = "#BB8"
        @course.save!
        user_session(@student)

        get "show", params: { id: @course.id }
        expect(assigns[:js_env][:COURSE][:color]).to eq("#BB8")
      end

      it "uses the syllabus for the homeroom" do
        @course.homeroom_course = true
        @course.save!

        user_session(@teacher)

        get "show", params: { id: @course.id }
        expect(assigns[:course_home_view]).to eq "syllabus"
      end

      it "sets COURSE.has_syllabus_body to true when syllabus exists" do
        @course.syllabus_body = "Welcome"
        @course.save!
        user_session(@student)

        get "show", params: { id: @course.id }
        expect(assigns[:js_env][:COURSE][:has_syllabus_body]).to be_truthy
      end

      it "sets COURSE.has_syllabus_body to false when syllabus does not exist" do
        @course.syllabus_body = nil
        @course.save!
        user_session(@student)

        get "show", params: { id: @course.id }
        expect(assigns[:js_env][:COURSE][:has_syllabus_body]).to be_falsey
      end

      describe "embed mode" do
        it "sets ENV.TAB_CONTENT_ONLY appropriately" do
          user_session(@student)

          get "show", params: { id: @course.id, embed: true }
          expect(assigns[:js_env][:TAB_CONTENT_ONLY]).to be_truthy

          get "show", params: { id: @course.id }
          expect(assigns[:js_env][:TAB_CONTENT_ONLY]).to be_falsy
        end
      end

      it "includes args in ENV.TABS for nav_menu_link tabs" do
        # Important because args is used in K5Course.jsx for nav_menu_link_* tabs
        link = NavMenuLink.create!(context: @course, course_nav: true, url: "https://example.com", label: "My Link")
        user_session(@teacher)

        get "show", params: { id: @course.id }

        tabs = assigns[:js_env][:TABS]
        nav_tab = tabs.find { |t| t[:id] == NavMenuLinkTabs.numeric_id_to_tab_json_id(link.id) }
        expect(nav_tab).not_to be_nil
        expect(nav_tab[:args]).to eql(["https://example.com"])
        expect(nav_tab[:href]).to be(NavMenuLinkTabs::TAB_HREF_VALUE)
      end

      describe "update" do
        before :once do
          @subject = @course
          @homeroom = course_factory
          @homeroom.homeroom_course = true
          @homeroom.save!
        end

        it "syncs enrollments if setting is set" do
          progress = instance_double(Progress).as_null_object
          allow(Progress).to receive(:new).and_return(progress)
          expect(progress).to receive(:process_job)

          user_session(@teacher)

          get "update", params: {
            id: @subject.id,
            course: {
              homeroom_course_id: @homeroom.id,
              sync_enrollments_from_homeroom: "1"
            }
          }
        end

      end
    end

    context "COURSE.is_published" do
      before do
        user_session(@teacher)
      end

      it "is set to true if the course is published" do
        get "show", params: { id: @course.id }
        expect(controller.js_env[:COURSE][:is_published]).to be(true)
      end

      it "is set to false if the course is not published" do
        @course.workflow_state = "claimed"
        @course.save!
        get "show", params: { id: @course.id }
        expect(controller.js_env[:COURSE][:is_published]).to be(false)
      end
    end

    context "differentiation tag rollback" do
      before do
        @course.account.settings[:allow_assign_to_differentiation_tags] = { value: true }
        @course.account.save!

        @group_category = @course.group_categories.create!(name: "Test Category", non_collaborative: true)
        @group = @group_category.groups.create!(context: @course, name: "Test Group", non_collaborative: true)
        assignment = @course.assignments.create!(title: "Test Assignment")
        assignment.assignment_overrides.create!(set_type: "Group", set: @group)

        # Turn off differentiation tags for rollback
        @course.account.settings[:allow_assign_to_differentiation_tags] = { value: false }
        @course.account.save!
      end

      it "sets active running conversion job in ENV" do
        Progress.create!(context: @course, tag: DifferentiationTag::DELAYED_JOB_TAG)
        user_session(@teacher)
        get "show", params: { id: @course.id }

        expect(assigns[:js_env][:ACTIVE_TAG_CONVERSION_JOB]).to be_truthy
      end
    end

    context "intelligent_insights_modernisation feature flag" do
      let(:launch_url) { "https://example.com/canvas_course_criteria" }

      before do
        allow(Services::CanvasCourseCriteria).to receive(:launch_url).and_return(launch_url)
        user_session(@teacher)
      end

      context "when feature is enabled" do
        before do
          @course.account.enable_feature!(:intelligent_insights_modernisation)
        end

        it "sets canvas_course_criteria launch_url in remote_env" do
          get "show", params: { id: @course.id }
          expect(controller.remote_env[:canvas_course_criteria]).to eq({ launch_url: })
        end

        it "sets CANVAS_COURSE_CRITERIA.COURSE_ID in js_env" do
          get "show", params: { id: @course.id }
          expect(assigns[:js_env][:CANVAS_COURSE_CRITERIA][:COURSE_ID]).to eq(@course.id)
        end

        it "sets CANVAS_COURSE_CRITERIA.ACCOUNT_ID in js_env" do
          get "show", params: { id: @course.id }
          expect(assigns[:js_env][:CANVAS_COURSE_CRITERIA][:ACCOUNT_ID]).to eq(@course.account.id.to_s)
        end
      end

      context "when feature is disabled" do
        it "does not set canvas_course_criteria in remote_env" do
          get "show", params: { id: @course.id }
          expect(controller.remote_env[:canvas_course_criteria]).to be_nil
        end

        it "does not set CANVAS_COURSE_CRITERIA in js_env" do
          get "show", params: { id: @course.id }
          expect(assigns[:js_env][:CANVAS_COURSE_CRITERIA]).to be_nil
        end
      end
    end

    context "accessibility_scan_enabled" do
      before do
        Account.default.enable_feature!(:a11y_checker_ga1)
      end

      it "is true for teachers" do
        user_session(@teacher)
        get "show", params: { id: @course.id }
        expect(assigns(:accessibility_scan_enabled)).to be true
      end

      it "is false for students" do
        user_session(@student)
        get "show", params: { id: @course.id }
        expect(assigns(:accessibility_scan_enabled)).to be false
      end
    end
  end

  describe "POST 'unenroll_user'" do
    before :once do
      course_with_teacher(active_all: true)
      @teacher_enrollment = @enrollment
      student_in_course(active_all: true)
    end

    it "requires authorization" do
      post "unenroll_user", params: { course_id: @course.id, id: @enrollment.id }
      assert_unauthorized
    end

    it "does not allow students to unenroll" do
      user_session(@student)
      post "unenroll_user", params: { course_id: @course.id, id: @enrollment.id }
      assert_unauthorized
    end

    it "unenrolls users" do
      user_session(@teacher)
      post "unenroll_user", params: { course_id: @course.id, id: @enrollment.id }
      @course.reload
      expect(response).to be_successful
      expect(@course.enrollments.map(&:user)).not_to include(@student)
    end

    it "does not allow teachers to unenroll themselves" do
      user_session(@teacher)
      post "unenroll_user", params: { course_id: @course.id, id: @teacher_enrollment.id }
      assert_unauthorized
    end

    it "allows admins to unenroll themselves" do
      user_session(@teacher)
      @course.account.account_users.create!(user: @teacher)
      post "unenroll_user", params: { course_id: @course.id, id: @teacher_enrollment.id }
      @course.reload
      expect(response).to be_successful
      expect(@course.enrollments.map(&:user)).not_to include(@teacher)
    end
  end

  describe "POST 'enroll_users'" do
    before :once do
      account = Account.default
      account.settings = { open_registration: true }
      account.save!
      course_with_teacher(active_all: true)
      student_in_course(active_all: true)
    end

    it "requires authorization" do
      post "enroll_users", params: { course_id: @course.id, user_list: "sam@yahoo.com" }
      assert_unauthorized
    end

    it "does not allow students to enroll people" do
      user_session(@student)
      post "enroll_users", params: { course_id: @course.id, user_list: "\"Sam\" <sam@yahoo.com>, \"Fred\" <fred@yahoo.com>" }
      assert_unauthorized
    end

    %i[enrollment_type role].each do |key|
      it "rejects an observer #{key} even with a valid student role ID" do
        user_session(@teacher)
        expect do
          post "enroll_users", params: { course_id: @course.id, user_list: "sam@example.org", key => "observer", role_id: student_role.id }
        end.not_to change(@course.enrollments, :count)
        expect(response).to have_http_status(:bad_request)
      end
    end

    it "enrolls people" do
      user_session(@teacher)
      post "enroll_users", params: { course_id: @course.id, user_list: "\"Sam\" <sam@yahoo.com>, \"Fred\" <fred@yahoo.com>" }
      expect(response).to be_successful
      @course.reload
      expect(@course.students.map(&:name)).to include("Sam")
      expect(@course.students.map(&:name)).to include("Fred")
    end

    it "does not enroll people in hard-concluded courses" do
      user_session(@teacher)
      @course.complete
      post "enroll_users", params: { course_id: @course.id, user_list: "\"Sam\" <sam@yahoo.com>, \"Fred\" <fred@yahoo.com>" }
      expect(response).not_to be_successful
      @course.reload
      expect(@course.students.map(&:name)).not_to include("Sam")
      expect(@course.students.map(&:name)).not_to include("Fred")
    end

    it "does not enroll people in soft-concluded courses" do
      user_session(@teacher)
      @course.start_at = 2.days.ago
      @course.conclude_at = 1.day.ago
      @course.restrict_enrollments_to_course_dates = true
      @course.save!
      post "enroll_users", params: { course_id: @course.id, user_list: "\"Sam\" <sam@yahoo.com>, \"Fred\" <fred@yahoo.com>" }
      expect(response).not_to be_successful
      @course.reload
      expect(@course.students.map(&:name)).not_to include("Sam")
      expect(@course.students.map(&:name)).not_to include("Fred")
    end

    it "records initial_enrollment_type on new users" do
      user_session(@teacher)
      post "enroll_users", params: { course_id: @course.id, user_list: "\"Sam\" <sam@yahoo.com>", enrollment_type: "StudentEnrollment" }
      expect(response).to be_successful
      @course.reload
      expect(@course.students.find_by!(name: "Sam").initial_enrollment_type).to eq "student"
    end

    it "enrolls using custom role id" do
      user_session(@teacher)
      role = custom_student_role("customrole", account: @course.account)
      post "enroll_users", params: { course_id: @course.id, user_list: "\"Sam\" <sam@yahoo.com>", role_id: role.id }
      expect(response).to be_successful
      @course.reload
      expect(@course.students.map(&:name)).to include("Sam")
      expect(@course.student_enrollments.find_by(role_id: role.id)).not_to be_nil
    end

    it "will use json for limit_privileges_to_course_section param" do
      user_session(@teacher)
      post "enroll_users", params: { course_id: @course.id,
                                     user_list: "\"Sam\" <sam@yahoo.com>",
                                     enrollment_type: "TeacherEnrollment",
                                     limit_privileges_to_course_section: true }
      expect(response).to be_successful
      run_jobs
      enrollment = @course.reload.teachers.find { |t| t.name == "Sam" }.enrollments.first
      expect(enrollment.limit_privileges_to_course_section).to be true
    end

    it "alsoes accept a list of user tokens (instead of ye old UserList)" do
      u1 = user_factory
      u2 = user_factory
      user_session(@teacher)
      post "enroll_users", params: { course_id: @course.id, user_tokens: [u1.token, u2.token] }
      expect(response).to be_successful
      @course.reload
      expect(@course.students).to include(u1)
      expect(@course.students).to include(u2)
    end
  end

  describe "POST create" do
    before do
      @account = Account.default
      role = custom_account_role "lamer", account: @account
      @account.role_overrides.create!(permission: "manage_courses_add", enabled: true, role:)
      @visperm = @account.role_overrides.create!(permission: "manage_course_visibility", enabled: true, role:)
      user_factory
      @account.account_users.create!(user: @user, role:)
      user_session @user
    end

    it "logs create course event" do
      course = @account.courses.build({ name: "Course Name" })
      changes = course.changes
      changes.delete("settings")

      expect(Auditors::Course).to receive(:record_created)
        .with(anything, anything, changes, anything)

      post "create", params: { account_id: @account.id, course: { name: course.name } }
    end

    it "ignores attempts to create a public contest" do
      post "create",
           params: {
             account_id: @account.id,
             course: {
               name: "new course",
               is_public: true,
               public_syllabus: true,
               is_public_to_auth_users: true,
               public_syllabus_to_auth: true
             }
           },
           format: :json

      json = response.parsed_body
      expect(json["is_public"]).to be_falsey
      expect(json["public_syllabus"]).to be_falsey
      expect(json["is_public_to_auth_users"]).to be_falsey
      expect(json["public_syllabus_to_auth"]).to be_falsey
    end

    describe "post policy" do
      it "sets to true" do
        post "create",
             params: {
               account_id: @account.id,
               course: {
                 name: "new course with post policy set to true",
                 post_manually: true
               }
             },
             format: :json

        json = response.parsed_body
        expect(Course.find(json["id"]).post_manually?).to be true
      end

      it "sets to false" do
        post "create",
             params: {
               account_id: @account.id,
               course: {
                 name: "new course with post policy set to false",
                 post_manually: false
               }
             },
             format: :json

        json = response.parsed_body
        expect(Course.find(json["id"]).post_manually?).to be false
      end
    end

    it "does not allow visibility to be set when we don't have permission" do
      @visperm.enabled = false
      @visperm.save

      post "create",
           params: {
             account_id: @account.id,
             course: {
               name: "new course",
               is_public: true,
               public_syllabus: true,
               is_public_to_auth_users: true,
               public_syllabus_to_auth: true
             }
           },
           format: :json

      json = response.parsed_body
      expect(json["is_public"]).to be_falsey
      expect(json["public_syllabus"]).to be false
      expect(json["is_public_to_auth_users"]).to be false
      expect(json["public_syllabus_to_auth"]).to be false
    end

    it "returns an error if syllabus_body content is nested too deeply" do
      stub_const("CanvasSanitize::SANITIZE", { parser_options: { max_tree_depth: 1 } })
      put "create", params: { account_id: @account.id, course: { syllabus_body: "<div><span>deeeeeeep</span></div>" }, format: :json }
      expect(response).to have_http_status :bad_request
      json = response.parsed_body
      expect(json["errors"].keys).to include "unparsable_content"
    end

    context "with disable_file_verifiers_in_public_syllabus enabled" do
      before do
        @account.enable_feature!(:disable_file_verifiers_in_public_syllabus)
      end

      it "creates attachment_associations when files are linked in the syllabus" do
        attachment_model(context: @user)
        put "create", params: { account_id: @account.id, course: { syllabus_body: "<p><a href=\"/users/#{@user.id}/files/#{@attachment.id}\">#{@attachment.display_name}</a></p>" }, format: :json }

        expect(response).to be_successful
        json = response.parsed_body
        course = Course.find(json["id"])
        expect(course.attachment_associations.pluck(:context_concern, :attachment_id)).to eq([["syllabus_body", @attachment.id]])
      end
    end

    context "when course templates are enabled" do
      def create_account_template
        template = @account.courses.create!(name: "Template Course", template: true)
        template.assignments.create!(title: "my assignment")
        template.context_modules.create!(name: "Module 1")
        template.context_modules.create!(name: "Module 2")
        @account.update!(course_template: template)
        template
      end

      it "does not apply an account's course template if :skip_course_template is true" do
        create_account_template

        post "create",
             params: {
               account_id: @account.id,
               course: {
                 name: "new course",
                 is_public: true,
                 public_syllabus: true,
                 is_public_to_auth_users: true,
                 public_syllabus_to_auth: true
               },
               skip_course_template: true
             },
             format: :json

        expect(Course.last.content_migrations.length).to eq 0
      end

      it "applies an account's course template if :skip_course_template is false" do
        create_account_template

        post "create",
             params: {
               account_id: @account.id,
               course: {
                 name: "new course",
                 is_public: true,
                 public_syllabus: true,
                 is_public_to_auth_users: true,
                 public_syllabus_to_auth: true
               },
               skip_course_template: false
             },
             format: :json

        expect(Course.last.content_migrations.length).to eq 1
      end

      it "applies an account's course template if :skip_course_template is missing" do
        create_account_template
        post "create",
             params: {
               account_id: @account.id,
               course: {
                 name: "new course",
                 is_public: true,
                 public_syllabus: true,
                 is_public_to_auth_users: true,
                 public_syllabus_to_auth: true
               }
             },
             format: :json

        expect(Course.last.content_migrations.length).to eq 1
      end
    end
  end

  describe "PUT 'update'" do
    before :once do
      course_with_teacher(active_all: true)
      student_in_course(active_all: true)
    end

    it "requires authorization" do
      put "update", params: { id: @course.id, course: { name: "new course name" } }
      assert_unauthorized
    end

    it "does not let students update the course details" do
      user_session(@student)
      put "update", params: { id: @course.id, course: { name: "new course name" } }
      assert_unauthorized
    end

    it "updates course details" do
      user_session(@teacher)
      put "update", params: { id: @course.id, course: { name: "new course name" } }
      expect(assigns[:course]).not_to be_nil
      expect(assigns[:course]).to eql(@course)
    end

    context "when course_navigation_and_feature_options_permissions is enabled" do
      before do
        @course.root_account.enable_feature!(:course_navigation_and_feature_options_permissions)
      end

      it "allows update via manage_course_details even when manage_course_content_edit is revoked" do
        @course.root_account.role_overrides.create!(permission: :manage_course_content_edit, role: teacher_role, enabled: false)
        user_session(@teacher)
        put "update", params: { id: @course.id, course: { name: "new name" } }
        expect(response).to be_redirect
      end

      it "denies update when manage_course_details is revoked" do
        @course.root_account.role_overrides.create!(permission: :manage_course_details, role: teacher_role, enabled: false)
        user_session(@teacher)
        put "update", params: { id: @course.id, course: { name: "new name" } }
        assert_unauthorized
      end
    end

    it "returns a 400 if the start_at date is a unix timestamp" do
      user_session(@teacher)
      put "update", params: { id: @course.id, course: { start_at: 1.day.from_now.to_i, name: "Updated" } }, as: :json
      expect(response).to have_http_status :bad_request
      json = response.parsed_body
      expect(json["errors"]["start_at"][0]["message"]).to eq "must be in ISO8601 format"
    end

    it "allows setting course default grading scheme back to default canvas grading scheme" do
      user_session(@teacher)

      @standard = @course.grading_standards.create!(title: "course standard", standard_data: { a: { name: "A", value: "95" }, b: { name: "B", value: "80" }, f: { name: "F", value: "" } })

      put "update", params: { id: @course.id, course: { grading_standard_enabled: 1, grading_standard_id: @standard.id } }
      @course.reload
      expect(@course.grading_standard_id).to eq @standard.id

      put "update", params: { id: @course.id, course: { grading_standard_enabled: 1, grading_standard_id: "" } }
      @course.reload
      expect(@course.grading_standard_id).to eq 0

      put "update", params: { id: @course.id, course: { grading_standard_enabled: 1, grading_standard_id: @standard.id } }
      @course.reload
      expect(@course.grading_standard_id).to eq @standard.id

      put "update", params: { id: @course.id, course: { grading_standard_enabled: 0 } }
      @course.reload
      expect(@course.grading_standard_id).to be_nil
    end

    it "allows sending events" do
      user_session(@teacher)
      put "update", params: { id: @course.id, course: { event: "complete" } }
      expect(assigns[:course]).not_to be_nil
      expect(assigns[:course].state).to be(:completed)
    end

    it "logs published event on update" do
      @course.claim!
      expect(Auditors::Course).to receive(:record_published).once
      user_session(@teacher)
      put "update", params: { id: @course.id, offer: true }
    end

    it "does not publish when offer is false" do
      @course.claim!
      expect(Auditors::Course).not_to receive(:record_published)
      user_session(@teacher)
      put "update", params: { id: @course.id, offer: "false" }
      expect(@course.reload).to be_claimed
    end

    it "does not log published event if course was already published" do
      expect(Auditors::Course).not_to receive(:record_published)
      user_session(@teacher)
      put "update", params: { id: @course.id, offer: true }
    end

    it "logs claimed event on update" do
      expect(Auditors::Course).to receive(:record_claimed).once
      user_session(@teacher)
      put "update", params: { id: @course.id, course: { event: "claim" } }
    end

    it "allows unpublishing of the course" do
      user_session(@teacher)
      put "update", params: { id: @course.id, course: { event: "claim" } }
      @course.reload
      expect(@course.workflow_state).to eq "claimed"
    end

    it "does not allow unpublishing of the course if submissions present" do
      course_with_student_submissions({ active_all: true, submission_points: true })
      put "update", params: { id: @course.id, course: { event: "claim" } }
      @course.reload
      expect(@course.workflow_state).to eq "available"
    end

    it "allows unpublishing of the course if submissions have no score or grade" do
      course_with_student_submissions
      put "update", params: { id: @course.id, course: { event: "claim" } }
      @course.reload
      expect(@course.workflow_state).to eq "claimed"
    end

    it "allows the course to be unpublished if it contains only graded student view submissions" do
      assignment = @course.assignments.create!(workflow_state: "published")
      sv_student = @course.student_view_student
      assignment.grade_student sv_student, { grade: 1, grader: @teacher }
      user_session @teacher
      put "update", params: { id: @course.id, course: { event: "claim" } }
      @course.reload
      expect(@course.workflow_state).to eq "claimed"
    end

    it "sets the grading standard id on concluding courses when inheriting a default scheme from the account level" do
      gs = GradingStandard.new(context: @course.account, title: "My Grading Standard", data: { "A" => 0.94, "B" => 0, })
      gs.save!
      Account.site_admin.enable_feature!(:default_account_grading_scheme)
      @course.update!(grading_standard_id: nil)
      @course.root_account.update!(grading_standard_id: gs.id)
      user_session(@teacher)
      put "update", params: { id: @course.id, course: { event: "conclude" }, format: :json }
      json = response.parsed_body
      expect(json["course"]["grading_standard_id"]).to eq gs.id
      @course.reload
      expect(@course.grading_standard_id).to eq gs.id
    end

    it "sets the grading standard id to 0 when concluding courses on assignments using the canvas default grading scheme to avoid grades changing after conclusion if an account default is later set" do
      expect(Auditors::Course).to receive(:record_concluded).once
      @course.update!(grading_standard_id: nil)
      @course.root_account.update!(grading_standard_id: nil)
      letter_graded_assignment = @course.assignments.create!(name: "letter grade assignment", grading_type: "letter_grade", grading_standard_id: nil, points_possible: 10)
      user_session(@teacher)
      put "update", params: { id: @course.id, course: { event: "conclude" }, format: :json }

      expect(letter_graded_assignment.reload.grading_standard_id).to eq 0
    end

    it "concludes a course if given :manage_courses_conclude" do
      @course.root_account.role_overrides.create!(
        role: teacher_role,
        permission: "manage_courses_conclude",
        enabled: true
      )
      expect(Auditors::Course).to receive(:record_concluded).once
      user_session(@teacher)
      put "update", params: { id: @course.id, course: { event: "conclude" }, format: :json }
      json = response.parsed_body
      expect(json["course"]["workflow_state"]).to eq "completed"
      @course.reload
      expect(@course.workflow_state).to eq "completed"
    end

    it "doesn't conclude course if :manage_courses_conclude is not enabled" do
      @course.root_account.role_overrides.create!(
        role: teacher_role,
        permission: "manage_courses_conclude",
        enabled: false
      )
      expect(Auditors::Course).not_to receive(:record_concluded)
      user_session(@teacher)
      put "update", params: { id: @course.id, course: { event: "conclude" }, format: :json }
      assert_forbidden
    end

    it "publishes a course if given :manage_courses_publish" do
      @course.root_account.role_overrides.create!(
        role: teacher_role,
        permission: "manage_courses_publish",
        enabled: true
      )
      @course.claim!
      expect(Auditors::Course).to receive(:record_published).once
      user_session(@teacher)
      put "update", params: { id: @course.id, course: { event: "offer" }, format: :json }
      json = response.parsed_body
      expect(json["course"]["workflow_state"]).to eq "available"
      @course.reload
      expect(@course.workflow_state).to eq "available"
    end

    it "doesn't publish course if :manage_courses_publish is not enabled" do
      @course.root_account.role_overrides.create!(
        role: teacher_role,
        permission: "manage_courses_publish",
        enabled: false
      )
      @course.claim!
      expect(Auditors::Course).not_to receive(:record_published)
      user_session(@teacher)
      put "update", params: { id: @course.id, course: { event: "offer" }, format: :json }
      assert_forbidden
    end

    it "deletes a course if given :manage_courses_delete" do
      @course.root_account.role_overrides.create!(
        role: teacher_role,
        permission: "manage_courses_delete",
        enabled: true
      )
      user_session(@teacher)
      expect(Auditors::Course).to receive(:record_deleted).once
      put "update", params: { id: @course.id, course: { event: "delete" }, format: :json }
      json = response.parsed_body
      expect(json["course"]["workflow_state"]).to eq "deleted"
      @course.reload
      expect(@course.workflow_state).to eq "deleted"
    end

    it "doesn't delete course if :manage_courses_delete is not enabled" do
      @course.root_account.role_overrides.create!(
        role: teacher_role,
        permission: "manage_courses_delete",
        enabled: false
      )
      user_session(@teacher)
      expect(Auditors::Course).not_to receive(:record_deleted)
      put "update", params: { id: @course.id, course: { event: "delete" }, format: :json }
      assert_forbidden
    end

    it "doesn't allow a teacher to undelete a course" do
      @course.destroy
      expect(Auditors::Course).not_to receive(:record_restored)
      user_session(@teacher)
      put "update", params: { id: @course.id, course: { event: "undelete" }, format: :json }
      expect(response).to have_http_status :forbidden
    end

    it "undeletes a course" do
      @course.destroy
      expect(Auditors::Course).to receive(:record_restored).once
      user_session(account_admin_user)
      put "update", params: { id: @course.id, course: { event: "undelete" }, format: :json }
      json = response.parsed_body
      expect(json["course"]["workflow_state"]).to eq "claimed"
      @course.reload
      expect(@course.workflow_state).to eq "claimed"
    end

    it "returns an error if a bad event is given" do
      user_session(@teacher)
      put "update", params: { id: @course.id, course: { event: "boogie" }, format: :json }
      expect(response).to have_http_status :bad_request
      json = response.parsed_body
      expect(json["errors"].keys).to include "workflow_state"
    end

    it "logs update course event" do
      user_session(@teacher)
      changes = {
        "name" => [@course.name, "new course name"],
      }

      expect(Auditors::Course).to receive(:record_updated)
        .with(anything, anything, changes, source: :manual)

      put "update", params: { id: @course.id,
                              course: {
                                name: changes["name"].last,
                              } }
    end

    it "updates its usage_rights_required setting" do
      user_session(@teacher)
      @course.usage_rights_required = true
      @course.save!
      put "update", params: { id: @course.id, course: { usage_rights_required: 0 } }
      expect(assigns[:course].usage_rights_required).to be_falsey
    end

    it "lets sub-account admins move courses to other accounts within their sub-account" do
      subaccount = account_model(parent_account: Account.default)
      sub_subaccount1 = account_model(parent_account: subaccount)
      sub_subaccount2 = account_model(parent_account: subaccount)
      course_factory(account: sub_subaccount1)

      @user = account_admin_user(account: subaccount, active_user: true)
      user_session(@user)

      put "update", params: { id: @course.id, course: { account_id: sub_subaccount2.id } }

      @course.reload
      expect(@course.account_id).to eq sub_subaccount2.id
    end

    it "does not let sub-account admins move courses to other accounts outside their sub-account" do
      subaccount1 = account_model(parent_account: Account.default)
      subaccount2 = account_model(parent_account: Account.default)
      course_factory(account: subaccount1)

      @user = account_admin_user(account: subaccount1, active_user: true)
      user_session(@user)

      put "update", params: { id: @course.id, course: { account_id: subaccount2.id } }

      @course.reload
      expect(@course.account_id).to eq subaccount1.id
    end

    it "lets site admins move courses to any account" do
      account1 = Account.create!(name: "account1")
      account2 = Account.create!(name: "account2")
      course_factory(account: account1)

      user_session(site_admin_user)

      put "update", params: { id: @course.id, course: { account_id: account2.id } }

      @course.reload
      expect(@course.account_id).to eq account2.id
    end

    describe "post policy" do
      before do
        user_session(@teacher)
      end

      it "updates to true" do
        put "update", params: { id: @course.id, course: { post_manually: true } }
        @course.reload
        expect(@course.post_manually?).to be true
      end

      it "updates to false" do
        put "update", params: { id: @course.id, course: { post_manually: false } }
        @course.reload
        expect(@course.post_manually?).to be false
      end
    end

    it "lets admins without course edit rights update only the syllabus body" do
      role = custom_account_role("grade viewer", account: Account.default)
      account_admin_user_with_role_changes(
        role:,
        role_changes: { manage_course_content_edit: true }
      )
      user_session(@user)

      name = "some name"
      body = "some body"
      put "update", params: { id: @course.id, course: { name:, syllabus_body: body } }

      @course.reload
      expect(@course.name).not_to eq name
      expect(@course.syllabus_body).to eq body
    end

    context "sharding" do
      specs_require_sharding

      it "doesn't re-create attachment associations on syllabus body on save" do
        user_session(@teacher)
        @course.root_account.enable_feature!(:disable_file_verifiers_in_public_syllabus)

        att1 = attachment_model(context: @course)
        aa1 = AttachmentAssociation.create!(attachment: @attachment, context: @course, user: @teacher, context_concern: "syllabus_body")
        att2 = nil
        @shard1.activate do
          user_model
          att2 = attachment_model(context: @user)
        end
        aa2 = AttachmentAssociation.create!(attachment: @attachment, context: @course, user: @user, context_concern: "syllabus_body")

        body = <<~HTML
          <p><img src="/courses/#{@course.id}/files/#{att1.id}/preview" /></p>
          <p><img src="/users/#{@user.id}/files/#{att2.id}/preview" /></p>
        HTML

        put "update", params: { id: @course.id, course: { syllabus_body: body } }

        expect(AttachmentAssociation.where(context: @course).pluck(:id)).to match_array [aa1.id, aa2.id]
      end
    end

    it "renders the show page with a flash on error" do
      user_session(@teacher)
      # cause the course to be invalid
      Course.where(id: @course).update_all(restrict_enrollments_to_course_dates: true, start_at: Time.now.utc, conclude_at: 1.day.ago)
      put "update", params: { id: @course.id, course: { name: "name change" } }
      expect(flash[:error]).to match(/There was an error saving the changes to the course/)
    end

    describe "course images" do
      before do
        user_session(@teacher)
      end

      it "allows valid course file ids" do
        attachment_with_context(@course)
        put "update", params: { id: @course.id, course: { image_id: @attachment.id } }
        @course.reload
        expect(@course.settings[:image_id]).to eq @attachment.id.to_s
      end

      it "allows valid urls" do
        put "update", params: { id: @course.id, course: { image_url: "http://farm3.static.flickr.com/image.jpg" } }
        @course.reload
        expect(@course.settings[:image_url]).to eq "http://farm3.static.flickr.com/image.jpg"
      end

      it "rejects invalid urls" do
        put "update", params: { id: @course.id, course: { image_url: "exam ple.com" } }
        @course.reload
        expect(@course.settings[:image_url]).to be_nil
      end

      it "rejects random letters and numbers" do
        put "update", params: { id: @course.id, course: { image_id: "123a456b78c" } }
        @course.reload
        expect(@course.settings[:image_id]).to be_nil
      end

      it "rejects setting both a url and an id at the same time" do
        put "update", params: { id: @course.id, course: { image_id: "123a456b78c", image_url: "http://example.com" } }
        @course.reload
        expect(@course.settings[:image_id]).to be_nil
        expect(@course.settings[:image_url]).to be_nil
      end

      it "rejects non-course ids" do
        put "update", params: { id: @course.id, course: { image_id: 1_234_134_123 } }
        @course.reload
        expect(@course.settings[:image_id]).to be_nil
      end

      it "clears the image_url when setting an image_id" do
        attachment_with_context(@course)
        put "update", params: { id: @course.id, course: { image_url: "http://farm3.static.flickr.com/image.jpg" } }
        put "update", params: { id: @course.id, course: { image_id: @attachment.id } }
        @course.reload
        expect(@course.settings[:image_id]).to eq @attachment.id.to_s
        expect(@course.settings[:image_url]).to be_nil
      end

      it "clears the image_id when setting an image_url" do
        put "update", params: { id: @course.id, course: { image_id: "12345678" } }
        put "update", params: { id: @course.id, course: { image_url: "http://farm3.static.flickr.com/image.jpg" } }
        @course.reload
        expect(@course.settings[:image_id]).to be_nil
        expect(@course.settings[:image_url]).to eq "http://farm3.static.flickr.com/image.jpg"
      end

      it "clears image id after setting remove_image" do
        put "update", params: { id: @course.id, course: { image_id: "12345678" } }
        put "update", params: { id: @course.id, course: { remove_image: true } }
        @course.reload
        expect(@course.settings[:image_id]).to be_nil
        expect(@course.settings[:image_url]).to be_nil
      end

      it "clears image url after setting remove_image" do
        put "update", params: { id: @course.id, course: { image_url: "http://farm3.static.flickr.com/image.jpg" } }
        put "update", params: { id: @course.id, course: { remove_image: true } }
        @course.reload
        expect(@course.settings[:image_id]).to be_nil
        expect(@course.settings[:image_url]).to be_nil
      end
    end

    context "with disable_file_verifiers_in_public_syllabus enabled" do
      before do
        user_session(@teacher)
        @course.root_account.enable_feature!(:disable_file_verifiers_in_public_syllabus)
        @image = attachment_model(context: @course, display_name: "100mpx.png", uploaded_data: fixture_file_upload("100mpx.png"), instfs_uuid: "image")
        @course.saving_user = @teacher
        @course.update(syllabus_body: "<p><a href=\"/files/#{@image.id}\">#{@image.display_name}</a></p>")
        @course
      end

      it "adds attachment_associations when new files are linked in the syllabus" do
        media = attachment_model(context: @course, display_name: "292.mp3", uploaded_data: fixture_file_upload("292.mp3"), instfs_uuid: "media")
        new_body = <<~HTML
          <p><a href="/courses/#{@course.id}/files/#{@image.id}">#{@image.display_name}</a></p>
          <p><iframe src="/media_attachments_iframe/#{media.id}?type=video&amp;embedded=true"></iframe></p>
        HTML
        put "update", params: { id: @course.id, course: { syllabus_body: new_body }, format: :json }

        expected_associations = [["syllabus_body", @image.id],
                                 ["syllabus_body", media.id]]
        expect(@course.reload.attachment_associations.pluck(:context_concern, :attachment_id)).to match_array(expected_associations)
      end

      it "removes attachment_associations when files are removed from the syllabus" do
        media = attachment_model(context: @course, display_name: "292.mp3", uploaded_data: fixture_file_upload("292.mp3"), instfs_uuid: "media")
        new_body = <<~HTML
          <p><iframe src="/media_attachments_iframe/#{media.id}?type=video&amp;embedded=true"></iframe></p>
        HTML
        put "update", params: { id: @course.id, course: { syllabus_body: new_body }, format: :json }

        expect(@course.reload.attachment_associations.pluck(:context_concern, :attachment_id)).to match_array([["syllabus_body", media.id]])
      end

      it "does not call update_associations when the syllabus body doesn't change" do
        expect(@course).not_to receive(:update_associations)
        put "update", params: { id: @course.id, course: { image_url: "http://farm3.static.flickr.com/image.jpg" }, format: :json }
      end
    end

    describe "course colors" do
      before do
        user_session(@teacher)
      end

      it "allows valid hexcodes" do
        put "update", params: { id: @course.id, course: { course_color: "#112233" } }
        @course.reload
        expect(@course.settings[:course_color]).to eq "#112233"
      end

      it "rejects invalid hexcodes" do
        put "update", params: { id: @course.id, course: { course_color: "#NOOOO" } }
        put "update", params: { id: @course.id, course: { course_color: "1" } }
        put "update", params: { id: @course.id, course: { course_color: "#1a2b3c4e5f6" } }
        @course.reload
        expect(@course.settings[:course_color]).to be_nil
      end

      it "normalizes hexcodes without a leading #" do
        put "update", params: { id: @course.id, course: { course_color: "123456" } }
        @course.reload
        expect(@course.settings[:course_color]).to eq "#123456"
      end

      it "sets blank inputs to nil" do
        put "update", params: { id: @course.id, course: { course_color: "   " } }
        @course.reload
        expect(@course.settings[:course_color]).to be_nil
      end

      it "sets single character (e.g. just a pound sign) inputs to nil" do
        put "update", params: { id: @course.id, course: { course_color: "#" } }
        @course.reload
        expect(@course.settings[:course_color]).to be_nil
      end
    end

    describe "default due time" do
      before do
        user_session @teacher
      end

      it "sets the normalized due time if valid" do
        put "update", params: { id: @course.id, course: { default_due_time: "4:00 PM" } }
        expect(@course.reload.settings[:default_due_time]).to eq "16:00:00"
      end

      it "ignores invalid settings" do
        put "update", params: { id: @course.id, course: { default_due_time: "lolcats" } }
        expect(@course.reload.settings[:default_due_time]).to be_nil
      end

      it "inherits the account setting if `inherit` is given" do
        @course.account.update settings: { default_due_time: { value: "21:00:00" } }
        expect(@course.default_due_time).to eq "21:00:00"

        @course.default_due_time = "22:00:00"
        @course.save!
        expect(@course.default_due_time).to eq "22:00:00"

        put "update", params: { id: @course.id, course: { default_due_time: "inherit" } }
        @course.reload
        expect(@course.default_due_time).to eq "21:00:00"
        expect(@course.settings[:default_due_time]).to be_nil
      end

      it "leaves the setting alone if the parameter isn't given" do
        @course.default_due_time = "22:00:00"
        @course.save!
        put "update", params: { id: @course.id, course: { course_color: "#000000" } }
        expect(@course.reload.settings[:default_due_time]).to eq "22:00:00"
      end
    end


    it "updates pages' permissions even if course default is nil" do
      user_session(@teacher)
      wiki_page = @course.wiki_pages.create! title: "Wiki page 1", editing_roles: "teachers"
      new_permissions = "teachers,students"
      put "update", params: { id: @course.id, update_default_pages: true, course: { default_wiki_editing_roles: new_permissions } }
      @course.reload
      wiki_page.reload
      expect(@course.default_wiki_editing_roles).to eq new_permissions
      expect(wiki_page.editing_roles).to eq new_permissions
    end

    it "does not attempt to sync k5 homeroom to course if sync_enrollments_from_homeroom is falsey" do
      teacher = @teacher
      subject = @course
      toggle_k5_setting(subject.account)
      homeroom = course_factory(active_all: true, account: subject.account)
      homeroom.enroll_teacher(teacher, enrollment_state: :active)
      homeroom.homeroom_course = true
      homeroom.restrict_enrollments_to_course_dates = true
      homeroom.save!
      subject.homeroom_course_id = homeroom.id
      subject.save!

      user_session(teacher)
      put "update", params: { id: subject.id, course: { name: "something new", sync_enrollments_from_homeroom: "0", homeroom_course_id: homeroom.id } }
      run_jobs

      # if the sync job runs, we'll know because restrict_enrollments_to_course_dates will be synced as true
      expect(subject.reload.restrict_enrollments_to_course_dates).to be_falsey
    end

    it "returns an error if syllabus_body content is nested too deeply" do
      user_session(@teacher)
      stub_const("CanvasSanitize::SANITIZE", { parser_options: { max_tree_depth: 1 } })
      put "update", params: { id: @course.id, course: { syllabus_body: "<div><span>deeeeeeep</span></div>" }, format: :json }
      expect(response).to have_http_status :bad_request
      json = response.parsed_body
      expect(json["errors"].keys).to include "unparsable_content"
    end

    context "override_sis_stickiness" do
      let_once(:account) { Account.default }
      let_once(:sub_account) { account_model(parent_account: account) }
      let_once(:admin) { account_admin_user(active_all: true, account:) }

      it "doesn't overwrite stuck sis fields" do
        user_session(@teacher)
        init_course_name = @course.name
        put "update", params: { id: @course.id, course: { name: "123456" }, override_sis_stickiness: false, format: :json }
        expect(response).to be_successful
        @course.reload
        expect(@course.name).to eq init_course_name
      end

      it "doesn't override a sticky account_id field when explicit false" do
        user_session(admin)
        put "update", params: { id: @course.id,
                                course: { account_id: sub_account.id },
                                override_sis_stickiness: false,
                                format: :json }
        expect(response).to be_successful
        expect(@course.reload.account).to eq account
      end

      it "overrides a sticky account_id field when explicit true" do
        user_session(admin)
        put "update", params: { id: @course.id,
                                course: { account_id: sub_account.id },
                                override_sis_stickiness: true,
                                format: :json }
        expect(response).to be_successful
        expect(@course.reload.account).to eq sub_account
      end

      it "overrides a sticky account_id field when implicit true (the default)" do
        user_session(admin)
        put "update", params: { id: @course.id,
                                course: { account_id: sub_account.id },
                                format: :json }
        expect(response).to be_successful
        expect(@course.reload.account).to eq sub_account
      end
    end

    context "course availability options" do
      before :once do
        @account = Account.default
      end

      it "updates a course's availability options" do
        user_session(@teacher)
        start_at = 5.weeks.ago.beginning_of_day
        conclude_at = 10.weeks.from_now.beginning_of_day
        put "update", params: { id: @course.id, course: { start_at:, conclude_at:, restrict_enrollments_to_course_dates: true } }
        @course.reload
        expect(@course.start_at).to eq start_at
        expect(@course.conclude_at).to eq conclude_at
        expect(@course.restrict_enrollments_to_course_dates).to be true
      end

      context "when prevent_course_availability_editing_by_teachers is enabled" do
        before :once do
          @account.settings[:prevent_course_availability_editing_by_teachers] = true
          @account.save!
        end

        it "returns 401 if the user is a teacher" do
          user_session(@teacher)
          put "update", params: { id: @course.id, course: { restrict_enrollments_to_course_dates: true } }
          expect(response).to be_unauthorized
          put "update", params: { id: @course.id, course: { start_at: 1.day.ago, restrict_enrollments_to_course_dates: true } }
          expect(response).to be_unauthorized
          put "update", params: { id: @course.id, course: { conclude_at: 1.day.from_now, restrict_enrollments_to_course_dates: true } }
          expect(response).to be_unauthorized
        end

        it "returns 401 if a teacher tries to set end_at in an api request" do
          # NOTE: end_at is an alias for conclude_at supported only in api requests (ignored otherwise)
          allow(controller).to receive(:api_request?).and_return(true)
          user_session(@teacher)
          @course.update!(restrict_enrollments_to_course_dates: true)
          put "update", params: { id: @course.id, course: { end_at: 1.day.from_now } }
          expect(response).to be_unauthorized
        end

        it "allows admins to update course availability options still" do
          account_admin_user(active_all: true)
          user_session(@admin)
          start_at = 6.weeks.ago.beginning_of_day
          put "update", params: { id: @course.id, course: { start_at:, restrict_enrollments_to_course_dates: true } }
          expect(response).to be_redirect
          @course.reload
          expect(@course.start_at).to eq start_at
          expect(@course.restrict_enrollments_to_course_dates).to be true
        end

        it "allows teachers to update other course settings" do
          user_session(@teacher)
          put "update", params: { id: @course.id, course: { name: "cool new course" } }
          expect(response).to be_redirect
          expect(@course.reload.name).to eq "cool new course"
        end

        it "allows teachers to update other settings along with course availability settings if the latter remains unchanged" do
          start_at = 6.weeks.ago.beginning_of_day
          conclude_at = 3.weeks.from_now.beginning_of_day
          @course.update!(start_at:, conclude_at:, restrict_enrollments_to_course_dates: true)
          user_session(@teacher)
          put "update", params: { id: @course.id, course: { name: "cool new course", start_at:, conclude_at:, restrict_enrollments_to_course_dates: true } }
          expect(response).to be_redirect
          expect(@course.reload.name).to eq "cool new course"
        end

        it "allows teachers to update settings even if course dates have been set but restrict_enrollments_to_course_dates is false" do
          # in this case, the controller automatically drops the course dates, and this shouldn't be restricted by permissions
          start_at = 6.weeks.ago.beginning_of_day
          conclude_at = 3.weeks.from_now.beginning_of_day
          @course.update!(start_at:, conclude_at:)
          user_session(@teacher)
          put "update", params: { id: @course.id, course: { name: "cool new course", start_at:, conclude_at: } }
          expect(response).to be_redirect
          expect(@course.reload.name).to eq "cool new course"
        end

        it "does not allow teachers to set course dates to nil if restrict_enrollments_to_course_dates is true" do
          start_at = 6.weeks.ago.beginning_of_day
          conclude_at = 3.weeks.from_now.beginning_of_day
          @course.update!(start_at:, conclude_at:, restrict_enrollments_to_course_dates: true)
          user_session(@teacher)
          put "update", params: { id: @course.id, course: { start_at: nil, conclude_at: nil } }
          expect(response).to be_unauthorized
        end

        it "does not allow teachers to change course dates if restrict_enrollments_to_course_dates is true" do
          start_at = 6.weeks.ago.beginning_of_day
          conclude_at = 3.weeks.from_now.beginning_of_day
          @course.update!(start_at:, conclude_at:, restrict_enrollments_to_course_dates: true)
          user_session(@teacher)
          put "update", params: { id: @course.id, course: { start_at: start_at + 1.day } }
          expect(response).to be_unauthorized
        end
      end
    end

    context "csp setting" do
      before :once do
        @account = Account.default
        @account.enable_feature!(:javascript_csp)
        @account.enable_csp!
      end

      it "updates the csp setting when admin" do
        account_admin_user(active_all: true, account: @account)
        user_session(@admin)
        # default is enabled
        expect(@course.csp_enabled?).to be_truthy
        put "update", params: { id: @course.id, course: { disable_csp: "1" } }
        @course.reload
        expect(@course.csp_enabled?).to be_falsey
        put "update", params: { id: @course.id, course: { disable_csp: "0" } }
        @course.reload
        expect(@course.csp_enabled?).to be_truthy
      end

      it "does not update the csp setting when csp is locked" do
        @account.lock_csp!
        account_admin_user(active_all: true, account: @account)
        user_session(@admin)

        put "update", params: { id: @course.id, course: { disable_csp: "1" } }
        @course.reload
        expect(@course.csp_enabled?).to be_truthy
        @account.unlock_csp!
      end

      it "does not update the csp setting when not admin" do
        user_session(@teacher)
        # test for nil param
        put "update", params: { id: @course.id, course: { name: "New Course Name" } }
        @course.reload
        expect(@course.csp_enabled?).to be_truthy
        # test for false param
        put "update", params: { id: @course.id, course: { disable_csp: "0" } }
        @course.reload
        expect(@course.csp_enabled?).to be_truthy
      end
    end
  end

  describe "POST 'unconclude'" do
    it "unconcludes the course" do
      course_factory(active_all: true)
      account_admin_user(active_all: true)
      user_session(@admin)
      delete "destroy", params: { id: @course.id, event: "conclude" }
      expect(response).to be_redirect
      expect(@course.reload).to be_completed
      expect(@course.conclude_at).to be <= Time.zone.now
      expect(Auditors::Course).to receive(:record_unconcluded)
        .with(anything, anything, source: :manual)

      post "unconclude", params: { course_id: @course.id }
      expect(response).to be_redirect
      expect(@course.reload).to be_available
      expect(@course.conclude_at).to be_nil
    end
  end

  describe "POST 'reset_content'" do
    before :once do
      course_with_teacher(active_all: true)
    end

    it "only allows teachers to reset if granted :manage_courses_reset" do
      @course.root_account.role_overrides.create!(
        role: teacher_role,
        permission: "manage_courses_reset",
        enabled: true
      )
      user_session(@teacher)
      post "reset_content", params: { course_id: @course.id }
      expect(response).to be_redirect
      expect(@course.reload).to be_deleted
    end

    it "does not allow TAs to reset" do
      course_with_ta(active_all: true, course: @course)
      user_session(@user)
      post "reset_content", params: { course_id: @course.id }
      assert_status(401)
      expect(@course.reload).to be_available
    end


    it "does not allow resetting course templates" do
      @course.root_account.role_overrides.create!(
        role: teacher_role,
        permission: "manage_courses_reset",
        enabled: true
      )
      @course.enrollments.each(&:destroy)
      @course.update!(template: true)
      user_session(@teacher)
      post "reset_content", params: { course_id: @course.id }
      assert_status(401)
      expect(@course.reload).to be_available
    end

    it "logs reset audit event" do
      @course.root_account.role_overrides.create!(
        role: teacher_role,
        permission: "manage_courses_reset",
        enabled: true
      )
      user_session(@teacher)
      expect(Auditors::Course).to receive(:record_reset).once
                                                        .with(@course, anything, @user, anything)
      post "reset_content", params: { course_id: @course.id }
    end
  end

  context "changed_settings" do
    let(:controller) { CoursesController.new }

    it "has changed settings for a new course" do
      course = Course.new
      course.hide_final_grade = false
      course.hide_distribution_graphs = false
      course.assert_defaults
      changes = course.changes

      changed_settings = controller.changed_settings(changes, course.settings)

      changes[:hide_final_grade] = false
      changes[:hide_distribution_graphs] = false

      expect(changed_settings).to eq changes
    end

    it "has changed settings for an updated course" do
      course = Account.default.courses.create!
      old_values = course.settings

      course.hide_final_grade = false
      course.hide_distribution_graphs = false
      changes = course.changes

      changed_settings = controller.changed_settings(changes, course.settings, old_values)

      changes[:hide_final_grade] = false
      changes[:hide_distribution_graphs] = false

      expect(changed_settings).to eq changes
    end
  end

  describe "quotas" do
    context "with :manage_storage_quotas" do
      before :once do
        @account = Account.default
        account_admin_user account: @account
      end

      before do
        user_session @user
      end

      describe "create" do
        it "sets storage_quota" do
          post "create", params: { account_id: @account.id, course: { name: "xyzzy", storage_quota: 111.decimal_megabytes } }
          @course = @account.courses.where(name: "xyzzy").first
          expect(@course.storage_quota).to eq 111.decimal_megabytes
        end

        it "sets storage_quota_mb" do
          post "create", params: { account_id: @account.id, course: { name: "xyzpdq", storage_quota_mb: 111 } }
          @course = @account.courses.where(name: "xyzpdq").first
          expect(@course.storage_quota_mb).to eq 111
        end
      end

      describe "update" do
        before :once do
          @course = @account.courses.create!
        end

        it "sets storage_quota" do
          post "update", params: { id: @course.id, course: { storage_quota: 111.decimal_megabytes } }
          expect(@course.reload.storage_quota).to eq 111.decimal_megabytes
        end

        it "sets storage_quota_mb" do
          post "update", params: { id: @course.id, course: { storage_quota_mb: 111 } }
          expect(@course.reload.storage_quota_mb).to eq 111
        end
      end
    end

    context "without :manage_storage_quotas" do
      describe "create" do
        before :once do
          @account = Account.default
          role = custom_account_role "lamer", account: @account
          @account.role_overrides.create!(permission: "manage_courses_add",
                                          enabled: true,
                                          role:)
          user_factory
          @account.account_users.create!(user: @user, role:)
        end

        before do
          user_session @user
        end

        it "ignores storage_quota" do
          post "create",
               params: {
                 account_id: @account.id,
                 course: {
                   name: "xyzzy",
                   storage_quota: 111.decimal_megabytes
                 }
               }
          @course = @account.courses.where(name: "xyzzy").first
          expect(@course.storage_quota).to eq @account.default_storage_quota
        end

        it "ignores storage_quota_mb" do
          post "create",
               params: {
                 account_id: @account.id,
                 course: {
                   name: "xyzpdq",
                   storage_quota_mb: 111
                 }
               }
          @course = @account.courses.where(name: "xyzpdq").first
          expect(@course.storage_quota_mb).to eq @account.default_storage_quota / 1.decimal_megabytes
        end
      end

      describe "update" do
        before :once do
          @account = Account.default
          course_with_teacher(account: @account, active_all: true)
        end

        before { user_session(@teacher) }

        it "ignores storage_quota" do
          post "update", params: { id: @course.id, course: { public_description: "wat", storage_quota: 111.decimal_megabytes } }
          @course.reload
          expect(@course.public_description).to eq "wat"
          expect(@course.storage_quota).to eq @account.default_storage_quota
        end

        it "ignores storage_quota_mb" do
          post "update", params: { id: @course.id, course: { public_description: "wat", storage_quota_mb: 111 } }
          @course.reload
          expect(@course.public_description).to eq "wat"
          expect(@course.storage_quota_mb).to eq @account.default_storage_quota / 1.decimal_megabytes
        end
      end
    end
  end

  describe "DELETE 'test_student'" do
    before :once do
      @account = Account.default
      course_with_teacher(account: @account, active_all: true)
      @quiz = @course.quizzes.create!
      @quiz.workflow_state = "available"
      @quiz.save
    end

    it "removes existing quiz submissions created by the test student" do
      user_session(@teacher)
      post "student_view", params: { course_id: @course.id }
      test_student = @course.student_view_student
      @quiz.generate_submission(test_student)
      expect(test_student.quiz_submissions.size).not_to be_zero

      delete "reset_test_student", params: { course_id: @course.id }
      test_student.reload
      expect(test_student.quiz_submissions.size).to be_zero
    end

    it "removes submissions created by the test student" do
      user_session(@teacher)
      post "student_view", params: { course_id: @course.id }
      test_student = @course.student_view_student
      assignment = @course.assignments.create!(workflow_state: "published")
      assignment.grade_student test_student, { grade: 1, grader: @teacher }
      expect(test_student.submissions.size).not_to be_zero
      submission = test_student.submissions.first
      auditor_rec = submission.auditor_grade_change_records.first
      expect(auditor_rec).not_to be_nil
      attachment = attachment_model
      context = submission.document_annotation_contexts.create!(attachment:)
      delete "reset_test_student", params: { course_id: @course.id }
      test_student.reload
      expect(test_student.submissions.size).to be_zero
      expect { context.reload }.to raise_error(ActiveRecord::RecordNotFound)
      expect(Auditors::ActiveRecord::GradeChangeRecord.where(id: auditor_rec.id).count).to be_zero
    end

    it "decrements needs grading counts" do
      user_session(@teacher)
      post "student_view", params: { course_id: @course.id }
      test_student = @course.student_view_student
      assignment = @course.assignments.create!(workflow_state: "published")
      s = assignment.find_or_create_submission(test_student)
      s.submission_type = "online_quiz"
      s.workflow_state = "submitted"
      s.save!
      assignment.reload

      original_needs_grading_count = assignment.needs_grading_count

      delete "reset_test_student", params: { course_id: @course.id }
      assignment.reload

      expect(assignment.needs_grading_count).to eq original_needs_grading_count - 1
    end

  end

  describe "GET #permissions" do
    before do
      course_with_teacher(active_all: true)
      user_session(@teacher)
    end

    it "returns a json representation for provided permission keys" do
      get :permissions, params: { course_id: @course.id, permissions: :manage_grades }, format: :json
      json = json_parse(response.body)
      expect(json.keys).to include "manage_grades"
    end
  end

  describe "#users" do
    let(:course) { Course.create! }

    let(:teacher) { teacher_in_course(course:, active_all: true).user }

    let(:student1) { student_in_course(course:, active_all: true).user }

    let(:student2) { student_in_course(course:, active_all: true).user }

    let!(:group1) do
      group = course.groups.create!(name: "group one")
      group.users << student1
      group.users << student2
      group.group_memberships.last.update!(workflow_state: "deleted")
      group.reload
    end

    let!(:group2) do
      group = course.groups.create!(name: "group one")
      group.users << student1
      group.users << student2
      group.group_memberships.first.update!(workflow_state: "deleted")
      group.reload
    end

    let(:section1) { course.course_sections.create!(name: "a") }
    let(:section2) { course.course_sections.create!(name: "b") }
    let(:section3) { course.course_sections.create!(name: "c") }
    let(:section4) { course.course_sections.create!(name: "d") }
    let(:section5) { course.course_sections.create!(name: "e") }

    it "does not set pagination total_pages/last page link" do
      user_session(teacher)
      # need two pages or the first page will also be the last_page
      student1
      student2

      get "users", params: {
        course_id: course.id,
        format: "json",
        enrollment_role: "StudentEnrollment",
        per_page: 1
      }
      expect(response).to be_successful
      expect(response.headers.to_a.find { |a| a.first.downcase == "link" }.last).not_to include("last")
    end

    it "only returns group_ids for active group memberships when requested" do
      user_session(teacher)
      get "users", params: {
        course_id: course.id,
        format: "json",
        include: ["group_ids"],
        enrollment_role: "StudentEnrollment"
      }
      json = json_parse(response.body)
      expect(json[0]).to include({ "id" => student1.id, "group_ids" => [group1.id] })
      expect(json[1]).to include({ "id" => student2.id, "group_ids" => [group2.id] })
    end

    it "can take student uuids as inputs and output uuids in json" do
      user_session(teacher)
      get "users", params: {
        course_id: course.id,
        user_uuids: [student1.uuid],
        format: "json",
        include: ["uuid"],
        enrollment_role: "StudentEnrollment"
      }
      json = json_parse(response.body)
      expect(json.count).to eq(1)
      expect(json[0]).to include({ "id" => student1.id, "uuid" => student1.uuid })
    end

    it "can sort users" do
      student1.update!(name: "Student B")
      student2.update!(name: "Student A")

      user_session(teacher)
      get "users", params: {
        course_id: course.id,
        format: "json",
        enrollment_role: "StudentEnrollment",
        sort: "username"
      }
      json = json_parse(response.body)
      expect(json[0]).to include({ "id" => student2.id })
      expect(json[1]).to include({ "id" => student1.id })
    end

    it "list sections alphabetically" do
      user_session(teacher)
      course.enroll_student(student1, section: section5, enrollment_state: "active", allow_multiple_enrollments: true)
      course.enroll_student(student1, section: section4, enrollment_state: "active", allow_multiple_enrollments: true)
      course.enroll_student(student1, section: section3, enrollment_state: "active", allow_multiple_enrollments: true)
      course.enroll_student(student1, section: section2, enrollment_state: "active", allow_multiple_enrollments: true)
      course.enroll_student(student1, section: section1, enrollment_state: "active", allow_multiple_enrollments: true)

      get "users", params: {
        course_id: course.id,
        format: "json",
        include: ["enrollments"],
      }

      json = json_parse(response.body)
      section_ids = json.first["enrollments"].map { |enrollment| enrollment["course_section_id"] } # rubocop:disable Rails/Pluck
      # excluding the last element since it corresponds to the default section for the course
      # with section name "Unnamed Course"
      expect(section_ids.first(5)).to eq(
        [
          section1.id,
          section2.id,
          section3.id,
          section4.id,
          section5.id
        ]
      )
    end

    describe "filters by enrollment types" do
      it "when requested with a string" do
        user_session(teacher)
        get "users", params: {
          course_id: course.id,
          format: "json",
          include: ["enrollments"],
          enrollment_type: "Student"
        }
        json = json_parse(response.body)
        expect(response).to be_successful
        expect(json.length).to eq(2)
      end

      it "when requested with an array of strings" do
        user_session(teacher)
        get "users", params: {
          course_id: course.id,
          format: "json",
          include: ["enrollments"],
          enrollment_type: ["Student", "Teacher"]
        }
        json = json_parse(response.body)
        expect(response).to be_successful
        expect(json.length).to eq(3)
      end
    end

    describe "filters by section ids" do
      it "when requested with a string" do
        user_session(teacher)
        course.enroll_student(student1, section: section1, enrollment_state: "active", allow_multiple_enrollments: true)
        course.enroll_student(student2, section: section2, enrollment_state: "active", allow_multiple_enrollments: true)

        get "users", params: {
          course_id: course.id,
          format: "json",
          include: ["enrollments"],
          section_ids: section1.id.to_s
        }
        json = json_parse(response.body)
        expect(response).to be_successful
        expect(json.length).to eq(1)
        expect(json[0]).to include({ "id" => student1.id })
      end

      it "when requested with an array of strings" do
        user_session(teacher)

        course.enroll_student(student1, section: section1, enrollment_state: "active", allow_multiple_enrollments: true)
        course.enroll_student(student2, section: section2, enrollment_state: "active", allow_multiple_enrollments: true)
        course.enroll_student(student_in_course(course:, active_all: true).user, section: section3, enrollment_state: "active", allow_multiple_enrollments: true)

        get "users", params: {
          course_id: course.id,
          format: "json",
          include: ["enrollments"],
          section_ids: [section1.id.to_s, section2.id.to_s]
        }
        json = json_parse(response.body)
        expect(response).to be_successful
        expect(json.length).to eq(2)
      end

      it "doesn't duplicate users enrolled in multiple sections" do
        user_session(teacher)
        course.enroll_student(student1, section: section1, enrollment_state: "active", allow_multiple_enrollments: true)
        course.enroll_student(student2, section: section2, enrollment_state: "active", allow_multiple_enrollments: true)
        course.enroll_student(student2, section: section3, enrollment_state: "active", allow_multiple_enrollments: true)

        get "users", params: {
          course_id: course.id,
          format: "json",
          include: ["enrollments"],
          section_ids: [section1.id.to_s, section2.id.to_s, section3.id.to_s]
        }
        json = json_parse(response.body)
        expect(response).to be_successful
        expect(json.length).to eq(2)
      end

      it "filters by section with search term" do
        user_session(teacher)
        student1.update(name: "Bob Johnson")
        student2.update(name: "Bob Smith")
        course.enroll_student(student1, section: section1, enrollment_state: "active", allow_multiple_enrollments: true)
        course.enroll_student(student2, section: section2, enrollment_state: "active", allow_multiple_enrollments: true)

        get "users", params: {
          course_id: course.id,
          format: "json",
          include: ["enrollments"],
          section_ids: section1.id.to_s,
          search_term: "bob"
        }
        json = json_parse(response.body)
        expect(response).to be_successful
        expect(json.length).to eq(1)
        expect(json[0]).to include({ "id" => student1.id })
      end
    end

    describe "has_non_collaborative_groups" do
      before :once do
        course.account.settings[:allow_assign_to_differentiation_tags] = { value: true }
        course.account.save!
      end

      let(:diff_tag_category) { course.group_categories.create!(name: "Tag Category", non_collaborative: true) }

      let(:diff_tag) do
        diff_tag_category.groups.create!(context: course, name: "Tag Group", non_collaborative: true)
      end

      it "includes has_non_collaborative_groups for users with the manage_tags_manage permission" do
        diff_tag.add_user(student1)
        user_session(teacher)

        get "users", params: {
          course_id: course.id,
          format: "json",
          enrollment_role: "StudentEnrollment"
        }
        json = json_parse(response.body)
        tagged_user = json.find { |u| u["id"] == student1.id }
        untagged_user = json.find { |u| u["id"] == student2.id }

        expect(tagged_user["has_non_collaborative_groups"]).to be true
        expect(untagged_user["has_non_collaborative_groups"]).to be false
      end

      it "does not include has_non_collaborative_groups for users without the manage_tags_manage permission" do
        course.account.role_overrides.create!(permission: :manage_tags_manage, role: teacher_role, enabled: false)
        user_session(teacher)

        get "users", params: {
          course_id: course.id,
          format: "json",
          enrollment_role: "StudentEnrollment"
        }
        json = json_parse(response.body)

        json.each do |user|
          expect(user).not_to have_key("has_non_collaborative_groups")
        end
      end

      it "ignores deleted group memberships" do
        diff_tag.add_user(student1)
        diff_tag.group_memberships.find_by(user_id: student1.id).update!(workflow_state: "deleted")
        user_session(teacher)

        get "users", params: {
          course_id: course.id,
          format: "json",
          enrollment_role: "StudentEnrollment"
        }
        json = json_parse(response.body)
        tagged_user = json.find { |u| u["id"] == student1.id }

        expect(tagged_user["has_non_collaborative_groups"]).to be false
      end

      it "ignores deleted groups" do
        diff_tag.add_user(student1)
        diff_tag.update!(workflow_state: "deleted")
        user_session(teacher)

        get "users", params: {
          course_id: course.id,
          format: "json",
          enrollment_role: "StudentEnrollment"
        }
        json = json_parse(response.body)
        tagged_user = json.find { |u| u["id"] == student1.id }

        expect(tagged_user["has_non_collaborative_groups"]).to be false
      end

      it "ignores non-collaborative groups from other courses" do
        other_course = Course.create!
        other_category = other_course.group_categories.create!(name: "Other Tags", non_collaborative: true)
        other_tag = other_category.groups.create!(context: other_course, name: "Other Tag", non_collaborative: true)
        other_tag.add_user(student1)
        user_session(teacher)

        get "users", params: {
          course_id: course.id,
          format: "json",
          enrollment_role: "StudentEnrollment"
        }
        json = json_parse(response.body)
        tagged_user = json.find { |u| u["id"] == student1.id }

        expect(tagged_user["has_non_collaborative_groups"]).to be false
      end
    end
  end

  describe "POST update" do
    it "keeps contests private on admin updates" do
      admin = account_admin_user
      course = Course.create!
      user_session(admin)

      post "update", params: { id: course.id,
                               course: { course_visibility: "public", indexed: true } }

      course.reload
      expect(course.is_public).to be_falsey
      expect(course.indexed).to be_falsey
    end

    it "does not allow a teacher without the permission to change visibility" do
      course = Course.create!
      teacher = teacher_in_course(course:, active_all: true).user
      course.account.role_overrides.create!(role: teacher_role, permission: "manage_course_visibility", enabled: false)
      user_session(teacher)

      post "update", params: { id: course.id,
                               course: { course_visibility: "public", indexed: true } }

      course.reload
      expect(course.is_public).not_to be true
      expect(course.indexed).not_to be true
    end

    it "does not allow an account admin without the permission to change visibility" do
      admin = account_admin_user_with_role_changes(role_changes: { "manage_course_visibility" => false })
      course = Course.create!
      user_session(admin)

      post "update", params: { id: course.id,
                               course: { course_visibility: "public", indexed: true } }

      course.reload
      expect(course.is_public).not_to be true
      expect(course.indexed).not_to be true
    end

  end

  describe "POST 'copy_course'" do
    let(:course) { Course.create! }

    before do
      course.wiki_pages.create!(title: "my page")
      user_session(site_admin_user)
    end

    it "copies a course" do
      post "copy_course", params: { course_id: course.id,
                                    course: { name: "copied course", course_code: "copied" } }
      expect(response).to be_redirect
      run_jobs
      new_course = Course.last
      expect(new_course.name).to eq "copied course"
      expect(new_course.wiki_pages.length).to eq 1
      expect(new_course.wiki_pages.first.title).to eq "my page"
    end

    it "does not apply an account's course template" do
      template = course.account.courses.create!(name: "Template Course", template: true)
      template.assignments.create!(title: "my assignment")
      course.account.update!(course_template: template)

      post "copy_course", params: { course_id: course.id,
                                    course: { name: "copied course", course_code: "copied" } }
      expect(response).to be_redirect
      run_jobs
      new_course = Course.last
      expect(new_course.name).to eq "copied course"
      expect(new_course.wiki_pages.length).to eq 1
      expect(new_course.assignments.length).to eq 0
    end
  end

  describe "#re_send_invitations" do
    before :once do
      @notification = Notification.create!(name: "Enrollment Invitation")
      course_factory(active_all: true)
      @user1 = user_with_pseudonym(active_all: true)
      @course.enroll_student(@user1)
    end

    before do
      user_session(@teacher)
    end

    it "only creates one job per course at a time" do
      post "re_send_invitations", params: { course_id: @course.id }
      post "re_send_invitations", params: { course_id: @course.id }

      expect(Delayed::Job.where(tag: "Course#re_send_invitations!").count).to eq 1
    end
  end

  context "accept_enrollment" do
    before do
      allow(RequestCache).to receive(:clear).and_call_original
    end

    it "clears the RequestCache upon accepting an enrollment" do
      student = user_with_pseudonym
      course_with_teacher(active_all: true)
      enrollment = @course.enroll_student(student)
      user_session(student)

      expect(RequestCache).to receive(:clear).exactly(3).times
      post "enrollment_invitation", params: { course_id: @course.id, accept: "1", invitation: enrollment.uuid }
      expect(response).to redirect_to(course_url(@course))
    end
  end

  context "attachments to syllabus body with location tagging" do
    def file_params(atta)
      {
        course_id: @course.id,
        id: atta.id,
        download: 1,
        location: "course_syllabus_#{@course.id}"
      }
    end

    before do
      course_with_teacher_and_student_enrolled
      @account = @course.account
      @unrelated_user = user_factory
      @account.root_account.enable_feature!(:disable_file_verifiers_in_public_syllabus)
      @aa_test_data = AttachmentAssociationsSpecHelper.new(@account, @course)

      @course.syllabus_body = @aa_test_data.base_html
      @course.saving_user = @teacher
      @course.public_syllabus = false
      @course.files_visibility = "course"
      @course.save!

      @old_controller = @controller
      @controller = FilesController.new
    end

    after do
      @controller = @old_controller
    end

    context "with a private syllabus" do
      it "fetches the attachment for an enrolled student" do
        user_session(@student)
        get "show", params: file_params(@aa_test_data.attachment1), format: "json"
        expect(response).to have_http_status(:found)
        expect(response.headers["location"]).to include("download_frd")
      end

      it "fetches the attachment for the teacher" do
        user_session(@teacher)
        get "show", params: file_params(@aa_test_data.attachment1), format: "json"
        expect(response).to have_http_status(:found)
        expect(response.headers["location"]).to include("download_frd")
      end

      it "does not fetch the attachment for an unrelated user" do
        user_session(@unrelated_user)
        get "show", params: file_params(@aa_test_data.attachment1), format: "json"
        expect(response).to have_http_status(:forbidden)
      end

      it "does not fetch the attachment for an anonymous user" do
        remove_user_session
        get "show", params: file_params(@aa_test_data.attachment1), format: "json"
        expect(response).to have_http_status(:unauthorized)
      end
    end

    context "with a public syllabus" do
      before do
        @course.public_syllabus = true
        @course.save!
      end

      context "for attached files" do
        it "fetches the attachment for unrelated user" do
          user_session(@unrelated_user)
          get "show", params: file_params(@aa_test_data.attachment1), format: "json"
          expect(response).to have_http_status(:found)
          expect(response.headers["location"]).to include("download_frd")
        end

        it "fetches the attachment for anonymous users" do
          remove_user_session
          get "show", params: file_params(@aa_test_data.attachment1), format: "json"
          expect(response).to have_http_status(:found)
          expect(response.headers["location"]).to include("download_frd")
        end
      end

      context "for unrelated attachments" do
        it "does not fetch unrelated attachment for unrelated user" do
          user_session(@unrelated_user)
          get "show", params: file_params(@aa_test_data.attachment2), format: "json"
          expect(response).to have_http_status(:forbidden)
        end

        it "does not fetch unrelated attachment for anonymous" do
          remove_user_session
          get "show", params: file_params(@aa_test_data.attachment2), format: "json"
          expect(response).to have_http_status(:unauthorized)
        end
      end
    end
  end

  describe "#restore_version" do
    before :once do
      course_with_teacher(active_all: true)
      @account = @course.account
      @account.enable_feature!(:syllabus_versioning)
      @account.enable_feature!(:allow_attachment_association_creation)
      @account.enable_feature!(:file_association_access)
    end

    before do
      user_session(@teacher)
    end

    it "requires syllabus_versioning feature flag" do
      @account.disable_feature!(:syllabus_versioning)
      post "restore_version", params: { course_id: @course.id, version_id: 1 }
      expect(response).to have_http_status(:not_found)
    end

    it "requires manage_course_content_edit permission" do
      student_in_course(course: @course, active_all: true)
      user_session(@student)
      post "restore_version", params: { course_id: @course.id, version_id: 1 }
      expect(response).to have_http_status(:unauthorized)
    end

    it "restores a previous syllabus version" do
      @course.update!(syllabus_body: "<p>Original content</p>")
      version_1 = @course.versions.last.number

      @course.update!(syllabus_body: "<p>Updated content</p>")

      post "restore_version", params: { course_id: @course.id, version_id: version_1 }, format: :json
      expect(response).to be_successful

      @course.reload
      expect(@course.syllabus_body).to include("Original content")
    end

    it "restores syllabus with images and creates attachment associations" do
      attachment_model(context: @course)
      syllabus_with_image = "<p><img src=\"/courses/#{@course.id}/files/#{@attachment.id}/preview\"></p>"

      @course.saving_user = @teacher
      @course.update!(syllabus_body: syllabus_with_image)
      version_with_image = @course.versions.last.number

      @course.saving_user = @teacher
      @course.update!(syllabus_body: "<p>No images here</p>")

      expect do
        post "restore_version", params: { course_id: @course.id, version_id: version_with_image }, format: :json
      end.not_to raise_error

      expect(response).to be_successful
      @course.reload
      expect(@course.syllabus_body).to include("files/#{@attachment.id}")
      expect(@course.attachment_associations.where(context_concern: "syllabus_body").pluck(:attachment_id)).to include(@attachment.id)
    end

    it "sets the saving_user for attachment association tracking" do
      attachment_model(context: @course)
      syllabus_with_image = "<p><img src=\"/courses/#{@course.id}/files/#{@attachment.id}/preview\"></p>"

      @course.saving_user = @teacher
      @course.update!(syllabus_body: syllabus_with_image)
      version_with_image = @course.versions.last.number

      @course.saving_user = @teacher
      @course.update!(syllabus_body: "<p>No images</p>")

      post "restore_version", params: { course_id: @course.id, version_id: version_with_image }, format: :json

      expect(response).to be_successful
      association = @course.attachment_associations.where(context_concern: "syllabus_body", attachment_id: @attachment.id).first
      expect(association).not_to be_nil
      expect(association.user_id).to eq(@teacher.id)
    end

    it "returns error for non-existent version" do
      post "restore_version", params: { course_id: @course.id, version_id: 999 }, format: :json
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "POST #create" do
    let(:root_account) { Account.default }
    let(:mcc_account) { root_account.manually_created_courses_account }
    let(:other_subaccount) { root_account.sub_accounts.create!(name: "Other Subaccount") }
    let(:admin_user) { account_admin_user(account: root_account) }
    let(:teacher_user) { user_factory(active_all: true) }
    let(:designer_user) { user_factory(active_all: true) }
    let(:student_user) { user_factory(active_all: true) }

    before do
      root_course = course_factory(account: root_account)
      root_course.enroll_teacher(teacher_user, enrollment_state: "active")
      root_course.enroll_designer(designer_user, enrollment_state: "active")
      root_course.enroll_student(student_user, enrollment_state: "active")

      mcc_course = course_factory(account: mcc_account)
      mcc_course.enroll_teacher(teacher_user, enrollment_state: "active")
      mcc_course.enroll_designer(designer_user, enrollment_state: "active")
      mcc_course.enroll_student(student_user, enrollment_state: "active")

      other_course = course_factory(account: other_subaccount)
      other_course.enroll_teacher(teacher_user, enrollment_state: "active")
      other_course.enroll_designer(designer_user, enrollment_state: "active")
      other_course.enroll_student(student_user, enrollment_state: "active")
    end

    context "when teachers_can_create_courses is disabled" do
      before do
        root_account.settings[:teachers_can_create_courses] = false
        root_account.save!
      end

      context "creating in root account" do
        it "allows admin to create course" do
          user_session(admin_user)
          post :create, params: { account_id: root_account.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_successful
        end

        it "does not allow teacher to create course" do
          user_session(teacher_user)
          post :create, params: { account_id: root_account.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_forbidden
        end

        it "does not allow designer to create course" do
          user_session(designer_user)
          post :create, params: { account_id: root_account.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_forbidden
        end

        it "does not allow student to create course" do
          user_session(student_user)
          post :create, params: { account_id: root_account.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_forbidden
        end
      end

      context "creating in other subaccount" do
        it "allows admin to create course" do
          user_session(admin_user)
          post :create, params: { account_id: other_subaccount.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_successful
        end

        it "does not allow teacher to create course" do
          user_session(teacher_user)
          post :create, params: { account_id: other_subaccount.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_forbidden
        end

        it "does not allow designer to create course" do
          user_session(designer_user)
          post :create, params: { account_id: other_subaccount.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_forbidden
        end

        it "does not allow student to create course" do
          user_session(student_user)
          post :create, params: { account_id: other_subaccount.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_forbidden
        end
      end
    end

    context "when teachers_can_create_courses is enabled and they can create anywhere" do
      before do
        root_account.settings[:teachers_can_create_courses] = true
        root_account.settings[:teachers_can_create_courses_anywhere] = true
        root_account.save!
      end

      context "creating in root account" do
        it "allows admin to create course" do
          user_session(admin_user)
          post :create, params: { account_id: root_account.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_successful
        end

        it "allows teacher to create course" do
          user_session(teacher_user)
          post :create, params: { account_id: root_account.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_successful
        end

        it "allows designer to create course" do
          user_session(designer_user)
          post :create, params: { account_id: root_account.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_successful
        end

        it "does not allow student to create course" do
          user_session(student_user)
          post :create, params: { account_id: root_account.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_forbidden
        end
      end

      context "creating in other subaccount" do
        it "allows admin to create course" do
          user_session(admin_user)
          post :create, params: { account_id: other_subaccount.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_successful
        end

        it "allows teacher to create course" do
          user_session(teacher_user)
          post :create, params: { account_id: other_subaccount.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_successful
        end

        it "allows designer to create course" do
          user_session(designer_user)
          post :create, params: { account_id: other_subaccount.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_successful
        end

        it "does not allow student to create course" do
          user_session(student_user)
          post :create, params: { account_id: other_subaccount.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_forbidden
        end
      end
    end

    context "when teachers_can_create_courses is enabled but restricted to manually created courses subaccount" do
      before do
        root_account.settings[:teachers_can_create_courses] = true
        root_account.settings[:teachers_can_create_courses_anywhere] = false
        root_account.save!
      end

      context "creating in root account" do
        it "allows admin to create course" do
          user_session(admin_user)
          post :create, params: { account_id: root_account.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_successful
        end

        context "with mcc_specific_error_message feature flag enabled" do
          before do
            Account.site_admin.enable_feature!(:mcc_specific_error_message)
          end

          it "does not allow teacher to create course and returns manually_created_courses_subaccount_error" do
            user_session(teacher_user)
            post :create, params: { account_id: root_account.id, course: { name: "Test Course" }, format: :json }
            expect(response).to be_unauthorized
            json = response.parsed_body
            expect(json["error"]).to eq("manually_created_courses_subaccount_error")
          end

          it "does not allow designer to create course and returns manually_created_courses_subaccount_error" do
            user_session(designer_user)
            post :create, params: { account_id: root_account.id, course: { name: "Test Course" }, format: :json }
            expect(response).to be_unauthorized
            json = response.parsed_body
            expect(json["error"]).to eq("manually_created_courses_subaccount_error")
          end
        end

        context "with mcc_specific_error_message feature flag disabled" do
          it "does not allow teacher to create course" do
            user_session(teacher_user)
            post :create, params: { account_id: root_account.id, course: { name: "Test Course" }, format: :json }
            expect(response).to be_unauthorized
          end

          it "does not allow designer to create course" do
            user_session(designer_user)
            post :create, params: { account_id: root_account.id, course: { name: "Test Course" }, format: :json }
            expect(response).to be_unauthorized
          end
        end

        it "does not allow student to create course" do
          user_session(student_user)
          post :create, params: { account_id: root_account.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_forbidden
        end
      end

      context "creating in non-manually created courses subaccount" do
        it "allows admin to create course" do
          user_session(admin_user)
          post :create, params: { account_id: other_subaccount.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_successful
        end

        context "with mcc_specific_error_message feature flag enabled" do
          before do
            Account.site_admin.enable_feature!(:mcc_specific_error_message)
          end

          it "does not allow teacher to create course and returns manually_created_courses_subaccount_error" do
            user_session(teacher_user)
            post :create, params: { account_id: other_subaccount.id, course: { name: "Test Course" }, format: :json }
            expect(response).to be_unauthorized
            json = response.parsed_body
            expect(json["error"]).to eq("manually_created_courses_subaccount_error")
          end

          it "does not allow designer to create course and returns manually_created_courses_subaccount_error" do
            user_session(designer_user)
            post :create, params: { account_id: other_subaccount.id, course: { name: "Test Course" }, format: :json }
            expect(response).to be_unauthorized
            json = response.parsed_body
            expect(json["error"]).to eq("manually_created_courses_subaccount_error")
          end
        end

        context "with mcc_specific_error_message feature flag disabled" do
          it "does not allow teacher to create course and returns unauthorized" do
            user_session(teacher_user)
            post :create, params: { account_id: other_subaccount.id, course: { name: "Test Course" }, format: :json }
            expect(response).to be_unauthorized
          end

          it "does not allow designer to create course and returns unauthorized" do
            user_session(designer_user)
            post :create, params: { account_id: other_subaccount.id, course: { name: "Test Course" }, format: :json }
            expect(response).to be_unauthorized
          end
        end

        it "does not allow student to create course" do
          user_session(student_user)
          post :create, params: { account_id: other_subaccount.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_forbidden
        end
      end

      context "creating in manually created courses subaccount" do
        it "allows admin to create course" do
          user_session(admin_user)
          post :create, params: { account_id: mcc_account.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_successful
        end

        it "allows teacher to create course" do
          user_session(teacher_user)
          post :create, params: { account_id: mcc_account.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_successful
        end

        it "allows designer to create course" do
          user_session(designer_user)
          post :create, params: { account_id: mcc_account.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_successful
        end

        it "does not allow student to create course" do
          user_session(student_user)
          post :create, params: { account_id: mcc_account.id, course: { name: "Test Course" }, format: :json }
          expect(response).to be_forbidden
        end
      end
    end
  end

  describe "PUT update_nav" do
    before :once do
      course_with_teacher(active_all: true)
    end

    it "calls NavMenuLinkTabs.sync_course_links_with_tabs and saves course" do
      user_session(@teacher)
      tabs_json = [
        { id: "assignments", label: "Assignments" },
        { id: "pages", label: "Pages", hidden: true }
      ].to_json

      processed_tabs = [
        { "id" => "assignments", "label" => "Assignments" },
        { "id" => "pages", "label" => "Pages", "hidden" => true }
      ]

      expect(NavMenuLinkTabs).to receive(:sync_course_links_with_tabs)
        .with(
          course: @course,
          tabs: [
            { "id" => "assignments", "label" => "Assignments" },
            { "id" => "pages", "label" => "Pages", "hidden" => true }
          ],
          can_manage_links: false,
          request_host: "test.host",
          request_port: 80
        )
        .and_return(processed_tabs)

      put :update_nav, params: { course_id: @course.id, tabs_json: }

      expect(response).to be_redirect
      @course.reload
      expect(@course.tab_configuration).to eq(processed_tabs)
    end

    it "requires update permission" do
      student_in_course(active_all: true)
      user_session(@student)

      tabs_json = [{ id: "assignments", label: "Assignments" }].to_json

      put :update_nav, params: { course_id: @course.id, tabs_json: }

      expect(response).to be_unauthorized
    end

    context "with manage_nav_menu_links permission" do
      it "passes can_manage_links: true when user has permission" do
        user_session(@teacher)
        @course.root_account.enable_feature!(:nav_menu_links)

        # Grant the permission
        role = @teacher.enrollments.first.role
        @course.root_account.role_overrides.create!(permission: :manage_nav_menu_links, role:, enabled: true)

        tabs_json = [
          { id: "assignments" },
          { href: "nav_menu_link_url", args: ["https://example.com"], label: "New Link" }
        ].to_json

        expect(NavMenuLinkTabs).to receive(:sync_course_links_with_tabs)
          .with(hash_including(can_manage_links: true))
          .and_call_original

        put :update_nav, params: { course_id: @course.id, tabs_json: }

        expect(response).to be_redirect
      end

      it "passes can_manage_links: false when user lacks permission" do
        user_session(@teacher)
        @course.root_account.enable_feature!(:nav_menu_links)

        # Permission is not granted (default is false)

        tabs_json = [{ id: "assignments" }].to_json

        expect(NavMenuLinkTabs).to receive(:sync_course_links_with_tabs)
          .with(hash_including(can_manage_links: false))
          .and_call_original

        put :update_nav, params: { course_id: @course.id, tabs_json: }

        expect(response).to be_redirect
      end
    end

    context "the course_navigation_and_feature_options_permissions feature flag is enabled" do
      before :once do
        @course.root_account.enable_feature!(:course_navigation_and_feature_options_permissions)
        course_with_teacher(active_all: true)
      end

      it "calls NavMenuLinkTabs.sync_course_links_with_tabs and saves course" do
        user_session(@teacher)
        @course.root_account.role_overrides.create!(permission: :manage_course_navigation, enabled: true, role: teacher_role)

        tabs_json = [
          { id: "assignments", label: "Assignments" },
          { id: "pages", label: "Pages", hidden: true }
        ].to_json

        processed_tabs = [
          { "id" => "assignments", "label" => "Assignments" },
          { "id" => "pages", "label" => "Pages", "hidden" => true }
        ]

        expect(NavMenuLinkTabs).to receive(:sync_course_links_with_tabs)
          .with(
            course: @course,
            tabs: [
              { "id" => "assignments", "label" => "Assignments" },
              { "id" => "pages", "label" => "Pages", "hidden" => true }
            ],
            can_manage_links: false,
            request_host: "test.host",
            request_port: 80
          )
          .and_return(processed_tabs)

        put :update_nav, params: { course_id: @course.id, tabs_json: }

        expect(response).to be_redirect
        @course.reload
        expect(@course.tab_configuration).to eq(processed_tabs)
      end

      it "returns a 401 unauthorized when the permission is disabled" do
        user_session(@teacher)
        @course.root_account.role_overrides.create!(permission: :manage_course_navigation, enabled: false, role: teacher_role)
        put :update_nav, params: { course_id: @course.id, tabs_json: {} }
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end
end
