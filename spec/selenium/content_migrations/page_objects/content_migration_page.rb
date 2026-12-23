# frozen_string_literal: true

#
# Copyright (C) 2020 - present Instructure, Inc.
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

class ContentMigrationPage
  class << self
    include SeleniumDependencies

    # CSS
    def migration_file_upload_input_id
      "#migrationFileUpload"
    end

    # Selectors
    def selective_import_dropdown
      ff("input[name=selective_import]")
    end

    def selective_imports(index)
      ff("[name=selective_import]")[index]
    end

    def progress_status_label
      f("div.progressStatus")
    end

    def migration_file_upload_input
      f("#migrationFileUpload")
    end

    def select_content_button
      f(".migrationProgressItem .selectContentBtn")
    end

    def all_assignments_checkbox
      f('input[name="copy[all_assignments]"]')
    end

    def select_content_submit_button
      f(".selectContentDialog input[type=submit]")
    end

    def content
      f("#content")
    end

    def course_search_input
      f("#courseSearchField")
    end

    def ui_auto_complete
      f(".ui-autocomplete")
    end

    def course_search_link
      f(".ui-autocomplete li a")
    end

    def course_search_results
      ff("div", course_search_link)
    end

    def course_search_results_visible
      ff("div", fj(".ui-autocomplete li a:visible"))
    end

    def source_link
      f(".migrationProgressItem .sourceLink a")
    end

    def include_completed_courses_checkbox
      f("#include_completed_courses")
    end

    def migration_progress_items
      ff(".migrationProgressItem")
    end

    def course_select_warning
      f("#courseSelectWarning")
    end

    def module
      f('li.top-level-treeitem[data-type="context_modules"] a.checkbox-caret')
    end

    def submodule
      f('li.top-level-treeitem[data-type="context_modules"] li.normal-treeitem')
    end
  end
end
