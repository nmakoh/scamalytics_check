# frozen_string_literal: true
# Parses proxy strings and resolves IPv6 (falls back to IPv4-mapped IPv6).
# Supported proxy string formats:
#   host:port:user:pass
#   host:port (no auth)
#
# Example:
#  eu.proxys5.net:6200:56795142-zone-custom-region-DE-city-berlin-sessid-SeILGX23-sessTime-90:FCTgjWB8
#
require 'resolv'
require 'ipaddr'

class ProxyParser
  ProxyStruct = Struct.new(:host, :port, :username, :password, :ipv6, keyword_init: true)

  def initialize(proxy_string)
    @raw = proxy_string.to_s.strip
  end

  def parse!
    raise ArgumentError, 'empty proxy string' if @raw.empty?

    parts = @raw.split(':')
    case parts.length
    when 2
      host, port = parts
      username = password = nil
    when 4
      host, port, username, password = parts
    else
      if parts.length > 4
        host = parts.shift
        port = parts.shift
        password = parts.pop
        username = parts.join(':')
      else
        raise ArgumentError, "unsupported proxy format (expect host:port[:user:pass]): #{@raw}"
      end
    end

    raise ArgumentError, "invalid port #{port.inspect}" unless integer_string?(port)

    ipv6 = resolve_ipv6(host)

    ProxyStruct.new(
      host: host,
      port: port.to_i,
      username: username,
      password: password,
      ipv6: ipv6
    )
  end

  private

  def integer_string?(s)
    s.to_s.match?(/\A\d+\z/)
  end

  def resolve_ipv6(host)
    begin
      ip = IPAddr.new(host)
      return ip.ipv6? ? ip.to_s : ipv4_mapped_ipv6(ip.to_s)
    rescue IPAddr::InvalidAddressError
    end

    resolver = Resolv::DNS.new
    begin
      aaaa = resolver.getresources(host, Resolv::DNS::Resource::IN::AAAA)
      return aaaa.first.address.to_s if aaaa.present?

      a = resolver.getresources(host, Resolv::DNS::Resource::IN::A)
      return ipv4_mapped_ipv6(a.first.address.to_s) if a.present?

      raise "DNS lookup found no A or AAAA records for #{host}"
    ensure
      resolver.close
    end
  rescue StandardError => e
    raise "failed to resolve IPv6 for #{host}: #{e.message}"
  end

  def ipv4_mapped_ipv6(ipv4_str)
    "::ffff:#{ipv4_str}"
  end
end
