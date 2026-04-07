namespace :corrections do
  desc "Export queued package corrections with their submitted evidence as JSON Lines"
  task queue: :environment do
    Suggestion.pending_review.find_each do |suggestion|
      puts suggestion.correction_evidence.merge(
        "suggestion_id" => suggestion.id,
        "submitted_at" => suggestion.created_at.iso8601,
        "review_status" => "pending"
      ).to_json
    end
  end
end
