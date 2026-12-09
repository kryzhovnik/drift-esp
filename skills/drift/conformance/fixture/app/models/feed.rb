class Feed
  def fetch
    load
  rescue => e
    Rails.logger.error(e.message)
  end
end
