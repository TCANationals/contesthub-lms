# frozen_string_literal: true

#
# Copyright (C) 2015 - present Instructure, Inc.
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

describe SpeedGrader::Assignment do
  before :once do
    course_with_teacher(active_all: true)
    student_in_course(active_all: true, user_name: "some user")
  end

  context "create and publish a course with 2 students" do
    let_once(:first_student) do
      course_with_student(course: @course)
      @student
    end
    let_once(:second_student) do
      course_with_student(course: @course)
      @student
    end
    let_once(:teacher) do
      course_with_teacher(course: @course)
      @teacher
    end

    context "add students to the group" do
      let(:category) { @course.group_categories.create! name: "Group Set" }
      let(:assignment) do
        @course.assignments.create!(
          group_category_id: category.id,
          grade_group_students_individually: false,
          submission_types: %w[text_entry]
        )
      end
      let(:homework_params) do
        {
          submission_type: "online_text_entry",
          body: "blah",
          comment: "a group comment during submission from first student",
          group_comment: true
        }.freeze
      end
      let(:comment_two_to_group_params) do
        {
          comment: "a group comment from first student",
          user_id: first_student.id,
          group_comment: true
        }.freeze
      end
      let(:comment_three_to_group_params) do
        {
          comment: "a group comment from second student",
          user_id: second_student.id,
          group_comment: true
        }.freeze
      end
      let(:comment_four_private_params) do
        {
          comment: "a private comment from first student",
          user_id: first_student.id,
        }.freeze
      end
      let(:comment_five_private_params) do
        {
          comment: "a private comment from second student",
          user_id: second_student.id,
        }.freeze
      end
      let(:comment_six_to_group_params) do
        {
          comment: "a group comment from teacher",
          user_id: teacher.id,
          group_comment: true
        }.freeze
      end
      let(:comment_seven_private_params) do
        {
          comment: "a private comment from teacher",
          user_id: teacher.id,
        }.freeze
      end

      before do
        group = category.groups.create!(name: "a group", context: @course)
        group.add_user(first_student)
        group.add_user(second_student)
        assignment.submit_homework(first_student, homework_params.dup)
        assignment.update_submission(first_student, comment_two_to_group_params.dup)
        assignment.update_submission(first_student, comment_three_to_group_params.dup)
        assignment.update_submission(first_student, comment_four_private_params.dup)
        assignment.update_submission(first_student, comment_five_private_params.dup)
        assignment.update_submission(first_student, comment_six_to_group_params.dup)
        assignment.update_submission(first_student, comment_seven_private_params.dup)
      end

      describe "only shows group comments" do
        subject { @comments }

        before do
          json = SpeedGrader::Assignment.new(assignment, teacher).json
          student_a_submission = json.fetch(:submissions).find { |s| s[:user_id] == first_student.id.to_s }
          @comments = student_a_submission.fetch(:submission_comments).map do |comment|
            comment.slice(:author_id, :comment)
          end
        end

        it do
          expect(subject).to include({ "author_id" => first_student.id.to_s, "comment" => homework_params.fetch(:comment) })
        end

        it do
          expect(subject).to include({
                                       "author_id" => comment_two_to_group_params.fetch(:user_id).to_s,
                                       "comment" => comment_two_to_group_params.fetch(:comment)
                                     })
        end

        it do
          expect(subject).to include({
                                       "author_id" => comment_three_to_group_params.fetch(:user_id).to_s,
                                       "comment" => comment_three_to_group_params.fetch(:comment)
                                     })
        end

        it do
          expect(subject).to include({
                                       "author_id" => comment_six_to_group_params.fetch(:user_id).to_s,
                                       "comment" => comment_six_to_group_params.fetch(:comment)
                                     })
        end

        it do
          expect(subject).not_to include({
                                           "author_id" => comment_four_private_params.fetch(:user_id).to_s,
                                           "comment" => comment_four_private_params.fetch(:comment)
                                         })
        end

        it do
          expect(subject).not_to include({
                                           "author_id" => comment_five_private_params.fetch(:user_id).to_s,
                                           "comment" => comment_five_private_params.fetch(:comment)
                                         })
        end

        it do
          expect(subject).not_to include({
                                           "author_id" => comment_seven_private_params.fetch(:user_id).to_s,
                                           "comment" => comment_seven_private_params.fetch(:comment)
                                         })
        end
      end
    end
  end

  it "includes comments' created_at" do
    assignment_model(course: @course)
    @assignment.submit_homework(@student, { submission_type: "online_text_entry", body: "blah" })
    @submission = @assignment.submissions.first
    @comment = @submission.add_comment(comment: "comment")
    json = SpeedGrader::Assignment.new(@assignment, @teacher).json
    expect(json[:submissions].first[:submission_comments].first[:created_at].to_i).to eql @comment.created_at.to_i
  end

  context "rubric association" do
    before(:once) do
      @assignment = assignment_model(course: @course)
    end

    let(:json) { SpeedGrader::Assignment.new(@assignment, @teacher).json }

    it "does not include rubric_association when one does not exist" do
      expect(json).not_to have_key "rubric_association"
    end

    it "does not include rubric_association when one exists but it is not active" do
      rubric = rubric_model
      association = rubric.associate_with(@assignment, @course, purpose: "grading", use_for_grading: true)
      association.destroy
      expect(json).not_to have_key "rubric_association"
    end

    it "includes a rubric_association when one exists and is active" do
      rubric = rubric_model
      association = rubric.associate_with(@assignment, @course, purpose: "grading", use_for_grading: true)
      expect(json.dig("rubric_association", "id")).to eq association.id.to_s
    end
  end

  context "students and active course sections" do
    before(:once) do
      @course = course_factory(active_course: true)
      @teacher, @student1, @student2 = (1..3).map { User.create }
      @assignment = Assignment.create!(title: "title", context: @course, only_visible_to_overrides: true)
      @course.enroll_teacher(@teacher)
      @course.enroll_student(@student2, enrollment_state: "active")
      @section1 = @course.course_sections.create!(name: "test section 1")
      @section2 = @course.course_sections.create!(name: "test section 2")
      student_in_section(@section1, user: @student1)
      create_section_override_for_assignment(@assignment, { course_section: @section1 })
    end

    it "includes only students and sections with overrides for differentiated assignments" do
      json = SpeedGrader::Assignment.new(@assignment, @teacher).json

      expect(json[:context][:students].pluck(:id)).to include(@student1.id.to_s)
      expect(json[:context][:students].pluck(:id)).not_to include(@student2.id.to_s)
      expect(json[:context][:active_course_sections].pluck(:id)).to include(@section1.id.to_s)
      expect(json[:context][:active_course_sections].pluck(:id)).not_to include(@section2.id.to_s)
    end

    it "sorts student view students last" do
      test_student = @course.student_view_student
      json = SpeedGrader::Assignment.new(@assignment, @teacher).json
      expect(json[:context][:students].last[:id]).to eq(test_student.id.to_s)
    end

    it "keeps the original order of real students when placing student view students last" do
      x_user = User.create!(name: "XÆA-12")
      @course.enroll_student(x_user, enrollment_state: "active", section: @section1)
      a_user = User.create!(name: "Aardvark")
      @course.enroll_student(a_user, enrollment_state: "active", section: @section1)
      test_student = @course.student_view_student
      json = SpeedGrader::Assignment.new(@assignment, @teacher).json
      students = json.dig(:context, :students)

      aggregate_failures do
        expect(students.first["name"]).to eq("Aardvark")
        expect(students.second["name"]).to eq("User")
        expect(students.third["name"]).to eq("XÆA-12")
        expect(students.fourth["name"]).to eq(test_student.name)
      end
    end

    it "includes all students when is only_visible_to_overrides false" do
      @assignment.only_visible_to_overrides = false
      @assignment.save!
      json = SpeedGrader::Assignment.new(@assignment, @teacher).json

      expect(json[:context][:students].pluck(:id)).to include(@student1.id.to_s)
      expect(json[:context][:students].pluck(:id)).to include(@student2.id.to_s)
      expect(json[:context][:active_course_sections].pluck(:id)).to include(@section1.id.to_s)
      expect(json[:context][:active_course_sections].pluck(:id)).to include(@section2.id.to_s)
    end
  end

  context "with submissions" do
    let(:now) { Time.zone.now }

    before do
      section_1 = @course.course_sections.create!(name: "Section one")
      section_2 = @course.course_sections.create!(name: "Section two")

      @assignment = @course.assignments.create!(title: "Shared deadline", due_at: 2.days.ago(now))

      @student_1 = user_with_pseudonym(active_all: true, username: "student1@example.com")
      @student_2 = user_with_pseudonym(active_all: true, username: "student2@example.com")

      @course.enroll_student(@student_1, section: section_1).accept!
      @course.enroll_student(@student_2, section: section_2).accept!

      o1 = @assignment.assignment_overrides.build
      o1.set = section_1
      o1.save!

      o2 = @assignment.assignment_overrides.build
      o2.set = section_2
      o2.save!

      @assignment.submit_homework(@student_1, submission_type: "online_text_entry", body: "blah")
      @assignment.submit_homework(@student_2, submission_type: "online_text_entry", body: "blah")
    end

    it "loads the current grading revision with a manual override" do
      @assignment.grade_student(@student_1, grader: @teacher, score: 7)
      json = SpeedGrader::Assignment.new(@assignment, @teacher).json
      entry = json[:submissions].find { |sub| sub["user_id"] == @student_1.id.to_s }
      expect(entry.fetch("grading_revision")).to eq(@assignment.submissions.find_by!(user: @student_1).grading_revision)
    end

    describe "has_postable_comments" do
      before do
        @assignment.ensure_post_policy(post_manually: true)
      end

      it "is true when submission is unposted and hidden comments exist" do
        student1_sub = @assignment.submissions.find_by!(user: @student_1)
        student1_sub.add_comment(author: @teacher, comment: "good job!", hidden: true)
        json = SpeedGrader::Assignment.new(@assignment, @teacher).json
        submission_json = json[:submissions].find { |sub| sub["user_id"] == student1_sub.user_id.to_s }
        expect(submission_json["has_postable_comments"]).to be true
      end

      it "is false when submission is unposted and only non-hidden comments exist" do
        student1_sub = @assignment.submissions.find_by!(user: @student_1)
        student1_sub.add_comment(author: @student1, comment: "good job!", hidden: false)
        json = SpeedGrader::Assignment.new(@assignment, @teacher).json
        submission_json = json[:submissions].find { |sub| sub["user_id"] == student1_sub.user_id.to_s }
        expect(submission_json["has_postable_comments"]).to be false
      end

      it "is false when submission is unposted and only draft comments exist" do
        student1_sub = @assignment.submissions.find_by!(user: @student_1)
        student1_sub.add_comment(
          author: @teacher,
          comment: "conspiratorial draft comment",
          hidden: true,
          draft_comment: true
        )
        json = SpeedGrader::Assignment.new(@assignment, @teacher).json
        submission_json = json[:submissions].find { |sub| sub["user_id"] == student1_sub.user_id.to_s }
        expect(submission_json["has_postable_comments"]).to be false
      end
    end

    it "returns submission lateness" do
      json = SpeedGrader::Assignment.new(@assignment, @teacher).json
      json[:submissions].each do |submission|
        user = [@student_1, @student_2].detect { |s| s.id.to_s == submission[:user_id] }
        if submission[:workflow_state] == "submitted"
          expect(submission[:late]).to eq user.submissions.first.late?
        end
      end
    end

    it "returns grading_period_id on submissions" do
      group = @course.root_account.grading_period_groups.create!
      group.enrollment_terms << @course.enrollment_term
      period = group.grading_periods.create!(
        title: "A Grading Period",
        start_date: now - 2.months,
        end_date: now + 2.months
      )
      json = SpeedGrader::Assignment.new(@assignment, @teacher).json
      submission = json[:submissions].first
      expect(submission.fetch("grading_period_id")).to eq period.id.to_s
    end

    context "private document previews" do
      let(:course) { student_in_course(active_all: true).course }
      let(:assignment) { assignment_model(course:) }
      let(:attachment) { pdf_attachment_model(context: @student) }
      let(:json) { SpeedGrader::Assignment.new(assignment, @teacher).json }
      let(:sub) do
        json[:submissions].find do |submission|
          submission[:submission_history][0][:submission][:versioned_attachments].any?
        end
      end
      let(:versioned_attachments) { sub[:submission_history][0][:submission][:versioned_attachments] }
      let(:document_preview_url) { versioned_attachments.first.dig(:attachment, :document_preview_url) }

      it "includes the submission and attempt without an external URL" do
        submission = assignment.submit_homework(@student, attachments: [attachment])

        url = URI.parse(document_preview_url)
        expect(url.host).to be_nil
        expect(url.path).to eq("/private_documents/#{submission.versioned_attachments.first.id}")
        expect(URI.decode_www_form(url.query).to_h).to eq("submission_id" => submission.id.to_s, "attempt" => submission.attempt.to_s)
      end
    end

    it "includes submission missing status in each submission history version" do
      json = SpeedGrader::Assignment.new(@assignment, @teacher).json
      json[:submissions].each do |submission|
        user = [@student_1, @student_2].detect { |s| s.id.to_s == submission[:user_id] }
        next unless user

        submission[:submission_history].each_with_index do |version, idx|
          expect(version[:submission][:missing]).to eq user.submissions.first.submission_history[idx].missing?
        end
      end
    end

    it "includes submission late status in each submission history version" do
      json = SpeedGrader::Assignment.new(@assignment, @teacher).json
      json[:submissions].each do |submission|
        user = [@student_1, @student_2].detect { |s| s.id.to_s == submission[:user_id] }
        next unless user

        submission[:submission_history].each_with_index do |version, idx|
          expect(version[:submission][:late]).to eq user.submissions.first.submission_history[idx].late?
        end
      end
    end

    it "includes submission entered_score and entered_grade in each submission history version" do
      json = SpeedGrader::Assignment.new(@assignment, @teacher).json
      json[:submissions].each do |submission|
        user = [@student_1, @student_2].detect { |s| s.id.to_s == submission[:user_id] }
        next unless user

        submission[:submission_history].each_with_index do |version, idx|
          submission_version = user.submissions.first.submission_history[idx]
          expect(version[:submission][:entered_score]).to eq submission_version.entered_score
          expect(version[:submission][:entered_grade]).to eq submission_version.entered_grade
        end
      end
    end

    describe "submission posting" do
      let(:submission_json) do
        json = SpeedGrader::Assignment.new(@assignment, @teacher).json
        json[:submissions].detect { |submission| submission[:user_id] == @student_1.id.to_s }
      end

      it "includes the submission's posted-at date in the posted_at field" do
        posted_at_time = 1.day.ago
        @assignment.submission_for_student(@student_1).update!(posted_at: posted_at_time)
        expect(submission_json["posted_at"]).to eq posted_at_time
      end

      it "includes nil for the posted_at field if the submission is not posted" do
        expect(submission_json["posted_at"]).to be_nil
      end
    end

    describe "custom grade statuses" do
      let(:submission_json) do
        json = SpeedGrader::Assignment.new(@assignment, @teacher).json
        json[:submissions].detect { |submission| submission[:user_id] == @student_1.id.to_s }
      end

      let(:custom_grade_status) { CustomGradeStatus.create!(name: "custom", color: "#000000", root_account_id: @course.root_account_id, created_by: @teacher) }

      it "includes the submission's custom grade status in the custom_grade field when the feature flag is enabled" do
        Account.site_admin.enable_feature!(:custom_gradebook_statuses)
        @assignment.submission_for_student(@student_1).update!(custom_grade_status:)
        expect(submission_json["custom_grade_status_id"]).to eq custom_grade_status.id.to_s
      end

      it "includes nil for the custom_grade field if the submission does not have a custom grade status" do
        Account.site_admin.enable_feature!(:custom_gradebook_statuses)
        expect(submission_json["custom_grade_status_id"]).to be_nil
      end

      it "does not include the custom grade status in the custom_grade field when the feature flag is disabled" do
        Account.site_admin.disable_feature!(:custom_gradebook_statuses)
        @assignment.submission_for_student(@student_1).update!(custom_grade_status:)
        expect(submission_json["custom_grade_status_id"]).to be_nil
      end
    end

    describe "attachment JSON" do
      let(:viewed_at_time) { Time.zone.now }

      let(:course) { Course.create! }
      let(:assignment) { course.assignments.create!(title: "test", points_possible: 10) }
      let(:student) { course_with_student(course:).user }
      let(:teacher) { course_with_teacher(course:).user }
      let(:attachment) do
        student.attachments.create!(uploaded_data: stub_png_data, filename: "file.png", viewed_at: viewed_at_time)
      end

      before do
        assignment.submit_homework(student, attachments: [attachment])
      end

      it "includes redo_request field" do
        json = SpeedGrader::Assignment.new(assignment, teacher).json
        expect(json.dig("submissions", 0)).to have_key :redo_request
      end

      it "includes the viewed_at field" do
        json = SpeedGrader::Assignment.new(assignment, teacher).json
        submission_json = json.dig(:submissions, 0, :submission_history, 0, :submission)
        attachment_json = submission_json.dig(:versioned_attachments, 0, :attachment)
        expect(attachment_json.fetch(:viewed_at)).to eq viewed_at_time
      end
    end
  end

  describe "N+1 query prevention for attachment associations" do
    it "preloads last_attachment_upload_status and folder to prevent N+1 queries" do
      assignment = @course.assignments.create!(
        title: "Test Assignment",
        submission_types: ["online_upload"]
      )

      # Create 3 students
      students = Array.new(10) do |i|
        student = user_factory(active_all: true, name: "Student #{i}")
        @course.enroll_student(student, enrollment_state: "active")
        student
      end

      # Each student submits with multiple attachments and versions
      students.each do |student|
        folder = Folder.root_folders(student).first

        # Create 3 attachments with upload statuses
        attachments = Array.new(3) do |j|
          att = student.attachments.create!(
            uploaded_data: dummy_io,
            filename: "file_#{j}.pdf",
            display_name: "file_#{j}.pdf",
            context: student,
            folder:
          )

          # Add upload status to some attachments
          if j.even?
            AttachmentUploadStatus.create!(
              attachment: att,
              error: "test error"
            )
          end

          att
        end

        # Submit with attachments
        assignment.submit_homework(
          student,
          submission_type: "online_upload",
          attachments:
        )
      end

      # Count queries during JSON generation
      upload_status_query_count = 0
      folder_query_count = 0

      subscription = ActiveSupport::Notifications.subscribe("sql.active_record") do |*args|
        event = ActiveSupport::Notifications::Event.new(*args)
        sql = event.payload[:sql]

        # Count attachment_upload_statuses queries
        if sql.match?(/SELECT.*FROM.*attachment_upload_statuses/i)
          upload_status_query_count += 1
        end

        # Count folders queries
        if sql.match?(/SELECT.*FROM.*folders/i)
          folder_query_count += 1
        end
      end

      # Generate JSON (this is where N+1 would occur)
      SpeedGrader::Assignment.new(assignment, @teacher).json

      ActiveSupport::Notifications.unsubscribe(subscription)

      # With preloading: should be 2 queries each (1 for current submissions + 1 for history)
      # Without preloading: would be N queries per attachment (one for each attachment)
      expect(upload_status_query_count).to eq(2),
                                           "Expected 2 upload_status queries but got #{upload_status_query_count}. This indicates an N+1 query problem."

      expect(folder_query_count).to eq(2),
                                    "Expected 2 folder queries but got #{folder_query_count}. This indicates an N+1 query problem."
    end
  end

  it "includes inline view pingback url for files" do
    assignment = @course.assignments.create! submission_types: ["online_upload"]
    attachment = @student.attachments.create! uploaded_data: dummy_io, filename: "doc.doc", display_name: "doc.doc", context: @student
    assignment.submit_homework @student, submission_type: :online_upload, attachments: [attachment]
    json = SpeedGrader::Assignment.new(assignment, @teacher).json
    attachment_json = json["submissions"][0]["submission_history"][0]["submission"]["versioned_attachments"][0]["attachment"]
    expect(attachment_json["view_inline_ping_url"]).to match %r{/assignments/#{assignment.id}/files/#{attachment.id}/inline_view\z}
  end

  context "course is soft concluded" do
    before :once do
      course_with_teacher(active_all: true)
      @student1 = User.create!
      @student2 = User.create!
      @course.enroll_student(@student1, enrollment_state: "active")
      @course.enroll_student(@student2, enrollment_state: "active")
      assignment_model(course: @course)
      @teacher.preferences[:gradebook_settings] = {}
      @teacher.preferences[:gradebook_settings][@course.global_id] = {
        "show_concluded_enrollments" => "false"
      }
    end

    it "does not include concluded students when user preference is to not include" do
      Enrollment.find_by(user: @student1).conclude
      @course.update!(conclude_at: 1.day.ago, start_at: 2.days.ago)
      json = SpeedGrader::Assignment.new(@assignment, @teacher).json
      expect(json[:context][:students].count).to be 1
    end

    it "includes concluded when user preference is to include" do
      @teacher.preferences[:gradebook_settings][@course.global_id]["show_concluded_enrollments"] = "true"
      Enrollment.find_by(user: @student1).conclude
      @course.update!(conclude_at: 1.day.ago, start_at: 2.days.ago)
      json = SpeedGrader::Assignment.new(@assignment, @teacher).json
      expect(json[:context][:students].count).to be 2
    end
  end

  context "group assignments" do
    before :once do
      @teacher = course_with_teacher(active_all: true).user
      @group_category = @course.group_categories.create!(name: "Group Set")
      @first_group = @group_category.groups.create!(name: "Group 1", context: @course)
      @second_group = @group_category.groups.create!(name: "Group 2", context: @course)
      @groups = [@first_group, @second_group]
      students = create_users_in_course(@course, 6, return_type: :record)
      students.each_with_index do |student, index|
        @groups.fetch(index % @groups.size).add_user(student)
      end
    end

    context "given an assignment" do
      before(:once) do
        @assignment = @course.assignments.create!
      end

      it "is not in group mode for non-group assignments" do
        @assignment.submit_homework(@student, { submission_type: "online_text_entry", body: "blah" })
        json = SpeedGrader::Assignment.new(@assignment, @teacher).json
        expect(json["GROUP_GRADING_MODE"]).to be false
      end

      context "when a course has new gradebook and filter by student group enabled" do
        before(:once) do
          @course.root_account.enable_feature!(:filter_speed_grader_by_student_group)
          @course.update!(filter_speed_grader_by_student_group: true)
        end

        context "when no group filter is present" do
          it "returns all students" do
            @teacher.preferences.deep_merge!(gradebook_settings: {
                                               @course.id => { "filter_rows_by" => { "student_group_ids" => [] } }
                                             })
            json = SpeedGrader::Assignment.new(@assignment, @teacher).json
            json_students = json.fetch(:context).fetch(:students).map { |s| s.except(:rubric_assessments, :fake_student) }
            students = @course.students.as_json(include_root: false, only: %i[id name sortable_name uuid])
            StringifyIds.recursively_stringify_ids(students)
            expect(json_students).to match_array(students)
          end
        end

        context "when the first group filter is present" do
          let(:group) { @first_group }

          before(:once) do
            @teacher.preferences.deep_merge!(gradebook_settings: {
                                               @course.global_id => { "filter_rows_by" => { "student_group_ids" => [group.id.to_s] } }
                                             })
          end

          it "returns only students that belong to the first group" do
            json = SpeedGrader::Assignment.new(@assignment, @teacher).json
            json_students = json.fetch(:context).fetch(:students).map { |s| s.except(:rubric_assessments, :fake_student) }
            group_students = group.users.as_json(include_root: false, only: %i[id name sortable_name uuid])
            StringifyIds.recursively_stringify_ids(group_students)
            expect(json_students).to match_array(group_students)
          end

          context "when a student is removed from a group" do
            let(:first_student) { group.users.first }

            before { group.group_memberships.find_by!(user: first_student).destroy! }

            it "that student is no longer included" do
              json = SpeedGrader::Assignment.new(@assignment, @teacher).json
              json_students = json.fetch(:context).fetch(:students).map { |s| s.except(:rubric_assessments, :fake_student) }
              group_students = group.users.where.not(id: first_student)
                                    .as_json(include_root: false, only: %i[id name sortable_name uuid])
              StringifyIds.recursively_stringify_ids(group_students)
              expect(json_students).to match_array(group_students)
            end
          end

          context "when the second group filter is present" do
            let(:group) { @second_group }

            it "returns only students that belong to the second group when only the second group is selected" do
              @teacher.preferences.deep_merge!(gradebook_settings: {
                                                 @course.global_id => { "filter_rows_by" => { "student_group_ids" => [group.id.to_s] } }
                                               })
              json = SpeedGrader::Assignment.new(@assignment, @teacher).json
              json_students = json.fetch(:context).fetch(:students).map { |s| s.except(:rubric_assessments, :fake_student) }
              group_students = group.users.as_json(include_root: false, only: %i[id name sortable_name uuid])
              StringifyIds.recursively_stringify_ids(group_students)
              expect(json_students).to match_array(group_students)
            end

            it "returns only students from the second group/most recently selected group when both groups are selected" do
              @teacher.preferences.deep_merge!(gradebook_settings: {
                                                 @course.global_id => { "filter_rows_by" => { "student_group_ids" => [@first_group.id.to_s, group.id.to_s] } }
                                               })
              json = SpeedGrader::Assignment.new(@assignment, @teacher).json
              json_students = json.fetch(:context).fetch(:students).map { |s| s.except(:rubric_assessments, :fake_student) }
              group_students = group.users.as_json(include_root: false, only: %i[id name sortable_name uuid])
              StringifyIds.recursively_stringify_ids(group_students)
              expect(json_students).to match_array(group_students)
            end
          end

          context "when the group the user is filtering by has been deleted" do
            let(:group) { @second_group }

            it "returns all students rather than attempting to filter by the deleted group" do
              @teacher.preferences.deep_merge!(gradebook_settings: {
                                                 @course.global_id => { "filter_rows_by" => { "student_group_ids" => [group.id.to_s] } }
                                               })
              group.destroy!

              json = SpeedGrader::Assignment.new(@assignment, @teacher).json
              json_students = json.fetch(:context).fetch(:students).map { |s| s.except(:rubric_assessments, :fake_student) }
              course_students = @course.students.as_json(include_root: false, only: %i[id name sortable_name uuid])
              StringifyIds.recursively_stringify_ids(course_students)
              expect(json_students).to match_array(course_students)
            end
          end
        end
      end
    end

    context "given a group assignment" do
      before(:once) do
        @assignment = @course.assignments.create!(
          group_category_id: @group_category.id,
          grade_group_students_individually: false,
          submission_types: %w[text_entry]
        )
      end

      it "sorts student view students last" do
        test_student = @course.student_view_student
        json = SpeedGrader::Assignment.new(@assignment, @teacher).json
        expect(json[:context][:students].last[:id]).to eq(test_student.id.to_s)
      end

      it 'returns "groups" instead of students' do
        json = SpeedGrader::Assignment.new(@assignment, @teacher).json
        @groups.each do |group|
          j = json["context"]["students"].find { |g| g["name"] == group.name }
          expect(group.users.map { |u| u.id.to_s }).to include j["id"]
        end
        expect(json["GROUP_GRADING_MODE"]).to be_truthy
      end

      it "prefers people with submissions" do
        @assignment.grade_student(@first_group.users.first, score: 10, grader: @teacher)
        first_group_representative = @first_group.users.sample
        submission = @assignment.submission_for_student(first_group_representative)
        submission.update!(submission_type: "online_upload")
        expect(@assignment.representatives(user: @teacher)).to include first_group_representative
      end

      it "prefers people who aren't excused when submission exists" do
        first_group_representative, *everyone_else = @first_group.users.to_a.shuffle
        @assignment.submit_homework(first_group_representative, {
                                      submission_type: "online_text_entry",
                                      body: "hi"
                                    })
        everyone_else.each do |user|
          @assignment.grade_student(user, excuse: true, grader: @teacher)
        end
        expect(@assignment.representatives(user: @teacher)).to include first_group_representative
      end

      it "includes users who aren't in a group" do
        student_in_course active_all: true
        expect(@assignment.representatives(user: @teacher)).to include @student
      end

      it "includes groups" do
        student_in_course active_all: true
        group = @group_category.groups.create!(context: @course)
        group.add_user(@student)
        expect(@assignment.representatives(user: @teacher).map(&:name)).to include group.name
      end

      it "doesn't include deleted groups" do
        student_in_course active_all: true
        group = @group_category.groups.create!(context: @course)
        group.add_user(@student)
        group.destroy!
        expect(@assignment.representatives(user: @teacher).map(&:name)).not_to include group.name
      end

      it "prefers active users over other workflow states" do
        enrollments = @first_group.all_real_student_enrollments
        enrollments.first.deactivate
        enrollments.second.conclude

        reps = @assignment.representatives(user: @teacher, includes: %i[inactive completed])
        user = reps.find { |u| u.name == @first_group.name }
        expect(user).to eql(enrollments.third.user)
      end

      it "prefers inactive users when no active users are present" do
        enrollments = @first_group.all_real_student_enrollments
        enrollments.first.conclude
        enrollments.second.deactivate
        enrollments.third.conclude

        reps = @assignment.representatives(user: @teacher, includes: %i[inactive completed])
        user = reps.find { |u| u.name == @first_group.name }
        expect(user).to eql(enrollments.second.user)
      end

      it "includes concluded students when included" do
        enrollments = @first_group.all_real_student_enrollments
        enrollments.each(&:conclude)

        reps = @assignment.representatives(user: @teacher, includes: [:completed])
        user = reps.find { |u| u.name == @first_group.name }
        expect(enrollments.find_by(user:)).to be_present
      end

      it "does not include concluded students when included" do
        enrollments = @first_group.all_real_student_enrollments
        enrollments.each(&:conclude)

        reps = @assignment.representatives(user: @teacher, includes: [])
        user = reps.find { |u| u.name == @first_group.name }
        expect(user).to be_nil
      end

      it "includes inactive students when included" do
        enrollments = @first_group.all_real_student_enrollments
        enrollments.each(&:deactivate)

        reps = @assignment.representatives(user: @teacher, includes: [:inactive])
        user = reps.find { |u| u.name == @first_group.name }
        expect(enrollments.find_by(user:)).to be_present
      end

      it "does not include inactive students when included" do
        enrollments = @first_group.all_real_student_enrollments
        enrollments.each(&:deactivate)

        reps = @assignment.representatives(user: @teacher, includes: [])
        user = reps.find { |u| u.name == @first_group.name }
        expect(user).to be_nil
      end
    end
  end

  describe "filtering students by section" do
    let_once(:course) { Course.create! }
    let_once(:teacher) { course.enroll_teacher(User.create, enrollment_state: :active).user }

    let_once(:section1) { course.course_sections.create!(name: "first") }

    let_once(:section2) { course.course_sections.create!(name: "second") }

    let_once(:section1_student) { User.create! }
    let_once(:section2_student) { User.create! }
    let_once(:default_section_student) { User.create! }
    let_once(:sectionless_student) { User.create! }

    let_once(:assignment) { course.assignments.create! }

    let(:json) { SpeedGrader::Assignment.new(assignment, teacher).json }
    let(:returned_student_ids) { json.dig(:context, :students).pluck(:id) }
    let(:all_course_student_ids) { course.students.pluck(:id).map(&:to_s) }

    before(:once) do
      course.enroll_student(section1_student, enrollment_state: :active, section: section1)
      course.enroll_student(section2_student, enrollment_state: :active, section: section2)
      course.enroll_student(default_section_student, enrollment_state: :active)
    end

    before do
      user_session(teacher)
    end

    it "only returns students from the selected section if the user has selected one" do
      teacher.preferences.deep_merge!(gradebook_settings: {
                                        course.global_id => { "filter_rows_by" => { "section_id" => section1.id.to_s } }
                                      })
      expect(returned_student_ids).to contain_exactly(section1_student.id.to_s)
    end

    it "reads from section_ids rather than section_id for filtering when multiselect is ON" do
      Account.site_admin.enable_feature!(:multiselect_gradebook_filters)
      teacher.preferences.deep_merge!(gradebook_settings: {
                                        course.global_id => { "filter_rows_by" => { "section_ids" => [section1.id.to_s, section2.id.to_s], "section_id" => section1.id.to_s } }
                                      })
      expect(returned_student_ids).to contain_exactly(section1_student.id.to_s, section2_student.id.to_s)
    end

    it "returns all eligible students if the user has not selected a section" do
      expect(returned_student_ids).to match_array(all_course_student_ids)
    end

    it "returns all eligible students if the selected section is set to nil" do
      teacher.preferences.deep_merge!(gradebook_settings: {
                                        course.global_id => { "filter_rows_by" => { "section_id" => nil } }
                                      })
      expect(returned_student_ids).to match_array(all_course_student_ids)
    end

    it "return all eligible students if the selected sections is nil and multiselect is ON" do
      Account.site_admin.enable_feature!(:multiselect_gradebook_filters)
      # This should ignore the section_id filter since the FF is enabled
      teacher.preferences.deep_merge!(gradebook_settings: {
                                        course.global_id => { "filter_rows_by" => { "section_ids" => nil, "section_id" => section1.id.to_s } }
                                      })
      expect(returned_student_ids).to match_array(all_course_student_ids)
    end

    context "when the user is filtering by both section and group" do
      let_once(:group) do
        category = course.group_categories.create!(name: "Group Set")
        category.create_groups(2)

        group = category.groups.first
        group.add_user(section1_student)
        group.add_user(section2_student)
        group
      end

      it "restricts by both section and group when section_id and group_id are both specified" do
        teacher.preferences.deep_merge!(gradebook_settings: {
                                          course.global_id => { "filter_rows_by" => { "section_id" => section1.id.to_s, "student_group_id" => group.id.to_s } }
                                        })
        expect(returned_student_ids).to contain_exactly(section1_student.id.to_s)
      end
    end
  end

  context "quizzes" do
    it "works for quizzes without quiz_submissions" do
      quiz = @course.quizzes.create! title: "Final",
                                     quiz_type: "assignment"
      quiz.did_edit
      quiz.offer

      assignment = quiz.assignment
      assignment.grade_student(@student, grade: 1, grader: @teacher)
      json = SpeedGrader::Assignment.new(assignment, @teacher).json
      expect(json[:submissions]).to all(have_key("submission_history"))
    end

    context "with quiz_submissions" do
      before :once do
        @quiz_submission = quiz_with_graded_submission [], course: @course, user: @student
      end

      it "doesn't include quiz_submissions when there are too many attempts" do
        stub_const("AbstractAssignment::QUIZ_SUBMISSION_VERSIONS_LIMIT", 3)
        3.times do
          @quiz_submission.versions.create!
        end
        json = SpeedGrader::Assignment.new(@quiz.assignment, @teacher).json
        json[:submissions].all? { |s| expect(s["submission_history"].size).to eq 1 }
      end

      it "returns quiz lateness correctly" do
        @quiz.time_limit = 10
        @quiz.save!

        json = SpeedGrader::Assignment.new(@assignment, @teacher).json
        expect(json[:submissions].first["submission_history"].first[:submission]["late"]).to be_falsey

        @quiz.due_at = 1.day.ago
        @quiz.save!

        json = SpeedGrader::Assignment.new(@assignment, @teacher).json
        expect(json[:submissions].first["submission_history"].first[:submission]["late"]).to be_truthy
      end

      it "uses the common quiz deadline for a targeted section" do
        @quiz.update!(due_at: 1.day.ago)
        o = @quiz.assignment_overrides.build
        o.set = @course.default_section
        o.save!

        @assignment.reload
        json = SpeedGrader::Assignment.new(@assignment, @teacher).json
        expect(json[:submissions].first["submission_history"].first[:submission]["late"]).to be_truthy
      end

      it "returns quiz history for records before and after namespace change" do
        @quiz.save!

        json = SpeedGrader::Assignment.new(@assignment, @teacher).json
        expect(json[:submissions].first["submission_history"].size).to eq 1

        Version.where("versionable_type = 'QuizSubmission'").update_all("versionable_type = 'Quizzes::QuizSubmission'")
        json = SpeedGrader::Assignment.new(@assignment.reload, @teacher).json
        expect(json[:submissions].first["submission_history"].size).to eq 1
      end

      it "includes the Submission id in the submission history" do
        json = SpeedGrader::Assignment.new(@assignment, @teacher).json
        submission_id = json.fetch(:submissions).first.fetch(:submission_history).first.fetch(:submission).fetch(:id)
        expect(submission_id).to eq @quiz_submission.submission_id.to_s
      end
    end
  end

  describe "honoring gradebook preferences" do
    let_once(:test_course) do
      test_course = course_factory(active_course: true)
      test_course.enroll_teacher(teacher, enrollment_state: "active")
      test_course.enroll_student(active_student, enrollment_state: "active")
      test_course.enroll_student(inactive_student, enrollment_state: "inactive")
      test_course.enroll_student(concluded_student, enrollment_state: "completed")
      test_course
    end

    let_once(:teacher) { User.create }
    let_once(:active_student) { User.create }
    let_once(:inactive_student) { User.create }
    let_once(:concluded_student) { User.create }

    let(:gradebook_settings) do
      { test_course.global_id =>
        {
          "show_inactive_enrollments" => "false",
          "show_concluded_enrollments" => "false"
        } }
    end

    let_once(:assignment) do
      Assignment.create!(title: "title", context: test_course)
    end

    it "returns active students and enrollments when inactive and concluded settings are false" do
      teacher.preferences[:gradebook_settings] = gradebook_settings
      json = SpeedGrader::Assignment.new(assignment, teacher).json

      students = json["context"]["students"].pluck("id")
      expect(students).to include(active_student.id.to_s)
    end

    it "returns active and inactive students and enrollments when inactive enrollments is true" do
      gradebook_settings[test_course.global_id]["show_inactive_enrollments"] = "true"
      teacher.preferences[:gradebook_settings] = gradebook_settings
      json = SpeedGrader::Assignment.new(assignment, teacher).json

      students = json["context"]["students"].pluck("id")
      expect(students).to include(active_student.id.to_s, inactive_student.id.to_s)
    end

    it "returns active and concluded students and enrollments when concluded is true" do
      gradebook_settings[test_course.global_id]["show_concluded_enrollments"] = "true"
      teacher.preferences[:gradebook_settings] = gradebook_settings
      json = SpeedGrader::Assignment.new(assignment, teacher).json

      students = json["context"]["students"].pluck("id")
      expect(students).to include(active_student.id.to_s, concluded_student.id.to_s)
    end

    it "returns active, inactive, and concluded students and enrollments when both settings are true" do
      gradebook_settings[test_course.global_id]["show_inactive_enrollments"] = "true"
      gradebook_settings[test_course.global_id]["show_concluded_enrollments"] = "true"
      teacher.preferences[:gradebook_settings] = gradebook_settings
      json = SpeedGrader::Assignment.new(assignment, teacher).json

      students = json["context"]["students"].pluck("id")
      expect(students).to include(active_student.id.to_s,
                                  inactive_student.id.to_s,
                                  concluded_student.id.to_s)
    end

    it "returns concluded students if the course is concluded" do
      test_course.complete
      json = SpeedGrader::Assignment.new(assignment, teacher).json
      students = json["context"]["students"].pluck("id")
      expect(students).to include(active_student.id.to_s, concluded_student.id.to_s)
    end

    context "differentiated assignments" do
      before do
        assignment.update!(only_visible_to_overrides: true)
      end

      it "returns inactive students when inactive enrollments is true" do
        create_adhoc_override_for_assignment(assignment, inactive_student)
        gradebook_settings[test_course.global_id]["show_inactive_enrollments"] = "true"
        teacher.preferences[:gradebook_settings] = gradebook_settings
        json = SpeedGrader::Assignment.new(assignment, teacher).json

        students = json["context"]["students"].pluck("id")
        expect(students).to include inactive_student.id.to_s
      end

      it "does not return inactive students when inactive enrollments is false" do
        create_adhoc_override_for_assignment(assignment, inactive_student)
        teacher.preferences[:gradebook_settings] = gradebook_settings
        json = SpeedGrader::Assignment.new(assignment, teacher).json

        students = json["context"]["students"].pluck("id")
        expect(students).not_to include inactive_student.id.to_s
      end

      it "returns concluded students when concluded enrollments is true" do
        create_adhoc_override_for_assignment(assignment, concluded_student)
        gradebook_settings[test_course.global_id]["show_concluded_enrollments"] = "true"
        teacher.preferences[:gradebook_settings] = gradebook_settings
        json = SpeedGrader::Assignment.new(assignment, teacher).json

        students = json["context"]["students"].pluck("id")
        expect(students).to include concluded_student.id.to_s
      end

      it "does not return concluded students when concluded enrollments is false" do
        create_adhoc_override_for_assignment(assignment, concluded_student)
        teacher.preferences[:gradebook_settings] = gradebook_settings
        json = SpeedGrader::Assignment.new(assignment, teacher).json

        students = json["context"]["students"].pluck("id")
        expect(students).not_to include concluded_student.id.to_s
      end
    end
  end

  describe "student anonymity" do
    let_once(:course) { course_with_teacher(active_all: true, name: "Teacher").course }
    let_once(:teacher) { @teacher }
    let_once(:ta) do
      course_with_ta(course:, active_all: true)
      @ta
    end

    let_once(:section_1) { course.course_sections.create!(name: "Section 1") }
    let_once(:section_2) { course.course_sections.create!(name: "Section 2") }

    let_once(:student_1) { user_with_pseudonym(active_all: true, username: "student1@example.com") }
    let_once(:student_2) { user_with_pseudonym(active_all: true, username: "student2@example.com") }
    let_once(:test_student) { course.student_view_student }

    let_once(:assignment) do
      course.assignments.create!(
        submission_types: ["online_text_entry"],
        title: "Example Assignment"
      )
    end
    let_once(:rubric_association) do
      rubric = rubric_model
      rubric.associate_with(assignment, course, purpose: "grading", use_for_grading: true)
    end

    let(:attachment_1) { student_1.attachments.create!(uploaded_data: dummy_io, filename: "homework.png", context: student_1) }
    let(:attachment_2) { teacher.attachments.create!(uploaded_data: dummy_io, filename: "homework.png", context: teacher) }

    let(:submission_1) { assignment.submit_homework(student_1, submission_type: "online_upload", attachments: [attachment_1]) }
    let(:submission_2) { assignment.submit_homework(student_2, submission_type: "online_upload", attachments: [attachment_2]) }
    let(:test_submission) { Submission.find_by!(user_id: test_student.id, assignment_id: assignment.id) }

    let(:json) { SpeedGrader::Assignment.new(assignment, teacher, avatars: true).json }

    before :once do
      course.enroll_student(student_1, section: section_1).accept!
      course.enroll_student(student_2, section: section_2).accept!

      rubric_association.assess(
        artifact: submission_1,
        assessment: {
          assessment_type: "grading",
          criterion_crit1: {
            comments: "a comment",
            points: 2
          }
        },
        assessor: teacher,
        user: student_1
      )
    end

    before do
      submission_1.anonymous_id = "aaaaa"
      submission_1.save!

      submission_2.anonymous_id = "bbbbb"
      submission_2.save!

      test_submission.anonymous_id = "ccccc"
      test_submission.save!
    end

    context "when the user can view student names" do
      let(:submission_1_json) { json["submissions"].detect { |s| s["user_id"] == student_1.id.to_s } }
      let(:student_comments) do
        submission_1_json["submission_comments"].select do |comment|
          comment["author_id"] == student_1.id.to_s || comment["author_id"] == student_2.id.to_s
        end
      end

      it "includes user ids on student enrollments" do
        user_ids = json["context"]["enrollments"].pluck("user_id")
        expect(user_ids.uniq).to match_array([student_1.id, student_2.id, test_student.id].map(&:to_s))
      end

      it "excludes anonymous ids from student enrollments" do
        expect(json["context"]["enrollments"]).to all(not_have_key("anonymous_id"))
      end

      it "includes ids on students" do
        ids = json["context"]["students"].pluck("id")
        expect(ids.uniq).to match_array([student_1.id, student_2.id, test_student.id].map(&:to_s))
      end

      it "excludes anonymous ids from students" do
        expect(json["context"]["students"]).to all(not_have_key("anonymous_id"))
      end

      it "includes user ids on submissions" do
        user_ids = json["submissions"].pluck("user_id")
        expect(user_ids.uniq).to match_array([student_1.id, student_2.id, test_student.id].map(&:to_s))
      end

      it "excludes anonymous ids from submissions" do
        expect(json["submissions"]).to all(not_have_key("anonymous_id"))
      end

      it "includes user ids on rubrics" do
        student = json["context"]["students"].detect { |s| s["id"] == student_1.id.to_s }
        user_ids = student["rubric_assessments"].pluck("user_id")
        expect(user_ids).to include(student_1.id.to_s)
      end

      it "includes student author ids on submission comments" do
        submission_1.add_comment(author: student_1, comment: "Example")
        submission_1.add_comment(author: student_1, comment: "Sample")
        expect(student_comments).not_to be_empty
      end

      it "excludes anonymous ids from submission comments" do
        submission_1.add_comment(author: student_1, comment: "Example")
        submission_1.add_comment(author: student_2, comment: "Sample")
        expect(student_comments).to all(not_have_key("anonymous_id"))
      end

      it "includes student author names on submission comments" do
        submission_1.add_comment(author: student_1, comment: "Example")
        submission_1.add_comment(author: student_1, comment: "Sample")
        expect(student_comments).to all(include("author_name" => student_1.name))
      end

      it "uses the user avatar for students on submission comments" do
        submission_1.add_comment(author: student_1, comment: "Example")
        submission_1.add_comment(author: student_2, comment: "Sample")
        avatar_paths = student_comments.pluck("avatar_path")
        expect(avatar_paths.uniq).to include(student_1.avatar_path, student_2.avatar_path)
      end

      it "optionally does not include avatars" do
        submission_1.add_comment(author: student_1, comment: "Example")
        json = SpeedGrader::Assignment.new(assignment, teacher, avatars: false).json
        submission = json["submissions"].detect { |s| s["user_id"] == student_1.id.to_s }
        expect(submission["submission_comments"]).to all(not_have_key("avatar_path"))
      end

      it "includes student user ids on submission comments" do
        submission_1.add_comment(author: student_1, comment: "Example")
        submission_1.add_comment(author: student_2, comment: "Sample")
        expect(student_comments).not_to be_empty
      end
    end
  end

  describe "post policies" do
    let_once(:assignment) { @course.assignments.create!(title: "hi") }
    let(:json) { SpeedGrader::Assignment.new(assignment, @teacher).json }

    it "sets post_manually to true in the response if the assignment is manually-posted" do
      assignment.ensure_post_policy(post_manually: true)
      expect(json["post_manually"]).to be true
    end

    it "sets post_manually to false in the response if the assignment is not manually-posted" do
      assignment.ensure_post_policy(post_manually: false)
      expect(json["post_manually"]).to be false
    end
  end

end
