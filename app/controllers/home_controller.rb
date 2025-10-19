# app/controllers/home_controller.rb
class HomeController < ApplicationController
  def index
    if params[:cache_key].present?
      @results = Rails.cache.read(params[:cache_key])
    end
  end
end