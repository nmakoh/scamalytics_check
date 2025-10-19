# config/initializers/scamalytics.rb
if defined?(Rails) && Rails.env.production?
  begin
    creds = Rails.application.credentials.dig(:scamalytics) || {}
    unless creds && (creds[:api_key] || creds['api_key'])
      Rails.logger.warn "Scamalytics API key is not set in credentials. Set scamalytics.api_key in credentials.yml.enc"
    end
  rescue => e
    Rails.logger.warn "Could not read scamalytics credentials: #{e.message}"
  end
end
