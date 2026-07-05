require "option_parser"
require "./spamblock/gh_api"
require "./spamblock/criteria"
require "./spamblock/report"

module Spamblock
  VERSION = "0.1.0"

  # One flagged follower: who, and every reason it matched (a follower can
  # trip both criteria at once) — reporting *why*, not just a bare list of
  # logins, is what makes it safe to trust `block` after skimming `scan`.
  record Match, login : String, reasons : Array(String)

  def self.scan(user : String, criteria : Criteria) : Array(Match)
    matches = [] of Match
    GhApi.followers(user).each do |login|
      reasons = [] of String

      bio = GhApi.bio(login)
      reasons << "bio: #{bio}" if criteria.bio_match?(bio)

      repo_names = GhApi.own_repo_names(login)
      unless repo_names.empty?
        sizes = repo_names.map { |r| GhApi.language_bytes(login, r) }
        if criteria.trivial_repos?(sizes)
          reasons << "#{repo_names.size} repo(s), all under #{criteria.min_repo_bytes} bytes of code"
        end
      end

      matches << Match.new(login, reasons) unless reasons.empty?
    end
    matches
  end

  def self.run
    config_path = Criteria::DEFAULT_PATH
    target_user = nil
    report_path = nil
    do_block = false

    parser = OptionParser.new do |p|
      p.banner = <<-BANNER
        spamblock — scan GitHub followers against bio + repo-content criteria, block matches.

        Usage:
          spamblock scan  [--config PATH] [--user LOGIN] [--report PATH]   # report matches, no action
          spamblock block [--config PATH] [--user LOGIN] [--report PATH]  # scan, then block every match

        BANNER
      p.on("--config PATH", "Criteria config file (default: bundled patterns.yml)") { |v| config_path = v }
      p.on("--user LOGIN", "Whose followers to scan (default: the authenticated gh user)") { |v| target_user = v }
      p.on("--report PATH", "Write a Markdown report to PATH (default: none, stdout only)") { |v| report_path = v }
      p.on("-h", "--help", "Show this help") { puts p; exit 0 }
    end

    command = ARGV.first?
    parser.parse(ARGV[1..]? || [] of String)

    case command
    when "scan", "block"
      do_block = command == "block"
    else
      puts parser
      exit 1
    end

    criteria = Criteria.load(config_path)
    tu = target_user
    user : String = tu.nil? ? GhApi.authenticated_user : tu
    puts "Scanning followers of #{user} — #{criteria.bio_patterns.size} bio pattern(s), " \
         "trivial-repo threshold #{criteria.min_repo_bytes} bytes — from #{config_path}..."

    matches = scan(user, criteria)
    if matches.empty?
      puts "No matches. Nothing to do."
      if rp = report_path
        File.write(rp, Report.render(user, criteria, [] of ReportEntry, !do_block))
        puts "Report written to #{rp}"
      end
      return
    end

    puts "\nFlagged #{matches.size} follower(s):"
    matches.each do |m|
      puts "  #{m.login}:"
      m.reasons.each { |r| puts "    - #{r}" }
    end

    unless do_block
      puts "\n(dry run — run `spamblock block` to actually block these)"
      if rp = report_path
        entries = matches.map { |m| ReportEntry.new(m.login, m.reasons) }
        File.write(rp, Report.render(user, criteria, entries, true))
        puts "Report written to #{rp}"
      end
      return
    end

    puts "\nBlocking..."
    ok = 0
    entries = [] of ReportEntry
    matches.each do |m|
      success = GhApi.block(m.login)
      entries << ReportEntry.new(m.login, m.reasons, success)
      if success
        puts "  blocked #{m.login}"
        ok += 1
      else
        puts "  FAILED to block #{m.login}"
      end
    end
    puts "\n#{ok}/#{matches.size} blocked."

    if rp = report_path
      File.write(rp, Report.render(user, criteria, entries, false))
      puts "Report written to #{rp}"
    end
  end
end

Spamblock.run
