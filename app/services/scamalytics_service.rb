# frozen_string_literal: true
require 'net/http'
require 'uri'
require 'json'
require 'logger'

class ScamalyticsService
  DEFAULT_BASE = 'https://api.scamalytics.com' # або точний endpoint з документації

  class Error < StandardError; end
  class CloudflareBlockedError < Error; end
  class ApiError < Error
    attr_reader :status, :body
    def initialize(status, body = nil)
      @status = status
      @body = body
      super("Scamalytics API returned #{status}")
    end
  end

  def self.lookup(ip)
    raise ArgumentError, "ip blank" if ip.to_s.strip.empty?
    new.lookup(ip)
  end

  def initialize(api_key: nil, username: nil, base_url: nil, logger: nil)
    @logger = logger || Logger.new($stdout)
    creds = self.class.try_load_credentials(@logger)

    @api_key = api_key || creds[:api_key] || ENV['SCAMALYTICS_API_KEY']
    @username = username || creds[:username] || ENV['SCAMALYTICS_USERNAME']
    @base_url = base_url || creds[:base_url] || ENV['SCAMALYTICS_BASE_URL'] || DEFAULT_BASE
  end

  def lookup(ip)
    uri = build_uri(ip)
    req = Net::HTTP::Get.new(uri)

    attach_auth_headers(req)
    req['User-Agent'] = 'Mozilla/5.0 (Rails App) ScamalyticsClient/1.0'
    req['Accept'] = 'application/json'

    resp_body = nil
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https') do |http|
      resp = http.request(req)
      resp_body = resp.body.to_s

      # Якщо Cloudflare повернув HTML (captcha / blocked) — розпізнаємо це і кидаємо спеціальну помилку
      if html_response?(resp_body)
        truncated = truncate_for_logging(resp_body)
        @logger.error("Scamalytics looks blocked by Cloudflare: status=#{resp.code} body_snippet=#{truncated}")
        raise CloudflareBlockedError.new("blocked_by_cloudflare (status=#{resp.code})")
      end

      unless resp.is_a?(Net::HTTPSuccess)
        @logger.error("Scamalytics API error: #{resp.code} #{resp.message} -- #{truncate_for_logging(resp_body)}")
        raise ApiError.new(resp.code.to_i, resp_body)
      end
    end

    parse_response(resp_body)
  rescue CloudflareBlockedError => e
    # пробросити далі, контролер буде ловити і рендерити дружній результат
    raise
  rescue StandardError => e
    @logger.error("Scamalytics lookup failed for #{ip}: #{e.class}: #{e.message}")
    raise
  end

  private

  def self.try_load_credentials(logger)
    result = {}
    if defined?(Rails) && Rails.respond_to?(:application)
      begin
        sc = Rails.application.credentials.dig(:scamalytics) || Rails.application.credentials[:scamalytics]
        if sc
          result[:api_key] = sc[:api_key] || sc['api_key'] || sc[:apiKey] || sc['apiKey']
          result[:username] = sc[:username] || sc['username'] || sc[:user]
          result[:base_url] = sc[:base_url] || sc['base_url'] || sc[:baseUrl] || sc['baseUrl']
        end
      rescue => e
        logger.warn("Could not read Rails.credentials.scamalytics: #{e.message}")
      end
    end
    result
  end

  def build_uri(ip)
    base = @base_url.to_s.chomp('/')
    uri = URI.parse(base)
    if uri.query
      params = URI.decode_www_form(uri.query) << ['ip', ip]
      uri.query = URI.encode_www_form(params)
    else
      uri.query = URI.encode_www_form('ip' => ip)
    end
    uri
  rescue URI::InvalidURIError
    raise "Invalid SCAMALYTICS_BASE_URL: #{@base_url.inspect}"
  end

  def attach_auth_headers(req)
    # не логувати значення
    req['Authorization'] = "Bearer #{@api_key}" if @api_key && !@api_key.to_s.empty?
    req['X-API-KEY'] = @api_key if @api_key && !@api_key.to_s.empty?
    req['X-API-USERNAME'] = @username if @username && !@username.to_s.empty?
  end

  def parse_response(body)
    json = JSON.parse(body)
    {
      'ip' => json['ip'] || json['IP'] || json['address'],
      'score' => (json['score'] || json['risk_score'] || json['Score'] || 0).to_i,
      'risk' => json['risk'] || json['risk_level'] || json['classification'] || 'unknown',
      'raw' => json
    }
  rescue JSON::ParserError
    { 'ip' => nil, 'score' => 0, 'risk' => 'unknown', 'raw' => body }
  end

  def html_response?(body)
    trimmed = body.to_s.lstrip.downcase
    # простий, але надійний детектор: починається з html/doctyle або містить <html
    trimmed.start_with?('<!doctype') || trimmed.start_with?('<html') || body.include?('<title>Attention Required') || body.include?('cf-wrapper') || body.include?('Cloudflare')
  end

  def truncate_for_logging(body, length = 512)
    s = body.to_s.gsub(/\s+/, ' ')
    s.length > length ? "#{s[0, length]}...[TRUNCATED]" : s
  end
end
