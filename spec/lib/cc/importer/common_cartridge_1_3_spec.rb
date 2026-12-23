# frozen_string_literal: true

#
# Copyright (C) 2014 - present Instructure, Inc.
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

describe "Standard Common Cartridge importing" do
  context "in a cartridge" do
    before(:once) do
      archive_file_path = File.join(File.dirname(__FILE__) + "/../../../fixtures/migration/asmnt_example.zip")
      unzipped_file_path = create_temp_dir!
      converter = CC::Importer::Standard::Converter.new(export_archive_path: archive_file_path, course_name: "oi", base_download_dir: unzipped_file_path)
      converter.export
      @course_data = converter.course.with_indifferent_access
      @course_data["all_files_export"] ||= {}
      @course_data["all_files_export"]["file_path"] = @course_data["all_files_zip"]

      @course = course_factory
      @migration = ContentMigration.create(context: @course)
      @migration.migration_settings[:migration_ids_to_import] = { copy: {} }
      Importers::CourseContentImporter.import_content(@course, @course_data, nil, @migration)
    end

    it "imports assignments" do
      expect(@course.assignments.count).to eq 1
      a = @course.assignments.first
      expect(a.title).to eq "Cool Assignment"
      expect(a.points_possible).to eq 11
      att = @course.attachments.where(migration_id: "extensionresource1").first
      expect(a.description.delete("\n")).to eq "You should turn this in for points.<ul><li><a href=\"/courses/#{@course.id}/files/#{att.id}/preview\">common.html</a></li></ul>"
      a.submission_types = "online_upload,online_text_entry,online_url"
    end
  end

  def import_from_file(filename)
    archive_file_path = File.join(File.dirname(__FILE__) + "/../../../fixtures/migration/#{filename}")
    unzipped_file_path = create_temp_dir!
    @course = course_factory
    @migration = ContentMigration.create(context: @course)
    converter = CC::Importer::Standard::Converter.new(export_archive_path: archive_file_path,
                                                      course_name: "oi",
                                                      base_download_dir: unzipped_file_path,
                                                      content_migration: @migration)
    converter.convert
    @course_data = converter.course.with_indifferent_access

    @migration.migration_settings[:migration_ids_to_import] = { copy: {} }
    Importers::CourseContentImporter.import_content(@course, @course_data, nil, @migration)
  end

  context "in a flat file" do
    before(:once) do
      import_from_file("flat_imsmanifest.xml")
    end

    it "imports assignments" do
      expect(@course.assignments.count).to eq 1
      a = @course.assignments.first
      expect(a.title).to eq "Cool Assignment"
    end

    it "keeps the assignment and web link in order, without discussion or LTI items" do
      tags = @course.context_modules.first.content_tags
      expect(tags.map(&:content_type)).to eq(%w[Assignment ExternalUrl])
      expect(tags.last.url).to eq "http://www.open2.net/sciencetechnologynature/"
    end

    it "marks teacher role content as unpublished" do
      assignment, link = @course.context_modules.first.content_tags
      expect(assignment.content.workflow_state).to eq "unpublished"
      expect(link.workflow_state).to eq "unpublished"
    end

    it "marks teacher role webcontent as locked and hidden" do
      att = @course.attachments.where(migration_id: "Resource5").first
      expect(att.locked?).to be true
    end
  end

  context "variant support" do
    before(:once) do
      import_from_file("flat_imsmanifest_with_variants.xml")
    end

    it "imports supported variant" do
      expect(@course.assignments.where(migration_id: "Resource1")).to be_exists
      expect(@course.assignments.count).to eq 1
    end

    it "keeps the supported link when the preferred discussion is unavailable" do
      expect(@course.context_modules.first.content_tags[1].url).to eq "https://example.com/2"
    end

    it "resolves preferred variants through a chain and skips unsupported alternatives" do
      tags = @course.context_modules.first.content_tags
      expect(tags.map(&:content_type)).to eq(%w[Assignment ExternalUrl ExternalUrl ExternalUrl ExternalUrl])
      expect(tags.first.content.migration_id).to eq "Resource1"
      expect(tags[2].url).to eq "https://example.com/3"
      expect(tags[3].url).to eq "https://example.com/8"
    end

    it "resolves a circular reference to one of its links" do
      expect(@course.context_modules.first.content_tags.last.url).to match(%r{\Ahttps://example\.com/loop[12]\z})
    end
  end

  context "flat manifest with curriculum standards" do
    it "produces a warning" do
      import_from_file("flat_imsmanifest_with_curriculum.xml")
      issues = @migration.migration_issues.pluck(:description)
      expect(issues.any? { |i| i.include?("This package includes Curriculum Standards") }).to be_truthy
    end
  end

  it "warns and skips inline QTI assessments and banks" do
    import_from_file("cc_inline_qti.zip")
    expect(@migration.migration_issues.pluck(:description)).to include(/Embedded QTI quizzes and question banks were skipped/)
    expect(@course.quizzes).to be_empty
    expect(@course.assessment_question_banks).to be_empty
  end
end
