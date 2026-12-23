# frozen_string_literal: true

class DocumentAnnotation < ApplicationRecord
  belongs_to :document_annotation_context
  belongs_to :user

  validates :body, presence: true, length: { maximum: 4000 }
  validates :page, numericality: { only_integer: true, in: 1..100_000 }
  validates :x, :y, numericality: { only_integer: true, in: 0..100 }
end
