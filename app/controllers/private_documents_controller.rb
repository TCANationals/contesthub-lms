# frozen_string_literal: true

class PrivateDocumentsController < ApplicationController
  before_action :prevent_caching
  before_action :load_document, except: :resolve

  # Student annotation assignments have a distinct working copy for each attempt.
  def resolve
    return head :forbidden unless load_submission
    return head :forbidden unless @submission.assignment.annotated_document? && @submission.assignment.annotatable_attachment_id

    if params[:submission_attempt] == "draft"
      return head :forbidden unless can_draft?

      context = @submission.annotation_context(draft: true)
    else
      attempt = positive_integer(params[:submission_attempt])
      return head :bad_request unless attempt

      context = @submission.annotation_context(attempt:)
    end
    return head :not_found unless context

    url = private_document_path(context.attachment_id, submission_id: @submission.id,
                                                      attempt: context.submission_attempt || "draft",
                                                      draft_id: (context.id unless context.submission_attempt))
    render json: { document_preview_url: url }
  end

  def show
    if params[:download] == "1"
      if @attachment.stored_locally?
        return send_file(@attachment.full_filename, type: "application/octet-stream", disposition: "attachment", filename: @attachment.display_name)
      end

      return redirect_to @attachment.public_download_url(expires_in: 1.minute), allow_other_host: true
    end

    @script_nonce = SecureRandom.base64(16)
    @page = PrivateDocumentRenderer.render(@attachment, @number)
    @annotations = visible_annotations
    render layout: false
  end

  def create
    return head :forbidden unless @writable

    return head :unprocessable_entity unless @attachment.document_previewable?(submission: true)
    return head :bad_request unless params[:annotation].is_a?(ActionController::Parameters)

    @context_record ||= @submission.document_annotation_contexts.create_or_find_by!(attachment: @attachment, submission_attempt: @attempt)
    @context_record.with_lock do
      return head :conflict unless @context_record.submission_attempt == @attempt

      note = @context_record.document_annotations.build(params.require(:annotation).permit(:body, :x, :y))
      note.user = @current_user
      note.page = @number
      return head :unprocessable_entity unless note.save
    end
    redirect_to private_document_path(@attachment, **@navigation), status: :see_other
  end

  def destroy
    return head :forbidden unless @writable && @context_record

    @context_record.with_lock do
      return head :conflict unless @context_record.submission_attempt == @attempt

      @context_record.document_annotations.where(user: @current_user, page: @number).find(params[:annotation_id]).destroy!
    end
    redirect_to private_document_path(@attachment, **@navigation), status: :see_other
  end

  private

  def prevent_caching
    response.headers["Cache-Control"] = "private, no-store"
    response.headers["Referrer-Policy"] = "no-referrer"
    response.headers["X-Frame-Options"] = "SAMEORIGIN"
  end

  def positive_integer(value)
    value.to_i if value.to_s.match?(/\A[1-9]\d{0,5}\z/)
  end

  def load_submission
    submission_id = params.require(:submission_id)
    return false unless submission_id.is_a?(String) || submission_id.is_a?(Integer)

    @submission = Submission.active.find(submission_id)
    assignment = @submission.assignment
    return false unless assignment.published? && assignment.grants_right?(@current_user, session, :read)
    return false unless @submission.grants_right?(@current_user, session, :read)

    @judge = @submission.user_id != @current_user.id && @submission.grants_right?(@current_user, session, :grade)
    @judge || (@submission.user_id == @current_user.id && assignment.context.grants_right?(@current_user, session, :participate_as_student))
  end

  def can_draft?
    assignment = @submission.assignment
    @submission.user_id == @current_user.id && assignment.annotated_document? && @submission.attempts_left != 0 &&
      assignment.grants_right?(@current_user, session, :submit) &&
      !assignment.locked_for?(@current_user, check_policies: true, deep_check_if_needed: true)
  end

  def load_document
    @number = positive_integer(params.fetch(:page, 1))
    return head :bad_request unless @number && @number <= 100_000

    @attachment = Attachment.not_deleted.find(params[:id])
    return head :not_found unless @attachment.available? || @attachment.just_hide
    return head :not_found if @attachment.instfs_hosted? || @attachment.pending_upload? || @attachment.processing?

    @navigation = { page: @number }
    unless params[:submission_id]
      return head :forbidden unless @attachment.grants_right?(@current_user, session, :download)
      return head :forbidden if @attachment.locked_for?(@current_user, check_policies: true)

      return
    end

    return head :forbidden unless load_submission

    if params[:attempt] == "draft"
      return head :forbidden unless can_draft?

      @context_record = @submission.annotation_context(in_progress: true)
      return head :forbidden unless @context_record && @context_record.attachment_id == @attachment.id && @context_record.id.to_s == params[:draft_id]

      @writable = true
      @navigation.merge!(submission_id: @submission.id, attempt: "draft", draft_id: @context_record.id)
    else
      @attempt = positive_integer(params.fetch(:attempt, @submission.attempt))
      return head :bad_request unless @attempt

      @context_record = @submission.document_annotation_contexts.find_by(attachment: @attachment, submission_attempt: @attempt)
      version = if @submission.attempt == @attempt
                  @submission
                else
                  @submission.submission_history.find { |s| s.attempt == @attempt }
                end
      return head :forbidden unless version && (version.attachment_ids_for_version.include?(@attachment.id) ||
                                                (version.submission_type == "student_annotation" && @context_record))

      @writable = @judge
      @navigation.merge!(submission_id: @submission.id, attempt: @attempt)
    end
  end

  def visible_annotations
    return [] unless @context_record

    notes = @context_record.document_annotations.where(page: @number).order(:id)
    return notes.preload(:user) if @judge
    return notes if @submission.grants_right?(@current_user, session, :read_grade)

    notes.where(user: @current_user)
  end
end
