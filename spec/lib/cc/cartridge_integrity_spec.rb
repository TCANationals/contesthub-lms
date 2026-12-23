# frozen_string_literal: true

require_relative "../../spec_helper"

RSpec.describe CC::CartridgeIntegrity do
  around do |example|
    Dir.mktmpdir do |dir|
      @path = File.join(dir, "contest.imscc")
      @destination = File.join(dir, "extracted")
      Dir.mkdir(@destination)
      example.run
    end
  end

  let(:filename) { "web_resources/Contest example/資料.zip" }
  let(:payload) do
    Zip::OutputStream.write_buffer do |out|
      out.put_next_entry("example.py")
      out.write("print('example')")
    end.string
  end
  let(:manifest) do
    <<~XML
      <manifest identifier="test" xmlns="http://www.imsglobal.org/xsd/imsccv1p1/imscp_v1p1">
        <metadata><schema>IMS Common Cartridge</schema><schemaversion>1.1.0</schemaversion></metadata>
        <organizations><organization><item identifierref="resource"/></organization></organizations>
        <resources><resource identifier="resource" type="webcontent" href="#{filename}">
          <file href="#{filename}"/>
        </resource></resources>
      </manifest>
    XML
  end
  let(:files) { { "imsmanifest.xml" => manifest, filename => payload } }

  def write_zip(entries, seal: false)
    Zip::File.open(@path, create: true) do |zip|
      entries.each { |name, data| zip.get_output_stream(name) { |out| out.write(data) } }
      described_class.seal!(zip) if seal
    end
  end

  def extract
    described_class.extract!(@path, PackageRoot.new(@destination))
  end

  it "accepts an unsealed legacy cartridge with an opaque nested ZIP in a wrapping directory" do
    write_zip(files.transform_keys { |name| "wrapper/#{name}" })
    extract
    expect(File.binread(File.join(@destination, filename))).to eq(payload)
  end

  it "allows a generic CC manifest with unsupported embedded assessments through archive validation" do
    @path = Rails.root.join("spec/fixtures/migration/cc_inline_qti.zip").to_s
    extract
    xml = Nokogiri::XML(File.read(File.join(@destination, "imsmanifest.xml")))
    expect(xml.css("resource").map { |node| node["type"].split("/").last }).to contain_exactly("assessment", "question-bank")
  end

  it "seals a real Canvas export, excludes quiz credentials and validates its contents" do
    course_with_teacher(active_all: true)
    quiz = @course.quizzes.create!(title: "Example", access_code: "do-not-export", updating_user: @teacher)
    export = @course.content_exports.create!(user: @teacher, export_type: ContentExport::COMMON_CARTRIDGE)
    export.export(synchronous: true)
    expect(export.error_messages).to be_empty
    file = export.attachment.open
    @path = file.path
    extract
    Zip::File.open(file.path) do |zip|
      index = JSON.parse(zip.read(described_class::INDEX))
      expect(index["version"]).to eq(1)
      expect(index["files"].keys).to match_array(zip.entries.select(&:file?).map(&:name) - [described_class::INDEX])
      expect(index["files"]["imsmanifest.xml"]["sha256"]).to eq(Digest::SHA256.hexdigest(zip.read("imsmanifest.xml")))
      expect(zip.read("#{export.create_key(quiz)}/assessment_meta.xml")).not_to include("do-not-export")
    end
  ensure
    file&.close
  end

  context "when a sealed cartridge is repacked with valid ZIP CRCs" do
    before do
      files["imsmanifest.xml"] = "<!-- #{described_class::MARKER} -->\n#{manifest}"
      write_zip(files, seal: true)
    end

    it "rejects changed resource bytes even when the size is unchanged" do
      Zip::File.open(@path) { |zip| zip.get_output_stream(filename) { |out| out.write(payload.reverse) } }
      expect { extract }.to raise_error(Canvas::Migration::Error, /checksum/)
    end

    it "rejects additional files not in the index" do
      Zip::File.open(@path) { |zip| zip.get_output_stream("extra.txt") { |out| out.write("extra") } }
      expect { extract }.to raise_error(Canvas::Migration::Error, /checksum/)
    end

    it "does not downgrade a damaged ContestHub export to legacy" do
      Zip::File.open(@path) { |zip| zip.remove(described_class::INDEX) }
      expect { extract }.to raise_error(Canvas::Migration::Error, /Missing ContestHub/)
    end

    it "rejects a future version before conversion" do
      Zip::File.open(@path) { |zip| zip.get_output_stream(described_class::INDEX) { |out| out.write('{"version":99}') } }
      expect { extract }.to raise_error(Canvas::Migration::Error, /version/)
    end
  end

  it "rejects traversal without writing outside the extraction directory" do
    write_zip(files.merge("../outside" => "forbidden"))
    expect { extract }.to raise_error(Canvas::Migration::Error, /Unsafe/)
    expect(File.exist?(File.join(@destination, "..", "outside"))).to be(false)
  end

  it "rejects links, including ones referencing another cartridge file" do
    write_zip(files)
    path = File.join(File.dirname(@path), "link")
    File.symlink("imsmanifest.xml", path)
    Zip::File.open(@path) { |zip| zip.add("link", path) }
    expect { extract }.to raise_error(Canvas::Migration::Error, /entry type/)
  end

  it "rejects a duplicate entry that rubyzip's name lookup would hide" do
    write_zip(files.merge("other.txt" => "one", "extra.txt" => "two"))
    File.binwrite(@path, File.binread(@path).gsub("other.txt", "extra.txt"))
    expect { extract }.to raise_error(Canvas::Migration::Error, /Duplicate or corrupt/)
  end

  it "checks CRCs even without ContestHub metadata" do
    write_zip(files)
    data = File.binread(@path)
    offset = data.index("PK\x01\x02".b) + 16
    data.setbyte(offset, data.getbyte(offset) ^ 1)
    File.binwrite(@path, data)
    expect { extract }.to raise_error(Canvas::Migration::Error, /integrity/)
  end

  it "enforces the expanded size across individually valid files" do
    write_zip(files)
    stub_const("CC::CartridgeIntegrity::MAX_TOTAL", manifest.bytesize + payload.bytesize - 1)
    expect { extract }.to raise_error(Canvas::Migration::Error, /size limits/)
  end

  it "stops when the actual inflated bytes exceed the declared file size" do
    write_zip(files)
    data = File.binread(@path)
    offset = data.index("PK\x01\x02".b) + 24
    data[offset, 4] = [1].pack("V")
    File.binwrite(@path, data)
    expect { extract }.to raise_error(Canvas::Migration::Error, /size/)
    expect(File.size(File.join(@destination, "imsmanifest.xml"))).to eq(0)
  end

  it "rejects too many records before creating any extracted files" do
    write_zip(files)
    stub_const("CC::CartridgeIntegrity::MAX_ENTRIES", 1)
    expect { extract }.to raise_error(Canvas::Migration::Error, /Too many/)
    expect(Dir.empty?(@destination)).to be(true)
  end

  it "rejects an unsupported resource rather than silently importing the rest" do
    write_zip(files.merge("imsmanifest.xml" => manifest.sub("webcontent", "unsupported")))
    expect { extract }.to raise_error(Canvas::Migration::Error, /Unsupported cartridge resource/)
  end

  it "accepts legacy courses with pacing disabled and no schedules" do
    write_zip(files.merge("course_settings/course_settings.xml" => "<course><enable_course_paces>false</enable_course_paces></course>",
                          "course_settings/course_paces.xml" => "<course_paces/>"))
    extract
    expect(File.binread(File.join(@destination, filename))).to eq(payload)
  end

  it "rejects a paced course even if the schedule file is missing" do
    write_zip(files.merge("course_settings/course_settings.xml" => "<course><enable_course_paces>true</enable_course_paces></course>"))
    expect { extract }.to raise_error(Canvas::Migration::Error, /Course pacing is not supported/)
  end

  it "rejects a saved schedule even if the course setting is missing" do
    write_zip(files.merge("course_settings/course_paces.xml" => "<course_paces><course_pace/></course_paces>"))
    expect { extract }.to raise_error(Canvas::Migration::Error, /Course pacing is not supported/)
  end

  it "rejects a missing file in legacy content" do
    write_zip(files.except(filename))
    expect { extract }.to raise_error(Canvas::Migration::Error, /resource file/)
  end

  it "rejects an embedded file link even when the resource itself is missing from the manifest" do
    write_zip(files.merge("course_settings/canvas_export.txt" => "Canvas",
                          "wiki_content/page.html" => '<a href="$IMS-CC-FILEBASE$/missing.pdf">instructions</a>'))
    expect { extract }.to raise_error(Canvas::Migration::Error, /embedded cartridge file/)
  end

  it "resolves encoded Unicode filenames without following authored external links" do
    html = '<a href="$IMS-CC-FILEBASE$/Contest%20example/%E8%B3%87%E6%96%99.zip?canvas_download=1">file</a>' \
           '<a href="https://example.org/file">external</a>'
    write_zip(files.merge("course_settings/canvas_export.txt" => "Canvas", "wiki_content/page.html" => html))
    extract
    expect(File.binread(File.join(@destination, filename))).to eq(payload)
  end

  it "rejects missing organization targets" do
    files["imsmanifest.xml"] = manifest.sub('identifierref="resource"', 'identifierref="missing"')
    write_zip(files)
    expect { extract }.to raise_error(Canvas::Migration::Error, /resource reference/)
  end

  it "rejects dangling Canvas rubric references" do
    write_zip(files.merge("a/assignment_settings.xml" => "<assignment><rubric_identifierref>missing</rubric_identifierref></assignment>"))
    expect { extract }.to raise_error(Canvas::Migration::Error, /content reference/)
  end

  it "rejects an unsupported IMSCC schema version" do
    write_zip(files.merge("imsmanifest.xml" => manifest.sub("1.1.0", "9.0.0")))
    expect { extract }.to raise_error(Canvas::Migration::Error, /version/)
  end

  it "rejects private links even when escaped in native quiz JSON" do
    path = "non_cc_assessments/i#{'a' * 32}.json"
    question = { migration_id: "i#{'b' * 32}", question_type: "essay_question", answers: [],
                 question_text: '<img src="https://example.org/file?verifier=forbidden">' }
    payload = JSON.generate(questions: [question]).sub("verifier", '\u0076erifier')
    write_zip(files.merge(path => payload))
    expect { extract }.to raise_error(Canvas::Migration::Error, /private data/)
  end

  it "disallows DTDs in quiz data" do
    write_zip(files.merge("non_cc_assessments/q.xml.qti" => "<!DOCTYPE questestinterop><questestinterop/>"))
    expect { extract }.to raise_error(Canvas::Migration::Error, /DTD/)
  end

  {
    "course_settings/enrollments.csv" => "user,course",
    "course_settings/course_settings.xml" => "<course><submission><grade>42</grade></submission></course>",
    "q/assessment_meta.xml" => "<quiz><access_code>forbidden</access_code></quiz>",
    "non_cc_assessments/q.xml.qti" => '<questestinterop><mattext>https://example.org/file?verifier=forbidden</mattext></questestinterop>',
    "wiki_content/page.html" => '<a href="https://example.org/file?X-Amz-Signature=forbidden">file</a>'
  }.each do |path, data|
    it "rejects private content in #{path} on both input and output" do
      write_zip(files.merge(path => data))
      expect { extract }.to raise_error(Canvas::Migration::Error, /private data/)
      Zip::File.open(@path) do |zip|
        expect { described_class.seal!(zip) }.to raise_error(Canvas::Migration::Error, /private data/)
      end
    end
  end

  it "fails an immediate import before publishing intermediate data or changing an existing course" do
    course_with_teacher(active_all: true)
    page = @course.wiki_pages.create!(title: "Existing", body: "Keep me")
    write_zip(files.merge("submissions.json" => "[]"))
    cm = ContentMigration.create!(context: @course, user: @teacher, migration_type: "canvas_cartridge_importer",
                                  migration_settings: { import_immediately: true })
    File.open(@path, "rb") do |io|
      cm.attachment = Attachment.create!(context: cm, filename: "contest.imscc", uploaded_data: io)
      cm.save!
    end
    cm.reset_job_progress
    CC::Importer::CCWorker.new(cm.id).perform
    expect(cm.reload.workflow_state).to eq("failed")
    expect(cm.migration_issues.map(&:description).join).to include("private data")
    expect(cm.exported_attachment).to be_nil
    expect(page.reload.body).to eq("Keep me")
  end
end
