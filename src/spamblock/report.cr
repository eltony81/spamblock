module Spamblock
  # `blocked` is nil for a dry-run scan (no action attempted), true/false
  # once `block` has actually tried to block that login — kept separate
  # from `Match` so the pure scan logic doesn't need to know whether a
  # report will ever be written.
  record ReportEntry, login : String, reasons : Array(String), blocked : Bool? = nil

  module Report
    extend self

    def render(user : String, criteria : Criteria, entries : Array(ReportEntry), dry_run : Bool) : String
      String.build do |s|
        s << "# spamblock report\n\n"
        s << "- Scanned: `#{user}`\n"
        s << "- Generated: #{Time.utc}\n"
        s << "- Bio patterns: #{criteria.bio_patterns.size} (#{criteria.bio_patterns.join(", ")})\n"
        s << "- Trivial-repo threshold: #{criteria.min_repo_bytes} bytes\n"
        s << "- Mode: #{dry_run ? "scan (dry run, no action taken)" : "block"}\n\n"

        if entries.empty?
          s << "No matches — nothing flagged.\n"
          return s.to_s
        end

        s << "## Flagged (#{entries.size})\n\n"
        entries.each do |e|
          s << "### #{e.login}\n\n"
          e.reasons.each { |r| s << "- #{r}\n" }
          unless dry_run
            status = e.blocked ? "✅ blocked" : "❌ failed to block"
            s << "- **#{status}**\n"
          end
          s << "\n"
        end
      end
    end
  end
end
