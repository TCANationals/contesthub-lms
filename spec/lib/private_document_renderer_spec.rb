# frozen_string_literal: true

require "zip"

describe PrivateDocumentRenderer do
  before(:once) { course_with_teacher(active_all: true) }

  def upload(filename, bytes)
    Attachment.create!(context: @course, filename:, content_type: Attachment.mimetype(filename), uploaded_data: StringIO.new(bytes))
  end

  def package(parts)
    Zip::OutputStream.write_buffer do |archive|
      parts.each do |path, xml|
        # Supplying the size avoids placeholder ZIP64 headers that LibreOffice
        # 7.3 cannot read. Do not change rubyzip's process-wide defaults.
        part = %(<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n#{xml})
        archive.put_next_entry(Zip::Entry.new("", path, size: part.bytesize))
        archive.write(part)
      end
    end.string
  end

  def relationship(kind, target)
    <<~XML
      <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        <Relationship Id="rId1" Type="#{kind}" Target="#{target}"/>
      </Relationships>
    XML
  end

  def content_types(overrides)
    <<~XML
      <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
        <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
        <Default Extension="xml" ContentType="application/xml"/>
        #{overrides.map { |path, type| %(<Override PartName="/#{path}" ContentType="#{type}"/>) }.join}
      </Types>
    XML
  end

  def synthetic_docx
    package(
      "[Content_Types].xml" => content_types("word/document.xml" => "application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"),
      "_rels/.rels" => relationship("http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument", "word/document.xml"),
      "word/document.xml" => <<~XML
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
          <w:body>
            <w:p><w:r><w:t>First sheet</w:t><w:br w:type="page"/><w:t>Second sheet</w:t></w:r></w:p>
          </w:body>
        </w:document>
      XML
    )
  end

  def synthetic_xlsx
    ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    package(
      "[Content_Types].xml" => content_types("xl/workbook.xml" => "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml",
                                            "xl/worksheets/sheet1.xml" => "application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"),
      "_rels/.rels" => relationship("#{rel}/officeDocument", "xl/workbook.xml"),
      "xl/workbook.xml" => <<~XML,
        <workbook xmlns="#{ns}" xmlns:r="#{rel}">
          <sheets><sheet name="Points" sheetId="1" r:id="rId1"/></sheets>
        </workbook>
      XML
      "xl/_rels/workbook.xml.rels" => relationship("#{rel}/worksheet", "worksheets/sheet1.xml"),
      "xl/worksheets/sheet1.xml" => <<~XML
        <worksheet xmlns="#{ns}"><sheetData>
          <row r="1"><c r="A1" t="inlineStr"><is><t>Score</t></is></c></row>
        </sheetData></worksheet>
      XML
    )
  end

  def synthetic_pptx
    ns = "http://schemas.openxmlformats.org/presentationml/2006/main"
    rel = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    package(
      "[Content_Types].xml" => content_types("ppt/presentation.xml" => "application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml",
                                            "ppt/slides/slide1.xml" => "application/vnd.openxmlformats-officedocument.presentationml.slide+xml"),
      "_rels/.rels" => relationship("#{rel}/officeDocument", "ppt/presentation.xml"),
      "ppt/presentation.xml" => <<~XML,
        <p:presentation xmlns:p="#{ns}" xmlns:r="#{rel}">
          <p:sldIdLst><p:sldId id="256" r:id="rId1"/></p:sldIdLst>
          <p:sldSz cx="9144000" cy="6858000"/>
          <p:notesSz cx="6858000" cy="9144000"/>
        </p:presentation>
      XML
      "ppt/_rels/presentation.xml.rels" => relationship("#{rel}/slide", "slides/slide1.xml"),
      "ppt/slides/slide1.xml" => <<~XML
        <p:sld xmlns:p="#{ns}" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
          <p:cSld><p:spTree>
            <p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>
            <p:grpSpPr/>
            <p:sp>
              <p:nvSpPr><p:cNvPr id="2" name="Title"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>
              <p:spPr><a:xfrm><a:off x="200000" y="200000"/><a:ext cx="6000000" cy="1000000"/></a:xfrm>
                <a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr>
              <p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:t>Presentation</a:t></a:r></a:p></p:txBody>
            </p:sp>
          </p:spTree></p:cSld>
        </p:sld>
      XML
    )
  end

  def synthetic_visio
    relationships = "http://schemas.microsoft.com/visio/2010/relationships"
    namespace = 'xmlns="http://schemas.microsoft.com/office/visio/2012/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'
    package(
      "[Content_Types].xml" => content_types("visio/document.xml" => "application/vnd.ms-visio.drawing.main+xml",
                                            "visio/pages/pages.xml" => "application/vnd.ms-visio.pages+xml",
                                            "visio/pages/page1.xml" => "application/vnd.ms-visio.page+xml"),
      "_rels/.rels" => relationship("#{relationships}/document", "visio/document.xml"),
      "visio/document.xml" => "<VisioDocument #{namespace}><DocumentSettings/></VisioDocument>",
      "visio/_rels/document.xml.rels" => relationship("#{relationships}/pages", "pages/pages.xml"),
      "visio/pages/pages.xml" => <<~XML,
        <Pages #{namespace}><Page ID="0" Name="Diagram">
          <PageSheet><Cell N="PageWidth" V="8"/><Cell N="PageHeight" V="10"/></PageSheet>
          <Rel r:id="rId1"/>
        </Page></Pages>
      XML
      "visio/pages/_rels/pages.xml.rels" => relationship("#{relationships}/page", "page1.xml"),
      "visio/pages/page1.xml" => <<~XML
        <PageContents #{namespace}>
          <Shapes><Shape ID="1" Type="Shape">
            <Cell N="PinX" V="4"/><Cell N="PinY" V="5"/>
            <Cell N="Width" V="4"/><Cell N="Height" V="2"/>
            <Cell N="LocPinX" V="2"/><Cell N="LocPinY" V="1"/>
            <Section N="Geometry" IX="0">
              <Row T="MoveTo" IX="1"><Cell N="X" V="0"/><Cell N="Y" V="0"/></Row>
              <Row T="LineTo" IX="2"><Cell N="X" V="4"/><Cell N="Y" V="2"/></Row>
            </Section>
            <Text>Diagram</Text>
          </Shape></Shapes>
        </PageContents>
      XML
    )
  end

  def synthetic_pdf
    stream = "BT /F1 16 Tf 40 100 Td (Sample page) Tj ET"
    objects = [
      "<< /Type /Catalog /Pages 2 0 R >>",
      "<< /Type /Pages /Count 1 /Kids [3 0 R] >>",
      "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 200] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
      "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
      "<< /Length #{stream.bytesize} >>\nstream\n#{stream}\nendstream"
    ]
    pdf = +"%PDF-1.4\n"
    offsets = objects.each_with_index.map do |object, index|
      offset = pdf.bytesize
      pdf << "#{index + 1} 0 obj\n#{object}\nendobj\n"
      format("%010d 00000 n \n", offset)
    end
    start = pdf.bytesize
    pdf << "xref\n0 6\n0000000000 65535 f \n#{offsets.join}trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n#{start}\n%%EOF\n"
  end

  it "renders the requested page of an Office upload and preserves its original bytes" do
    original = synthetic_docx
    attachment = upload("pages.docx", original)
    page = described_class.render(attachment, 2)
    expect(page.count).to eq 2
    expect(page.text).to include("Second sheet")
    expect(page.text).not_to include("First sheet")
    expect(Base64.strict_decode64(page.image)).to start_with("\x89PNG".b)
    expect(File.binread(attachment.full_filename)).to eq original
  end

  it "renders spreadsheet cells and presentation slides" do
    spreadsheet = described_class.render(upload("points.xlsx", synthetic_xlsx), 1)
    presentation = described_class.render(upload("slides.pptx", synthetic_pptx), 1)
    expect(spreadsheet.text).to include("Score")
    expect(presentation.text).to include("Presentation")
  end

  it "renders an uploaded Visio drawing locally" do
    page = described_class.render(upload("diagram.VSDX", synthetic_visio), 1)
    expect(page.count).to eq 1
    expect(page.text).to include("Diagram")
    expect(Base64.strict_decode64(page.image)).to start_with("\x89PNG".b)
  end

  it "rasterizes PDF input without exposing active PDF bytes" do
    page = described_class.render(upload("page.pdf", synthetic_pdf), 1)
    expect(page.text).to include("Sample page")
    expect(Base64.strict_decode64(page.image)).to start_with("\x89PNG".b)
  end

  it "allows annotation of a submitted PNG but does not interpret active documents as images" do
    pixel = Base64.strict_decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")
    page = described_class.render(upload("pixel.png", pixel), 1)
    expect(page.mime_type).to eq "image/png"
    expect(Base64.strict_decode64(page.image)).to eq pixel
    expect(described_class.render(upload("wrong.png", "<svg onload='alert(1)'/>"), 1)).to be_nil
  end

  it "refuses corrupt PDF data and unapproved formats" do
    expect(described_class.render(upload("wrong.pdf", "not a PDF"), 1)).to be_nil
    expect(described_class.render(upload("database.accdb", synthetic_pdf), 1)).to be_nil
  end
end
