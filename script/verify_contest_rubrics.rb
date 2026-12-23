# frozen_string_literal: true

# Run with the private TCA cartridges outside the checkout. This exercises the
# actual cartridge reader and criterion writer without loading Rails or a DB.
require "active_support/core_ext/module/delegation"
require "active_support/core_ext/object/blank"
require "builder"
require "cgi"
require "zip"

module Canvas; end
require_relative "../lib/canvas/migration"
require_relative "../lib/canvas/migration/xml_helper"
require_relative "../lib/cc/cc_helper"
require_relative "../lib/cc/importer"
module CC::Importer::Canvas; end
require_relative "../lib/cc/importer/canvas/rubrics_converter"
require_relative "../lib/cc/rubrics"

class ContestRubricCheck
  include CC::Importer::Canvas::RubricsConverter
  include CC::Rubrics

  def verify(path)
    xml = Zip::File.open(path) { |archive| archive.read("course_settings/rubrics.xml") }
    doc = Nokogiri::XML(xml) { |config| config.strict.nonet }
    rubrics = convert_rubrics(doc)
    nodes = doc.css("rubric")
    raise "missing rubric data" if rubrics.empty? || rubrics.size != nodes.size

    references = 0
    rubrics.each_with_index do |rubric, index|
      criteria = rubric.fetch(:data)
      source = nodes[index].css("criterion")
      raise "criterion count changed" if criteria.empty? || criteria.size != source.size

      writer = Builder::XmlMarkup.new
      writer.rubric do |node|
        criteria.each_with_index do |criterion, position|
          original = source[position]
          ignored = original.at_css("ignore_for_scoring")&.text == "true"
          raise "scoring mode changed" unless !!criterion[:ignore_for_scoring] == ignored
          raise "outcome dependency retained" if criterion[:learning_outcome_migration_id] || criterion[:learning_outcome_external_identifier]
          raise "criterion description changed" unless criterion[:description] == original.at_xpath("./*[local-name()='description']")&.text
          raise "criterion points changed" unless criterion[:points] == Float(original.at_css("points").text)

          ratings = original.css("rating").map { |r| [r.at_css("description").text, Float(r.at_css("points").text)] }
          raise "ratings changed" unless criterion[:ratings].map { |r| r.values_at(:description, :points) } == ratings

          references += 1 if ignored
          add_criterion(node, criterion)
        end
      end
      total = criteria.reject { |c| c[:ignore_for_scoring] }.sum { |c| c[:points] }
      raise "incorrect possible score" unless total == rubric.fetch(:points_possible)

      round_trip = convert_rubrics(Nokogiri::XML(writer.target!)).first.fetch(:data)
      raise "criterion export/reimport mismatch" unless round_trip == criteria
    end
    puts "#{File.basename(path)}: #{rubrics.size} rubrics, #{references} reference criteria, scores and criterion round trips verified"
  end
end

abort "Usage: ruby script/verify_contest_rubrics.rb PATH.imscc ..." if ARGV.empty?
checker = ContestRubricCheck.new
ARGV.each { |path| checker.verify(path) }
