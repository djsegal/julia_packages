require "test_helper"

class PublisherPhotosControllerTest < ActionDispatch::IntegrationTest
  test "GET reuses a public photo without a session and honors a conditional browser request" do
    key = "publisher-photo-v1/JuliaLang"
    data = Rails.root.join("public/julia.png").binread
    PublisherPhoto::STORE.write(key, { body: data, type: "image/png", digest: Digest::SHA256.hexdigest(data),
      until: Time.now.to_i + 200, checked: Time.now.to_i }, expires_in: 200)
    get publisher_photo_path(login: "JuliaLang")
    assert_response :ok
    assert_equal "image/png", response.media_type
    assert_equal data, response.body.b
    assert_nil response.headers["Set-Cookie"]
    assert_match(/public/, response.headers["Cache-Control"])
    get publisher_photo_path(login: "JuliaLang"), headers: { "If-None-Match" => response.headers["ETag"] }
    assert_response :not_modified
  ensure
    PublisherPhoto::STORE.delete(key)
  end

  test "renamed or unknown namespaces have no photo" do
    packages(:one).update!(repository_url: "https://github.com/NewOwner/Example.jl")
    get publisher_photo_path(login: "JuliaLang")
    assert_response :not_found
    get publisher_photo_path(login: "ThisIsNotInTheCatalog")
    assert_response :not_found
  end
end
