# frozen_string_literal: true

module CC
  # The file name is the quiz or bank's migration key. Never serialize model
  # attributes or accept importer state (database IDs, prepped_for_import, etc.).
  class NativeQuiz
    KEY = /\A[ig][0-9a-f]{32}\z/
    PATH = %r{\Anon_cc_assessments/([ig][0-9a-f]{32})\.json\z}
    VARIABLE = %w[name min max scale value].freeze
    ANSWER = %w[id text html comments comments_html weight blank_id match_id left left_html right
                numerical_answer_type exact margin approximate precision start end answer].freeze
    QUESTION = %w[question_type question_name question_text points_possible text_after_answers
                  correct_comments correct_comments_html incorrect_comments incorrect_comments_html
                  neutral_comments neutral_comments_html more_comments more_comments_html comments comments_html
                  matching_answer_incorrect_matches answer_tolerance formula_decimal_places].freeze
    CHILDREN = { "answers" => ANSWER, "matches" => %w[match_id text html],
                 "formulas" => %w[formula], "variables" => VARIABLE }.freeze
    GROUP = %w[question_type migration_id title pick_count question_points question_bank_migration_id].freeze
    QUESTION_KEYS = (CHILDREN.keys + %w[migration_id assessment_question_migration_id]).freeze
    HTML = %w[html question_text text_after_answers].freeze

    def self.parse(data, identifiers: Set.new, &validate_link)
      payload = JSON.parse(data, max_nesting: 12, create_additions: false)
      invalid! unless payload.is_a?(Hash) && payload["questions"].is_a?(Array)
      bank = payload.key?("bank_title")
      invalid! unless payload.size == (bank ? 2 : 1)
      if bank
        invalid! unless payload["bank_title"].is_a?(String)
        validate_link&.call(payload["bank_title"])
      end
      payload["questions"].each do |entry|
        invalid! unless entry.is_a?(Hash)
        if !bank && entry["question_type"] == "question_group"
          invalid! unless KEY.match?(entry["migration_id"].to_s) && identifiers.add?(entry["migration_id"])
          questions = entry["questions"]
          invalid! unless questions.is_a?(Array) && entry["question_points"].is_a?(Numeric)
          invalid! unless entry["pick_count"].is_a?(Integer) && entry["pick_count"].between?(0, 2_147_483_647)
          if entry.key?("question_bank_migration_id")
            invalid! unless KEY.match?(entry["question_bank_migration_id"].to_s) && questions.empty?
          end
          validate_fields(entry, GROUP, ["questions"], &validate_link)
          questions.each { |q| validate_question(q, identifiers, &validate_link) }
        else
          validate_question(entry, identifiers, &validate_link)
        end
      end
      payload
    rescue JSON::ParserError
      invalid!
    end

    def self.validate_question(question, identifiers, &validate_link)
      invalid! unless question.is_a?(Hash) && AssessmentQuestion::ALL_QUESTION_TYPES.include?(question["question_type"])
      invalid! unless KEY.match?(question["migration_id"].to_s) && identifiers.add?(question["migration_id"])
      invalid! unless question["answers"].is_a?(Array)
      if question.key?("assessment_question_migration_id")
        invalid! unless KEY.match?(question["assessment_question_migration_id"].to_s)
      end
      validate_fields(question, QUESTION, QUESTION_KEYS, &validate_link)
      CHILDREN.each do |name, fields|
        next unless question.key?(name)

        invalid! unless question[name].is_a?(Array)
        question[name].each do |child|
          invalid! unless child.is_a?(Hash)
          if name == "answers" && child.key?("variables")
            invalid! unless child["variables"].is_a?(Array)
            child["variables"].each { |var| validate_fields(var, VARIABLE, [], &validate_link) }
          end
          validate_fields(child, fields, name == "answers" ? ["variables"] : [], &validate_link)
        end
      end
    end

    def self.validate_fields(record, fields, nested, &validate_link)
      invalid! unless record.is_a?(Hash)
      record.each do |key, value|
        next if nested.include?(key)

        invalid! unless fields.include?(key) && (value.is_a?(String) || (value.is_a?(Numeric) && value.finite?))
        html = key.end_with?("_html") || HTML.include?(key)
        invalid! if (html || key == "question_name" || key == "title") && !value.is_a?(String)
        validate_link&.call(value, html) if value.is_a?(String)
      end
    end

    def self.invalid!
      raise Canvas::Migration::Error, I18n.t("Invalid native quiz or question bank data.")
    end

    def initialize(manifest, html_exporter)
      @manifest = manifest
      @html_exporter = html_exporter
    end

    def quiz(quiz)
      questions = quiz.root_entries.map do |entry|
        next question(entry) unless entry[:questions]

        group = { question_type: "question_group", migration_id: @manifest.create_key("quizzes/quiz_group_#{entry[:id]}"),
                  title: entry[:name].to_s, pick_count: entry[:pick_count].to_i, question_points: entry[:question_points].to_f,
                  questions: entry[:questions].map { |q| question(q) } }
        if (bank_id = entry[:assessment_question_bank_id])
          group[:question_bank_migration_id] = @manifest.create_key("assessment_question_bank_#{bank_id}")
        end
        group
      end
      { questions: }
    end

    def bank(bank)
      { bank_title: bank.title.to_s, questions: bank.assessment_questions.active.map { |aq| question(aq.data, bank: true) } }
    end

    private

    def question(source, bank: false)
      data = fields(source, QUESTION)
      data["migration_id"] = @manifest.create_key("#{bank ? "assessment" : "quiz"}_question_#{source[:id]}")
      if !bank && source[:assessment_question_id]
        data["assessment_question_migration_id"] = @manifest.create_key("assessment_question_#{source[:assessment_question_id]}")
      end
      data["answers"] = []
      CHILDREN.each do |name, allowed|
        next unless source[name]

        data[name] = source[name].map do |child|
          item = fields(child, allowed)
          if name == "answers" && child["variables"]
            item["variables"] = child["variables"].map { |var| fields(var, VARIABLE) }
          end
          item
        end
      end
      if data["question_type"] == "true_false_question"
        answers = data["answers"]
        if answers.map { |a| a["text"].to_s.downcase }.sort == %w[false true]
          answers.each { |a| a["text"] = a["text"].capitalize }
          answers.reverse! if answers.first["text"] == "False"
        else
          data["question_type"] = "multiple_choice_question"
        end
      end
      data
    end

    def fields(source, allowed)
      result = source.slice(*allowed).compact_blank
      result.each do |key, value|
        if key.end_with?("_html") || HTML.include?(key)
          result[key] = @html_exporter.html_content(value)
        end
      end
      result
    end
  end
end
