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

require_relative "../cc_spec_helper"

require "nokogiri"

describe "Canvas Cartridge importing" do
  before do
    @converter = get_cc_converter
    @copy_from = course_model(name: "copy from course")
    @from_teacher = @user
    @copy_to = course_model(name: "copy to course")
    @copy_to.conclude_at = nil
    @copy_to.start_at = nil
    @copy_to.name = "alt name"
    @copy_to.course_code = "alt name"

    @exporter = CC::CCExporter.new(nil, course: @copy_from, user: @from_teacher, for_course_copy: true)
    manifest = CC::Manifest.new(@exporter)
    @resource = CC::Resource.new(manifest, nil)
    @migration = ContentMigration.create!(context: @copy_to, user: @user)
  end

  it "imports assignment groups" do
    ag1 = @copy_from.assignment_groups.new
    ag1.name = "Boring assignments"
    ag1.position = 1
    ag1.group_weight = 77.7
    ag1.save!

    ag2 = @copy_from.assignment_groups.new
    ag2.name = "Super not boring assignments"
    ag2.position = 2
    ag2.group_weight = 20
    ag2.save!

    a = ag2.assignments.new
    a.title = "Can't drop me"
    a.context = @copy_from
    a.save!
    ag2.rules = "drop_lowest:2\ndrop_highest:5\nnever_drop:%s\n" % a.id
    ag2.save!

    ag3 = @copy_from.assignment_groups.create!(name: "group to import implicitly")
    ag4 = @copy_from.assignment_groups.create!(name: "group to not import implicitly")

    # export to xml
    builder = Builder::XmlMarkup.new(indent: 2)
    @resource.create_assignment_groups(builder)
    # convert to json
    doc = Nokogiri::XML(builder.target!)
    ag_hash = @converter.convert_assignment_groups(doc)
    data = {
      "assignment_groups" => ag_hash,
      "assignments" => [
        # just a dummy assignment, but will implicitly import ag3
        { "migration_id" => 42, "assignment_group_migration_id" => CC::CCHelper.create_key(ag3) },
        { "migration_id" => 43, "assignment_group_migration_id" => CC::CCHelper.create_key(ag4) }
      ]
    }

    @migration.migration_ids_to_import = {
      copy: {
        "assignments" => { 42 => true, CC::CCHelper.create_key(a) => true },
        "assignment_groups" => {
          CC::CCHelper.create_key(ag1) => true,
          CC::CCHelper.create_key(ag2) => true,
        }
      }
    }
    expect(@migration.import_object?("assignment_group", CC::CCHelper.create_key(ag3))).to be false
    expect(@migration.import_object?("assignment_group", CC::CCHelper.create_key(ag4))).to be false

    # import json into new course
    @copy_to.assignment_group_no_drop_assignments = {}
    Importers::AssignmentGroupImporter.process_migration(data, @migration)
    @copy_to.save!

    # compare settings
    ag1_2 = @copy_to.assignment_groups.where(migration_id: CC::CCHelper.create_key(ag1)).first
    expect(ag1_2.name).to eq ag1.name
    expect(ag1_2.position).to eq ag1.position
    expect(ag1_2.group_weight).to eq ag1.group_weight
    expect(ag1_2.rules).to eq ag1.rules

    ag2_2 = @copy_to.assignment_groups.where(migration_id: CC::CCHelper.create_key(ag2)).first
    expect(ag2_2.name).to eq ag2.name
    expect(ag2_2.position).to eq ag2.position
    expect(ag2_2.group_weight).to eq ag2.group_weight
    expect(ag2_2.rules).to eq "drop_lowest:2\ndrop_highest:5\n"

    expect(@copy_to.assignment_groups.where(migration_id: CC::CCHelper.create_key(ag3))).to be_exists
    expect(@copy_to.assignment_groups.where(migration_id: CC::CCHelper.create_key(ag4))).not_to be_exists

    # import assignment
    hash = { migration_id: CC::CCHelper.create_key(a),
             title: a.title,
             assignment_group_migration_id: CC::CCHelper.create_key(ag2) }.with_indifferent_access
    Importers::AssignmentImporter.process_migration({ "assignments" => [hash] }, @migration)

    ag2_2.reload
    expect(ag2_2.assignments.count).to eq 1
    a_2 = ag2_2.assignments.first
    expect(ag2_2.rules).to eq "drop_lowest:2\ndrop_highest:5\nnever_drop:%s\n" % a_2.id
  end

  it "imports grading standards" do
    gs = @copy_from.grading_standards.new
    gs.title = "Standard eh"
    gs.data = [["A", 0.93], ["A-", 0.89], ["B+", 0.85], ["B", 0.83], ["B!-", 0.80], ["C+", 0.77], ["C", 0.74], ["C-", 0.70], ["D+", 0.67], ["D", 0.64], ["D-", 0.61], ["F", 0]]
    gs.save!

    # export to xml
    builder = Builder::XmlMarkup.new(indent: 2)
    @resource.create_grading_standards(builder)
    # convert to json
    doc = Nokogiri::XML(builder.target!)
    hash = @converter.convert_grading_standards(doc)
    # import json into new course
    Importers::GradingStandardImporter.process_migration({ "grading_standards" => hash }, @migration)
    @copy_to.save!

    gs_2 = @copy_to.grading_standards.where(migration_id: CC::CCHelper.create_key(gs)).first
    expect(gs_2.title).to eq gs.title
    expect(gs_2.data).to eq gs.data
  end

  it "imports v1 grading standards" do
    doc = Nokogiri::XML(<<~XML)
      <?xml version="1.0" encoding="UTF-8"?>
      <gradingStandards xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns="http://canvas.instructure.com/xsd/cccv1p0" xsi:schemaLocation="http://canvas.instructure.com/xsd/cccv1p0 http://canvas.instructure.com/xsd/cccv1p0.xsd">
        <gradingStandard identifier="i293372c956d13a7d48d913a7d971e35d" version="1">
          <title>Standard eh</title>
          <data>[["A", 1], ["A-", 0.92], ["B+", 0.88], ["B", 0.84], ["B!-", 0.82], ["C+", 0.79], ["C", 0.76], ["C-", 0.73], ["D+", 0.69], ["D", 0.66], ["D-", 0.63], ["F", 0.6]]</data>
        </gradingStandard>
      </gradingStandards>
    XML
    hash = @converter.convert_grading_standards(doc)
    # import json into new course
    Importers::GradingStandardImporter.process_migration({ "grading_standards" => hash }, @migration)
    @copy_to.save!

    gs_2 = @copy_to.grading_standards.last
    expect(gs_2.title).to eq "Standard eh"
    expect(gs_2.data).to eq [["A", 0.93], ["A-", 0.89], ["B+", 0.85], ["B", 0.83], ["B!-", 0.80], ["C+", 0.77], ["C", 0.74], ["C-", 0.70], ["D+", 0.67], ["D", 0.64], ["D-", 0.61], ["F", 0]]
  end

  it "keeps reference ratings independent of destination outcomes" do
    doc = Nokogiri::XML(<<~XML)
      <rubrics><rubric identifier="contest"><points_possible>0</points_possible><criteria>
        <criterion>
          <criterion_id>ref</criterion_id><description>Layout</description>
          <long_description>Judge reference</long_description><points>5</points>
          <ignore_for_scoring>true</ignore_for_scoring><mastery_points>3</mastery_points>
          <learning_outcome_identifierref>old</learning_outcome_identifierref>
          <ratings><rating><id>full</id><criterion_id>ref</criterion_id>
            <description>Complete</description><points>5</points>
          </rating></ratings>
        </criterion>
      </criteria></rubric></rubrics>
    XML
    criterion = @converter.convert_rubrics(doc).first[:data].first
    expect(criterion).to include(ignore_for_scoring: true, description: "Layout", long_description: "Judge reference", points: 5)
    expect(criterion[:ratings].first).to include(description: "Complete", points: 5, criterion_id: "ref")
    expect(criterion.keys).not_to include(:learning_outcome_migration_id, :learning_outcome_external_identifier, :mastery_points)
  end

  it "imports rubrics" do
    rubric = scored_rubric_model(context: @copy_from, title: "Rubric")
    rubric.update!(rating_order: "ascending")
    rubric.associate_with(@copy_from, @copy_from)
    rubric2 = scored_rubric_model(context: course_model, title: "Rubric from different course")

    RubricAssociation.create!(context: @copy_from, rubric: rubric2, association_object: @copy_from, title: rubric2.title, purpose: "bookmark")

    # export to xml
    builder = Builder::XmlMarkup.new(indent: 2)
    @resource.create_rubrics(builder)
    # convert to json
    doc = Nokogiri::XML(builder.target!)
    hash = @converter.convert_rubrics(doc)
    # import json into new course
    hash[0] = hash[0].with_indifferent_access
    hash[1] = hash[1].with_indifferent_access
    Importers::RubricImporter.process_migration({ "rubrics" => hash }, @migration)
    @copy_to.save!

    expect(@copy_to.rubric_associations.count).to eq 2
    rubric_2 = @copy_to.rubrics.where(migration_id: CC::CCHelper.create_key(rubric)).first
    expect(rubric_2.title).to eq rubric.title
    expect(rubric_2.rating_order).to eq "ascending"
    expect(rubric_2.data[1][:learning_outcome_id]).to be_nil
    expect(rubric_2.data[1][:description]).to eq "Accuracy"
    expect(rubric_2.data[1][:ratings].pluck(:points)).to eq [5, 3, 0]

    rubric2_2 = @copy_to.rubrics.where(migration_id: CC::CCHelper.create_key(rubric2)).first
    expect(rubric2_2.title).to eq rubric2.title
    expect(rubric2_2.rating_order).to eq "descending"
  end

  it "imports context info" do
    doc = Nokogiri::XML(<<~XML)
      <?xml version="1.0" encoding="UTF-8"?>
      <context_info xmlns="http://canvas.instructure.com/xsd/cccv1p0" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:schemaLocation="http://canvas.instructure.com/xsd/cccv1p0 https://canvas.instructure.com/xsd/cccv1p0.xsd">
        <course_id>207</course_id>
        <course_name>Basketweaving 101</course_name>
        <root_account_id>120000000000304</root_account_id>
        <root_account_name>Pineapple U</root_account_name>
        <root_account_uuid>R7y0TggqECOtPTeVSqo5qF0amXcr5pygWsq9Kh8O</root_account_uuid>
        <canvas_domain>pineapple.edu</canvas_domain>
      </context_info>
    XML
    json = @converter.convert_context_info(doc)
    expect(json).to eq({
                         "course_id" => "207",
                         "course_name" => "Basketweaving 101",
                         "root_account_id" => "120000000000304",
                         "root_account_name" => "Pineapple U",
                         "root_account_uuid" => "R7y0TggqECOtPTeVSqo5qF0amXcr5pygWsq9Kh8O",
                         "canvas_domain" => "pineapple.edu"
                       })
  end

  context "importing modules" do
    it "can import all info from a basic module structure" do
      mod1 = @copy_from.context_modules.create!(name: "some module", unlock_at: 1.week.from_now, require_sequential_progress: true)
      mod2 = @copy_from.context_modules.create!(name: "next module")
      mod3 = @copy_from.context_modules.create!(name: "url module")
      mod4 = @copy_from.context_modules.create!(name: "attachment module")
      mod2.prerequisites = [{ type: "context_module", name: mod1.name, id: mod1.id }]
      mod2.require_sequential_progress = true
      mod2.save!

      asmnt1 = @copy_from.assignments.create!(title: "some assignment")
      asmnt1_2 = @copy_from.assignments.create!(title: "some assignment by percentage")
      tag = mod1.add_item({ id: asmnt1.id, type: "assignment", indent: 1 })
      tag_percentage = mod1.add_item({ id: asmnt1_2.id, type: "assignment", indent: 1 })
      c_reqs = []
      c_reqs << { type: "min_score", min_score: 5, id: tag.id }
      c_reqs << { type: "min_percentage", min_percentage: 50, id: tag_percentage.id }
      page = @copy_from.wiki_pages.create!(title: "some page")
      tag = mod1.add_item({ id: page.id, type: "wiki_page" })
      c_reqs << { type: "must_view", id: tag.id }
      mod1.completion_requirements = c_reqs
      mod1.save!

      # Add assignment/page to @copy_to so the module can reference them on import
      asmnt2 = @copy_to.assignments.create(title: "some assignment")
      asmnt2.migration_id = CC::CCHelper.create_key(asmnt1)
      asmnt2.save!
      asmnt3 = @copy_to.assignments.create(title: "some assignment by percentage")
      asmnt3.migration_id = CC::CCHelper.create_key(asmnt1_2)
      asmnt3.save!
      page2 = @copy_to.wiki_pages.create(title: "some page")
      page2.migration_id = CC::CCHelper.create_key(page)
      page2.save!

      mod3.add_item({ title: "Example 1", type: "external_url", url: "http://a.example.com/" })
      mod3.add_item({ title: "Example 2", type: "external_url", url: "http://b.example.com/" })
      ct = mod3.add_item({ title: "Example 3", type: "external_url", url: "http://b.example.com/with%20space" })
      ContentTag.where(id: ct).update_all(url: "http://b.example.com/with space")

      # attachments are migrated with just their filename as display_name,
      # if a content tag has a different title the display_name should not update
      att = Attachment.create!(filename: "boring.txt", display_name: "Super exciting!", uploaded_data: StringIO.new("even more boring"), folder: Folder.unfiled_folder(@copy_from), context: @copy_from)
      expect(att.display_name).to eq "Super exciting!"
      # create @copy_to attachment with normal display_name
      att_2 = Attachment.create!(filename: "boring.txt", uploaded_data: StringIO.new("even more boring"), folder: Folder.unfiled_folder(@copy_to), context: @copy_to)
      att_2.migration_id = CC::CCHelper.create_key(att)
      att_2.save
      att_tag = mod4.add_item({ title: "A different title just because", type: "attachment", id: att.id })

      # create @copy_to module link with different name than attachment
      att_3 = Attachment.create!(filename: "filename.txt", uploaded_data: StringIO.new("even more boring"), folder: Folder.unfiled_folder(@copy_from), context: @copy_from)
      att_3.migration_id = CC::CCHelper.create_key(att_3)
      att_3.save
      mod4.add_item({ title: "test answers", type: "attachment", id: att_3.id })

      att_3_2 = Attachment.create!(filename: "filename.txt", uploaded_data: StringIO.new("even more boring"), folder: Folder.unfiled_folder(@copy_to), context: @copy_to)
      att_3_2.migration_id = CC::CCHelper.create_key(att_3)
      att_3_2.save

      # export to xml
      builder = Builder::XmlMarkup.new(indent: 2)
      @resource.create_module_meta(builder)
      # convert to json
      doc = Nokogiri::XML(builder.target!)
      hash = @converter.convert_modules(doc)
      # import json into new course
      hash[0] = hash[0].with_indifferent_access
      hash[1] = hash[1].with_indifferent_access
      hash[2] = hash[2].with_indifferent_access
      hash[3] = hash[3].with_indifferent_access
      Importers::ContextModuleImporter.process_migration({ "modules" => hash }, @migration)
      @copy_to.save!

      mod1_2 = @copy_to.context_modules.where(migration_id: CC::CCHelper.create_key(mod1)).first
      expect(mod1_2.name).to eq mod1.name
      expect(mod1_2.unlock_at.to_i).to eq mod1.unlock_at.to_i
      expect(mod1_2.require_sequential_progress).to eq mod1.require_sequential_progress
      expect(mod1_2.content_tags.count).to eq mod1.content_tags.count
      tag = mod1_2.content_tags.first
      expect(tag.content_id).to eq asmnt2.id
      expect(tag.content_type).to eq "Assignment"
      expect(tag.indent).to eq 1
      cr1 = mod1_2.completion_requirements.find { |cr| cr[:id] == tag.id }
      expect(cr1[:type]).to eq "min_score"
      expect(cr1[:min_score]).to eq 5
      tag = mod1_2.content_tags[1]
      cr2 = mod1_2.completion_requirements.find { |cr| cr[:id] == tag.id }
      expect(cr2[:type]).to eq "min_percentage"
      expect(cr2[:min_percentage]).to eq 50
      tag = mod1_2.content_tags.last
      expect(tag.content_id).to eq page2.id
      expect(tag.content_type).to eq "WikiPage"
      cr2 = mod1_2.completion_requirements.find { |cr| cr[:id] == tag.id }
      expect(cr2[:type]).to eq "must_view"

      mod2_2 = @copy_to.context_modules.where(migration_id: CC::CCHelper.create_key(mod2)).first
      expect(mod2_2.prerequisites.length).to eq 1
      expect(mod2_2.prerequisites.first).to eq({ type: "context_module", name: mod1_2.name, id: mod1_2.id })

      mod3_2 = @copy_to.context_modules.where(migration_id: CC::CCHelper.create_key(mod3)).first
      expect(mod3_2.content_tags.length).to eq 2
      expect(mod3_2.content_tags[0].url).to eq "http://a.example.com/"
      expect(mod3_2.content_tags[1].url).to eq "http://b.example.com/"
      expect(@migration.old_warnings_format.first.first).to eq %(Import Error: Module Item - "Example 3")

      mod4_2 = @copy_to.context_modules.where(migration_id: CC::CCHelper.create_key(mod4)).first
      expect(mod4_2.content_tags.first.title).to eq att_tag.title
      att_2.reload
      expect(att_2.display_name).to eq "boring.txt"

      expect(mod4_2.content_tags.count).to eq 2
      tag = mod4_2.content_tags.last
      expect(tag.content_type).to eq "Attachment"
      expect(tag.content_id).to eq att_3_2.id
    end
  end

  it "translates attachment links on import" do
    attachment = Attachment.create!(filename: "ohai there.txt",
                                    uploaded_data: StringIO.new("ohai"),
                                    folder: Folder.unfiled_folder(@copy_from),
                                    context: @copy_from)
    attachment_import = Attachment.create!(filename: "ohai there.txt",
                                           uploaded_data: StringIO.new("ohai"),
                                           folder: Folder.unfiled_folder(@copy_to),
                                           context: @copy_to,
                                           migration_id: "ohai")
    body_with_link = <<~HTML.strip
      <p>Watup? <strong>eh?</strong>
        <a href="/courses/%{c}/files/%{f}/preview">Preview File</a>
        <a href="/courses/%{c}/files/%{f}/download">Download File</a>
        <a href="/courses/%{c}/files/%{f}/download?wrap=1">Download (wrap) File</a>
        <a href="/courses/%{c}/files/%{f}/bogus?someattr=1">Download (wrap) File</a>
      </p>
    HTML
    page = @copy_from.wiki_pages.create!(title: "some page", body: format(body_with_link, c: @copy_from.id, f: attachment.id), updating_user: @from_teacher)
    @copy_from.save!

    # export to html file
    migration_id = CC::CCHelper.create_key(page)
    exported_html = CC::CCHelper::HtmlContentExporter.new(@copy_from, @from_teacher).html_page(page.body, page.title, identifier: migration_id)
    # convert to json
    doc = Nokogiri::XML(exported_html)
    hash = @converter.convert_wiki(doc, "some-page")
    hash = hash.with_indifferent_access
    # import into new course
    @migration.attachment_path_id_lookup = { "unfiled/ohai there.txt" => attachment_import.migration_id }
    Importers::WikiPageImporter.import_from_migration(hash, @copy_to, @migration)
    @migration.resolve_content_links!

    page_2 = @copy_to.wiki_pages.where(migration_id:).first
    expect(page_2.title).to eq page.title
    expect(page_2.url).to eq page.url
    expect(page_2.body).to eq format(body_with_link, c: @copy_to.id, f: attachment_import.id)
  end

  it "creates attachment_associations for syllabus attachment links on import" do
    @copy_from.root_account.enable_feature!(:disable_file_verifiers_in_public_syllabus)

    image = attachment_model(context: @copy_from, display_name: "cn_image.jpg", uploaded_data: fixture_file_upload("cn_image.jpg"))
    media = attachment_model(context: @copy_from, display_name: "292.mp3", uploaded_data: fixture_file_upload("292.mp3"))
    image_to = attachment_model(context: @copy_to, display_name: "cn_image.jpg", uploaded_data: fixture_file_upload("cn_image.jpg"), migration_id: "image")
    media_to = attachment_model(context: @copy_to, display_name: "292.mp3", uploaded_data: fixture_file_upload("292.mp3"), migration_id: "media")
    body = <<~HTML
      <p><img src="/courses/#{@copy_from.id}/files/#{image.id}/preview"></p>
      <p><iframe src="/media_attachments_iframe/#{media.id}?type=video&amp;embedded=true" data-media-id="#{media.media_entry_id}"></iframe></p>
    HTML
    @copy_from.updating_user = @from_teacher
    @copy_from.update!(syllabus_body: body)

    # export to html file
    exported_html = CC::CCHelper::HtmlContentExporter.new(@copy_from, @from_teacher).html_page(@copy_from.syllabus_body, "Syllabus")
    # convert to json
    doc = Nokogiri::XML(exported_html)
    syllabus_body = @converter.convert_syllabus(doc)
    # import into new course
    @migration.attachment_path_id_lookup = {
      "cn_image.jpg" => image_to.migration_id,
      "292.mp3" => media_to.migration_id
    }
    Importers::CourseContentImporter.import_syllabus_from_migration(@copy_to, syllabus_body, @migration)
    @migration.resolve_content_links!
    @migration.create_attachment_associations

    syllabus_attachment_associations = @copy_to.attachment_associations.where(context_concern: "syllabus_body")
    expect(syllabus_attachment_associations.pluck(:attachment_id)).to match_array([image_to.id, media_to.id])
  end

  it "translates media file links on import" do
    att = Attachment.create!(filename: "video.mp4",
                             uploaded_data: StringIO.new("stuff"),
                             folder: Folder.root_folders(@copy_to).first,
                             context: @copy_to)
    att.migration_id = "stuff"
    att.content_type = "video/mp4"
    att.save!

    path = CGI.escape(att.full_path)
    body_with_links = <<~HTML
      <p>Watup? <strong>eh?</strong>
      <a href="%24IMS-CC-FILEBASE%24/#{path}" class="instructure_inline_media_comment">wroks</a>
      <a href="%24IMS-CC-FILEBASE%24/#{path}">no wroks</a>
      </p>
    HTML

    hash = {
      migration_id: "mig",
      title: "title",
      text: body_with_links
    }.with_indifferent_access

    media_id = "m_mystiry"
    @copy_to.attachments.find_by(filename: att.filename).update(media_entry_id: media_id)

    # import into new course
    @migration.attachment_path_id_lookup = { att.full_path => att.migration_id }
    Importers::WikiPageImporter.import_from_migration(hash, @copy_to, @migration)
    @migration.resolve_content_links!

    page_2 = @copy_to.wiki_pages.where(migration_id: hash[:migration_id]).first
    links = Nokogiri::HTML5.fragment(page_2.body).css("a")
    expect(links.count).to eq 2
    expect(links.first["href"]).to eq "/media_attachments_iframe/#{att.id}?embedded=true"
    expect(links.last["href"]).to eq "/courses/#{@copy_to.id}/files/#{att.id}/preview"
  end

  it "translates new RCE media iframes on import" do
    att = Attachment.create!(filename: "video.mp4",
                             uploaded_data: StringIO.new("stuff"),
                             folder: Folder.root_folders(@copy_to).first,
                             context: @copy_to)
    att.migration_id = "stuff"
    att.content_type = "video/mp4"
    att.save!

    path = CGI.escape(att.full_path)
    body = %(<p>WHAT<iframe style="width: 400px; height: 225px; display: inline-block;" title="Video player for video.mp4" data-media-type="video" src="%24IMS-CC-FILEBASE%24/#{path}" allowfullscreen="allowfullscreen" allow="fullscreen" data-media-id="m-old-mediaid"></iframe></p>)

    hash = {
      migration_id: "mig",
      title: "title",
      text: body
    }.with_indifferent_access

    media_id = "m_new-media-id"
    att_to = @copy_to.attachments.find_by(filename: att.filename)
    att_to.update(media_entry_id: media_id)

    @migration.attachment_path_id_lookup = { att.full_path => att.migration_id }
    Importers::WikiPageImporter.import_from_migration(hash, @copy_to, @migration)
    @migration.resolve_content_links!

    page_2 = @copy_to.wiki_pages.where(migration_id: hash[:migration_id]).first
    expect(page_2.body).to include "</iframe>"
    frame = Nokogiri::HTML5.fragment(page_2.body).at_css("iframe")
    expect(frame["src"]).to eq "/media_attachments_iframe/#{att_to.id}?embedded=true&type=video"
  end

  it "translates media sources on import" do
    att = Attachment.create!(filename: "video.mp4",
                             uploaded_data: StringIO.new("stuff"),
                             folder: Folder.root_folders(@copy_to).first,
                             context: @copy_to)
    att.migration_id = "stuff"
    att.content_type = "video/mp4"
    att.save!

    path = CGI.escape(att.full_path)
    body = %(<p>WHAT<video style="width: 400px; height: 225px; display: inline-block;" title="Video player for video.mp4" data-media-type="video" allowfullscreen="allowfullscreen" allow="fullscreen" data-media-id="m-old-mediaid"><source src="%24IMS-CC-FILEBASE%24/#{path}" data-media-type="video" data-media-id="m-old-mediaid"></video></p>)

    hash = {
      migration_id: "mig",
      title: "title",
      text: body
    }.with_indifferent_access

    media_id = "m_new-media-id"
    att_to = @copy_to.attachments.find_by(filename: att.filename)
    att_to.update(media_entry_id: media_id)

    @migration.attachment_path_id_lookup = { att.full_path => att.migration_id }
    Importers::WikiPageImporter.import_from_migration(hash, @copy_to, @migration)
    @migration.resolve_content_links!

    page_2 = @copy_to.wiki_pages.where(migration_id: hash[:migration_id]).first
    expect(page_2.body).to include "</iframe>"
    frame = Nokogiri::HTML5.fragment(page_2.body).at_css("iframe")
    expect(frame["src"]).to eq "/media_attachments_iframe/#{att_to.id}?embedded=true&type=video"
  end

  context "Wiki page importing" do
    before do
      # make sure that the wiki page we're linking to in the test below exists
      @page = @copy_from.wiki_pages.create!(title: "assignments", body: "ohai")
      @copy_to.wiki_pages.create!(title: "assignments", body: "ohai")
      @mod = @copy_from.context_modules.create!(name: "some module")
      @mod2 = @copy_to.context_modules.create(name: "some module")
      @mod2.migration_id = CC::CCHelper.create_key(@mod)
      @mod2.save!
      # Create files for the wiki text to reference
      from_root = Folder.root_folders(@copy_from).first
      from_dir = Folder.create!(name: "sub & folder", parent_folder: from_root, context: @copy_from)
      from_att = Attachment.create!(filename: "picture+%2B+cropped.png", display_name: "picture + cropped.png", uploaded_data: StringIO.new("pretend .png data"), folder: from_dir, context: @copy_from)

      to_root = Folder.root_folders(@copy_to).first
      to_dir = Folder.create!(name: "sub & folder", parent_folder: to_root, context: @copy_to)
      @to_att = Attachment.create!(filename: "picture+%2B+cropped.png", display_name: "picture + cropped.png", uploaded_data: StringIO.new("pretend .png data"), folder: to_dir, context: @copy_to)
      @to_att.migration_id = CC::CCHelper.create_key(from_att)
      @to_att.save
      path = @to_att.full_display_path.gsub("course files/", "")
      @migration.attachment_path_id_lookup = { path => @to_att.migration_id }

      @body_with_link = <<~HTML.strip
        <p>Watup? <strong>eh?</strong>
          <a href="/courses/%{c}/assignments">Assignments</a>
          <a href="/courses/%{c}/file_contents/course%%20files/tbe_banner.jpg">Some file</a>
          <a href="/courses/%{c}/pages/#{CC::CCHelper.create_key(@page)}">Assignments wiki link</a>
          <a href="/courses/%{c}/modules">Modules</a>
          <a href="/courses/%{c}/modules/%{m}">some module</a>
          <img src="/courses/%{c}/files/%{a}/preview" alt="picture.png" />
        </p>
        <div>
          <div><img src="http://www.instructure.com/images/header-logo.png"></div>
          <div><img src="http://www.instructure.com/images/header-logo.png"></div>
        </div>
      HTML
      @page = @copy_from.wiki_pages.create!(title: "some page", editing_roles: "teachers", notify_of_update: true, updating_user: @user)
      @page.body = format(@body_with_link, c: @copy_from.id, m: @mod.id, a: from_att.id)
      @page.workflow_state = "unpublished"
      @copy_from.save!

      # export to html file
      @migration_id = CC::CCHelper.create_key(@page)
      @meta_fields = { identifier: @migration_id }
      @meta_fields[:editing_roles] = @page.editing_roles
      @meta_fields[:notify_of_update] = @page.notify_of_update
      @meta_fields[:workflow_state] = @page.workflow_state
    end

    it "works with the precise_link_replacements FF OFF" do
      Account.site_admin.disable_feature! :precise_link_replacements
      exported_html = CC::CCHelper::HtmlContentExporter.new(@copy_from, @from_teacher).html_page(@page.body, @page.title, @meta_fields)
      # convert to json
      doc = Nokogiri::HTML5(exported_html)
      hash = @converter.convert_wiki(doc, "some-page")
      hash = hash.with_indifferent_access
      # import into new course
      Importers::WikiPageImporter.process_migration({ "wikis" => [hash, nil] }, @migration)
      @migration.resolve_content_links!

      expect(ErrorReport.last.message).to match(/nil wiki/)

      page_2 = @copy_to.wiki_pages.where(migration_id: @migration_id).first
      expect(page_2.title).to eq @page.title
      expect(page_2.url).to eq @page.url
      expect(page_2.editing_roles).to eq @page.editing_roles
      expect(page_2.notify_of_update).to eq @page.notify_of_update
      expect(page_2.body).to eq(format(@body_with_link, c: @copy_to.id, m: @mod2.id, a: @to_att.id).gsub(%r{png" />}, 'png">'))
      expect(page_2.unpublished?).to be true
    end

    it "works with the precise_link_replacements FF ON" do
      Account.site_admin.enable_feature! :precise_link_replacements
      exported_html = CC::CCHelper::HtmlContentExporter.new(@copy_from, @from_teacher).html_page(@page.body, @page.title, @meta_fields)
      # convert to json
      doc = Nokogiri::HTML5(exported_html)
      hash = @converter.convert_wiki(doc, "some-page")
      hash = hash.with_indifferent_access
      # import into new course
      Importers::WikiPageImporter.process_migration({ "wikis" => [hash, nil] }, @migration)
      @migration.resolve_content_links!

      expect(ErrorReport.last.message).to match(/nil wiki/)

      page_2 = @copy_to.wiki_pages.where(migration_id: @migration_id).first
      expect(page_2.title).to eq @page.title
      expect(page_2.url).to eq @page.url
      expect(page_2.editing_roles).to eq @page.editing_roles
      expect(page_2.notify_of_update).to eq @page.notify_of_update
      expect(page_2.body).to eq(format(@body_with_link, c: @copy_to.id, m: @mod2.id, a: @to_att.id).gsub(%r{png" />}, 'png">'))
      expect(page_2.unpublished?).to be true
    end

  end

  it "imports assignments" do
    allow(PluginSetting).to receive(:settings_for_plugin).and_return({ "lock_at" => "yes",
                                                                       "assignment_group" => "yes",
                                                                       "title" => "yes",
                                                                       "assignment_group_id" => "yes",
                                                                       "submission_types" => "yes",
                                                                       "points_possible" => "yes",
                                                                       "description" => "yes",
                                                                       "grading_type" => "yes" })

    body_with_link = <<~HTML.strip
      <p>Watup? <strong>eh?</strong><a href="/courses/%s/assignments">Assignments</a></p>
      <div>
        <div><img src="http://www.instructure.com/images/header-logo.png"></div>
        <div><img src="http://www.instructure.com/images/header-logo.png"></div>
      </div>
    HTML

    asmnt = @copy_from.assignments.new
    asmnt.title = "Nothing Assignment"
    asmnt.description = body_with_link % @copy_from.id
    asmnt.points_possible = 9.8
    asmnt.assignment_group = @copy_from.assignment_groups.where(name: "Whatever").first_or_create
    asmnt.allowed_extensions = ["doc", "odt"]
    asmnt.unlock_at = 1.day.from_now
    asmnt.submission_types = "online_upload,online_text_entry,online_url"
    asmnt.grading_type = "points"
    asmnt.due_at = 1.week.from_now
    asmnt.all_day_date = 1.week.from_now
    asmnt.freeze_on_copy = true
    asmnt.time_zone_edited = "Mountain Time (US & Canada)"
    asmnt.save!

    # export to xml/html
    migration_id = CC::CCHelper.create_key(asmnt)
    builder = Builder::XmlMarkup.new(indent: 2)
    builder.assignment("identifier" => migration_id) { |a| CC::AssignmentResources.create_canvas_assignment(a, asmnt) }
    html = CC::CCHelper::HtmlContentExporter.new(@copy_from, @from_teacher).html_page(asmnt.description, "Assignment: " + asmnt.title)
    # convert to json
    meta_doc = Nokogiri::XML(builder.target!)
    html_doc = Nokogiri::HTML5(html)
    hash = @converter.parse_canvas_assignment_data(meta_doc, html_doc)
    hash = hash.with_indifferent_access
    # import
    Importers::AssignmentImporter.import_from_migration(hash, @copy_to, @migration)

    asmnt_2 = @copy_to.assignments.where(migration_id:).first
    expect(asmnt_2.title).to eq asmnt.title
    expect(asmnt_2.description).to eq(body_with_link % @copy_to.id)
    expect(asmnt_2.points_possible).to eq asmnt.points_possible
    expect(asmnt_2.allowed_extensions).to eq asmnt.allowed_extensions
    expect(asmnt_2.submission_types).to eq asmnt.submission_types
    expect(asmnt_2.grading_type).to eq asmnt.grading_type
    expect(asmnt_2.unlock_at.to_i).to eq asmnt.unlock_at.to_i
    expect(asmnt_2.due_at.to_i).to eq asmnt.due_at.to_i
    expect(asmnt_2.all_day_date).to eq asmnt.all_day_date
    expect(asmnt_2.freeze_on_copy).to be true
    expect(asmnt_2.copied).to be true
    expect(asmnt_2.time_zone_edited).to eq asmnt.time_zone_edited
  end

  it "imports quizzes into correct assignment group" do
    quiz_hash = { "lock_at" => nil,
                  "questions" => [],
                  "title" => "Assignment Quiz",
                  "available" => true,
                  "assignment" =>
                         { "position" => 2,
                           "rubric_migration_id" => nil,
                           "title" => "Assignment Quiz",
                           "grading_standard_migration_id" => nil,
                           "migration_id" => "i0c012cbae54b972138520466e557f5e4",
                           "quiz_migration_id" => "ie3d8f8adfad423eb225229c539cdc450",
                           "points_possible" => 0,
                           "all_day_date" => 1_305_698_400_000,
                           "submission_types" => "online_quiz",
                           "assignment_group_migration_id" => "i713e960ab2685259505efeb08cd48a1d",
                           "grading_type" => "points",
                           "due_at" => 1_305_805_680_000,
                           "all_day" => false },
                  "migration_id" => "ie3d8f8adfad423eb225229c539cdc450",
                  "question_count" => 19,
                  "scoring_policy" => "keep_highest",
                  "shuffle_answers" => true,
                  "quiz_name" => "Assignment Quiz",
                  "unlock_at" => nil,
                  "quiz_type" => "assignment",
                  "points_possible" => 0,
                  "description" => "",
                  "assignment_group_migration_id" => "i713e960ab2685259505efeb08cd48a1d",
                  "time_limit" => nil,
                  "allowed_attempts" => -1,
                  "due_at" => 1_305_805_680_000,
                  "could_be_locked" => true,
                  "anonymous_submissions" => false,
                  "show_correct_answers" => true }

    # have assignment group ready:
    @copy_to.assignment_groups.where(name: "Distractor").first_or_create
    ag = @copy_to.assignment_groups.new
    ag.name = "Stupid Group"
    ag.migration_id = "i713e960ab2685259505efeb08cd48a1d"
    ag.save!

    Importers::QuizImporter.import_from_migration(quiz_hash, @copy_to, @migration, {})
    q = @copy_to.quizzes.where(migration_id: "ie3d8f8adfad423eb225229c539cdc450").first
    a = q.assignment
    expect(a.assignment_group.id).to eq ag.id
    expect(q.assignment_group_id).to eq ag.id
  end

  it "imports quizzes' assignment from a migration id" do
    assignment = @copy_from.assignments.build
    assignment.title = "Don't care"
    assignment.points_possible = 13.37
    assignment.due_at = 1.week.from_now
    assignment.migration_id = "hurpdurp"
    assignment.save

    quiz_hash = {
      "lock_at" => nil,
      "questions" => [],
      "title" => "Assignment Quiz",
      "available" => true,
      "assignment_migration_id" => "assignmentmigrationid",
      "migration_id" => "quizmigrationid",
      "question_count" => 19,
      "scoring_policy" => "keep_highest",
      "shuffle_answers" => true,
      "quiz_name" => "Assignment Quiz",
      "unlock_at" => nil,
      "quiz_type" => "assignment",
      "points_possible" => 0,
      "description" => "",
      "time_limit" => nil,
      "allowed_attempts" => -1,
      "due_at" => 1_305_805_680_000,
      "could_be_locked" => true,
      "anonymous_submissions" => false,
      "show_correct_answers" => true
    }.with_indifferent_access

    assignment_hash = {
      "position" => 2,
      "rubric_migration_id" => nil,
      "title" => "Assignment Quiz",
      "grading_standard_migration_id" => nil,
      "migration_id" => "assignmentmigrationid",
      "points_possible" => 0,
      "all_day_date" => 1_305_698_400_000,
      "grading_type" => "points",
      "due_at" => 1_305_805_680_000,
      "all_day" => false
    }.with_indifferent_access

    data = { "assignments" => [assignment_hash], "assessments" => { "assessments" => [quiz_hash] } }

    @migration.copy_options = { everything: "1" }
    Importers::CourseContentImporter.import_content(@copy_to, data, nil, @migration)

    q = @copy_to.quizzes.where(migration_id: "quizmigrationid").first
    a = @copy_to.assignments.where(migration_id: "assignmentmigrationid").first

    expect(q.assignment_id).to eq a.id
    expect(a.submission_types).to eq "online_quiz"
  end

  it "converts media tracks" do
    doc = Nokogiri::XML(<<~XML)
      <?xml version="1.0" encoding="UTF-8"?>
      <media_tracks xmlns="http://canvas.instructure.com/xsd/cccv1p0" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:schemaLocation="http://canvas.instructure.com/xsd/cccv1p0 http://canvas.instructure.com/xsd/cccv1p0.xsd">
        <media identifierref="xyz">
          <track kind="subtitles" locale="en" identifierref="abc"/>
          <track kind="subtitles" locale="tlh" identifierref="def"/>
        </media>
      </media_tracks>
    XML
    expect(@converter.convert_media_tracks(doc)).to eql({
                                                          "xyz" => [{ "content" => "", "migration_id" => "abc", "kind" => "subtitles", "locale" => "en" },
                                                                    { "content" => "", "migration_id" => "def", "kind" => "subtitles", "locale" => "tlh" }]
                                                        })
  end

  it "imports media tracks" do
    media_id = "0_deadbeef"
    media_objects_folder = Folder.create! context: @copy_to, name: CC::CCHelper::MEDIA_OBJECTS_FOLDER, parent_folder: Folder.root_folders(@course).first
    media_file = @copy_to.attachments.create(folder: media_objects_folder, filename: "media.flv", media_entry_id: media_id, uploaded_data: StringIO.new("pretend this is a media file"))
    media_file.migration_id = "xyz"
    media_file.save!
    mo = MediaObject.new
    mo.attachment = media_file
    mo.media_id = media_id
    mo.save!
    track_file1 = @copy_to.attachments.create(folder: media_objects_folder, filename: "media.flv.en.subtitles", uploaded_data: StringIO.new("pretend this is a track file"))
    track_file1.migration_id = "abc"
    track_file1.save!
    track_file2 = @copy_to.attachments.create(folder: media_objects_folder, filename: "media.flv.tlh.subtitles", uploaded_data: StringIO.new("Qapla'"))
    track_file2.migration_id = "def"
    track_file2.save!
    bad_track_file = @copy_to.attachments.create!(folder: media_objects_folder, filename: "media.flv.bad.subtitles", uploaded_data: StringIO.new("<tt xml>"), content_type: "text/plain")
    bad_track_file.migration_id = "ghi"
    bad_track_file.save!
    data = {
      "media_tracks" => {
        "xyz" => [{ "migration_id" => "abc", "kind" => "subtitles", "locale" => "en" },
                  { "migration_id" => "def", "kind" => "subtitles", "locale" => "tlh" },
                  { "migration_id" => "ghi", "kind" => "subtitles", "locale" => "bad" }]
      }
    }.with_indifferent_access

    allow(@migration).to receive(:canvas_import?).and_return(true)
    @migration.migration_settings[:migration_ids_to_import] = { copy: { "everything" => 1 } }
    Importers::CourseContentImporter.import_content(@copy_to, data, nil, @migration)

    expect(mo.media_tracks.where(locale: "en").first.content).to eql("pretend this is a track file")
    expect(mo.media_tracks.where(locale: "tlh").first.content).to eql("Qapla'")
    expect(mo.media_tracks.where(locale: "bad").first).to be_nil

    expect(@migration.migration_issues.map(&:description)).to include "Subtitles (bad) could not be imported for media.flv"

    expect(@copy_to.attachments.where(migration_id: "abc").first).to be_deleted
    expect(@copy_to.attachments.where(migration_id: "def").first).to be_deleted
    expect(@copy_to.attachments.where(migration_id: "ghi").first).to be_deleted
  end

  context "warnings for missing links in imported html" do
    it "adds warnings for assessment questions" do
      data = {
        "assessment_questions" => {
          "assessment_questions" => [{
            "answers" => [],
            "correct_comments" => "",
            "incorrect_comments" => "",
            "question_text" => "<a href='/badlink/toabadplace'>mwhahaha</a>",
            "question_name" => "Question",
            "migration_id" => "i340ed54b48e0de110bda151e00a3bbfd",
            "question_bank_name" => "Imported Questions",
            "question_bank_id" => "i00cddcedde037ed59771ba680d2c00da",
            "question_type" => "essay_question"
          }]
        }
      }.with_indifferent_access

      @migration.migration_settings[:migration_ids_to_import] = { copy: { "everything" => 1 } }
      Importers::CourseContentImporter.import_content(@copy_to, data, nil, @migration)

      bank = @copy_to.assessment_question_banks.first
      question = @copy_to.assessment_questions.first

      expect(@migration.migration_issues.count).to eq 1
      warning = @migration.migration_issues.first
      expect(warning.issue_type).to eq "warning"
      expect(warning.description.start_with?("Missing links found in imported content")).to be true
      expect(warning.fix_issue_html_url).to eq "/courses/#{@copy_to.id}/question_banks/#{bank.id}#question_#{question.id}_question_text"
      expect(warning.error_message).to include("question_text")
    end

    it "adds warnings for assignments" do
      data = {
        "assignments" => [{
          "position" => 2,
          "rubric_migration_id" => nil,
          "title" => "Assignment Quiz",
          "grading_standard_migration_id" => nil,
          "migration_id" => "assignmentmigrationid",
          "points_possible" => 0,
          "all_day_date" => 1_305_698_400_000,
          "grading_type" => "points",
          "due_at" => 1_305_805_680_000,
          "all_day" => false,
          "description" => "<a href='wiki_page_migration_id=notarealid'>hooray for bad links</a>"
        }]
      }.with_indifferent_access

      @migration.migration_settings[:migration_ids_to_import] = { copy: { "everything" => 1 } }
      Importers::CourseContentImporter.import_content(@copy_to, data, nil, @migration)

      a = @copy_to.assignments.first

      expect(@migration.migration_issues.count).to eq 1
      warning = @migration.migration_issues.first
      expect(warning.issue_type).to eq "warning"
      expect(warning.description.start_with?("Missing links found in imported content")).to be true
      expect(warning.fix_issue_html_url).to eq "/courses/#{@copy_to.id}/assignments/#{a.id}"
      expect(warning.error_message).to include("description")
    end


    it "adds warnings for course syllabus" do
      data = {
        "course" => {
          "syllabus_body" => "<a href='%24CANVAS_COURSE_REFERENCE%24/modules/items/9001'>moar bad links? nooo</a>"
        }
      }.with_indifferent_access

      @migration.migration_settings[:migration_ids_to_import] = { copy: { "everything" => 1 } }
      Importers::CourseContentImporter.import_content(@copy_to, data, nil, @migration)

      expect(@migration.migration_issues.count).to eq 1
      warning = @migration.migration_issues.first
      expect(warning.issue_type).to eq "warning"
      expect(warning.description.start_with?("Missing links found in imported content")).to be true
      expect(warning.fix_issue_html_url).to eq "/courses/#{@copy_to.id}/assignments/syllabus"
    end

    it "adds warnings for quizzes" do
      data = {
        "assessments" => {
          "assessments" => [{
            "questions" => [],
            "quiz_type" => "assignment",
            "question_count" => 1,
            "title" => "Week 1 - Activity 4 Quiz",
            "quiz_name" => "Week 1 - Activity 4 Quiz",
            "migration_id" => "i18b97d4d9de02036d8b8861645c5f8ec",
            "allowed_attempts" => -1,
            "description" => "<img src='$IMS_CC_FILEBASE$/somethingthatdoesntexist'/>",
            "scoring_policy" => "keep_highest",
            "assignment_group_migration_id" => "ia517adfdd9051a85ec5cfb1c57b9b853",
            "points_possible" => 1,
            "lock_at" => 1_360_825_140_000,
            "unlock_at" => 1_359_615_600_000,
            "due_at" => 1_360_220_340_000,
            "anonymous_submissions" => false,
            "show_correct_answers" => false,
            "shuffle_answers" => false,
            "available" => true,
            "cant_go_back" => false,
            "one_question_at_a_time" => false
          }]
        }
      }.with_indifferent_access

      @migration.migration_settings[:migration_ids_to_import] = { copy: { "everything" => 1 } }
      Importers::CourseContentImporter.import_content(@copy_to, data, nil, @migration)

      quiz = @copy_to.quizzes.first

      expect(@migration.migration_issues.count).to eq 1
      warning = @migration.migration_issues.first
      expect(warning.issue_type).to eq "warning"
      expect(warning.description.start_with?("Missing links found in imported content")).to be true
      expect(warning.fix_issue_html_url).to eq "/courses/#{@copy_to.id}/quizzes/#{quiz.id}"
    end

    it "adds warnings for quiz questions" do
      data = {
        "assessments" => {
          "assessments" => [{
            "questions" => [{
              "answers" => [],
              "correct_comments" => "",
              "incorrect_comments" => "",
              "question_text" => "<a href='/badlink/toabadplace'>mwhahaha</a>",
              "question_name" => "Question",
              "migration_id" => "i340ed54b48e0de110bda151e00a3bbfd",
              "question_type" => "essay_question"
            }],
            "quiz_type" => "assignment",
            "question_count" => 1,
            "title" => "Week 1 - Activity 4 Quiz",
            "quiz_name" => "Week 1 - Activity 4 Quiz",
            "migration_id" => "i18b97d4d9de02036d8b8861645c5f8ec",
            "allowed_attempts" => -1,
            "description" => "description",
            "scoring_policy" => "keep_highest",
            "assignment_group_migration_id" => "ia517adfdd9051a85ec5cfb1c57b9b853",
            "points_possible" => 1,
            "lock_at" => 1_360_825_140_000,
            "unlock_at" => 1_359_615_600_000,
            "due_at" => 1_360_220_340_000,
            "anonymous_submissions" => false,
            "show_correct_answers" => false,
            "shuffle_answers" => false,
            "available" => true,
            "cant_go_back" => false,
            "one_question_at_a_time" => false
          }]
        }
      }.with_indifferent_access

      @migration.migration_settings[:migration_ids_to_import] = { copy: { "all_quizzes" => 1 } }
      Importers::CourseContentImporter.import_content(@copy_to, data, nil, @migration)

      quiz = @copy_to.quizzes.first

      expect(@migration.migration_issues.count).to eq 1
      warning = @migration.migration_issues.first
      expect(warning.issue_type).to eq "warning"
      expect(warning.description.start_with?("Missing links found in imported content")).to be true
      expect(warning.fix_issue_html_url).to eq "/courses/#{@copy_to.id}/quizzes/#{quiz.id}/edit"
    end

    it "adds warnings for wiki pages" do
      data = {
        "wikis" => [{
          "title" => "Credit Options",
          "migration_id" => "i642b8969dbfa332fd96ec9029e96156a",
          "editing_roles" => "teachers",
          "hide_from_students" => false,
          "notify_of_update" => false,
          "text" => "<img src='/cantthinkofanothertypeofbadlinkohwell' />",
          "url_name" => "credit-options"
        }]
      }.with_indifferent_access

      @migration.migration_settings[:migration_ids_to_import] = { copy: { "everything" => 1 } }
      Importers::CourseContentImporter.import_content(@copy_to, data, nil, @migration)

      wiki = @copy_to.wiki_pages.where(migration_id: "i642b8969dbfa332fd96ec9029e96156a").first
      expect(@migration.migration_issues.count).to eq 1
      warning = @migration.migration_issues.first
      expect(warning.issue_type).to eq "warning"
      expect(warning.description.start_with?("Missing links found in imported content")).to be true
      expect(warning.fix_issue_html_url).to eq "/courses/#{@copy_to.id}/pages/#{wiki.url}"
      expect(warning.error_message).to include("body")
    end
  end

  describe "cc assignment extensions" do
    before(:once) do
      archive_file_path = File.join(File.dirname(__FILE__) + "/../../../fixtures/migration/cc_assignment_extension.zip")
      unzipped_file_path = create_temp_dir!
      converter = CC::Importer::Canvas::Converter.new(export_archive_path: archive_file_path, course_name: "oi", base_download_dir: unzipped_file_path)
      converter.export
      @course_data = converter.course.with_indifferent_access
    end

    before do
      @migration.migration_type = "canvas_cartridge_importer"
      @migration.migration_settings[:migration_ids_to_import] = { copy: {} }
      Importers::CourseContentImporter.import_content(@course, @course_data, nil, @migration)
    end

    it "parses canvas data from cc extension" do
      expect(@migration.migration_issues.count).to eq 0

      att = @course.attachments.where(migration_id: "ieee173de6109d169c627d07bedae0595").first

      # see common_cartridge_converter_spec
      # should get all the cc assignments
      expect(@course.assignments.count).to eq 3
      assignment1 = @course.assignments.where(migration_id: "icd613a5039d9a1539e100058efe44242").first
      expect(assignment1.grading_type).to eq "pass_fail"
      expect(assignment1.points_possible).to eq 20
      expect(assignment1.description).to include("<img src=\"/courses/#{@course.id}/files/#{att.id}/preview\" alt=\"dana_small.png\">")
      expect(assignment1.submission_types).to eq "online_text_entry,online_url,media_recording,online_upload" # overridden

      assignment2 = @course.assignments.where(migration_id: "icd613a5039d9a1539e100058efe44242copy").first
      expect(assignment2.grading_type).to eq "points"
      expect(assignment2.points_possible).to eq 21
      expect(assignment2.description).to include("hi, the canvas meta stuff does not have submission types")
      expect(assignment2.submission_types).to eq "online_upload,online_text_entry,online_url"

      # and the canvas only one as well
      assignment3 = @course.assignments.where(migration_id: "ifb359e06083b6eb3a294a7ac2c69e451").first
      expect(assignment3.description).to include("This is left to all custom canvas stuff.")
      expect(assignment3.workflow_state).to eq "unpublished"
    end
  end

end
