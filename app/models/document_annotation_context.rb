# frozen_string_literal: true

class DocumentAnnotationContext < ApplicationRecord
  belongs_to :attachment
  belongs_to :root_account, class_name: "Account"
  belongs_to :submission
  has_many :document_annotations

  before_validation :assign_root_account, on: :create

  private

  def assign_root_account
    self.root_account_id = submission.root_account_id
  end
end
