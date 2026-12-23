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

describe SubmissionsController do
  it_behaves_like "a submission update action"
  it_behaves_like "a submission redo_submission action", :submissions

  describe "POST create" do
    it "requires authorization" do
      course_with_student(active_all: true)
      @course.account.enable_service(:avatars)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload")
      post "create", params: { course_id: @course.id, assignment_id: @assignment.id, submission: { submission_type: "online_url", url: "url" } }
      assert_unauthorized
    end

    it "does not allow a student to submit an assignment that is assigned to a section they are concluded in" do
      course_with_student_logged_in(active_all: true)
      sec1 = @course.course_sections.create!(name: "section 1")
      sec2 = @course.course_sections.create!(name: "section 2")
      @course.enroll_student(@student, enrollment_state: "active", section: sec1, allow_multiple_enrollments: true)
      concluded_enrollment = @course.enroll_student(@student, enrollment_state: "active", section: sec2, allow_multiple_enrollments: true)
      concluded_enrollment.conclude
      @course.account.enable_service(:avatars)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload")
      create_section_override_for_assignment(@assignment, course_section: sec2)
      @assignment.update!(only_visible_to_overrides: true)
      post "create", params: { course_id: @course.id, assignment_id: @assignment.id, submission: { submission_type: "online_url", url: "url" } }
      assert_unauthorized
    end

    it "allows submitting homework" do
      course_with_student_logged_in(active_all: true)
      @course.account.enable_service(:avatars)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload")
      post "create", params: { course_id: @course.id, assignment_id: @assignment.id, submission: { submission_type: "online_url", url: "url" } }
      expect(response).to be_redirect
      expect(assigns[:submission]).not_to be_nil
      expect(assigns[:submission].user_id).to eql(@user.id)
      expect(assigns[:submission].assignment_id).to eql(@assignment.id)
      expect(assigns[:submission].submission_type).to eql("online_url")
      expect(assigns[:submission].url).to eql("http://url")
    end

    it "creates a submission if a submission does not yet exist for an assigned student" do
      course_with_student(active_all: true)
      course_with_teacher_logged_in(course: @course, active_all: true)
      @course.account.enable_service(:avatars)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload")
      # This simulates a scenario where the SubmissionLifecyleManager job to create submissions for assigned students has
      # not yet completed.
      @assignment.submissions.find_by(user: @student).destroy
      post "create", params: {
        course_id: @course.id,
        assignment_id: @assignment.id,
        submission: { submission_type: "online_url", url: "url", user_id: @student.id }
      }

      aggregate_failures do
        expect(response).to be_redirect
        expect(@assignment.submissions.where(user: @student).exists?).to be true
      end
    end

    it "returns unauthorized if the student is not assigned" do
      course_with_student(active_all: true)
      course_with_teacher_logged_in(course: @course, active_all: true)
      @course.account.enable_service(:avatars)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload", only_visible_to_overrides: true)
      post "create", params: {
        course_id: @course.id,
        assignment_id: @assignment.id,
        submission: { submission_type: "online_url", url: "url", user_id: @student.id }
      }

      expect(response).to be_unauthorized
    end

    it "records a submission without emailing the teacher" do
      course_with_student_logged_in(active_all: true)
      @course.account.enable_service(:avatars)
      @teacher = user_with_pseudonym(username: "teacher@example.com", active_all: 1)
      teacher_in_course(course: @course, user: @teacher, active_all: 1)
      n = Notification.create!(name: "Assignment Submitted", category: "TestImmediately")

      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload")
      post "create", params: { course_id: @course.id, assignment_id: @assignment.id, submission: { submission_type: "online_url", url: "url" } }
      expect(response).to be_redirect
      expect(@assignment.submissions.find_by!(user: @student)).to be_submitted
      expect(@teacher.messages.where(notification: n)).not_to exist
    end

    it "allows submitting homework as attachments" do
      course_with_student_logged_in(active_all: true)
      @course.account.enable_service(:avatars)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_upload")
      att = attachment_model(context: @user, uploaded_data: stub_file_data("test.txt", "asdf", "text/plain"))
      post "create", params: { course_id: @course.id, assignment_id: @assignment.id, submission: { submission_type: "online_upload", attachment_ids: att.id }, attachments: { "0" => { uploaded_data: "" }, "-1" => { uploaded_data: "" } } }
      expect(response).to be_redirect
      expect(assigns[:submission]).not_to be_nil
      expect(assigns[:submission].user_id).to eql(@user.id)
      expect(assigns[:submission][:assignment_id].to_i).to eql(@assignment.id)
      expect(assigns[:submission][:submission_type]).to eql("online_upload")
    end

    it "copies attachments to the submissions folder if that feature is enabled" do
      course_with_student_logged_in(active_all: true)
      @course.account.enable_service(:avatars)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_upload")
      att = attachment_model(context: @user, uploaded_data: stub_file_data("test.txt", "asdf", "text/plain"))
      post "create", params: { course_id: @course.id, assignment_id: @assignment.id, submission: { submission_type: "online_upload", attachment_ids: att.id }, attachments: { "0" => { uploaded_data: "" }, "-1" => { uploaded_data: "" } } }
      expect(response).to be_redirect
      expect(assigns[:submission]).not_to be_nil
      att_copy = Attachment.find(assigns[:submission].attachment_ids.to_i)
      expect(att_copy).not_to eq att
      expect(att_copy.root_attachment).to eq att
      expect(att).not_to be_associated_with_submission
      expect(att_copy).to be_associated_with_submission
    end

    it "copies a new attachment to the submissions folder if it is used in a submission" do
      course_with_student_logged_in(active_all: true)
      @course.account.enable_service(:avatars)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_upload")
      @assignment2 = @course.assignments.create!(title: "some assignment 2", submission_types: "online_upload")
      att1 = attachment_model(context: @user, uploaded_data: stub_file_data("pikachu.txt", "asdf", "text/plain"))
      att2 = attachment_model(context: @user, uploaded_data: stub_file_data("piplup.txt", "asdf", "text/plain"))
      [att1, att2].each do |att|
        post "create", params: { course_id: @course.id, assignment_id: @assignment.id, submission: { submission_type: "online_upload", attachment_ids: att.id }, attachments: { "0" => { uploaded_data: "" }, "-1" => { uploaded_data: "" } } }
      end
      post "create", params: { course_id: @course.id, assignment_id: @assignment2.id, submission: { submission_type: "online_upload", attachment_ids: att1.id }, attachments: { "0" => { uploaded_data: "" }, "-1" => { uploaded_data: "" } } }
      submission1 = @assignment.submissions.find_by(user: @user).submission_history.first
      submission2 = @assignment2.submissions.find_by(user: @user)
      expect(submission1.attachment_ids).not_to eq(submission2.attachment_ids)
    end

    it "rejects illegal file extensions from submission" do
      course_with_student_logged_in(active_all: true)
      @course.account.enable_service(:avatars)
      @assignment = @course.assignments.create!(title: "an additional assignment", submission_types: "online_upload", allowed_extensions: ["txt"])
      att = attachment_model(context: @student, uploaded_data: stub_file_data("test.m4v", "asdf", "video/mp4"))
      post "create", params: { course_id: @course.id, assignment_id: @assignment.id, submission: { submission_type: "online_upload", attachment_ids: att.id }, attachments: { "0" => { uploaded_data: "" }, "-1" => { uploaded_data: "" } } }
      expect(response).to be_redirect
      expect(assigns[:submission]).to be_nil
      expect(flash[:error]).not_to be_nil
      expect(flash[:error]).to match(/Invalid file type/)
    end

    it "uses the appropriate group based on the assignment's category and the current user" do
      course_with_student_logged_in(active_all: true)
      @course.account.enable_service(:avatars)
      group_category = @course.group_categories.create(name: "Category")
      @group = @course.groups.create(name: "Group", group_category:)
      @group.add_user(@user)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload", group_category: @group.group_category)

      post "create", params: { course_id: @course.id, assignment_id: @assignment.id, submission: { submission_type: "online_url", url: "url" } }
      expect(response).to be_redirect
      expect(assigns[:group]).not_to be_nil
      expect(assigns[:group].id).to eql(@group.id)
    end

    it "does not use a group if the assignment has no category" do
      course_with_student_logged_in(active_all: true)
      @course.account.enable_service(:avatars)
      group_category = @course.group_categories.create(name: "Category")
      @group = @course.groups.create(name: "Group", group_category:)
      @group.add_user(@user)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload")

      post "create", params: { course_id: @course.id, assignment_id: @assignment.id, submission: { submission_type: "online_url", url: "url" } }
      expect(response).to be_redirect
      expect(assigns[:group]).to be_nil
    end

    it "allows attaching multiple files to the submission" do
      course_with_student_logged_in(active_all: true)
      @course.account.enable_service(:avatars)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload")
      att1 = attachment_model(context: @user, uploaded_data: fixture_file_upload("docs/doc.doc", "application/msword", binary: true))
      att2 = attachment_model(context: @user, uploaded_data: fixture_file_upload("docs/txt.txt", "application/vnd.ms-excel", binary: true))
      post "create", params: { course_id: @course.id,
                               assignment_id: @assignment.id,
                               submission: { submission_type: "online_upload", attachment_ids: [att1.id, att2.id].join(",") },
                               attachments: { "0" => { uploaded_data: "doc.doc" }, "1" => { uploaded_data: "txt.txt" } } }
      expect(response).to be_redirect
      expect(assigns[:submission]).not_to be_nil
      expect(assigns[:submission].user_id).to eql(@user.id)
      expect(assigns[:submission].assignment_id).to eql(@assignment.id)
      expect(assigns[:submission].submission_type).to eql("online_upload")
      expect(assigns[:submission].attachments).not_to be_empty
      expect(assigns[:submission].attachments.length).to be(2)
      expect(assigns[:submission].attachments.map(&:display_name)).to include("doc.doc")
      expect(assigns[:submission].attachments.map(&:display_name)).to include("txt.txt")
    end

    it "fails but not raise when the submission is invalid" do
      course_with_student_logged_in(active_all: true)
      @course.account.enable_service(:avatars)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url")
      post "create", params: { course_id: @course.id, assignment_id: @assignment.id, submission: { submission_type: "online_url", url: "" } } # blank url not allowed
      expect(response).to be_redirect
      expect(flash[:error]).not_to be_nil
      expect(assigns[:submission]).to be_nil
    end

    it "strips leading/trailing whitespace off url submissions" do
      course_with_student_logged_in(active_all: true)
      @course.account.enable_service(:avatars)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url")
      post "create", params: { course_id: @course.id, assignment_id: @assignment.id, submission: { submission_type: "online_url", url: " http://www.google.com " } }
      expect(response).to be_redirect
      expect(assigns[:submission]).not_to be_nil
      expect(assigns[:submission].url).to eql("http://www.google.com")
    end

    it "prevents submitting non-accepted submission types when not called via the API" do
      course_with_student_logged_in(active_all: true)
      @course.account.enable_service(:avatars)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url")
      post "create", params: {
        course_id: @course.id,
        assignment_id: @assignment.id,
        submission: { submission_type: "online_text_entry", body: "definitely a URL" }
      }
      expect(response).to be_redirect
      expect(flash[:error]).to eq "Assignment does not accept this submission type"
    end

    it "prevents submitting unpublished submissions from ui" do
      course_with_student_logged_in(active_all: true)
      @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_text_entry")
      @assignment.update(workflow_state: "unpublished")
      post "create", params: {
        course_id: @course.id,
        assignment_id: @assignment.id,
        submission: { submission_type: "online_text_entry", body: "some online text entry" }
      }
      expect(response).to be_redirect
      expect(flash[:error]).to eq "You can't submit an assignment when it is unpublished"
    end

    it "redirects to the assignment when locked in submit-at-deadline situation" do
      enable_cache do
        now = Time.now.utc
        Timecop.freeze(now) do
          course_with_student_logged_in(active_all: true)
          @course.account.enable_service(:avatars)
          @assignment = @course.assignments.create!(
            title: "some assignment",
            submission_types: "online_url",
            lock_at: now + 5.seconds
          )

          # cache permission as true (for 5 minutes)
          expect(@assignment.grants_right?(@student, {}, :submit)).to be_truthy
        end

        # travel past due date (which resets the Assignment#locked_for? cache)
        Timecop.freeze(now + 10.seconds) do
          # now it's locked, but permission is cached, locked_for? is not
          post "create",
               params: { course_id: @course.id,
                         assignment_id: @assignment.id,
                         submission: {
                           submission_type: "online_url",
                           url: " http://www.google.com "
                         } }
          expect(response).to be_redirect
        end
      end
    end

    describe "when submitting a text response for the answer" do
      let(:assignment) { @course.assignments.create!(title: "some assignment", submission_types: "online_text_entry") }
      let(:submission_params) { { submission_type: "online_text_entry", body: "My Answer" } }

      before do
        Setting.set("enable_page_views", "db")
        course_with_student_logged_in active_all: true
        @course.account.enable_service(:avatars)
        post "create", params: { course_id: @course.id, assignment_id: assignment.id, submission: submission_params }
      end

      after do
        Setting.set("enable_page_views", "false")
      end

      it "redirects me to the course assignment" do
        expect(response).to be_redirect
      end

      it "saves a submission object" do
        submission = assigns[:submission]
        expect(submission.id).not_to be_nil
        expect(submission.user_id).to eq @user.id
        expect(submission.body).to eq submission_params[:body]
      end

      it "logs an asset access for the assignment" do
        accessed_asset = assigns[:accessed_asset]
        expect(accessed_asset[:level]).to eq "submit"
      end

      it "registers a page view" do
        page_view = assigns[:page_view]
        expect(page_view).not_to be_nil
        expect(page_view.http_method).to eq "post"
        expect(page_view.url).to match %r{^http://test\.host/courses/\d+/assignments/\d+/submissions}
        expect(page_view.participated).to be_truthy
      end
    end

    it "rewrites canvas content links" do
      course_with_student_logged_in(active_all: true)
      @course.account.enable_service(:avatars)
      assignment = @course.assignments.create!(
        title: "some assignment",
        submission_types: "online_text_entry"
      )
      sub_params = { submission_type: "online_text_entry", body: "<p><img src=\"http://test.host/courses/1/files/1?preview\"></p>" }
      post "create", params: {
        course_id: @course.id,
        assignment_id: assignment.id,
        submission: sub_params
      }

      submission = assigns[:submission]
      expect(submission.body).to eq "<p><img src=\"/courses/1/files/1?preview\"></p>"
    end

    it "rejects an empty text response" do
      course_with_student_logged_in(active_all: true)
      @course.account.enable_service(:avatars)
      assignment = @course.assignments.create!(
        title: "some assignment",
        submission_types: "online_text_entry"
      )
      sub_params = { submission_type: "online_text_entry", body: "" }
      post "create", params: {
        course_id: @course.id,
        assignment_id: assignment.id,
        submission: sub_params
      }
      expect(response).to be_redirect
      expect(flash[:error]).not_to be_nil
      expect(assigns[:submission]).to be_nil
    end

    context "when the submission_type is student_annotation" do
      before(:once) do
        @course = course_model(workflow_state: "available")
        @attachment = attachment_model(context: @course)
        @assignment = @course.assignments.create!(
          annotatable_attachment: @attachment,
          submission_types: "student_annotation"
        )
      end

      it "redirects with an error if annotatable_attachment_id is not present in params" do
        course_with_student_logged_in(active_all: true, course: @course)
        post :create, params: {
          assignment_id: @assignment.id,
          course_id: @course.id,
          submission: { submission_type: "student_annotation" }
        }

        aggregate_failures do
          expect(response).to be_redirect
          expect(flash[:error]).to eq "Student Annotation submissions require an annotatable_attachment_id to submit"
        end
      end

      it "changes a DocumentAnnotationContext from draft attempt to the current attempt" do
        course_with_student_logged_in(active_all: true, course: @course)
        submission = @assignment.submissions.find_by(user: @student)
        annotation_context = submission.annotation_context(draft: true)

        post :create, params: {
          assignment_id: @assignment.id,
          course_id: @course.id,
          submission: { annotatable_attachment_id: @attachment.id, submission_type: "student_annotation" }
        }

        aggregate_failures do
          annotation_context.reload
          expect(annotation_context.submission_attempt).not_to be_nil
          expect(annotation_context.submission_attempt).to eq submission.reload.attempt
        end
      end
    end

    context "group comments" do
      before do
        course_with_student_logged_in(active_all: true)
        @course.account.enable_service(:avatars)
        @u1 = @user
        student_in_course(course: @course)
        @u2 = @user
        @assignment = @course.assignments.create!(
          title: "some assignment",
          submission_types: "online_text_entry",
          group_category: GroupCategory.create!(name: "groups", context: @course),
          grade_group_students_individually: false
        )
        @group = @assignment.group_category.groups.create!(name: "g1", context: @course)
        @group.users << @u1
        @group.users << @user
      end

      it "does not send a comment to the entire group by default" do
        post(
          "create",
          params: { course_id: @course.id,
                    assignment_id: @assignment.id,
                    submission: {
                      submission_type: "online_text_entry",
                      body: "blah",
                      comment: "some comment"
                    } }
        )

        subs = @assignment.submissions
        expect(subs.size).to eq 2
        expect(subs.to_a.sum { |s| s.submission_comments.size }).to be 1
      end

      it "does not send a comment to the entire group when false" do
        post(
          "create",
          params: { course_id: @course.id,
                    assignment_id: @assignment.id,
                    submission: {
                      submission_type: "online_text_entry",
                      body: "blah",
                      comment: "some comment",
                      group_comment: "0"
                    } }
        )

        subs = @assignment.submissions
        expect(subs.size).to eq 2
        expect(subs.to_a.sum { |s| s.submission_comments.size }).to be 1
      end

      it "sends a comment to the entire group if requested" do
        post(
          "create",
          params: { course_id: @course.id,
                    assignment_id: @assignment.id,
                    submission: {
                      submission_type: "online_text_entry",
                      body: "blah",
                      comment: "some comment",
                      group_comment: "1"
                    } }
        )

        subs = @assignment.submissions
        expect(subs.size).to eq 2
        expect(subs.to_a.sum { |s| s.submission_comments.size }).to be 2
      end

      it "succeeds when commenting to the group from a student using PUT" do
        user_session(@u1)
        request.path = "/courses/#{@course.id}/assignments/#{@assignment.id}/submissions/#{@u1.id}"
        post(
          :update,
          params: {
            course_id: @course.id,
            assignment_id: @assignment.id,
            id: @u1.id,
            submission: {
              assignment_id: @assignment.id,
              user_id: @u1.id,
              group_comment: "1",
              comment: "some comment"
            },
          },
          format: "json"
        )

        expect(response).to be_successful
      end
    end

    describe "confetti celebrations" do
      before do
        Account.default.enable_feature!(:confetti_for_assignments)
      end

      context "submission is made before due date" do
        before do
          course_with_student_logged_in(active_all: true)
          @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload", due_at: 5.days.from_now)
        end

        it "redirects with confetti" do
          post "create", params: { course_id: @course.id, assignment_id: @assignment.id, submission: { submission_type: "online_url", url: "url" } }
          expect(response).to be_redirect
          expect(response).to redirect_to(/[?&]confetti=true/)
        end

        context "confetti_for_assignments flag is disabled" do
          before do
            Account.default.disable_feature!(:confetti_for_assignments)
          end

          it "redirects without confetti" do
            post "create", params: {
              course_id: @course.id,
              assignment_id: @assignment.id,
              submission: { submission_type: "online_url", url: "url" }
            }
            expect(response).to be_redirect
            expect(response).not_to redirect_to(/[?&]confetti=true/)
          end
        end
      end

      context "submission is made after due date" do
        before do
          course_with_student_logged_in(active_all: true)
          @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload", due_at: 5.days.ago)
        end

        it "redirects without confetti" do
          post "create", params: { course_id: @course.id, assignment_id: @assignment.id, submission: { submission_type: "online_url", url: "url" } }
          expect(response).to be_redirect
          expect(response).not_to redirect_to(/[?&]confetti=true/)
        end
      end

      context "submission is made with no due date" do
        before do
          course_with_student_logged_in(active_all: true)
          @assignment = @course.assignments.create!(title: "some assignment", submission_types: "online_url,online_upload")
        end

        it "redirects with confetti" do
          post "create", params: { course_id: @course.id, assignment_id: @assignment.id, submission: { submission_type: "online_url", url: "url" } }
          expect(response).to be_redirect
          expect(response).to redirect_to(/[?&]confetti=true/)
        end

        context "confetti_for_assignments flag is disabled" do
          before do
            Account.default.disable_feature!(:confetti_for_assignments)
          end

          it "redirects without confetti" do
            post "create", params: {
              course_id: @course.id,
              assignment_id: @assignment.id,
              submission: { submission_type: "online_url", url: "url" }
            }
            expect(response).to be_redirect
            expect(response).not_to redirect_to(/[?&]confetti=true/)
          end
        end
      end
    end

    describe "tardiness tracker" do
      let(:course) { course_with_student_logged_in(active_all: true) && @course }

      it "redirects with submitted=0 when assignment has no due date" do
        assignment = course.assignments.create!(
          title: "some assignment",
          submission_types: "online_url"
        )

        post "create", params: {
          course_id: course.id,
          assignment_id: assignment.id,
          submission: { submission_type: "online_url", url: "url" }
        }

        expect(response).to be_redirect
        expect(response).to redirect_to(/[?&]submitted=0/)
      end

      it "redirects with submitted=1 when submission is made on time" do
        assignment = course.assignments.create!(
          title: "some assignment",
          submission_types: "online_url",
          due_at: 5.days.from_now
        )

        post "create", params: {
          course_id: course.id,
          assignment_id: assignment.id,
          submission: { submission_type: "online_url", url: "url" }
        }

        expect(response).to be_redirect
        expect(response).to redirect_to(/[?&]submitted=1/)
      end

      it "redirects with submitted=2 when submission is late" do
        assignment = course.assignments.create!(
          title: "some assignment",
          submission_types: "online_url",
          due_at: 1.day.ago
        )

        post "create", params: {
          course_id: course.id,
          assignment_id: assignment.id,
          submission: { submission_type: "online_url", url: "url" }
        }

        expect(response).to be_redirect
        expect(response).to redirect_to(/[?&]submitted=2/)
      end
    end

    it "returns redirect_url if should_redirect_to_assignment is true" do
      course_with_student_logged_in(active_all: true)

      assignment = @course.assignments.create!(
        title: "some assignment",
        submission_types: "online_url"
      )

      post "create",
           params: {
             course_id: @course.id,
             assignment_id: assignment.id,
             submission: { submission_type: "online_url", url: "url" },
             should_redirect_to_assignment: true
           },
           format: "json"

      json = response.parsed_body
      expect(json["redirect_url"]).to include("/courses/#{@course.id}/assignments/#{assignment.id}?submitted=")
    end
  end

  describe "GET zip" do
    it "zips and download" do
      local_storage!
      course_with_student_and_submitted_homework
      @course.account.enable_service(:avatars)

      get "index", params: { course_id: @course.id, assignment_id: @assignment.id, zip: "1" }, format: "json"
      expect(response).to be_successful

      attachment = Attachment.last
      expect(attachment.user).to eq @teacher
      expect(attachment.workflow_state).to eq "to_be_zipped"
      attachment.update_attribute("workflow_state", "zipped")

      test_filename = Rails.root.join(Attachment.file_store_config["path_prefix"], "test_file.txt").to_s
      invalid_filename = "#{File.dirname(test_filename)}_extended/something.txt"

      FileUtils.mkdir_p(File.dirname(test_filename))
      FileUtils.mkdir_p(File.dirname(invalid_filename))
      FileUtils.touch test_filename
      FileUtils.touch invalid_filename

      allow_any_instantiation_of(attachment).to receive("content_type").and_return("test/file")

      # Should allow files in a safe directory
      allow_any_instantiation_of(attachment).to receive("full_filename").and_return(test_filename)
      request.headers["HTTP_ACCEPT"] = "*/*"
      get "index", params: { course_id: @course.id, assignment_id: @assignment.id, zip: "1" }
      expect(response).to be_successful
      expect(response.media_type).to eq "test/file"

      # Don't accept path that might be a directory or a file too, starting with the same path
      allow_any_instantiation_of(attachment).to receive("full_filename").and_return(invalid_filename)
      request.headers["HTTP_ACCEPT"] = "*/*"
      get "index", params: { course_id: @course.id, assignment_id: @assignment.id, zip: "1" }
      expect(response).to be_bad_request

      # Should not allow files elsewhere
      allow_any_instantiation_of(attachment).to receive("full_filename").and_return(File.expand_path(__FILE__))
      request.headers["HTTP_ACCEPT"] = "*/*"
      get "index", params: { course_id: @course.id, assignment_id: @assignment.id, zip: "1" }
      expect(response).to be_bad_request

      allow_any_instantiation_of(attachment).to receive("full_filename").and_return("../../../etc/hosts") # Path Traversal
      request.headers["HTTP_ACCEPT"] = "*/*"
      get "index", params: { course_id: @course.id, assignment_id: @assignment.id, zip: "1" }
      expect(response).to be_bad_request

      FileUtils.rm test_filename
      FileUtils.rm invalid_filename
      FileUtils.rmdir File.dirname invalid_filename
    end
  end

  describe "GET show" do
    before do
      course_with_student_and_submitted_homework
      @course.account.enable_service(:avatars)
      @context = @course
      @submission.update!(score: 10)
    end

    let(:body) { response.parsed_body["submission"] }

    it "redirects to login when logged out" do
      remove_user_session
      get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }
      expect(response).to redirect_to(login_url)
    end

    it "renders show template" do
      get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }
      expect(response).to render_template(:show)
      expect(assigns.dig(:js_env, :media_comment_asset_string)).to eq @teacher.asset_string
    end

    it "renders json with scores for teachers" do
      request.accept = Mime[:json].to_s
      get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }, format: :json
      expect(body["id"]).to eq @submission.id
      expect(body["score"]).to eq 10
      expect(body["grade"]).to eq "10"
      expect(body["published_grade"]).to eq "10"
      expect(body["published_score"]).to eq 10
    end

    it "filters raw feedback for students and preserves attribution for staff" do
      @submission.update!(grader: @teacher)
      @submission.add_comment(author: @teacher, comment: "Review this.")
      user_session(@student)
      params = { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }
      get :show, params:, format: :json
      expect(body).not_to have_key("grader_id")
      feedback = body.fetch("submission_comments").last.fetch("submission_comment")
      expect(feedback).to include("comment" => "Review this.", "author_name" => "Anonymous User")
      expect(feedback.keys).not_to include("author_id", "avatar_path")
      user_session(@teacher)
      get :show, params:, format: :json
      expect(response.parsed_body.dig("submission", "grader_id")).to eq @teacher.id
      expect(response.parsed_body.dig("submission", "submission_comments", -1, "submission_comment", "author_id")).to eq @teacher.id
    end

    it "renders json with scores for students" do
      user_session(@student)
      request.accept = Mime[:json].to_s
      get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }, format: :json
      expect(body["id"]).to eq @submission.id
      expect(body["score"]).to eq 10
      expect(body["grade"]).to eq "10"
      expect(body["published_grade"]).to eq "10"
      expect(body["published_score"]).to eq 10
    end

    it "mark read if reading one's own submission" do
      user_session(@student)
      request.accept = Mime[:json].to_s
      @submission.mark_unread(@student)
      @submission.save!
      get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }, format: :json
      expect(response).to be_successful
      submission = Submission.find(@submission.id)
      expect(submission.read?(@student)).to be_truthy
    end

    it "don't mark read if reading someone else's submission" do
      user_session(@teacher)
      request.accept = Mime[:json].to_s
      @submission.mark_unread(@student)
      @submission.mark_unread(@teacher)
      @submission.save!
      get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }, format: :json
      expect(response).to be_successful
      submission = Submission.find(@submission.id)
      expect(submission.read?(@student)).to be_falsey
      expect(submission.read?(@teacher)).to be_falsey
    end

    it "renders json with scores for teachers for unposted submissions" do
      @assignment.ensure_post_policy(post_manually: true)
      request.accept = Mime[:json].to_s
      get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }, format: :json
      expect(body["id"]).to eq @submission.id
      expect(body["score"]).to eq 10
      expect(body["grade"]).to eq "10"
      expect(body["published_grade"]).to eq "10"
      expect(body["published_score"]).to eq 10
    end

    it "renders a submission status pill if the submission has a custom status" do
      @submission.update!(workflow_state: "submitted")
      status = CustomGradeStatus.create!(root_account: @course.root_account, name: "CARROT", color: "#000000", created_by: @teacher)
      @submission.update!(custom_grade_status: status)
      get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }, format: :json
      expect(body["custom_grade_status_id"]).to eq status.id
    end

    it "renders json without scores for students for unposted submissions" do
      user_session(@student)
      @assignment.ensure_post_policy(post_manually: true)
      request.accept = Mime[:json].to_s
      get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }, format: :json
      expect(body["id"]).to eq @submission.id
      expect(body["score"]).to be_nil
      expect(body["grade"]).to be_nil
      expect(body["published_grade"]).to be_nil
      expect(body["published_score"]).to be_nil
    end

    it "renders json without scores for students with an unposted submission for a quiz" do
      quiz = @context.quizzes.create!
      quiz.workflow_state = "available"
      quiz.quiz_questions.create!({ question_data: test_quiz_data.first })
      quiz.save!
      quiz.assignment.ensure_post_policy(post_manually: true)

      quiz_submission = quiz.generate_submission(@student)
      Quizzes::SubmissionGrader.new(quiz_submission).grade_submission

      user_session(@student)
      request.accept = Mime[:json].to_s
      get :show, params: { course_id: @context.id, assignment_id: quiz.assignment.id, id: @student.id }, format: :json
      expect(body["id"]).to eq quiz_submission.submission.id
      expect(body["body"]).to be_nil
    end

    it "renders the page for submitting student who can access the course" do
      user_session(@student)
      @assignment.ensure_post_policy(post_manually: true)
      get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }
      assert_status(200)
      expect(assigns.dig(:js_env, :media_comment_asset_string)).to eq @student.asset_string
    end

    it "does not render the page for submitting student who cannot access the course" do
      user_session(@student)
      @assignment.ensure_post_policy(post_manually: true)
      @course.enrollments.find_by(user: @student).deactivate
      get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }
      assert_unauthorized
    end

    it "renders unauthorized for non-submitting student" do
      new_student = User.create!
      @context.enroll_student(new_student, enrollment_state: "active")
      user_session(new_student)
      get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }
      assert_unauthorized
    end

    it "renders the submission for a teacher" do
      user_session(@teacher)
      get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }
      assert_status(200)
    end

    it "renders the submission for an account admin" do
      user_session(account_admin_user)
      get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }
      assert_status(200)
    end

    it "renders the page for site admin" do
      user_session(site_admin_user)
      get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }
      assert_status(200)
    end

    context "with user id not present in course" do
      before(:once) do
        course_with_student(active_all: true)
        @course.account.enable_service(:avatars)
      end

      it "sets flash error" do
        get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }
        expect(flash[:error]).not_to be_nil
      end

      it "redirects to context assignment url" do
        get :show, params: { course_id: @context.id, assignment_id: @assignment.id, id: @student.id }
        expect(response).to redirect_to(course_assignment_url(@context, @assignment))
      end
    end
  end

  describe "PUT update with student_entered_score" do
    before(:once) do
      @course = course_factory(active_all: true)
      @teacher = teacher_in_course(course: @course, active_all: true).user
      @student = student_in_course(course: @course, active_all: true).user
    end

    context "with regular assignment" do
      before(:once) do
        @assignment = @course.assignments.create!(title: "Regular Assignment", points_possible: 10)
        @submission = @assignment.grade_student(@student, grade: "5", grader: @teacher).first
      end

      before { user_session(@student) }

      it "updates student_entered_score for regular assignment" do
        put :update,
            params: {
              course_id: @course.id,
              assignment_id: @assignment.id,
              id: @student.id,
              submission: { student_entered_score: 8 }
            },
            format: :json
        expect(response).to have_http_status(:ok)
        expect(@submission.reload.student_entered_score).to eq(8.0)
      end

      it "clears student_entered_score when set to null" do
        @submission.update!(student_entered_score: 7)
        put :update,
            params: {
              course_id: @course.id,
              assignment_id: @assignment.id,
              id: @student.id,
              submission: { student_entered_score: nil }
            },
            format: :json
        expect(response).to have_http_status(:ok)
        expect(@submission.reload.student_entered_score).to be_nil
      end

      it "does not allow updating deleted assignments" do
        @assignment.destroy
        put :update,
            params: {
              course_id: @course.id,
              assignment_id: @assignment.id,
              id: @student.id,
              submission: { comment: "test comment" }
            },
            format: :json
        expect(response).to have_http_status(:not_found)
      end
    end
  end
end
