# frozen_string_literal: true

module CC
  # Only portable imports go through this boundary. Internal copies deliberately
  # omit course files and copy attachments separately from the cartridge.
  class CartridgeArchive < Canvas::Migration::Archive
    def prepare!
      if path.end_with?("xml")
        CartridgeIntegrity.validate_flat!(path)
      else
        unzip_archive
      end
      self
    end

    # Package identification and conversion must see the exact bytes checked
    # here, not a second extraction by a different ZIP implementation.
    def unzip_archive
      return if @unzipped

      CartridgeIntegrity.extract!(path, package_root)
      @unzipped = true
    end

    def close
      delete_unzipped_archive
      @file&.close unless @settings[:archive_file]
    end

    def find_entry(name)
      File.file?(package_root.item_path(name))
    end

    def read(name)
      File.binread(package_root.item_path(name))
    end
  end
end
