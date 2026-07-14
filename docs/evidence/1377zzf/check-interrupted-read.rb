# Run inside the Rails test environment. PostgreSQL supplies the real PG diagnostic result.
raise "Use the test database" unless Rails.env.test?

origin = PackageSearch.method(:call)
sql = "DO $$ BEGIN RAISE SQLSTATE '58030' USING MESSAGE = 'could not open file: Interrupted system call'; END $$"
faults = 0
PackageSearch.define_singleton_method(:call) do |*args, **options|
  if faults.zero?
    faults += 1
    Package.connection.execute(sql)
  end
  origin.call(*args, **options)
end

client = ActionDispatch::Integration::Session.new(Rails.application)
client.get("/packages.json", params: { search: "Dataframse" })
raise [client.response.status, client.response.body].inspect unless client.response.status == 503
raise "Missing retry header" unless client.response.headers["Retry-After"] == "1"
raise "Wrong error" unless JSON.parse(client.response.body).fetch("error").include?("interrupted")
client.get("/packages.json", params: { search: "Dataframse" })
raise "Read did not recover" unless client.response.status == 200 && faults == 1
puts JSON.generate(sqlstate: "58030", statuses: [503, 200], injected_faults: faults)
