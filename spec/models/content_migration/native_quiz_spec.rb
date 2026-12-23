# frozen_string_literal: true

require_relative "course_copy_helper"

describe ContentMigration, "native classic quizzes" do
  include_context "course copy"

  it "keeps bank links, inline groups, scoring and feedback in a portable export" do
    bank = @copy_from.assessment_question_banks.create!(title: "Contest pool")
    @copy_from.assessment_question_banks.create!(title: "Empty pool")
    data = multiple_choice_question_data.except(:id, :assessment_question_id)
    bank.assessment_questions.create!(question_data: data)
    quiz = @copy_from.quizzes.create!(title: "Final", quiz_type: "assignment", scoring_policy: "keep_latest", allowed_attempts: 2)
    quiz.quiz_groups.create!(assessment_question_bank: bank, name: "Draw", pick_count: 1, question_points: 2.5)
    group = quiz.quiz_groups.create!(name: "Local", pick_count: 1, question_points: 4)
    group.quiz_questions.create!(quiz:, question_data: data.merge(neutral_comments_html: "<b>Explanation</b>"))
    quiz.publish!

    run_export_and_import

    restored = @copy_to.quizzes.find_by!(title: "Final")
    expect(restored.scoring_policy).to eq("keep_latest")
    expect(restored.allowed_attempts).to eq(2)
    draw, local = restored.quiz_groups.order(:position)
    expect(draw.assessment_question_bank).to eq(@copy_to.assessment_question_banks.find_by!(title: "Contest pool"))
    expect(draw.question_points).to eq(2.5)
    expect(draw.pick_count).to eq(1)
    expect(local.name).to eq("Local")
    expect(local.question_points).to eq(4)
    question = local.quiz_questions.sole.question_data
    expect(question[:neutral_comments_html]).to eq("<b>Explanation</b>")
    expect(question[:answers].pluck(:weight)).to eq([0, 0, 100, 0])
    expect(@copy_to.assessment_question_banks.find_by!(title: "Empty pool").assessment_questions).to be_empty
  end

  it "copies a calculated question without flattening formula or answer variables" do
    bank = @copy_from.assessment_question_banks.create!(title: "Formulas")
    bank.assessment_questions.create!(question_data: {
      question_type: "calculated_question", question_name: "Double", question_text: "Double [x]", points_possible: 3,
      answer_tolerance: "0.01", formula_decimal_places: 2, formulas: [{ formula: "2*x" }],
      variables: [{ name: "x", min: 1, max: 10, scale: 2 }],
      answers: [{ id: 42, answer: 5, weight: 100, variables: [{ name: "x", value: "2.50" }] }]
    })

    run_course_copy

    question = @copy_to.assessment_questions.sole.question_data
    expect(question[:formulas].sole[:formula]).to eq("2*x")
    expect(question[:answer_tolerance]).to eq("0.01")
    expect(question[:variables].sole[:scale]).to eq(2)
    expect(question[:answers].sole[:variables].sole[:value]).to eq("2.50")
    expect(question[:answers].sole[:answer]).to eq(5)
  end

  it "warns and skips historical Canvas quiz data rather than executing a QTI importer" do
    Rails.root.join("spec/fixtures/migration/canvas_quiz.imscc").open("rb") do |file|
      attachment = @copy_to.attachments.create!(filename: "historical.imscc", uploaded_data: file)
      run_import(attachment.id)
    end
    expect(@cm.migration_issues.pluck(:description)).to include(/Embedded QTI quizzes and question banks were skipped/)
    expect(@copy_to.quizzes).to be_empty
    expect(@copy_to.assessment_question_banks).to be_empty
  end

  it "rejects source record IDs, importer state, and arbitrary nested answer objects" do
    question = { migration_id: "g#{'b' * 32}", question_type: "essay_question", answers: [] }
    [{ assessment_question_id: 1 }, { prepped_for_import: true }, { answers: [{ text: { json_class: "Object" } }] }].each do |extra|
      payload = JSON.generate(questions: [question.merge(extra)])
      expect { CC::NativeQuiz.parse(payload) }.to raise_error(Canvas::Migration::Error, /Invalid native quiz/)
    end
  end
end
