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
  class QuizGroupImporter < Importer
    self.item_class = Quizzes::QuizGroup

    def self.import_from_migration(hash, context, quiz, question_data, position = nil, migration = nil)
      hash = hash.with_indifferent_access
      item ||= Quizzes::QuizGroup.where(quiz_id: quiz, migration_id: hash[:migration_id].try(:to_s)).first
      item ||= quiz.quiz_groups.temp_record
      item.migration_id = hash[:migration_id]
      item.question_points = hash[:question_points]
      item.pick_count = hash[:pick_count]
      item.position = position
      item.name = hash[:title] || t("#quizzes.quiz_group.question_group", "Question Group")
      item.assessment_question_bank = nil
      if (key = hash[:question_bank_migration_id])
        bank = context.assessment_question_banks.find_by(migration_id: key)
        if !bank && migration&.for_course_copy? && migration.user && !migration.cross_institution?
          # Resolve external references only against banks actually linked by
          # the source course, never by a database ID supplied in an archive.
          question_data[:source_banks] ||= source_banks(migration)
          bank = question_data[:source_banks][key]
          if bank && !bank.grants_right?(migration.user, :read) && !(bank.context_type == "Account" && context.account_chain_ids.include?(bank.context_id))
            migration.add_warning(t("#quizzes.quiz_group.errors.no_permissions", "User didn't have permission to reference question bank in quiz group %{group_name}", group_name: item.name))
            bank = nil
          end
        elsif !bank
          migration&.add_warning(t("#quizzes.quiz_group.errors.no_bank", "Couldn't find the question bank for quiz group %{group_name}", group_name: item.name))
        end
        item.assessment_question_bank = bank
      end
      item.save!
      hash[:questions].each_with_index do |question, i|
        aq = question[:question_type] == "text_only_question" ? question : question_data[:aq_data][question[:migration_id]]
        next unless aq

        Importers::QuizQuestionImporter.import_from_migration(aq,
                                                              question,
                                                              i + 1,
                                                              question_data[:qq_ids][quiz.migration_id],
                                                              context,
                                                              migration,
                                                              quiz,
                                                              item)
      end

      item
    end

    def self.source_banks(migration)
      source = migration.source_course
      source.shard.activate do
        bank_ids = Quizzes::QuizGroup.where(quiz_id: source.quizzes.active.select(:id)).select(:assessment_question_bank_id)
        global = migration.use_global_identifiers?
        AssessmentQuestionBank.active.where(id: bank_ids).where.not(context: source).index_by do |bank|
          CC::CCHelper.create_key(bank, global:)
        end
      end
    end
  end
end
