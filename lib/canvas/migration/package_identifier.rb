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

module Canvas::Migration
  class UnsupportedPackage < Error; end

  class PackageIdentifier
    include Canvas::Migration::XMLHelper

    attr_reader :type, :converter

    COMMON_CARTRIDGE_REGEX = /IMS(?: Thin)? Common Cartridge/i
    UNSUPPORTED_BACKUP_FILES = %w[moodle.xml moodle_backup.xml AngelManifest.xml angelData.xml].freeze

    def initialize(archive)
      @archive = archive
    end

    def get_converter
      @type = identify_package
      @converter = find_converter
    end

    def identify_package
      if @archive.path.ends_with?("xml")
        return check_flat_xml_file
      end

      # A course backup can contain a secondary manifest. Never import only part of it.
      return :unknown if UNSUPPORTED_BACKUP_FILES.any? { |name| @archive.find_entry(name) }
      return :unknown unless @archive.find_entry("imsmanifest.xml")

      doc = create_xml_doc(@archive.read("imsmanifest.xml"))
      return :unknown unless COMMON_CARTRIDGE_REGEX.match?(get_node_val(doc, "metadata schema"))

      if doc.at_css(%(resources resource[href="#{CC::CCHelper::COURSE_SETTINGS_DIR}/#{CC::CCHelper::SYLLABUS}"] file[href="#{CC::CCHelper::COURSE_SETTINGS_DIR}/#{CC::CCHelper::COURSE_SETTINGS}"])) ||
         doc.at_css(%(resources resource[href="#{CC::CCHelper::COURSE_SETTINGS_DIR}/#{CC::CCHelper::CANVAS_EXPORT_FLAG}"]))
        return :canvas_cartridge
      end

      case get_node_val(doc, "metadata schemaversion")
      when "1.0.0" then :common_cartridge_1_0
      when "1.1.0" then :common_cartridge_1_1
      when "1.2.0" then :common_cartridge_1_2
      when "1.3.0" then :common_cartridge_1_3
      else :unknown
      end
    rescue
      # Not a valid archive file
      raise Canvas::Migration::Error,
            I18n.t(:package_error,
                   "Error identifying package type: %{error}",
                   error: $!.message),
            $!.backtrace
    end

    private

    # Common Cartridge 1.3 supports having just a single xml file
    # if it's not CC 1.3 then we don't know how to handle it
    def check_flat_xml_file
      doc = create_xml_doc(File.read(@archive.file))
      if get_node_val(doc, "metadata schema") =~ COMMON_CARTRIDGE_REGEX &&
         get_node_val(doc, "metadata schemaversion") == "1.3.0"
        :common_cartridge_1_3
      else
        :unknown
      end
    end

    def find_converter
      if (plugin = Canvas::Plugin.all_for_tag(:export_system).find { |p| p.settings[:provides] && p.settings[:provides][@type] })
        return plugin.settings[:provides][@type]
      end

      raise Canvas::Migration::UnsupportedPackage, I18n.t(:unsupported_package, "Unsupported content package")
    end
  end
end
