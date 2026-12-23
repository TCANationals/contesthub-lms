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

require_relative "cc_spec_helper"

require "nokogiri"

describe "Common Cartridge exporting" do
  let(:ccc_schema) do
    get_ccc_schema
  end

  it "collects errors and finish running" do
    course = course_model
    user = user_model
    message = "fail"
    allow(course).to receive(:wiki_pages).and_raise(message)
    content_export = ContentExport.new
    content_export.context = course
    content_export.user = user
    content_export.save!

    expect do
      content_export.export(synchronous: true)
    end.to change(ErrorReport, :count).by 1

    expect(content_export.error_messages.length).to eq 1
    error = content_export.error_messages.first
    expect(error.first).to eq "Failed to export wiki pages"
    expect(error.last).to match(/ErrorReport id: \d*/)
    expect(ErrorReport.last.message).to eq message
  end

  context "creating .zip exports" do
    include WebMock::API

    before :once do
      course_with_teacher(active_all: true)
      @ce = @course.content_exports.build
      @ce.export_type = ContentExport::COURSE_COPY
      @ce.user = @user
    end

    after do
      if @file_handle && File.exist?(@file_handle.path)
        FileUtils.rm_rf(@file_handle.path)
      end
    end

    def run_export(opts = {})
      @ce.export(opts, synchronous: true)
      expect(@ce.error_messages).to eq []
      @file_handle = @ce.attachment.open
      @zip_file = Zip::File.open(@file_handle.path)
      @manifest_body = @zip_file.read("imsmanifest.xml")
      @manifest_doc = Nokogiri::XML.parse(@manifest_body)
    end

    def run_export_without_file_parse(opts = {})
      @ce.export(opts, synchronous: true)
      expect(@ce.error_messages).to eq []
    end

    def mig_id(obj)
      CC::CCHelper.create_key(obj, global: true)
    end

    def check_resource_node(obj, type, selected: true)
      res = @manifest_doc.at_css("resource[identifier=#{mig_id(obj)}][type=\"#{type}\"]")
      if selected
        expect(res).not_to be_nil
      else
        expect(res).to be_nil
      end
    end

    it "selectively exports all object types" do
      # create 2 of everything
      @q1 = @course.quizzes.create!(title: "quiz1")
      @q2 = @course.quizzes.create!(title: "quiz2")
      @ag = @course.assignment_groups.create!(name: "group1")
      @ag2 = @course.assignment_groups.create!(name: "group2")
      @asmnt = @course.assignments.create!(title: "Assignment 1", points_possible: 10, assignment_group: @ag)
      @asmnt2 = @course.assignments.create!(title: "Assignment 2", points_possible: 10, assignment_group: @ag)
      @rubric = @course.rubrics.new
      @rubric.title = "Rubric"
      @rubric.data = [{ ratings: [{ criterion_id: "309_6312", points: 5, description: "Full Marks", id: "blank", long_description: "" }], points: 5, description: "Description of criterion", id: "309_6312", long_description: "" }, { ratings: [{ criterion_id: "309_343", points: 5, description: "Exceeds Expectations", id: "309_6516", long_description: "" }], points: 5, description: "Presentation", id: "309_343", long_description: "<p>Delivery</p>" }]
      @rubric.save!
      @rubric.associate_with(@course, @course)
      @rubric2 = @course.rubrics.new
      @rubric2.title = "Rubric"
      @rubric2.data = [{ ratings: [{ criterion_id: "309_6312", points: 5, description: "Full Marks", id: "blank", long_description: "" }], points: 5, description: "Description of criterion", id: "309_6312", long_description: "" }, { ratings: [{ criterion_id: "309_343", points: 5, description: "Exceeds Expectations", id: "309_6516", long_description: "" }], points: 5, description: "Presentation", id: "309_343", long_description: "<p>Delivery</p>" }]
      @rubric2.save!
      @rubric2.associate_with(@course, @course)
      @cm = @course.context_modules.create!(name: "some module")
      @cm2 = @course.context_modules.create!(name: "another module")
      @att = Attachment.create!(filename: "first.txt", uploaded_data: StringIO.new("ohai"), folder: Folder.unfiled_folder(@course), context: @course)
      @att2 = Attachment.create!(filename: "second.txt", uploaded_data: StringIO.new("ohai"), folder: Folder.unfiled_folder(@course), context: @course)
      @wiki = @course.wiki_pages.create!(title: "wiki", body: "ohai")
      @wiki2 = @course.wiki_pages.create!(title: "wiki2", body: "ohais")
      @bank = @course.assessment_question_banks.create!(title: "bank")
      @bank2 = @course.assessment_question_banks.create!(title: "bank2")

      # only select one of each type
      @ce.selected_content = {
        quizzes: { mig_id(@q1) => "1" },
        assignment_groups: { mig_id(@ag) => "1" },
        assignments: { mig_id(@asmnt) => "1", mig_id(@asmnt2) => "0" },
        rubrics: { mig_id(@rubric) => "1", mig_id(@rubric2) => "0" },
        context_modules: { mig_id(@cm) => "1", mig_id(@cm2) => "0" },
        attachments: { mig_id(@att) => "1", mig_id(@att2) => "0" },
        wiki_pages: { mig_id(@wiki) => "1", mig_id(@wiki2) => "0" },
        assessment_question_banks: { mig_id(@bank) => "1", mig_id(@bank2) => "0" }
      }
      @ce.save!

      run_export

      # make sure only the selected one is exported by looking at export data
      check_resource_node(@q1, CC::CCHelper::ASSESSMENT_TYPE)
      check_resource_node(@q2, CC::CCHelper::ASSESSMENT_TYPE, selected: false)
      check_resource_node(@asmnt, CC::CCHelper::LOR)
      check_resource_node(@asmnt2, CC::CCHelper::LOR, selected: false)
      check_resource_node(@att, CC::CCHelper::WEBCONTENT, selected: false)
      check_resource_node(@att2, CC::CCHelper::WEBCONTENT, selected: false)
      check_resource_node(@wiki, CC::CCHelper::WEBCONTENT)
      check_resource_node(@wiki2, CC::CCHelper::WEBCONTENT, selected: false)
      check_resource_node(@bank, CC::CCHelper::LOR)
      check_resource_node(@bank2, CC::CCHelper::LOR, selected: false)

      expect(@zip_file.find_entry("course_settings/learning_outcomes.xml")).to be_nil
      expect(@manifest_body).not_to include("learning_outcomes.xml")

      doc = Nokogiri::XML.parse(@zip_file.read("course_settings/assignment_groups.xml"))
      expect(doc.at_css("assignmentGroup[identifier=#{mig_id(@ag)}]")).not_to be_nil
      expect(doc.at_css("assignmentGroup[identifier=#{mig_id(@ag2)}]")).to be_nil
      expect(ccc_schema.validate(doc)).to be_empty

      doc = Nokogiri::XML.parse(@zip_file.read("course_settings/rubrics.xml"))
      expect(doc.at_css("rubric[identifier=#{mig_id(@rubric)}]")).not_to be_nil
      expect(doc.css("learning_outcome_identifierref, learning_outcome_external_identifier, mastery_points")).to be_empty
      expect(doc.at_css("rubric[identifier=#{mig_id(@rubric2)}]")).to be_nil
      expect(ccc_schema.validate(doc)).to be_empty

      expect(@manifest_doc.at_css("item[identifier=LearningModules] item[identifier=#{mig_id(@cm)}]")).not_to be_nil
      expect(@manifest_doc.at_css("item[identifier=LearningModules] item[identifier=#{mig_id(@cm2)}]")).to be_nil
      doc = Nokogiri::XML.parse(@zip_file.read("course_settings/module_meta.xml"))
      expect(doc.at_css("module[identifier=#{mig_id(@cm)}]")).not_to be_nil
      expect(doc.at_css("module[identifier=#{mig_id(@cm2)}]")).to be_nil
      expect(ccc_schema.validate(doc)).to be_empty
    end
    it "uses instfs to host export files if it is enabled" do
      uuid = "1234-abcd"
      allow(InstFS).to receive_messages(enabled?: true, direct_upload: uuid)
      @ce.export(synchronous: true)
      expect(@ce.attachments.first.instfs_uuid).to eq(uuid)
    end

    it "creates a quizzes-only export" do
      att = attachment_model(uploaded_data: fixture_file_upload("test_image.jpg"))
      @q1 = @course.quizzes.create!(title: "quiz1", description: %(<p><img src="/courses/#{@course.id}/files/#{att.id}/preview" width="150" height="150" /></p>"), updating_user: @user)
      @q2 = @course.quizzes.create!(title: "quiz2", updating_user: @user)

      @ce.export_type = ContentExport::QTI
      @ce.selected_content = {
        all_quizzes: "1",
      }
      @ce.save!

      run_export

      check_resource_node(@q1, CC::CCHelper::QTI_ASSESSMENT_TYPE)
      check_resource_node(@q2, CC::CCHelper::QTI_ASSESSMENT_TYPE)

      alt_mig_id1 = CC::CCHelper.create_key(@q1, "canvas_", global: true)
      att_mig_id = CC::CCHelper.create_key(att, global: true)

      expect(@manifest_doc.at_css("resource[identifier=#{alt_mig_id1}][type=\"#{CC::CCHelper::LOR}\"]")).not_to be_nil
      expect(@manifest_doc.at_css("resource[identifier=#{att_mig_id}][type=\"#{CC::CCHelper::WEBCONTENT}\"]")).not_to be_nil
      doc = Nokogiri::XML.parse(@zip_file.read("#{CC::CCHelper.create_key(@q1, global: true)}/assessment_meta.xml"))
      expect(@zip_file.read("web_resources/test_image.jpg")).not_to be_nil
      expect(doc.at_css("description").text).to include("$IMS-CC-FILEBASE$/test_image.jpg")

      alt_mig_id2 = CC::CCHelper.create_key(@q2, "canvas_", global: true)
      expect(@manifest_doc.at_css("resource[identifier=#{alt_mig_id2}][type=\"#{CC::CCHelper::LOR}\"]")).not_to be_nil
    end

    it "selectively creates a quizzes-only export" do
      @q1 = @course.quizzes.create!(title: "quiz1")
      @q2 = @course.quizzes.create!(title: "quiz2")

      @ce.export_type = ContentExport::QTI
      @ce.selected_content = {
        quizzes: { mig_id(@q1) => "1" },
      }
      @ce.save!

      run_export

      check_resource_node(@q1, CC::CCHelper::QTI_ASSESSMENT_TYPE)
      check_resource_node(@q2, CC::CCHelper::QTI_ASSESSMENT_TYPE, selected: false)
    end

    it "exports quizzes with groups that point to external banks" do
      orig_course = @course
      course_with_teacher(user: @user)
      different_course = @course
      q1 = orig_course.quizzes.create!(title: "quiz1")
      bank = different_course.assessment_question_banks.create!(title: "bank")
      bank2 = orig_course.account.assessment_question_banks.create!(title: "bank2")
      group = q1.quiz_groups.create!(name: "group", pick_count: 3, question_points: 5.0)
      group.assessment_question_bank = bank
      group.save
      group2 = q1.quiz_groups.create!(name: "group2", pick_count: 5, question_points: 2.0)
      group2.assessment_question_bank = bank2
      group2.save

      @ce.export_type = ContentExport::QTI
      @ce.selected_content = {
        all_quizzes: "1",
        all_assessment_question_banks: "1",
      }
      @ce.save!

      run_export

      doc = Nokogiri::XML.parse(@zip_file.read("#{mig_id(q1)}/#{mig_id(q1)}.xml"))
      selections = doc.css("selection")
      expect(selections[0].at_css("sourcebank_ref").text.to_i).to eq bank.id
      expect(selections[0].at_css("selection_extension sourcebank_context").text).to eq bank.context.asset_string
      expect(selections[1].at_css("sourcebank_ref").text.to_i).to eq bank2.id
      expect(selections[1].at_css("selection_extension sourcebank_context").text).to eq bank2.context.asset_string
    end

    it "includes files referenced in question bank questions" do
      attachment_model(uploaded_data: stub_png_data)
      assessment_question_bank_model
      question_data = {
        "name" => "test question",
        "points_possible" => 10,
        "answers" => [{ "id" => 1 }, { "id" => 2 }],
      }
      question = @bank.assessment_questions.create!(question_data:, updating_user: @user)
      question.question_data = question_data.merge("question_text" => %(<p><img src="/courses/#{@course.id}/files/#{@attachment.id}/download"></p>))
      question.save!
      att = question.attachments.take
      quiz_model(course: @course, updating_user: @user)
      @quiz.add_assessment_questions([question])

      @ce.export_type = ContentExport::QTI
      @ce.selected_content = {
        all_quizzes: "1",
      }
      @ce.save!

      run_export

      check_resource_node(@quiz, CC::CCHelper::QTI_ASSESSMENT_TYPE)

      doc = Nokogiri::XML.parse(@zip_file.read("#{mig_id(@quiz)}/#{mig_id(@quiz)}.xml"))
      expect(doc.at_css("presentation material mattext").text).to match %r{assessment_questions/test%20my%20file\?%20hai!&amp;.png}
      check_resource_node(att, CC::CCHelper::WEBCONTENT)

      path = @manifest_doc.at_css("resource[identifier=#{mig_id(att)}]")["href"]
      expect(path).to eq "assessment_questions#{att.full_display_path}"
      expect(@zip_file.find_entry(path)).not_to be_nil
    end

    it "includes any files referenced in html for QTI export" do
      att = Attachment.create!(filename: "first.png", uploaded_data: StringIO.new("ohai"), folder: Folder.unfiled_folder(@course), context: @course)
      att2 = Attachment.create!(filename: "second.jpg", uploaded_data: StringIO.new("ohais"), folder: Folder.unfiled_folder(@course), context: @course)
      user_att = Attachment.create!(filename: "user.png", uploaded_data: StringIO.new("user"), folder: Folder.root_folders(@user).first, context: @user)
      q1 = @course.quizzes.create(title: "quiz1", updating_user: @user)

      qq = q1.quiz_questions.create!
      question_text = <<~HTML.strip
        <p><img src="/courses/#{@course.id}/files/#{att.id}/preview"></p>
        <p><img src="/users/#{@user.id}/files/#{user_att.id}/preview"></p>
      HTML
      data = {
        correct_comments: "",
        question_type: "multiple_choice_question",
        question_bank_name: "Quiz",
        assessment_question_id: "9270",
        migration_id: "QUE_1014",
        incorrect_comments: "",
        question_name: "test fun",
        name: "test fun",
        points_possible: 1,
        question_text:,
        answers: [
          { migration_id: "QUE_1016_A1", text: "True", weight: 100, id: 8080 },
          { migration_id: "QUE_1017_A2", text: "False", weight: 0, id: 2279 }
        ]
      }.with_indifferent_access
      qq["question_data"] = data
      qq.updating_user = @user
      qq.save!

      @ce.export_type = ContentExport::QTI
      @ce.selected_content = {
        all_quizzes: "1",
      }
      @ce.save!

      run_export

      check_resource_node(q1, CC::CCHelper::QTI_ASSESSMENT_TYPE)

      doc = Nokogiri::XML.parse(@zip_file.read("#{mig_id(q1)}/#{mig_id(q1)}.xml"))
      exported_text = <<~HTML.strip
        <div><p><img src="$IMS-CC-FILEBASE$/unfiled/first.png" loading="lazy"></p>
        <p><img src="$IMS-CC-FILEBASE$/Uploaded%20Media/user.png" loading="lazy"></p></div>
      HTML
      expect(doc.at_css("presentation material mattext").text).to eq exported_text

      check_resource_node(att, CC::CCHelper::WEBCONTENT)
      check_resource_node(att2, CC::CCHelper::WEBCONTENT, selected: false)
      check_resource_node(user_att, CC::CCHelper::WEBCONTENT)

      path = @manifest_doc.at_css("resource[identifier=#{mig_id(att)}]")["href"]
      expect(@zip_file.find_entry(path)).not_to be_nil
      user_path = @manifest_doc.at_css("resource[identifier=#{mig_id(user_att)}]")["href"]
      expect(@zip_file.find_entry(user_path)).not_to be_nil
    end

    it "includes any files referenced in html for course export" do
      att1 = Attachment.create!(filename: "first.png", uploaded_data: StringIO.new("ohai"), folder: Folder.unfiled_folder(@course), context: @course)
      quiz = @course.quizzes.create(title: "quiz1", updating_user: @user)

      qq = quiz.quiz_questions.create!
      data = { correct_comments: "",
               question_type: "multiple_choice_question",
               question_bank_name: "Quiz",
               assessment_question_id: "9270",
               migration_id: "QUE_1014",
               incorrect_comments: "",
               question_name: "test fun",
               name: "test fun",
               points_possible: 1,
               question_text: %(Image yo: <img src="/courses/#{@course.id}/files/#{att1.id}/preview">),
               answers: [{ migration_id: "QUE_1016_A1", text: "True", weight: 100, id: 8080 },
                         { migration_id: "QUE_1017_A2", text: "False", weight: 0, id: 2279 }] }.with_indifferent_access
      qq["question_data"] = data
      qq.updating_user = @user
      qq.save!

      attachment_model(uploaded_data: stub_png_data)
      assessment_question_bank_model
      question_data = {
        name: "test question",
        points_possible: 10,
        question_type: "true_false_question",
        answers: [{ "migration_id" => "QUE_1018_A1", "text" => "True" }, { "migration_id" => "QUE_1019_A2", "text" => "False" }],
        question_text: %(<img src="/courses/#{@course.id}/files/#{@attachment.id}/download">)
      }
      question = @bank.assessment_questions.create!(question_data:, updating_user: @user)
      question.question_data = question_data
      question.save!
      quiz.add_assessment_questions([question])
      att2 = question.attachments.take

      @ce.export_type = ContentExport::COMMON_CARTRIDGE
      @ce.selected_content = {
        all_quizzes: "1",
      }
      @ce.save!

      run_export

      check_resource_node(quiz, CC::CCHelper::ASSESSMENT_TYPE)

      doc = Nokogiri::XML.parse(@zip_file.read("#{mig_id(quiz)}/assessment_qti.xml"))
      expect(doc.at_css("presentation material mattext").text).to eq %(<div>Image yo: <img src="$IMS-CC-FILEBASE$/unfiled/first.png" loading="lazy"></div>)
      expect(doc.at_css("section").children[3].at_css("presentation material mattext").text).to eq %(<div><img src="$IMS-CC-FILEBASE$/assessment_questions/test%20my%20file?%20hai!&amp;.png?canvas_download=1" loading="lazy"></div>)

      check_resource_node(att1, CC::CCHelper::WEBCONTENT)
      check_resource_node(att2, CC::CCHelper::WEBCONTENT)

      path = @manifest_doc.at_css("resource[identifier=#{mig_id(att1)}]")["href"]
      expect(@zip_file.find_entry(path)).not_to be_nil
      path = @manifest_doc.at_css("resource[identifier=#{mig_id(att2)}]")["href"]
      expect(@zip_file.find_entry(path)).not_to be_nil

      file_meta = Nokogiri::XML.parse(@zip_file.read("course_settings/files_meta.xml"))
      expect(file_meta.at_css("folders folder[path=assessment_questions] hidden").text).to eq "true"
    end

    describe "hidden folders" do
      before :once do
        folder = Folder.create!(name: "hidden", context: @course, hidden: true, parent_folder: Folder.root_folders(@course).first)
        @linked_att = Attachment.create!(filename: "linked.png", uploaded_data: StringIO.new("1"), folder:, context: @course)
        Attachment.create!(filename: "not-linked.jpg", uploaded_data: StringIO.new("2"), folder:, context: @course)
        @course.wiki_pages.create!(title: "paeg", body: "Image yo: <img src=\"/courses/#{@course.id}/files/#{@linked_att.id}/preview\">", updating_user: @user)
        @ce.export_type = ContentExport::COMMON_CARTRIDGE
        @ce.save!
      end

      it "includes all files for teacher export" do
        run_export

        expect(@zip_file.find_entry("web_resources/hidden/linked.png")).not_to be_nil
        expect(@zip_file.find_entry("web_resources/hidden/not-linked.jpg")).not_to be_nil
      end

      it "does not export hidden folders on selective exports" do
        @ce.selected_content = { attachments: { @linked_att.migration_id.to_s => "1" } }
        run_export

        expect(@zip_file.read("course_settings/files_meta.xml").split("\n")).to eq([
                                                                                     '<?xml version="1.0" encoding="UTF-8"?>',
                                                                                     '<fileMeta xmlns="http://canvas.instructure.com/xsd/cccv1p0" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:schemaLocation="http://canvas.instructure.com/xsd/cccv1p0 https://canvas.instructure.com/xsd/cccv1p0.xsd">',
                                                                                     "</fileMeta>"
                                                                                   ])
      end

      it "excludes unlinked files for student export" do
        @ce.user = @course.student_view_student
        @ce.save!
        run_export

        expect(@zip_file.find_entry("web_resources/hidden/linked.png")).not_to be_nil
        expect(@zip_file.find_entry("web_resources/hidden/not-linked.jpg")).to be_nil
      end
    end

    it "includes user files" do
      folder = Folder.create!(name: "hidden", context: @user, hidden: true, parent_folder: Folder.root_folders(@user).first)
      att = Attachment.create!(context: @user, folder:, display_name: "cn_image.jpg", uploaded_data: fixture_file_upload("cn_image.jpg"))

      body = <<~HTML
        <p><img src="/users/#{@user.id}/files/#{att.id}/preview"></p>
      HTML

      wiki_page_model(course: @ce.context, body:, updating_user: @user)

      @ce.update(export_type: ContentExport::COMMON_CARTRIDGE)
      @ce.save!

      run_export

      check_resource_node(@page, CC::CCHelper::WEBCONTENT)

      export_html = <<~HTML.strip
        <p><img src="$IMS-CC-FILEBASE$/Uploaded%20Media/cn_image.jpg" loading="lazy"></p>
      HTML

      expect(@zip_file.read("wiki_content/some-page.html")).to include export_html
      path = "web_resources/Uploaded Media/cn_image.jpg"
      expect(@zip_file.find_entry(path)).not_to be_nil
      expect(@manifest_doc.at_css("resource[identifier=#{mig_id(att)}]")).not_to be_nil
      expect(@zip_file.read("course_settings/files_meta.xml")).to include "<folder path=\"Uploaded Media\">\n      <hidden>true</hidden>\n    </folder>"
    end

    it "includes media objects" do
      @q1 = @course.quizzes.create(title: "quiz1", updating_user: @user)
      folder = Folder.create!(name: "hidden", context: @course, hidden: true, parent_folder: Folder.root_folders(@course).first)
      att = Attachment.create!(context: @course, folder:, media_entry_id: "local-clip", display_name: "test.mp4", filename: "test.mp4", uploaded_data: StringIO.new("media"), content_type: "video/mp4")
      @media_object = @course.media_objects.create!(
        media_id: "local-clip",
        media_type: "video",
        attachment: att
      )

      question_text = <<~HTML
        <p><iframe style="width: 400px; height: 225px; display: inline-block;" title="this is a media comment" data-media-type="video" src="/media_attachments_iframe/#{att.id}?embedded=true&type=video" allowfullscreen="allowfullscreen" allow="fullscreen" data-media-id="local-clip"></iframe></p>
        <p><iframe style="width: 400px; height: 225px; display: inline-block;" title="this is a media comment" data-media-type="video" src="/media_objects_iframe/local-clip?embedded=true&type=video" allowfullscreen="allowfullscreen" allow="fullscreen" data-media-id="local-clip"></iframe></p>
        <p><a id="media_comment_local-clip" class="instructure_inline_media_comment video_comment" href="/media_objects/local-clip"></a></p>
      HTML

      qq = @q1.quiz_questions.create!
      data = {
        correct_comments: "",
        question_type: "multiple_choice_question",
        question_bank_name: "Quiz",
        assessment_question_id: "9270",
        migration_id: "QUE_1014",
        incorrect_comments: "",
        question_name: "test fun",
        name: "test fun",
        points_possible: 1,
        question_text:,
        answers: [{
          migration_id: "QUE_1016_A1", text: "True", weight: 100, id: 8080
        },
                  {
                    migration_id: "QUE_1017_A2", text: "False", weight: 0, id: 2279
                  }]
      }.with_indifferent_access
      qq["question_data"] = data
      qq.updating_user = @user
      qq.save!

      @ce.export_type = ContentExport::QTI
      @ce.selected_content = { all_quizzes: "1" }
      @ce.save!

      run_export

      check_resource_node(@q1, CC::CCHelper::QTI_ASSESSMENT_TYPE)

      doc = Nokogiri::XML.parse(@zip_file.read("#{mig_id(@q1)}/#{mig_id(@q1)}.xml"))
      export_html = <<~HTML.strip
        <div><p><video style="width: 400px; height: 225px; display: inline-block;" title="this is a media comment" data-media-type="video" allowfullscreen="allowfullscreen" allow="fullscreen" data-media-id="local-clip" loading="lazy"><source src="$IMS-CC-FILEBASE$/hidden/test.mp4?canvas_=1&amp;canvas_qs_embedded=true&amp;canvas_qs_type=video" data-media-id="local-clip" data-media-type="video"></video></p>
        <p><video style="width: 400px; height: 225px; display: inline-block;" title="this is a media comment" data-media-type="video" allowfullscreen="allowfullscreen" allow="fullscreen" data-media-id="local-clip" loading="lazy"><source src="$IMS-CC-FILEBASE$/hidden/test.mp4" data-media-id="local-clip" data-media-type="video"></video></p>
        <p><a id="media_comment_local-clip" class="instructure_inline_media_comment video_comment" href="$IMS-CC-FILEBASE$/hidden/test.mp4"></a></p></div>
      HTML
      expect(doc.at_css("presentation material mattext").text).to match_ignoring_whitespace export_html

      resource_node = @manifest_doc.at_css("resource[identifier=#{mig_id(att)}]")
      expect(resource_node).not_to be_nil
      path = resource_node["href"]
      expect(@zip_file.find_entry(path)).not_to be_nil
    end

    it "exports web content files properly when display name is changed" do
      @att = Attachment.create!(filename: "first.png", uploaded_data: StringIO.new("ohai"), folder: Folder.unfiled_folder(@course), context: @course)
      @att.display_name = "not_actually_first.png"
      @att.save!

      @q1 = @course.quizzes.create(title: "quiz1", updating_user: @user)

      qq = @q1.quiz_questions.create!
      data = { correct_comments: "",
               question_type: "multiple_choice_question",
               question_bank_name: "Quiz",
               assessment_question_id: "9270",
               migration_id: "QUE_1014",
               incorrect_comments: "",
               question_name: "test fun",
               name: "test fun",
               points_possible: 1,
               question_text: "Image yo: <img src=\"/courses/#{@course.id}/files/#{@att.id}/preview\">",
               answers: [{ migration_id: "QUE_1016_A1", text: "True", weight: 100, id: 8080 },
                         { migration_id: "QUE_1017_A2", text: "False", weight: 0, id: 2279 }] }.with_indifferent_access
      qq["question_data"] = data
      qq.updating_user = @user
      qq.save!

      @ce.export_type = ContentExport::COMMON_CARTRIDGE
      @ce.selected_content = {
        all_quizzes: "1",
      }
      @ce.save!

      run_export

      check_resource_node(@q1, CC::CCHelper::ASSESSMENT_TYPE)

      doc = Nokogiri::XML.parse(@zip_file.read("#{mig_id(@q1)}/assessment_qti.xml"))
      expect(doc.at_css("presentation material mattext").text).to eq "<div>Image yo: <img src=\"$IMS-CC-FILEBASE$/unfiled/not_actually_first.png\" loading=\"lazy\"></div>"

      check_resource_node(@att, CC::CCHelper::WEBCONTENT)

      path = @manifest_doc.at_css("resource[identifier=#{mig_id(@att)}]")["href"]
      expect(@zip_file.find_entry(path)).not_to be_nil
    end

    it "does not get confused by attachments with absolute paths" do
      @att = Attachment.create!(filename: "first.png", uploaded_data: StringIO.new("ohai"), folder: Folder.unfiled_folder(@course), context: @course)
      @q1 = @course.quizzes.create(title: "quiz1", description: %(<img src="https://example.com/files/#{@att.id}/download?download_frd=1">), updating_user: @user)
      @ce.export_type = ContentExport::COMMON_CARTRIDGE
      run_export
      doc = Nokogiri::XML.parse(@zip_file.read("#{mig_id(@q1)}/assessment_meta.xml"))
      description = doc.at_css("description").to_s
      expect(description).not_to include "https://example.com$IMS-CC-FILEBASE$"
      expect(description).to include 'img src="$IMS-CC-FILEBASE$/unfiled/first.png'
    end

    it "does not fail when answers are missing for FIMB" do
      @q1 = @course.quizzes.create(title: "quiz1")

      qq = @q1.quiz_questions.create!
      data = { "question_text" =>
                      "<p><span>enter three things [d], [e], [f]</span></p>",
               "neutral_comments" => "",
               "incorrect_comments" => "",
               "name" => "silly question with no answers",
               "answers" =>
                      [{ "id" => 4505, "weight" => 0, "text" => "", "blank_id" => "d", "comments" => "" },
                       { "id" => 7936, "weight" => 0, "text" => "", "blank_id" => "d", "comments" => "" }],
               "correct_comments" => "",
               "question_type" => "fill_in_multiple_blanks_question",
               "assessment_question_id" => nil,
               "question_name" => "personality",
               "points_possible" => 1 }.with_indifferent_access
      qq["question_data"] = data
      qq.save!

      @ce.export_type = ContentExport::QTI
      @ce.selected_content = {
        all_quizzes: "1",
      }
      @ce.save!

      # this checks that there are no export errors, so the test is in there
      run_export
    end

    it "deals with file URLs in anchor bodies" do
      @att = Attachment.create!(filename: "first.txt", uploaded_data: StringIO.new("ohai"), folder: Folder.unfiled_folder(@course), context: @course)
      link_thing = %(<a href="/courses/#{@course.id}/files/#{@att.id}/download?wrap=1">/courses/#{@course.id}/files/#{@att.id}/download?wrap=1</a>)
      @course.syllabus_body = link_thing
      @course.updating_user = @user
      @course.save!
      @ag = @course.assignment_groups.create!(name: "group1")
      @asmnt = @course.assignments.create!(title: "Assignment 1",
                                           points_possible: 10,
                                           assignment_group: @ag,
                                           updating_user: @user,
                                           description: link_thing)
      @ag2 = @course.assignment_groups.create!(name: "group2")
      @asmnt2 = @course.assignments.create!(title: "Assignment 2", points_possible: 10, assignment_group: @ag2)

      # verifies there were no export errors
      run_export

      # both assignments should be present, including the one with the link in the description
      check_resource_node(@asmnt, CC::CCHelper::LOR)
      check_resource_node(@asmnt2, CC::CCHelper::LOR)

      # both assignment groups should be present as well
      doc = Nokogiri::XML.parse(@zip_file.read("course_settings/assignment_groups.xml"))
      expect(doc.at_css("assignmentGroup[identifier=#{mig_id(@ag)}]")).not_to be_nil
      expect(doc.at_css("assignmentGroup[identifier=#{mig_id(@ag2)}]")).not_to be_nil
      expect(ccc_schema.validate(doc)).to be_empty
    end

    it "does not crash on file that is not found" do
      att = attachment_model(uploaded_data: stub_png_data)
      att_id = att.id
      att.destroy_permanently!
      body = <<~HTML
        <p><iframe style="width: 400px; height: 225px; display: inline-block;" title="this is a media comment" data-media-type="audio" src="/media_attachments_iframe/#{att_id}?embedded=true&type=video" allowfullscreen="allowfullscreen" allow="fullscreen" data-media-id="local-clip"></iframe></p>
        <p><img src="/users/#{@user.id}/files/#{att_id}/preview" width="150" height="150" /></p>
        <p><a id="0" href="/courses/#{@ce.context.id}/files/#{att_id}?wrap=1">file.pdf</a></p>
      HTML

      wiki_page_model(course: @ce.context, body:, updating_user: @user)
      @ce.update(export_type: ContentExport::COMMON_CARTRIDGE)
      @ce.save!

      expect { run_export }.not_to raise_error

      check_resource_node(@page, CC::CCHelper::WEBCONTENT)

      export_body = @zip_file.read("wiki_content/some-page.html")
      expect(export_body).to include "/media_attachments_iframe/#{att_id}"
      expect(export_body).to include "/users/#{@user.id}/files/#{att_id}/preview"
      expect(export_body).to include "/courses/#{@ce.context.id}/files/#{att_id}?wrap=1"
    end

    it "does not crash on a file from a weird place" do
      att = attachment_with_context(Account.default, uploaded_data: stub_png_data)
      body = <<~HTML
        <p><iframe style="width: 400px; height: 225px; display: inline-block;" title="this is a media comment" data-media-type="audio" src="/media_attachments_iframe/#{att.id}?embedded=true&type=video" allowfullscreen="allowfullscreen" allow="fullscreen" data-media-id="local-clip"></iframe></p>
        <p><img src="/users/#{@user.id}/files/#{att.id}/preview" width="150" height="150" /></p>
        <p><a id="0" href="/courses/#{@ce.context.id}/files/#{att.id}?wrap=1">file.pdf</a></p>
      HTML

      wiki_page_model(course: @ce.context, body:, updating_user: @user)
      @ce.update(export_type: ContentExport::COMMON_CARTRIDGE)
      @ce.save!

      expect { run_export }.not_to raise_error

      check_resource_node(@page, CC::CCHelper::WEBCONTENT)

      export_body = @zip_file.read("wiki_content/some-page.html")
      expect(export_body).to include "/media_attachments_iframe/#{att.id}"
      expect(export_body).to include "/users/#{@user.id}/files/#{att.id}/preview"
      expect(export_body).to include "/courses/#{@ce.context.id}/files/#{att.id}?wrap=1"
    end

    it "has valid course settings XML" do
      # include all possible settings, not just changed ones
      # (if this test fails, you need to add your setting to lib/cc/xsd/cccv1p0.xsd)
      allow(@course).to receive(:disable_setting_defaults).and_yield
      run_export
      doc = Nokogiri::XML.parse(@zip_file.read("course_settings/course_settings.xml"))
      expect(ccc_schema.validate(doc)).to be_empty
    end

    it "exports course nav menu links (course- or account-level) in tab_configuration with migration ids" do
      @course.root_account.enable_feature!(:nav_menu_links)
      link = NavMenuLink.create!(context: @course, course_nav: true, label: "Link", url: "https://example.com")
      account_link = NavMenuLink.create!(context: @course.root_account, course_nav: true, label: "Link2", url: "https://example2.com")
      @course.tab_configuration = [
        { "id" => Course::TAB_HOME },
        { "id" => "nav_menu_link_#{link.id}" },
        { "id" => "nav_menu_link_#{account_link.id}" },
      ]
      @course.save!

      run_export

      doc = Nokogiri::XML.parse(@zip_file.read("course_settings/course_settings.xml"))
      tab_config = JSON.parse(doc.at_css("tab_configuration").text)

      expect(tab_config.pluck("id")).to eq([
                                             Course::TAB_HOME,
                                             "nav_menu_link_#{mig_id(link)}",
                                             "nav_menu_link_#{mig_id(account_link)}",
                                           ])
    end

    it "exports nav_menu_links.xml when nav_menu_links feature is enabled" do
      link = NavMenuLink.create!(context: @course, course_nav: true, label: "My Link", url: "https://example.com/nav")

      run_export

      nav_links_xml = @zip_file.read("course_settings/nav_menu_links.xml")
      doc = Nokogiri::XML.parse(nav_links_xml)
      link_node = doc.at_css("navMenuLink")
      expect(link_node).not_to be_nil
      expect(link_node["identifier"]).to eq(mig_id(link))
      expect(link_node.at_css("label").text).to eq("My Link")
      expect(link_node.at_css("url").text).to eq("https://example.com/nav")
    end

    it "translates internal nav_menu_link URLs to migration placeholders" do
      assignment = @course.assignments.create!(title: "Test Assignment")

      link = NavMenuLink.create!(
        context: @course,
        course_nav: true,
        label: "My Assignment Link",
        url: "/courses/#{@course.id}/assignments/#{assignment.id}"
      )

      run_export

      # Verify the exported XML has a placeholder, not the original course URL.
      nav_links_xml = @zip_file.read("course_settings/nav_menu_links.xml")
      doc = Nokogiri::XML.parse(nav_links_xml)
      link_node = doc.at_css("navMenuLink[identifier='#{mig_id(link)}']")

      expect(link_node).not_to be_nil
      expect(link_node.at_css("url").text).to eq "$CANVAS_OBJECT_REFERENCE$/assignments/#{mig_id(assignment)}"
    end

    it "does not translate external nav_menu_link URLs" do
      external_url = "https://example.com/external/path"
      link = NavMenuLink.create!(
        context: @course,
        course_nav: true,
        label: "External Link",
        url: external_url
      )

      run_export

      nav_links_xml = @zip_file.read("course_settings/nav_menu_links.xml")
      doc = Nokogiri::XML.parse(nav_links_xml)
      link_node = doc.at_css("navMenuLink[identifier='#{mig_id(link)}']")

      expect(link_node.at_css("url").text).to eq(external_url)
    end

    it "does not export nav_menu_links.xml when feature is disabled" do
      @course.root_account.disable_feature!(:nav_menu_links)
      NavMenuLink.create!(context: @course, course_nav: true, label: "My Link", url: "https://example.com/nav")

      run_export

      expect(@zip_file.find_entry("course_settings/nav_menu_links.xml")).to be_nil
    end

    it "does not export syllabus if not selected" do
      @course.syllabus_body = "<p>Bodylicious</p>"

      @ce.selected_content = {
        everything: "0"
      }
      @ce.save!

      run_export
      expect(@manifest_doc.at_css('resource[href="course_settings/syllabus.html"]')).to be_nil
    end

    it "exports syllabus when selected" do
      @course.syllabus_body = "<p>Bodylicious</p>"

      @ce.selected_content = {
        syllabus_body: "1"
      }
      @ce.save!

      run_export
      expect(@manifest_doc.at_css('resource[href="course_settings/syllabus.html"]')).not_to be_nil
    end

    it "uses canvas_export.txt as flag" do
      run_export

      expect(@manifest_doc.at_css('resource[href="course_settings/canvas_export.txt"]')).not_to be_nil
      expect(@zip_file.find_entry("course_settings/canvas_export.txt")).not_to be_nil
    end

    it "exports context.xml" do
      allow_any_instance_of(Account).to receive(:domain).and_return("pineapple.edu")
      run_export
      expect(@manifest_doc.at_css('file[href="course_settings/context.xml"]')).not_to be_nil
      context_info = Nokogiri::XML(@zip_file.read("course_settings/context.xml"))
      expect(context_info.at_css("course_id").text).to eq @course.id.to_s
      expect(context_info.at_css("course_name").text).to eq @course.name.to_s
      expect(context_info.at_css("root_account_id").text).to eq @course.root_account.global_id.to_s
      expect(context_info.at_css("root_account_uuid").text).to eq @course.root_account.uuid.to_s
      expect(context_info.at_css("root_account_name").text).to eq @course.root_account.name.to_s
      expect(context_info.at_css("canvas_domain").text).to eq "pineapple.edu"
      expect(ccc_schema.validate(context_info)).to be_empty
    end

    it "does not error if the course name is too long" do
      @course.name = "a" * Course.maximum_string_length

      run_export
    end

    context "media track export" do
      it "exports media tracks" do
        obj = media_object(context: @course, media_id: "0_deadbeef", title: "lecture.mp4")
        track = obj.media_tracks.create! kind: "subtitles", locale: "tlh", content: "Hab SoSlI' Quch!", attachment: obj.attachment
        page = @course.wiki_pages.create!(title: "wiki", body: "ohai")
        page.body = '<a id="media_comment_0_deadbeef" class="instructure_inline_media_comment video_comment"></a>'
        page.save!
        @ce.export_type = ContentExport::COMMON_CARTRIDGE
        @ce.save!
        run_export
        mo_node_key = CC::CCHelper.create_key(obj.attachment, global: true)
        key = CC::CCHelper.create_key(track.content, global: true)
        track_doc = Nokogiri::XML(@zip_file.read("course_settings/media_tracks.xml"))
        expect(track_doc.at_css("media_tracks media[identifierref=#{mo_node_key}]")).to be_present
        expect(track_doc.at_css("media_tracks media track[locale=tlh][kind=subtitles][identifierref=#{key}]")).to be_present
        expect(track_doc.at_css("media_tracks media track").text).to eq track.content
        expect(ccc_schema.validate(track_doc)).to be_empty
      end

    end

    it "exports CC 1.3 assignments" do
      @file = Attachment.create!(filename: "test.txt", uploaded_data: StringIO.new("ohai"), folder: Folder.unfiled_folder(@course), context: @course)
      @course.assignments.create! name: "test assignment",
                                  description: %(<a href="/courses/#{@course.id}/files/#{@file.id}/preview">what?</a>),
                                  points_possible: 11,
                                  updating_user: @user,
                                  submission_types: "online_text_entry,online_upload,online_url"
      @ce.export_type = ContentExport::COMMON_CARTRIDGE
      @ce.save!
      run_export(version: "1.3")
      expect(@manifest_doc.at_css("metadata schemaversion").text).to eql("1.3.0")

      # validate assignment manifest resource
      assignment_resource = @manifest_doc.at_css("resource[type='assignment_xmlv1p0']")
      assignment_id = assignment_resource.attribute("identifier").value
      assignment_xml_file = assignment_resource.attribute("href").value
      expect(assignment_resource.at_css("file").attribute("href").value).to eq assignment_xml_file

      # validate cc1.3 assignment xml document
      assignment_xml_doc = Nokogiri::XML(@zip_file.read(assignment_xml_file))
      expect(assignment_xml_doc.at_css("text").text).to eq '<a href="$IMS-CC-FILEBASE$/unfiled/test.txt">what?</a>'
      expect(assignment_xml_doc.at_css("text").attribute("texttype").value).to eq "text/html"
      expect(assignment_xml_doc.at_css("gradable").text).to eq "true"
      expect(assignment_xml_doc.at_css("gradable").attribute("points_possible").value).to eq "11.0"
      expect(assignment_xml_doc.css("submission_formats format").map { |fmt| fmt.attribute("type").value }).to match_array %w[html file url]

      # validate presence of canvas extension node
      extension_node = assignment_xml_doc.at_css("extensions").elements.first
      expect(extension_node.name).to eq "assignment"
      expect(extension_node.namespace.href).to eq "http://canvas.instructure.com/xsd/cccv1p0"

      # validate fallback html manifest resource
      variant_tag = @manifest_doc.at_css(%(resource[identifier="#{assignment_id}_fallback"])).elements.first
      expect(variant_tag.name).to eq "variant"
      expect(variant_tag.attribute("identifierref").value).to eql assignment_id
      expect(variant_tag.next_element.name).to eq "file"
      expect(@zip_file.read("#{assignment_id}/test-assignment.html")).to include "what?"
    end

    it "exports unpublished modules and items" do
      cm1 = @course.context_modules.create!(name: "published module")
      cm1.publish
      cm2 = @course.context_modules.create!(name: "unpublished module")
      cm2.unpublish

      tag1_1 = cm1.add_item(type: "external_url", title: "unpub url", url: "https://example.com")
      tag1_1.workflow_state = "unpublished"
      tag1_1.save!
      tag1_2 = cm1.add_item(type: "external_url", title: "pub url", url: "https://example.com")
      tag1_2.workflow_state = "published"
      tag1_2.save!

      tag2_1 = cm2.add_item(type: "external_url", title: "unpub url 2", url: "https://example.com")
      tag2_1.workflow_state = "unpublished"
      tag2_1.save!

      @ce.export_type = ContentExport::COMMON_CARTRIDGE
      @ce.save!
      run_export

      expect(@manifest_doc.at_css("item[identifier=#{mig_id(tag1_1)}]")).not_to be_nil
      expect(@manifest_doc.at_css("item[identifier=#{mig_id(tag1_2)}]")).not_to be_nil
      expect(@manifest_doc.at_css("item[identifier=#{mig_id(tag2_1)}]")).not_to be_nil
    end

    it "exports file copyright information" do
      @att1 = Attachment.create!(filename: "first.png", uploaded_data: StringIO.new("ohai1"), folder: Folder.unfiled_folder(@course), context: @course)
      @att1.usage_rights = @course.usage_rights.create! use_justification: "fair_use", legal_copyright: "(C) 2014 Sienar Fleet Systems"
      @att1.save!

      @att2 = Attachment.create!(filename: "second.jpg", uploaded_data: StringIO.new("ohai2"), folder: Folder.unfiled_folder(@course), context: @course)
      @att2.usage_rights = @course.usage_rights.create! use_justification: "public_domain"
      @att2.save!

      @att3 = Attachment.create!(filename: "third.jpg", uploaded_data: StringIO.new("ohai3"), folder: Folder.unfiled_folder(@course), context: @course)
      @att3.usage_rights = @course.usage_rights.create! use_justification: "creative_commons", license: "cc_by", legal_copyright: "(C) 2014 Corellian Engineering Corporation"
      @att3.save!

      @ce.export_type = ContentExport::COMMON_CARTRIDGE
      @ce.save!
      run_export

      # copyright only
      node1 = @manifest_doc.at_css('resource[href$="first.png"] lom|rights')
      expect(node1.at_css("lom|copyrightAndOtherRestrictions > lom|value").text).to eq("yes")
      expect(node1.at_css("lom|description > lom|string").text).to eq("(C) 2014 Sienar Fleet Systems")

      # license only
      node2 = @manifest_doc.at_css('resource[href$="second.jpg"] lom|rights')
      expect(node2.at_css("lom|copyrightAndOtherRestrictions > lom|value").text).to eq("no")
      expect(node2.at_css("lom|description > lom|string").text).to eq("Public Domain")

      # copyright and license
      node3 = @manifest_doc.at_css('resource[href$="third.jpg"] lom|rights')
      expect(node3.at_css("lom|copyrightAndOtherRestrictions > lom|value").text).to eq("yes")
      expect(node3.at_css("lom|description > lom|string").text).to eq('(C) 2014 Corellian Engineering Corporation\nCC Attribution')
    end

    context "considering rights of provided user" do
      before :once do
        @ag = @course.assignment_groups.create!(name: "group1")
        @published = @course.assignments.create!({
                                                   title: "Assignment 1", points_possible: 10, assignment_group: @ag
                                                 })
        @unpublished = @course.assignments.create!({
                                                     title: "Assignment 2", points_possible: 10, assignment_group: @ag
                                                   })
        @unpublished.unpublish
        @ce.save!
      end

      it "shows unpublished assignmnets for a teacher" do
        run_export

        check_resource_node(@published, CC::CCHelper::LOR)
        check_resource_node(@unpublished, CC::CCHelper::LOR)
      end

      it "does not show unpublished assignments for a student" do
        student_in_course(active_all: true, user_name: "a student")
        @ce.user = @student
        @ce.save!

        run_export

        check_resource_node(@published, CC::CCHelper::LOR)
        check_resource_node(@unpublished, CC::CCHelper::LOR, selected: false)
      end

    end

    context "locked items" do
      it "does not export locked items for a student" do
        student_in_course(active_all: true, user_name: "a student")
        assignment = @course.assignments.create!({ title: "assignment", unlock_at: 5.days.from_now })
        quiz = @course.quizzes.create!(title: "quiz", unlock_at: 5.days.from_now)
        page = @course.wiki_pages.create!(title: "wiki", body: "ohai")
        mod = @course.context_modules.create!(name: "some module")
        mod.add_item(type: "page", id: page.id)
        mod.unlock_at = 5.days.from_now
        mod.save!

        @ce.user = @student
        @ce.save!
        run_export

        check_resource_node(assignment, CC::CCHelper::LOR, selected: false)
        check_resource_node(quiz, CC::CCHelper::ASSESSMENT_TYPE, selected: false)
        check_resource_node(page, CC::CCHelper::WEBCONTENT, selected: false)
      end

      it "includes wiki page with future availability for teacher" do
        page = @course.wiki_pages.create!(title: "wiki", body: "ohai", unlock_at: 1.week.from_now)
        run_export
        check_resource_node(page, CC::CCHelper::WEBCONTENT)
      end

    end

    context "attachment permissions" do
      before do
        folder = Folder.root_folders(@course).first
        @visible = Attachment.create!({
                                        uploaded_data: stub_png_data("visible.png"),
                                        folder:,
                                        context: @course
                                      })
        @hidden = Attachment.create!({
                                       uploaded_data: stub_png_data("hidden.png"),
                                       folder:,
                                       context: @course,
                                       hidden: true
                                     })
        @locked = Attachment.create!({
                                       uploaded_data: stub_png_data("locked.png"),
                                       folder:,
                                       context: @course,
                                       locked: true
                                     })
        @ce.selected_content = {
          all_attachments: "1"
        }
        @ce.export_type = ContentExport::COMMON_CARTRIDGE
        @ce.save!
      end

      it "includes all files for teacher" do
        run_export

        check_resource_node(@visible, CC::CCHelper::WEBCONTENT)
        check_resource_node(@hidden, CC::CCHelper::WEBCONTENT)
        check_resource_node(@locked, CC::CCHelper::WEBCONTENT)
      end

      it "does not include hidden or locked attachments for student" do
        student_in_course(active_all: true, user_name: "a student", course: @course)
        @ce.user = @student
        @ce.save!

        run_export

        check_resource_node(@visible, CC::CCHelper::WEBCONTENT)
        check_resource_node(@hidden, CC::CCHelper::WEBCONTENT, selected: false)
        check_resource_node(@locked, CC::CCHelper::WEBCONTENT, selected: false)
      end
    end
  end

  context "when adding files to zip" do
    let(:content_export) { ContentExport.new(context: course_model) }
    let(:cc_exporter) { CC::CCExporter.new(content_export) }

    before do
      @export_dir = Dir.mktmpdir
      @zip_path = File.join(@export_dir, "test-export.zip")
      @zip_file = Zip::File.new(@zip_path, create: true)
    end

    after do
      @zip_file.close
      FileUtils.remove_entry @export_dir
    end

    it "skips file if it already exists in zip" do
      file_path = "test_file.txt"
      file_full_path = File.join(@export_dir, file_path)
      File.write(file_full_path, "test content")

      # First add the file to zip manually
      @zip_file.add(file_path, file_full_path)
      @zip_file.commit

      cc_exporter.instance_variable_set(:@zip_file, @zip_file)
      cc_exporter.instance_variable_set(:@export_dirs, [@export_dir])
      cc_exporter.instance_variable_set(:@export_dir, @export_dir)

      # Should not raise an error when trying to add the same file again
      expect { cc_exporter.send(:copy_all_to_zip) }.not_to raise_error

      entry = @zip_file.find_entry(file_path)
      expect(entry).not_to be_nil
      expect(entry.get_input_stream.read).to eq "test content"
    end
  end
end
