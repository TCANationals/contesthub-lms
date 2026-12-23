# frozen_string_literal: true

module CC::Importer::Canvas
  module QuizConverter
    include CC::Importer
    include QuizMetadataConverter

    def convert_quizzes
      quizzes = []
      questions = []
      empty_banks = []
      seen = Set.new
      skipped = resources_by_type("imsqti").map { |resource| resource[:migration_id] }.to_set
      resources_by_type("associatedcontent").each do |resource|
        resource[:files].each do |file|
          path = file[:href]
          if path.start_with?("#{ASSESSMENT_NON_CC_FOLDER}/") && path.end_with?(QTI_EXTENSION)
            skipped << resource[:migration_id]
            next
          end
          next unless (match = CC::NativeQuiz::PATH.match(path))

          id = match[1]
          CC::NativeQuiz.invalid! unless seen.add?(id)
          data = CC::NativeQuiz.parse(File.binread(@package_root.item_path(path)), identifiers: seen) do |value, html|
            value.replace(Sanitize.clean(value, CanvasSanitize::SANITIZE)) if html && !content_migration&.for_course_copy?
          end
          if data.key?("bank_title")
            CC::NativeQuiz.invalid! unless id == resource[:migration_id]
            empty_banks << { migration_id: id, title: data["bank_title"], count: 0 } if data["questions"].empty?
            data["questions"].each do |question|
              question["question_bank_migration_id"] = id
              question["question_bank_name"] = data["bank_title"]
              questions << question
            end
          else
            meta = "#{id}/#{ASSESSMENT_META}"
            CC::NativeQuiz.invalid! unless skipped.delete?(id) && resource[:files].any? { |f| f[:href] == meta }
            doc = open_file_xml(@package_root.item_path(meta))
            quizzes << get_quiz_meta(doc, { migration_id: id, questions: data["questions"] })
          end
        end
      end
      if skipped.any?
        warn_unsupported_quizzes
        @course[:modules].each do |mod|
          mod[:items].reject! { |item| skipped.include?(item[:linked_resource_id]) }
        end
      end
      @course[:assessment_questions] = { assessment_questions: questions, empty_banks: empty_banks }
      @course[:assessments] = { assessments: quizzes }
    end
  end
end
