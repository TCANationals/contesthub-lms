# frozen_string_literal: true

#
# Copyright (C) 2013 - present Instructure, Inc.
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

class UserMerge
  def self.from(user)
    new(user)
  end

  attr_reader :from_user
  attr_accessor :target_user, :data, :merge_data

  def initialize(from_user)
    @from_user = from_user
    @target_user = nil
    @merge_data = nil
    @data = []
  end

  def pseudonyms_to_move_in_this_shard
    Pseudonym.where(user_id: from_user)
  end

  def handle_instructure_identity(pseudonyms_to_move) end

  def into(target_user, merger: nil, source: nil)
    return unless target_user
    return if target_user == from_user
    raise "cannot merge a test student" if from_user.preferences[:fake_student] || target_user.preferences[:fake_student]

    @target_user = target_user
    @merger = merger
    target_user.associate_with_shard(from_user.shard, :shadow)
    # we also store records for the from_user on the target shard for a split
    from_user.associate_with_shard(target_user.shard, :shadow)
    target_user.shard.activate do
      @merge_data = UserMergeData.create!(user: target_user, from_user:, workflow_state: "merging")
      @merge_data.items.create!(user: target_user, item_type: "logs", item: { merger_id: merger.id, source: }.to_s) if merger || source

      items = []
      if target_user.avatar_state == :none && from_user.avatar_state != :none
        %i[avatar_image_source avatar_image_url avatar_image_updated_at avatar_state].each do |attr|
          items << merge_data.items.new(user: from_user, item_type: attr.to_s, item: from_user[attr]) if from_user[attr]
          target_user[attr] = from_user[attr]
        end
      end

      # record the users names and preferences in case of split.
      items << merge_data.items.new(user: from_user, item_type: "user_name", item: from_user.name)
      items << merge_data.items.new(user: target_user, item_type: "user_name", item: target_user.name)
      UserMergeDataItem.bulk_insert_objects(items)

      # bulk insert doesn't play nice with the hash values of preferences.
      merge_data.items.create!(user: from_user, item_type: "user_preferences", item: from_user.preferences)
      merge_data.items.create!(user: target_user, item_type: "user_preferences", item: target_user.preferences)

      copy_migrated_preferences # uses new rows to store preferences
      prefs = from_user.preferences
      target_user.preferences = target_user.preferences.merge(prefs)
      target_user.save if target_user.changed?

      access_token_ids = from_user.access_tokens.shard(from_user).pluck(:id)
      merge_data.items.create!(user: from_user, item_type: "access_token_ids", item: access_token_ids) unless access_token_ids.empty?
    end

    %i[strong weak shadow].each do |strength|
      from_user.associated_shards(strength).each do |shard|
        target_user.associate_with_shard(shard, strength)
      end
    end

    copy_favorites
    handle_communication_channels
    destroy_conflicting_module_progressions
    move_enrollments

    Shard.with_each_shard(from_user.associated_shards + from_user.associated_shards(:weak) + from_user.associated_shards(:shadow)) do
      max_position = Pseudonym.where(user_id: target_user).ordered.last.try(:position) || 0

      # Modify to not include inst pseudonym
      pseudonyms_to_move = pseudonyms_to_move_in_this_shard

      merge_data.add_more_data(pseudonyms_to_move)
      handle_instructure_identity(pseudonyms_to_move)
      pseudonyms_to_move.update_all(["updated_at=NOW(), user_id=?, position=position+?", target_user, max_position])

      target_user.communication_channels.email.unretired.each do |cc|
        Rails.cache.delete([cc.path, "invited_enrollments2"].cache_key)
      end

      handle_submissions


      account_users = AccountUser.where(user_id: from_user).to_a
      merge_data.add_more_data(account_users)
      # move account_users that won't violate the unique index, then soft-delete the rest
      existing_target_au = AccountUser.where(user_id: target_user).index_by { |au| [au.role_id, au.account_id] }
      movable_ids = account_users.filter_map { |au| au.id unless existing_target_au.key?([au.role_id, au.account_id]) }
      if movable_ids.any?
        AccountUser.where(id: movable_ids).update_all(user_id: target_user.id, updated_at: Time.now.utc)
      end
      # for conflicting records, reactivate the target's if the from_user's was active
      account_users.each do |au|
        target_au = existing_target_au[[au.role_id, au.account_id]]
        next unless target_au

        if au.active? && !target_au.active?
          merge_data.build_more_data([target_au], user: target_user, data:)
          target_au.reactivate!
        end
      end
      # soft-delete any remaining from_user account_users that couldn't be moved
      AccountUser.where(user_id: from_user).find_each do |au|
        au.current_user = @merger
        au.destroy
      end
      target_user.clear_adminable_accounts_cache! if account_users.any?

      attachments = Attachment.where(user_id: from_user)
      merge_data.add_more_data(attachments)

      updates = {}
      %w[access_tokens
         asset_user_accesses
         context_module_progressions
         group_memberships
         rubric_assessments
         wiki_pages].each do |key|
        updates[key] = "user_id"
      end
      updates["submission_comments"] = "author_id"
      updates = updates.to_a
      version_updates = ["rubric_assessments", "wiki_pages"]
      touching_updates = ["access_tokens", "group_memberships"]
      updates.each do |table, column|
        klass = table.classify.constantize
        if klass.new.respond_to?(:"#{column}=")
          scope = klass.where(column => from_user.id)
          klass.transaction do
            if version_updates.include?(table)
              update_versions(scope, table, column)
            end

            update = { column => target_user.id }
            if touching_updates.include?(table) && klass.column_names.include?("updated_at")
              update[:updated_at] = Time.now.utc
            end
            scope.in_batches(of: 1000).update_all(update)
          end
        end
      rescue => e
        Rails.logger.error "migrating #{table} column #{column} failed: #{e}"
      end

      merge_data.bulk_insert_merge_data(data) unless data.empty?
      @data = []
      Enrollment.delay.recompute_due_dates_and_scores(target_user.id)
    end
    Attachment.delay.migrate_attachments(from_user, target_user)

    from_user.reload
    target_user.reload
    target_user.update_account_associations
    # we need to ensure root_account_ids field is up to date for the user
    # as it is leveraged by DAP to determine the root account of a user
    target_user.update_root_account_ids_later
    target_user.clear_caches
    from_user.update!(merged_into_user: target_user)
    from_user.destroy
    @merge_data.workflow_state = "active"
    @merge_data.save!
  rescue => e
    @merge_data&.update_attribute(:workflow_state, "failed")
    @merge_data&.items&.create!(user: target_user, item_type: "merge_error", item: e.backtrace.unshift(e.message))
    Canvas::Errors.capture(e, type: :user_merge, merge_data_id: @merge_data&.id, from_user_id: from_user&.id, target_user_id: target_user&.id)
    raise
  end

  def copy_favorites
    from_user.favorites.preload(:context).find_each do |f|
      # don't attempt to create a favorite if the context is missing
      next unless f.context.present?

      target_user.favorites.find_or_create_by(context: f.context)
    end
  end

  def translate_course_id_or_asset_string(key)
    id = key.is_a?(String) ? key.split("_").last : key
    new_id = Shard.relative_id_for(id, from_user.shard, target_user.shard)
    key.is_a?(String) ? [key.split("_").first, new_id].join("_") : new_id
  end

  def copy_migrated_preferences
    from_values = from_user.user_preference_values.to_a
    target_values = target_user.user_preference_values.to_a.index_by { |r| [r.key, r.sub_key] }

    new_record_hashes = []
    existing_record_updates = {}

    from_values.each do |from_record|
      key = from_record.key
      sub_key = from_record.sub_key
      value = from_record.value
      if from_user.shard != target_user.shard
        case key
        when "custom_colors"
          value = value.transform_keys { |id| translate_course_id_or_asset_string(id) }
        when "course_nicknames"
          sub_key = translate_course_id_or_asset_string(sub_key)
        end
      end

      if (existing_record = target_values[[key, sub_key]])
        existing_record_updates[existing_record] = value
      else
        new_record_hashes << { user_id: target_user.id, key:, sub_key: sub_key&.to_json, value: value.to_yaml }
      end
    end
    target_user.shard.activate do
      UserPreferenceValue.bulk_insert(new_record_hashes)
      existing_record_updates.each do |record, new_value|
        UserPreferenceValue.where(id: record).update_all(value: new_value)
      end
    end
  end

  def handle_communication_channels
    max_position = target_user.communication_channels.last&.position&.+(1) || 0
    to_retire_ids = []
    known_ccs = target_user.communication_channels.pluck(:id)
    from_user.communication_channels.each do |cc|
      # have to find conflicting CCs, and make sure we don't have conflicts
      target_cc = detect_conflicting_cc(cc)

      if !target_cc && from_user.shard != target_user.shard
        User.clone_communication_channel(cc, target_user, max_position)
        new_cc = target_user.communication_channels.where.not(id: known_ccs).take
        known_ccs << new_cc.id
        merge_data.build_more_data([new_cc], user: target_user, workflow_state: "non_existent", data:)
      end

      next unless target_cc

      to_retire = identify_to_retire(cc, target_cc, max_position)
      next unless to_retire

      to_retire_ids << to_retire.id
    end

    finish_ccs(max_position, to_retire_ids)
  end

  def detect_conflicting_cc(source_cc)
    target_user.communication_channels.detect do |c|
      c.path.casecmp?(source_cc.path) && c.path_type == source_cc.path_type
    end
  end

  def finish_ccs(max_position, to_retire_ids)
    if from_user.shard == target_user.shard
      from_user.shard.activate do
        ccs = CommunicationChannel.where(id: to_retire_ids).where.not(workflow_state: "retired")
        merge_data.build_more_data(ccs, data:) unless to_retire_ids.empty?
        ccs.update_all(workflow_state: "retired") unless to_retire_ids.empty?
      end
      scope = from_user.communication_channels.where.not(workflow_state: "retired")
      scope = scope.where.not(id: to_retire_ids) unless to_retire_ids.empty?
      unless scope.empty?
        merge_data.build_more_data(scope, data:)
        scope.touch_all
        scope.update_all(["user_id=?, position=position+?, root_account_ids='{?}'", target_user, max_position, target_user.root_account_ids])
      end
    else
      handle_cross_shard_cc
    end
    merge_data.bulk_insert_merge_data(data) unless data.empty?
    @data = []
  end

  def handle_cross_shard_cc
    ccs = from_user.communication_channels.where.not(workflow_state: "retired")
    merge_data.build_more_data(ccs, data:) unless ccs.empty?
    ccs.update_all(workflow_state: "retired") unless ccs.empty?
  end

  def identify_to_retire(source_cc, target_cc, max_position)
    # we prefer keeping the "most" active one, preferring the target user if they're equal
    # the comments inline show all the different cases, with the source cc on the left,
    # target cc on the right.  The * indicates the CC that will be retired in order
    # to resolve the conflict
    target_cc.reload

    if target_cc.active?
      # retired, active
      # unconfirmed*, active
      # active*, active
      to_retire = source_cc
    elsif source_cc.active?
      # active, unconfirmed*
      # active, retired
      # target_cc will not be able to be restored on split, but it is either unconfirmed or retired so nbd
      target_cc.destroy_permanently!
      if from_user.shard != target_user.shard
        User.clone_communication_channel(source_cc, target_user, max_position)
      end
    elsif target_cc.unconfirmed? # rubocop:disable Lint/DuplicateBranch
      # unconfirmed*, unconfirmed
      # retired, unconfirmed
      to_retire = source_cc
    elsif source_cc.unconfirmed? # rubocop:disable Lint/DuplicateBranch
      # unconfirmed, retired
      # target_cc will not be able to be restored on split, but it is either unconfirmed or retired so nbd
      target_cc.destroy_permanently!
      if from_user.shard != target_user.shard
        User.clone_communication_channel(source_cc, target_user, max_position)
      # elsif (to_retire = source_cc) # rubocop:disable Layout/CommentIndentation
        # retired, retired
      end
    end
    to_retire
  end

  def destroy_conflicting_module_progressions
    # there is a unique index on the context_module_progressions table
    # we need to delete all the conflicting context_module_progressions
    # without impacting the users module progress and without having to
    # recalculate the progressions.
    # find all the modules progressions and delete the most restrictive
    # context_module_progressions
    ContextModuleProgression
      .where(context_module_progressions: { user_id: from_user.id })
      .where("EXISTS (SELECT *
                     FROM #{ContextModuleProgression.quoted_table_name} cmp2
                     WHERE context_module_progressions.context_module_id=cmp2.context_module_id
                       AND cmp2.user_id = ?)",
             target_user.id).find_each do |cmp|
      ContextModuleProgression
        .where(context_module_id: cmp.context_module_id, user_id: [from_user, target_user])
        .order(Arel.sql("CASE WHEN workflow_state = 'completed' THEN 0
                       WHEN workflow_state = 'started' THEN 1
                       WHEN workflow_state = 'unlocked' THEN 2
                       WHEN workflow_state = 'locked' THEN 3
                       END DESC")).first.destroy
    end
  end

  def conflict_scope
    Enrollment
      .select("type, role_id, course_section_id")
      .group("type, role_id, course_section_id")
      .having("COUNT(*) > 1")
  end

  def enrollment_conflicts(enrollment, users)
    scope = Enrollment
            .where(type: enrollment.type,
                   role_id: enrollment.role_id,
                   course_section_id: enrollment.course_section_id)

    scope.where(user_id: users)
  end

  def enrollment_keeper(scope)
    # prefer active enrollments to have no impact to the end user.
    # then just keep the newest one.
    scope.order(Arel.sql("CASE WHEN workflow_state='active' THEN 1
                          WHEN workflow_state='invited' THEN 2
                          WHEN workflow_state='creation_pending' THEN 3
                          WHEN workflow_state='completed' THEN 4
                          WHEN workflow_state='rejected' THEN 5
                          WHEN workflow_state='inactive' THEN 6
                          WHEN workflow_state='deleted' THEN 7
                          ELSE 8
                          END, updated_at DESC")).first
  end

  def update_enrollment_state(scope, keeper)
    # update the record on the target user to the better state of the from users enrollment
    enrollment_ids = Enrollment.where(id: scope).where.not(id: keeper).pluck(:id)
    Enrollment.where(id: enrollment_ids).update_all(workflow_state: keeper.workflow_state)
    EnrollmentState.force_recalculation(enrollment_ids)

    # mark the would be keeper from the from_user as deleted so it will not be moved later
    keeper.destroy
  end

  def handle_conflicts
    users = [from_user, target_user]

    # get each pair of conflicts and "handle them"
    conflict_scope.where(user_id: users).find_each do |e|
      # identify the other record that is conflicting with this one.
      scope = enrollment_conflicts(e, users)
      # get the highest state between the 2 users enrollments
      keeper = enrollment_keeper(scope)

      # identify if the target_users record needs promoted to better state
      to_update = scope.where.not(id: keeper).where(user_id: target_user)
      # if the target_users enrollment state will be updated pass the scope so
      # both target and from users records will be recorded in case of a split.
      if to_update.exists?
        # record both records state since both will change
        merge_data.build_more_data(scope, data:)
        update_enrollment_state(scope, keeper)
      end

      # identify if the from users records are worse states than target user
      to_delete = scope.active.where.not(id: keeper).where(user_id: from_user)
      # record the current state in case of split
      merge_data.build_more_data(to_delete, data:)
      # mark all conflicts on from_user as deleted so they will not be moved later
      to_delete.destroy_all
    end
  end

  def destroy_remaining_from_user_enrollments
    # Safety net: soft-delete any from_user enrollments that are still active
    # after the move (e.g. if handle_conflicts missed a conflict ;) ).
    remaining = Enrollment.active.where(user_id: from_user)
    return unless remaining.exists?

    merge_data.build_more_data(remaining, data:)
    remaining.find_each(&:destroy)
  end

  def move_enrollments
    Shard.with_each_shard(from_user.associated_shards) do
      Enrollment.transaction do
        handle_conflicts
        # move all the enrollments that have not been marked as deleted to the target user
        to_move = Enrollment.active.where(user_id: from_user)
        # upgrade to strong association if there are any enrollments
        target_user.associate_with_shard(from_user.shard) if to_move.exists?
        merge_data.build_more_data(to_move, data:)
        to_move.update_all(user_id: target_user.id, updated_at: Time.now.utc)
        destroy_remaining_from_user_enrollments
      end
    end
    merge_data.bulk_insert_merge_data(data) unless data.empty?
    @data = []
  end

  def handle_submissions
    [
      [:assignment_id, :submissions],
      [:quiz_id, :"quizzes/quiz_submissions"]
    ].each do |unique_id, table|
      # Submissions are a special case since there's a unique index
      # on the table, and if both the old user and the new user
      # have a submission for the same assignment there will be
      # a conflict.
      model = table.to_s.classify.constantize
      already_scope = model.where(user_id: target_user)
      scope = model.where(user_id: from_user)
      case model.name
      when "Submission"
        # we prefer submissions that have grades than submissions that have
        # a submission... that sort of makes sense.
        # we swap empty objects in cases of collision so that we don't
        # end up causing a unique index violation for a given assignment for
        # the either user, but also so we don't destroy submissions in case
        # of a user split.
        to_move_ids = scope.graded.select(unique_id).where.not(unique_id => already_scope.graded.select(unique_id)).pluck(:id)
        to_move_ids += scope.having_submission
                            .select(unique_id)
                            .where.not(unique_id => already_scope.having_submission.select(unique_id))
                            .where.not(id: to_move_ids)
                            .pluck(:id)
        # only include placeholder submissions for a conflicting assignment
        # if there isn't already an existing submission for the target user
        to_move_ids += scope.without_submission
                            .select(unique_id)
                            .where.not(unique_id => already_scope.having_submission.select(unique_id))
                            .where.not(id: to_move_ids)
                            .pluck(:id)
        to_move = scope.where(id: to_move_ids).to_a
        move_back = already_scope.where(unique_id => to_move.map(&unique_id)).to_a
        merge_data.build_more_data(to_move, data:) unless to_move.empty?
        merge_data.build_more_data(move_back, data:) unless move_back.empty?
        swap_submission(model, move_back, table, to_move, to_move_ids, "fk_rails_8d85741475")
        swap_assignment_override_student(model, move_back, to_move)
      when "Quizzes::QuizSubmission"
        subscope = already_scope.to_a
        to_move = model.where(user_id: from_user).joins(:submission).where(submissions: { user_id: target_user }).to_a
        move_back = model.where(user_id: target_user).joins(:submission).where(submissions: { user_id: from_user }).to_a

        to_move += scope.where("#{unique_id} NOT IN (?)", [subscope.map(&unique_id), move_back.map(&unique_id)].flatten).to_a
        move_back += already_scope.where(unique_id => to_move.map(&unique_id)).to_a
        merge_data.build_more_data(to_move, data:)
        merge_data.build_more_data(move_back, data:)
        swap_submission(model, move_back, table, to_move, to_move, "fk_rails_04850db4b4")
        swap_assignment_override_student(model, move_back, to_move)
      end
    rescue => e
      Rails.logger.error "migrating #{table} column user_id failed: #{e}"
    end
    merge_data.bulk_insert_merge_data(data) unless data.empty?
    @data = []
  end

  def swap_submission(model, move_back, table, to_move, to_move_ids, fkey)
    return if to_move_ids.empty?

    model.transaction do
      # there is a unique index on assignment_id and user_id. Unique
      # indexes are checked after every row during an update statement
      # to get around this and to allow us to swap we are setting the
      # user_id to the negative user_id and then the user_id, after the
      # conflicting rows have been updated.
      model.connection.execute("SET CONSTRAINTS #{model.connection.quote_table_name(fkey)} DEFERRED")
      move_back.each_slice(1000) { |batch| model.where(id: batch).update_all(user_id: -from_user.id) }
      to_move_ids.each_slice(1000) { |batch| model.where(id: batch).update_all(user_id: target_user.id) }
      move_back.each_slice(1000) { |batch| model.where(id: batch).update_all(user_id: from_user.id) }
      to_move.each_slice(1000) { |batch| update_versions(model.where(id: batch), table, :user_id) }
      move_back.each_slice(1000) { |batch| update_versions(model.where(id: batch), table, :user_id) }
    end
  end

  def swap_assignment_override_student(model, move_back, to_move)
    return if to_move.empty?

    to_move_ids = model.where(id: to_move).select(:assignment_id)
    move_back_ids = model.where(id: move_back).select(:assignment_id)
    to_move = AssignmentOverrideStudent.where(user_id: from_user, assignment_id: to_move_ids)
    move_back = AssignmentOverrideStudent.where(user_id: from_user, assignment_id: move_back_ids)
    # bail early if we don't have any student overrides to move
    return unless to_move.exists?

    merge_data.build_more_data(to_move, data:)
    merge_data.build_more_data(move_back, data:)

    AssignmentOverrideStudent.transaction do
      connection = AssignmentOverrideStudent.connection
      fkey = connection.find_foreign_key(:assignment_override_students, :users)
      # DEFERRED constraints are not checked until transaction commit (at the end of the statement)
      # We defer due to the unique constraint on (assignment_id, user_id) so we can
      # swap user id's without facing a violation
      connection.execute("SET CONSTRAINTS #{connection.quote_table_name(fkey)} DEFERRED")
      move_back.update_all(user_id: -from_user.id)
      to_move.update_all(user_id: target_user.id)
      move_back.update_all(user_id: from_user.id)
    end
  end

  def update_versions(scope, table, column)
    scope.find_ids_in_batches do |ids|
      versionable_type = table.to_s.classify
      # TODO: This is a hack to support namespacing
      versionable_type = ["QuizSubmission", "Quizzes::QuizSubmission"] if table.to_s == "quizzes/quiz_submissions"
      version_ids = []
      Version.where(versionable_type:, versionable_id: ids).find_in_batches(strategy: :cursor) do |versions|
        versions.each do |version|
          version_attrs = YAML.load(version.yaml)
          if version_attrs[column.to_s] == from_user.id
            version_attrs[column.to_s] = target_user.id
          end
          # i'm pretty sure simply_versioned just stores fields as strings, but
          # i haven't had time to verify that 100% yet, so better safe than sorry
          if version_attrs[column.to_sym] == from_user.id
            version_attrs[column.to_sym] = target_user.id
          end
          version.yaml = version_attrs.to_yaml
          version.save!
          if versionable_type == "Submission"
            version_ids << version.id
          end
        rescue => e
          Rails.logger.error "migrating versions for #{table} column #{column} failed: #{e}"
          raise e unless Rails.env.production?
        end
      end
      if version_ids.present?
        SubmissionVersion.where(version_id: version_ids, user_id: from_user).update_all(user_id: target_user.id)
      end
    end
  end
end
