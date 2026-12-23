# frozen_string_literal: true

require "digest"
require "zip"

module CC
  class CartridgeIntegrity
    include CCHelper

    INDEX = "contesthub.json"
    MARKER = "ContestHub integrity: #{INDEX}"
    VERSION = 1
    MAX_ENTRIES = 20_000
    MAX_ARCHIVE = 2.gigabytes
    MAX_FILE = 1.gigabyte
    MAX_TOTAL = 4.gigabytes
    MAX_DOCUMENT = 25_000_000 # Canvas course settings converter limit
    MAX_PATH = 1024

    def self.validate_flat!(path)
      raise Canvas::Migration::Error, I18n.t("Cartridge manifest is too large.") if File.size(path) > MAX_DOCUMENT

      contents = CartridgeContents.new(File.binread(path), Set[MANIFEST])
      contents.validate!
      raise Canvas::Migration::Error, I18n.t("Missing ContestHub integrity manifest.") if contents.sealed?
    end

    def self.extract!(path, root)
      raise Canvas::Migration::Error, I18n.t("Cartridge archive is too large.") if File.size(path) > MAX_ARCHIVE

      count = Zip::File.count_entries(path)
      raise Canvas::Migration::Error, I18n.t("Too many cartridge entries.") if count > MAX_ENTRIES

      Zip::File.open(path) do |zip|
        # Rubyzip's entry set collapses duplicate names, including file/directory collisions.
        raise Canvas::Migration::Error, I18n.t("Duplicate or corrupt cartridge entries.") unless zip.size == count

        File.open(path, "rb") { |io| new(zip, root, io).process! }
      end
    rescue Zip::EntrySizeError
      raise Canvas::Migration::Error, I18n.t("Invalid cartridge entry size.")
    rescue Zip::Error, Zlib::Error, EOFError, ArgumentError, Errno::EEXIST, Errno::ENOTDIR, Errno::EINVAL
      raise Canvas::Migration::Error, I18n.t("Invalid cartridge ZIP archive.")
    end

    # Read the staged files (including ContentZipper's temporary streams) before
    # closing the ZIP, so we never have to recompress or rewrite the archive.
    def self.seal!(zip)
      new(zip).process!
    end

    def initialize(zip, root = nil, io = nil)
      @zip = zip
      @root = root
      @io = io
      @total = 0
    end

    def process!
      entries = file_entries
      manifest = entries.delete(MANIFEST)
      raise Canvas::Migration::Error, I18n.t("Missing cartridge manifest.") unless manifest

      index = entries.delete(INDEX)
      @checksums = {} if !@root || index
      contents = CartridgeContents.new(transfer(MANIFEST, manifest, document: true), entries.keys.to_set)
      contents.validate!
      if @root && contents.sealed? && !index
        raise Canvas::Migration::Error, I18n.t("Missing ContestHub integrity manifest.")
      end

      entries.each do |name, entry|
        data = transfer(name, entry, document: contents.document?(name))
        contents.validate_document!(name, data) if data
      end
      contents.validate_references!

      if @root
        verify!(transfer(INDEX, index, document: true)) if index
      else
        data = JSON.generate(version: VERSION, files: @checksums)
        check_size!(data.bytesize, MAX_DOCUMENT)
        @zip.get_output_stream(INDEX) { |stream| stream.write(data) }
      end
    end

    private

    def file_entries
      if @zip.size + (@root ? 0 : 1) > MAX_ENTRIES
        raise Canvas::Migration::Error, I18n.t("Too many cartridge entries.")
      end

      files = {}
      @zip.each do |entry|
        name = entry.name.dup.force_encoding(Encoding::UTF_8)
        if !name.valid_encoding? || name.empty? || name.start_with?("/") || name.bytesize > MAX_PATH || name.match?(/[[:cntrl:]\\]|\A[A-Za-z]:/) ||
           name.delete_suffix("/").split("/", -1).any? { |part| part.empty? || part == "." || part == ".." || part.bytesize > 255 }
          raise Canvas::Migration::Error, I18n.t("Unsafe cartridge path.")
        end
        if entry.encrypted? || !(entry.file? || entry.directory?) || entry.directory? != name.end_with?("/")
          raise Canvas::Migration::Error, I18n.t("Unsupported cartridge entry type.")
        end
        next if entry.directory?

        files[name] = entry
      end
      # A single wrapping folder is common when a cartridge has been rezipped.
      unless files.key?(MANIFEST)
        prefix = files.keys.first.to_s.partition("/").first + "/"
        if files.key?(prefix + MANIFEST) && files.each_key.all? { |name| name.start_with?(prefix) }
          files.transform_keys! { |name| name.delete_prefix(prefix) }
        end
      end
      files
    end

    def transfer(name, entry, document:)
      limit = document ? MAX_DOCUMENT : MAX_FILE
      if @root
        check_size!(entry.size, limit)
        @io.seek(entry.local_header_offset)
        local = Zip::Entry.read_local_entry(@io)
        unless local && local.name == entry.name && local.compression_method == entry.compression_method && !local.encrypted?
          raise Canvas::Migration::Error, I18n.t("Inconsistent cartridge ZIP headers.")
        end
        unless name == INDEX
          path = @root.item_path(name)
          FileUtils.mkdir_p(File.dirname(path))
          output = File.open(path, "wbx", 0o600)
        end
      end

      bytes = 0
      crc = 0
      data = String.new(encoding: Encoding::BINARY) if document
      digest = Digest::SHA256.new if @checksums && name != INDEX
      entry.get_input_stream do |stream|
        buffer = String.new(encoding: Encoding::BINARY)
        while (chunk = stream.read(64.kilobytes, buffer))
          bytes += chunk.bytesize
          check_size!(bytes, limit)
          if @root
            raise Canvas::Migration::Error, I18n.t("Invalid cartridge entry size.") if bytes > entry.size

            crc = Zlib.crc32(chunk, crc)
            output&.write(chunk)
          end
          digest&.update(chunk)
          data << chunk if document
        end
      end
      if @root && (bytes != entry.size || crc != entry.crc)
        raise Canvas::Migration::Error, I18n.t("Cartridge ZIP integrity check failed.")
      end
      @total += bytes
      @checksums[name] = { "size" => bytes, "sha256" => digest.hexdigest } if digest
      data
    ensure
      output&.close
    end

    def check_size!(size, limit)
      if size > limit || @total + size > MAX_TOTAL
        raise Canvas::Migration::Error, I18n.t("Cartridge contents exceed size limits.")
      end
    end

    def verify!(data)
      metadata = JSON.parse(data, max_nesting: 4)
      unless metadata.is_a?(Hash) && metadata["version"].eql?(VERSION)
        raise Canvas::Migration::Error, I18n.t("Unsupported ContestHub cartridge version.")
      end
      unless @checksums.eql?(metadata["files"])
        raise Canvas::Migration::Error, I18n.t("ContestHub cartridge checksum or file list mismatch.")
      end
    rescue JSON::ParserError
      raise Canvas::Migration::Error, I18n.t("Invalid ContestHub integrity manifest.")
    end
  end
end
