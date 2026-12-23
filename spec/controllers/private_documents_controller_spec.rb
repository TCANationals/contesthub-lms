# frozen_string_literal: true

describe PrivateDocumentsController do
  render_views

  before(:once) do
    course_with_teacher(active_all: true)
    @judge = @teacher
    @judge.update!(short_name: "Confidential Judge")
    @other_judge = teacher_in_course(course: @course, active_all: true).user
    @participant = student_in_course(course: @course, active_all: true).user
    @other_participant = student_in_course(course: @course, active_all: true).user
    @assignment = @course.assignments.create!(title: "Document review", submission_types: "online_upload", workflow_state: "published")
    @assignment.ensure_post_policy(post_manually: true)
    upload = Attachment.create!(context: @participant, filename: "answer.txt", content_type: "text/plain", uploaded_data: StringIO.new("Synthetic answer"))
    @submission = @assignment.submit_homework(@participant, submission_type: "online_upload", attachments: [upload])
    @file = @submission.versioned_attachments.first
  end

  let(:document) { { id: @file.id, submission_id: @submission.id, attempt: @submission.attempt, page: 1 } }
  let(:annotation) { { x: 20, y: 40, body: "Review <script>bad()</script>" } }

  def add_note
    user_session(@judge)
    post :create, params: document.merge(annotation:)
    expect(response).to have_http_status(:see_other)
  end

  it "requires a session even for a known file and submission" do
    get :show, params: document
    expect(response).not_to be_successful
    expect(response.body).not_to include("Synthetic answer")
  end

  it "shows authorized students their original download without exposing feedback before release" do
    add_note
    user_session(@participant)
    get :show, params: document
    expect(response).to be_successful
    expect(response.headers["Cache-Control"]).to include("no-store")
    expect(response.body).to include("download=1")
    expect(response.body).not_to include("Review", @judge.short_name)

    @submission.update!(posted_at: Time.zone.now)
    get :show, params: document
    expect(response.body).to include("Review &lt;script&gt;", "Judge")
    expect(response.body).not_to include("<script>bad()", @judge.short_name, "annotation[body]")
  end

  it "retains judge attribution and prevents deletion by a different judge" do
    add_note
    note = DocumentAnnotation.find_by!(user: @judge)
    expect(note.attributes.slice("page", "x", "y")).to eq("page" => 1, "x" => 20, "y" => 40)
    user_session(@other_judge)
    get :show, params: document
    expect(response.body).to include(@judge.short_name)
    delete :destroy, params: document.merge(annotation_id: note.id)
    expect(response).to have_http_status(:not_found)
    user_session(@judge)
    expect { delete :destroy, params: document.merge(annotation_id: note.id) }.to change(DocumentAnnotation, :count).by(-1)
  end

  it "denies a peer, a teacher from another course, and mismatched attempts and attachments" do
    add_note
    outsider = teacher_in_course(course: course_factory(active_all: true), active_all: true).user
    [@other_participant, outsider].each do |user|
      user_session(user)
      get :show, params: document
      expect(response).to have_http_status(:forbidden)
      expect(response.body).not_to include("Review", "Synthetic answer")
      get :show, params: document.merge(download: "1")
      expect(response).to have_http_status(:forbidden)
      post :create, params: document.merge(annotation:)
      expect(response).to have_http_status(:forbidden)
    end
    user_session(@judge)
    get :show, params: document.merge(attempt: 99)
    expect(response).to have_http_status(:forbidden)
    unrelated = Attachment.create!(context: @other_participant, filename: "other.txt", uploaded_data: StringIO.new("Unrelated submission"))
    get :show, params: document.merge(id: unrelated.id)
    expect(response).to have_http_status(:forbidden)
  end

  it "does not promote a student to a grader from URL or form parameters" do
    user_session(@participant)
    post :create, params: document.merge(annotation:, user_id: @judge.id, enable_annotations: true)
    expect(response).to have_http_status(:forbidden)
    expect(DocumentAnnotation.count).to eq(0)
  end

  it "rejects invalid coordinates and blank text" do
    user_session(@judge)
    [annotation.merge(x: 120), annotation.merge(body: " ")].each do |invalid|
      post :create, params: document.merge(annotation: invalid)
      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  it "honors standalone attachment locks and never treats a verifier as preview permission" do
    locked = Attachment.create!(context: @assignment.course, filename: "locked.txt", uploaded_data: StringIO.new("Locked file"), locked: true)
    user_session(@participant)
    get :show, params: { id: locked.id, verifier: locked.uuid }
    expect(response).to have_http_status(:forbidden)
  end

  it "offers an authorized original when no renderer handles the format" do
    bytes = "PK\x05\x06".b + ("\0" * 18)
    file = Attachment.create!(context: @assignment.course, filename: "archive.zip", content_type: "application/zip", uploaded_data: StringIO.new(bytes))
    user_session(@judge)
    get :show, params: { id: file.id }
    expect(response.body).to include("download=1", "Preview unavailable")
    expect(response.body).not_to include("data:image/png")
    get :show, params: { id: file.id, download: "1" }
    expect(response.headers["Content-Disposition"]).to start_with("attachment")
    expect(response.body.b).to eq bytes
  end

  it "seals a student's document draft when the attempt is submitted" do
    source = Attachment.create!(context: @assignment.course, filename: "draft.txt", uploaded_data: StringIO.new("Annotate this"))
    assignment = @assignment.course.assignments.create!(submission_types: "student_annotation", workflow_state: "published", annotatable_attachment: source)
    submission = assignment.find_or_create_submission(@participant)
    user_session(@participant)
    post :resolve, params: { submission_id: submission.id, submission_attempt: "draft" }, format: :json
    uri = URI.parse(response.parsed_body.fetch("document_preview_url"))
    draft = Rack::Utils.parse_query(uri.query).merge(id: source.id, annotation:)
    post :create, params: draft
    expect(response).to have_http_status(:see_other)
    assignment.submit_homework(@participant, submission_type: "student_annotation", annotatable_attachment_id: source.id)
    expect(submission.reload.annotation_context(attempt: 1).document_annotations.first.body).to eq annotation[:body]
    post :create, params: draft
    expect(response).to have_http_status(:forbidden)
  end
end
