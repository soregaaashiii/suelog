# frozen_string_literal: true

class VisitorGuidesController < ApplicationController
  def show
    @public_language = request.path_parameters.fetch(:language)
    @english = @public_language == "en"
    track_page_view
  end
end
