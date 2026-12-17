module UsersHelper
  def publisher_photo_url(namespace)
    match = %r{\Ahttps://github\.com/([a-zA-Z0-9_-]{1,39})\z}.match(namespace.to_s)
    publisher_photo_path(login: match[1]) if match
  end
end
