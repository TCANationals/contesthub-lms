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

# rubocop:disable Migration/ChangeColumn, Migration/Execute, Migration/IdColumn
# rubocop:disable Migration/PrimaryKey, Migration/RootAccountId, Rails/CreateTableWithTimestamps
# rubocop:disable Migration/PolymorphicAssociations
# rubocop:disable Rails/ThreeStateBooleanColumn
class CreateContestHubDatabase < ActiveRecord::Migration[7.0]
  prepend Canvas::ActiveRecord::Migration::DeferForeignKeys

  tag :predeploy
  disable_ddl_transaction!

  def up
    # Switchman and notification callbacks use separate connections. They
    # must see the committed schema before any models are initialized.
    connection.transaction do
      with_deferred_foreign_keys do
        create_application_tables
        create_job_tables
      end
      set_replica_identities
    end
    connection.transaction { load_initial_data }
    connection.transaction { create_initial_partitions }

    return unless Rails.env.test?

    non_empty = connection.non_empty_tables
    raise connection.non_empty_tables_message(non_empty) unless non_empty.empty?
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def create_aua_log_partition(index)
    table_name = :"aua_logs_#{index}"
    create_table table_name do |t|
      t.references :asset_user_access, null: false, index: false
      t.timestamp :created_at, null: false
    end
    # Intentionally not adding FK on asset_user_access_id as the records are transient
    # and we're trying to do as little work as possible on the insert to these
    # and can be thrown away if they don't match anything anyway as the log is compacted.
  end

  def create_application_tables
    trgm = connection.transaction(requires_new: true) do
      create_extension(:pg_trgm, schema: connection.shard.name, if_not_exists: true)
      # the connection might be in a different schema if it already exists, so re-fetch
      # its information rather than assuming it's where we (attempted to) create it
      connection.extension(:pg_trgm).schema
    rescue ActiveRecord::StatementInvalid
      raise ActiveRecord::Rollback
    end

    execute(<<~SQL.squish)
      CREATE FUNCTION #{connection.quote_table_name("setting_as_int")}( IN p_setting TEXT ) RETURNS INT4 as $$
      DECLARE
          v_text text;
          v_int8 int8;
      BEGIN
          v_text := current_setting( p_setting, true );

          IF v_text IS NULL THEN
              RETURN NULL;
          END IF;

          IF NOT v_text ~ '^-?[0-9]{1,10}$' THEN
              RETURN NULL;
          END IF;

          v_int8 := v_text::INT8;
          IF v_int8 > 2147483647 OR v_int8 < -2147483648 THEN
              RETURN NULL;
          END IF;
          RETURN v_int8::int4;
      END;
      $$ language plpgsql;
    SQL

    execute(<<~SQL.squish)
      CREATE FUNCTION #{connection.quote_table_name("guard_excessive_updates")}() RETURNS TRIGGER AS $BODY$
      DECLARE
          record_count integer;
          max_record_count integer;
      BEGIN
          SELECT count(*) FROM oldtbl INTO record_count;
          max_record_count := COALESCE(setting_as_int('inst.max_update_limit.' || TG_TABLE_NAME), setting_as_int('inst.max_update_limit'), '#{PostgreSQLAdapterExtensions::DEFAULT_MAX_UPDATE_LIMIT}');
          IF record_count > max_record_count THEN
            IF current_setting('inst.max_update_fail', true) IS NOT DISTINCT FROM 'true' THEN
                RAISE EXCEPTION 'guard_excessive_updates: % to %.% failed', TG_OP, TG_TABLE_SCHEMA, TG_TABLE_NAME USING DETAIL = 'Would update ' || record_count || ' records but max is ' || max_record_count || ', orig query: ' || current_query();
            ELSE
                RAISE WARNING 'guard_excessive_updates: % to %.% was dangerous', TG_OP, TG_TABLE_SCHEMA, TG_TABLE_NAME USING DETAIL = 'Updated ' || record_count || ' records but threshold is ' || max_record_count || ', orig query: ' || current_query();
            END IF;
          END IF;
          RETURN NULL;
      END
      $BODY$ LANGUAGE plpgsql;
    SQL
    set_search_path("guard_excessive_updates")

    metadata = ActiveRecord::Base.internal_metadata
    metadata[:guard_dangerous_changes_installed] = "true"

    # there may already be tables from plugins
    connection.tables.grep_v(/^_/).each do |table|
      add_guard_excessive_updates(table)
    end

    # these tables are referenced the most, so it's nice to put them first so we
    # don't have to defer creation of foreign keys to them
    create_table :accounts do |t|
      t.string :name, limit: 255
      t.timestamps precision: nil
      t.string :workflow_state, default: "active", null: false, limit: 255
      t.timestamp :deleted_at
      t.references :parent_account, foreign_key: { to_table: :accounts }, index: false
      t.string :sis_source_id, limit: 255
      t.references :root_account, null: false, foreign_key: { to_table: :accounts, deferrable: :immediate }, index: false
      t.string :membership_types, limit: 255
      t.string :default_time_zone, limit: 255
      t.string :external_status, default: "active", limit: 255
      t.bigint :storage_quota
      t.bigint :default_storage_quota
      t.string :allowed_services, limit: 255
      t.boolean :show_section_name_as_course_name, default: false
      t.boolean :allow_sis_import, default: false
      t.text :settings
      t.string :uuid, limit: 255, index: { unique: true }
      t.string :default_locale, limit: 255
      t.text :stuck_sis_fields
      t.bigint :default_user_storage_quota
      t.bigint :default_group_storage_quota
      t.string :integration_id, limit: 255
      t.string :brand_config_md5, limit: 32, index: { where: "brand_config_md5 IS NOT NULL" }
      t.references :course_template,
                   foreign_key: { to_table: :courses },
                   index: { where: "course_template_id IS NOT NULL" }
      t.references :grading_standard, foreign_key: true, index: { where: "grading_standard_id IS NOT NULL" }

      t.replica_identity_index
      t.index [:name, :parent_account_id]
      t.index [:parent_account_id, :root_account_id]
      t.index [:sis_source_id, :root_account_id], where: "sis_source_id IS NOT NULL", unique: true
      t.index [:integration_id, :root_account_id],
              unique: true,
              name: "index_accounts_on_integration_id",
              where: "integration_id IS NOT NULL"

      t.foreign_key :brand_configs, column: :brand_config_md5, primary_key: :md5
    end

    create_table :cloned_items do |t|
      t.bigint :original_item_id
      t.string :original_item_type, limit: 255
      t.timestamps precision: nil
    end

    create_table :courses do |t|
      t.string :name, limit: 255
      t.references :account, null: false, foreign_key: true
      t.string :group_weighting_scheme, limit: 255
      t.string :workflow_state, null: false, limit: 255
      t.string :uuid, limit: 255, index: true
      t.timestamp :start_at
      t.timestamp :conclude_at
      t.references :grading_standard, index: false
      t.boolean :is_public
      t.boolean :allow_student_wiki_edits
      t.timestamps precision: nil
      t.text :syllabus_body, limit: 16_777_215
      t.string :default_wiki_editing_roles, limit: 255
      t.references :wiki, foreign_key: true, index: { where: "wiki_id IS NOT NULL" }
      t.string :course_code, limit: 255
      t.string :default_view, limit: 255
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.references :enrollment_term, null: false, foreign_key: { deferrable: :immediate }
      t.string :sis_source_id, limit: 255
      t.boolean :open_enrollment
      t.bigint :storage_quota
      t.text :tab_configuration
      t.boolean :allow_wiki_comments
      t.boolean :self_enrollment
      t.string :license, limit: 255
      t.boolean :indexed
      t.boolean :restrict_enrollments_to_course_dates
      t.references :template_course, foreign_key: { to_table: :courses }
      t.string :locale, limit: 255
      t.text :settings
      t.references :replacement_course, index: false
      t.text :stuck_sis_fields
      t.text :public_description
      t.string :self_enrollment_code, limit: 255, index: { unique: true, where: "self_enrollment_code IS NOT NULL" }
      t.integer :self_enrollment_limit
      t.string :integration_id, limit: 255
      t.string :time_zone, limit: 255
      t.boolean :template, default: false, null: false
      t.boolean :homeroom_course, default: false, null: false, index: { where: "homeroom_course" }
      t.boolean :sync_enrollments_from_homeroom, default: false, null: false, index: { where: "sync_enrollments_from_homeroom" }
      t.references :homeroom_course, index: { where: "homeroom_course_id IS NOT NULL" }
      t.timestamp :deleted_at, precision: 6
      t.datetime :archived_at
      t.boolean :content_library, null: false, default: false

      t.replica_identity_index
      t.index [:sis_source_id, :root_account_id], where: "sis_source_id IS NOT NULL", unique: true
      t.index :grading_standard_id, name: "index_courses_on_grading_standard"
      t.index "(
          coalesce(lower(name), '') || ' ' ||
          coalesce(lower(sis_source_id), '') || ' ' ||
          coalesce(lower(course_code), '')
        ) #{trgm}.gin_trgm_ops",
              name: "index_gin_trgm_courses_composite_search",
              using: :gin
      t.index [:integration_id, :root_account_id],
              unique: true,
              name: "index_courses_on_integration_id",
              where: "integration_id IS NOT NULL"
      t.index :archived_at, where: "archived_at IS NOT NULL"
    end

    create_table :users do |t|
      t.string :name, limit: 255
      t.string :sortable_name, limit: 255
      t.string :workflow_state, null: false, limit: 255, index: true
      t.string :time_zone, limit: 255
      t.string :uuid, limit: 255, index: { unique: true, name: "index_users_on_unique_uuid" }
      t.timestamps precision: nil
      t.string :avatar_image_url, limit: 255
      t.string :avatar_image_source, limit: 255
      t.timestamp :avatar_image_updated_at
      t.string :phone, limit: 255
      t.string :school_name, limit: 255
      t.string :school_position, limit: 255
      t.string :short_name, limit: 255
      t.timestamp :deleted_at
      t.integer :reminder_time_for_due_dates, default: 172_800
      t.integer :reminder_time_for_grading, default: 0
      t.bigint :storage_quota
      t.string :visible_inbox_types, limit: 255
      t.boolean :subscribe_to_emails
      t.text :features_used
      t.text :preferences
      t.string :avatar_state, limit: 255
      t.string :locale, limit: 255
      t.string :browser_locale, limit: 255
      t.text :stuck_sis_fields
      t.boolean :public
      t.string :otp_secret_key_enc, limit: 255
      t.string :otp_secret_key_salt, limit: 255
      t.references :otp_communication_channel, index: false
      t.string :initial_enrollment_type, limit: 255
      t.timestamp :last_logged_out
      t.string :pronouns
      t.bigint :root_account_ids, array: true, null: false, default: []
      t.references :merged_into_user,
                   foreign_key: { to_table: :users },
                   index: { where: "merged_into_user_id IS NOT NULL" }
      t.string :instructure_identity_id, limit: 255, index: { unique: true }

      t.replica_identity_index :root_account_ids
      t.index [:avatar_state, :avatar_image_updated_at]
      t.index "lower(name) #{trgm}.gin_trgm_ops", name: "index_gin_trgm_users_name", using: :gin
      t.index "LOWER(short_name) #{trgm}.gin_trgm_ops", name: "index_gin_trgm_users_short_name", using: :gin
      t.index "LOWER(name) #{trgm}.gin_trgm_ops",
              name: "index_gin_trgm_users_name_active_only",
              using: :gin,
              where: "workflow_state IN ('registered', 'pre_registered')"
      t.index "(sortable_name COLLATE public.\"und-u-kn-true\"), id",
              name: :index_users_on_sortable_name
      t.index :id, where: "workflow_state <> 'deleted'", name: "index_active_users_on_id"
      t.index "(sortable_name COLLATE public.\"es-u-kn-true\"), id", name: :index_users_on_sortable_name_es
      search = "(coalesce(lower(name), '') || ' ' || coalesce(lower(short_name), '')) #{trgm}.gin_trgm_ops"
      t.index search, using: :gin, name: "index_gin_trgm_users_composite_search",
                      where: "workflow_state IN ('registered', 'pre_registered')"
      t.index search, using: :gin, name: "index_gin_trgm_users_composite_search_not_deleted",
                      where: "workflow_state <> 'deleted'"
    end

    # most the rest is alphabetical, with a "natural" sort order (so that for example quizzes comes before quiz_submissions)
    create_table :access_tokens do |t|
      t.references :developer_key, null: false, index: false
      t.references :user, foreign_key: true
      t.timestamp :last_used_at
      t.string :purpose, limit: 255
      t.timestamps precision: nil
      t.string :crypted_token, limit: 255, index: { unique: true }
      t.string :token_hint, limit: 255
      t.text :scopes
      t.string :workflow_state, default: "active", null: false, index: true
      t.references :root_account, null: false, index: false
      t.references :real_user,
                   foreign_key: { to_table: :users },
                   index: { where: "real_user_id IS NOT NULL" }
      t.timestamp :permanent_expires_at

      t.replica_identity_index
      t.index [:developer_key_id, :last_used_at]
    end

    rule_types = Accessibility::Rule.registry.keys.map { |type| ActiveRecord::Base.connection.quote(type) }.join(", ")
    create_table :accessibility_issues do |t|
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.references :course, null: false, foreign_key: true
      t.references :context,
                   polymorphic: %i[wiki_page assignment attachment],
                   foreign_key: true,
                   check_constraint: false
      t.string :rule_type, null: false, index: true
      t.text :node_path, limit: 1024
      t.jsonb :metadata, null: false, default: {}
      t.string :workflow_state, default: "active", null: false
      t.references :updated_by, foreign_key: { to_table: :users }, index: { where: "updated_by_id IS NOT NULL" }
      t.timestamps
      t.references :accessibility_resource_scan, null: false, foreign_key: true
      t.boolean :is_syllabus, default: false, null: false

      t.check_constraint "rule_type IN (#{rule_types})", name: "chk_rule_type_enum"
      t.check_constraint "workflow_state IN ('active', 'resolved', 'dismissed', 'closed')", name: "chk_workflow_state_enum"
      t.polymorphic_check_constraint :context, %w[wiki_page assignment attachment], sort: false

      t.replica_identity_index
    end

    create_table :accessibility_course_statistics do |t|
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.references :course, null: false, foreign_key: true, index: { unique: true }
      t.integer :active_issue_count
      t.string :workflow_state, default: "initialized", null: false
      t.timestamps
      t.integer :resolved_issue_count
      t.integer :closed_issue_count

      t.check_constraint "workflow_state IN ('initialized', 'queued', 'in_progress', 'active', 'failed', 'deleted')", name: "chk_workflow_state_enum"

      t.replica_identity_index
    end

    create_table :accessibility_resource_scans do |t|
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.references :course, null: false, foreign_key: true
      t.references :context,
                   polymorphic: %i[wiki_page assignment attachment],
                   foreign_key: true,
                   index: { unique: true },
                   check_constraint: false
      t.string :error_message, limit: 255
      t.string :workflow_state, default: "queued", null: false
      t.timestamps
      t.string :resource_name, limit: 255, index: true
      t.string :resource_workflow_state, default: "unpublished", null: false, index: true
      t.integer :issue_count, default: 0, null: false, index: true
      t.timestamp :resource_updated_at, index: { where: "resource_updated_at IS NOT NULL" }
      t.boolean :is_syllabus, default: false, null: false
      t.datetime :closed_at, index: { where: "closed_at IS NOT NULL" }

      t.check_constraint "workflow_state IN ('queued', 'in_progress', 'completed', 'failed')",
                         name: "chk_workflow_state_enum"
      t.check_constraint "resource_workflow_state IN ('unpublished', 'published')",
                         name: "chk_resource_workflow_state_enum"
      t.polymorphic_check_constraint :context, %w[wiki_page assignment attachment], sort: false

      t.replica_identity_index
    end

    create_table :account_users do |t|
      t.references :account, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true, index: false
      t.timestamps precision: nil
      t.references :role, null: false, foreign_key: true
      t.string :workflow_state, default: "active", null: false, index: true
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false

      t.replica_identity_index
      t.index %i[user_id role_id account_id], unique: true
    end

    create_table :assessment_question_banks do |t|
      t.bigint :context_id
      t.string :context_type, limit: 255
      t.text :title
      t.string :workflow_state, null: false, limit: 255
      t.timestamp :deleted_at
      t.timestamps precision: nil
      t.string :migration_id, limit: 255
      t.references :root_account, foreign_key: { to_table: :accounts }

      t.index %i[context_id context_type title id],
              name: "index_aqb_context_and_title"
    end

    create_table :assessment_question_bank_users do |t|
      t.references :assessment_question_bank, null: false, index: { name: "assessment_qbu_aqb_id" }
      t.references :user, null: false, index: { name: "assessment_qbu_u_id" }
      t.timestamps precision: nil
    end

    create_table :assessment_questions do |t|
      t.text :name
      t.text :question_data
      t.bigint :context_id
      t.string :context_type, limit: 255
      t.string :workflow_state, limit: 255
      t.timestamps null: true, precision: nil
      t.references :assessment_question_bank, index: false
      t.timestamp :deleted_at
      t.string :migration_id, limit: 255
      t.integer :position
      t.references :root_account, foreign_key: { to_table: :accounts }

      t.index [:assessment_question_bank_id, :position], name: "question_bank_id_and_position"
    end

    create_table :asset_user_accesses do |t|
      t.string :asset_code, limit: 255
      t.string :asset_group_code, limit: 255
      t.references :user, index: false
      t.bigint :context_id
      t.string :context_type, limit: 255
      t.timestamp :last_access
      t.timestamps null: true, precision: nil
      t.string :asset_category, limit: 255
      t.float :view_score
      t.float :participate_score
      t.string :action_level, limit: 255
      t.text :display_name
      t.string :membership_type, limit: 255
      t.references :root_account, index: false, null: false

      t.replica_identity_index
      t.index [:user_id, :asset_code]
      t.index %i[context_id context_type user_id updated_at], name: "index_asset_user_accesses_on_ci_ct_ui_ua"
      t.index %i[user_id context_id asset_code id],
              name: "index_asset_user_accesses_on_user_id_context_id_asset_code"

      # add a partial index on the updated_at column for rows where context_type
      # is 'Group', optimizing queries filtering by this context
      t.index :updated_at,
              name: "index_on_updated_at_for_group_context",
              where: "context_type = 'Group'"
    end

    # one table for each day of week, they'll periodically
    # be compacted and truncated.  This prevents having to
    # create and drop true partitions at a high rate
    (0..6).each { |i| create_aua_log_partition(i) }

    create_table :assignment_groups do |t|
      t.string :name, limit: 255
      t.text :rules
      t.string :default_assignment_name, limit: 255
      t.integer :position
      t.string :assignment_weighting_scheme, limit: 255
      t.float :group_weight
      t.bigint :context_id, null: false
      t.string :context_type, null: false, limit: 255
      t.string :workflow_state, null: false, limit: 255
      t.timestamps precision: nil
      t.references :cloned_item, foreign_key: true, index: { where: "cloned_item_id IS NOT NULL" }
      t.string :context_code, limit: 255
      t.string :migration_id, limit: 255
      t.string :sis_source_id, limit: 255
      t.text :integration_data
      t.references :root_account, foreign_key: { to_table: :accounts }

      t.index [:context_id, :context_type]
    end

    create_table :assignments do |t|
      t.string :title, limit: 255
      t.text :description, limit: 16_777_215
      t.timestamp :due_at
      t.timestamp :unlock_at
      t.timestamp :lock_at
      t.float :points_possible
      t.float :min_score
      t.float :max_score
      t.float :mastery_score
      t.string :grading_type, limit: 255
      t.string :submission_types, limit: 255
      t.string :workflow_state, null: false, limit: 255, default: "published", index: true
      t.bigint :context_id, null: false, index: { where: "context_type='Course' AND workflow_state<>'deleted'",
                                                  name: "index_assignments_active" }
      t.string :context_type, null: false, limit: 255
      t.references :assignment_group
      t.references :grading_standard
      t.timestamps null: true, precision: nil
      t.integer :submissions_downloads, default: 0
      t.boolean :all_day, default: false, null: false
      t.date :all_day_date
      t.boolean :could_be_locked, default: false, null: false
      t.references :cloned_item, foreign_key: true, index: { where: "cloned_item_id IS NOT NULL" }
      t.integer :position
      t.string :migration_id, limit: 255
      t.boolean :grade_group_students_individually, default: false, null: false
      t.string :time_zone_edited, limit: 255
      t.string :allowed_extensions, limit: 255
      t.boolean :muted, default: false, null: false
      t.references :group_category, foreign_key: true, index: { where: "group_category_id IS NOT NULL" }
      t.boolean :freeze_on_copy, default: false, null: false
      t.boolean :copied, default: false, null: false
      t.boolean :only_visible_to_overrides, default: false, null: false
      t.string :integration_id, limit: 255
      t.text :integration_data
      t.boolean :omit_from_final_grade, default: false, null: false
      t.references :duplicate_of,
                   index: { where: "duplicate_of_id IS NOT NULL" },
                   foreign_key: { to_table: :assignments }
      t.timestamp :duplication_started_at, index: { where: "duplication_started_at IS NOT NULL AND workflow_state = 'duplicating'" }
      t.timestamp :importing_started_at, index: { where: "importing_started_at IS NOT NULL AND workflow_state = 'importing'" }
      t.integer :allowed_attempts
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }
      t.string :sis_source_id
      t.references :migrate_from,
                   foreign_key: { to_table: :quizzes },
                   index: { where: "migrate_from_id IS NOT NULL" }
      t.jsonb :settings
      t.references :annotatable_attachment,
                   foreign_key: { to_table: :attachments },
                   index: { where: "annotatable_attachment_id IS NOT NULL" }
      t.boolean :important_dates, default: false, null: false, index: { where: "important_dates" }
      t.boolean :hide_in_gradebook, default: false, null: false
      t.string :ab_guid, array: true, default: [], null: false
      t.string :type, null: false, limit: 255, default: "Assignment"
      t.boolean :rubric_self_assessment_enabled, null: false, default: false
      t.boolean :suppress_assignment, default: false, null: false

      t.index [:context_id, :context_type]
      t.index [:sis_source_id, :root_account_id], where: "sis_source_id IS NOT NULL", unique: true
      t.index :duplication_started_at,
              where: "workflow_state = 'migrating' AND duplication_started_at IS NOT NULL",
              name: "index_assignments_duplicating_on_started_at"
      t.index %i[context_id grading_standard_id grading_type],
              name: "index_assignments_on_context_grading_standard_grading_type"
    end

    create_table :assignment_overrides do |t|
      t.timestamps precision: nil
      # generic info
      t.references :assignment, foreign_key: true
      t.integer :assignment_version
      t.references :set,
                   polymorphic: { limit: 255 },
                   index: { name: "index_assignment_overrides_on_set_type_and_set_id" }
      t.string :title, null: false, limit: 255
      t.string :workflow_state, null: false, limit: 255
      # due at override
      t.boolean :due_at_overridden, default: false, null: false
      t.timestamp :due_at, index: { where: "due_at_overridden", name: "index_assignment_overrides_due_at_when_overridden" }
      t.boolean :all_day
      t.date :all_day_date
      # unlock at override
      t.boolean :unlock_at_overridden, default: false, null: false
      t.timestamp :unlock_at
      # lock at override
      t.boolean :lock_at_overridden, default: false, null: false
      t.timestamp :lock_at
      t.references :quiz, foreign_key: true
      t.integer :quiz_version
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.references :context_module, foreign_key: true, index: { where: "context_module_id IS NOT NULL" }
      t.boolean :unassign_item, default: false, null: false
      t.references :wiki_page, foreign_key: true, index: { where: "wiki_page_id IS NOT NULL" }
      t.references :attachment, foreign_key: true, index: { where: "attachment_id IS NOT NULL" }

      t.check_constraint <<~SQL.squish, name: "chk_require_context"
        workflow_state='deleted' OR
        assignment_id IS NOT NULL OR
        quiz_id IS NOT NULL OR context_module_id IS NOT NULL OR
        wiki_page_id IS NOT NULL OR
        attachment_id IS NOT NULL
      SQL

      t.index %i[assignment_id set_type set_id],
              name: "index_assignment_overrides_on_assignment_and_set",
              unique: true,
              where: "workflow_state='active' and set_id is not null"
      t.index %i[context_module_id set_id set_type],
              unique: true,
              where: "context_module_id IS NOT NULL AND workflow_state = 'active' AND set_id IS NOT NULL",
              name: "index_assignment_overrides_on_context_module_id_and_set"
      t.index %i[wiki_page_id set_id set_type],
              unique: true,
              where: "wiki_page_id IS NOT NULL AND workflow_state = 'active' AND set_id IS NOT NULL",
              name: "index_assignment_overrides_on_wiki_page_id_and_set"
      t.index %i[attachment_id set_id set_type],
              unique: true,
              where: "attachment_id IS NOT NULL AND workflow_state = 'active' AND set_id IS NOT NULL",
              name: "index_assignment_overrides_on_attachment_id_and_set"
    end

    create_table :assignment_override_students do |t|
      t.timestamps precision: nil
      t.references :assignment, foreign_key: true
      t.references :assignment_override, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: { deferrable: :immediate }
      t.references :quiz, foreign_key: true
      t.string :workflow_state, default: "active", null: false, index: true
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.references :context_module, foreign_key: true, index: false
      t.references :wiki_page, foreign_key: true, index: { where: "wiki_page_id IS NOT NULL" }
      t.references :attachment, foreign_key: true, index: { where: "attachment_id IS NOT NULL" }

      t.index [:assignment_id, :user_id], unique: true, where: "workflow_state = 'active'"
      t.index [:user_id, :quiz_id]
      t.index [:context_module_id, :user_id],
              where: "context_module_id IS NOT NULL",
              unique: true,
              name: "index_assignment_override_students_on_context_module_and_user"
      t.index [:wiki_page_id, :user_id],
              unique: true,
              where: "wiki_page_id IS NOT NULL AND workflow_state = 'active'",
              name: "index_aos_on_active_wiki_page_and_user"
      t.index [:attachment_id, :user_id],
              unique: true,
              where: "attachment_id IS NOT NULL AND workflow_state = 'active'",
              name: "index_aos_on_active_attachment_and_user"
    end

    create_table :attachments do |t|
      t.bigint :context_id
      t.string :context_type, limit: 255
      t.bigint :size
      t.references :folder, index: false
      t.string :content_type, limit: 255
      t.text :filename
      t.string :uuid, limit: 255
      t.text :display_name
      t.timestamps null: true, precision: nil
      t.string :workflow_state, limit: 255
      t.references :user
      t.boolean :locked, default: false
      t.string :file_state, limit: 255
      t.timestamp :deleted_at
      t.integer :position
      t.timestamp :lock_at
      t.timestamp :unlock_at
      t.boolean :could_be_locked
      t.references :root_attachment,
                   foreign_key: { to_table: :attachments },
                   index: { where: "root_attachment_id IS NOT NULL", name: "index_attachments_on_root_attachment_id_not_null" }
      t.references :cloned_item
      t.string :migration_id, limit: 255
      t.string :namespace, limit: 255, index: true
      t.string :media_entry_id, limit: 255, index: true
      t.string :md5, limit: 255
      t.string :encoding, limit: 255
      t.boolean :need_notify, index: { where: "need_notify" }
      t.text :upload_error_message
      t.references :replacement_attachment,
                   foreign_key: { to_table: :attachments },
                   index: { where: "replacement_attachment_id IS NOT NULL" }
      t.references :usage_rights, foreign_key: true, index: { where: "usage_rights_id IS NOT NULL" }
      t.timestamp :modified_at
      t.timestamp :viewed_at
      t.string :instfs_uuid, index: { where: "instfs_uuid IS NOT NULL" }
      t.references :root_account
      t.string :category, default: "uncategorized", null: false
      t.integer :word_count
      t.string :visibility_level, limit: 32, default: "inherit", null: false
      t.boolean :only_visible_to_overrides, null: false, default: false

      t.index [:context_id, :context_type]
      t.index [:md5, :namespace]
      t.index [:workflow_state, :updated_at]
      t.index %i[folder_id file_state position]
      t.index [:folder_id, :position], where: "folder_id IS NOT NULL"
      t.index %i[context_id context_type migration_id],
              where: "migration_id IS NOT NULL",
              name: "index_attachments_on_context_and_migration_id"
      t.index %i[md5 namespace content_type],
              where: "root_attachment_id IS NULL and filename IS NOT NULL"
      t.index %i[context_id context_type migration_id],
              opclass: { migration_id: :text_pattern_ops },
              where: "migration_id IS NOT NULL",
              name: "index_attachments_on_context_and_migration_id_pattern_ops"
      t.index :created_at, where: "context_type IN ('ContentExport', 'ContentMigration') and file_state NOT IN ('deleted', 'broken') and root_attachment_id is null"
      t.index :context_type, where: "workflow_state = 'deleted' and file_state = 'deleted'"
      t.index "folder_id, file_state, (display_name COLLATE public.\"und-u-kn-true\")",
              name: :index_attachments_on_folder_id_and_file_state_and_display_name,
              where: "folder_id IS NOT NULL"
    end

    execute(<<~SQL) # rubocop:disable Rails/SquishedSQLHeredocs
      CREATE FUNCTION #{connection.quote_table_name("attachment_before_insert_verify_active_folder__tr_fn")} () RETURNS trigger AS $$
      DECLARE
        folder_state text;
      BEGIN
        SELECT workflow_state INTO folder_state FROM folders WHERE folders.id = NEW.folder_id FOR SHARE;
        if folder_state = 'deleted' then
          RAISE EXCEPTION 'Cannot create attachments in deleted folders --> %', NEW.folder_id;
        end if;
        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql;
    SQL
    set_search_path("attachment_before_insert_verify_active_folder__tr_fn")

    execute(<<~SQL.squish)
      CREATE TRIGGER attachment_before_insert_verify_active_folder__tr
        BEFORE INSERT ON #{Attachment.quoted_table_name}
        FOR EACH ROW
        EXECUTE PROCEDURE #{connection.quote_table_name("attachment_before_insert_verify_active_folder__tr_fn")}()
    SQL

    create_table :attachment_associations do |t|
      t.references :attachment
      t.bigint :context_id
      t.string :context_type, limit: 255
      t.references :root_account
      t.timestamps null: false, default: -> { "now()" }
      t.references :user, foreign_key: true
      t.string :context_concern, limit: 255

      t.index [:context_id, :context_type], name: "attachment_associations_a_id_a_type"
    end

    create_table :attachment_upload_statuses do |t|
      t.references :attachment, null: false, foreign_key: true
      t.text :error, null: false
      t.timestamp :created_at, null: false
    end

    create_table :auditor_account_user_records do |t|
      t.references :performing_user, foreign_key: { to_table: :users }
      t.references :root_account, foreign_key: { to_table: :accounts }, index: false, null: false
      t.references :account_user, foreign_key: true, null: false
      t.string :action, null: false, limit: 64
      t.string :hostname, null: false, limit: 255
      t.string :uuid, null: false, limit: 255, index: true
      t.string :event_type, null: false, limit: 64
      t.string :request_id, limit: 255
      t.datetime :created_at, null: false

      t.replica_identity_index
    end

    create_table :auditor_authentication_records do |t|
      t.string :uuid, null: false, index: { unique: true, name: "index_auth_audits_on_unique_uuid" }
      t.references :account, null: false, foreign_key: true
      t.string :event_type, null: false
      t.references :pseudonym, null: false, foreign_key: true
      t.string :request_id, null: false
      t.references :user, null: false, foreign_key: true
      t.timestamp :created_at, null: false
    end

    create_table :auditor_course_records do |t|
      t.string :uuid, null: false, index: { unique: true, name: "index_course_audits_on_unique_uuid" }
      t.references :account, null: false, foreign_key: true
      t.references :course, null: false, foreign_key: true
      t.text :data
      t.string :event_source, null: false
      t.string :event_type, null: false
      t.string :request_id, null: false
      t.references :user, foreign_key: true
      t.timestamp :created_at, null: false
    end

    create_table :auditor_feature_flag_records do |t|
      t.string :uuid, null: false, index: true
      t.references :feature_flag, null: false
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }
      t.references :context, polymorphic: true, index: false
      t.string :feature_name
      t.string :event_type, null: false
      t.string :state_before, null: false
      t.string :state_after, null: false
      t.string :request_id, null: false
      t.references :user, foreign_key: true
      t.timestamp :created_at, null: false
    end

    create_table :auditor_grade_change_records do |t|
      t.string :uuid, null: false, index: { unique: true, name: "index_grade_audits_on_unique_uuid" }
      t.references :account, null: false, foreign_key: true
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.references :assignment, foreign_key: true
      t.bigint :context_id, null: false
      t.string :context_type, null: false
      t.string :event_type, null: false
      t.boolean :excused_after, null: false
      t.boolean :excused_before, null: false
      t.string :grade_after
      t.string :grade_before
      t.boolean :graded_anonymously
      t.references :grader, foreign_key: { to_table: :users }
      t.float :points_possible_after
      t.float :points_possible_before
      t.string :request_id, null: false
      t.float :score_after
      t.float :score_before
      t.references :student, null: false, foreign_key: { to_table: :users }
      t.references :submission, foreign_key: true
      t.integer :submission_version_number
      t.timestamp :created_at, null: false
      t.references :grading_period, foreign_key: true, index: { where: "grading_period_id IS NOT NULL" }

      t.index %i[context_type context_id assignment_id], name: "index_auditor_grades_by_course_and_assignment"
      t.index [:root_account_id, :grader_id], name: "index_auditor_grades_by_account_and_grader"
      t.index [:root_account_id, :student_id], name: "index_auditor_grades_by_account_and_student"
      t.index %i[context_type context_id grader_id], name: "index_auditor_grades_by_course_and_grader"
      t.index %i[context_type context_id student_id], name: "index_auditor_grades_by_course_and_student"
    end

    create_table :auditor_pseudonym_records do |t|
      t.references :pseudonym, null: false, foreign_key: true
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }
      t.references :performing_user, null: false, index: false
      t.string :action, null: false
      t.string :hostname, null: false
      t.string :pid, null: false
      t.string :uuid, null: false, index: true
      t.string :event_type, null: false
      t.string :request_id

      t.timestamp :created_at, null: false
    end

    create_table :authentication_providers do |t|
      t.references :account, null: false, foreign_key: true
      t.integer :auth_port
      t.string :auth_host, limit: 255
      t.string :auth_base, limit: 255
      t.string :auth_username, limit: 255
      t.string :auth_crypted_password, limit: 2048
      t.string :auth_password_salt, limit: 255
      t.string :auth_type, limit: 255
      t.string :auth_over_tls, limit: 255, default: "start_tls"
      t.timestamps precision: nil
      t.string :log_in_url, limit: 255
      t.string :log_out_url, limit: 255
      t.string :identifier_format, limit: 255
      t.text :certificate_fingerprint
      t.string :entity_id, limit: 255
      t.text :auth_filter
      t.string :requested_authn_context, limit: 255
      t.timestamp :last_timeout_failure
      t.text :login_attribute
      t.string :idp_entity_id, limit: 255
      t.integer :position
      t.string :workflow_state, default: "active", null: false, limit: 255, index: true
      t.boolean :jit_provisioning, default: false, null: false
      t.string :metadata_uri, limit: 255, index: { where: "metadata_uri IS NOT NULL" }
      t.jsonb :settings, default: {}, null: false
      t.text :internal_ca
      # this field will be removed after VERIFY_NONE is removed entirely
      t.boolean :verify_tls_cert_opt_in, default: false, null: false
    end

    create_table :block_editors do |t|
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.references :context, polymorphic: true, null: false
      t.bigint :time
      t.jsonb :blocks, null: false
      t.string :editor_version
      t.timestamps

      t.replica_identity_index
    end

    create_table :block_editor_templates do |t|
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.references :context, polymorphic: true, null: false
      t.string :name, null: false, limit: 255
      t.string :description, limit: 255
      t.string :tags, array: true, default: [], null: false
      t.jsonb :node_tree, null: false
      t.string :editor_version, null: false, limit: 255
      t.string :template_type, null: false, limit: 255
      t.text :thumbnail
      t.string :workflow_state, null: false, limit: 255
      t.timestamps

      t.replica_identity_index
      t.index %i[id root_account_id template_type], unique: true, name: "index_block_editor_templates_on_id_and_type"
    end

    create_table :brand_configs, id: false do |t|
      t.primary_keys [:md5]

      t.string :md5, limit: 32, null: false, unique: true
      t.text :variables
      t.boolean :share, default: false, null: false, index: true
      t.string :name, limit: 255
      t.timestamp :created_at, null: false
      t.text :js_overrides
      t.text :css_overrides
      t.text :mobile_js_overrides
      t.text :mobile_css_overrides
      t.string :parent_md5, limit: 255
    end

    create_table :canvas_metadata do |t|
      t.string :key, null: false, index: { unique: true }
      t.jsonb :payload, null: false
      t.timestamps precision: nil
    end

    create_table :comment_bank_items do |t|
      t.references :course, null: false, foreign_key: true
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.references :user, null: false, foreign_key: true
      t.text :comment, null: false
      t.timestamps precision: 6
      t.string :workflow_state, null: false, default: "active"
      t.references :assignment, foreign_key: true

      t.index :user_id,
              where: "workflow_state <> 'deleted'",
              name: "index_active_comment_bank_items_on_user"
      t.replica_identity_index
    end

    create_table :communication_channels do |t|
      t.string :path, null: false, limit: 255
      t.string :path_type, default: "email", null: false, limit: 255
      t.integer :position
      t.references :user, null: false, foreign_key: true, index: false
      t.references :pseudonym, index: false
      t.integer :bounce_count, default: 0
      t.string :workflow_state, null: false, limit: 255
      t.string :confirmation_code, limit: 255, index: true
      t.timestamps precision: nil
      t.boolean :build_pseudonym_on_confirm
      t.timestamp :last_bounce_at, index: { where: "bounce_count > 0" }
      # last_bounce_details was originally intended to have limit: 32768, but
      # it was typoed as "length" instead of "limit" so it did not apply
      t.text :last_bounce_details
      t.timestamp :last_suppression_bounce_at
      t.timestamp :last_transient_bounce_at
      # last_transient_bounce_details was originally intended to have limit:
      # 32768, but it was typoed as "length" instead of "limit" so it did not apply
      t.text :last_transient_bounce_details
      t.timestamp :confirmation_code_expires_at
      t.integer :confirmation_sent_count, default: 0, null: false
      t.bigint :root_account_ids, array: true
      t.string :confirmation_redirect

      t.index [:pseudonym_id, :position]
      t.index [:user_id, :position]
      t.index "LOWER(path), path_type", name: "index_communication_channels_on_path_and_path_type"
      t.index "lower(path) #{trgm}.gin_trgm_ops", name: "index_gin_trgm_communication_channels_path", using: :gin
      t.index "user_id, LOWER(path), path_type",
              unique: true,
              name: "index_communication_channels_on_user_id_and_path_and_path_type"
    end

    create_table :content_exports do |t|
      t.references :user, foreign_key: true, index: { where: "user_id IS NOT NULL" }
      t.references :attachment, foreign_key: true
      t.string :export_type, limit: 255
      t.text :settings
      t.float :progress
      t.string :workflow_state, null: false, limit: 255
      t.timestamps precision: nil
      t.references :content_migration
      t.references :context, polymorphic: { limit: 255 }, index: false
      t.boolean :global_identifiers, default: false, null: false

      t.index [:context_id, :context_type]
    end

    create_table :content_migrations do |t|
      t.bigint :context_id, null: false
      t.references :user, foreign_key: true, index: { where: "user_id IS NOT NULL" }
      t.string :workflow_state, null: false, limit: 255
      t.text :migration_settings
      t.timestamp :started_at
      t.timestamp :finished_at
      t.timestamps precision: nil
      t.float :progress
      t.string :context_type, limit: 255
      t.references :attachment, index: { where: "attachment_id IS NOT NULL" }
      t.references :overview_attachment,
                   foreign_key: { to_table: :attachments },
                   index: { where: "overview_attachment_id IS NOT NULL" }
      t.references :exported_attachment,
                   foreign_key: { to_table: :attachments },
                   index: { where: "exported_attachment_id IS NOT NULL" }
      t.references :source_course, index: { where: "source_course_id IS NOT NULL" }
      t.string :migration_type, limit: 255
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.references :asset_map_attachment, index: { where: "asset_map_attachment_id IS NOT NULL" }, foreign_key: { to_table: :attachments }

      t.string :copy_request_key, limit: 128
      t.index %i[context_type context_id user_id source_course_id copy_request_key],
              unique: true, where: "copy_request_key IS NOT NULL", name: "index_content_migrations_on_copy_request"
      t.index [:context_id, :id], name: "index_content_migrations_on_context_id_and_id_no_clause"
      t.index [:context_id, :id], where: "workflow_state='queued'"
      t.index [:context_id, :started_at],
              name: "index_content_migrations_blocked_migrations",
              where: "started_at IS NOT NULL"
    end

    create_table :content_participations do |t|
      t.references :content, polymorphic: { limit: 255 }, null: false, index: false
      t.references :user, null: false, foreign_key: true
      t.string :workflow_state, null: false, limit: 255
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.string :content_item, null: false, default: "grade"
      t.timestamps null: false, default: -> { "now()" }

      t.index %i[content_id content_type user_id content_item],
              name: "index_content_participations_by_type_uniquely",
              unique: true
      t.index :user_id,
              name: "index_content_participations_on_user_id_unread",
              where: "workflow_state = 'unread'"
    end

    create_table :content_participation_counts do |t|
      t.string :content_type, limit: 255
      t.references :context, polymorphic: { limit: 255 }, index: false
      t.references :user, index: { where: "user_id IS NOT NULL" }
      t.integer :unread_count, default: 0
      t.timestamps precision: nil
      t.references :root_account, foreign_key: { to_table: :accounts }

      t.index %i[context_id context_type user_id content_type], name: "index_content_participation_counts_uniquely", unique: true
    end

    create_table :content_tags do |t|
      t.bigint :content_id
      t.string :content_type, limit: 255
      t.bigint :context_id, null: false
      t.string :context_type, null: false, limit: 255
      t.text :title
      t.string :tag, limit: 255
      t.text :url
      t.timestamps precision: nil
      t.text :comments
      t.string :tag_type, default: "default", limit: 255
      t.references :context_module, foreign_key: true
      t.integer :position
      t.integer :indent
      t.string :migration_id, limit: 255
      t.string :context_code, limit: 255
      t.references :rubric_association, index: false
      t.string :workflow_state, default: "active", null: false, limit: 255
      t.references :cloned_item, foreign_key: true, index: { where: "cloned_item_id IS NOT NULL" }
      t.bigint :associated_asset_id
      t.string :associated_asset_type, limit: 255
      t.boolean :new_tab
      t.jsonb :link_settings
      t.references :root_account, foreign_key: { to_table: :accounts }, index: false, null: false
      t.jsonb :external_data

      t.replica_identity_index
      t.index [:content_id, :content_type]
      t.index [:context_id, :context_type]
      t.index [:associated_asset_id, :associated_asset_type], name: "index_content_tags_on_associated_asset"
      t.index %i[context_id context_type content_type],
              where: "workflow_state = 'active'",
              name: "index_content_tags_on_context_when_active"
      t.index %i[content_type context_type context_id],
              where: "workflow_state<>'deleted'",
              name: "index_content_tags_for_due_date_cacher"
      t.index [:context_id, :content_id],
              where: "context_type = 'Account'",
              name: "index_content_tags_on_context_id_and_content_id_for_accounts"
    end

    create_table :context_modules do |t|
      t.bigint :context_id, null: false
      t.string :context_type, null: false, limit: 255
      t.text :name
      t.integer :position
      t.text :prerequisites
      t.text :completion_requirements
      t.timestamps precision: nil
      t.string :workflow_state, default: "active", null: false, limit: 255
      t.timestamp :deleted_at
      t.timestamp :unlock_at
      t.string :migration_id, limit: 255
      t.boolean :require_sequential_progress
      t.references :cloned_item, foreign_key: true, index: { where: "cloned_item_id IS NOT NULL" }
      t.integer :requirement_count
      t.references :root_account, foreign_key: { to_table: :accounts }

      t.index [:context_id, :context_type]
    end

    create_table :context_module_progressions do |t|
      t.references :context_module, foreign_key: true
      t.references :user, foreign_key: true, index: false
      t.text :requirements_met
      t.string :workflow_state, null: false, limit: 255
      t.timestamps precision: nil
      t.boolean :collapsed
      t.integer :current_position
      t.timestamp :completed_at
      t.boolean :current
      t.integer :lock_version, default: 0, null: false
      t.timestamp :evaluated_at
      t.text :incomplete_requirements
      t.references :root_account, foreign_key: { to_table: :accounts }

      t.index [:user_id, :context_module_id], unique: true, name: "index_cmp_on_user_id_and_module_id"
    end

    create_table :course_account_associations do |t|
      t.references :course, null: false, foreign_key: true, index: false
      t.references :account, null: false, foreign_key: true, index: false
      t.integer :depth, null: false
      t.timestamps precision: nil
      t.references :course_section, foreign_key: true
      t.references :root_account, foreign_key: { to_table: :accounts }, index: false, null: false

      t.replica_identity_index
      t.index [:account_id, :depth], name: "index_course_account_associations_on_account_id_and_depth_id"
      t.index %i[course_id course_section_id account_id], unique: true, name: "index_caa_on_course_id_and_section_id_and_account_id"
      t.index %i[account_id course_id], where: "course_section_id IS NULL", name: "index_caa_on_account_id_and_course_id_without_section"
    end

    create_table :course_score_statistics do |t|
      t.references :course, null: false, foreign_key: true, index: { unique: true }
      t.decimal :average, precision: 8, scale: 2, null: false
      t.integer :score_count, null: false
      t.timestamps precision: nil
    end

    create_table :course_sections do |t|
      t.string :sis_source_id, limit: 255
      t.references :course, null: false, foreign_key: true
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.references :enrollment_term, foreign_key: true
      t.string :name, null: false, limit: 255
      t.boolean :default_section
      t.boolean :accepting_enrollments
      t.boolean :can_manually_enroll
      t.timestamp :start_at
      t.timestamp :end_at
      t.timestamps precision: nil
      t.string :workflow_state, default: "active", null: false, limit: 255
      t.boolean :restrict_enrollments_to_section_dates
      t.references :nonxlist_course,
                   foreign_key: { to_table: :courses },
                   index: { where: "nonxlist_course_id IS NOT NULL",
                            name: "index_course_sections_on_nonxlist_course" }
      t.text :stuck_sis_fields
      t.string :integration_id, limit: 255

      t.replica_identity_index
      t.index [:sis_source_id, :root_account_id], where: "sis_source_id IS NOT NULL", unique: true
      t.index [:integration_id, :root_account_id],
              unique: true,
              name: "index_sections_on_integration_id",
              where: "integration_id IS NOT NULL"
      t.index :course_id,
              unique: true,
              where: "default_section = 't' AND workflow_state <> 'deleted'",
              name: "index_course_sections_unique_default_section"
    end

    create_table :csp_domains do |t|
      t.references :account, null: false, foreign_key: true, index: false
      t.string :domain, null: false, limit: 255
      t.string :workflow_state, null: false, limit: 255
      t.timestamps precision: nil

      t.index [:account_id, :domain], unique: true
      t.index [:account_id, :workflow_state]
    end

    create_table :custom_data do |t|
      t.string :namespace, limit: 255
      t.references :user, index: false
      t.timestamps precision: nil
      t.jsonb :data_json, null: false, default: {}

      t.index [:user_id, :namespace], unique: true
    end

    create_table :custom_grade_statuses do |t|
      t.string :color, limit: 7, null: false
      t.string :name, null: false, limit: 14
      t.string :workflow_state, null: false, default: "active", limit: 255
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.references :created_by, null: false, foreign_key: { to_table: :users }
      t.references :deleted_by, foreign_key: { to_table: :users }
      t.timestamps precision: 6
      t.boolean :applies_to_submissions, null: false, default: true
      t.boolean :applies_to_final_grade, null: false, default: true
      t.boolean :allow_final_grade_value, null: false, default: true
      t.string :icon, limit: 10

      t.replica_identity_index
    end

    create_table :custom_gradebook_columns do |t|
      t.string :title, null: false, limit: 255
      t.integer :position, null: false
      t.string :workflow_state, default: "active", null: false, limit: 255
      t.references :course, null: false, foreign_key: {  dependent: true }
      t.timestamps precision: nil
      t.boolean :teacher_notes, default: false, null: false
      t.boolean :read_only, default: false, null: false
      t.references :root_account, foreign_key: { to_table: :accounts }
    end

    create_table :custom_gradebook_column_data do |t|
      t.string :content, null: false, limit: 255
      t.references :user, null: false, foreign_key: true
      t.references :custom_gradebook_column, null: false, foreign_key: true, index: false
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.timestamps null: false, default: -> { "now()" }

      t.index [:custom_gradebook_column_id, :user_id],
              unique: true,
              name: "index_custom_gradebook_column_data_unique_column_and_user"
    end


    create_table :delayed_notifications do |t|
      t.references :notification, null: false, index: false
      t.bigint :asset_id, null: false
      t.string :asset_type, null: false, limit: 255
      t.text :recipient_keys
      t.string :workflow_state, null: false, limit: 255
      t.timestamps precision: nil
    end

    create_table :developer_keys do |t|
      t.string :email, limit: 255
      t.string :user_name, limit: 255
      t.references :account, index: false
      t.timestamps precision: nil
      t.references :user, index: false
      t.string :name, limit: 255
      t.string :icon_url, limit: 255
      t.string :workflow_state, default: "active", null: false, limit: 255
      t.text :notes
      t.integer :access_token_count, default: 0, null: false
      t.text :scopes
      t.boolean :require_scopes, default: false, null: false
      t.boolean :test_cluster_only, default: false, null: false
      t.boolean :internal_service, default: false, null: false
      t.boolean :allow_includes, default: false, null: false
      t.references :root_account, foreign_key: { to_table: :accounts }, index: false, null: false
      t.string :allowed_audiences, array: true, default: [], null: false, limit: 4096
      t.replica_identity_index
    end

    create_table :developer_key_account_bindings do |t|
      t.references :account, null: false, foreign_key: true, index: false
      t.references :developer_key, null: false
      t.string :workflow_state, null: false, default: "off"
      t.timestamps precision: nil
      t.references :root_account, foreign_key: { to_table: :accounts }, index: false, null: false

      t.replica_identity_index
      t.index %i[account_id developer_key_id], name: "index_dev_key_bindings_on_account_id_and_developer_key_id", unique: true
    end

    create_table :enrollment_dates_overrides do |t|
      t.references :enrollment_term, foreign_key: true
      t.string :enrollment_type, limit: 255
      t.bigint :context_id, null: false
      t.string :context_type, limit: 255
      t.timestamp :start_at
      t.timestamp :end_at
      t.timestamps precision: nil
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.text :stuck_sis_fields

      t.replica_identity_index :context_id
    end

    create_table :enrollment_states, id: false do |t|
      t.primary_keys [:enrollment_id]

      t.references :enrollment, null: false, foreign_key: true, index: false
      t.string :state, limit: 255, index: true
      t.boolean :state_is_current, null: false, default: false
      t.timestamp :state_started_at
      t.timestamp :state_valid_until, index: true
      t.boolean :restricted_access, null: false, default: false
      t.boolean :access_is_current, null: false, default: false
      t.integer :lock_version, default: 0, null: false
      t.timestamp :updated_at
      t.references :root_account, foreign_key: { to_table: :accounts }, index: false, null: false

      t.replica_identity_index
      t.index [:state_is_current, :access_is_current], name: "index_enrollment_states_on_currents"
    end

    create_table :enrollment_terms do |t|
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.string :name, limit: 255
      t.string :term_code, limit: 255
      t.string :sis_source_id, limit: 255
      t.timestamp :start_at
      t.timestamp :end_at
      t.boolean :accepting_enrollments
      t.boolean :can_manually_enroll
      t.timestamps precision: nil
      t.string :workflow_state, default: "active", null: false, limit: 255
      t.text :stuck_sis_fields
      t.string :integration_id, limit: 255
      t.references :grading_period_group, foreign_key: true

      t.replica_identity_index
      t.index [:sis_source_id, :root_account_id], where: "sis_source_id IS NOT NULL", unique: true
      t.index [:integration_id, :root_account_id],
              unique: true,
              name: "index_terms_on_integration_id",
              where: "integration_id IS NOT NULL"
    end

    create_table :enrollments do |t|
      t.references :user, null: false, foreign_key: true
      t.references :course,
                   foreign_key: true,
                   null: false,
                   index: { where: "workflow_state = 'active'", name: "index_enrollments_on_course_when_active" }
      t.string :type, null: false, limit: 255
      t.string :uuid, limit: 255, index: true
      t.string :workflow_state, null: false, limit: 255, index: true
      t.timestamps precision: nil
      t.timestamp :start_at
      t.timestamp :end_at
      t.references :course_section, null: false, foreign_key: true, index: false
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.timestamp :completed_at
      t.boolean :self_enrolled
      t.text :stuck_sis_fields
      t.boolean :limit_privileges_to_course_section, default: false, null: false
      t.timestamp :last_activity_at
      t.integer :total_activity_time
      t.references :role, null: false, foreign_key: true, index: false
      t.references :sis_pseudonym
      t.timestamp :last_attended_at
      t.datetime :archived_at

      t.replica_identity_index
      t.index [:course_id, :workflow_state]
      t.index [:root_account_id, :course_id]
      t.index %i[user_id type role_id course_section_id],
              name: "index_enrollments_on_user_type_role_section",
              unique: true
      t.index [:course_id, :user_id]
      t.index [:role_id, :user_id]
      t.index [:course_section_id, :id]
      t.index [:course_id, :id]
      t.index [:user_id, :course_section_id],
              name: "index_on_user_id_and_course_section_id"
      t.index %i[course_id type], name: "index_enrollments_course_id_type"
    end

    create_table :error_reports do |t|
      t.text :backtrace
      t.text :url
      t.text :message
      t.text :comments
      t.references :user, index: { where: "user_id IS NOT NULL" }
      t.timestamps null: true, precision: nil
      t.string :email, limit: 255
      t.boolean :during_tests, default: false
      t.text :user_agent
      t.string :request_method, limit: 255
      t.text :http_env, limit: 16_777_215
      t.text :subject
      t.string :request_context_id, limit: 255
      t.references :account, index: false
      t.bigint :zendesk_ticket_id
      t.text :data
      t.string :category, limit: 255, index: true

      t.index :created_at, name: "error_reports_created_at"
    end

    create_table :event_stream_failures do |t|
      t.string :operation, null: false, limit: 255
      t.string :event_stream, null: false, limit: 255
      t.string :record_id, null: false, limit: 255
      t.text :payload, null: false
      t.text :exception
      t.text :backtrace
      t.timestamps precision: nil
    end

    create_table :favorites do |t|
      t.references :user, foreign_key: true, index: false
      t.bigint :context_id
      t.string :context_type, limit: 255
      t.timestamps precision: nil
      t.references :root_account, index: false, null: false

      t.replica_identity_index
      t.index %i[user_id context_id context_type], unique: true, name: "index_favorites_unique_user_object"
    end

    create_table :feature_flags do |t|
      t.bigint :context_id, null: false
      t.string :context_type, null: false, limit: 255
      t.string :feature, null: false, limit: 255
      t.string :state, default: "allowed", null: false, limit: 255
      t.timestamps precision: nil
      t.bigint :root_account_ids, array: true, default: [], null: false

      t.check_constraint "context_type IN ('Account', 'User', 'Course')",
                         name: "chk_context_type_enum"

      t.index %i[context_id context_type feature], unique: true, name: "index_feature_flags_on_context_and_feature"
    end

    create_table :folders do |t|
      t.string :name, limit: 255
      t.text :full_name
      t.bigint :context_id, null: false
      t.string :context_type, null: false, limit: 255
      t.references :parent_folder, foreign_key: { to_table: :folders }
      t.string :workflow_state, null: false, limit: 255
      t.timestamps precision: nil
      t.timestamp :deleted_at
      t.boolean :locked
      t.timestamp :lock_at
      t.timestamp :unlock_at
      t.references :cloned_item
      t.integer :position
      t.string :submission_context_code, limit: 255
      t.string :unique_type
      t.references :root_account, index: false, null: false

      t.replica_identity_index
      t.index [:context_id, :context_type]
      t.index [:context_id, :context_type], unique: true, name: "index_folders_on_context_id_and_context_type_for_root_folders", where: "parent_folder_id IS NULL AND workflow_state<>'deleted'"
      t.index [:submission_context_code, :parent_folder_id], unique: true
      t.index %i[unique_type context_id context_type],
              unique: true,
              where: "unique_type IS NOT NULL AND workflow_state <> 'deleted'"
    end

    execute(<<~SQL) # rubocop:disable Rails/SquishedSQLHeredocs
      CREATE FUNCTION #{connection.quote_table_name("folder_before_insert_verify_active_parent_folder__tr_fn")} () RETURNS trigger AS $$
      DECLARE
        parent_state text;
      BEGIN
        SELECT workflow_state INTO parent_state FROM folders WHERE folders.id = NEW.parent_folder_id FOR SHARE;
        if parent_state = 'deleted' then
          RAISE EXCEPTION 'Cannot create sub-folders in deleted folders --> %', NEW.parent_folder_id;
        end if;
        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql;
    SQL
    set_search_path("folder_before_insert_verify_active_parent_folder__tr_fn")

    execute(<<~SQL.squish)
      CREATE TRIGGER folder_before_insert_verify_active_parent_folder__tr
        BEFORE INSERT ON #{Folder.quoted_table_name}
        FOR EACH ROW
        EXECUTE PROCEDURE #{connection.quote_table_name("folder_before_insert_verify_active_parent_folder__tr_fn")}()
    SQL

    create_table :gradebook_csvs do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.references :attachment, null: false, index: false
      t.references :progress, null: false, foreign_key: true
      t.references :course, null: false, foreign_key: true

      t.index [:user_id, :course_id]
    end

    create_table :gradebook_filters do |t|
      t.references :course, null: false, foreign_key: true, index: false
      t.references :user, null: false, foreign_key: true
      t.string :name, limit: 255, null: false
      t.jsonb :payload, null: false, default: {}
      t.timestamps precision: 6

      t.index [:course_id, :user_id]
    end

    create_table :gradebook_uploads do |t|
      t.timestamps precision: nil
      t.references :course, null: false, foreign_key: true, index: false
      t.references :user, null: false, foreign_key: true
      t.references :progress, null: false, foreign_key: true
      t.text :gradebook

      t.index [:course_id, :user_id], unique: true
    end

    create_table :grading_period_groups do |t|
      t.references :course, foreign_key: true
      t.references :account, foreign_key: true
      t.timestamps precision: nil
      t.string :workflow_state, default: "active", null: false, limit: 255, index: true
      t.string :title, limit: 255
      t.boolean :weighted
      t.boolean :display_totals_for_all_grading_periods, default: false, null: false
      t.references :root_account, foreign_key: { to_table: :accounts }, index: { where: "root_account_id IS NOT NULL" }
    end

    create_table :grading_periods do |t|
      t.float :weight
      t.timestamp :start_date, null: false
      t.timestamp :end_date, null: false
      t.timestamps precision: nil
      t.string :title, limit: 255
      t.string :workflow_state, default: "active", null: false, limit: 255, index: true
      t.references :grading_period_group, null: false, foreign_key: true
      t.timestamp :close_date
      t.references :root_account, foreign_key: { to_table: :accounts }
    end

    create_table :grading_standards do |t|
      t.string :title, limit: 255
      t.text :data
      t.bigint :context_id, null: false
      t.string :context_type, null: false, limit: 255
      t.timestamps precision: nil
      t.references :user, foreign_key: true, index: { where: "user_id IS NOT NULL" }
      t.integer :usage_count
      t.string :context_code, limit: 255, index: true
      t.string :workflow_state, null: false, limit: 255
      t.string :migration_id, limit: 255
      t.integer :version
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.boolean :points_based, default: false, null: false
      t.decimal :scaling_factor, precision: 5, scale: 2, default: 1.0, null: false

      t.index [:context_id, :context_type]
    end

    create_table :group_categories do |t|
      t.bigint :context_id
      t.string :context_type, limit: 255
      t.string :name, limit: 255
      t.string :role, limit: 255, index: true
      t.timestamp :deleted_at
      t.integer :group_limit
      t.timestamps null: true, precision: nil
      t.string :sis_source_id
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.boolean :non_collaborative, default: false, null: false

      t.replica_identity_index
      t.index [:context_id, :context_type], name: "index_group_categories_on_context"
      t.index [:root_account_id, :sis_source_id], where: "sis_source_id IS NOT NULL", unique: true
      t.index :non_collaborative
    end

    create_table :groups do |t|
      t.string :name, limit: 255
      t.string :workflow_state, null: false, limit: 255
      t.timestamps precision: nil
      t.bigint :context_id, null: false
      t.string :context_type, null: false, limit: 255
      t.integer :max_membership
      t.references :account, null: false, foreign_key: true
      t.timestamp :deleted_at
      t.string :default_view, default: "feed", limit: 255
      t.string :migration_id, limit: 255
      t.bigint :storage_quota
      t.string :uuid, null: false, limit: 255, index: { unique: true }
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.string :sis_source_id, limit: 255
      t.text :stuck_sis_fields
      t.references :group_category, foreign_key: true
      t.text :description
      t.references :avatar_attachment, index: false
      t.boolean :non_collaborative, default: false, null: false

      t.replica_identity_index
      t.index [:context_id, :context_type]
      t.index [:sis_source_id, :root_account_id], where: "sis_source_id IS NOT NULL", unique: true
      t.index :non_collaborative
    end

    create_table :group_memberships do |t|
      t.references :group, null: false, foreign_key: true
      t.string :workflow_state, null: false, limit: 255, index: true
      t.timestamps precision: nil
      t.references :user, null: false, foreign_key: true
      t.string :uuid, null: false, limit: 255, index: { unique: true }
      t.references :root_account, foreign_key: { to_table: :accounts }, index: false, null: false

      t.replica_identity_index
      t.index [:group_id, :user_id], unique: true, where: "workflow_state <> 'deleted'"
    end

    create_table :group_and_membership_importers do |t|
      t.references :group_category, foreign_key: true
      t.references :attachment, foreign_key: true, index: { where: "attachment_id IS NOT NULL" }
      t.string :workflow_state, null: false, default: "active"
      t.timestamps precision: nil
      t.references :course, foreign_key: true
    end

    create_table :late_policies do |t|
      t.references :course, null: false, foreign_key: true, index: { unique: true }
      t.boolean :missing_submission_deduction_enabled, null: false, default: false
      t.decimal :missing_submission_deduction, precision: 5, scale: 2, null: false, default: 100
      t.boolean :late_submission_deduction_enabled, null: false, default: false
      t.decimal :late_submission_deduction, precision: 5, scale: 2, null: false, default: 0
      t.string :late_submission_interval, limit: 16, null: false, default: "day"
      t.boolean :late_submission_minimum_percent_enabled, null: false, default: false
      t.decimal :late_submission_minimum_percent, precision: 5, scale: 2, null: false, default: 0
      t.timestamps precision: nil
      t.references :root_account, foreign_key: { to_table: :accounts }
    end

    create_table :media_objects do |t|
      t.references :user, foreign_key: true, index: { where: "user_id IS NOT NULL" }
      t.bigint :context_id
      t.string :context_type, limit: 255
      t.string :workflow_state, null: false, limit: 255
      t.string :user_type, limit: 255
      t.string :title, limit: 255
      t.string :user_entered_title, limit: 255
      t.string :media_id, null: false, limit: 255, index: true
      t.string :media_type, limit: 255
      t.integer :duration
      t.integer :max_size
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.text :data
      t.timestamps precision: nil
      t.references :attachment
      t.integer :total_size
      t.string :old_media_id, limit: 255, index: true
      t.string :auto_caption_media_id, limit: 255


      t.index [:context_id, :context_type]
    end

    create_table :media_tracks do |t|
      t.references :user, index: false
      t.references :media_object, null: false, index: false
      t.string :kind, default: "subtitles", limit: 255
      t.string :locale, default: "en", limit: 255
      t.text :content, null: false
      t.timestamps precision: nil
      t.text :webvtt_content
      t.references :attachment, index: false
      t.string :workflow_state, null: false, default: "ready", limit: 255
      t.check_constraint "workflow_state IN ('ready', 'failed', 'processing')", name: "chk_workflow_state_enum"

      t.index %i[media_object_id workflow_state]
      t.index %i[attachment_id workflow_state], where: "attachment_id IS NOT NULL"
      t.index [:media_object_id, :locale], name: "media_object_id_locale"
      t.index [:attachment_id, :locale], where: "attachment_id IS NOT NULL", unique: true
    end

    create_table :messages do |t|
      t.text :to
      t.text :from
      t.text :subject
      t.text :body
      t.integer :delay_for, default: 120
      t.timestamp :dispatch_at
      t.timestamp :sent_at, index: { where: "sent_at IS NOT NULL" }
      t.string :workflow_state, limit: 255
      t.text :transmission_errors
      t.boolean :is_bounced
      t.references :notification
      t.references :communication_channel
      t.bigint :context_id
      t.string :context_type, limit: 255
      t.references :user, index: false
      t.timestamps null: true, precision: nil
      t.string :notification_name, limit: 255
      t.text :url
      t.string :path_type, limit: 255
      t.text :from_name
      t.boolean :to_email
      t.text :html_body
      t.references :root_account
      t.string :reply_to_name, limit: 255

      t.index %i[context_id context_type notification_name to user_id], name: "existing_undispatched_message"
      t.index %i[user_id to_email dispatch_at], name: "index_messages_user_id_dispatch_at_to_email"
      t.index :created_at
    end

    create_table :migration_issues do |t|
      t.references :content_migration, null: false, foreign_key: true
      t.text :description
      t.string :workflow_state, null: false, limit: 255
      t.text :fix_issue_html_url
      t.string :issue_type, null: false, limit: 255
      t.references :error_report, index: false
      t.text :error_message
      t.timestamps precision: nil
    end

    create_table :nav_menu_links do |t|
      t.references :context, polymorphic: %i[account course], foreign_key: true, null: false, index: false
      t.string :label, null: false, limit: 255
      t.string :url, null: false, limit: 2048
      t.string :workflow_state, default: "active", null: false, limit: 255
      t.timestamps
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.boolean :course_nav, default: false, null: false
      t.boolean :account_nav, default: false, null: false
      t.boolean :user_nav, default: false, null: false
      t.string :migration_id, limit: 255

      t.check_constraint "workflow_state IN ('active', 'deleted')", name: "chk_workflow_state_enum"
      t.check_constraint "course_nav OR account_nav OR user_nav", name: "chk_at_least_one_nav_type"
      t.check_constraint "(course_id IS NULL) OR (account_nav = false AND user_nav = false)", name: "chk_course_id_implies_only_course_nav"
      t.index %i[course_id workflow_state], where: "course_id IS NOT NULL", name: "index_course_id_and_workflow_state"
      t.index %i[account_id workflow_state course_nav], where: "account_id IS NOT NULL", name: "index_account_id_and_workflow_state"
      t.index %i[course_id migration_id], where: "migration_id IS NOT NULL", name: "index_nav_menu_links_on_course_id_and_migration_id"
      t.replica_identity_index
    end

    create_table :notifications do |t|
      t.string :name, limit: 255, index: { unique: true, name: "index_notifications_unique_on_name" }
      t.string :subject, limit: 255
      t.string :category, limit: 255
      t.integer :delay_for, default: 120
      t.timestamps precision: nil
      t.string :main_link, limit: 255
      t.boolean :priority, default: false, null: false
    end

    create_table :oauth_client_configs do |t|
      t.string :type, null: false
      t.string :identifier, null: false, limit: 255
      t.string :client_name, limit: 255
      t.string :comment, limit: 1024
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.integer :throttle_maximum
      t.integer :throttle_high_water_mark
      t.integer :throttle_outflow
      t.integer :throttle_upfront_cost
      t.references :updated_by, null: false, foreign_key: { to_table: :users }
      t.string :workflow_state, default: "active", null: false
      t.timestamps

      t.check_constraint "type IN ('custom', 'client_id', 'service_user_key', 'token', 'user', 'session', 'ip')", name: "chk_type_enum"
      t.check_constraint "workflow_state IN ('active', 'deleted')", name: "chk_workflow_state_enum"

      t.index %i[type identifier], name: "index_on_client_identifier"
      t.index %i[root_account_id type identifier], unique: true, name: "index_on_root_account_client_identifier"

      t.replica_identity_index
    end


    create_table :one_time_passwords do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.string :code, null: false
      t.boolean :used, null: false, default: false
      t.timestamps precision: nil

      t.index [:user_id, :code], unique: true
    end

    create_table :page_views, id: false do |t|
      t.primary_keys [:request_id]

      t.string :request_id, limit: 255
      t.string :session_id, limit: 255
      t.references :user, null: false, foreign_key: true, index: false
      t.text :url
      t.bigint :context_id
      t.string :context_type, limit: 255
      t.bigint :asset_id
      t.string :asset_type, limit: 255
      t.string :controller, limit: 255
      t.string :action, limit: 255
      t.float :interaction_seconds
      t.timestamps precision: nil
      t.references :developer_key, index: false
      t.boolean :user_request
      t.float :render_time
      t.text :user_agent
      t.references :asset_user_access, index: { name: "index_page_views_asset_user_access_id" }
      t.boolean :participated
      t.boolean :summarized
      t.references :account, index: false
      t.references :real_user, foreign_key: { to_table: :users }, index: { where: "real_user_id IS NOT NULL" }
      t.string :http_method, limit: 255
      t.string :remote_ip, limit: 255

      t.index [:account_id, :created_at]
      t.index [:context_type, :context_id]
      t.index [:summarized, :created_at], name: "index_page_views_summarized_created_at"
      t.index [:user_id, :created_at]
    end

    create_table :plugin_settings do |t|
      t.string :name, default: "", null: false, limit: 255, index: true
      t.text :settings
      t.timestamps precision: nil
      t.boolean :disabled
    end

    create_table :post_policies do |t|
      t.boolean :post_manually, null: false, default: false
      t.references :course, foreign_key: true
      t.references :assignment, foreign_key: true
      t.index [:course_id, :assignment_id], unique: true
      t.timestamps precision: nil
      t.references :root_account, foreign_key: { to_table: :accounts }
    end

    create_table :profiles do |t|
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.references :context,
                   polymorphic: { limit: 255 },
                   null: false,
                   index: { unique: true, name: "index_profiles_on_context_type_and_context_id" }
      t.string :title, limit: 255
      t.string :path, limit: 255
      t.text :description
      t.text :data
      t.string :visibility, limit: 255
      t.integer :position

      t.index [:root_account_id, :path], unique: true
    end

    create_table :progresses do |t|
      t.bigint :context_id, null: false
      t.string :context_type, null: false, limit: 255
      t.references :user, index: false
      t.string :tag, null: false, limit: 255
      t.float :completion
      t.string :delayed_job_id, limit: 255
      t.string :workflow_state, null: false, limit: 255
      t.timestamps precision: nil
      t.text :message
      t.string :cache_key_context, limit: 255
      t.text :results

      t.index [:context_id, :context_type]
      t.index :delayed_job_id,
              where: "workflow_state='queued'",
              name: "index_queued_progresses_on_delayed_job_id"
    end

    create_table :pseudonyms do |t|
      t.references :user, null: false, foreign_key: true
      t.references :account, null: false, foreign_key: true, index: false
      t.string :workflow_state, null: false, limit: 255
      t.string :unique_id, null: false, limit: 255
      t.string :crypted_password, null: false, limit: 255
      t.string :password_salt, null: false, limit: 255
      t.string :persistence_token, null: false, limit: 255, index: true
      t.string :single_access_token, null: false, limit: 255, index: true
      t.string :perishable_token, null: false, limit: 255
      t.integer :login_count, default: 0, null: false
      t.integer :failed_login_count, default: 0, null: false
      t.timestamp :last_request_at
      t.timestamp :last_login_at
      t.timestamp :current_login_at
      t.string :last_login_ip, limit: 255
      t.string :current_login_ip, limit: 255
      t.string :reset_password_token, default: "", null: false, limit: 255
      t.integer :position
      t.timestamps precision: nil
      t.boolean :password_auto_generated
      t.timestamp :deleted_at
      t.string :sis_user_id, limit: 255
      t.references :communication_channel, index: false
      t.text :stuck_sis_fields
      t.string :integration_id, limit: 255
      t.references :authentication_provider, foreign_key: true, index: { where: "authentication_provider_id IS NOT NULL" }
      t.string :declared_user_type, limit: 255
      t.jsonb :unique_ids, null: false, default: {}, if_not_exists: true
      t.string :unique_id_normalized, limit: 255, null: false

      t.replica_identity_index :account_id
      t.index "lower(sis_user_id) #{trgm}.gin_trgm_ops", name: "index_gin_trgm_pseudonyms_sis_user_id", using: :gin
      t.index "lower(unique_id) #{trgm}.gin_trgm_ops", name: "index_gin_trgm_pseudonyms_unique_id", using: :gin
      t.index "lower(integration_id) #{trgm}.gin_trgm_ops", name: "index_gin_trgm_pseudonyms_integration_id", using: :gin
      t.index [:sis_user_id, :account_id], where: "sis_user_id IS NOT NULL", unique: true
      t.index [:integration_id, :account_id],
              unique: true,
              name: "index_pseudonyms_on_integration_id",
              where: "integration_id IS NOT NULL"
      t.index "LOWER(unique_id), account_id", name: "index_pseudonyms_on_unique_id_and_account_id_old"
      t.index [:unique_id_normalized, :account_id], name: "index_pseudonyms_on_unique_id_and_account_id"
      t.index %i[unique_id_normalized account_id],
              name: "index_pseudonyms_unique_without_auth_provider",
              unique: true,
              where: "workflow_state IN ('active', 'suspended') AND authentication_provider_id IS NULL"
      t.index %i[unique_id_normalized account_id authentication_provider_id],
              unique: true,
              where: "workflow_state IN ('active', 'suspended')",
              name: "index_pseudonyms_unique"
    end

    execute(<<~SQL) # rubocop:disable Rails/SquishedSQLHeredocs
      CREATE FUNCTION #{connection.quote_table_name("pseudonyms_before_insert_or_update_enforce_unique_across_auth_providers__tr_fn")}()
      RETURNS trigger AS $$
      DECLARE
        auth_type TEXT;
      BEGIN
        IF (OLD.authentication_provider_id IS DISTINCT FROM NEW.authentication_provider_id OR
            OLD.unique_id_normalized IS DISTINCT FROM NEW.unique_id_normalized OR
            OLD.account_id IS DISTINCT FROM NEW.account_id OR
            OLD.workflow_state IS DISTINCT FROM NEW.workflow_state) AND
            NEW.workflow_state <> 'deleted' THEN
          IF NEW.authentication_provider_id IS NOT NULL THEN
            SELECT ap.auth_type
            INTO auth_type
            FROM authentication_providers ap
            WHERE ap.id = NEW.authentication_provider_id;
          ELSE
            auth_type := NULL;
          END IF;

          IF auth_type IN ('cas', 'saml', 'canvas', 'ldap') THEN
            IF EXISTS (
              SELECT 1
              FROM pseudonyms p
              WHERE p.unique_id_normalized = NEW.unique_id_normalized
                AND p.account_id = NEW.account_id
                AND p.workflow_state <> 'deleted'
                AND p.authentication_provider_id IS NULL
                AND p.id <> NEW.id
            ) THEN
              RAISE EXCEPTION 'duplicate unique_id_normalized found against unassociated pseudonyms'
              USING ERRCODE = '23505',
              DETAIL = format('Key (unique_id_normalized, account_id)=(%s, %s) already exists.', NEW.unique_id_normalized, NEW.account_id);
            END IF;
          ELSIF auth_type IS NULL THEN
            IF EXISTS (
              SELECT 1
              FROM pseudonyms p
              JOIN authentication_providers ap ON ap.id = p.authentication_provider_id
              WHERE p.unique_id_normalized = NEW.unique_id_normalized
                AND p.account_id = NEW.account_id
                AND p.workflow_state <> 'deleted'
                AND ap.auth_type IN ('cas', 'saml', 'canvas', 'ldap')
                AND p.id <> NEW.id
            ) THEN
              RAISE EXCEPTION 'duplicate unique_id_normalized found for unassociated pseudonym'
              USING ERRCODE = '23505',
              DETAIL = format('Key (unique_id_normalized, account_id)=(%s, %s) already exists.', NEW.unique_id_normalized, NEW.account_id);
            END IF;
          END IF;
        END IF;

        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql SET search_path TO #{Shard.current.name};
    SQL

    execute(<<~SQL.squish)
      CREATE TRIGGER pseudonyms_before_insert_or_update_enforce_unique_across_auth_providers__tr
        BEFORE INSERT OR UPDATE ON #{Pseudonym.quoted_table_name}
        FOR EACH ROW
        EXECUTE PROCEDURE #{connection.quote_table_name("pseudonyms_before_insert_or_update_enforce_unique_across_auth_providers__tr_fn")}()
    SQL

    create_table :purgatories do |t|
      t.references :attachment, null: false, foreign_key: true, index: { unique: true }
      t.references :deleted_by_user, foreign_key: { to_table: :users }
      t.timestamps precision: nil
      t.string :workflow_state, null: false, default: "active", index: true
      t.string :old_filename, null: false
      t.string :old_display_name, limit: 255
      t.string :old_content_type, limit: 255
      t.string :new_instfs_uuid
      t.string :old_file_state
      t.string :old_workflow_state
    end

    create_table :quizzes do |t|
      t.string :title, limit: 255
      t.text :description, limit: 16_777_215
      t.text :quiz_data, limit: 16_777_215
      t.float :points_possible
      t.bigint :context_id, null: false
      t.string :context_type, null: false, limit: 255
      t.references :assignment, foreign_key: true, index: { unique: true }
      t.string :workflow_state, null: false, limit: 255
      t.boolean :shuffle_answers, default: false, null: false
      t.boolean :show_correct_answers, default: true, null: false
      t.integer :time_limit
      t.integer :allowed_attempts
      t.string :scoring_policy, limit: 255
      t.string :quiz_type, limit: 255
      t.timestamps precision: nil
      t.timestamp :lock_at
      t.timestamp :unlock_at
      t.timestamp :deleted_at
      t.boolean :could_be_locked, default: false, null: false
      t.references :cloned_item, foreign_key: true, index: { where: "cloned_item_id IS NOT NULL" }
      t.string :access_code, limit: 255
      t.string :migration_id, limit: 255
      t.integer :unpublished_question_count, default: 0
      t.timestamp :due_at
      t.integer :question_count
      t.references :last_assignment, index: false
      t.timestamp :published_at
      t.timestamp :last_edited_at
      t.boolean :anonymous_submissions, default: false, null: false
      t.references :assignment_group, index: false
      t.string :hide_results, limit: 255
      t.string :ip_filter, limit: 255
      t.boolean :one_question_at_a_time, default: false, null: false
      t.boolean :cant_go_back, default: false, null: false
      t.timestamp :show_correct_answers_at
      t.timestamp :hide_correct_answers_at
      t.boolean :only_visible_to_overrides, default: false, null: false
      t.boolean :one_time_results, default: false, null: false
      t.boolean :show_correct_answers_last_attempt, default: false, null: false
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.boolean :disable_timer_autosubmission, default: false, null: false

      t.index [:context_id, :context_type]
    end

    create_table :quiz_groups do |t|
      t.references :quiz, null: false
      t.string :name, limit: 255
      t.integer :pick_count
      t.float :question_points
      t.integer :position
      t.timestamps precision: nil
      t.string :migration_id, limit: 255
      t.references :assessment_question_bank, index: false
      t.references :root_account, foreign_key: { to_table: :accounts }
    end

    create_table :quiz_questions do |t|
      t.references :quiz, index: false
      t.references :quiz_group, index: { name: "quiz_questions_quiz_group_id" }
      t.references :assessment_question, index: { where: "assessment_question_id IS NOT NULL" }
      t.text :question_data
      t.integer :assessment_question_version
      t.integer :position
      t.timestamps null: true, precision: nil
      t.string :migration_id, limit: 255
      t.string :workflow_state, limit: 255
      t.integer :duplicate_index
      t.references :root_account

      t.index [:quiz_id, :assessment_question_id], name: "idx_qqs_on_quiz_and_aq_ids"
      t.index %i[assessment_question_id quiz_group_id duplicate_index],
              name: "index_generated_quiz_questions",
              where: "assessment_question_id IS NOT NULL AND quiz_group_id IS NOT NULL AND workflow_state='generated'",
              unique: true
    end

    create_table :quiz_regrades do |t|
      t.references :user, null: false, foreign_key: true
      t.references :quiz, null: false, foreign_key: true, index: false
      t.integer :quiz_version, null: false
      t.timestamps precision: nil

      t.index [:quiz_id, :quiz_version], unique: true
    end

    create_table :quiz_question_regrades do |t|
      t.references :quiz_regrade, null: false, foreign_key: true, index: false
      t.references :quiz_question, null: false, foreign_key: true, index: { name: "index_qqr_on_qq_id" }
      t.string :regrade_option, null: false, limit: 255
      t.timestamps precision: nil

      t.index [:quiz_regrade_id, :quiz_question_id], unique: true, name: "index_qqr_on_qr_id_and_qq_id"
    end

    create_table :quiz_regrade_runs do |t|
      t.references :quiz_regrade, null: false, foreign_key: true
      t.timestamp :started_at
      t.timestamp :finished_at
      t.timestamps precision: nil
    end

    create_table :quiz_statistics do |t|
      t.references :quiz, foreign_key: true, index: false
      t.boolean :includes_all_versions
      t.boolean :anonymous
      t.timestamps precision: nil
      t.string :report_type, limit: 255
      t.boolean :includes_sis_ids

      t.index [:quiz_id, :report_type]
    end

    create_table :quiz_submissions do |t|
      t.references :quiz, null: false, foreign_key: true, index: false
      t.integer :quiz_version
      t.references :user, foreign_key: { deferrable: :immediate }
      t.text :submission_data, limit: 16_777_215
      t.references :submission
      t.float :score
      t.float :kept_score
      t.text :quiz_data, limit: 16_777_215
      t.timestamp :started_at
      t.timestamp :end_at
      t.timestamp :finished_at
      t.integer :attempt
      t.string :workflow_state, null: false, limit: 255
      t.timestamps precision: nil
      t.integer :fudge_points, default: 0
      t.float :quiz_points_possible
      t.integer :extra_attempts
      t.string :temporary_user_code, limit: 255, index: true
      t.integer :extra_time
      t.boolean :manually_unlocked
      t.boolean :manually_scored
      t.string :validation_token, limit: 255
      t.float :score_before_regrade
      t.boolean :was_preview
      t.boolean :has_seen_results
      t.boolean :question_references_fixed
      t.references :root_account, foreign_key: { to_table: :accounts }

      t.index [:quiz_id, :user_id], unique: true
    end
    # If the column is created as a float with default 0, it becomes 0.0, which
    # would be fine, but it's easier to compare schema consistency this way.
    change_column :quiz_submissions, :fudge_points, :float

    create_table :quiz_submission_events do |t|
      t.integer :attempt, null: false
      t.string :event_type, null: false, limit: 255
      t.references :quiz_submission, null: false, foreign_key: true, index: false
      t.text :event_data
      t.timestamp :created_at, null: false, index: true
      t.timestamp :client_timestamp
      t.references :root_account, foreign_key: { to_table: :accounts }

      t.index %i[quiz_submission_id attempt created_at],
              name: "event_predecessor_locator_index"
    end

    create_table :quiz_submission_snapshots do |t|
      t.references :quiz_submission
      t.integer :attempt
      t.text :data
      t.timestamps null: true, precision: nil
    end

    create_table :roles do |t|
      t.string :name, null: false, limit: 255, index: true
      t.string :base_role_type, null: false, limit: 255
      t.references :account, foreign_key: true
      t.string :workflow_state, null: false, limit: 255
      t.timestamps precision: nil
      t.timestamp :deleted_at
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false

      t.replica_identity_index
      t.index [:account_id, :name], unique: true, name: "index_roles_unique_account_name_where_active", where: "workflow_state = 'active'"
    end

    create_table :role_overrides do |t|
      t.string :permission, limit: 255
      t.boolean :enabled, default: true, null: false
      t.boolean :locked, default: false, null: false
      t.references :context, null: false, foreign_key: { to_table: :accounts }, index: false
      t.string :context_type, limit: 255, null: false
      t.timestamps null: true, precision: nil
      t.boolean :applies_to_self, default: true, null: false
      t.boolean :applies_to_descendants, default: true, null: false
      t.references :role, null: false, foreign_key: true
      t.references :root_account, foreign_key: { to_table: :accounts }, index: false, null: false

      t.replica_identity_index
      t.index %i[context_id context_type role_id permission],
              unique: true,
              name: "index_role_overrides_on_context_role_permission"
    end

    create_table :rubrics do |t|
      t.references :user, foreign_key: true
      t.references :rubric, foreign_key: true, index: { where: "rubric_id IS NOT NULL" }
      t.bigint :context_id, null: false
      t.string :context_type, null: false, limit: 255
      t.text :data
      t.float :points_possible
      t.string :title, limit: 255
      t.text :description
      t.timestamps precision: nil
      t.boolean :reusable, default: false
      t.boolean :public, default: false
      t.boolean :read_only, default: false
      t.integer :association_count, default: 0
      t.boolean :free_form_criterion_comments
      t.string :context_code, limit: 255
      t.string :migration_id, limit: 255
      t.boolean :hide_score_total
      t.string :workflow_state, default: "active", null: false, limit: 255
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.boolean :hide_points, default: false, null: false
      t.string :rating_order, default: "descending", null: false
      t.string :button_display, default: "numeric", null: false
      t.references :rubric_imports, foreign_key: true

      t.check_constraint "rating_order IN ('descending', 'ascending')", name: "chk_rating_order_enum"
      t.check_constraint "button_display IN ('numeric', 'emoji', 'letter', 'points')", name: "chk_button_display_enum"

      t.index [:context_id, :context_type]
    end

    create_table :rubric_associations do |t|
      t.references :rubric, null: false, foreign_key: true
      t.bigint :association_id, null: false
      t.string :association_type, null: false, limit: 255
      t.boolean :use_for_grading
      t.timestamps precision: nil
      t.string :title, limit: 255
      t.text :summary_data
      t.string :purpose, null: false, limit: 255
      t.string :url, limit: 255
      t.bigint :context_id, null: false
      t.string :context_type, null: false, limit: 255
      t.boolean :hide_score_total
      t.boolean :bookmarked, default: true
      t.string :context_code, limit: 255, index: true
      t.boolean :hide_points, default: false
      t.references :root_account
      t.string :workflow_state, default: "active", null: false

      t.index [:association_id, :association_type], name: "index_rubric_associations_on_aid_and_atype"
      t.index [:context_id, :context_type]
    end

    create_table :rubric_assessments do |t|
      t.references :user, foreign_key: true
      t.references :rubric, null: false, foreign_key: true
      t.references :rubric_association, foreign_key: true
      t.float :score
      t.text :data
      t.timestamps precision: nil
      t.bigint :artifact_id, null: false
      t.string :artifact_type, null: false, limit: 255
      t.string :assessment_type, null: false, limit: 255
      t.references :assessor, foreign_key: { to_table: :users }
      t.integer :artifact_attempt
      t.boolean :hide_points, default: false, null: false
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.references :rubric_assessment_imports, foreign_key: true

      t.index [:artifact_id, :artifact_type]
    end

    create_table :rubric_assessment_imports do |t|
      t.references :root_account, foreign_key: { to_table: :accounts }, index: false, null: false
      t.string :workflow_state, null: false
      t.references :user, foreign_key: true
      t.references :assignment, foreign_key: true
      t.references :attachment, foreign_key: true
      t.references :course, foreign_key: true
      t.integer :progress, default: 0, null: false
      t.integer :error_count, default: 0, null: false
      t.json :error_data
      t.timestamps

      t.replica_identity_index
    end

    create_table :rubric_criteria do |t|
      t.references :rubric, null: false, foreign_key: { to_table: :rubrics }
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.text :description
      t.text :long_description
      t.integer :order, null: false
      t.decimal :points, null: false
      t.boolean :criterion_use_range, null: false, default: false
      t.decimal :mastery_points
      t.boolean :ignore_for_scoring, null: false, default: false
      t.string :workflow_state, null: false, default: "active", limit: 255
      t.references :created_by, null: false, foreign_key: { to_table: :users }
      t.references :deleted_by, foreign_key: { to_table: :users }
      t.timestamps

      t.replica_identity_index
    end

    create_table :rubric_imports do |t|
      t.references :root_account, foreign_key: { to_table: :accounts }, index: false, null: false
      t.string :workflow_state, null: false
      t.references :user, foreign_key: true
      t.references :attachment, foreign_key: true
      t.integer :progress, default: 0, null: false
      t.integer :error_count, default: 0, null: false
      t.json :error_data
      t.timestamps
      t.references :context, polymorphic: %i[account course], foreign_key: true, null: false

      t.replica_identity_index
    end

    create_table :scheduled_posts do |t|
      t.timestamp :post_comments_at, null: false
      t.timestamp :post_comments_ran_at
      t.timestamp :post_grades_at, null: false
      t.timestamp :post_grades_ran_at
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.references :post_policy, null: false, foreign_key: { to_table: :post_policies, on_delete: :cascade }, index: { unique: true }
      t.references :assignment, null: false, foreign_key: { to_table: :assignments, on_delete: :cascade }, index: { unique: true }
      t.timestamps

      t.replica_identity_index
      t.index [:post_comments_at, :post_comments_ran_at], name: "index_scheduled_posts_on_pending_comments"
      t.index [:post_grades_at, :post_grades_ran_at], name: "index_scheduled_posts_on_pending_grades"
    end

    create_table :scores do |t|
      t.references :enrollment, null: false, foreign_key: true, index: { name: "index_enrollment_scores" }
      t.references :grading_period, foreign_key: true, index: { where: "grading_period_id IS NOT NULL" }
      t.string :workflow_state, default: :active, null: false, limit: 255
      t.float :current_score
      t.float :final_score
      t.timestamps null: true, precision: nil
      t.references :assignment_group
      t.boolean :course_score, default: false, null: false
      t.float :unposted_current_score
      t.float :unposted_final_score
      t.float :current_points
      t.float :unposted_current_points
      t.float :final_points
      t.float :unposted_final_points
      t.float :override_score
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.references :custom_grade_status, foreign_key: true, index: { where: "custom_grade_status_id IS NOT NULL" }

      t.index %i[enrollment_id grading_period_id],
              unique: true,
              where: "grading_period_id IS NOT NULL",
              name: "index_grading_period_scores"
      t.index %i[enrollment_id assignment_group_id],
              unique: true,
              where: "assignment_group_id IS NOT NULL",
              name: "index_assignment_group_scores"
      t.index :enrollment_id, unique: true, where: "course_score", name: "index_course_scores"
    end

    create_table :score_metadata do |t|
      t.references :score, null: false, foreign_key: true, index: { unique: true }
      t.json :calculation_details, default: {}, null: false
      t.timestamps precision: nil
      t.string :workflow_state, default: "active", null: false
    end

    create_table :score_statistics do |t|
      t.references :assignment, null: false, index: { unique: true }, foreign_key: true
      t.float :minimum, null: false
      t.float :maximum, null: false
      t.float :mean, null: false
      t.integer :count, null: false
      t.timestamps precision: nil
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.float :lower_q
      t.float :median
      t.float :upper_q
    end

    create_table :session_persistence_tokens do |t|
      t.string :token_salt, null: false, limit: 255
      t.string :crypted_token, null: false, limit: 255
      t.references :pseudonym, null: false, foreign_key: true
      t.timestamps precision: nil
    end

    create_table :settings do |t|
      t.string :name, limit: 255, index: { unique: true }
      t.text :value
      t.timestamps precision: nil
      t.boolean :secret, default: false, null: false
    end

    create_table :shared_brand_configs do |t|
      t.string :name, limit: 255
      t.references :account, foreign_key: true
      t.string :brand_config_md5, limit: 32, null: false, index: true
      t.timestamps precision: nil

      t.foreign_key :brand_configs, column: :brand_config_md5, primary_key: :md5
    end

    create_table :standard_grade_statuses do |t|
      t.string :color, limit: 7, null: false
      t.string :status_name, null: false
      t.boolean :hidden, default: false, null: false
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }, index: false
      t.timestamps precision: 6

      t.replica_identity_index
      t.index [:status_name, :root_account_id], unique: true, name: "index_standard_status_on_name_and_root_account_id"
    end

    create_table :stream_items do |t|
      t.text :data, null: false
      t.timestamps precision: nil
      t.references :context, polymorphic: { limit: 255 }, index: false
      t.string :asset_type, null: false, limit: 255
      t.bigint :asset_id
      t.string :notification_category, limit: 255

      t.index [:asset_type, :asset_id], unique: true
      t.index :updated_at
    end

    create_table :stream_item_instances do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.references :stream_item, null: false
      t.boolean :hidden, default: false, null: false
      t.string :workflow_state, limit: 255
      t.references :context, polymorphic: { limit: 255 }, index: { name: "index_stream_item_instances_on_context_type_and_context_id" }

      t.index %i[user_id hidden id stream_item_id], name: "index_stream_item_instances_global"
      t.index [:stream_item_id, :user_id], unique: true
      t.index [:user_id, :context_id],
              name: "index_stream_item_instances_on_user_and_context",
              where: "NOT hidden"
    end

    create_table :submissions do |t|
      t.text :body, limit: 16_777_215
      t.string :url, limit: 255
      t.references :attachment, index: false
      t.string :grade, limit: 255
      t.float :score
      t.timestamp :submitted_at, index: true
      t.references :assignment, null: false, foreign_key: true, index: false
      t.references :user, null: false, foreign_key: { deferrable: :immediate }, index: false
      t.string :submission_type, limit: 255
      t.string :workflow_state, null: false, limit: 255
      t.timestamps null: true, precision: nil
      t.references :group, foreign_key: true, index: { where: "group_id IS NOT NULL" }
      t.text :attachment_ids
      t.boolean :processed
      t.boolean :grade_matches_current_submission
      t.float :published_score
      t.string :published_grade, limit: 255
      t.timestamp :graded_at, index: { using: :brin }
      t.float :student_entered_score
      t.references :grader, index: false
      t.string :media_comment_id, limit: 255
      t.string :media_comment_type, limit: 255
      t.references :quiz_submission, foreign_key: true, index: { where: "quiz_submission_id IS NOT NULL" }
      t.integer :submission_comments_count
      t.integer :attempt
      t.references :media_object, foreign_key: true, index: { where: "media_object_id IS NOT NULL" }
      t.timestamp :cached_due_date, index: true
      t.boolean :excused
      t.boolean :graded_anonymously
      t.string :late_policy_status, limit: 16, index: { where: "workflow_state<>'deleted' AND late_policy_status IS NOT NULL" }
      t.decimal :points_deducted, precision: 12, scale: 2
      t.references :grading_period, foreign_key: true, index: { where: "grading_period_id IS NOT NULL" }
      t.bigint :seconds_late_override
      t.string :anonymous_id, limit: 5
      t.timestamp :last_comment_at
      t.integer :extra_attempts
      t.timestamp :posted_at
      t.string :cached_tardiness, limit: 16
      t.references :course, foreign_key: true, index: false, null: false
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.boolean :redo_request, default: false, null: false
      t.references :proxy_submitter, foreign_key: { to_table: :users }
      t.references :custom_grade_status, foreign_key: true, index: { where: "custom_grade_status_id IS NOT NULL" }
      t.string :sticker, limit: 255
      t.integer :body_word_count
      t.references :real_submitter,
                   foreign_key: { to_table: :users, on_delete: :nullify },
                   index: { where: "real_submitter_id IS NOT NULL" }
      t.datetime :posted_comments_at
      t.string :grading_revision, limit: 32, null: false, default: "0"

      t.index [:assignment_id, :submission_type]
      t.index [:user_id, :assignment_id], unique: true
      t.index [:assignment_id, :user_id]
      t.index :assignment_id, name: "index_submissions_needs_grading", where: <<~SQL.squish
        submissions.submission_type IS NOT NULL
        AND (submissions.excused = 'f' OR submissions.excused IS NULL)
        AND (submissions.workflow_state = 'pending_review'
          OR (submissions.workflow_state IN ('submitted', 'graded')
            AND (submissions.score IS NULL OR NOT submissions.grade_matches_current_submission)
          )
        )
      SQL
      t.index [:assignment_id, :grading_period_id],
              name: "index_active_submissions",
              where: "workflow_state <> 'deleted'"
      t.index [:assignment_id, :grading_period_id],
              where: "workflow_state<>'deleted' AND grading_period_id IS NOT NULL",
              name: "index_active_submissions_gp"
      t.index %i[assignment_id anonymous_id], unique: true, where: "anonymous_id IS NOT NULL"
      t.index "user_id, GREATEST(submitted_at, created_at)", name: "index_submissions_on_user_and_greatest_dates"
      t.index :user_id,
              where: "(score IS NOT NULL AND workflow_state = 'graded') OR excused = TRUE",
              name: "index_submissions_graded_or_excused_on_user_id"
      t.index :assignment_id,
              where: "workflow_state <> 'deleted' AND ((score IS NOT NULL AND workflow_state = 'graded') OR excused = TRUE)",
              name: "index_submissions_graded_or_excused_on_assignment_id"
      t.index [:user_id, :cached_due_date]
      t.index [:user_id, :course_id]
      t.index [:user_id, :course_id],
              where: "(score IS NOT NULL OR grade IS NOT NULL) AND workflow_state<>'deleted'",
              name: "index_submissions_with_grade"
      t.index [:course_id, :cached_due_date]
      t.index :user_id, where: "late_policy_status='missing'", name: "index_on_submissions_missing_for_user"
      t.index :assignment_id, name: "index_graded_submissions_on_assignments", where: "workflow_state='graded'"
      t.index %i[assignment_id cached_due_date], where: "workflow_state <> 'deleted'"
    end

    create_table :submission_comments do |t|
      t.text :comment
      t.references :submission, foreign_key: true
      t.references :author, foreign_key: { to_table: :users }
      t.string :author_name, limit: 255
      t.string :group_comment_id, limit: 255
      t.timestamps precision: nil
      t.text :attachment_ids
      t.string :media_comment_id, limit: 255
      t.string :media_comment_type, limit: 255
      t.bigint :context_id
      t.string :context_type, limit: 255
      t.text :cached_attachments
      t.boolean :anonymous
      t.boolean :teacher_only_comment, default: false
      t.boolean :hidden, default: false
      t.boolean :draft, default: false, null: false, index: true
      t.timestamp :edited_at
      t.integer :attempt, index: true
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.string :workflow_state, default: "active", null: false

      t.index [:context_id, :context_type]
    end

    create_table :submission_drafts do |t|
      t.references :submission, null: false, foreign_key: true
      t.integer :submission_attempt, index: true, null: false
      t.text :body
      t.text :url
      t.string :active_submission_type
      # This is actually the media_id e.g. m-123456 rather than the media_object.id
      t.string :media_object_id
    end

    create_table :submission_draft_attachments do |t|
      t.references :submission_draft, null: false
      t.references :attachment, null: false

      t.index [:submission_draft_id, :attachment_id],
              name: "index_submission_draft_and_attachment_unique",
              unique: true
    end

    create_table :submission_versions do |t|
      t.bigint :context_id
      t.string :context_type, limit: 255
      t.references :version
      t.references :user, index: false
      t.references :assignment, index: false
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.timestamps null: false, default: -> { "now()" }

      t.index %i[context_id version_id user_id assignment_id],
              name: "index_submission_versions",
              where: "context_type='Course'",
              unique: true
    end

    # rubocop:disable Rails/SquishedSQLHeredocs
    execute(<<~SQL)
      CREATE FUNCTION #{connection.quote_table_name("submission_comment_after_save_set_last_comment_at__tr_fn")} () RETURNS trigger AS $$
      BEGIN
        UPDATE submissions
        SET last_comment_at = (
           SELECT MAX(submission_comments.created_at) FROM submission_comments
            WHERE submission_comments.submission_id=submissions.id AND
            submission_comments.author_id <> submissions.user_id AND
            submission_comments.draft <> 't'
        ) WHERE id = NEW.submission_id;
        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql;
    SQL

    execute(<<~SQL)
      CREATE FUNCTION #{connection.quote_table_name("submission_comment_after_delete_set_last_comment_at__tr_fn")} () RETURNS trigger AS $$
      BEGIN
        UPDATE submissions
        SET last_comment_at = (
           SELECT MAX(submission_comments.created_at) FROM submission_comments
            WHERE submission_comments.submission_id=submissions.id AND
            submission_comments.author_id <> submissions.user_id AND
            submission_comments.draft <> 't'
        ) WHERE id = OLD.submission_id;
        RETURN OLD;
      END;
      $$ LANGUAGE plpgsql;
    SQL
    # rubocop:enable Rails/SquishedSQLHeredocs

    set_search_path("submission_comment_after_save_set_last_comment_at__tr_fn", "()")
    set_search_path("submission_comment_after_delete_set_last_comment_at__tr_fn", "()")

    execute(<<~SQL.squish)
      CREATE TRIGGER submission_comment_after_insert_set_last_comment_at__tr
        AFTER INSERT ON #{SubmissionComment.quoted_table_name}
        FOR EACH ROW
        WHEN (NEW.draft <> 't')
        EXECUTE PROCEDURE #{connection.quote_table_name("submission_comment_after_save_set_last_comment_at__tr_fn")}()
    SQL

    execute(<<~SQL.squish)
      CREATE TRIGGER submission_comment_after_update_set_last_comment_at__tr
        AFTER UPDATE OF draft ON #{SubmissionComment.quoted_table_name}
        FOR EACH ROW
        EXECUTE PROCEDURE #{connection.quote_table_name("submission_comment_after_save_set_last_comment_at__tr_fn")}()
    SQL

    execute(<<~SQL.squish)
      CREATE TRIGGER submission_comment_after_delete_set_last_comment_at__tr
        AFTER DELETE ON #{SubmissionComment.quoted_table_name}
        FOR EACH ROW
        WHEN (OLD.draft <> 't')
        EXECUTE PROCEDURE #{connection.quote_table_name("submission_comment_after_delete_set_last_comment_at__tr_fn")}()
    SQL

    create_table :switchman_shards do |t|
      t.string :name, limit: 255
      t.string :database_server_id, limit: 255, index: { unique: true,
                                                         where: "name IS NULL",
                                                         name: "index_switchman_shards_unique_primary_shard" }
      t.boolean :default, default: false, null: false, index: { unique: true, where: '"default"' }
      t.text :settings
      t.references :delayed_jobs_shard,
                   foreign_key: { to_table: :switchman_shards },
                   index: { where: "delayed_jobs_shard_id IS NOT NULL" }
      t.timestamps precision: nil
      t.boolean :block_stranded, default: false
      t.boolean :jobs_held, default: false
      t.references :migrate_from_delayed_jobs_shard, foreign_key: { to_table: :switchman_shards }

      t.index [:database_server_id, :name], unique: true
      t.index "(true)",
              unique: true,
              where: "database_server_id IS NULL AND name IS NULL",
              name: "index_switchman_shards_unique_primary_db_and_shard"
    end

    create_table :terms_of_service_contents do |t|
      t.text :content, null: false
      t.timestamps precision: nil
      t.timestamp :terms_updated_at, null: false
      t.string :workflow_state, null: false
      t.references :account, foreign_key: true, index: { unique: true }
    end

    create_table :terms_of_services do |t|
      t.string :terms_type, null: false, default: "default"
      t.boolean :passive, null: false, default: true
      t.references :terms_of_service_content, index: false
      t.references :account, null: false, foreign_key: true, index: { unique: true }
      t.timestamps precision: nil
      t.string :workflow_state, null: false
    end

    create_table :thumbnails do |t|
      t.references :parent
      t.string :content_type, null: false, limit: 255
      t.string :filename, null: false, limit: 255
      t.string :thumbnail, limit: 255
      t.integer :size, null: false
      t.integer :width
      t.integer :height
      t.timestamps precision: nil
      t.string :uuid, limit: 255
      t.string :namespace, limit: 255

      t.index [:parent_id, :thumbnail], unique: true, name: "index_thumbnails_size"
    end

    create_table :usage_rights do |t|
      t.bigint :context_id, null: false
      t.string :context_type, null: false, limit: 255
      t.string :use_justification, null: false, limit: 255
      t.string :license, null: false, limit: 255
      t.text :legal_copyright

      t.index [:context_id, :context_type], name: "usage_rights_context_idx"
    end

    create_table :user_account_associations do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.references :account, null: false, foreign_key: true
      t.integer :depth
      t.timestamps precision: nil
      t.references :root_account, foreign_key: { to_table: :accounts }, index: false, null: false

      t.replica_identity_index
      t.index [:user_id, :account_id], unique: true
    end

    create_table :user_merge_data do |t|
      t.references :user, null: false, foreign_key: true
      t.references :from_user, null: false
      t.timestamps precision: nil
      t.string :workflow_state, null: false, default: "active", limit: 255
    end

    create_table :user_merge_data_items do |t|
      t.references :user_merge_data, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :item_type, null: false, limit: 255
      t.text :item, null: false
    end

    create_table :user_merge_data_records do |t|
      t.references :user_merge_data, null: false, foreign_key: true
      t.bigint :context_id, null: false
      t.references :previous_user, null: false, index: false
      t.string :context_type, null: false, limit: 255
      t.string :previous_workflow_state, limit: 255

      t.index %i[context_id context_type user_merge_data_id previous_user_id],
              name: "index_user_merge_data_records_on_context_id_and_context_type"
    end

    create_table :user_preference_values do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.string :key, null: false
      t.string :sub_key
      t.text :value

      t.index %i[user_id key sub_key], unique: true, name: "index_user_preference_values_on_keys"
      t.index [:user_id, :key],
              unique: true,
              where: "sub_key IS NULL",
              name: "index_user_preference_values_on_key_no_sub_key"
    end

    create_table :user_profiles do |t|
      t.text :bio
      t.string :title, limit: 255
      t.references :user, foreign_key: true, null: false
      t.string :pronunciation, limit: 255
    end

    create_table :versions do |t|
      t.bigint :versionable_id
      t.string :versionable_type, limit: 255
      t.integer :number
      t.text :yaml, limit: 16_777_215
      t.timestamp :created_at

      t.index %i[versionable_id versionable_type number], unique: true, name: "index_versions_on_versionable_object_and_number"
    end

    create_table :viewed_submission_comments do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.references :submission_comment, null: false, foreign_key: true
      t.timestamp :viewed_at, null: false

      t.index [:user_id, :submission_comment_id], name: "index_viewed_submission_comments_user_comment", unique: true
    end

    create_table :wikis do |t|
      t.string :title, limit: 255
      t.timestamps precision: nil
      t.text :front_page_url
      t.boolean :has_no_front_page
      t.references :root_account, foreign_key: { to_table: :accounts }
    end

    create_table :wiki_pages do |t|
      t.references :wiki, null: false, foreign_key: true
      t.string :title, limit: 255
      t.text :body, limit: 16_777_215
      t.string :workflow_state, null: false, limit: 255
      t.references :user, foreign_key: true
      t.timestamps precision: nil
      t.text :url
      t.boolean :protected_editing, default: false
      t.string :editing_roles, limit: 255
      t.timestamp :revised_at
      t.boolean :could_be_locked
      t.references :cloned_item, foreign_key: true, index: { where: "cloned_item_id IS NOT NULL" }
      t.string :migration_id, limit: 255
      t.bigint :context_id, null: false
      t.string :context_type, null: false
      t.references :root_account, foreign_key: { to_table: :accounts }
      t.timestamp :publish_at
      t.references :current_lookup, foreign_key: { to_table: :wiki_page_lookups }
      t.timestamp :unlock_at, precision: 6
      t.timestamp :lock_at, precision: 6
      t.boolean :only_visible_to_overrides, null: false, default: false

      t.index [:context_id, :context_type]
      t.index %i[context_id context_type id]
    end

    create_table :wiki_page_lookups do |t|
      t.text :slug, null: false, index: false
      t.references :wiki_page, null: false, foreign_key: { deferrable: :deferred, on_delete: :cascade }
      t.references :root_account, foreign_key: { to_table: :accounts }, index: false, null: false
      t.bigint :context_id, null: false
      t.string :context_type, null: false, limit: 255
      t.timestamps precision: 6

      t.replica_identity_index
      t.index %i[context_id context_type slug],
              name: "unique_index_on_context_and_slug",
              unique: true
    end

    create_table :document_annotation_contexts do |t|
      t.references :attachment, null: false, foreign_key: true
      t.references :submission, null: false, foreign_key: true
      t.references :root_account, null: false, foreign_key: { to_table: :accounts }
      t.integer :submission_attempt
      t.timestamps
      t.index %i[submission_id attachment_id submission_attempt], unique: true, name: "document_attempt"
      t.index %i[submission_id attachment_id], unique: true, where: "submission_attempt IS NULL", name: "document_draft"
    end

    create_table :document_annotations do |t|
      t.references :document_annotation_context, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: true
      t.integer :page, null: false
      t.integer :x, null: false
      t.integer :y, null: false
      t.text :body, null: false
      t.timestamps
    end

    unless Rails.env.production?
      # this user is *not* used in production! it's only used to simulate a read-only secondary database in dev/test

      # the user is cluster-wide ...
      unless readonly_user_exists?
        execute("CREATE USER canvas_readonly_user")
      end

      quoted_schema = connection.quote_local_table_name(Shard.current.name)

      # ... but needs permissions on each shard's schema
      execute("GRANT USAGE ON SCHEMA #{quoted_schema} TO canvas_readonly_user")
      execute("GRANT SELECT ON ALL TABLES IN SCHEMA #{quoted_schema} TO canvas_readonly_user")
      execute("ALTER DEFAULT PRIVILEGES IN SCHEMA #{quoted_schema} GRANT SELECT ON TABLES TO canvas_readonly_user")
    end

    change_column :schema_migrations, :version, :string, limit: 255
  end

  def readonly_user_exists?
    !!connection.select_value("SELECT 1 AS one FROM pg_roles WHERE rolname='canvas_readonly_user'")
  end

  def create_job_tables
    create_table :delayed_jobs do |t|
      # Allows some jobs to jump to the front of the queue
      t.integer :priority, default: 0
      # Provides for retries, but still fail eventually.
      t.integer :attempts, default: 0
      # YAML-encoded string of the object that will do work
      t.text :handler
      # reason for last failure (See Note below)
      t.text :last_error
      # The queue that this job is in
      t.string :queue, limit: 255, null: false
      # When to run.
      # Could be Time.zone.now for immediately, or sometime in the future.
      t.timestamp :run_at, null: false
      # Set when a client is working on this object
      t.timestamp :locked_at
      # Set when all retries have failed
      t.timestamp :failed_at
      # Who is working on this object (if locked)
      t.string :locked_by, limit: 255, index: { where: "locked_by IS NOT NULL" }

      t.timestamps precision: nil

      t.string :tag, limit: 255, index: true
      t.integer :max_attempts
      t.string :strand, limit: 255
      t.boolean :next_in_strand, default: true, null: false
      t.bigint :shard_id, index: true
      t.string :source, limit: 255
      t.integer :max_concurrent, default: 1, null: false
      t.timestamp :expires_at
      t.integer :strand_order_override, default: 0, null: false
      t.string :singleton, index: { where: "singleton IS NOT NULL AND (locked_by IS NULL OR locked_by = '#{::Delayed::Backend::Base::ON_HOLD_LOCKED_BY}')",
                                    unique: true,
                                    name: "index_delayed_jobs_on_singleton_not_running" }

      t.index %i[priority run_at id],
              where: "queue = 'canvas_queue' AND locked_at IS NULL AND next_in_strand",
              name: "get_delayed_jobs_index"
      t.index %i[strand id], name: "index_delayed_jobs_on_strand"
      t.index %i[run_at tag]
      t.index               %i[strand strand_order_override id],
                            where: "strand IS NOT NULL",
                            name: "next_in_strand_index"
      t.index %i[strand next_in_strand id],
              name: "n_strand_index",
              where: "strand IS NOT NULL"
      t.index :singleton,
              where: "singleton IS NOT NULL AND locked_by IS NOT NULL AND locked_by <> '#{::Delayed::Backend::Base::ON_HOLD_LOCKED_BY}'",
              unique: true,
              name: "index_delayed_jobs_on_singleton_running"
    end

    search_path = Shard.current.name

    # use an advisory lock based on the name of the strand, instead of locking the whole table
    # note that we're using half of the md5, so collisions are possible, but we don't really
    # care because that would just be the old behavior, whereas for the most part locking will
    # be much smaller
    execute(<<~SQL) # rubocop:disable Rails/SquishedSQLHeredocs
      CREATE FUNCTION #{connection.quote_table_name("half_md5_as_bigint")}(strand varchar) RETURNS bigint AS $$
        DECLARE
          strand_md5 bytea;
        BEGIN
          strand_md5 := decode(md5(strand), 'hex');
          RETURN (CAST(get_byte(strand_md5, 0) AS bigint) << 56) +
                                    (CAST(get_byte(strand_md5, 1) AS bigint) << 48) +
                                    (CAST(get_byte(strand_md5, 2) AS bigint) << 40) +
                                    (CAST(get_byte(strand_md5, 3) AS bigint) << 32) +
                                    (CAST(get_byte(strand_md5, 4) AS bigint) << 24) +
                                    (get_byte(strand_md5, 5) << 16) +
                                    (get_byte(strand_md5, 6) << 8) +
                                     get_byte(strand_md5, 7);
        END;
        $$ LANGUAGE plpgsql SET search_path TO #{search_path};
    SQL

    # create the insert trigger
    execute(<<~SQL)
      CREATE FUNCTION #{connection.quote_table_name("delayed_jobs_before_insert_row_tr_fn")} () RETURNS trigger AS $$
      BEGIN
        IF NEW.strand IS NOT NULL THEN
          PERFORM pg_advisory_xact_lock(half_md5_as_bigint(NEW.strand));
          IF (SELECT COUNT(*) FROM (
              SELECT 1 FROM delayed_jobs WHERE strand = NEW.strand AND next_in_strand=true LIMIT NEW.max_concurrent
            ) s) = NEW.max_concurrent THEN
            NEW.next_in_strand := false;
          END IF;
        END IF;
        IF NEW.singleton IS NOT NULL THEN
          PERFORM pg_advisory_xact_lock(half_md5_as_bigint(CONCAT('singleton:', NEW.singleton)));
          -- this condition seems silly, but it forces postgres to use the two partial indexes on singleton,
          -- rather than doing a seq scan
          PERFORM 1 FROM delayed_jobs WHERE singleton = NEW.singleton AND (locked_by IS NULL OR locked_by = '#{::Delayed::Backend::Base::ON_HOLD_LOCKED_BY}' OR locked_by <> '#{::Delayed::Backend::Base::ON_HOLD_LOCKED_BY}');
          IF FOUND THEN
            NEW.next_in_strand := false;
          END IF;
        END IF;
        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql SET search_path TO #{::Switchman::Shard.current.name};
    SQL
    execute("CREATE TRIGGER delayed_jobs_before_insert_row_tr BEFORE INSERT ON #{connection.quote_table_name(Delayed::Job.table_name)} FOR EACH ROW WHEN (NEW.strand IS NOT NULL OR NEW.singleton IS NOT NULL) EXECUTE PROCEDURE #{connection.quote_table_name("delayed_jobs_before_insert_row_tr_fn")}()")

    # create the delete trigger
    execute(<<~SQL)
      CREATE FUNCTION #{connection.quote_table_name("delayed_jobs_after_delete_row_tr_fn")} () RETURNS trigger AS $$
      DECLARE
        next_strand varchar;
        running_count integer;
        should_lock boolean;
        should_be_precise boolean;
        update_query varchar;
        skip_locked varchar;
        transition boolean;
      BEGIN
        IF OLD.strand IS NOT NULL THEN
          should_lock := true;
          should_be_precise := OLD.id % (OLD.max_concurrent * 4) = 0;

          IF NOT should_be_precise AND OLD.max_concurrent > 16 THEN
            running_count := (SELECT COUNT(*) FROM (
              SELECT 1 as one FROM delayed_jobs WHERE strand = OLD.strand AND next_in_strand = 't' LIMIT OLD.max_concurrent
            ) subquery_for_count);
            should_lock := running_count < OLD.max_concurrent;
          END IF;

          IF should_lock THEN
            PERFORM pg_advisory_xact_lock(half_md5_as_bigint(OLD.strand));
          END IF;

          -- note that we don't really care if the row we're deleting has a singleton, or if it even
          -- matches the row(s) we're going to update. we just need to make sure that whatever
          -- singleton we grab isn't already running (which is a simple existence check, since
          -- the unique indexes ensure there is at most one singleton running, and one queued)
          update_query := 'UPDATE delayed_jobs SET next_in_strand=true WHERE id IN (
            SELECT id FROM delayed_jobs j2
              WHERE next_in_strand=false AND
                j2.strand=$1.strand AND
                (j2.singleton IS NULL OR NOT EXISTS (SELECT 1 FROM delayed_jobs j3 WHERE j3.singleton=j2.singleton AND j3.id<>j2.id AND (j3.locked_by IS NULL OR j3.locked_by = ''#{::Delayed::Backend::Base::ON_HOLD_LOCKED_BY}'' OR j3.locked_by <> ''#{::Delayed::Backend::Base::ON_HOLD_LOCKED_BY}'')))
              ORDER BY j2.strand_order_override ASC, j2.id ASC
              LIMIT ';

          IF should_be_precise THEN
            running_count := (SELECT COUNT(*) FROM (
              SELECT 1 FROM delayed_jobs WHERE strand = OLD.strand AND next_in_strand = 't' LIMIT OLD.max_concurrent
            ) s);
            IF running_count < OLD.max_concurrent THEN
              update_query := update_query || '($1.max_concurrent - $2)';
            ELSE
              -- we have too many running already; just bail
              RETURN OLD;
            END IF;
          ELSE
            update_query := update_query || '1';

            -- n-strands don't require precise ordering; we can make this query more performant
            IF OLD.max_concurrent > 1 THEN
              skip_locked := ' SKIP LOCKED';
            END IF;
          END IF;

          update_query := update_query || ' FOR UPDATE' || COALESCE(skip_locked, '') || ')';
          EXECUTE update_query USING OLD, running_count;
        END IF;

        IF OLD.singleton IS NOT NULL THEN
          PERFORM pg_advisory_xact_lock(half_md5_as_bigint(CONCAT('singleton:', OLD.singleton)));

          transition := EXISTS (SELECT 1 FROM delayed_jobs AS j1 WHERE j1.singleton = OLD.singleton AND j1.strand IS DISTINCT FROM OLD.strand AND locked_by IS NULL);

          IF transition THEN
            next_strand := (SELECT j1.strand FROM delayed_jobs AS j1 WHERE j1.singleton = OLD.singleton AND j1.strand IS DISTINCT FROM OLD.strand AND locked_by IS NULL AND j1.strand IS NOT NULL LIMIT 1);

            IF next_strand IS NOT NULL THEN
              -- if the singleton has a new strand defined, we need to lock it to ensure we obey n_strand constraints --
              IF NOT pg_try_advisory_xact_lock(half_md5_as_bigint(next_strand)) THEN
                -- a failure to acquire the lock means that another process already has it and will thus handle this singleton --
                RETURN OLD;
              END IF;
            END IF;
          ELSIF OLD.strand IS NOT NULL THEN
            -- if there is no transition and there is a strand then we have already handled this singleton in the case above --
            RETURN OLD;
          END IF;

          -- handles transitioning a singleton from stranded to not stranded --
          -- handles transitioning a singleton from unstranded to stranded --
          -- handles transitioning a singleton from strand A to strand B --
          -- these transitions are a relatively rare case, so we take a shortcut and --
          -- only start the next singleton if its strand does not currently have any running jobs --
          -- if it does, the next stranded job that finishes will start this singleton if it can --
          UPDATE delayed_jobs SET next_in_strand=true WHERE id IN (
            SELECT id FROM delayed_jobs j2
              WHERE next_in_strand=false AND
                j2.singleton=OLD.singleton AND
                j2.locked_by IS NULL AND
                (j2.strand IS NULL OR NOT EXISTS (SELECT 1 FROM delayed_jobs j3 WHERE j3.strand=j2.strand AND j3.id<>j2.id))
              FOR UPDATE
            );
        END IF;
        RETURN OLD;
      END;
      $$ LANGUAGE plpgsql SET search_path TO #{::Switchman::Shard.current.name};
    SQL
    execute("CREATE TRIGGER delayed_jobs_after_delete_row_tr AFTER DELETE ON #{connection.quote_table_name(Delayed::Job.table_name)} FOR EACH ROW WHEN ((OLD.strand IS NOT NULL OR OLD.singleton IS NOT NULL) AND OLD.next_in_strand=true) EXECUTE PROCEDURE #{connection.quote_table_name("delayed_jobs_after_delete_row_tr_fn")}()")

    execute(<<~SQL) # rubocop:disable Rails/SquishedSQLHeredocs
      CREATE FUNCTION #{connection.quote_table_name("delayed_jobs_before_unlock_delete_conflicting_singletons_row_fn")} () RETURNS trigger AS $$
      BEGIN
        DELETE FROM delayed_jobs WHERE id<>OLD.id AND singleton=OLD.singleton AND locked_by IS NULL;
        RETURN NEW;
      END;
      $$ LANGUAGE plpgsql SET search_path TO #{::Switchman::Shard.current.name};
    SQL
    execute(<<~SQL) # rubocop:disable Rails/SquishedSQLHeredocs
      CREATE TRIGGER delayed_jobs_before_unlock_delete_conflicting_singletons_row_tr BEFORE UPDATE ON #{connection.quote_table_name(Delayed::Job.table_name)} FOR EACH ROW WHEN (
        OLD.singleton IS NOT NULL AND
        OLD.singleton=NEW.singleton AND
        OLD.locked_by IS NOT NULL AND
        NEW.locked_by IS NULL) EXECUTE PROCEDURE #{connection.quote_table_name("delayed_jobs_before_unlock_delete_conflicting_singletons_row_fn")}();
    SQL

    create_table :failed_jobs do |t|
      t.integer :priority, default: 0
      t.integer :attempts, default: 0
      t.text :handler
      t.text :last_error
      t.string :queue, limit: 255
      t.timestamp :run_at
      t.timestamp :locked_at
      t.timestamp :failed_at, index: true
      t.string :locked_by, limit: 255
      t.timestamps null: true, precision: nil
      t.string :tag, limit: 255, index: true
      t.integer :max_attempts
      t.string :strand, limit: 255, index: { where: "strand IS NOT NULL" }
      # This column exists in switchman-inst-jobs, although not in Canvas. For the purposes of this migration, mirror
      # the lack of a WHERE constraint to mirror switchman-inst-jobs to prevent any surprises later.
      t.bigint :shard_id, index: true
      t.bigint :original_job_id
      t.string :source, limit: 255
      t.timestamp :expires_at
      t.integer :strand_order_override, default: 0, null: false
      t.string :singleton, index: { where: "singleton IS NOT NULL" }
      t.bigint :requeued_job_id
    end
  end

  def set_replica_identities
    set_replica_identity :access_tokens
    set_replica_identity :accessibility_course_statistics
    set_replica_identity :accessibility_issues
    set_replica_identity :accessibility_resource_scans
    set_replica_identity :account_users
    set_replica_identity :accounts
    set_replica_identity :asset_user_accesses
    set_replica_identity :auditor_account_user_records
    set_replica_identity :block_editors
    set_replica_identity :comment_bank_items
    set_replica_identity :content_tags
    set_replica_identity :course_account_associations
    set_replica_identity :course_sections
    set_replica_identity :courses
    set_replica_identity :custom_grade_statuses
    set_replica_identity :developer_key_account_bindings
    set_replica_identity :developer_keys
    set_replica_identity :enrollment_dates_overrides
    set_replica_identity :enrollment_states
    set_replica_identity :enrollment_terms
    set_replica_identity :enrollments
    set_replica_identity :favorites
    set_replica_identity :folders
    set_replica_identity :group_categories
    set_replica_identity :group_memberships
    set_replica_identity :groups
    set_replica_identity :nav_menu_links
    set_replica_identity :oauth_client_configs
    set_replica_identity :pseudonyms
    set_replica_identity :role_overrides
    set_replica_identity :roles
    set_replica_identity :rubric_assessment_imports
    set_replica_identity :rubric_criteria
    set_replica_identity :rubric_imports
    set_replica_identity :scheduled_posts
    set_replica_identity :standard_grade_statuses
    set_replica_identity :user_account_associations
    set_replica_identity :users
    set_replica_identity :wiki_page_lookups
  end

  def load_initial_data
    create_dummy_data
    create_default_shard
    # all we want in the test env is the dummy root account and the default shard
    # everything else will get truncated anyway
    return if Rails.env.test?

    create_k12_theme
    create_minimalist_theme
    create_state_theme
    return unless Shard.current.default?

    ["Pseudonym Suspended After Failed Login", "Access Token Expiring Soon"].each do |name|
      Canvas::MessageHelper.create_notification(name:, delay_for: 0, category: "Registration", priority: true)
    end
  end

  def create_dummy_data
    # self-referential; so defer constraint checking until the end of the transaction
    defer_constraints("fk_rails_5de7ad5dec") do
      Account.create_with(name: "Dummy Root Account", workflow_state: "deleted", root_account_id: 0)
             .find_or_create_by!(id: 0)
    end
    return if Rails.env.test? # all we want in the test env is the dummy root account

    EnrollmentTerm.ensure_dummy_enrollment_term
    Course.ensure_dummy_course
  end

  def create_default_shard
    unless Switchman::Shard.default.is_a?(Switchman::Shard)
      Switchman::Shard.reset_column_information
      Switchman::Shard.create!(default: true)
      Switchman::Shard.default(reload: true)
    end
  end

  def create_k12_theme
    create_theme("K12 Theme", {
                   "ic-brand-primary" => "#E66135",
                   "ic-brand-button--primary-bgd" => "#4A90E2",
                   "ic-link-color" => "#4A90E2",
                   "ic-brand-global-nav-bgd" => "#4A90E2",
                   "ic-brand-global-nav-logo-bgd" => "#3B73B4"
                 })
  end

  def create_minimalist_theme
    create_theme("Minimalist Theme", {
                   "ic-brand-primary" => "#2773e2",
                   "ic-brand-button--secondary-bgd" => "#4d4d4d",
                   "ic-link-color" => "#1d6adb",
                   "ic-brand-global-nav-bgd" => "#f2f2f2",
                   "ic-brand-global-nav-ic-icon-svg-fill" => "#444444",
                   "ic-brand-global-nav-menu-item__text-color" => "#444444",
                   "ic-brand-global-nav-avatar-border" => "#444444",
                   "ic-brand-global-nav-logo-bgd" => "#4d4d4d",
                   "ic-brand-watermark-opacity" => "1",
                   "ic-brand-Login-body-bgd-color" => "#f2f2f2",
                   "ic-brand-Login-body-bgd-shadow-color" => "#f2f2f2",
                   "ic-brand-Login-Content-bgd-color" => "#ffffff",
                   "ic-brand-Login-Content-border-color" => "#efefef",
                   "ic-brand-Login-Content-label-text-color" => "#444444",
                   "ic-brand-Login-Content-password-text-color" => "#444444",
                   "ic-brand-Login-Content-button-bgd" => "#2773e2",
                   "ic-brand-Login-footer-link-color" => "#2773e2",
                   "ic-brand-Login-instructure-logo" => "#aaaaaa"
                 })
  end

  def create_state_theme
    create_theme("State U. Theme", {
                   "ic-brand-primary" => "#d12e2e",
                   "ic-link-color" => "#b52828",
                   "ic-brand-global-nav-bgd" => "#262626",
                   "ic-brand-global-nav-ic-icon-svg-fill" => "#d43c3c",
                   "ic-brand-global-nav-menu-item__text-color--active" => "#d12e2e",
                   "ic-brand-global-nav-menu-item__badge-bgd" => "#128812",
                   "ic-brand-global-nav-logo-bgd" => "#d12e2e",
                   "ic-brand-watermark-opacity" => "1",
                   "ic-brand-Login-body-bgd-color" => "#d12e2e",
                   "ic-brand-Login-body-bgd-shadow-color" => "#d12e2e",
                   "ic-brand-Login-Content-bgd-color" => "#262626",
                   "ic-brand-Login-Content-border-color" => "#262626",
                   "ic-brand-Login-Content-password-text-color" => "#dddddd",
                   "ic-brand-Login-Content-button-bgd" => "#d12e2e",
                   "ic-brand-Login-footer-link-color" => "#dddddd",
                   "ic-brand-Login-footer-link-color-hover" => "#cccccc",
                   "ic-brand-Login-instructure-logo" => "#cccccc"
                 })
  end

  def create_theme(name, variables)
    bc = BrandConfig.create!(name:, variables:, share: true)
    bc.save_all_files!
    SharedBrandConfig.create!(name: bc.name, brand_config_md5: bc.md5)
  end

  def create_initial_partitions
    [Auditors::ActiveRecord::AccountUserRecord,
     Auditors::ActiveRecord::AuthenticationRecord,
     Auditors::ActiveRecord::CourseRecord,
     Auditors::ActiveRecord::FeatureFlagRecord,
     Auditors::ActiveRecord::GradeChangeRecord,
     Auditors::ActiveRecord::PseudonymRecord].each do |klass|
      CanvasPartman::PartitionManager.create(klass).create_initial_partitions
    end
    CanvasPartman::PartitionManager.create(Message)
                                   .create_initial_partitions(Messages::Partitioner::PRECREATE_TABLES)
    Quizzes::QuizSubmissionEventPartitioner.process(in_migration: true)
    CanvasPartman::PartitionManager.create(SimplyVersioned::Version)
                                   .create_initial_partitions(SimplyVersioned::Partitioner::PRECREATE_TABLES)
  end
end
# rubocop:enable Migration/ChangeColumn, Migration/Execute, Migration/IdColumn
# rubocop:enable Migration/PrimaryKey, Migration/RootAccountId, Rails/CreateTableWithTimestamps
# rubocop:enable Migration/PolymorphicAssociations
# rubocop:enable Rails/ThreeStateBooleanColumn
