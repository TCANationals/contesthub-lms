# frozen_string_literal: true

# Piped into the disposable smoke application, never a deployment.
require "net/http"

origin = "https://canvas.test"
payload = "ContestHub private file\n"
bucket = Attachment.new.bucket
abort "Wrong object store" unless bucket.name == "smoke-files" && bucket.client.config.endpoint.to_s == "https://objects:9000"

if ENV.fetch("S3_CHECK") == "upload"
  bucket.create
  course = Account.default.courses.create!(name: "Storage template")
  attachment = course.attachments.create!(filename: "instructions.txt", content_type: "text/plain",
                                          user: User.first, file_state: "deleted", workflow_state: "unattached")
  form = attachment.ajax_upload_params(nil, "#{origin}/receipt", no_redirect: true, max_size: payload.bytesize)
  url = URI(form.fetch(:upload_url))
  http = Net::HTTP.new(url.hostname, url.port)
  http.use_ssl = true
  http.ca_file = "/run/canvas/objects.crt"
  upload = lambda do |bytes|
    request = Net::HTTP::Post.new(url.request_uri, "Origin" => origin)
    parts = form.fetch(:upload_params).to_a
    parts << [form.fetch(:file_param), StringIO.new(bytes), { filename: attachment.filename, content_type: attachment.content_type }]
    request.set_form(parts, "multipart/form-data")
    http.request(request)
  end

  object = attachment.s3object
  rejected = upload.call(payload + "!")
  abort "Oversize file accepted" unless rejected.is_a?(Net::HTTPClientError) && !object.exists?
  response = upload.call(payload)
  abort "Signed form rejected: #{response.code}" unless response.code == "201"
  abort "Wrong CORS origin" unless response["access-control-allow-origin"] == origin
  attachment.process_s3_details!(object.head.to_h)
  copy = attachment.clone_for(Account.default.courses.create!(name: "Storage copy"))
  copy.save!
  abort "Anonymous read allowed" unless http.get(URI(object.public_url).request_uri).code == "403"
  # A cartridge import holds the course lock until after extraction cleans up.
  Dir.mktmpdir do |dir|
    filename = File.join(dir, "resources.zip")
    Zip::File.open(filename, create: true) do |zip|
      zip.get_output_stream("welcome.txt") { |out| out.write("Welcome to the contest") }
    end
    course.with_lock do
      UnzipAttachment.new(course:, filename:, fail_on_error: true).process
    end
  end
  signed = URI(object.presigned_url(:get, expires_in: 2))
  result = http.get(signed.request_uri)
  abort "Signed download failed" unless result.code == "200" && result.body == payload
  sleep 3
  abort "Expired download allowed" unless http.get(signed.request_uri).code == "403"
else
  original, copy = ["Storage template", "Storage copy"].map do |name|
    course = Account.default.courses.find_by!(name:)
    file = course.attachments.active.find_by!(display_name: "instructions.txt")
    abort "Attachment metadata changed" unless file.size == payload.bytesize && file.content_type == "text/plain"
    abort "Attachment bytes changed" unless file.open(integrity_check: true).read == payload
    file
  end
  abort "Lost attachment link" unless copy.root_attachment_id == original.id
  welcome = original.context.attachments.active.find_by!(display_name: "welcome.txt")
  abort "Lost imported file" unless welcome.open(integrity_check: true).read == "Welcome to the contest"
end
