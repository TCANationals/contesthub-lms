# frozen_string_literal: true

module Importers
  # Uploaded cartridges are additive, unlike an internal copy.
  # Check the converted, selected resources before even creating a root folder.
  class ArchivePreflight
    def initialize(course, data, migration)
      @course = course
      @data = data
      @migration = migration
      @conflicts = Set.new
    end

    def check!
      AssessmentQuestionImporter.preprocess_migration_data(@data)
      AssignmentGroupImporter.add_groups_for_imported_assignments(@data, @migration)
      quizzes = selected(@data.dig(:assessments, :assessments), :quizzes)
      pages = selected(@data[:wikis], :wiki_pages, :wikis)
      assignments = selected(@data[:assignments], :assignments)
      assignments.concat(quizzes.filter_map { |quiz| quiz[:assignment] })
      if @data.dig(:course, :conditional_release) || pages.any? { |page| page[:assignment_identifier].present? } ||
         assignments.any? { |item| item[:submission_types] == "wiki_page" } ||
         path_overrides?(assignments) || path_overrides?(quizzes)
        raise Canvas::Migration::Error, I18n.t("Nothing imported. Mastery Paths are not supported.")
      end
      check_records(@course.assignments, assignments)
      groups = existing_assignment_groups
      check_records(groups, selected(@data[:assignment_groups], :assignment_groups), :name)
      target = @migration.migration_settings[:insert_into_module_id].presence
      unless target && @course.context_modules.exists?(id: target)
        modules = []
        collect_modules(@data[:modules], modules)
        check_records(@course.context_modules, modules, :name)
      end
      check_records(@course.groups, selected(@data[:groups], :groups), :name)
      check_records(Rubric.where(context: @course), selected(@data[:rubrics], :rubrics))
      check_records(GradingStandard.where(context: @course), selected(@data[:grading_standards], :grading_standards))
      check_records(@course.quizzes, quizzes)
      check_records(@course.wiki_pages, pages)
      check_pages(pages)
      check_questions
      check_files
      check_syllabus

      if @conflicts.any?
        raise Canvas::Migration::Error, I18n.t("Nothing imported. Existing course content conflicts with the archive: %{items}", items: @conflicts.to_a.join("; "))
      end

      preserve_course_settings?(groups)
    end

    private

    # Opening Assignments can seed a blank course before the first import.
    # The group importer reuses a matching, unclaimed group by name.
    def existing_assignment_groups
      groups = @course.assignment_groups
      group, other = groups.limit(2).to_a
      return groups if other || !group || !group.available? || group.position != 1 ||
                       group.migration_id || group.sis_source_id || group.cloned_item_id || group.integration_data.present? ||
                       group.group_weight.to_f.nonzero? || group.rules.present? || group.assignment_weighting_scheme.present?

      default = %i[en es].any? { |locale| group.name == I18n.t("assignment_group.default_name", locale:, default: "Assignments") }
      default && !group.assignments.exists? ? groups.none : groups
    end

    def path_overrides?(items)
      items.any? { |item| item[:assignment_overrides]&.any? { |override| override[:set_type] == "Noop" } }
    end

    def selected(records, *types)
      Array(records).select do |record|
        types.any? { |type| @migration.import_object?(type.to_s, record[:migration_id] || record[:assessment_id]) }
      end
    end

    # Selected parents flatten their submodules into headings. A selected child of
    # an unselected parent, however, is imported as a standalone module.
    def collect_modules(items, modules)
      items&.each do |item|
        if @migration.import_module?(item[:migration_id])
          modules << item
        else
          collect_modules(item[:items]&.select { |child| child[:type] == "submodule" }, modules)
        end
      end
    end

    # Compare both identity (including renamed or deleted imports) and visible names.
    # A source database id is never a portable identity.
    def check_records(scope, records, column = :title)
      return if records.empty?

      ids = records.filter_map { |record| record[:migration_id] }
      if scope.klass == Assignment
        ids.concat(records.filter_map { |record| record[:assignment_id] })
      end
      names = records.filter_map do |record|
        record[:title] || (record[:description] if scope.klass == ContextModule)
      end
      matches = scope.where(migration_id: ids).or(scope.where(column => names))
      matches.reorder(nil).pluck(column).each { |name| conflict(scope.klass, name) }
      records.each { |record| record.delete(:id) }
    end

    def check_pages(pages)
      urls = pages.filter_map { |page| (page[:url_name].presence || page[:title].presence)&.to_url }
      @course.wiki_pages.where(url: urls).pluck(:url).each { |url| conflict(WikiPage, url) }
    end

    def check_questions
      banks = selected(@data[:assessment_question_banks], :assessment_question_banks)
      check_records(@course.assessment_question_banks, banks)
      questions = @data.dig(:assessment_questions, :assessment_questions) || []
      ids = questions.filter_map do |question|
        question.delete(:assessment_question_id)
        bank_id = question[:question_bank_migration_id]
        if !bank_id || @migration.import_object?("assessment_question_banks", bank_id)
          question[:migration_id]
        end
      end
      @course.assessment_questions.where(assessment_questions: { migration_id: ids }).pluck(:name).each do |name|
        conflict(AssessmentQuestion, name)
      end
    end

    def check_files
      files = selected(@data[:file_map]&.values, :attachments, :files)
      paths = Set.new
      root = Folder.root_folder_name_for_context(@course)
      ids = Set.new
      files.each do |file|
        file.delete(:id)
        next if file[:is_folder]

        path = file.fetch(:path_name).delete_prefix("/")
        paths << "#{root}/#{path}"
        paths << path if path.start_with?("#{root}/")
        paths << File.join(File.dirname("#{root}/#{path}"), file[:display_name]) if file[:display_name].present?
        ids << file[:migration_id]
      end
      if paths.any?
        folders = paths.map { |path| File.dirname(path) }.uniq
        scope = @course.attachments.left_joins(:folder)
        scope.where(migration_id: ids.to_a).or(scope.where(folders: { full_name: folders }))
             .pluck(:migration_id, :filename, :display_name, "folders.full_name").each do |id, filename, display_name, folder|
          path = "#{folder}/#{display_name}"
          conflict(Attachment, path) if ids.include?(id) || paths.include?(path) || paths.include?("#{folder}/#{filename}")
        end
      end
      restricted = Array(@data[:locked_folders]) | Array(@data[:hidden_folders])
      @course.active_folders.where(full_name: restricted.map { |path| "#{root}/#{path}" }).pluck(:full_name).each do |path|
        conflict(Folder, path)
      end
    end

    def check_syllabus
      options = @migration.copy_options
      return if options && !options[:everything] && !options[:syllabus_body] && !options[:all_syllabus_body]

      body = @data.dig(:course, :syllabus_body)
      @conflicts << I18n.t("Syllabus") if body.present? && @course.syllabus_body.present? && body != @course.syllabus_body
    end

    def conflict(model, name)
      @conflicts << "#{model.model_name.human}: #{name}"
    end

    # Course-wide settings have no additive representation. Only a fresh destination
    # adopts them; a merge must not change grading or visibility for existing work.
    def preserve_course_settings?(groups)
      associations = %i[assignments wiki_pages context_modules attachments rubrics quizzes
                        assessment_question_banks grading_standards groups]
      existing = @course.syllabus_body.present? || @course.default_view != @course.default_home_page ||
                 @course.tab_configuration.present? || @course.course_grading_standard_enabled? ||
                 @course.apply_group_weights? || @course.post_manually? || @course.late_policy.present? ||
                 groups.exists? || associations.any? { |association| @course.public_send(association).exists? }
      if existing && (@data[:course].present? || @data[:late_policy].present?)
        @migration.add_warning(I18n.t("Kept the existing course settings and grading policies while adding archive content."))
      end
      existing
    end
  end
end
