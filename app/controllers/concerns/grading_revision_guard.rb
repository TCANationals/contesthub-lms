# frozen_string_literal: true

module GradingRevisionGuard
  extend ActiveSupport::Concern

  included do
    rescue_from Submission::StaleGradingRevision do
      render json: { error: "stale_grading_revision" }, status: :conflict
    end
  end

  private

  # Existing integrations can keep making unconditional writes. The interactive
  # graders must supply even the initial revision; a missing token fails closed.
  def expected_grading_revision
    return params[:grading_revision].to_s if params.key?(:grading_revision)

    "" if %w[speed_grader gradebook individual_gradebook].include?(params[:originator])
  end
end
