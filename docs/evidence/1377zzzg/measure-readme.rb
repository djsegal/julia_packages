require "rake"
load ARGV.fetch(0)
Rake::Task.define_task(:environment)
opens = 0
File.singleton_class.prepend(Module.new do
  define_method(:read) do |path, *args, **kwargs|
    opens += 1 if path.to_s.start_with?("#{ENV.fetch('JULIAPACKAGES_DATA')}/raw/")
    super(path, *args, **kwargs)
  end
end)
start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
Package.transaction do
  Rake::Task["custom_seed:catalog_readmes"].invoke
  raise ActiveRecord::Rollback
end
puts({seconds: (Process.clock_gettime(Process::CLOCK_MONOTONIC) - start).round(3), raw_json_reads: opens}.to_json)
