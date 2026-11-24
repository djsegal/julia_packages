namespace :slugs do
  desc "Plan package slug moves. Set APPLY=1 to write the changes."
  task reassign: :environment do
    apply = ENV["APPLY"] == "1"
    assignment = Package.reassign_slugs(dry_run: !apply)
    puts "Mode: #{apply ? 'apply' : 'dry run'}"
    assignment.moves.each do |row, destination|
      puts [row.id, row.uuid || "-", row.slug || "-", destination || "-", row.name].join("\t")
    end
    puts "Slug moves: #{assignment.moves.size}"
    puts "Registered cases resolved: #{assignment.registered_resolved}/#{assignment.registered_cases}"
  end
end
