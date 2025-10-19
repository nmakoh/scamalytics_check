class ProxiesController < ApplicationController
  def create
    proxy_string = params.dig(:proxy, :proxy_string)
    raise ArgumentError, "empty proxy string" if proxy_string.blank?

    parser = ProxyParser.new(proxy_string)
    parsed = parser.parse!

    result = {
      original: proxy_string,
      host: parsed.host,
      port: parsed.port,
      username: parsed.username,
      password: parsed.password,
      ipv6: parsed.ipv6
    }

    begin
      scamalytics_data = ScamalyticsService.lookup(parsed.ipv6)
      result[:scamalytics] = scamalytics_data
    rescue ScamalyticsService::CloudflareBlockedError => e
      Rails.logger.warn("[ProxiesController#create] scamalytics blocked by Cloudflare for ip=#{parsed.ipv6}")
      result[:scamalytics] = {
        'ip' => parsed.ipv6,
        'score' => '—',
        'risk' => 'Blocked by Cloudflare',
        'raw' => { 'error' => 'blocked_by_cloudflare' }
      }
    rescue ScamalyticsService::ApiError => e
      Rails.logger.warn("[ProxiesController#create] scamalytics api error status=#{e.status} for ip=#{parsed.ipv6}")
      result[:scamalytics] = {
        'ip' => parsed.ipv6,
        'score' => '—',
        'risk' => "API error (status #{e.status})",
        'raw' => { 'error' => e.body.to_s[0, 1024] }
      }
    rescue => e
      Rails.logger.error("[ProxiesController#create] #{e.class}: #{e.message}")
      result[:scamalytics] = {
        'ip' => parsed.ipv6,
        'score' => '—',
        'risk' => 'Помилка запиту',
        'raw' => { 'error' => e.message }
      }
    end

    @result = result

    respond_to do |format|
      format.html { render 'home/index' }
    end
  rescue ArgumentError => e
    flash.now[:alert] = "Помилка парсингу: #{e.message}"
    render 'home/index', status: :unprocessable_entity
  end
end
