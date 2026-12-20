module OpenSSL
  def self.secure_compare(a, b); end

  module PKey
    class PKey
      def public_to_der; end
    end
  end
end
