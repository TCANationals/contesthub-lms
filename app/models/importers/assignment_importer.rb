# frozen_string_literal: true

#
# Copyright (C) 2014 - present Instructure, Inc.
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

module Importers
  class AssignmentImporter < Importer
    SUBMISSION_TYPES = %w[none not_graded on_paper online_quiz online_text_entry online_upload online_url
                          media_recording student_annotation].freeze
    ATTRIBUTES_FOR_DATE_SHIFT = %i[due_at lock_at unlock_at needs_update_cached_due_dates].freeze

    self.item_class = Assignment

    def self.process_migration(data, migration)
      assignments = data["assignments"] || []

      create_assignments(assignments, migration)

      if migration.for_common_cartridge? && !migration.import_everything?
        assignments = assignments.select { |assignment| migration.import_object?("assignments", assignment["migration_id"]) }
      end
      migration_ids = assignments.filter_map { |m| m["assignment_id"] }
      return if migration_ids.empty?

      conn = Assignment.connection
      cases = []
      max = migration.context.assignments.pluck(:position).compact.max || 0
      assignments.each_with_index { |m, idx| cases << " WHEN migration_id=#{conn.quote(m["assignment_id"])} THEN #{max + idx + 1} " if m["assignment_id"] }
      unless cases.empty?
        conn.execute("UPDATE #{Assignment.quoted_table_name} SET position=CASE #{cases.join(" ")} ELSE NULL END WHERE context_id=#{migration.context.id} AND context_type=#{conn.quote(migration.context.class.to_s)} AND migration_id IN (#{migration_ids.map { |id| conn.quote(id) }.join(",")})")
      end
    end

    def self.create_assignments(assignments, migration)
      assignment_records = []
      context = migration.context

      AssignmentGroup.suspend_callbacks(:update_student_grades) do
        Assignment.suspend_callbacks(:update_submissions_later) do
          assignments.each do |assign|
            next unless migration.import_object?("assignments", assign["migration_id"])

            begin
              assignment_records << import_from_migration(assign, context, migration, nil, nil)
            rescue
              migration.add_import_warning(t("#migration.assignment_type", "Assignment"), assign[:title], $!)
            end
          end
        end
      end

      if context.respond_to?(:assignment_group_no_drop_assignments) && context.assignment_group_no_drop_assignments
        context.assignments.active.where.not(migration_id: nil)
               .where(assignment_group_id: context.assignment_group_no_drop_assignments.values).each do |item|
          if (group = context.assignment_group_no_drop_assignments[item.migration_id])
            AssignmentGroup.add_never_drop_assignment(group, item)
          end
        end
      end

      assignment_records.compact!

      context.clear_todo_list_cache(:admins) if context.is_a?(Course)
    end

    def self.import_from_migration(hash, context, migration, item = nil, quiz = nil)
      hash = hash.with_indifferent_access
      return nil if hash[:submission_format] == "discussion_topic"

      Array(hash[:submission_types]).each do |types|
        types.to_s.split(",").each do |type|
          return nil if type == "discussion_topic"
          raise Canvas::Migration::Error, I18n.t("Unsupported assignment submission type.") unless SUBMISSION_TYPES.include?(type)
        end
      end
      return nil if hash[:migration_id] && hash[:assignments_to_import] && !hash[:assignments_to_import][hash[:migration_id]]
      Canvas::Migration::MigratorHelper.validate_common_dates!(hash)

      item ||= Assignment.where(context_type: context.class.to_s, context_id: context, id: hash[:id]).first
      item ||= Assignment.where(context_type: context.class.to_s, context_id: context, migration_id: hash[:migration_id]).first if hash[:migration_id]

      item ||= context.assignments.temp_record # new(:context => context)

      item.updating_user = migration.user
      item.saved_by = :migration
      new_record = item.new_record?

      item.title = hash[:title]
      item.title = I18n.t("untitled assignment") if item.title.blank?
      item.time_zone_edited = hash[:time_zone_edited] if hash.key?(:time_zone_edited)
      item.migration_id = hash[:migration_id]
      if new_record || item.deleted?
        item.workflow_state = if item.can_unpublish?
                                hash[:workflow_state] || "published"
                              else
                                "published"
                              end
      end
      if hash[:instructions_in_html] == false
        extend TextHelper
      end

      description = ""
      if hash[:instructions_in_html] == false
        description += migration.convert_text(hash[:description] || "")
        description += migration.convert_text(hash[:instructions] || "")
      else
        description += migration.convert_html(hash[:description] || "", :assignment, hash[:migration_id], :description)
        description += migration.convert_html(hash[:instructions] || "", :assignment, hash[:migration_id], :description)
      end
      description += Attachment.attachment_list_from_migration(context, hash[:attachment_ids])
      item.description = description

      if hash[:freeze_on_copy]
        item.freeze_on_copy = true
        item.copied = true
        item.copying = true
      end
      if hash[:submission_types].present?
        item.submission_types = hash[:submission_types]
      elsif ["online_upload", "textwithattachments"].include?(hash[:submission_format])
        item.submission_types = "online_upload,online_text_entry"
      elsif ["online_text_entry"].include?(hash[:submission_format])
        item.submission_types = "online_text_entry"
      elsif ["webpage"].include?(hash[:submission_format])
        item.submission_types = "online_upload"
      elsif ["online_quiz"].include?(hash[:submission_format])
        item.submission_types = "online_quiz"
      end
      item.saved_by = :quiz if item.submission_types == "online_quiz"

      if hash[:grading_type]
        item.grading_type = hash[:grading_type]
        item.points_possible = hash[:points_possible]
      elsif (grading = hash[:grading])
        hash[:due_at] ||= grading[:due_at] || grading[:due_date]
        hash[:assignment_group_migration_id] ||= grading[:assignment_group_migration_id]
        case grading[:grade_type]
        when /numeric|points/i
          item.points_possible = grading[:points_possible] ? grading[:points_possible].to_f : 10
        when /alphanumeric|letter_grade/i
          item.grading_type = "letter_grade"
          item.points_possible = grading[:points_possible] ? grading[:points_possible].to_f : 100
        when "rubric"
          hash[:rubric_migration_id] ||= grading[:rubric_id]
        when "not_graded"
          item.submission_types = "not_graded"
        end
      end

      associate_assignment_group(hash, context, item)

      if item.points_possible.to_i < 0
        item.points_possible = 0
      end

      item.allowed_attempts = hash[:allowed_attempts] if hash[:allowed_attempts]

      item.needs_update_cached_due_dates = true if new_record || item.update_cached_due_dates?

      if migration.send_item_notifications?
        item.save!
      else
        item.save_without_broadcasting!
      end

      # somewhere in the callstack, save! will call Quiz#update_assignment, and Rails will have helpfully
      # reloaded the quiz's assignment, so we won't know about the changes to the object (in particular,
      # workflow_state) that it did
      item.reload

      rubric = nil
      rubric = context.rubrics.where(migration_id: hash[:rubric_migration_id]).first if hash[:rubric_migration_id]
      rubric ||= context.available_rubric(hash[:rubric_id]) if hash[:rubric_id]
      if rubric
        assoc = rubric.associate_with(item, context, purpose: "grading", skip_updating_points_possible: true, skip_updating_rubric_association_count: true)
        assoc.use_for_grading = !!hash[:rubric_use_for_grading] if hash.key?(:rubric_use_for_grading)
        assoc.hide_score_total = !!hash[:rubric_hide_score_total] if hash.key?(:rubric_hide_score_total)
        assoc.hide_points = !!hash[:rubric_hide_points] if hash.key?(:rubric_hide_points)
        if hash[:saved_rubric_comments]
          assoc.summary_data ||= {}
          assoc.summary_data[:saved_comments] ||= {}
          assoc.summary_data[:saved_comments] = hash[:saved_rubric_comments]
        end
        assoc.skip_updating_points_possible = true
        assoc.skip_updating_rubric_association_count = true
        assoc.save

        item.points_possible ||= rubric.points_possible if item.infer_grading_type == "points"
      end

      if hash[:assignment_overrides]
        added_overrides = false
        hash[:assignment_overrides].each do |o|
          override = item.assignment_overrides.where(o.slice(:set_type, :set_id)).first
          override ||= item.assignment_overrides.build
          override.set_type = o[:set_type]
          override.title = o[:title]
          override.set_id = o[:set_id]
          override.save!
          added_overrides = true
          migration.add_imported_item(override,
                                      key: [item.migration_id, override.set_type, override.set_id].join("/"))
        end
        if hash.key?(:only_visible_to_overrides) && added_overrides
          item.only_visible_to_overrides = hash[:only_visible_to_overrides]
        end
      end

      if hash[:grading_standard_migration_id]
        gs = context.grading_standards.where(migration_id: hash[:grading_standard_migration_id]).first
        item.grading_standard = gs if gs
      elsif hash[:grading_standard_id] && migration
        gs = GradingStandard.for(context).where(id: hash[:grading_standard_id]).first unless migration.cross_institution?
        if gs
          item.grading_standard = gs if gs
        else
          migration.add_warning(t("errors.import.grading_standard_not_found", %(The assignment "%{title}" referenced a grading scheme that was not found in the target course's account chain.), title: hash[:title]))
        end
      end
      if quiz
        item.quiz = quiz
      elsif hash[:quiz_migration_id]
        if (q = context.quizzes.where(migration_id: hash[:quiz_migration_id]).first) &&
           (!item.quiz || item.quiz.id == q.id)
          # the quiz is published because it has an assignment
          q.assignment = item
          q.generate_quiz_data
          q.published_at = Time.zone.now
          q.workflow_state = "available"
          q.save
        end
        item.submission_types = "online_quiz"
        item.saved_by = :quiz
      end

      hash[:due_at] ||= hash[:due_date] if hash.key?(:due_date)

      %i[due_at lock_at unlock_at].each do |key|
        if hash[key].present?
          item.send :"#{key}=", Canvas::Migration::MigratorHelper.get_utc_time_from_timestamp(hash[key])
        end
      end

      if hash[:has_group_category]
        if migration.context.feature_enabled?(:migrate_assignment_group_categories)
          item.group_category = context.group_categories.active.where(name: hash[:group_category]).first_or_create
        else
          item.group_category = context.group_categories.active.where(name: hash[:group_category]).first
          item.group_category ||= context.group_categories.active.where(name: t("Project Groups")).first_or_create
        end
      end

      %i[grade_group_students_individually
         allowed_extensions
         position
         omit_from_final_grade
         hide_in_gradebook].each do |prop|
        item.send(:"#{prop}=", hash[prop]) unless hash[prop].nil?
      end

      set_annotatable_attachment(item, hash, context)

      migration.add_imported_item(item)

      item.needs_update_cached_due_dates = true if new_record || item.update_cached_due_dates?
      if Account.site_admin.feature_enabled?(:pre_date_shift_for_assignment_importing)
        try_to_save_with_date_shift(item, migration)
      else
        item.save_without_broadcasting!
      end

      # Old cartridges must not release grades that previously required review.
      post_manually = hash.dig(:post_policy, :post_manually) || hash[:anonymous_grading] == true || hash[:moderated_grading] == true
      item.post_policy.update!(post_manually: !!post_manually)

      item
    end

    def self.set_annotatable_attachment(assignment, hash, context)
      return unless hash[:annotatable_attachment_migration_id].present? && assignment.annotated_document?

      attachment = context.attachments.find_by(migration_id: hash[:annotatable_attachment_migration_id])
      return if attachment.blank? || attachment.deleted?

      # Move this to the correct folder (creating the folder in the process) if
      # it's not already there
      attachment.update!(folder: context.student_annotation_documents_folder)
      attachment.move_to_bottom if attachment.saved_change_to_folder_id?
      assignment.annotatable_attachment = attachment
    end

    def self.try_to_save_with_date_shift(item, migration)
      unless migration.date_shift_options
        item.save_without_broadcasting!
        return item
      end
      shift_options = CourseContentImporter.shift_date_options_from_migration(migration)

      original_due_at = item.due_at
      original_lock_at = item.lock_at
      original_unlock_at = item.unlock_at
      original_needs_update_cached_due_dates = item.needs_update_cached_due_dates

      item.due_at = CourseContentImporter.shift_date(item.due_at, shift_options) if item.due_at
      item.lock_at = CourseContentImporter.shift_date(item.lock_at, shift_options) if item.lock_at
      item.unlock_at = CourseContentImporter.shift_date(item.unlock_at, shift_options) if item.unlock_at
      item.needs_update_cached_due_dates ||= item.update_cached_due_dates?

      if item.invalid? && CourseContentImporter.error_on_dates?(item, ATTRIBUTES_FOR_DATE_SHIFT)
        migration.add_warning(t("Couldn't adjust dates on assignment %{name} (ID %{id})", name: item.title, id: item.id&.to_s))

        item.errors.delete(:due_at)
        item.due_at = original_due_at
        item.errors.delete(:lock_at)
        item.lock_at = original_lock_at
        item.errors.delete(:unlock_at)
        item.unlock_at = original_unlock_at
        item.errors.delete(:needs_update_cached_due_dates)
        item.needs_update_cached_due_dates = original_needs_update_cached_due_dates
      end

      item.save_without_broadcasting!
      item
    end

    def self.associate_assignment_group(hash, context, item)
      if hash[:assignment_group_migration_id]
        item.assignment_group = context.assignment_groups.active.where(migration_id: hash[:assignment_group_migration_id]).first
      end
      item.assignment_group ||= context.assignment_groups.active.where(name: t(:imported_assignments_group, "Imported Assignments")).first_or_create
    end
  end
end
