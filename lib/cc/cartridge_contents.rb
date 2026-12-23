# frozen_string_literal: true

module CC
  class CartridgeContents
    include CCHelper

    RESOURCE_TYPE = %r{\A(?:webcontent|associatedcontent/imscc_xmlv1p[0-3]/learning-application-resource|imsqti_xmlv1p2/imscc_xmlv1p[0-3]/(?:assessment|question-bank)|(?:imswl|imsdt|assignment)_xmlv1p[0-3])\z}
    PRIVATE_DATA = /\A(?:people|persons?|users?|students?|participants?|rosters?|enrollments?|submissions?|submission_comments?|quiz_submissions?|rubric_assessments?|assessment_results?|grades?|gradebook|credentials?|passwords?|secrets?|shared_secret|access_code|access_token|api_key|private_key|consumer_key|(?:sis_)?user_id|student_id|grader_id|pseudonyms?)\z/i
    PRIVATE_LINK = %r{(?:https?://|/)[^\s<>"']*?(?:\?|&(?:amp;)*)(?:verifier|access_token|api_key|x-amz-signature|x-amz-credential|awsaccesskeyid|signature)=|https?://[^\s/<>"']+:[^\s/<>"']+@}i
    PORTABLE_LINK = /(?:\$|%24)(?:IMS-CC-FILEBASE|WIKI_REFERENCE|CANVAS_OBJECT_REFERENCE)(?:\$|%24)\//i
    CANVAS_ROOTS = {
      COURSE_SETTINGS => "course", MODULE_META => "modules", RUBRICS => "rubrics",
      ASSIGNMENT_GROUPS => "assignmentGroups", FILES_META => "fileMeta",
      ASSIGNMENT_SETTINGS => "assignment", ASSESSMENT_META => "quiz"
    }.freeze

    def initialize(manifest, files)
      @files = files
      @identifiers = Set.new
      @references = Set.new
      @xml_resources = Set.new
      @quiz_resources = Set.new
      @canvas = files.include?("course_settings/canvas_export.txt") || files.include?("course_settings/course_settings.xml")
      @manifest = parse_xml(manifest)
    end

    def sealed?
      @manifest.xpath("//comment()").any? { |node| node.content.strip == CartridgeIntegrity::MARKER }
    end

    def validate!
      schema = @manifest.at_xpath("/manifest/metadata/schema")&.text
      version = @manifest.at_xpath("/manifest/metadata/schemaversion")&.text
      unless /\AIMS(?: Thin)? Common Cartridge\z/i.match?(schema) && %w[1.0.0 1.1.0 1.2.0 1.3.0].include?(version)
        raise Canvas::Migration::Error, I18n.t("Unsupported Common Cartridge format or version.")
      end

      @files.each do |name|
        next if name.start_with?("web_resources/", "__MACOSX/")

        if name.start_with?("external_content/") ||
           name.split("/").any? { |part| PRIVATE_DATA.match?(File.basename(part, ".*")) }
          reject_private!
        end
      end

      resources = @manifest.xpath("/manifest/resources/resource")
      if resources.empty? || resources.size != @manifest.xpath("//resource").size
        raise Canvas::Migration::Error, I18n.t("Missing or invalid cartridge resources.")
      end
      resources.each { |resource| validate_resource!(resource) }
      @manifest.xpath("//item[@identifierref] | //dependency | //variant").each do |node|
        unless @identifiers.include?(node["identifierref"])
          raise Canvas::Migration::Error, I18n.t("Missing cartridge resource reference.")
        end
      end
    end

    def document?(name)
      return true if @xml_resources.include?(name)
      return false if name.start_with?("web_resources/", "__MACOSX/")

      name.match?(/\.(?:xml|qti|html?|json)\z/i)
    end

    def validate_document!(name, data)
      if name.start_with?("#{ASSESSMENT_NON_CC_FOLDER}/") && name.end_with?(".json")
        NativeQuiz.invalid! unless NativeQuiz::PATH.match?(name)
        NativeQuiz.parse(data) { |value| validate_links!(value) }
        return
      end
      unless @xml_resources.include?(name) || name.match?(/\.(?:xml|qti)\z/i)
        validate_links!(data)
        return
      end
      # Older Canvas exporters wrote an empty placeholder when there were no captions.
      return if data.empty? && name == "course_settings/media_tracks.xml"

      doc = parse_xml(data)
      if (doc.root.name == "course" && %w[true 1].include?(doc.at_xpath("/course/enable_course_paces")&.text&.strip&.downcase)) ||
         (doc.root.name == "course_paces" && doc.at_xpath("/course_paces/course_pace"))
        raise Canvas::Migration::Error, I18n.t("Course pacing is not supported. Export the course with common assignment dates instead.")
      end
      expected = CANVAS_ROOTS[File.basename(name)]
      if expected && doc.root.name != expected
        raise Canvas::Migration::Error, I18n.t("Invalid cartridge resource document.")
      end
      if (name.start_with?("non_cc_assessments/") || @quiz_resources.include?(name)) && doc.root.name != "questestinterop"
        raise Canvas::Migration::Error, I18n.t("Invalid cartridge quiz document.")
      end

      doc.xpath("//assignment | //assignmentGroup | //rubric | //gradingStandard | //module").each do |node|
        @identifiers << node["identifier"] if node["identifier"]
      end
      doc.xpath("//assignment_group_identifierref | //rubric_identifierref | //quiz_identifierref | //grading_standard_identifierref | //grading_standard_identifier_ref | //image_identifier_ref | //banner_image_identifier_ref").each do |node|
        @references << node.text
      end
      doc.xpath("/modules/module/items/item").each do |item|
        next if %w[ContextModuleSubHeader ExternalUrl].include?(item.at_xpath("content_type")&.text)

        @references << item.at_xpath("identifierref")&.text
      end
    end

    def validate_references!
      unless @references.subset?(@identifiers)
        raise Canvas::Migration::Error, I18n.t("Missing cartridge content reference.")
      end
    end

    private

    def validate_resource!(resource)
      id = resource["identifier"]
      type = resource["type"]
      if id.blank? || id.include?("/") || id.include?("\\") || id == ".." || id == "." || !@identifiers.add?(id)
        raise Canvas::Migration::Error, I18n.t("Invalid or duplicate cartridge resource identifier.")
      end
      unless RESOURCE_TYPE.match?(type)
        raise Canvas::Migration::Error, I18n.t("Unsupported cartridge resource type.")
      end

      paths = resource.xpath("file").map { |file| file["href"] }
      paths.unshift(resource["href"]) if resource["href"]
      if paths.empty? && !resource.at_xpath("questestinterop | webLink | topic | assignment")
        raise Canvas::Migration::Error, I18n.t("Missing cartridge resource content.")
      end
      paths.each do |path|
        unless @files.include?(path)
          raise Canvas::Migration::Error, I18n.t("Missing cartridge resource file.")
        end
      end
      if paths.any? && type.start_with?("imsqti", "imswl", "imsdt", "assignment")
        @xml_resources << paths.first
        @quiz_resources << paths.first if type.start_with?("imsqti")
      end
    end

    def validate_links!(text)
      reject_private! if PRIVATE_LINK.match?(text)
      return unless @canvas && PORTABLE_LINK.match?(text)

      # Only exported attributes are references. Instructions can contain
      # examples as plain text, and a filename itself can contain '?' or '#'.
      Nokogiri::HTML.fragment(text, encoding: "UTF-8").xpath(".//@href | .//@src | .//@data").each do |attribute|
        url = URI::DEFAULT_PARSER.unescape(attribute.value)
        case url
        when %r{\A\$IMS-CC-FILEBASE\$/(.+)}
          path = "web_resources/#{$1}"
          next if @files.include?(path) || @files.include?(path.sub(/\?canvas_.*/, "")) || @files.include?(path.sub(/[?#].*/, ""))

          raise Canvas::Migration::Error, I18n.t("Missing embedded cartridge file.")
        when %r{\A\$(?:WIKI_REFERENCE|CANVAS_OBJECT_REFERENCE)\$/[^/]+/([^/?#]+)}
          @references << $1
        end
      end
    end

    def parse_xml(data)
      doc = Nokogiri::XML(data) { |config| config.strict.nonet }
      raise Canvas::Migration::Error, I18n.t("Cartridge XML cannot contain a DTD.") if doc.internal_subset

      doc.remove_namespaces!
      doc.traverse do |node|
        if node.element?
          reject_private! if PRIVATE_DATA.match?(node.name) || (node.name == "property" && PRIVATE_DATA.match?(node["name"]))
          node.attribute_nodes.each do |attribute|
            reject_private! if PRIVATE_DATA.match?(attribute.name) || PRIVATE_LINK.match?(attribute.value)
          end
        elsif node.text? || node.cdata?
          validate_links!(node.content)
        end
      end
      doc
    rescue Nokogiri::XML::SyntaxError
      raise Canvas::Migration::Error, I18n.t("Invalid cartridge XML.")
    end

    def reject_private!
      raise Canvas::Migration::Error, I18n.t("Cartridge contains private data, credentials, or environment-specific access links.")
    end
  end
end
