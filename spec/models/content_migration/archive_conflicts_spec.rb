# frozen_string_literal: true

require_relative "course_copy_helper"

RSpec.describe ContentMigration, "course archive conflicts" do
  include_context "course copy"

  def import_data(**data)
    @cm.migration_type = "canvas_cartridge_importer"
    @cm.source_course = nil
    @cm.skip_job_progress = true
    @cm.migration_settings[:migration_ids_to_import] ||= { copy: { everything: true } }
    @cm.import!(@cm.prepare_data(data))
  end

  def add_file(course, contents)
    folder = Folder.root_folders(course).first.sub_folders.create!(context: course, name: "Resources")
    Attachment.create!(context: course, folder:, filename: "data.xlsx", uploaded_data: StringIO.new(contents))
  end

  it "reuses the empty default group on first import" do
    @copy_to.require_assignment_group
    group = @copy_to.assignment_groups.first!
    source = @copy_from.assignment_groups.create!(name: "Assignments", group_weight: 50)
    @copy_from.assignments.create!(title: "Round", assignment_group: source)

    run_export_and_import

    expect(@copy_to.assignment_groups.pluck(:id, :group_weight)).to eq([[group.id, 50]])
    expect(@copy_to.assignments.find_by!(title: "Round").assignment_group_id).to eq(group.id)
  end

  it "protects work in the default group" do
    group = @copy_to.assignment_groups.create!(name: "Assignments")
    @copy_to.assignments.create!(title: "Local", assignment_group: group)
    expect { import_data(assignment_groups: [{ migration_id: "g", title: "Assignments" }]) }
      .to raise_error(Canvas::Migration::Error, /Assignments/)
    expect(group.reload.migration_id).to be_nil
  end
  it "reports a renamed assignment and matching group before adding any files or changing grading" do
    group = @copy_from.assignment_groups.create!(name: "Round", group_weight: 75)
    task = @copy_from.assignments.create!(title: "Incoming", assignment_group: group)
    add_file(@copy_from, "spreadsheet")
    local = @copy_to.assignment_groups.create!(name: "Round", group_weight: 25)
    existing = @copy_to.assignments.create!(title: "Local edits", assignment_group: local, migration_id: mig_id(task))
    export = run_export
    @cm.migration_type = "canvas_cartridge_importer"
    @cm.source_course = nil
    @cm.attachment_id = export.attachment_id
    @cm.skip_job_progress = true
    @cm.set_default_settings
    CC::Importer::CCWorker.new.perform(@cm)

    expect(@cm.reload.workflow_state).to eq("failed")
    expect(@cm.migration_issues.pluck(:description).join).to include("Local edits", "Round")
    expect(@copy_to.attachments).to be_empty
    expect(@copy_to.assignments.pluck(:id, :title)).to eq([[existing.id, "Local edits"]])
    expect(local.reload.group_weight).to eq(25)
  end

  it "merges unrelated assignments and pages without replacing course settings or local work" do
    @copy_to.update!(default_view: "assignments", syllabus_body: "Keep these instructions")
    local = @copy_to.assignment_groups.create!(name: "Practice", group_weight: 20)
    existing = @copy_to.assignments.create!(title: "Warmup", assignment_group: local)
    group = @copy_from.assignment_groups.create!(name: "Final", group_weight: 80)
    @copy_from.assignments.create!(title: "Report", assignment_group: group)
    @copy_from.wiki_pages.create!(title: "Procedure", body: "Read the guide")

    run_export_and_import

    expect(@copy_to.default_view).to eq("assignments")
    expect(@copy_to.syllabus_body).to eq("Keep these instructions")
    expect(@copy_to.assignment_groups.order(:position).pluck(:name, :group_weight)).to eq([["Practice", 20], ["Final", 80]])
    expect(existing.reload.assignment_group).to eq(local)
    expect(@copy_to.assignments.find_by!(title: "Report").assignment_group.name).to eq("Final")
    expect(@copy_to.wiki_pages.find_by!(title: "Procedure").body).to include("Read the guide")
  end

  it "rejects file path, page slug and syllabus conflicts before modifying the destination" do
    file = add_file(@copy_to, "local bytes")
    page = @copy_to.wiki_pages.create!(title: "Instructions", body: "Local text")
    @copy_to.update!(syllabus_body: "Local syllabus")
    expect do
      import_data(file_map: { "f" => { migration_id: "f", path_name: "Resources/data.xlsx" } },
                  course: { syllabus_body: "Replacement" },
                  wikis: [{ migration_id: "p", title: "Different", url_name: page.url, text: "Replacement" }])
    end.to raise_error(Canvas::Migration::Error) { |error| expect(error.message).to include("Resources/data.xlsx", page.url, "Syllabus") }
    expect(file.reload.migration_id).to be_nil
    expect(page.reload.body).to eq("Local text")
    expect(@copy_to.reload.syllabus_body).to eq("Local syllabus")
  end

  it "ignores unselected collisions and preserves the original module order" do
    existing = @copy_to.context_modules.create!(name: "Local", migration_id: "old")
    original_position = existing.position
    @cm.copy_options = { context_modules: { "new" => true } }
    @cm.migration_ids_to_import = { copy: @cm.copy_options }
    import_data(modules: [{ migration_id: "old", title: "Replacement", position: 2 },
                          { migration_id: "new", title: "Addition", position: 1 }])
    expect(@copy_to.context_modules.order(:position).pluck(:name)).to eq(%w[Local Addition])
    expect(existing.reload.position).to eq(original_position)
  end

  it "rolls back earlier resources if a later module item fails to import" do
    expect do
      import_data(assignment_groups: [{ migration_id: "g", title: "New group" }],
                  modules: [{ migration_id: "m", title: "Lesson", items: [
                    { migration_id: "i", title: "Bad address", linked_resource_type: "ExternalUrl", url: "not a URL" }
                  ] }])
    end.to raise_error(Canvas::Migration::Error, /Import Error/)
    expect(@copy_to.assignment_groups.reload).to be_empty
    expect(@copy_to.context_modules.reload).to be_empty
  end

  it "rechecks permission for the destination before revealing conflicts or adding content" do
    course_with_teacher(active_all: true)
    @cm.user = @teacher
    @copy_to.context_modules.create!(name: "Private module")
    expect do
      import_data(modules: [{ migration_id: "m", title: "Private module" }],
                  assignment_groups: [{ migration_id: "g", title: "New group" }])
    end.to raise_error(Canvas::Migration::Error, /permission/)
    expect(@copy_to.assignment_groups.reload).to be_empty
  end
end
