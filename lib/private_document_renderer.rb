# frozen_string_literal: true

# The only bytes to leave the sandbox are the page count, page text and a raster.
# Never serve an uploaded or converted active document under the application origin.
class PrivateDocumentRenderer
  EXTENSIONS = %w[.pdf .doc .docx .dot .dotx .rtf .txt .odt .xls .xlsx .xlt .xltx .ods
                  .ppt .pptx .pot .potx .pps .ppsx .odp .odg .vsd .vsdx .vss .vst .vdx].freeze
  IMAGES = {
    ".png" => ["image/png", "\x89PNG\r\n\x1a\n".b],
    ".jpg" => ["image/jpeg", "\xff\xd8\xff".b],
    ".jpeg" => ["image/jpeg", "\xff\xd8\xff".b]
  }.freeze
  MAX_INPUT = 64.megabytes
  MAX_OUTPUT = 10.megabytes
  Page = Data.define(:count, :text, :image, :mime_type)

  def self.supported?(attachment, submission: false)
    extension = File.extname(attachment.filename.to_s).downcase
    EXTENSIONS.include?(extension) || (submission && IMAGES.key?(extension))
  end

  # Arguments are a generated sandbox filename and a validated page number, not
  # client filenames, URLs or options. A fresh profile disables trusted macros.
  COMMAND = <<~'SH'
    set -eu
    if [ "$1" != /source.pdf ]; then
      mkdir -p /tmp/profile/user
      printf '%s' '<oor:items xmlns:oor="http://openoffice.org/2001/registry"><item oor:path="/org.openoffice.Office.Common/Security/Scripting"><prop oor:name="MacroSecurityLevel" oor:op="fuse"><value>3</value></prop></item></oor:items>' > /tmp/profile/user/registrymodifications.xcu
      # The desktop launcher requires procfs. Start the converter directly
      # with a fixed library path instead of exposing a process filesystem.
      convert_document() {
        program=/usr/lib/libreoffice/program
        LD_LIBRARY_PATH="$program" "$program/soffice.bin" \
          -env:INIFILENAME="file://$program/sofficerc" -env:UserInstallation=file:///tmp/profile \
          --headless --norestore --convert-to pdf --outdir /tmp "$1" >/dev/null
      }
      convert_document "$1" || {
        status=$?
        # LibreOffice requests a restart after initializing a new profile.
        [ "$status" -eq 81 ] || exit "$status"
        convert_document "$1"
      }
      pdf=/tmp/source.pdf
    else
      pdf=$1
    fi
    pdfinfo "$pdf" | sed -n 's/^Pages:[[:space:]]*//p'
    pdftotext -f "$2" -l "$2" -enc UTF-8 "$pdf" - | head -c 262144
    printf '\000'
    exec pdftoppm -f "$2" -l "$2" -scale-to 1800 -singlefile -png "$pdf"
  SH

  def self.render(attachment, page)
    return unless supported?(attachment, submission: true) && (1..100_000).cover?(page)
    return unless attachment.size.to_i.between?(1, MAX_INPUT)
    return if attachment.instfs_hosted?

    file = attachment.open(integrity_check: true)
    return unless file && file.size.between?(1, MAX_INPUT)

    extension = File.extname(attachment.filename).downcase
    if (image_format = IMAGES[extension])
      # Existing raster submissions need no document parser. Only display them
      # as images, never as a navigable response under the Canvas origin.
      mime_type, signature = image_format
      return unless page == 1 && file.size <= MAX_OUTPUT

      image = file.read
      return unless image.start_with?(signature)

      return Page.new(1, nil, Base64.strict_encode64(image), mime_type)
    end

    input = "/source#{extension}"
    command = %w[/usr/bin/timeout -k 2 25 /usr/bin/bwrap --unshare-all --die-with-parent --new-session
                 --cap-drop ALL --clearenv --setenv HOME /tmp --setenv PATH /usr/bin
                 --setenv LANG C.UTF-8 --ro-bind /usr/bin /usr/bin --ro-bind /usr/lib /usr/lib
                 --ro-bind /usr/share /usr/share --symlink usr/bin /bin --symlink usr/lib /lib
                 --ro-bind-try /usr/lib64 /usr/lib64 --symlink usr/lib64 /lib64
                 --ro-bind /etc/fonts /etc/fonts --ro-bind-try /etc/libreoffice /etc/libreoffice
                 --ro-bind-try /etc/papersize /etc/papersize --dev /dev
                 --size 268435456 --tmpfs /tmp --chdir /tmp]
    command.concat(["--ro-bind", file.path, input, "--remount-ro", "/", "--", "/bin/sh", "-c", COMMAND, "preview", input, page.to_s])
    output = IO.popen({}, command, "rb", unsetenv_others: true, err: File::NULL, in: File::NULL,
                      rlimit_as: 2.gigabytes, rlimit_fsize: 128.megabytes, rlimit_cpu: 20,
                      rlimit_nofile: 256, rlimit_core: 0) { |io| io.read(MAX_OUTPUT + 1) }
    return unless $?.success? && output && output.bytesize <= MAX_OUTPUT

    count, content = output.split("\n", 2)
    text, image = content&.split("\0", 2)
    return unless count&.match?(/\A\d+\z/) && count.to_i >= page && image&.start_with?("\x89PNG\r\n\x1a\n".b)

    Page.new(count.to_i, text.force_encoding("UTF-8").scrub, Base64.strict_encode64(image), "image/png")
  rescue Errno::ENOENT, Attachment::CorruptedDownload
    nil
  ensure
    file&.close
    file.unlink if file.is_a?(Tempfile)
  end
end
