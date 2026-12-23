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

module Canvas::Plugins::DefaultPlugins
  def self.apply_all
    Canvas::Plugin.register("mathman", nil, {
                              name: -> { t :name, "MathMan" },
                              description: -> { t :description, "A simple microservice that converts LaTeX formulae to MathML and SVG" },
                              author: "Instructure",
                              author_website: "http://www.instructure.com",
                              version: "1.0.0",
                              settings_partial: "plugins/mathman_settings",
                              settings: {
                                use_for_svg: false,
                                use_for_mml: false
                              }
                            })

    Canvas::Plugin.register "canvas_cartridge_importer", :export_system, {
      name: -> { I18n.t "canvas_cartridge_name", "Canvas Cartridge Importer" },
      display_name: -> { I18n.t "canvas_cartridge_display", "Canvas Common Cartridge" },
      author: "Instructure",
      author_website: "http://www.instructure.com",
      description: -> { I18n.t :canvas_cartridge_description, "This enables converting a canvas export to the intermediary json format to be imported" },
      version: "1.0.0",
      select_text: -> { I18n.t :canvas_cartridge_file_description, "Canvas Course Export Package" },
      sort_order: 1,
      settings: {
        worker: "CCWorker",
        migration_partial: "canvas_config",
        requires_file_upload: true,
        provides: { canvas_cartridge: CC::Importer::Canvas::Converter },
        valid_contexts: %w[Account Course]
      },
    }
    Canvas::Plugin.register "course_copy_importer", :export_system, {
      name: -> { I18n.t :course_copy_name, "Copy Canvas Course" },
      display_name: -> { I18n.t :course_copy_display, "Course Copy" },
      author: "Instructure",
      author_website: "http://www.instructure.com",
      description: -> { I18n.t :course_copy_description, "Migration plugin for copying canvas courses" },
      version: "1.0.0",
      select_text: -> { I18n.t :course_copy_file_description, "Copy a Canvas Course" },
      sort_order: 0,
      settings: {
        worker: "CourseCopyWorker",
        requires_file_upload: false,
        skip_conversion_step: true,
        required_options_validator: Canvas::Migration::Validators::CourseCopyValidator,
        required_settings: [:source_course_id],
        valid_contexts: %w[Course]
      },
    }
    Canvas::Plugin.register "zip_file_importer", :export_system, {
      name: -> { I18n.t :zip_file_name, ".zip file" },
      display_name: -> { I18n.t :zip_file_display, "File Import" },
      author: "Instructure",
      author_website: "http://www.instructure.com",
      description: -> { I18n.t :zip_file_description, "Migration plugin for unpacking .zip archives into course, group, or user files" },
      version: "1.0.0",
      select_text: -> { I18n.t :zip_file_file_description, "Unzip .zip file into folder" },
      sort_order: 2,
      settings: {
        worker: "ZipFileWorker",
        requires_file_upload: true,
        no_selective_import: true,
        required_options_validator: Canvas::Migration::Validators::ZipImporterValidator,
        required_settings: [:source_folder_id],
        valid_contexts: %w[Course Group User]
      },
    }
    Canvas::Plugin.register "common_cartridge_importer", :export_system, {
      name: -> { I18n.t :common_cartridge_name, "Common Cartridge Importer" },
      display_name: -> { I18n.t :common_cartridge_display, "Common Cartridge" },
      author: "Instructure",
      author_website: "http://www.instructure.com",
      description: -> { I18n.t :common_cartridge_description, "This enables converting a Common Cartridge packages in the intermediary json format to be imported" },
      version: "1.0.0",
      select_text: -> { I18n.t :common_cartridge_file_description, "Common Cartridge 1.x Package" },
      settings: {
        worker: "CCWorker",
        migration_partial: "cc_config",
        requires_file_upload: true,
        provides: { common_cartridge: CC::Importer::Standard::Converter,
                    common_cartridge_1_0: CC::Importer::Standard::Converter,
                    common_cartridge_1_1: CC::Importer::Standard::Converter,
                    common_cartridge_1_2: CC::Importer::Standard::Converter,
                    common_cartridge_1_3: CC::Importer::Standard::Converter },
        valid_contexts: %w[Account Course]
      },
    }
    Canvas::Plugin.register("sessions", nil, {
                              name: -> { t :name, "Sessions" },
                              description: -> { t :description, "Manage session timeouts" },
                              website: "http://www.instructure.com",
                              author: "Instructure",
                              author_website: "http://www.instructure.com",
                              version: "1.0.0",
                              settings_partial: "plugins/sessions_timeout",
                              validator: "SessionsValidator",
                              settings: { session_timeout: CanvasRails::Application.config.session_options[:expire_after].to_f / 60 }
                            })

    Canvas::Plugin.register("assignment_freezer", nil, {
                              name: -> { t :name, "Assignment Property Freezer" },
                              description: -> { t :description, "Freeze Assignment Properties on Copy" },
                              website: "http://www.instructure.com",
                              author: "Instructure",
                              author_website: "http://www.instructure.com",
                              version: "1.0.0",
                              settings_partial: "plugins/assignment_freezer_settings",
                              settings: nil
                            })

    Canvas::Plugin.register("pandapub", nil, {
                              name: -> { t :name, "PandaPub" },
                              description: -> { t :description, "Pub/Sub service" },
                              author: "Instructure",
                              author_website: "http://www.instructure.com",
                              version: "1.0.0",
                              settings: {
                                base_url: nil,
                                application_id: nil,
                                key_id: nil,
                                key_secret: nil
                              },
                              settings_partial: "plugins/panda_pub_settings",
                              validator: "PandaPubValidator"
                            })
    Canvas::Plugins::TicketingSystem.register!
    Canvas::Plugin.register("inst_fs", nil, {
                              name: -> { t :name, "Inst-FS" },
                              description: -> { t :description, "File service that proxies for S3." },
                              author: "Instructure",
                              author_website: "http://www.instructure.com",
                              version: "0.0.1",
                              settings: {
                                migration_rate: 0,
                                service_worker: false,
                              },
                              settings_partial: "plugins/inst_fs_settings",
                              validator: "InstFsValidator"
                            })
    Canvas::Plugin.register("asset_user_access_logs", nil, {
                              name: -> { t :name, "AUA Logger" },
                              description: -> { t :description, "Minimize AUA write pressure" },
                              author: "Instructure",
                              author_website: "http://www.instructure.com",
                              version: "1.0.0",
                              settings: {
                                max_log_ids: [0, 0, 0, 0, 0, 0, 0], # one for each day of week (table "partition")
                                write_path: "update" # member of { update, log }
                              }
                            })

    Canvas::Plugin.register("graphql_tuning", nil, {
                              name: -> { t :name, "GraphQL Tuning" },
                              description: -> { t :description, "GraphQL performance tuning" },
                              author: "Instructure",
                              author_website: "http://www.instructure.com",
                              version: "1.0.0",
                              settings_partial: "plugins/graphql_tuning_settings",
                              settings: {
                                max_depth: 15,
                                max_complexity: 375_000,
                                default_page_size: 20,
                                default_max_page_size: 100,
                                validate_max_errors: 100,
                                max_query_string_tokens: 5_000,
                                max_query_aliases: 20,
                                max_query_directives: 5,
                              }
                            })
  end
end
