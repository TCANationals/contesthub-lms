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
#

module SpeedGrader
  class Assignment
    include GradebookSettingsHelpers
    include CoursesHelper
    include Api::V1::SubmissionComment
    include Rails.application.routes.url_helpers

    def initialize(assignment, current_user, avatars: false)
      @assignment = assignment
      @avatars = avatars
      @current_user = current_user
    end

    def json
      return unless assignment.can_view_speed_grader?(current_user)

      Attachment.skip_thumbnails = true
      submission_json_fields = %i[
        id
        submitted_at
        workflow_state
        grade
        grade_matches_current_submission
        graded_at
        submission_type
        score
        points_deducted
        assignment_id
        grading_period_id
        excused
        updated_at
        attempt
        posted_at
        redo_request
        cached_due_date
        sticker
        user_id
      ]

      submission_json_fields <<
        (
          if Account.site_admin.feature_enabled?(:custom_gradebook_statuses)
            :custom_grade_status_id
          end
        )

      attachment_json_fields = %i[
        id
        comment_id
        content_type
        context_id
        context_type
        display_name
        filename
        mime_class
        size
        submitter_id
        workflow_state
        viewed_at
      ]

      enrollment_json_fields = %i[course_section_id workflow_state user_id]

      res =
        assignment.as_json(
          include: [{ context: { only: :id } }, :rubric_association],
          include_root: false
        )

      res["context"]["concluded"] = assignment.context.concluded?
      res["post_manually"] = assignment.post_manually?

      student_methods = display_avatars? ? [:avatar_path] : []

      res[:context][:rep_for_student] = {}
      includes = gradebook_includes(user: current_user, course:)
      students =
        assignment.representatives(
          user: current_user,
          includes:,
          group_id: group_id_filter,
          section_id: section_id_filter,
          ignore_student_visibility: true
        ) { |rep, others| others.each { |s| res[:context][:rep_for_student][s.id] = rep.id } }

      num_students = students.length
      students = students.sort_by.with_index do |student, idx|
        # Ensure that any test students are sorted last. sort_by is not stable,
        # so return idx for real students to preserve their original order.
        (student.preferences[:fake_student] == true) ? num_students + idx : idx
      end

      enrollments =
        course.apply_enrollment_visibility(
          gradebook_enrollment_scope(user: current_user, course:),
          current_user,
          nil,
          include: includes
        )

      includes = [
        { versions: :versionable },
        :quiz_submission,
        :user,
        :assignment
      ]
      includes << (assignment.grade_as_group? ? :all_submission_comments_for_groups : :all_submission_comments)
      # Never pair an older rubric with a newer, writable grading revision.
      submissions = assignment.submissions.where(user_id: students).preload(*includes).load
      current_user_rubric_assessments = assignment.visible_rubric_assessments_for(current_user)
      rubric_assessments_by_user_id = current_user_rubric_assessments.group_by(&:user_id)

      res[:context][:students] =
        students.map do |student|
          json =
            student.as_json(
              include_root: false,
              methods: student_methods,
              only: %i[name id sortable_name uuid]
            )
          json[:rubric_assessments] = rubric_assessments_by_user_id.fetch(student.id, []).map do |assessment|
            assessment.as_json(methods: [:assessor_name], include_root: false)
          end
          json[:fake_student] = !!student.preferences[:fake_student]
          json
        end

      res[:context][:active_course_sections] =
        assignment
        .context
        .sections_visible_to(current_user, assignment.sections_with_visibility(current_user))
        .map { |section| section.as_json(include_root: false, only: %i[id name]) }

      res[:context][:enrollments] =
        enrollments.map do |enrollment|
          enrollment.as_json(include_root: false, only: enrollment_json_fields)
        end
      res[:context][:quiz] =
        assignment.quiz.as_json(include_root: false, only: [:anonymous_submissions])

      attachment_includes = %i[root_attachment last_attachment_upload_status folder]

      # Preload attachments for later looping
      attachments_for_submission =
        ::Submission.bulk_load_attachments_for_submissions(
          submissions,
          preloads: attachment_includes
        )

      # Preloading submission history versioned attachments
      submission_histories = submissions.map(&:submission_history).flatten
      ::Submission.bulk_load_versioned_attachments(
        submission_histories,
        preloads: attachment_includes
      )

      res[:too_many_quiz_submissions] = too_many = assignment.too_many_qs_versions?(submissions)
      qs_versions = assignment.quiz_submission_versions(submissions, too_many)

      enrollment_types_by_id = enrollments.each_with_object({}) { |e, h| h[e.user_id] ||= e.type }

      if assignment.quiz
        if assignment.quiz.assignment_overrides.to_a.count(&:active?) == 0
          assignment.quiz.has_no_overrides = true
        else
          assignment.quiz.context.preload_user_roles!
        end
      end

      res[:submissions] =
        submissions.map do |sub|
          submission_methods = %i[
            submission_history
            late
            entered_score
            entered_grade
            seconds_late
            missing
            late_policy_status
            word_count
          ]
          json =
            sub
            .as_json(
              include_root: false,
              methods: submission_methods,
              only: submission_json_fields
            )
            .merge("from_enrollment_type" => enrollment_types_by_id[sub.user_id], "grading_revision" => sub.grading_revision)

          submission_comments = sub.visible_submission_comments_for(current_user)
          json[:submission_comments] =
            visible_submission_comments_json(
              assignment:,
              course:,
              current_user:,
              avatars: display_avatars?,
              submission_comments:
            )
          json[:has_postable_comments] = sub.postable_comments?
          json[:proxy_submitter] = sub.proxy_submitter&.short_name
          json[:proxy_submitter_id] = sub.proxy_submitter_id

          # We get the attachments this way to avoid loading the
          # attachments again via the submission method that creates a
          # new query.
          json["attachments"] =
            attachments_for_submission[sub].map do |att|
              att.as_json(only: %i[mime_class comment_id id submitter_id])
            end

          if json["submission_history"] && (assignment.quiz.nil? || too_many)
            json["submission_history"] =
              json["submission_history"].map do |version|
                # to avoid a call to the DB in Submission#missing?
                version.assignment = sub.assignment
                version_methods = %i[
                  versioned_attachments
                  late
                  missing
                  late_policy_status
                  word_count
                ]
                version
                  .as_json(only: submission_json_fields, methods: version_methods)
                  .tap do |version_json|
                    version_json["submission"]["proxy_submitter"] =
                      version.proxy_submitter&.short_name
                    version_json["submission"]["proxy_submitter_id"] = version.proxy_submitter_id

                    if version_json["submission"] &&
                       version_json["submission"]["versioned_attachments"]
                      version_json["submission"]["versioned_attachments"].map! do |a|
                        a
                          .as_json(only: attachment_json_fields)
                          .tap do |attachment_json|
                            attachment_json[:attachment].merge!(
                              {
                                view_inline_ping_url:
                                  assignment_file_inline_view_path(assignment.id, a.id),
                                document_preview_url: a.document_preview_url(submission_id: sub.id, attempt: version.attempt),
                                upload_status: AttachmentUploadStatus.upload_status(a)
                              }
                            )
                            attachment_json[:attachment][:word_count] = a.word_count
                          end
                      end
                    end
                  end
              end
          elsif assignment.quiz && sub.quiz_submission
            json["submission_history"] =
              qs_versions[sub.quiz_submission.id].map do |v|
                # don't use v.model, because these are huge objects, and can be significantly expensive
                # to instantiate an actual AR object deserializing and reserializing the inner YAML
                qs = YAML.safe_load(v.yaml)

                # Returns the id of the Submission, but this may be too ambiguous.
                # In the future, we may want to return both a quiz_id and a
                # submission_id and let clients handle it themselves.
                {
                  submission: {
                    grade: qs["score"],
                    id: sub.id,
                    show_grade_in_dropdown: true,
                    submitted_at: qs["finished_at"],
                    late: Quizzes::QuizSubmission.late_from_attributes?(qs, assignment.quiz, sub),
                    version: v.number
                  }
                }
              end
          end

          json
        end

      res[:GROUP_GRADING_MODE] = assignment.grade_as_group?
      res[:HAS_GROUPS] = assignment.has_groups?

      StringifyIds.recursively_stringify_ids(res)
    ensure
      Attachment.skip_thumbnails = nil
    end

    private

    attr_reader :assignment, :avatars, :current_user

    def course
      assignment.context
    end

    def display_avatars?
      avatars && !assignment.grade_as_group?
    end

    def group_id_filter
      return nil unless course.filter_speed_grader_by_student_group?
      group_id =
        current_user.get_latest_preference_setting_by_key(:gradebook_settings, course.global_id, "filter_rows_by", "student_group_ids")

      # If we selected a group that is now deleted, don't use it
      Group.active.where(id: group_id).exists? ? group_id : nil
    end

    def section_id_filter
      if Account.site_admin.feature_enabled?(:multiselect_gradebook_filters)
        current_user
          .get_preference(:gradebook_settings, course.global_id)
          &.dig("filter_rows_by", "section_ids")
      else
        current_user
          .get_preference(:gradebook_settings, course.global_id)
          &.dig("filter_rows_by", "section_id")
      end
    end
  end
end
